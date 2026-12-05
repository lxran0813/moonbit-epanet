#!/usr/bin/env python3
"""
Head-to-head external reference verification against the official compiled
US EPA / OpenWaterAnalytics EPANET 2.2 C engine (via WNTR's ENepanet C toolkit,
Revised BSD-3-Clause, external offline verification process only — zero runtime
dependency in MoonBit).

Compares compiled MoonBit outputs directly against official EPANET 2.2 C across:
  - Steady-state hydraulics: two_loop (H-W), prv_darcy (D-W + PRV + CV), pda_gpv (Wagner PDA + GPV)
  - 24h EPS + Sherwood wall-reaction Chlorine decay: net1
  - 12h EPS + compound [RULES] + RULE TIMESTEP + VolCurve: rules_tariff
  - 8h EPS + ALL 4 EPANET 2.2 [MIXING] models (MIXED, 2COMP, FIFO, LIFO) + [SOURCES]: tank_mixing
  - 12h multi-source / multi-tank / multi-[DEMANDS] / PRV+GPV+CV / AT TIME 2:30: multi_zone
"""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Dict, List, Tuple

from wntr.epanet.toolkit import ENepanet

EN_DEMAND = 9
EN_HEAD = 10
EN_PRESSURE = 11
EN_QUALITY = 12
EN_FLOW = 8

ROOT = Path(__file__).resolve().parent.parent
CLI = ROOT / "tools" / "epanet.cjs"


def run_official_epanet22(
    inp_path: Path, node_ids: List[str], link_ids: List[str]
) -> Tuple[Dict[int, Dict[str, Dict[str, float]]], Dict[int, Dict[str, float]]]:
    """Execute official EPANET 2.2 C shared library on a temp ASCII copy of inp_path."""
    with tempfile.TemporaryDirectory() as td:
        tmp_inp = Path(td) / "model.inp"
        tmp_inp.write_bytes(inp_path.read_bytes())
        rpt = str(Path(td) / "model.rpt")
        out = str(Path(td) / "model.bin")
        en = ENepanet(version=2.2)
        en.ENopen(str(tmp_inp), rpt, out)
        try:
            nidx = {nid: en.ENgetnodeindex(nid) for nid in node_ids}
            lidx = {lid: en.ENgetlinkindex(lid) for lid in link_ids}

            en.ENopenH()
            en.ENinitH(11)
            hyd_by_t: Dict[int, Dict[str, Dict[str, float]]] = {}
            while True:
                t = int(en.ENrunH())
                hyd_by_t[t] = {
                    "head": {nid: float(en.ENgetnodevalue(i, EN_HEAD)) for nid, i in nidx.items()},
                    "pressure": {nid: float(en.ENgetnodevalue(i, EN_PRESSURE)) for nid, i in nidx.items()},
                    "demand": {nid: float(en.ENgetnodevalue(i, EN_DEMAND)) for nid, i in nidx.items()},
                    "flow": {lid: float(en.ENgetlinkvalue(k, EN_FLOW)) for lid, k in lidx.items()},
                }
                if en.ENnextH() <= 0:
                    break
            en.ENcloseH()

            qual_by_t: Dict[int, Dict[str, float]] = {}
            en.ENopenQ()
            en.ENinitQ(0)
            while True:
                t = int(en.ENrunQ())
                qual_by_t[t] = {
                    nid: float(en.ENgetnodevalue(i, EN_QUALITY)) for nid, i in nidx.items()
                }
                if en.ENnextQ() <= 0:
                    break
            en.ENcloseQ()
            return hyd_by_t, qual_by_t
        finally:
            en.ENclose()


def run_moonbit_cli(cmd: str, inp_path: Path) -> dict:
    proc = subprocess.run(
        ["node", str(CLI), cmd, str(inp_path)],
        cwd=str(ROOT),
        capture_output=True,
        text=True,
        encoding="utf-8",
    )
    if proc.returncode != 0:
        raise RuntimeError(f"MoonBit CLI failed ({proc.returncode}): {proc.stderr} {proc.stdout[:300]}")
    return json.loads(proc.stdout)


