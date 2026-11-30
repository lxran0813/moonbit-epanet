# MoonBit EPANET (`lxran0813/epanet`)

**Pure MoonBit EPANET 2.2-compatible pressurized water distribution network hydraulic, Pressure-Driven Analysis (PDA), extended-period (EPS), compound `[RULES]`, and Lagrangian water-quality solver with auditable conservation certificates and zero-dependency HTML/SVG dashboards.**

- **Repository**: [lxran0813/moonbit-epanet](https://github.com/lxran0813/moonbit-epanet)
- **Version & Toolchain**: `v0.2.0` · `moonc >= 1.0.0-rc1` (verified on `moonc v1.0.0-rc1+3c0520448`, `moon 0.1.20261126`)
- **Backends**: JavaScript (`js`), WebAssembly GC (`wasm-gc`), and Native (`native`) — zero C FFI, zero third-party runtime dependencies (`moonbitlang/core` only)
- **License**: Apache-2.0 (`LICENSE`)

---

## Why This Project Exists (Ecosystem Positioning)

A full scan of `mooncakes.io` (4,130 published modules as of 2026-11-29) and public MoonBit GitHub repositories shows **no existing EPANET `.inp` parser, pressurized pipe-network hydraulic solver, or water-quality transport engine** in the MoonBit ecosystem. Traditionally, running EPANET in browsers, serverless workers, or edge IoT twins requires wrapping legacy 1990s C code via Emscripten with opaque global mutable state.

`lxran0813/epanet` provides a clean-room, strongly typed, multi-target MoonBit library and CLI suite delivering:

1. **Standard EPANET 2.2 `.inp` Interoperability**: Strict line-numbered parser (`Network::from_inp`), canonical serializer (`Network::to_inp`), and pre-solve structural/topology validator (`Network::validate`) supporting all 10 US Customary (`CFS`, `GPM`, `MGD`, `IMGD`, `AFD`) and SI Metric (`LPS`, `LPM`, `MLD`, `CMH`, `CMD`) unit systems, including `[RULES]`, `[ENERGY]`, `GPV`, `VolCurve`, and `Demand Model PDA`.
2. **Todini-Pilati Global Gradient Algorithm (GGA) with Exact Augmented PRV/PSV & Virtual-Link Wagner PDA**:
   - Pipe headloss: **Hazen-Williams**, **Darcy-Weisbach** (laminar Hagen-Poiseuille, smooth cubic transition, and machine-precision iterative **Colebrook-White** to `1e-13`), and **Chezy-Manning**, plus minor losses `K * v^2 / (2g)`.
   - Active elements: Constant-power, 1-point, 3-point power-law, and multi-point piecewise-linear **Pumps** (with affinity-law speed scaling, shutoff check, and wire kW/kWh accounting); **PRV**, **PSV**, **PBV**, **FCV**, **TCV**, and curve-backed **GPV** (General Purpose Valves); pipe **Check Valves (`CV`)**; and pressure-dependent **Emitters**.
   - **Exact Augmented PRV/PSV Enforcement**: Active `PRV` / `PSV` valves are solved via an augmented Lagrange multiplier linear system rather than large-conductance penalties, achieving machine-precision nodal continuity without Jacobian ill-conditioning.
   - **Wagner (1988) / EPANET 2.2 Pressure-Driven Analysis (PDA)**: Implemented via a monotone **virtual-link GGA reformulation** (`h_pda(q) = (Preq - Pmin) * (q / D_req)^(1/beta)`), removing the infinite `dD/dH` singularity at `P -> Pmin+` and preventing cross-band Newton oscillation even during severe N-1 main breaks.
3. **Extended-Period Simulation (EPS), Compound `[RULES]`, Non-Cylindrical Tanks & TOU Pump Tariffs**:
   - Multi-timestep hydraulic trajectory with demand/head/speed `[PATTERNS]`, **cylindrical and piecewise-linear non-cylindrical `[TANKS]` volume curves (`VolCurve`)**, min/max level shutoff protection, simple `[CONTROLS]`, and full **EPANET `[RULES]` compound control grammar** (`IF ... AND ... OR ... THEN ... ELSE ... PRIORITY`, with EPANET `AND`-over-`OR` precedence and ascending priority resolution).
   - **`[ENERGY]` Time-of-Use (TOU) Pump Tariff Accounting**: Per-pump utilization %, average/peak kW, energy kWh, time-varying tariff cost (`GLOBAL PRICE`, `GLOBAL PATTERN`, per-pump `PRICE`/`PATTERN`), and peak `DEMAND CHARGE`.
4. **Lagrangian Water Quality Transport**: Parcel/segment-tracking advection-reaction solver supporting **Water Age**, **First-Order Chemical Decay** (bulk + pipe wall reaction coefficients with CSTR tank mixing on both cylindrical and `VolCurve` tanks, plus flow reversal handling), and **Source Tracing (%)**.
5. **Engineering Audit Suite & Zero-Dependency HTML/SVG Dashboards**:
   - Independent post-solve **Conservation Audit Certificate** (`AuditCertificate`) re-checking every nodal mass balance, PDA demand satisfaction ratio, and link headloss/regulation residual directly from solved heads and flows.
   - **Fire-Flow Adequacy Analysis** (`run_fire_flow_analysis`) solving exact maximum available fire flow per hydrant junction under network-wide residual pressure constraints.
   - **N-1 Pipe Outage Contingency Ranking** (`run_n1_contingency`) detecting trunk isolation, stranded demand nodes, PDA demand satisfaction ratio, and worst-case pressure drops.
   - **Snapshot Regression Diff** (`compare_snapshots`) for automated CI hydraulic gates.
   - Pure MoonBit **SVG Schematic Visualizer** (`render_hydraulic_svg`) and **Standalone Offline HTML + Inline SVG Engineering Dashboard** (`render_steady_report_html`, `render_eps_report_html`) with KPI cards, schematic map, multi-series time-series charts, pump energy/tariff breakdown, and full node/link tables.

---

## Installation & Quick Start

Add the package to a MoonBit project (once published to `mooncakes.io`):

```bash
moon add lxran0813/epanet
```

Or clone and run directly from source:

```bash
git clone https://github.com/lxran0813/moonbit-epanet.git
cd moonbit-epanet
```

### 1. Run all 38 tests across JS, Wasm-GC, and Native

```bash
moon check --target all --deny-warn
moon fmt --check
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
moon test --target native --deny-warn
```

### 2. Run built-in CLI examples (no external files required)

```bash
# Run all 7 canonical steady, PDA+GPV, 24h EPS+Quality, and [RULES]+TOU benchmarks with audit certificates
moon run cmd/main --target wasm-gc

# Run Fire-Flow adequacy, N-1 contingency ranking, and +5% demand regression diff
moon run cmd/audit_suite --target js

# Generate a self-contained SVG pressure & velocity map for US EPA Net1
moon run cmd/render_svg --target wasm-gc > net1.svg

# Generate a standalone offline HTML + inline SVG engineering dashboard for US EPA Net1
moon run cmd/render_report --target wasm-gc > net1_report.html
```

### 3. Run the Node.js File CLI on `.inp` files

```bash
moon build --target js --release --deny-warn
node tools/epanet.cjs --help
node tools/epanet.cjs solve examples/two_loop.inp
node tools/epanet.cjs solve examples/pda_gpv.inp
node tools/epanet.cjs eps examples/net1.inp
node tools/epanet.cjs eps examples/rules_tariff.inp
node tools/epanet.cjs fireflow examples/two_loop.inp 200 20
node tools/epanet.cjs n1 examples/two_loop.inp 20
node tools/epanet.cjs svg examples/net1.inp net1.svg
node tools/epanet.cjs report examples/rules_tariff.inp rules_report.html
```

### 4. Use as a MoonBit Library

```moonbit
let net = @epanet.Network::from_inp(@epanet.benchmark_rules_tariff_inp()).unwrap()
let eps = net.solve_eps().unwrap()
assert_true(eps.summary.all_converged && eps.summary.all_certified)

let chlorine = net.solve_water_quality(eps).unwrap()
let html = @epanet.render_eps_report_html(net, eps, quality=Some(chlorine))
```

---

## Independent Verification & Benchmark Accuracy

Every release build is verified offline by [`verification/verify_oracle.py`](verification/verify_oracle.py), which implements an **independent Python + NumPy direct Newton-Raphson solver** (`numpy.linalg.solve` with finite-difference Jacobian and backtracking line search) and compares it against compiled MoonBit binaries across **all three backends** (`js`, `wasm-gc`, and `native`):

```bash
moon build --target js --release --deny-warn
moon build --target wasm-gc --release --deny-warn
moon build --target native --release --deny-warn
python3 verification/verify_oracle.py
```

Measured results on `moonc v1.0.0-rc1+3c0520448`:

| Benchmark | Nodes / Links | Model / Units | GGA Iters | Max `|dH|` vs Python+NumPy | Max `|dQ|` vs Python+NumPy | Max Cross-Backend `|dH|` (JS/Wasm-GC/Native) | Audit Certified |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `two_loop` (Alperovits & Shamir 1977) | 7 / 8 | H-W DDA / CMH | 5 | `9.10e-13 m` | `7.50e-12 CMH` | `2.27e-13 m` | Yes |
| `three_reservoir` (Textbook) | 4 / 3 | D-W DDA / LPS | 8 | `2.84e-14 m` | `5.68e-14 LPS` | `2.84e-14 m` | Yes |
| `prv_darcy` (PRV + CV) | 6 / 6 | D-W DDA / LPS | 4 | `1.42e-14 m` | `8.53e-14 LPS` | `2.84e-14 m` | Yes |
| `net1` (US EPA EPANET 2.2, t=0) | 11 / 13 | H-W DDA / GPM | 5 | `2.27e-13 ft` | `2.26e-10 GPM` | `5.68e-13 ft` | Yes |
| `hanoi` (Fujiwara & Khang 1990) | 32 / 34 | H-W DDA / CMH | 6 | `5.19e-13 m` | `6.37e-11 CMH` | `7.53e-13 m` | Yes |
| `pda_gpv` (Wagner PDA + GPV) | 5 / 4 | H-W PDA / LPS | 6 | `1.28e-13 m` | `3.29e-13 LPS` | `7.11e-15 m` | Yes |

Extended-Period Simulation benchmarks:
- **`net1` (24-hour horizon, 25 hourly snapshots, 5-minute quality substeps)**: All 25 steps converged & conservation-certified; tank `2` oscillates within `[100, 150] ft` driven by pump `9` level `[CONTROLS]`; cumulative wire energy `1252.97 kWh`; chlorine decays smoothly within `[0.086, 1.000] mg/L`; water age reaches `23.39 hr`.
- **`rules_tariff` (12-hour horizon, 13 hourly snapshots, compound `[RULES]` + `VolCurve` + `[ENERGY]` TOU tariff)**: All 13 steps converged & certified; pump `PMP1` follows compound `SYSTEM CLOCKTIME` + `TANK LEVEL` priority rules (`75.0%` utilization, `260.28 kWh`, TOU energy cost `34.68`, peak demand charge `246.67`, total cost `281.35`).

---

## Project Structure

| Path | Responsibility |
| --- | --- |
| `types.mbt` | Core algebraic data types, PDA/GPV/VolCurve/`[RULES]`/`[ENERGY]` AST, audit/fireflow/N-1 reports (`#derive(Debug, Eq, ToJson)`) |
| `units.mbt` | Exact US Customary & SI Metric flow/head/pressure/volume unit conversion factors and physical constants |
| `inp_parser.mbt` / `inp_writer.mbt` | Strict line-numbered EPANET 2.2 `.inp` parser and canonical serializer (including `[RULES]` & `[ENERGY]`) |
| `validate.mbt` | Topology, reference, physical-bound, curve monotonicity, PDA bounds, and fixed-head reachability validator |
| `hydraulics.mbt` | Hazen-Williams, Darcy-Weisbach (Colebrook-White), Chezy-Manning, minor losses, pump curves, GPV, `VolCurve`, and Wagner PDA virtual-link equations |
| `linear.mbt` | Scaled partial-pivoting Gaussian elimination with explicit singularity detection |
| `solver.mbt` | Todini-Pilati GGA solver with exact augmented-system PRV/PSV Lagrange enforcement & virtual-link Wagner PDA |
| `rules.mbt` | EPANET `[RULES]` compound Boolean evaluator (`AND`-over-`OR` precedence, ascending priority override) & `.inp` formatter |
| `eps.mbt` | Extended-Period Simulation engine (patterns, cylindrical + `VolCurve` tank integration, `[CONTROLS]`, `[RULES]`, TOU pump energy/tariffs) |
| `quality.mbt` | Lagrangian pipe-parcel advection-reaction transport (Age, Chemical decay, Source Trace) |
| `audit.mbt` | Independent conservation audit certificate, Fire-Flow adequacy, N-1 contingency ranking, snapshot diff |
| `svg.mbt` / `report_html.mbt` | Zero-dependency SVG schematic renderer and standalone offline HTML + inline SVG engineering dashboard generator |
| `benchmarks.mbt` | 7 built-in literature/public/engineering benchmark networks (`two_loop`, `net1`, `hanoi`, `prv_darcy`, `three_reservoir`, `pda_gpv`, `rules_tariff`) |
| `cmd/*` | 5 multi-target runnable MoonBit CLI programs (`main`, `solve_benchmark`, `audit_suite`, `render_svg`, `render_report`) |
| `js/` & `tools/epanet.cjs` | CommonJS foreign-library bindings and Node.js file CLI wrapper (`solve`, `eps`, `fireflow`, `n1`, `svg`, `report`) |
| `*_test.mbt` | 38 comprehensive unit, analytical, physics, PDA/GPV, `[RULES]`/TOU, EPS, water-quality, audit, HTML/SVG, and edge-case tests |
| `verification/verify_oracle.py` | Independent Python + NumPy Newton-Raphson oracle, 3-backend parity checker, and CLI test harness |
| `.github/workflows/ci.yml` | GitHub Actions CI covering fmt, `.mbti`, `--deny-warn`, 3-backend tests/builds, packaging, CLI runs, and oracle |

---

## Scope & Explicit Boundaries

- **Supported**: Steady-state & EPS hydraulics under both Demand-Driven (**DDA**) and Wagner (1988) Pressure-Driven (**PDA**) models; H-W, D-W (Colebrook-White), and C-M headloss with minor losses; constant-power / 1-pt / 3-pt / piecewise pumps with speed patterns and `[ENERGY]` TOU tariffs; `PRV`/`PSV`/`PBV`/`FCV`/`TCV`/`GPV`/`CV` valves; pressure-dependent emitters; cylindrical and `VolCurve` non-cylindrical tanks with min/max level clamping; simple `[CONTROLS]` and compound `[RULES]` with priorities; Lagrangian water age / first-order chemical decay / source tracing; conservation audit certificates, fire-flow, N-1 contingency, snapshot diff, SVG schematic maps, and standalone HTML+SVG dashboards.
- **Not currently in scope**: Multi-species chemical reactions (EPANET-MSX), transient water hammer (Method of Characteristics), variable-efficiency pump curves (`[CURVES]` efficiency curves), multi-compartment tank mixing models (`2COMP` / `FIFO` / `LIFO` beyond `MIXED` CSTR), or sparse Cholesky AMD fill-reducing ordering for 100k+ node metropolitan networks (the current dense scaled-pivoting solver targets small-to-medium networks up to several hundred nodes cleanly in milliseconds).

---

## License & Provenance

Licensed under **Apache-2.0** ([`LICENSE`](LICENSE)). See [`SOURCES.md`](SOURCES.md) for academic algorithm citations and public benchmark attribution.
