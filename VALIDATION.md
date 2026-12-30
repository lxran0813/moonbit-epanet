# Validation & Verification Report (`VALIDATION.md`)

This document records the reproducible verification matrix, numerical accuracy evidence, release performance benchmarks, package integrity gates, and compatibility boundaries for **`lxran0813/epanet` (`moonbit-epanet`) `v0.8.4`**.

---

## 1. Verified Toolchain & Environment

- **MoonBit Compiler**: `moonc >= 1.0.0-rc3` (enforced by [`tools/check-moonc-version.py`](tools/check-moonc-version.py); verified locally and in GitHub Actions `ubuntu-24.04` CI on `moonc v1.0.0-rc3+59b6157b9` / `moon 0.1.20261218`).
- **Compilation Backends**: JavaScript (`js`), WebAssembly GC (`wasm-gc`), and Native (`native`) — all checked, tested (both debug and `--release`), and built with `--deny-warn` and zero warnings.
- **External Offline Oracles (CI & Local Dev Only — Never Linked or Bundled)**:
  - **Official US EPA / OpenWaterAnalytics EPANET 2.2 C Engine**: invoked via `wntr==1.5.0` (`ENepanet(version=2.2)`, Revised BSD-3-Clause) in [`verification/verify_epanet22.py`](verification/verify_epanet22.py) (**20 head-to-head scenarios**).
  - **Independent Python + NumPy Direct Newton-Raphson Solver**: [`verification/verify_oracle.py`](verification/verify_oracle.py) (`numpy`, BSD-3-Clause).
- **Runtime Dependencies**: Zero third-party dependencies (`moonbitlang/core` only).

---

## 2. Head-to-Head Verification vs Official US EPA / OWA EPANET 2.2 C Engine (20 Scenarios)

[`verification/verify_epanet22.py`](verification/verify_epanet22.py) runs all **7 example `.inp` benchmarks** plus **13 targeted EPANET 2.2 C conformance scenarios** directly through the official compiled EPANET 2.2 C shared library (`ENepanet(version=2.2)`) and compares nodal heads, link flows, delivered demands, and water-quality concentrations across every reported timestep against `moonbit-epanet`:

```bash
python3 verification/verify_epanet22.py
```

### 2.1 Core Example `.inp` Benchmarks (7/7 PASS)

| Benchmark (`.inp`) | Mode & Features Exercised | Steps | Max `|dH|` vs EPANET 2.2 C | Max `|dQ|` vs EPANET 2.2 C | Max `|dDem|` / `|dC|` vs EPANET 2.2 C | Status |
| --- | --- | :---: | :---: | :---: | :---: | :---: |
| `examples/two_loop.inp` | Steady H-W DDA (`CMH`) | 1 | `2.915e-03 m` (`<= 5e-3`) | `7.152e-03 CMH` | `max|dDem| = 1.42e-14` | **PASS** |
| `examples/prv_darcy.inp` | Steady D-W + Active `PRV` + `CV` (`LPS`) | 1 | `5.173e-02 m` (`<= 7e-2`)\* | `2.859e-03 LPS` | `max|dDem| = 0.00e+00` | **PASS** |
| `examples/pda_gpv.inp` | Steady Wagner `PDA` (`54.3%`) + `GPV` (`LPS`) | 1 | `3.982e-04 m` (`<= 2e-3`) | `3.054e-03 LPS` | `max|dDem| = 2.31e-03 LPS` | **PASS** |
| `examples/net1.inp` | 24h EPS + Tank `[CONTROLS]` + 5m Cl + Sherwood Wall (`GPM`) | 25 | `8.146e-03 ft` (`<= 2e-2`) | `5.254e-02 GPM` | `max|dC| = 0.0080 mg/L` (`<= 0.02`) | **PASS** |
| `examples/rules_tariff.inp` | 12h EPS + Compound `[RULES]` (`RULE TIMESTEP`) + `VolCurve` + TOU | 13 | `2.939e-04 m` (`<= 5e-3`) | `4.685e-04 LPS` | — | **PASS** |
| `examples/tank_mixing.inp` | 8h EPS + All 4 `[MIXING]` (`MIXED`/`2COMP`/`FIFO`/`LIFO`) + `[SOURCES]` | 9 | `2.506e-05 m` (`<= 1e-3`) | `4.196e-05 LPS` | `max|dC| = 0.0093 mg/L` (`<= 0.02`) | **PASS** |
| `examples/multi_zone.inp` | 12h Multi-Zone EPS + `2COMP`/`FIFO`/`Overflow` + `PRV`/`GPV`/`CV` + `[RULES]` | 13 | `2.000e-03 m` (`<= 1e-2`) | `1.353e-02 LPS` | `max|dC| = 0.0133 mg/L` (`<= 0.03`) | **PASS** |

