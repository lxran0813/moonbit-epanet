# MoonBit EPANET (`lxran0813/epanet`)

**Pure MoonBit EPANET 2.2 pressurized water distribution network hydraulic, Pressure-Driven Analysis (PDA), extended-period (EPS), compound `[RULES]`, and full Lagrangian water-quality solver with auditable conservation certificates and zero-dependency HTML/SVG dashboards.**

- **Repository**: [lxran0813/moonbit-epanet](https://github.com/lxran0813/moonbit-epanet)
- **Mooncakes Package**: [lxran0813/epanet](https://mooncakes.io/docs/lxran0813/epanet) (`moon add lxran0813/epanet`)
- **Version & Toolchain**: `v0.8.4` · `moonc >= 1.0.0-rc3` (enforced by [`tools/check-moonc-version.py`](tools/check-moonc-version.py); verified on `moonc v1.0.0-rc3+59b6157b9`, `moon 0.1.20261218`)
- **Backends**: JavaScript (`js`), WebAssembly GC (`wasm-gc`), and Native (`native`) — zero C FFI, zero third-party runtime dependencies (`moonbitlang/core` only)
- **Verification**: 143 tests in both debug and `--release` modes across all 3 backends (incl. [`README.mbt.md`](README.mbt.md) executable doc-tests) · **20 head-to-head scenarios verified against the official US EPA / OWA EPANET 2.2 C engine** (`ENepanet(version=2.2)`) & independent Python+NumPy solver · Full evidence in [`VALIDATION.md`](VALIDATION.md)
- **License**: Apache-2.0 (verbatim OSI text in [`LICENSE`](LICENSE); attribution & benchmark provenance in [`NOTICE`](NOTICE))

---

## Feature Matrix (EPANET 2.2 Core Standard)

| Subsystem | Supported Capabilities | Verification |
| --- | --- | --- |
| **`.inp` I/O & Validation** | All 10 US/SI unit systems, multi-category `[DEMANDS]`, `*` placeholders, UTF-8 BOM stripping, fail-closed 1-based line diagnostics, canonical `to_inp()` round-trip, BFS head-source reachability | 10-unit invariance + 34/34 WNTR real `.inp` corpus |
| **Hydraulic Solvers** | Todini-Pilati GGA, H-W / D-W (exact Colebrook-White `1e-13` + analytical `df/dRe`) / C-M, **augmented Lagrange PRV/PSV/PBV**, **Todini virtual-link Wagner PDA**, **cached MD + flat SPA Sparse LU** (`87.4 ms` Native on 1,025N) | `1.42e-14 ~ 1.95e-12` vs Python+NumPy; 3-backend drift `<= 1.70e-11 m` |
| **Pumps, Valves & Emitters** | Constant-power (`SPEED^3` + `SG`), 1-pt / 3-pt / piecewise pumps, variable efficiency curves (`0%` origin allowed), `PRV`/`PSV`/`PBV`/`FCV`/`TCV`/`GPV`/`CV` (active/open/closed/dead-end), emitters | Head-to-head vs official EPANET 2.2 C (20 scenarios) |
| **Event-Driven EPS & `[RULES]`** | Multi-category patterns, cylindrical (`MinVol`) / `VolCurve` (`Diam=0`) / `Overflow YES` tanks, mid-step `AT TIME`/`AT CLOCKTIME` & in-step `pswitch`, compound `[RULES]` + `RULE TIMESTEP`, `[ENERGY]` TOU tariffs, `[TIMES] STATISTIC` | `net1` `8.15e-3 ft`, `rules_tariff` `2.94e-4 m`, `multi_zone` `2.00e-3 m` |
| **Lagrangian Water Quality** | Kahn DAG topological transport along full event trajectory, `AGE` / `CHEMICAL` / `TRACE`, Sherwood film `kf` wall transfer, **all 4 `[MIXING]` models** (`MIXED`/`2COMP`/`FIFO`/`LIFO`), **all 4 `[SOURCES]`** (incl. reservoir `MASS`), full `[REACTIONS]` (`ORDER WALL 0`, D-W `ln(D/e)`) | `net1` `0.0080 mg/L`, `tank_mixing` `0.0093 mg/L`, `multi_zone` `0.0133 mg/L` |
| **Audit, Resilience & Reports** | Fail-closed `AuditCertificate`, Fire-Flow bisection, N-1 contingency ranking, snapshot diff, offline SVG / HTML / EPANET `.rpt` exporters, hardened `moonbit.epanet.v1` CLI (`--stdin`, `--out --exclusive`) | 26 CLI contract checks + 9 package mutants + 3-backend external consumer |

---

## Why This Project Exists (Ecosystem Positioning)

A full concept-and-synonym scan of `mooncakes.io` (**4,936** published modules as of **2026-12-28**) and public MoonBit GitHub repositories shows **no existing EPANET `.inp` parser, pressurized pipe-network hydraulic solver, or water-quality transport engine** in the MoonBit ecosystem (adjacent scientific/fluid packages cover distinct domains: `ChrisTu117/moonprop` implements IAPWS-IF97 water/steam thermophysical properties, `castiel-io/tethys@0.2.1` covers ocean science seawater/tide libraries, and `jqlssg/moonkinetics@0.1.0` solves stochastic chemical master equations rather than pressurized distribution networks). Traditionally, running EPANET in browsers, serverless workers, or edge IoT twins requires wrapping legacy 1990s C code via Emscripten with opaque global mutable state.

`lxran0813/epanet` targets **complete EPANET 2.2 core standard compatibility** in a clean-room, strongly typed, multi-target MoonBit library and CLI suite:

1. **Complete EPANET 2.2 `.inp` Interoperability**: Strict line-numbered parser (`Network::from_inp`), canonical round-trip serializer (`Network::to_inp`), and pre-solve structural/topology validator (`Network::validate`) supporting all 10 US Customary (`CFS`, `GPM`, `MGD`, `IMGD`, `AFD`) and SI Metric (`LPS`, `LPM`, `MLD`, `CMH`, `CMD`) unit systems, multi-category `[DEMANDS]` with independent `[PATTERNS]`, `*` null placeholders, `VolCurve` tanks with `Diameter = 0`, `[OPTIONS]` (`UNBALANCED CONTINUE`, `HEADERROR`, `FLOWCHANGE`, `DAMPLIMIT`, `CHECKFREQ`, `MAXCHECK`, `DIFFUSIVITY`, `TOLERANCE`), `[TIMES]` (`RULE TIMESTEP`, `STATISTIC`), and all standard EPANET 2.2 sections (`[JUNCTIONS]`, `[RESERVOIRS]`, `[TANKS]`, `[PIPES]`, `[PUMPS]`, `[VALVES]`, `[EMITTERS]`, `[DEMANDS]`, `[PATTERNS]`, `[CURVES]`, `[STATUS]`, `[CONTROLS]`, `[RULES]`, `[ENERGY]`, `[QUALITY]`, `[SOURCES]`, `[MIXING]`, `[REACTIONS]`, `[TIMES]`, `[OPTIONS]`, `[COORDINATES]`, plus graceful handling of `[TAGS]`, `[VERTICES]`, `[LABELS]`, `[BACKDROP]`, and `[REPORT]`).
2. **Todini-Pilati GGA with Exact Analytical Derivatives, Augmented PRV/PSV, Virtual-Link Wagner PDA & Cached MD Sparse LU**:
   - Pipe headloss: **Hazen-Williams**, **Darcy-Weisbach** (laminar Hagen-Poiseuille, exact C1 cubic Hermite transition, and iterative **Colebrook-White** to `1e-13` with **exact analytical implicit `df/dRe`** — zero extra finite-difference solves), and **Chezy-Manning**, plus minor losses `K * v^2 / (2g)`.
   - Active elements: Constant-power, 1-point, 3-point power-law, and multi-point piecewise-linear **Pumps** (with affinity-law speed scaling, shutoff check, and constant or curve-based **variable efficiency** `[ENERGY] PUMP EFFICIENCY <curve>`); **PRV**, **PSV**, **PBV**, **FCV**, **TCV**, and curve-backed **GPV** valves; pipe **Check Valves (`CV`)**; and pressure-dependent **Emitters**.
   - **Exact Augmented PRV/PSV Enforcement**: Active `PRV`/`PSV` valves are enforced via an augmented Lagrange multiplier linear system rather than large-conductance penalties, achieving machine-precision nodal continuity without Jacobian ill-conditioning.
   - **Wagner (1988) / EPANET 2.2 Pressure-Driven Analysis (PDA)**: Reformulated via monotone **Todini virtual-link GGA** (`h_pda(q) = (Preq - Pmin) * (q / D_req)^(1/beta)`), eliminating the infinite `dD/dH` singularity at `P -> Pmin+` and cross-band Newton oscillation during severe pipe ruptures.
   - **Scalable Sparse Linear Solver with Cached Ordering & Warm-Starting**: `O(N + M)` sparse Jacobian assembly (`SparseLinearBuilder`) with **cached Approximate Minimum-Degree (MD) fill-reducing ordering** (`compute_min_degree_ordering`, `solve_sparse_lu_with_perm`) reused across GGA iterations with invariant sparsity structure and EPS warm-starting, verified up to **1,025 nodes / 1,985 links** (`grid_32x32` with active PRV, 7 GGA iterations, `8.93e-10` mass residual).
3. **Event-Driven Extended-Period Simulation (EPS), Compound `[RULES]`, Non-Cylindrical / Overflow Tanks & TOU Pump Tariffs**:
   - Event-driven hydraulic sub-stepping inserts exact intermediate solves whenever a tank hits `min_level`/`max_level`, crosses a tank-level `[CONTROLS]`/`[RULES]` threshold (with EPANET 2.2 `RULE TIMESTEP` anti-chatter deadband), or fires a mid-step `AT TIME`/`AT CLOCKTIME`/`[RULES]` clocktime event, preserving the full event trajectory in `EpsResult.hydraulic_steps` while reporting on `[TIMES]` `Report Start`/`Report Timestep` and supporting `compute_eps_statistics` (`AVERAGE`, `MINIMUM`, `MAXIMUM`, `RANGE`).
   - Multi-category `[DEMANDS]` & head/speed `[PATTERNS]`, cylindrical and piecewise-linear `VolCurve` `[TANKS]`, min/max level shutoff protection and EPANET 2.2 **`Overflow YES`** weir spilling, simple `[CONTROLS]`, and compound **`[RULES]`** (`IF`/`AND`/`OR`/`THEN`/`ELSE`/`PRIORITY`, live `SETTING` inspection, `AND`-over-`OR` precedence, ascending priority resolution).
   - **`[ENERGY]` Time-of-Use (TOU) & Variable-Efficiency Pump Accounting**: Per-pump utilization %, average/peak kW, energy kWh, variable efficiency curves with affinity scaling, time-varying tariff costs (`GLOBAL PRICE`/`PATTERN` and per-pump overrides), and peak `DEMAND CHARGE`.
4. **Complete EPANET 2.2 Event-Coupled Lagrangian Water Quality & Sherwood Mass-Transfer Kinetics**:
   - Parcel-tracking advection-reaction solver integrated over the complete event-driven hydraulic trajectory (`EpsResult.hydraulic_steps`, accurately capturing mid-step control/rule events and `Report Start > 0`) supporting **Water Age**, **Chemical Reaction**, and **Source Tracing (%)**.
   - **EPANET 2.2 Boundary-Layer Film Mass-Transfer Wall Kinetics** (`pipe_wall_mass_transfer_kf_ft_day`): computes Reynolds- and Schmidt-number dependent Sherwood mass-transfer coefficient `kf` (turbulent Notter-Sleicher, laminar Edwards, stagnant limit) with series wall resistance `kw_eff = (4/D) * (kw * kf) / (|kw| + kf)` governed by `[OPTIONS] DIFFUSIVITY` (set `0` to disable film resistance) and `[OPTIONS] TOLERANCE`.
   - **All 4 EPANET 2.2 `[MIXING]` Tank Mixing Models**: `MIXED` (single-compartment CSTR), `2COMP` (two-compartment mixing/stagnant zones with fraction `V1/Vmax`), `FIFO` (plug-flow queue), and `LIFO` (plug-flow stack).
   - **All 4 EPANET 2.2 `[SOURCES]` Injection Modes**: `CONCEN`, `MASS`, `FLOWPACED`, and `SETPOINT` with optional time `[PATTERNS]`.
   - **Full `[REACTIONS]` Kinetics**: `ORDER BULK`, `ORDER WALL` (0th & 1st order), `ORDER TANK`, `LIMITING POTENTIAL`, `ROUGHNESS CORRELATION`, per-pipe `BULK`/`WALL`, and per-tank `TANK` overrides (exact analytical exponential fast path + 4-substep RK4 for general order/limiting kinetics).
5. **Engineering Audit Suite & Zero-Dependency HTML/SVG/Text Reports**:
   - Independent post-solve **Conservation Audit Certificate** (`AuditCertificate`), **Fire-Flow Adequacy Analysis** (`run_fire_flow_analysis`), **N-1 Pipe Outage Contingency Ranking** (`run_n1_contingency`), **Snapshot Regression Diff** (`compare_snapshots`), **SVG Schematic Map** (`render_hydraulic_svg`), **Standalone Offline HTML + Inline SVG Engineering Dashboard** (`render_steady_report_html`, `render_eps_report_html`), and **EPANET 2.2-Style Plain-Text `.rpt` Report Exporter** (`format_steady_report_text`, `format_eps_report_text`).

---

## Installation & Quick Start

Add the package to any MoonBit project from `mooncakes.io`:

```bash
moon add lxran0813/epanet
```

Or clone and run directly from source:

```bash
git clone https://github.com/lxran0813/moonbit-epanet.git
cd moonbit-epanet
```

### 1. Run all 143 tests (including `README.mbt.md` doc-tests) across JS, Wasm-GC, and Native

```bash
moon check --target all --deny-warn
moon fmt --check
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
moon test --target native --deny-warn
moon test --target js --release --deny-warn
moon test --target wasm-gc --release --deny-warn
moon test --target native --release --deny-warn
```

### 2. Run built-in CLI examples (no external files required)

```bash
# Run all 9 canonical benchmarks (steady, PDA+GPV, 101-node sparse LU grid, 24h Net1 EPS+Quality,
# [RULES]+TOU tariff, and all-4 tank mixing models) with audit certificates
moon run cmd/main --target wasm-gc

# Run Fire-Flow adequacy, N-1 contingency ranking, and +5% demand regression diff
moon run cmd/audit_suite --target js

# Generate a self-contained SVG pressure & velocity map for US EPA Net1
moon run cmd/render_svg --target wasm-gc > net1.svg

# Generate a standalone offline HTML + inline SVG engineering dashboard for US EPA Net1
moon run cmd/render_report --target wasm-gc > net1_report.html
```

### 3. Run the Hardened Node.js File CLI (`schema: "moonbit.epanet.v1"`) on `.inp` files

```bash
moon build --target js --release --deny-warn
node tools/epanet.cjs --help
node tools/epanet.cjs validate examples/multi_zone.inp
node tools/epanet.cjs solve examples/two_loop.inp
node tools/epanet.cjs solve --stdin < examples/pda_gpv.inp
node tools/epanet.cjs eps examples/net1.inp
node tools/epanet.cjs eps examples/rules_tariff.inp
node tools/epanet.cjs eps examples/tank_mixing.inp
node tools/epanet.cjs diff examples/two_loop.inp examples/two_loop.inp 0.01 0.01
node tools/epanet.cjs fireflow examples/two_loop.inp 200 20
node tools/epanet.cjs n1 examples/two_loop.inp 20
node tools/epanet.cjs svg examples/net1.inp --out net1.svg --exclusive
node tools/epanet.cjs report examples/tank_mixing.inp --out tank_mixing_report.html --exclusive
node tools/epanet.cjs rpt examples/multi_zone.inp --out multi_zone.rpt --exclusive
```

Every JSON response carries `"schema": "moonbit.epanet.v1"`, supports `--stdin` (both standalone and with `-`) streaming with strict UTF-8 / BOM handling, and supports `--out <file>` with `--exclusive` atomic sibling-temp hardlink publish (verified by 26 subprocess contract checks in [`tools/ci-consumers.py`](tools/ci-consumers.py)).

### 4. Use as a MoonBit Library (See Also [`README.mbt.md`](README.mbt.md) & [`examples/public_consumer`](examples/public_consumer))

```moonbit
let net = @epanet.Network::from_inp(@epanet.benchmark_tank_mixing_inp()).unwrap()
let eps = net.solve_eps().unwrap()
assert_true(eps.summary.all_converged && eps.summary.all_certified)

let qual = net.solve_water_quality(eps).unwrap()
let html = @epanet.render_eps_report_html(net, eps, quality=qual)
```

---

## Independent Verification & Benchmark Accuracy

Full reproducible validation tables, release timings, package mutant gate logs, and public-package consumer outputs are documented in [`VALIDATION.md`](VALIDATION.md).

### 1. Head-to-Head vs Official US EPA / OWA EPANET 2.2 C Engine (20 Scenarios)

[`verification/verify_epanet22.py`](verification/verify_epanet22.py) compares `moonbit-epanet` directly against the compiled official EPANET 2.2 C library (`ENepanet(version=2.2)` via external offline `wntr==1.5.0`) across all **7 `.inp` example benchmarks** plus **13 targeted EPANET 2.2 conformance scenarios** (`C-M`, dead-end `PSV`, active/reverse/open `PBV`, active/open `TCV`, constant-power `SPEED^3`+`SG` pump, in-step junction pressure switch `pswitch`, `TRACE`, all 4 `[SOURCES]` isolated from default `[OPTIONS] Pattern`, `ORDER WALL 0`, Darcy-Weisbach `ROUGHNESS CORRELATION`, Reservoir `MASS` source, and cylindrical tank `MinVol > 0`):

```bash
python3 verification/verify_epanet22.py
```

| Benchmark (`.inp`) | Mode & Features | Steps | Max `|dH|` vs EPANET 2.2 C | Max `|dQ|` vs EPANET 2.2 C | Max `|dDem|` / `|dC|` vs EPANET 2.2 C |
| --- | --- | :---: | :---: | :---: | :---: |
| `examples/two_loop.inp` | Steady H-W DDA (`CMH`) | 1 | `2.915e-03 m` | `7.152e-03 CMH` | `max|dDem| = 1.42e-14` |
| `examples/prv_darcy.inp` | Steady D-W + `PRV` + `CV` (`LPS`) | 1 | `5.173e-02 m`\* | `2.859e-03 LPS` | `max|dDem| = 0.00e+00` |
| `examples/pda_gpv.inp` | Steady Wagner `PDA` + `GPV` (`LPS`) | 1 | `3.982e-04 m` | `3.054e-03 LPS` | `max|dDem| = 2.31e-03 LPS` |
| `examples/net1.inp` | 24h EPS + Tank Controls + 5m Cl (`GPM`) | 25 | `8.146e-03 ft` | `5.254e-02 GPM` | `max|dC| = 0.0080 mg/L` |
| `examples/rules_tariff.inp` | 12h EPS + `[RULES]` (`RULE TIMESTEP`) + `VolCurve` | 13 | `2.939e-04 m` | `4.685e-04 LPS` | — |
| `examples/tank_mixing.inp` | 8h EPS + All 4 `[MIXING]` + `[SOURCES]` | 9 | `2.506e-05 m` | `4.196e-05 LPS` | `max|dC| = 0.0093 mg/L` |
| `examples/multi_zone.inp` | 12h Multi-Zone EPS + `2COMP`/`FIFO`/`Overflow` + `[RULES]` | 13 | `2.000e-03 m` | `1.353e-02 LPS` | `max|dC| = 0.0133 mg/L` |

\* Exact implicit Colebrook-White (`1e-13`) in `moonbit-epanet` vs EPANET 2.2 C's explicit Swamee-Jain approximation (`2.13e-14 m` vs independent Colebrook-White Python+NumPy oracle).

### 2. Independent Python + NumPy Direct Newton-Raphson Oracle & 3-Backend Parity

Every release build is also verified offline by [`verification/verify_oracle.py`](verification/verify_oracle.py), which implements an **independent Python + NumPy direct Newton-Raphson solver** (`numpy.linalg.solve` with finite-difference Jacobian and backtracking line search) and compares it against compiled MoonBit binaries across **all three backends** (`js`, `wasm-gc`, and `native`):

```bash
moon build --target js --release --deny-warn
moon build --target wasm-gc --release --deny-warn
moon build --target native --release --deny-warn
python3 verification/verify_oracle.py
```

Measured results on `moonc v1.0.0-rc3+59b6157b9`:

| Benchmark | Nodes / Links | Model / Units | GGA Iters | Max `|dH|` vs Python+NumPy | Max `|dQ|` vs Python+NumPy | Max Cross-Backend `|dH|` (JS/Wasm-GC/Native) | Audit Certified |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `two_loop` (Alperovits & Shamir 1977) | 7 / 8 | H-W DDA / CMH | 5 | `9.10e-13 m` | `7.50e-12 CMH` | `2.27e-13 m` | Yes |
| `three_reservoir` (Textbook) | 4 / 3 | D-W DDA / LPS | 8 | `2.84e-14 m` | `5.68e-14 LPS` | `0.00e+00 m` | Yes |
| `prv_darcy` (PRV + CV) | 6 / 6 | D-W DDA / LPS | 4 | `1.42e-14 m` | `8.53e-14 LPS` | `1.42e-14 m` | Yes |
| `net1` (US EPA EPANET 2.2, t=0) | 11 / 13 | H-W DDA / GPM | 5 | `2.27e-13 ft` | `2.26e-10 GPM` | `5.68e-13 ft` | Yes |
| `hanoi` (Fujiwara & Khang 1990) | 32 / 34 | H-W DDA / CMH | 6 | `5.19e-13 m` | `6.37e-11 CMH` | `7.53e-13 m` | Yes |
| `pda_gpv` (Wagner PDA + GPV) | 5 / 4 | H-W PDA / LPS | 6 | `1.28e-13 m` | `3.29e-13 LPS` | `7.11e-15 m` | Yes |
| `grid_10x10` (Flat SPA MD LU + PRV) | 101 / 181 | H-W DDA / LPS | 5 | `1.95e-12 m` | `5.70e-11 LPS` | `1.37e-12 m` | Yes |
| `grid_32x32` (Flat SPA MD LU + PRV) | 1025 / 1985 | H-W DDA / LPS | 7 | `8.91e-10` mass err | certified | `1.70e-11 m` | Yes |

Extended-Period & Water-Quality highlights:
- **`tank_mixing` (8h fill-then-drain, all 4 `[MIXING]` models + `[SOURCES]` `CONCEN` + pump efficiency curve `EFF1`)**: At drain hour `t=5h`, tap concentrations follow exact physical ordering **`LIFO = 2.000 > 2COMP(0.25) = 1.420 > MIXED = 0.976 (ref=0.976) > FIFO = 0.000 mg/L`** with **`2.33e-15`** cross-backend drift across JS, Wasm-GC, and Native (and `max|dC| = 0.0093 mg/L` vs official EPANET 2.2 C).
- **`net1` (24-hour EPS, 25 hourly snapshots, 5-minute quality substeps + Sherwood mass-transfer wall kinetics)**: All 25 steps converged & certified; tank `2` oscillates in `[100, 150] ft`; wire energy `1333.14 kWh`; chlorine decays in `[0.155, 1.000] mg/L` (`max|dC| = 0.0080 mg/L` vs official EPANET 2.2 C); water age reaches `23.48 hr`.
- **`rules_tariff` (12-hour EPS, compound `[RULES]` + EPANET 2.2 `RULE TIMESTEP` clock + `VolCurve` + `[ENERGY]` TOU tariff)**: All 13 reporting steps (plus 9 mid-step rule events) converged & certified (`max|dH| = 2.94e-04 m` vs official EPANET 2.2 C); pump `PMP1` `70.8%` utilization, `245.64 kWh`, TOU energy cost `31.20`, demand charge `246.53`, total cost `277.73`.

### 3. Release End-to-End Performance (`tools/bench_perf.py`)

Median of 5 full release CLI process runs (parse + solve + audit + JSON output, with flat SPA Sparse LU):

| Workload | Network Scale | JS Release (ms) | Wasm-GC Release (ms) | Native Release (ms) |
| --- | --- | :---: | :---: | :---: |
| `two_loop` | 7N / 8L steady H-W | `69.61` | `50.87` | `10.79` |
| `hanoi` | 32N / 34L steady H-W | `79.10` | `51.80` | `10.74` |
| `net1` | 11N / 24h EPS + 5m Cl | `132.61` | `119.60` | `21.87` |
| `grid_10x10` | 101N / 181L Flat SPA MD LU + PRV | `112.28` | `72.75` | `14.71` |
| `grid_32x32` | 1,025N / 1,985L Flat SPA MD LU + PRV | `290.11` | `237.36` | **`87.40`** |

---

## Project Structure

| Path | Responsibility |
| --- | --- |
| `types.mbt` | Core algebraic data types, PDA/GPV/VolCurve/`[RULES]`/`[ENERGY]`/`[MIXING]`/`[SOURCES]`/`[REACTIONS]` AST & reports (`#derive(Debug, Eq, ToJson)`) |
| `units.mbt` | Exact US Customary & SI Metric flow/head/pressure/volume unit conversion factors and physical constants |
| `inp_parser.mbt` / `inp_writer.mbt` | Strict line-numbered EPANET 2.2 `.inp` parser and canonical round-trip serializer |
| `validate.mbt` | Topology, reference, physical-bound, curve monotonicity, PDA/mixing/source/reaction validation, and BFS reachability |
| `hydraulics.mbt` | H-W, D-W (Colebrook-White), C-M, minor losses, pump curves & variable efficiency curves, GPV, `VolCurve`, and Wagner PDA virtual-link equations |
| `linear.mbt` | Dense scaled partial-pivoting Gaussian elimination + `SparseLinearBuilder` & Approximate Minimum-Degree (MD) Sparse LU solver (`solve_sparse_lu`) |
| `solver.mbt` | Todini-Pilati GGA solver with exact augmented-system PRV/PSV Lagrange enforcement, virtual-link Wagner PDA, and sparse Jacobian assembly |
| `rules.mbt` | EPANET `[RULES]` compound Boolean evaluator (`AND`-over-`OR` precedence, ascending priority override) & `.inp` formatter |
| `eps.mbt` | Extended-Period Simulation engine (patterns, cylindrical + `VolCurve` + `Overflow` tank integration, `[CONTROLS]`, `[RULES]`, TOU pump tariffs) |
| `quality.mbt` | Lagrangian water quality engine: Age, Chemical (`ORDER BULK`/`WALL`/`TANK`, `LIMITING POTENTIAL`, `ROUGHNESS CORRELATION`), Trace, all 4 `[MIXING]` models (`MIXED`/`2COMP`/`FIFO`/`LIFO`), and all 4 `[SOURCES]` modes |
| `audit.mbt` | Independent conservation audit certificate, Fire-Flow adequacy, N-1 contingency ranking, snapshot diff |
| `svg.mbt` / `report_html.mbt` / `report_text.mbt` | Zero-dependency SVG schematic renderer, standalone offline HTML+SVG dashboard, and EPANET `.rpt` text report formatter |
| `benchmarks.mbt` | 11 built-in literature/public/engineering benchmarks (`two_loop`, `net1`, `hanoi`, `prv_darcy`, `three_reservoir`, `pda_gpv`, `rules_tariff`, `tank_mixing`, `grid_10x10`, `grid_32x32` 1,025-node, `multi_zone`) |
| `cmd/*` | 5 multi-target runnable MoonBit CLI programs (`main`, `solve_benchmark`, `audit_suite`, `render_svg`, `render_report`) |
| `js/` & `tools/epanet.cjs` | CommonJS foreign-library bindings (`schema: "moonbit.epanet.v1"`) and hardened Node.js CLI (`validate`, `solve`, `eps`, `diff`, `fireflow`, `n1`, `svg`, `report`, `rpt`, `--stdin`, `--out`, `--exclusive`) |
| `examples/public_consumer/` | Standalone external MoonBit module importing `"lxran0813/epanet@0.8.4"`, verified across JS/Wasm-GC/Native inside an isolated `moon work` workspace |
| `*_test.mbt`, `*_wbtest.mbt`, `README.mbt.md` | 143 comprehensive black-box, white-box, 10-unit physical invariance, fail-closed boundary/diagnostic, full EPANET 2.2 domain, and executable documentation tests |
| `verification/verify_epanet22.py` | 20 head-to-head cross-verifications against the **official US EPA / OWA EPANET 2.2 C engine** (`ENepanet(version=2.2)` via external `wntr==1.5.0`) |
| `verification/verify_oracle.py` | Independent Python + NumPy Newton-Raphson oracle (7 steady benchmarks incl. 101-node sparse LU grid), 1,025-node `grid_32x32` & 4-model `tank_mixing` 3-backend parity checker, `LICENSE` SHA-256 check, and CLI test harness |
| `tools/{check-moonc-version,verify-package,ci-package,ci-consumers,ci-public-consumer,bench_perf}.py` | Compiler floor gate, Mooncakes ZIP + 9-mutant rejection gate, 26-check CLI contract harness, 3-backend public-package consumer harness, and release perf benchmark |
| `VALIDATION.md` & `.github/workflows/ci.yml` | Complete validation report and GitHub Actions CI enforcing all gates + official EPANET 2.2 C oracle + clean-tree check |

---

## Compatibility Goal & Scope

- **Compatibility Goal (EPANET 2.2 Core Standard)**: Complete, clean-room MoonBit compatibility with the EPANET 2.2 pressurized-network hydraulic and single-species water-quality specification. All core EPANET 2.2 model families are implemented and verified: `DDA` & Wagner `PDA`; `H-W`, `D-W` (Colebrook-White), & `C-M`; constant-power / 1-pt / 3-pt / piecewise pumps with speed patterns, variable efficiency curves, and `[ENERGY]` TOU tariffs; `PRV`/`PSV`/`PBV`/`FCV`/`TCV`/`GPV`/`CV` valves; emitters; cylindrical, `VolCurve`, and `Overflow` tanks; `[CONTROLS]` & compound `[RULES]`; all 4 `[MIXING]` tank models (`MIXED`, `2COMP`, `FIFO`, `LIFO`); all 4 `[SOURCES]` modes (`CONCEN`, `MASS`, `FLOWPACED`, `SETPOINT`); full `[REACTIONS]` kinetics; sparse MD-ordered LU linear solving; and standard EPANET 2.2 `.inp` metadata sections.
- **Outside EPANET 2.2 Scope (Separate External Domains)**: Multi-species chemical reaction networks (**EPANET-MSX**, a separate extension standard), transient water hammer (**Method of Characteristics**), and desktop GIS/GUI interactive map editors.

---

## License & Provenance

Licensed under the **Apache License, Version 2.0** — root [`LICENSE`](LICENSE) is the verbatim, unmodified official OSI Apache-2.0 text (`https://www.apache.org/licenses/LICENSE-2.0.txt`, verified in CI by SHA-256). See [`NOTICE`](NOTICE) and [`SOURCES.md`](SOURCES.md) for complete copyright attribution, upstream EPANET 2.2 specification references, and per-benchmark data provenance.
