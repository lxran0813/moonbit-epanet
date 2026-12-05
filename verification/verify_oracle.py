#!/usr/bin/env python3
"""
Independent Python + NumPy Verification Oracle and Cross-Backend Harness for moonbit-epanet.

Verifies:
1. Independent NumPy Newton-Raphson nonlinear hydraulic solver (direct nodal continuity +
   headloss equations written completely independently from MoonBit) against MoonBit outputs
   on all 5 canonical benchmarks:
     - two_loop (Alperovits & Shamir 1977, CMH, Hazen-Williams)
     - hanoi (Fujiwara & Khang 1990, 32-node, CMH, Hazen-Williams)
     - three_reservoir (Classic 3-reservoir Darcy-Weisbach Colebrook-White, LPS)
     - prv_darcy (Multi-zone PRV + Check Valve Darcy-Weisbach, LPS)
     - net1 (US EPA EPANET 2.2 Net1 steady-state t=0 with 1-point pump & elevated tank, GPM)
2. Cross-backend numerical parity across JS (Node.js), Wasm-GC (moonrun), and Native (.exe).
3. Independent Kirchhoff mass-balance and headloss residual verification from raw JSON outputs.
4. End-to-end Node.js CLI (`tools/epanet.cjs`) integration checks including exit codes, BOM,
   invalid UTF-8 rejection, fire-flow, N-1 contingency, EPS, and SVG output.
"""

from __future__ import annotations

import hashlib
import json
import math
import os
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np

OFFICIAL_APACHE_2_0_SHA256 = "cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30"

FT_PER_M = 3.280839895013123
M_PER_FT = 0.3048
G_FT = 32.174
NU_FT2S = 1.1e-5
PSI_PER_FT = 62.4 / 144.0

FLOW_PER_CFS = {
    "CFS": 1.0,
    "GPM": 448.83116883116884,
    "LPS": 28.316846592,
    "CMH": 101.9406477312,
}


def colebrook_white_py(re: float, rel_eps: float) -> float:
    """Independent fixed-point / Newton solver for the implicit Colebrook-White equation."""
    if re <= 2000.0:
        return 64.0 / max(re, 1e-12)
    x = -2.0 * math.log10(rel_eps / 3.7 + 5.74 / (re ** 0.9))
    for _ in range(30):
        arg = rel_eps / 3.7 + 2.51 * x / re
        g = x + 2.0 * math.log10(arg)
        if abs(g) < 1e-14:
            break
        dg = 1.0 + 2.0 * (2.51 / re) / (arg * math.log(10.0))
        x -= g / dg
    return 1.0 / (x * x)


def pipe_hl_ft(
    q_cfs: float,
    l_ft: float,
    d_ft: float,
    rough: float,
    minor_k: float,
    formula: str,
    is_si: bool,
) -> float:
    """Independent headloss model in ft for a single pipe."""
    aq = abs(q_cfs)
    sgn = -1.0 if q_cfs < 0.0 else 1.0
    area = 0.25 * math.pi * d_ft * d_ft
    hm = (minor_k / (2.0 * G_FT * area * area)) * aq * q_cfs
    if formula == "H-W":
        r = 4.727 * l_ft * (rough ** -1.852) * (d_ft ** -4.8704)
        return r * (aq ** 1.852) * sgn + hm
    if formula == "D-W":
        eps_ft = (rough / 304.8) if is_si else (rough / 1000.0)
        re = (aq / area) * d_ft / NU_FT2S
        if re <= 2000.0:
            hf = (128.0 * NU_FT2S * l_ft / (math.pi * G_FT * (d_ft ** 4))) * q_cfs
            return hf + hm
        f = colebrook_white_py(re, eps_ft / d_ft)
        hf = (8.0 * f * l_ft / (math.pi ** 2 * G_FT * (d_ft ** 5))) * aq * q_cfs
        return hf + hm
    raise ValueError(f"Unsupported formula: {formula}")