### 2.2 Targeted EPANET 2.2 Conformance Regression Matrix (13/13 PASS)

| Scenario | EPANET 2.2 Mechanism Verified | Max `|dH|` | Max `|dQ|` | Max `|dC|` | Status |
| --- | --- | :---: | :---: | :---: | :---: |
| `cm_chezy_manning` | Chezy-Manning (`C-M`) headloss + minor loss | `1.258e-02 m` | `1.542e-04 LPS` | — | **PASS** |
| `psv_deadend_open` | Dead-end `PSV` staying `OPEN` without singular decoupling | `2.020e-03 m` | `4.531e-07 LPS` | — | **PASS** |
| `pbv_active_and_rev` | Active `PBV` exact Lagrange head break (zero extra minor loss) | `4.962e-04 m` | `8.342e-05 LPS` | — | **PASS** |
| `pbv_forced_open` | `[STATUS] OPEN` on `PBV` bypassing setting to minor loss | `5.045e-05 m` | `1.211e-12 LPS` | — | **PASS** |
| `tcv_active_minor` | Active `TCV` using setting `K` only (not `setting + minor_loss`) | `4.120e-04 m` | `9.734e-13 LPS` | — | **PASS** |
| `tcv_forced_open` | `[STATUS] OPEN` on `TCV` switching to `minor_loss` only | `4.120e-04 m` | `9.734e-13 LPS` | — | **PASS** |
| `pump_power_sg_spd` | Constant-power pump `SPEED^3` affinity & `SG` head invariance | `2.086e-04 m` | `2.132e-14 LPS` | — | **PASS** |
| `controls_pswitch` | Immediate in-step junction pressure switch (`pswitch`) + `AT CLOCKTIME` | `6.194e-03 m` | `1.424e-03 LPS` | — | **PASS** |
| `quality_age_trace` | `QUALITY TRACE` across looped two-reservoir network | `2.673e-04 m` | `4.189e-03 LPS` | `0.0168 %` | **PASS** |
| `sources_all4_pat` | All 4 `[SOURCES]` modes isolated from `[OPTIONS] Pattern` | `2.886e-03 m` | `2.116e-12 LPS` | `0.0000 mg/L` | **PASS** |
| `wall_order0_si` | `ORDER WALL 0` volumetric `mg/(L*day)` conversion | `7.287e-04 m` | `2.984e-13 LPS` | `0.0077 mg/L` | **PASS** |
| `roughcorr_dw_si` | Darcy-Weisbach `ROUGHNESS CORRELATION` (`ln(D/e)`) | `2.697e-02 m`\* | `1.101e-13 LPS` | `0.0036 mg/L` | **PASS** |
| `res_mass_minvol` | Reservoir `MASS` source + cylindrical tank `MinVol > 0` mixing | `9.343e-05 m` | `2.383e-02 LPS` | `0.0002 mg/L` | **PASS** |

