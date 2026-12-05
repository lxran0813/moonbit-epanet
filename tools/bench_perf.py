#!/usr/bin/env python3
"""Measure release wall-clock performance across JS, Wasm-GC, and Native backends."""

from __future__ import annotations

import os
import statistics
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def bench_one(cmd, bench_name: str, mode: str, runs: int = 5) -> float:
    env = os.environ.copy()
    env["EPANET_BENCHMARK"] = bench_name
    env["EPANET_MODE"] = mode
    # Warmup
    p0 = subprocess.run(cmd, cwd=str(ROOT), env=env, capture_output=True)
    assert p0.returncode == 0, p0.stderr
    times_ms = []
    for _ in range(runs):
        t0 = time.perf_counter()
        p = subprocess.run(cmd, cwd=str(ROOT), env=env, capture_output=True)
        assert p.returncode == 0
        times_ms.append((time.perf_counter() - t0) * 1000.0)
    return statistics.median(times_ms)


def main() -> int:
    js_bin = ROOT / "_build" / "js" / "release" / "build" / "cmd" / "solve_benchmark" / "solve_benchmark.js"
    wasm_bin = ROOT / "_build" / "wasm-gc" / "release" / "build" / "cmd" / "solve_benchmark" / "solve_benchmark.wasm"
    nat_exe = ROOT / "_build" / "native" / "release" / "build" / "cmd" / "solve_benchmark" / "solve_benchmark.exe"
    nat_bin = nat_exe if nat_exe.exists() else nat_exe.with_suffix("")

    backends = [
        ("js", ["node", str(js_bin)]),
        ("wasm-gc", ["moonrun", str(wasm_bin)]),
        ("native", [str(nat_bin)]),
    ]
    workloads = [
        ("two_loop", "steady", "7 nodes / 8 links (steady H-W)"),
        ("hanoi", "steady", "32 nodes / 34 links (steady H-W)"),
        ("net1", "quality", "11 nodes / 24h EPS + 5m Cl quality"),
        ("grid_10x10", "steady", "101 nodes / 181 links (Sparse MD LU + PRV)"),
        ("grid_32x32", "steady", "1025 nodes / 1985 links (Cached MD LU + PRV)"),
    ]
    print("Release end-to-end process latency (median of 5 runs, includes parse + solve + audit + JSON):")
    print(f"{'Workload':14s} | {'Description':44s} | {'JS (ms)':>9s} | {'Wasm-GC':>9s} | {'Native':>9s}")
    print("-" * 97)
    for wname, mode, desc in workloads:
        vals = {b: bench_one(cmd, wname, mode, runs=5) for b, cmd in backends}
        print(f"{wname:14s} | {desc:44s} | {vals['js']:9.2f} | {vals['wasm-gc']:9.2f} | {vals['native']:9.2f}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