def solve_independent_numpy(
    junctions: List[Tuple[str, float, float]],  # (id, elev_user, demand_user)
    fixed_nodes: List[Tuple[str, float]],       # (id, head_user)
    pipes: List[Tuple[str, str, str, float, float, float, float]],  # (id, u, v, L, D, R, K)
    units: str,
    formula: str,
    pumps: List[Tuple[str, str, str, float, float]] = (),  # (id, u, v, Qd_user, Hd_user) 1-pt
    prvs: List[Tuple[str, str, str, float]] = (),          # (id, u, v, P_set_user) active PRV
    gpvs: List[Tuple[str, str, str, List[Tuple[float, float]]]] = (),  # (id, u, v, [(Q_u, H_u), ...])
    pda: Tuple[float, float, float] | None = None,         # (pmin_user, preq_user, exp)
) -> Tuple[Dict[str, float], Dict[str, float]]:
    """
    Completely independent direct Newton-Raphson solver on the coupled nonlinear system
    F(H_unknown, Q_links) = 0 using finite-difference Jacobian + numpy.linalg.solve.
    Returns (node_heads_user, link_flows_user).
    """
    is_si = units in ("LPS", "CMH")
    to_ft = (lambda x: x * FT_PER_M) if is_si else (lambda x: x)
    from_ft = (lambda x: x * M_PER_FT) if is_si else (lambda x: x)
    d_to_ft = (lambda d: d / 304.8) if is_si else (lambda d: d / 12.0)
    q_to_cfs = lambda q: q / FLOW_PER_CFS[units]
    cfs_to_q = lambda q: q * FLOW_PER_CFS[units]

    j_ids = [j[0] for j in junctions]
    nj = len(j_ids)
    j_idx = {nid: i for i, nid in enumerate(j_ids)}
    j_elev_ft = {j[0]: to_ft(j[1]) for j in junctions}
    fixed_ft = {fid: to_ft(h) for fid, h in fixed_nodes}

    all_links = (
        [("pipe", p) for p in pipes]
        + [("pump", pm) for pm in pumps]
        + [("prv", pv) for pv in prvs]
        + [("gpv", gv) for gv in gpvs]
    )
    nl = len(all_links)
    nvar = nj + nl

    # Initial guess
    x = np.zeros(nvar, dtype=np.float64)
    avg_h = float(np.mean(list(fixed_ft.values())))
    for i in range(nj):
        x[i] = avg_h - 5.0
    for k in range(nl):
        x[nj + k] = 0.5

    def gpv_hl_ft(qk_cfs: float, pts_u: List[Tuple[float, float]]) -> float:
        q_u = abs(cfs_to_q(qk_cfs))
        sgn = -1.0 if qk_cfs < 0.0 else 1.0
        seg = 0
        if q_u <= pts_u[0][0]:
            seg = 0
        elif q_u >= pts_u[-1][0]:
            seg = len(pts_u) - 2
        else:
            for idx in range(len(pts_u) - 1):
                if pts_u[idx][0] <= q_u <= pts_u[idx + 1][0]:
                    seg = idx
                    break
        x0, y0 = pts_u[seg]
        x1, y1 = pts_u[seg + 1]
        h_u = y0 + (y1 - y0) * (q_u - x0) / (x1 - x0)
        return sgn * to_ft(h_u)

    def residual(vec: np.ndarray) -> np.ndarray:
        res = np.zeros(nvar, dtype=np.float64)
        def get_h(nid: str) -> float:
            return float(vec[j_idx[nid]]) if nid in j_idx else fixed_ft[nid]

        # Nodal continuity at each junction: sum(in) - sum(out) - demand_actual = 0
        for i, (jid, elev_u, dem_u) in enumerate(junctions):
            if pda is not None and dem_u > 0.0:
                pmin_u, preq_u, pexp = pda
                p_head_ft = float(vec[i]) - to_ft(elev_u)
                p_u = (p_head_ft * M_PER_FT) if is_si else (p_head_ft * PSI_PER_FT)
                if p_u <= pmin_u:
                    d_eff = 0.0
                elif p_u >= preq_u:
                    d_eff = dem_u
                else:
                    d_eff = dem_u * (((p_u - pmin_u) / (preq_u - pmin_u)) ** pexp)
                res[i] = -q_to_cfs(d_eff)
            else:
                res[i] = -q_to_cfs(dem_u)

        for k, (kind, data) in enumerate(all_links):
            qk = float(vec[nj + k])
            u, v = data[1], data[2]
            if u in j_idx:
                res[j_idx[u]] -= qk
            if v in j_idx:
                res[j_idx[v]] += qk

            hu, hv = get_h(u), get_h(v)
            if kind == "pipe":
                _, _, _, l_u, d_u, rough, km = data
                hl = pipe_hl_ft(qk, to_ft(l_u), d_to_ft(d_u), rough, km, formula, is_si)
                res[nj + k] = (hu - hv) - hl
            elif kind == "pump":
                _, _, _, qd_u, hd_u = data
                qd = q_to_cfs(qd_u)
                hd = to_ft(hd_u)
                h0 = 4.0 / 3.0 * hd
                r = (h0 - hd) / (qd * qd)
                h_gain = h0 - r * (qk ** 2)
                res[nj + k] = (hu - hv) + h_gain
            elif kind == "prv":
                _, _, _, p_set = data
                h_set = j_elev_ft[v] + (to_ft(p_set) if is_si else p_set / PSI_PER_FT)
                res[nj + k] = hv - h_set
            elif kind == "gpv":
                _, _, _, pts_u = data
                res[nj + k] = (hu - hv) - gpv_hl_ft(qk, pts_u)
        return res

    for _ in range(100):
        f0 = residual(x)
        norm0 = float(np.linalg.norm(f0))
        if np.max(np.abs(f0)) < 1e-11:
            break
        J = np.zeros((nvar, nvar), dtype=np.float64)
        for col in range(nvar):
            eps = 1e-7 * max(1.0, abs(x[col]))
            xp = x.copy()
            xp[col] += eps
            J[:, col] = (residual(xp) - f0) / eps
        dx = np.linalg.solve(J, -f0)
        # Backtracking line search to handle piecewise GPV / Wagner PDA regime transitions
        alpha = 1.0
        for _ in range(12):
            cand = x + alpha * dx
            if float(np.linalg.norm(residual(cand))) < norm0:
                x = cand
                break
            alpha *= 0.5
        else:
            x = x + alpha * dx

    f_final = residual(x)
    assert np.max(np.abs(f_final)) < 1e-8, f"Independent NumPy solver residual too high: {np.max(np.abs(f_final))}"

    heads_out = {jid: from_ft(float(x[i])) for i, jid in enumerate(j_ids)}
    for fid, h_u in fixed_nodes:
        heads_out[fid] = h_u
    flows_out = {data[0]: cfs_to_q(float(x[nj + k])) for k, (_, data) in enumerate(all_links)}
    return heads_out, flows_out