\* **Note on Darcy-Weisbach (`prv_darcy`, `roughcorr_dw_si`)**: Official EPANET 2.2 C uses the explicit Swamee-Jain approximation for turbulent friction factor, whereas `moonbit-epanet` solves the exact implicit Colebrook-White equation to `1e-13` via Newton iteration with exact analytical `df/dRe` (verified to `1.42e-14 m` against the independent Python+NumPy Colebrook-White oracle below).

---

## 3. Independent Python + NumPy Direct Newton-Raphson Oracle & 3-Backend Parity

[`verification/verify_oracle.py`](verification/verify_oracle.py) independently solves the nonlinear hydraulic conservation equations with `numpy.linalg.solve` (finite-difference Jacobian + backtracking line search) and verifies cross-backend parity across compiled `js`, `wasm-gc`, and `native` release binaries, plus verbatim OSI Apache-2.0 `LICENSE` integrity:

```bash
python3 verification/verify_oracle.py
```

| Benchmark | Nodes / Links | Model / Units | GGA Iters | Max `|dH|` vs Python+NumPy | Max `|dQ|` vs Python+NumPy | Cross-Backend Drift (`js`/`wasm-gc`/`native`) | Audit Certified |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `two_loop` | 7 / 8 | H-W DDA / `CMH` | 5 | `9.095e-13 m` | `7.503e-12 CMH` | `max|dH| = 2.274e-13 m` | Yes |
| `three_reservoir` | 4 / 3 | D-W DDA / `LPS` | 8 | `2.842e-14 m` | `5.684e-14 LPS` | `max|dH| = 0.000e+00 m` | Yes |
| `prv_darcy` | 6 / 6 | D-W DDA + PRV/CV / `LPS` | 4 | `1.421e-14 m` | `8.527e-14 LPS` | `max|dH| = 1.421e-14 m` | Yes |
| `net1` (t=0) | 11 / 13 | H-W DDA / `GPM` | 5 | `2.274e-13 ft` | `2.256e-10 GPM` | `max|dH| = 5.684e-13 ft` | Yes |
| `hanoi` | 32 / 34 | H-W DDA / `CMH` | 6 | `5.187e-13 m` | `6.366e-11 CMH` | `max|dH| = 7.532e-13 m` | Yes |
| `pda_gpv` | 5 / 4 | Wagner PDA + GPV / `LPS` | 6 | `1.279e-13 m` | `3.291e-13 LPS` | `max|dH| = 7.105e-15 m` | Yes |
| `grid_10x10` | 101 / 181 | Flat SPA MD LU + PRV / `LPS` | 5 | `1.954e-12 m` | `5.701e-11 LPS` | `max|dH| = 1.371e-12 m` | Yes |
| `grid_32x32` | 1,025 / 1,985 | Flat SPA MD LU + PRV / `LPS` | 7 | `mass_err = 8.910e-10` | certified | `max|dH| = 1.700e-11 m` | Yes |
| `tank_mixing` (t=5h) | 13 / 12 | 4 `[MIXING]` models / `LPS` | — | `MIXED = 0.976` (`ref = 0.976`) | `LIFO(2.000) > 2COMP(1.420) > MIXED(0.976) > FIFO(0.000)` | `max|dC| = 2.331e-15` | Yes |

---

## 4. Test Suite Coverage (143 Tests Across All 3 Backends)

All **143 tests** pass on `js`, `wasm-gc`, and `native` in both debug and `--release` modes under `--deny-warn`:

