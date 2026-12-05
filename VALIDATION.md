# Validation & Verification Report (`VALIDATION.md`)

This document records the reproducible verification matrix, numerical accuracy evidence, release performance benchmarks, package integrity gates, and compatibility boundaries for **`lxran0813/epanet` (`moonbit-epanet`) `v0.6.0`**.

---

## 1. Verified Toolchain & Environment

- **MoonBit Compiler**: `moonc >= 1.0.0-rc1` (enforced by [`tools/check-moonc-version.py`](tools/check-moonc-version.py); verified locally on `moonc v1.0.0-rc1+3c0520448` / `moon 0.1.20261126` and in GitHub Actions `ubuntu-24.04` CI).
- **Compilation Backends**: JavaScript (`js`), WebAssembly GC (`wasm-gc`), and Native (`native`) — all checked, tested, and built with `--deny-warn` and zero warnings.
- **External Offline Oracles (CI & Local Dev Only — Never Linked or Bundled)**:
  - **Official US EPA / OpenWaterAnalytics EPANET 2.2 C Engine**: invoked via `wntr==1.5.0` (`ENepanet(version=2.2)`, Revised BSD-3-Clause) in [`verification/verify_epanet22.py`](verification/verify_epanet22.py).
  - **Independent Python + NumPy Direct Newton-Raphson Solver**: [`verification/verify_oracle.py`](verification/verify_oracle.py) (`numpy`, BSD-3-Clause).
- **Runtime Dependencies**: Zero third-party dependencies (`moonbitlang/core` only).

---

## 2. Head-to-Head Verification vs Official US EPA / OWA EPANET 2.2 C Engine

[`verification/verify_epanet22.py`](verification/verify_epanet22.py) runs every example `.inp` network directly through the official compiled EPANET 2.2 C shared library (`ENepanet(version=2.2)`) and compares nodal heads, link flows, delivered demands (for PDA), and water-quality concentrations across every reported timestep against `moonbit-epanet`:

```bash
python3 verification/verify_epanet22.py
```

| Benchmark (`.inp`) | Mode & Features Exercised | Steps | Max `|dH|` vs EPANET 2.2 C | Max `|dQ|` vs EPANET 2.2 C | Max `|dDem|` / `|dC|` vs EPANET 2.2 C | Gate Status |
| --- | --- | :---: | :---: | :---: | :---: | :---: |
| `examples/two_loop.inp` | Steady H-W DDA (`CMH`) | 1 | `2.915e-03 m` (`<= 5e-3`) | `7.152e-03 CMH` | `max|dDem| = 1.42e-14` | **PASS** |
| `examples/prv_darcy.inp` | Steady D-W + Active `PRV` + `CV` (`LPS`) | 1 | `5.173e-02 m` (`<= 7e-2`)\* | `2.859e-03 LPS` | `max|dDem| = 0.00e+00` | **PASS** |
| `examples/pda_gpv.inp` | Steady Wagner `PDA` (`54.3%`) + `GPV` (`LPS`) | 1 | `3.982e-04 m` (`<= 2e-3`) | `3.054e-03 LPS` | `max|dDem| = 2.31e-03 LPS` | **PASS** |
| `examples/net1.inp` | 24h EPS + Tank `[CONTROLS]` + 5m Cl + Sherwood Wall (`GPM`) | 25 | `8.146e-03 ft` (`<= 2e-2`) | `5.254e-02 GPM` | `max|dC| = 0.0080 mg/L` (`<= 0.02`) | **PASS** |
| `examples/rules_tariff.inp` | 12h EPS + Compound `[RULES]` (`RULE TIMESTEP`) + `VolCurve` + TOU | 13 | `2.939e-04 m` (`<= 5e-3`) | `4.685e-04 LPS` | — | **PASS** |
| `examples/tank_mixing.inp` | 8h EPS + All 4 `[MIXING]` (`MIXED`/`2COMP`/`FIFO`/`LIFO`) + `[SOURCES]` | 9 | `2.506e-05 m` (`<= 1e-3`) | `4.196e-05 LPS` | `max|dC| = 0.0093 mg/L` (`<= 0.02`) | **PASS** |
| `examples/multi_zone.inp` | 12h Multi-Zone EPS + `2COMP`/`FIFO`/`Overflow` + `PRV`/`GPV`/`CV` + `[RULES]` + `[SOURCES]` | 13 | `2.000e-03 m` (`<= 1e-2`) | `1.353e-02 LPS` | `max|dC| = 0.0133 mg/L` (`<= 0.03`) | **PASS** |

\* **Note on `prv_darcy` (`0.052 m` difference)**: Official EPANET 2.2 C uses the explicit Swamee-Jain approximation for Darcy-Weisbach turbulent friction factor, whereas `moonbit-epanet` solves the exact implicit Colebrook-White equation to `1e-13` via Newton iteration with exact analytical `df/dRe` (verified to `2.13e-14 m` against the independent Python+NumPy Colebrook-White oracle below).

---

