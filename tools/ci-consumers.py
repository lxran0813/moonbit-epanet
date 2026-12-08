#!/usr/bin/env python3
"""Production CLI contract & boundary test suite for tools/epanet.cjs (20+ real process checks)."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "tools" / "epanet.cjs"
EX = ROOT / "examples"


def run_cli(args, cwd: Path = ROOT, stdin_bytes: bytes | None = None):
    proc = subprocess.run(
        ["node", str(CLI), *args],
        cwd=str(cwd),
        input=stdin_bytes,
        capture_output=True,
    )
    return (
        proc.returncode,
        proc.stdout.decode("utf-8", errors="replace"),
        proc.stderr.decode("utf-8", errors="replace"),
    )


def main() -> int:
    checks = 0

    # 1. --help exits 0 without requiring inputs
    rc, out, _ = run_cli(["--help"])
    assert rc == 0 and "moonbit.epanet.v1" in out and "--stdin" in out and "--exclusive" in out
    checks += 1

    # 2. validate valid network -> exit 0 + schema
    rc, out, _ = run_cli(["validate", str(EX / "multi_zone.inp")])
    assert rc == 0
    v_ok = json.loads(out)
    assert v_ok["ok"] is True and v_ok["schema"] == "moonbit.epanet.v1"
    assert v_ok["summary"]["junctions"] == 6 and v_ok["summary"]["tanks"] == 2
    checks += 1

    # 3. validate malformed input -> exit 2 + ok:false + schema
    with tempfile.TemporaryDirectory() as td:
        tdp = Path(td)
        bad_inp = tdp / "bad.inp"
        bad_inp.write_text("[JUNCTIONS]\nJ1 0 10\n[END]\n", encoding="utf-8")
        rc, out, _ = run_cli(["validate", str(bad_inp)])
        assert rc == 2
        v_bad = json.loads(out)
        assert v_bad["ok"] is False and v_bad["schema"] == "moonbit.epanet.v1"
        checks += 1

        # 4. solve via --stdin - (with leading UTF-8 BOM!)
        raw_two_loop = (EX / "two_loop.inp").read_bytes()
        rc, out, _ = run_cli(["solve", "--stdin", "-"], stdin_bytes=b"\xef\xbb\xbf" + raw_two_loop)
        assert rc == 0
        s_stdin = json.loads(out)
        assert s_stdin["ok"] is True and s_stdin["schema"] == "moonbit.epanet.v1"
        assert s_stdin["snapshot"]["audit"]["certified"] is True
        checks += 1

        # 5. empty stdin rejected with exit 2
        rc, _, err = run_cli(["solve", "--stdin", "-"], stdin_bytes=b"")
        assert rc == 2 and "Empty stdin" in err
        checks += 1

        # 6. invalid UTF-8 on stdin rejected with exit 2
        rc, _, err = run_cli(["solve", "--stdin", "-"], stdin_bytes=b"[JUNCTIONS]\n\xff\xfe\n[END]\n")
        assert rc == 2 and "Invalid UTF-8" in err
        checks += 1

        # 7. --out + --exclusive atomic publish succeeds once, refuses overwrite on second run
        out_json = tdp / "two_loop_out.json"
        rc, out, _ = run_cli(["solve", "--out", str(out_json), "--exclusive", str(EX / "two_loop.inp")])
        assert rc == 0 and out_json.is_file()
        assert json.loads(out_json.read_text(encoding="utf-8")) == json.loads(out)
        checks += 1

        rc2, _, err2 = run_cli(["solve", "--out", str(out_json), "--exclusive", str(EX / "two_loop.inp")])
        assert rc2 == 2 and "exclusive publish" in err2
        checks += 1

        # 8. diff identical files -> exit 0, within_tolerance=True
        rc, out, _ = run_cli(["diff", str(EX / "two_loop.inp"), str(EX / "two_loop.inp"), "1e-8", "1e-8"])
        assert rc == 0
        d0 = json.loads(out)
        assert d0["ok"] is True and d0["schema"] == "moonbit.epanet.v1" and d0["diff"]["within_tolerance"] is True
        checks += 1

        # 9. diff modified candidate exceeding tolerance -> exit 3, within_tolerance=False
        cand = tdp / "two_loop_mod.inp"
        cand.write_text((EX / "two_loop.inp").read_text(encoding="utf-8").replace("330.0", "380.0"), encoding="utf-8")
        rc, out, _ = run_cli(["diff", str(EX / "two_loop.inp"), str(cand), "0.01", "0.01"])
        assert rc == 3
        d1 = json.loads(out)
        assert d1["ok"] is True and d1["diff"]["within_tolerance"] is False
        checks += 1

        # 10. Unicode / Chinese + space directory path and cross-CWD invocation
        uni_dir = tdp / "管网 测试"
        uni_dir.mkdir()
        uni_inp = uni_dir / "多分区 模型.inp"
        uni_inp.write_bytes((EX / "prv_darcy.inp").read_bytes())
        rc, out, _ = run_cli(["solve", "多分区 模型.inp"], cwd=uni_dir)
        assert rc == 0 and json.loads(out)["snapshot"]["audit"]["certified"] is True
        checks += 1

        # 11. eps on all 4 EPS examples with schema check
        for ex_name in ("net1.inp", "rules_tariff.inp", "tank_mixing.inp", "multi_zone.inp"):
            rc, out, _ = run_cli(["eps", str(EX / ex_name)])
            assert rc == 0
            ep = json.loads(out)
            assert ep["ok"] is True and ep["schema"] == "moonbit.epanet.v1"
            assert ep["eps"]["summary"]["all_certified"] is True
            checks += 1

        # 12. fireflow pass (exit 0) and fail (exit 3)
        rc, out, _ = run_cli(["fireflow", str(EX / "two_loop.inp"), "50", "15"])
        assert rc == 0 and json.loads(out)["report"]["all_passed"] is True
        checks += 1
        rc, out, _ = run_cli(["fireflow", str(EX / "two_loop.inp"), "10000", "25"])
        assert rc == 3 and json.loads(out)["report"]["all_passed"] is False
        checks += 1

        # 13. n1 ranking
        rc, out, _ = run_cli(["n1", str(EX / "two_loop.inp"), "20"])
        assert rc == 0 and json.loads(out)["report"]["entries"][0]["closed_pipe_id"] == "P1"
        checks += 1

        # 14. svg, report, rpt with --exclusive publish
        svg_f = tdp / "net1.svg"
        html_f = tdp / "mz.html"
        rpt_f = tdp / "mz.rpt"
        rc, _, _ = run_cli(["svg", "--exclusive", str(EX / "net1.inp"), str(svg_f)])
        assert rc == 0 and svg_f.read_text(encoding="utf-8").startswith("<svg ")
        checks += 1
        rc, _, _ = run_cli(["report", "--exclusive", str(EX / "multi_zone.inp"), str(html_f)])
        assert rc == 0 and html_f.read_text(encoding="utf-8").startswith("<!doctype html>")
        checks += 1
        rc, _, _ = run_cli(["rpt", "--exclusive", str(EX / "multi_zone.inp"), str(rpt_f)])
        assert rc == 0 and "Audit Certificate: CERTIFIED" in rpt_f.read_text(encoding="utf-8")
        checks += 1

        # 15. Unknown command & missing file exit 2
        rc, _, _ = run_cli(["nonexistent", str(EX / "two_loop.inp")])
        assert rc == 2
        checks += 1
        rc, _, _ = run_cli(["solve", str(tdp / "does_not_exist.inp")])
        assert rc == 2
        checks += 1

        # 16. --stdin without trailing '-' (matching README.md quickstart) + fireflow --stdin + rpt error exit 2
        pda_bytes = (EX / "pda_gpv.inp").read_bytes()
        rc, out, _ = run_cli(["solve", "--stdin"], stdin_bytes=pda_bytes)
        assert rc == 0 and json.loads(out)["snapshot"]["audit"]["demand_model"] == "PDA"
        checks += 1
        rc, out, _ = run_cli(["fireflow", "--stdin", "50", "15"], stdin_bytes=(EX / "two_loop.inp").read_bytes())
        assert rc == 0 and json.loads(out)["report"]["all_passed"] is True
        checks += 1
        bad_rpt_inp = tdp / "bad_rpt.inp"
        bad_rpt_inp.write_text("[JUNCTIONS]\nJ1 bad_num 10\n[END]\n", encoding="utf-8")
        rc, _, err = run_cli(["rpt", str(bad_rpt_inp)])
        assert rc == 2 and json.loads(err)["ok"] is False
        checks += 1

    print(f"PASS All {checks} CLI consumer contract & boundary checks passed!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