| Test File | Scope |
| --- | --- |
| `units_test.mbt` & `units_and_physics_test.mbt` | Exact US/SI conversions, **10-unit-system physical invariance** (`CFS`/`GPM`/`MGD`/`IMGD`/`AFD`/`LPS`/`LPM`/`MLD`/`CMH`/`CMD`), H-W / D-W / C-M, all pump curves, affinity scaling, all valve states |
| `inp_parser_test.mbt` & `boundaries_and_diagnostics_test.mbt` | Strict 1-based line-number diagnostics, `to_inp` round-trip canonicalization, malformed syntax, disconnected networks, zero-demand & flow-reversal stability, tank overflow, 3-reservoir Trace partition of unity (`100%`), roughness-correlation wall kinetics |
| `invariants_wbtest.mbt` | White-box invariants: Flat SPA Sparse MD LU vs dense LU equivalence, analytical `df/dRe` vs central finite difference, Sherwood mass-transfer `kf` limits (turbulent/laminar/stagnant), exact RK4 vs closed-form reaction decay |
| `hydraulics_test.mbt` & `solver_test.mbt` | Core GGA convergence, augmented PRV/PSV/PBV Lagrange enforcement, virtual-link Wagner PDA, emitter flow |
| `eps_quality_test.mbt` & `extensions_test.mbt` & `epanet22_full_test.mbt` | Event-driven EPS, `VolCurve` & `Overflow`, compound `[RULES]` & `RULE TIMESTEP`, `[ENERGY]` TOU tariffs, all 4 `[MIXING]` models, all 4 `[SOURCES]` modes, full `[REACTIONS]` kinetics, `[TIMES] STATISTIC`, 1,025-node `grid_32x32` |
| `audit_svg_test.mbt` & `comprehensive_domain_test.mbt` | Independent fail-closed `AuditCertificate` (rejecting empty results, NaN/Inf, closed-link leakage, missing pump/GPV curves), Fire-Flow binary search, N-1 contingency ranking, snapshot diff, XML-escaped SVG/HTML/`.rpt` exporters, UTF-8 BOM stripping & strict fail-closed rejection of unknown/conflicting directives across `[OPTIONS]`/`[TIMES]`/`[REACTIONS]`/`[ENERGY]`/`[TANKS]`/`[PUMPS]`/`[COORDINATES]`, dead-end `PSV`/`PRV`/`FCV`, forward/reverse/open `PBV`, active/open `TCV`, `POWER` `SPEED^3`+`SG`, `0%`-origin efficiency curves, `CHECKFREQ`/`MAXCHECK`, `MinVol`, Reservoir `MASS`, `ORDER WALL 0`, `ROUGHNESS CORRELATION` `ln(D/e)`, `IS ABOVE`/`IS BELOW` rules, in-step junction `pswitch`, `to_inp` `Start Clocktime`/`AVERAGED` round-trip, topological short-pipe Lagrangian transport, flat SPA saddle-point LU |
| `README.mbt.md` | 4 executable `mbt check` documentation tests verifying public API examples stay compiled and accurate |

---

## 5. Release Performance Benchmarks (Flat SPA Sparse LU)

Measured via [`tools/bench_perf.py`](tools/bench_perf.py) (median of 5 end-to-end release CLI process invocations per workload, including full `.inp` parse, GGA/EPS/Quality solve, conservation audit, and JSON serialization):

| Workload | Network Scale & Physics | JS Release (ms) | Wasm-GC Release (ms) | Native Release (ms) |
| --- | --- | :---: | :---: | :---: |
| `two_loop` | 7 nodes / 8 links (steady H-W) | `69.61` | `50.87` | `10.79` |
| `hanoi` | 32 nodes / 34 links (steady H-W) | `79.10` | `51.80` | `10.74` |
| `net1` | 11 nodes / 24h EPS + 5m Cl quality | `132.61` | `119.60` | `21.87` |
| `grid_10x10` | 101 nodes / 181 links (Flat SPA MD LU + PRV) | `112.28` | `72.75` | `14.71` |
| `grid_32x32` | 1,025 nodes / 1,985 links (Flat SPA MD LU + PRV) | `290.11` | `237.36` | **`87.40`** |

> Replacing the hash-map inner elimination loop in `solve_sparse_lu_with_perm` with an `O(1)` flat sparse-accumulator (SPA) workspace accelerated 1,025-node `grid_32x32` Native release execution by **5.34×** (`466.69 ms` → `87.40 ms`) while also cutting Wasm-GC (`292.71 ms` → `237.36 ms`) and JS (`344.18 ms` → `290.11 ms`) latencies.

---