## 3. Independent Python + NumPy Direct Newton-Raphson Oracle & 3-Backend Parity

[`verification/verify_oracle.py`](verification/verify_oracle.py) independently solves the nonlinear hydraulic conservation equations with `numpy.linalg.solve` (finite-difference Jacobian + backtracking line search) and verifies exact cross-backend parity across compiled `js`, `wasm-gc`, and `native` release binaries, plus verbatim OSI Apache-2.0 `LICENSE` integrity:

```bash
python3 verification/verify_oracle.py
```

| Benchmark | Nodes / Links | Model / Units | GGA Iters | Max `|dH|` vs Python+NumPy | Max `|dQ|` vs Python+NumPy | Cross-Backend Drift (`js`/`wasm-gc`/`native`) | Audit Certified |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `two_loop` | 7 / 8 | H-W DDA / `CMH` | 5 | `9.095e-13 m` | `7.503e-12 CMH` | `max|dH| = 2.274e-13 m` | Yes |
| `three_reservoir` | 4 / 3 | D-W DDA / `LPS` | 8 | `2.842e-14 m` | `5.684e-14 LPS` | `max|dH| = 0.000e+00 m` | Yes |
| `prv_darcy` | 6 / 6 | D-W DDA + PRV/CV / `LPS` | 4 | `2.132e-14 m` | `1.847e-13 LPS` | `max|dH| = 1.421e-14 m` | Yes |
| `net1` (t=0) | 11 / 13 | H-W DDA / `GPM` | 5 | `2.274e-13 ft` | `2.256e-10 GPM` | `max|dH| = 5.684e-13 ft` | Yes |
| `hanoi` | 32 / 34 | H-W DDA / `CMH` | 6 | `5.187e-13 m` | `6.366e-11 CMH` | `max|dH| = 7.532e-13 m` | Yes |
| `pda_gpv` | 5 / 4 | Wagner PDA + GPV / `LPS` | 6 | `1.279e-13 m` | `3.291e-13 LPS` | `max|dH| = 7.105e-15 m` | Yes |
| `grid_10x10` | 101 / 181 | Sparse MD LU + PRV / `LPS` | 5 | `1.677e-12 m` | `5.515e-11 LPS` | `max|dH| = 5.649e-12 m` | Yes |
| `grid_32x32` | 1,025 / 1,985 | Cached MD LU + PRV / `LPS` | 7 | `mass_err = 8.932e-10` | certified | `max|dH| = 4.968e-11 m` | Yes |
| `tank_mixing` (t=5h) | 13 / 12 | 4 `[MIXING]` models / `LPS` | — | `MIXED = 0.976` (`ref = 0.976`) | `LIFO(2.000) > 2COMP(1.420) > MIXED(0.976) > FIFO(0.000)` | `max|dC| = 2.331e-15` | Yes |

---

## 4. Test Suite Coverage (124 Tests Across All 3 Backends)

All **124 tests** pass on `js`, `wasm-gc`, and `native` under `--deny-warn`:

| Test File | Scope |
| --- | --- |
| `units_test.mbt` & `units_and_physics_test.mbt` | Exact US/SI conversions, **10-unit-system physical invariance** (`CFS`/`GPM`/`MGD`/`IMGD`/`AFD`/`LPS`/`LPM`/`MLD`/`CMH`/`CMD`), Hazen-Williams / Darcy-Weisbach / Chezy-Manning, all pump curves, affinity scaling, all valve states |
| `inp_parser_test.mbt` & `boundaries_and_diagnostics_test.mbt` | Strict 1-based line-number diagnostics, `to_inp` round-trip canonicalization, malformed syntax, disconnected networks, zero-demand & flow-reversal stability, tank overflow, 3-reservoir Trace partition of unity (`100%`), roughness-correlation wall kinetics |
| `invariants_wbtest.mbt` | White-box invariants: Sparse MD LU vs dense LU equivalence, analytical `df/dRe` vs central finite difference, Sherwood mass-transfer `kf` limits (turbulent/laminar/stagnant), exact RK4 vs closed-form reaction decay |
| `hydraulics_test.mbt` & `solver_test.mbt` | Core GGA convergence, augmented PRV/PSV Lagrange enforcement, virtual-link Wagner PDA, emitter flow |
| `eps_quality_test.mbt` & `extensions_test.mbt` & `epanet22_full_test.mbt` | Event-driven EPS, `VolCurve` & `Overflow`, compound `[RULES]` & `RULE TIMESTEP`, `[ENERGY]` TOU tariffs, all 4 `[MIXING]` models, all 4 `[SOURCES]` modes, full `[REACTIONS]` kinetics, `[TIMES] STATISTIC`, 1,025-node `grid_32x32` |
| `audit_svg_test.mbt` & `comprehensive_domain_test.mbt` | Independent `AuditCertificate`, Fire-Flow binary search, N-1 contingency ranking, snapshot diff, XML-escaped SVG/HTML/`.rpt` exporters, `DAMPLIMIT`/`HEADERROR`/`FLOWCHANGE`, multi-category `[DEMANDS]` |
| `README.mbt.md` | 4 executable `mbt check` documentation tests verifying public API examples stay compiled and accurate |