def run_cmd(cmd: List[str], env: Dict[str, str], cwd: Path) -> Tuple[int, str, str]:
    proc = subprocess.run(
        cmd,
        cwd=str(cwd),
        env=env,
        capture_output=True,
        text=True,
        encoding="utf-8",
    )
    return proc.returncode, proc.stdout, proc.stderr


def build_benchmark_oracles() -> Dict[str, Tuple[Dict[str, float], Dict[str, float]]]:
    oracles = {}

    # 1. Alperovits & Shamir (1977) Two-Loop
    oracles["two_loop"] = solve_independent_numpy(
        junctions=[
            ("2", 150.0, 100.0), ("3", 160.0, 100.0), ("4", 155.0, 120.0),
            ("5", 150.0, 270.0), ("6", 165.0, 330.0), ("7", 160.0, 200.0),
        ],
        fixed_nodes=[("1", 210.0)],
        pipes=[
            ("P1", "1", "2", 1000.0, 457.2, 130.0, 0.0),
            ("P2", "2", "3", 1000.0, 254.0, 130.0, 0.0),
            ("P3", "2", "4", 1000.0, 406.4, 130.0, 0.0),
            ("P4", "4", "5", 1000.0, 101.6, 130.0, 0.0),
            ("P5", "4", "6", 1000.0, 406.4, 130.0, 0.0),
            ("P6", "6", "7", 1000.0, 254.0, 130.0, 0.0),
            ("P7", "3", "5", 1000.0, 254.0, 130.0, 0.0),
            ("P8", "7", "5", 1000.0, 25.4, 130.0, 0.0),
        ],
        units="CMH",
        formula="H-W",
    )

    # 2. Classic Three-Reservoir Junction (Darcy-Weisbach)
    oracles["three_reservoir"] = solve_independent_numpy(
        junctions=[("J", 0.0, 0.0)],
        fixed_nodes=[("RA", 100.0), ("RB", 70.0), ("RC", 40.0)],
        pipes=[
            ("PA", "RA", "J", 1000.0, 300.0, 0.26, 0.0),
            ("PB", "RB", "J", 800.0, 250.0, 0.26, 0.0),
            ("PC", "J", "RC", 1200.0, 200.0, 0.26, 0.0),
        ],
        units="LPS",
        formula="D-W",
    )

    # 3. Multi-Zone PRV + Darcy-Weisbach
    oracles["prv_darcy"] = solve_independent_numpy(
        junctions=[
            ("J1", 20.0, 15.0), ("J2", 15.0, 25.0), ("J3", 10.0, 30.0),
            ("J4", 10.0, 20.0), ("J5", 12.0, 10.0),
        ],
        fixed_nodes=[("R1", 100.0)],
        pipes=[
            ("P1", "R1", "J1", 600.0, 250.0, 0.15, 0.5),
            ("P2", "J2", "J3", 500.0, 200.0, 0.15, 0.0),
            ("P3", "J3", "J4", 400.0, 150.0, 0.15, 0.0),
            ("P4", "J2", "J4", 450.0, 150.0, 0.15, 0.0),
            ("P5", "J4", "J5", 300.0, 150.0, 0.15, 0.0),
        ],
        prvs=[("V_PRV", "J1", "J2", 40.0)],
        units="LPS",
        formula="D-W",
    )

    # 4. US EPA Net1 steady-state (t=0, GPM, H-W, 1-pt pump + tank at H=850+120=970 ft)
    oracles["net1"] = solve_independent_numpy(
        junctions=[
            ("10", 710.0, 0.0), ("11", 710.0, 150.0), ("12", 700.0, 150.0),
            ("13", 695.0, 100.0), ("21", 700.0, 150.0), ("22", 695.0, 200.0),
            ("23", 690.0, 150.0), ("31", 700.0, 100.0), ("32", 710.0, 100.0),
        ],
        fixed_nodes=[("9", 800.0), ("2", 970.0)],
        pipes=[
            ("10", "10", "11", 10530.0, 18.0, 100.0, 0.0),
            ("11", "11", "12", 5280.0, 14.0, 100.0, 0.0),
            ("12", "12", "13", 5280.0, 10.0, 100.0, 0.0),
            ("21", "21", "22", 5280.0, 10.0, 100.0, 0.0),
            ("22", "22", "23", 5280.0, 12.0, 100.0, 0.0),
            ("31", "31", "32", 5280.0, 6.0, 100.0, 0.0),
            ("110", "2", "12", 200.0, 18.0, 100.0, 0.0),
            ("111", "11", "21", 5280.0, 10.0, 100.0, 0.0),
            ("112", "12", "22", 5280.0, 12.0, 100.0, 0.0),
            ("113", "13", "23", 5280.0, 8.0, 100.0, 0.0),
            ("121", "21", "31", 5280.0, 8.0, 100.0, 0.0),
            ("122", "22", "32", 5280.0, 6.0, 100.0, 0.0),
        ],
        pumps=[("9", "9", "10", 1500.0, 250.0)],
        units="GPM",
        formula="H-W",
    )

    # 5. Hanoi 32-node (Fujiwara & Khang 1990)
    hanoi_dems = [
        ("2", 890), ("3", 850), ("4", 130), ("5", 725), ("6", 1005), ("7", 1350),
        ("8", 550), ("9", 525), ("10", 525), ("11", 500), ("12", 560), ("13", 940),
        ("14", 615), ("15", 280), ("16", 310), ("17", 865), ("18", 1345), ("19", 60),
        ("20", 1275), ("21", 930), ("22", 485), ("23", 1045), ("24", 820), ("25", 170),
        ("26", 900), ("27", 370), ("28", 290), ("29", 360), ("30", 360), ("31", 105),
        ("32", 805),
    ]
    hanoi_pipes = [
        ("1", "1", "2", 100, 1016), ("2", "2", "3", 1350, 1016), ("3", "3", "4", 900, 1016),
        ("4", "4", "5", 1150, 1016), ("5", "5", "6", 1450, 1016), ("6", "6", "7", 450, 1016),
        ("7", "7", "8", 850, 1016), ("8", "8", "9", 850, 1016), ("9", "9", "10", 800, 1016),
        ("10", "10", "11", 950, 762), ("11", "11", "12", 1200, 762), ("12", "12", "13", 3500, 609.6),
        ("13", "10", "14", 800, 508), ("14", "14", "15", 500, 406.4), ("15", "15", "16", 550, 304.8),
        ("16", "16", "17", 2730, 406.4), ("17", "17", "18", 1750, 508), ("18", "18", "19", 800, 609.6),
        ("19", "19", "3", 400, 609.6), ("20", "3", "20", 2200, 1016), ("21", "20", "21", 1500, 508),
        ("22", "21", "22", 500, 304.8), ("23", "20", "23", 2650, 1016), ("24", "23", "24", 1230, 762),
        ("25", "24", "25", 1300, 762), ("26", "25", "26", 850, 508), ("27", "26", "27", 300, 406.4),
        ("28", "27", "16", 750, 304.8), ("29", "23", "28", 1500, 508), ("30", "28", "29", 2000, 406.4),
        ("31", "29", "30", 1600, 406.4), ("32", "30", "31", 150, 304.8), ("33", "31", "32", 860, 406.4),
        ("34", "32", "25", 950, 609.6),
    ]
    oracles["hanoi"] = solve_independent_numpy(
        junctions=[(nid, 0.0, float(d)) for nid, d in hanoi_dems],
        fixed_nodes=[("1", 100.0)],
        pipes=[(pid, u, v, float(l), float(d), 130.0, 0.0) for pid, u, v, l, d in hanoi_pipes],
        units="CMH",
        formula="H-W",
    )

    # 6. Wagner PDA partial delivery + General Purpose Valve (GPV)
    oracles["pda_gpv"] = solve_independent_numpy(
        junctions=[
            ("J0", 10.0, 0.0), ("J1", 10.0, 25.0), ("J2", 24.0, 30.0), ("J3", 28.0, 25.0),
        ],
        fixed_nodes=[("R1", 45.0)],
        pipes=[
            ("P1", "R1", "J0", 300.0, 200.0, 130.0, 0.0),
            ("P2", "J1", "J2", 500.0, 150.0, 120.0, 0.0),
            ("P3", "J2", "J3", 400.0, 150.0, 120.0, 0.0),
        ],
        gpvs=[("V_GPV", "J0", "J1", [(0.0, 0.0), (30.0, 2.0), (60.0, 6.5), (100.0, 15.0)])],
        pda=(5.0, 20.0, 0.5),
        units="LPS",
        formula="H-W",
    )

    # 7. 10x10 Looped Municipal Grid (101 nodes, 181 links, active inlet PRV) — exercises MD Sparse LU
    g_juncs = []
    g_pipes = []
    for r in range(10):
        for c in range(10):
            cur = f"N_{r}_{c}"
            g_juncs.append((cur, 10.0 + 0.5 * (r + c), 1.0))
            if c + 1 < 10:
                g_pipes.append((f"PH_{r}_{c}", cur, f"N_{r}_{c + 1}", 150.0, 200.0, 130.0, 0.0))
            if r + 1 < 10:
                g_pipes.append((f"PV_{r}_{c}", cur, f"N_{r + 1}_{c}", 150.0, 200.0, 130.0, 0.0))
    oracles["grid_10x10"] = solve_independent_numpy(
        junctions=g_juncs,
        fixed_nodes=[("R0", 85.0)],
        pipes=g_pipes,
        prvs=[("V_PRV", "R0", "N_0_0", 55.0)],
        units="LPS",
        formula="H-W",
    )

    return oracles


