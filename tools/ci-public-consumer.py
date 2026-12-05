#!/usr/bin/env python3
"""Build and run the standalone external public-package consumer (`examples/public_consumer`)
inside an isolated `moon work` workspace across JS, Wasm-GC, and Native backends."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SKIP = {"_build", ".git", ".mooncakes", "__pycache__", "node_modules"}


def copy_tree(src: Path, dst: Path) -> None:
    def ignore(directory, names):
        return [n for n in names if n in SKIP]

    shutil.copytree(src, dst, ignore=ignore)


def run_cmd(cmd, cwd: Path, env: dict) -> str:
    proc = subprocess.run(
        cmd,
        cwd=str(cwd),
        env=env,
        capture_output=True,
        text=True,
        encoding="utf-8",
    )
    if proc.returncode != 0:
        raise RuntimeError(f"Command {cmd} failed ({proc.returncode}):\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}")
    return proc.stdout


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="epanet-pub-consumer-") as td:
        ws = Path(td)
        product = ws / "product"
        receiver = ws / "receiver"
        copy_tree(ROOT, product)
        shutil.copytree(ROOT / "examples" / "public_consumer", receiver)
        # Remove nested example inside product copy so workspace has clean 2-module layout
        nested = product / "examples" / "public_consumer"
        if nested.exists():
            shutil.rmtree(nested)

        env = os.environ.copy()
        run_cmd(["moon", "work", "init", "./product", "./receiver"], ws, env)
        env["MOON_WORK"] = str((ws / "moon.work").resolve())

        results = {}
        for target in ("js", "wasm-gc", "native"):
            run_cmd(["moon", "-C", str(receiver), "check", "--target", target, "--deny-warn"], ws, env)
            out = run_cmd(["moon", "-C", str(receiver), "run", ".", "--target", target], ws, env)
            # Extract last non-empty JSON line (moon run may emit build lines on stdout/stderr)
            lines = [ln.strip() for ln in out.splitlines() if ln.strip().startswith("{")]
            assert lines, f"No JSON output from public_consumer on {target}:\n{out}"
            payload = json.loads(lines[-1])
            assert payload["ok"] is True, f"public_consumer ok=False on {target}: {payload}"
            assert payload["two_loop_certified"] is True
            assert payload["round_trip_within_tol"] is True
            assert payload["fireflow_entries"] == 6
            assert payload["n1_most_critical_pipe"] == "P1"
            assert 0.5 < payload["pda_satisfaction_ratio"] < 0.9
            assert payload["multi_zone_steps"] == 13
            assert payload["multi_zone_hydraulic_steps"] > 13
            assert payload["multi_zone_event_steps"] >= 1
            assert payload["multi_zone_quality_snapshots"] == 13
            assert payload["svg_bytes"] > 500
            assert payload["html_bytes"] > 2000
            assert payload["rpt_bytes"] > 500
            results[target] = payload
            print(f"  PASS public_consumer [{target:7s}] | steps={payload['multi_zone_steps']} (hyd={payload['multi_zone_hydraulic_steps']}) | svg={payload['svg_bytes']}B html={payload['html_bytes']}B rpt={payload['rpt_bytes']}B")

        # Verify exact cross-backend parity across JS, Wasm-GC, and Native
        base = results["js"]
        for t in ("wasm-gc", "native"):
            cur = results[t]
            for k in (
                "two_loop_certified",
                "round_trip_within_tol",
                "fireflow_entries",
                "n1_most_critical_pipe",
                "multi_zone_steps",
                "multi_zone_hydraulic_steps",
                "multi_zone_event_steps",
                "multi_zone_quality_snapshots",
            ):
                assert cur[k] == base[k], f"Cross-backend mismatch on {k}: js={base[k]} vs {t}={cur[k]}"
            assert abs(cur["pda_satisfaction_ratio"] - base["pda_satisfaction_ratio"]) < 1e-12

    print("PASS Standalone public-package consumer verified on JS, Wasm-GC, and Native!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