## 6. Consumer, Packaging & License Gates

Every push and pull request enforces four additional production-readiness gates in [`.github/workflows/ci.yml`](.github/workflows/ci.yml):

1. **Compiler Floor Gate ([`tools/check-moonc-version.py`](tools/check-moonc-version.py))**: Enforces `moonc >= 1.0.0-rc3`.
2. **Mooncakes Package & 9-Mutant Gate ([`tools/verify-package.py`](tools/verify-package.py) + [`tools/ci-package.py`](tools/ci-package.py))**: Builds the publishable `.zip` via `moon package --list`, verifies every MoonBit source & required doc matches the working tree byte-for-byte, confirms the verbatim official OSI Apache-2.0 `LICENSE` SHA-256 (`cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30`) and `.moonignore` exclusion of `verification/`, and tests that 9 adversarial mutated archives are all rejected.
3. **Hardened CLI Consumer Contract ([`tools/ci-consumers.py`](tools/ci-consumers.py))**: **26 real subprocess checks** exercising versioned `"schema": "moonbit.epanet.v1"` envelopes, `validate`, `diff`, `--stdin` (both standalone and with `-`), `--out` + `--exclusive` atomic sibling-temp hardlink publish, UTF-8 BOM stripping, invalid UTF-8 rejection, Unicode/CJK directory paths, cross-CWD invocation, and deterministic error exit codes (including `rpt` JSON error detection).
4. **Standalone External Public-Package Consumer ([`examples/public_consumer`](examples/public_consumer) via [`tools/ci-public-consumer.py`](tools/ci-public-consumer.py))**: Compiles and executes an external MoonBit module importing `"lxran0813/epanet@0.8.4"` inside an isolated temporary `moon work` workspace across `js`, `wasm-gc`, and `native` (`steps=13`, `hyd=14`, `svg=4879B`, `html~19.7KB`, `rpt~4.2KB`).

---

## 7. Explicit Compatibility Boundaries

- **In Scope (Complete EPANET 2.2 Core Standard)**: All 10 US/SI unit systems; `H-W`, `D-W`, `C-M`; `DDA` & Wagner `PDA`; constant-power (`SPEED^3`) / 1-pt / 3-pt / piecewise pumps with speed patterns & variable efficiency curves; `PRV`/`PSV`/`PBV`/`FCV`/`TCV`/`GPV`/`CV` (active, forced open, closed, reversal); emitters; multi-category `[DEMANDS]`; cylindrical (`MinVol`), `VolCurve`, and `Overflow` tanks; `[CONTROLS]` (including immediate in-step junction `pswitch` & `AT CLOCKTIME`) & compound `[RULES]` (`IS ABOVE`/`IS BELOW`, `RULE TIMESTEP`); `[ENERGY]` TOU tariffs & demand charges; event-driven EPS & `[TIMES] STATISTIC`; single-species Lagrangian Water Quality (`AGE`, `CHEMICAL`, `TRACE`), Sherwood boundary-layer mass-transfer wall kinetics, all 4 `[MIXING]` models (`MIXED`, `2COMP`, `FIFO`, `LIFO`), all 4 `[SOURCES]` modes (`CONCEN`, `MASS` incl. reservoirs, `FLOWPACED`, `SETPOINT`), and full `[REACTIONS]` kinetics (incl. `ORDER WALL 0` & D-W `ROUGHNESS CORRELATION`).
- **Explicit Numerical Refinement**: Darcy-Weisbach turbulent friction uses exact implicit Colebrook-White (`1e-13`) with analytical `df/dRe` rather than EPANET 2.2's Swamee-Jain approximation; active `PRV`/`PSV`/`PBV` valves use exact augmented Lagrange multiplier blocks rather than penalty conductance.
- **Outside EPANET 2.2 Scope**: Multi-species chemical reaction networks (**EPANET-MSX**, a separate extension standard), elastic transient water hammer (Method of Characteristics), and interactive desktop GIS/GUI editors.