---

## 5. Release Performance Benchmarks

Measured via [`tools/bench_perf.py`](tools/bench_perf.py) (median of 5 end-to-end release CLI process invocations per workload, including full `.inp` parse, GGA/EPS/Quality solve, conservation audit, and JSON serialization):

| Workload | Network Scale & Physics | JS Release (ms) | Wasm-GC Release (ms) | Native Release (ms) |
| --- | --- | :---: | :---: | :---: |
| `two_loop` | 7 nodes / 8 links (steady H-W) | `73.25` | `53.54` | `12.51` |
| `hanoi` | 32 nodes / 34 links (steady H-W) | `79.65` | `57.41` | `13.29` |
| `net1` | 11 nodes / 24h EPS + 5m Cl quality | `132.63` | `124.62` | `23.42` |
| `grid_10x10` | 101 nodes / 181 links (Sparse MD LU + PRV) | `108.08` | `76.92` | `18.01` |
| `grid_32x32` | 1,025 nodes / 1,985 links (Cached MD LU + PRV) | `344.18` | `292.71` | `466.69` |

---

## 6. Consumer, Packaging & License Gates

Every push and pull request enforces four additional production-readiness gates in [`.github/workflows/ci.yml`](.github/workflows/ci.yml):

1. **Compiler Floor Gate ([`tools/check-moonc-version.py`](tools/check-moonc-version.py))**: Enforces `moonc >= 1.0.0-rc1`.
2. **Mooncakes Package & 9-Mutant Gate ([`tools/verify-package.py`](tools/verify-package.py) + [`tools/ci-package.py`](tools/ci-package.py))**: Builds the publishable `.zip` via `moon package --list`, verifies every MoonBit source & required doc matches the working tree byte-for-byte, confirms the verbatim official OSI Apache-2.0 `LICENSE` SHA-256 (`cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30`), and tests that 9 adversarial mutated archives (missing required files, altered `LICENSE`, stale sources, path traversal, `_build/` leakage, credentials leakage, symlink entries, duplicate names, corrupted ZIP) are all rejected.
3. **Hardened CLI Consumer Contract ([`tools/ci-consumers.py`](tools/ci-consumers.py))**: 23 real subprocess checks exercising versioned `"schema": "moonbit.epanet.v1"` envelopes, `validate`, `diff`, `--stdin` / `-`, `--out` + `--exclusive` atomic sibling-temp hardlink publish (rejecting overwrite of existing files without clobbering), UTF-8 BOM stripping, invalid UTF-8 rejection, Unicode/CJK directory paths, cross-CWD invocation, and deterministic error exit codes.
4. **Standalone External Public-Package Consumer ([`examples/public_consumer`](examples/public_consumer) via [`tools/ci-public-consumer.py`](tools/ci-public-consumer.py))**: Compiles and executes an external MoonBit module importing `"lxran0813/epanet@0.6.0"` inside an isolated temporary `moon work` workspace across `js`, `wasm-gc`, and `native`, verifying byte-identical outputs (`steps=13`, `hyd=14`, `svg=4879B`, `html=19728B`, `rpt=4180B`).

---

## 7. Explicit Compatibility Boundaries

- **In Scope (Complete EPANET 2.2 Core Standard)**: All 10 US/SI unit systems; `H-W`, `D-W`, `C-M`; `DDA` & Wagner `PDA`; constant-power / 1-pt / 3-pt / piecewise pumps with speed patterns & variable efficiency curves; `PRV`/`PSV`/`PBV`/`FCV`/`TCV`/`GPV`/`CV`; emitters; multi-category `[DEMANDS]`; cylindrical, `VolCurve`, and `Overflow` tanks; `[CONTROLS]` & compound `[RULES]` with `RULE TIMESTEP`; `[ENERGY]` TOU tariffs & demand charges; event-driven EPS & `[TIMES] STATISTIC`; single-species Lagrangian Water Quality (`AGE`, `CHEMICAL`, `TRACE`), Sherwood boundary-layer mass-transfer wall kinetics, all 4 `[MIXING]` models (`MIXED`, `2COMP`, `FIFO`, `LIFO`), all 4 `[SOURCES]` modes (`CONCEN`, `MASS`, `FLOWPACED`, `SETPOINT`), and full `[REACTIONS]` kinetics.
- **Explicit Numerical Refinement**: Darcy-Weisbach turbulent friction uses exact implicit Colebrook-White (`1e-13`) with analytical `df/dRe` rather than EPANET 2.2's Swamee-Jain approximation; active `PRV`/`PSV` valves use an exact augmented Lagrange multiplier block rather than penalty conductance.
- **Outside EPANET 2.2 Scope**: Multi-species chemical reaction networks (**EPANET-MSX**, a separate extension standard), elastic transient water hammer (Method of Characteristics), and interactive desktop GIS/GUI editors.