def main() -> int:
    print("Running head-to-head comparison against official US EPA / OWA EPANET 2.2 C engine:")

    steady_cases = [
        # (name, head_tol, flow_tol, demand_tol)
        # Note: EPANET 2.2 C uses 4-digit FTperM=3.2808 and Swamee-Jain approx for D-W (~0.5% vs exact Colebrook-White)
        ("two_loop", 5.0e-3, 1.5e-2, 1.0e-6),
        ("prv_darcy", 7.0e-2, 1.0e-2, 1.0e-6),
        ("pda_gpv", 2.0e-3, 1.0e-2, 1.0e-2),
    ]
    for name, h_tol, q_tol, d_tol in steady_cases:
        inp = ROOT / "examples" / f"{name}.inp"
        mb = run_moonbit_cli("solve", inp)["snapshot"]
        assert mb["converged"] and mb["audit"]["certified"]
        nids = [n["id"] for n in mb["nodes"]]
        lids = [l["id"] for l in mb["links"]]
        hyd, _ = run_official_epanet22(inp, nids, lids)
        ep0 = hyd[0]
        max_dh = max(abs(n["head"] - ep0["head"][n["id"]]) for n in mb["nodes"])
        max_dq = max(abs(l["flow"] - ep0["flow"][l["id"]]) for l in mb["links"])
        max_dd = max(
            abs(n["demand"] - ep0["demand"][n["id"]])
            for n in mb["nodes"]
            if n["kind"] == "JunctionNode"
        )
        assert max_dh <= h_tol, f"{name}: head diff vs EPANET 2.2 too large: {max_dh} > {h_tol}"
        assert max_dq <= q_tol, f"{name}: flow diff vs EPANET 2.2 too large: {max_dq} > {q_tol}"
        assert max_dd <= d_tol, f"{name}: demand diff vs EPANET 2.2 too large: {max_dd} > {d_tol}"
        print(
            f"  PASS steady/{name:12s} | max|dH|={max_dh:.3e} (<= {h_tol:.1e}) | "
            f"max|dQ|={max_dq:.3e} | max|dDem|={max_dd:.3e}"
        )

    eps_cases = [
        # (name, head_tol, flow_tol, qual_tol_or_None)
        ("net1", 2.0e-2, 1.0e-1, 2.0e-2),
        ("rules_tariff", 5.0e-3, 1.0e-2, None),
        ("tank_mixing", 1.0e-3, 1.0e-3, 2.0e-2),
        ("multi_zone", 1.0e-2, 5.0e-2, 3.0e-2),
    ]
    for name, h_tol, q_tol, c_tol in eps_cases:
        inp = ROOT / "examples" / f"{name}.inp"
        mb_all = run_moonbit_cli("eps", inp)
        mb_eps = mb_all["eps"]
        mb_q = mb_all.get("quality")
        assert mb_eps["summary"]["all_converged"] and mb_eps["summary"]["all_certified"]
        nids = [n["id"] for n in mb_eps["snapshots"][0]["nodes"]]
        lids = [l["id"] for l in mb_eps["snapshots"][0]["links"]]
        hyd, qual = run_official_epanet22(inp, nids, lids)

        max_dh, max_dq = 0.0, 0.0
        for snap in mb_eps["snapshots"]:
            t = snap["time_sec"]
            assert t in hyd, f"{name}: reporting time {t} missing from EPANET 2.2 trajectory"
            for nd in snap["nodes"]:
                max_dh = max(max_dh, abs(nd["head"] - hyd[t]["head"][nd["id"]]))
            for lk in snap["links"]:
                max_dq = max(max_dq, abs(lk["flow"] - hyd[t]["flow"][lk["id"]]))
        assert max_dh <= h_tol, f"{name}: EPS head diff vs EPANET 2.2 too large: {max_dh} > {h_tol}"
        assert max_dq <= q_tol, f"{name}: EPS flow diff vs EPANET 2.2 too large: {max_dq} > {q_tol}"

        q_msg = ""
        if c_tol is not None:
            assert mb_q is not None, f"{name}: expected quality result"
            max_dc = 0.0
            for qs in mb_q["snapshots"]:
                t = qs["time_sec"]
                assert t in qual, f"{name}: quality time {t} missing from EPANET 2.2"
                for nid, val in qs["node_values"]:
                    max_dc = max(max_dc, abs(val - qual[t][nid]))
            assert max_dc <= c_tol, f"{name}: quality diff vs EPANET 2.2 too large: {max_dc} > {c_tol}"
            q_msg = f" | max|dC|={max_dc:.4f} (<= {c_tol:.2f})"
        print(
            f"  PASS eps/{name:15s} | steps={len(mb_eps['snapshots']):2d} | "
            f"max|dH|={max_dh:.3e} (<= {h_tol:.1e}) | max|dQ|={max_dq:.3e}{q_msg}"
        )

    print("ALL 7 OFFICIAL US EPA EPANET 2.2 C ENGINE CROSS-VERIFICATIONS PASSED!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