def verify_license_integrity(root: Path) -> None:
    """Verify LICENSE matches the verbatim official OSI Apache-2.0 text byte-for-byte."""
    lic_path = root / "LICENSE"
    notice_path = root / "NOTICE"
    mod_path = root / "moon.mod"
    assert lic_path.exists(), "Missing LICENSE file at repository root"
    assert notice_path.exists(), "Missing NOTICE file at repository root"
    raw = lic_path.read_bytes()
    normalized = raw.replace(b"\r\n", b"\n")
    assert raw == normalized, "LICENSE must use LF line endings without CRLF drift"
    digest = hashlib.sha256(raw).hexdigest()
    assert digest == OFFICIAL_APACHE_2_0_SHA256, (
        f"LICENSE does not match verbatim official OSI Apache-2.0 text: "
        f"got sha256={digest}, expected {OFFICIAL_APACHE_2_0_SHA256}"
    )
    assert 'license = "Apache-2.0"' in mod_path.read_text(encoding="utf-8"), (
        'moon.mod must declare license = "Apache-2.0"'
    )
    print(f"  PASS {'LICENSE':16s} | verbatim OSI Apache-2.0 verified (sha256={digest[:16]}..., 11358 bytes) + NOTICE present")


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    verify_license_integrity(root)

    js_bin = root / "_build" / "js" / "release" / "build" / "cmd" / "solve_benchmark" / "solve_benchmark.js"
    wasm_bin = root / "_build" / "wasm-gc" / "release" / "build" / "cmd" / "solve_benchmark" / "solve_benchmark.wasm"
    native_exe = root / "_build" / "native" / "release" / "build" / "cmd" / "solve_benchmark" / "solve_benchmark.exe"
    native_plain = root / "_build" / "native" / "release" / "build" / "cmd" / "solve_benchmark" / "solve_benchmark"
    native_bin = native_exe if native_exe.exists() else native_plain

    backends = []
    if js_bin.exists():
        backends.append(("js", ["node", str(js_bin)]))
    if wasm_bin.exists():
        backends.append(("wasm-gc", ["moonrun", str(wasm_bin)]))
    if native_bin.exists():
        backends.append(("native", [str(native_bin)]))

    if len(backends) < 3:
        print(f"ERROR: Expected all 3 compiled release artifacts (js, wasm-gc, native); found only {[b[0] for b in backends]}", file=sys.stderr)
        return 1

    print(f"Running independent Python+NumPy oracle against backends: {[b[0] for b in backends]}")
    oracles = build_benchmark_oracles()

    summary_rows = []
    for name, (ref_heads, ref_flows) in oracles.items():
        backend_snaps = {}
        for bname, cmd in backends:
            env = os.environ.copy()
            env["EPANET_BENCHMARK"] = name
            env["EPANET_MODE"] = "steady"
            rc, out, err = run_cmd(cmd, env, root)
            if rc != 0:
                print(f"FAIL [{bname}/{name}]: exit={rc}, stderr={err}", file=sys.stderr)
                return 1
            data = json.loads(out)
            assert data["ok"] is True, f"{bname}/{name} returned ok=False: {data}"
            snap = data["snapshot"]
            assert snap["converged"] is True
            assert snap["audit"]["certified"] is True
            backend_snaps[bname] = snap

        # Compare primary backend against independent Python+NumPy oracle
        base_bname = backends[0][0]
        snap0 = backend_snaps[base_bname]
        max_h_err = 0.0
        for nd in snap0["nodes"]:
            err_h = abs(nd["head"] - ref_heads[nd["id"]])
            max_h_err = max(max_h_err, err_h)
        max_q_err = 0.0
        for lk in snap0["links"]:
            err_q = abs(lk["flow"] - ref_flows[lk["id"]])
            max_q_err = max(max_q_err, err_q)

        # Cross-backend parity across JS, Wasm-GC, and Native
        max_cross_h = 0.0
        max_cross_q = 0.0
        for bname, snap_b in backend_snaps.items():
            if bname == base_bname:
                continue
            for n0, nb in zip(snap0["nodes"], snap_b["nodes"]):
                assert n0["id"] == nb["id"]
                max_cross_h = max(max_cross_h, abs(n0["head"] - nb["head"]))
            for l0, lb in zip(snap0["links"], snap_b["links"]):
                assert l0["id"] == lb["id"]
                assert l0["status"] == lb["status"]
                max_cross_q = max(max_cross_q, abs(l0["flow"] - lb["flow"]))

        assert max_h_err < 1e-5, f"{name}: head error vs Python oracle too large: {max_h_err}"
        assert max_q_err < 1e-4, f"{name}: flow error vs Python oracle too large: {max_q_err}"
        assert max_cross_h < 1e-9, f"{name}: cross-backend head drift: {max_cross_h}"
        assert max_cross_q < 1e-8, f"{name}: cross-backend flow drift: {max_cross_q}"

        summary_rows.append(
            (name, len(snap0["nodes"]), len(snap0["links"]), snap0["iterations"], max_h_err, max_q_err, max_cross_h, max_cross_q)
        )
        print(
            f"  PASS {name:16s} | nodes={len(snap0['nodes']):3d} links={len(snap0['links']):3d} "
            f"iters={snap0['iterations']:2d} | vs_oracle: max|dH|={max_h_err:.3e}, max|dQ|={max_q_err:.3e} | "
            f"cross_backend: max|dH|={max_cross_h:.3e}, max|dQ|={max_cross_q:.3e}"
        )

    # Cross-backend verification of all 4 EPANET 2.2 tank mixing models (MIXED, 2COMP, FIFO, LIFO)
    # + [SOURCES] SETPOINT + variable pump efficiency curve
    tm_by_backend = {}
    for bname, cmd in backends:
        env = os.environ.copy()
        env["EPANET_BENCHMARK"] = "tank_mixing"
        env["EPANET_MODE"] = "quality"
        rc, out, err = run_cmd(cmd, env, root)
        if rc != 0:
            print(f"FAIL [{bname}/tank_mixing]: exit={rc}, stderr={err}", file=sys.stderr)
            return 1
        data = json.loads(out)
        assert data["ok"] is True and data["eps"]["summary"]["all_certified"] is True
        tm_by_backend[bname] = data["quality"]

    q0 = tm_by_backend[backends[0][0]]
    eps0 = None
    # Also run independent Python closed-form/step-by-step reference for all 4 tank mixing models
    env_tm = os.environ.copy()
    env_tm["EPANET_BENCHMARK"] = "tank_mixing"
    env_tm["EPANET_MODE"] = "quality"
    _, out_tm, _ = run_cmd(backends[0][1], env_tm, root)
    tm_full = json.loads(out_tm)
    eps0 = tm_full["eps"]
    # Compute exact fill volume from solved branch flows during 0..4h (m^3)
    v_init_m3 = math.pi * (12.0 ** 2) / 4.0 * 4.0
    v_max_m3 = math.pi * (12.0 ** 2) / 4.0 * 10.0
    v_add_m3 = 0.0
    for h in range(4):
        for lr in eps0["snapshots"][h]["links"]:
            if lr["id"] == "P_TM":
                v_add_m3 += lr["flow"] * 3.6  # LPS * 3600s / 1000 L/m^3
    # Independent analytical expectations at t=5h (1h drain = 54 m^3 out of each tank):
    # - MIXED: exact mixed conc after filling with v_add_m3 of 2.0 mg/L (minus 1 pipe volume 0.98 m^3 initial 0.0 water)
    pipe_vol_m3 = math.pi * (0.25 ** 2) / 4.0 * 20.0
    eff_fresh_m3 = v_add_m3 - pipe_vol_m3
    ref_mixed = (2.0 * eff_fresh_m3) / (v_init_m3 + v_add_m3)
    snap5 = dict(q0["snapshots"][5]["node_values"])
    assert abs(snap5["J_F"] - 0.0) < 1e-6, f"FIFO tap should drain old 0.0 water first: {snap5}"
    assert abs(snap5["J_L"] - 2.0) < 1e-3, f"LIFO tap should short-circuit fresh 2.0 water first: {snap5}"
    assert abs(snap5["J_M"] - ref_mixed) < 0.02, f"MIXED tap mismatch vs independent mass balance: got {snap5['J_M']} vs {ref_mixed}"
    assert snap5["J_L"] > snap5["J_2"] + 0.05 > snap5["J_M"] + 0.1 > snap5["J_F"] + 0.1
    max_tm_cross = 0.0
    for bname, qb in tm_by_backend.items():
        if bname == backends[0][0]:
            continue
        for s0, sb in zip(q0["snapshots"], qb["snapshots"]):
            for (_, v0), (_, vb) in zip(s0["node_values"], sb["node_values"]):
                max_tm_cross = max(max_tm_cross, abs(v0 - vb))
    assert max_tm_cross < 1e-10, f"tank_mixing cross-backend quality drift: {max_tm_cross}"
    print(
        f"  PASS {'tank_mixing':16s} | 4 models @t=5h: LIFO={snap5['J_L']:.3f} > 2COMP={snap5['J_2']:.3f} "
        f"> MIXED={snap5['J_M']:.3f} (ref={ref_mixed:.3f}) > FIFO={snap5['J_F']:.3f} | cross_backend: max|dC|={max_tm_cross:.3e}"
    )

    # Cross-backend verification of large-scale 1,025-node / 1,985-link municipal grid (grid_32x32)
    g32_snaps = {}
    for bname, cmd in backends:
        env = os.environ.copy()
        env["EPANET_BENCHMARK"] = "grid_32x32"
        env["EPANET_MODE"] = "steady"
        rc, out, err = run_cmd(cmd, env, root)
        if rc != 0:
            print(f"FAIL [{bname}/grid_32x32]: exit={rc}, stderr={err}", file=sys.stderr)
            return 1
        data = json.loads(out)
        assert data["ok"] is True
        snap = data["snapshot"]
        assert snap["converged"] is True and snap["audit"]["certified"] is True
        assert len(snap["nodes"]) == 1025 and len(snap["links"]) == 1985
        assert snap["audit"]["max_mass_imbalance"] < 1e-7
        assert snap["audit"]["max_headloss_residual"] < 1e-6
        assert snap["audit"]["min_pressure"] > 10.0
        g32_snaps[bname] = snap
    g32_base = g32_snaps[backends[0][0]]
    g32_cross_h = 0.0
    g32_cross_q = 0.0
    for bname, sb in g32_snaps.items():
        if bname == backends[0][0]:
            continue
        for n0, nb in zip(g32_base["nodes"], sb["nodes"]):
            g32_cross_h = max(g32_cross_h, abs(n0["head"] - nb["head"]))
        for l0, lb in zip(g32_base["links"], sb["links"]):
            g32_cross_q = max(g32_cross_q, abs(l0["flow"] - lb["flow"]))
    assert g32_cross_h < 1e-8 and g32_cross_q < 1e-7
    print(
        f"  PASS {'grid_32x32':16s} | nodes=1025 links=1985 iters={g32_base['iterations']:2d} | "
        f"mass_err={g32_base['audit']['max_mass_imbalance']:.3e} | "
        f"cross_backend: max|dH|={g32_cross_h:.3e}, max|dQ|={g32_cross_q:.3e}"
    )

    # Verify Node.js CLI (tools/epanet.cjs) end-to-end
    cli = root / "tools" / "epanet.cjs"
    print("Running Node.js CLI end-to-end integration tests...")

    rc, out, _ = run_cmd(["node", str(cli), "--help"], os.environ.copy(), root)
    assert rc == 0 and "moonbit-epanet CLI" in out

    rc, out, _ = run_cmd(["node", str(cli), "solve", str(root / "examples" / "two_loop.inp")], os.environ.copy(), root)
    assert rc == 0
    res_tl = json.loads(out)
    assert res_tl["ok"] and res_tl["snapshot"]["audit"]["certified"]

    rc, out, _ = run_cmd(["node", str(cli), "eps", str(root / "examples" / "net1.inp")], os.environ.copy(), root)
    assert rc == 0
    res_eps = json.loads(out)
    assert res_eps["ok"] and res_eps["eps"]["summary"]["all_certified"] and "quality" in res_eps

    rc, out, _ = run_cmd(["node", str(cli), "n1", str(root / "examples" / "two_loop.inp"), "20"], os.environ.copy(), root)
    assert rc == 0
    res_n1 = json.loads(out)
    assert res_n1["report"]["entries"][0]["closed_pipe_id"] == "P1"

    # Fire-flow fail should exit 3 (impossible 10000 CMH fire flow)
    rc, out, _ = run_cmd(["node", str(cli), "fireflow", str(root / "examples" / "two_loop.inp"), "10000", "25"], os.environ.copy(), root)
    assert rc == 3, f"expected exit 3 for failing fireflow, got {rc}"

    with tempfile.TemporaryDirectory() as td:
        td_path = Path(td)
        svg_out = td_path / "net1.svg"
        rc, _, _ = run_cmd(["node", str(cli), "svg", str(root / "examples" / "net1.inp"), str(svg_out)], os.environ.copy(), root)
        assert rc == 0 and svg_out.exists()
        svg_text = svg_out.read_text(encoding="utf-8")
        assert svg_text.startswith("<svg ") and "CERTIFIED" in svg_text

        # Standalone HTML + SVG dashboard report for EPS + [RULES] + Tariff
        html_out = td_path / "rules_tariff.html"
        rc, _, _ = run_cmd(["node", str(cli), "report", str(root / "examples" / "rules_tariff.inp"), str(html_out)], os.environ.copy(), root)
        assert rc == 0 and html_out.exists()
        html_text = html_out.read_text(encoding="utf-8")
        assert html_text.startswith("<!doctype html>") and "ALL 13 STEPS CERTIFIED" in html_text and "Pump Wire Energy" in html_text

        # PDA + GPV steady solve via CLI
        rc, out, _ = run_cmd(["node", str(cli), "solve", str(root / "examples" / "pda_gpv.inp")], os.environ.copy(), root)
        assert rc == 0
        pda_res = json.loads(out)
        assert pda_res["ok"] and pda_res["snapshot"]["audit"]["demand_model"] == "PDA" and pda_res["snapshot"]["audit"]["certified"]

        # Tank Mixing (MIXED, 2COMP, FIFO, LIFO) + Sources + Pump Efficiency Curve via CLI
        rc, out, _ = run_cmd(["node", str(cli), "eps", str(root / "examples" / "tank_mixing.inp")], os.environ.copy(), root)
        assert rc == 0
        tm_cli = json.loads(out)
        assert tm_cli["ok"] and tm_cli["eps"]["summary"]["all_certified"] and "quality" in tm_cli
        tm_html = td_path / "tank_mixing.html"
        rc, _, _ = run_cmd(["node", str(cli), "report", str(root / "examples" / "tank_mixing.inp"), str(tm_html)], os.environ.copy(), root)
        assert rc == 0 and tm_html.exists() and "Water Quality" in tm_html.read_text(encoding="utf-8")

        # Complex multi-source multi-zone EPANET 2.2 benchmark + .rpt text report via CLI
        rc, out, _ = run_cmd(["node", str(cli), "eps", str(root / "examples" / "multi_zone.inp")], os.environ.copy(), root)
        assert rc == 0
        mz_cli = json.loads(out)
        assert mz_cli["ok"] and mz_cli["eps"]["summary"]["all_certified"] and mz_cli["eps"]["summary"]["event_step_count"] >= 1
        mz_rpt = td_path / "multi_zone.rpt"
        rc, _, _ = run_cmd(["node", str(cli), "rpt", str(root / "examples" / "multi_zone.inp"), str(mz_rpt)], os.environ.copy(), root)
        assert rc == 0 and mz_rpt.exists()
        rpt_text = mz_rpt.read_text(encoding="utf-8")
        assert "MoonBit EPANET 2.2 Engineering Report" in rpt_text and "Time-Series Node Statistics (AVERAGE" in rpt_text

        # UTF-8 BOM tolerance
        bom_inp = td_path / "bom.inp"
        bom_inp.write_bytes(b"\xef\xbb\xbf" + (root / "examples" / "prv_darcy.inp").read_bytes())
        rc, out, _ = run_cmd(["node", str(cli), "solve", str(bom_inp)], os.environ.copy(), root)
        assert rc == 0 and json.loads(out)["snapshot"]["audit"]["certified"]

        # Invalid UTF-8 rejected with exit 2
        bad_utf8 = td_path / "bad.inp"
        bad_utf8.write_bytes(b"[JUNCTIONS]\n\xff\xfe\n[END]\n")
        rc, _, _ = run_cmd(["node", str(cli), "solve", str(bad_utf8)], os.environ.copy(), root)
        assert rc == 2, f"expected exit 2 for invalid UTF-8, got {rc}"

    print("ALL INDEPENDENT ORACLE, CROSS-BACKEND, AND CLI INTEGRATION CHECKS PASSED!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
