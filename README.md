# MoonBit EPANET (`lxran0813/epanet`)

**Pure MoonBit EPANET-compatible pressurized water distribution network hydraulic, extended-period (EPS), and Lagrangian water-quality solver with auditable conservation certificates.**

- **Repository**: [lxran0813/moonbit-epanet](https://github.com/lxran0813/moonbit-epanet)
- **Toolchain**: `moonc >= 1.0.0-rc1` (verified on `moonc v1.0.0-rc1+3c0520448`, `moon 0.1.20261126`)
- **Backends**: JavaScript (`js`), WebAssembly GC (`wasm-gc`), and Native (`native`) — zero C FFI, zero third-party runtime dependencies (`moonbitlang/core` only)
- **License**: Apache-2.0 (`LICENSE`)

---

## Why This Project Exists (Ecosystem Positioning)

A full scan of `mooncakes.io` (4,130 published modules as of 2026-11-29) and public MoonBit GitHub repositories shows **no existing EPANET `.inp` parser, pressurized pipe-network hydraulic solver, or water-quality transport engine** in the MoonBit ecosystem. Traditionally, running EPANET in browsers, serverless workers, or edge IoT twins requires wrapping legacy 1990s C code via Emscripten with opaque global mutable state.

`lxran0813/epanet` provides a clean-room, strongly typed, multi-target MoonBit library and CLI suite that delivers:

1. **Standard EPANET 2.2 `.inp` Interoperability**: Strict line-numbered parser (`Network::from_inp`), canonical serializer (`Network::to_inp`), and pre-solve structural/topology validator (`Network::validate`) supporting all 10 US Customary (`CFS`, `GPM`, `MGD`, `IMGD`, `AFD`) and SI Metric (`LPS`, `LPM`, `MLD`, `CMH`, `CMD`) unit systems.
2. **Todini-Pilati Global Gradient Algorithm (GGA) with Exact Augmented PRV/PSV Enforcement**:
   - Pipe headloss: **Hazen-Williams**, **Darcy-Weisbach** (laminar Hagen-Poiseuille, smooth cubic transition, and machine-precision iterative **Colebrook-White** to `1e-13`), and **Chezy-Manning**, plus minor losses `K * v^2 / (2g)`.
   - Active elements: Constant-power, 1-point, 3-point power-law, and multi-point piecewise-linear **Pumps** (with affinity-law speed scaling, shutoff check, and wire kW/kWh accounting); **PRV**, **PSV**, **PBV**, **FCV**, **TCV** control valves; pipe **Check Valves (`CV`)**; and pressure-dependent **Emitters**.
   - Active `PRV` / `PSV` valves are enforced via an **augmented-system Lagrange multiplier formulation** rather than large-conductance penalties, achieving machine-precision nodal continuity and exact target pressure regulation without Jacobian ill-conditioning.
3. **Extended-Period Simulation (EPS) & Operational Controls**: Multi-timestep hydraulic trajectory with demand/head/speed `[PATTERNS]`, cylindrical `[TANKS]` volume integration, min/max level shutoff protection, `[CONTROLS]` (`IF NODE ABOVE/BELOW`, `AT TIME`, `AT CLOCKTIME`), and cumulative pump energy (`kWh`).
4. **Lagrangian Water Quality Transport**: Parcel/segment-tracking advection-reaction solver supporting **Water Age**, **First-Order Chemical Decay** (bulk + pipe wall reaction coefficients with CSTR tank mixing and flow reversal handling), and **Source Tracing (%)**.
5. **Engineering Audit Suite & Zero-Dependency SVG Visualizer**:
   - Independent post-solve **Conservation Audit Certificate** (`AuditCertificate`) re-checking every nodal mass balance and link headloss/regulation residual directly from solved heads and flows.
   - **Fire-Flow Adequacy Analysis** (`run_fire_flow_analysis`) solving exact maximum available fire flow per hydrant junction under network-wide residual pressure constraints.
   - **N-1 Pipe Outage Contingency Ranking** (`run_n1_contingency`) detecting trunk isolation, stranded demand nodes, and worst-case pressure drops.
   - **Snapshot Regression Diff** (`compare_snapshots`) for automated CI hydraulic gates.
   - Pure MoonBit **SVG Schematic Visualizer** (`render_hydraulic_svg`) coloring nodes by pressure and pipes by velocity with flow direction arrows.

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

### 1. Run all tests across JS, Wasm-GC, and Native

```bash
moon check --target all --deny-warn
moon fmt --check
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
moon test --target native --deny-warn
```

### 2. Run built-in CLI examples (no external files required)

```bash
# Run all 5 canonical hydraulic & water-quality benchmarks with audit certificates
moon run cmd/main --target wasm-gc

# Run Fire-Flow adequacy, N-1 contingency ranking, and +5% demand regression diff
moon run cmd/audit_suite --target js

# Generate a self-contained SVG pressure & velocity map for US EPA Net1
moon run cmd/render_svg --target wasm-gc > net1.svg
```

### 3. Run the Node.js File CLI on `.inp` files

```bash
moon build --target js --release --deny-warn
node tools/epanet.cjs --help
node tools/epanet.cjs solve examples/two_loop.inp
node tools/epanet.cjs eps examples/net1.inp
node tools/epanet.cjs fireflow examples/two_loop.inp 200 20
node tools/epanet.cjs n1 examples/two_loop.inp 20
node tools/epanet.cjs svg examples/net1.inp net1.svg
```

### 4. Use as a MoonBit Library

```moonbit
let net = @epanet.Network::from_inp(@epanet.benchmark_net1_inp()).unwrap()
let eps = net.solve_eps().unwrap()
assert_true(eps.summary.all_converged && eps.summary.all_certified)

let chlorine = net.solve_water_quality(eps).unwrap()
let age = net.solve_water_quality(eps, mode_override=@epanet.Age).unwrap()
let svg = @epanet.render_hydraulic_svg(net, eps.snapshots[0])
```

---

## Independent Verification & Benchmark Accuracy

Every release build is verified offline by [`verification/verify_oracle.py`](verification/verify_oracle.py), which implements an **independent Python + NumPy direct Newton-Raphson solver** (`numpy.linalg.solve`) and compares it against compiled MoonBit binaries across **all three backends** (`js`, `wasm-gc`, and `native`):

```bash
moon build --target js --release --deny-warn
moon build --target wasm-gc --release --deny-warn
moon build --target native --release --deny-warn
python3 verification/verify_oracle.py
```

Measured results on `moonc v1.0.0-rc1+3c0520448`:

| Benchmark | Nodes / Links | Formula / Units | GGA Iters | Max `|dH|` vs Python+NumPy | Max `|dQ|` vs Python+NumPy | Max Cross-Backend `|dH|` (JS/Wasm-GC/Native) | Audit Certified |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `two_loop` (Alperovits & Shamir 1977) | 7 / 8 | H-W / CMH | 5 | `9.10e-13 m` | `7.50e-12 CMH` | `2.27e-13 m` | Yes |
| `three_reservoir` (Textbook) | 4 / 3 | D-W / LPS | 8 | `7.11e-14 m` | `2.80e-12 LPS` | `2.84e-14 m` | Yes |
| `prv_darcy` (PRV + CV) | 6 / 6 | D-W / LPS | 4 | `1.42e-14 m` | `8.53e-14 LPS` | `2.84e-14 m` | Yes |
| `net1` (US EPA EPANET 2.2, t=0) | 11 / 13 | H-W / GPM | 5 | `2.27e-13 ft` | `2.23e-10 GPM` | `5.68e-13 ft` | Yes |
| `hanoi` (Fujiwara & Khang 1990) | 32 / 34 | H-W / CMH | 6 | `5.19e-13 m` | `6.37e-11 CMH` | `7.53e-13 m` | Yes |

Extended-Period Simulation on `net1` (24-hour horizon, 25 hourly snapshots, 5-minute quality substeps):
- All 25 steps converged & conservation-certified; tank `2` oscillates within `[100, 150] ft` driven by pump `9` level `[CONTROLS]`; cumulative wire energy `1252.97 kWh`; chlorine decays smoothly within `[0.086, 1.000] mg/L`; water age reaches `23.39 hr`.

---

## Project Structure

| Path | Responsibility |
| --- | --- |
| `types.mbt` | Core algebraic data types, solver snapshots, audit/fireflow/N-1 reports, errors (`#derive(Debug, Eq, ToJson)`) |
| `units.mbt` | Exact US Customary & SI Metric unit conversion factors and physical constants |
| `inp_parser.mbt` / `inp_writer.mbt` | Strict line-numbered EPANET 2.2 `.inp` parser and canonical serializer |
| `validate.mbt` | Topology, reference, physical-bound, and fixed-head reachability validator |
| `hydraulics.mbt` | Hazen-Williams, Darcy-Weisbach (Colebrook-White), Chezy-Manning, minor losses, pump curves & affinity laws |
| `linear.mbt` | Scaled partial-pivoting Gaussian elimination with explicit singularity detection |
| `solver.mbt` | Todini-Pilati GGA solver with exact augmented-system PRV/PSV Lagrange enforcement & status transitions |
| `eps.mbt` | Extended-Period Simulation engine (patterns, tank volume integration, controls, pump kWh) |
| `quality.mbt` | Lagrangian pipe-parcel advection-reaction transport (Age, Chemical decay, Source Trace) |
| `audit.mbt` | Independent conservation audit certificate, Fire-Flow adequacy, N-1 contingency ranking, snapshot diff |
| `svg.mbt` | Self-contained SVG pressure & velocity schematic visualizer |
| `benchmarks.mbt` | 5 built-in literature/public benchmark networks (`two_loop`, `net1`, `hanoi`, `prv_darcy`, `three_reservoir`) |
| `cmd/*` | 4 multi-target runnable MoonBit CLI programs (`main`, `solve_benchmark`, `audit_suite`, `render_svg`) |
| `js/` & `tools/epanet.cjs` | CommonJS foreign-library bindings and Node.js file CLI wrapper |
| `*_test.mbt` | 29 comprehensive unit, analytical, physics, EPS, water-quality, audit, and edge-case tests |
| `verification/verify_oracle.py` | Independent Python + NumPy Newton-Raphson oracle, 3-backend parity checker, and CLI test harness |
| `.github/workflows/ci.yml` | GitHub Actions CI covering fmt, `.mbti`, `--deny-warn`, 3-backend tests/builds, packaging, and oracle |

---

## Scope & Explicit Boundaries

- **Supported**: Steady-state & EPS demand-driven hydraulics (H-W, D-W, C-M), minor losses, constant-power / 1-pt / 3-pt / piecewise pumps with speed patterns, `PRV`/`PSV`/`PBV`/`FCV`/`TCV`/`CV` valves, pressure-dependent emitters, cylindrical tanks with min/max level clamping, simple `[CONTROLS]`, Lagrangian water age / first-order chemical decay / source tracing, conservation audit certificates, fire-flow, N-1 contingency, snapshot diff, and SVG rendering.
- **Not currently in scope**: Pressure-driven demand (PDA) Wagner formulation, general-purpose valves (`GPV`), non-cylindrical tank volume curves, compound rule-based `[RULES]` grammar, multi-species reactions (EPANET-MSX), transient water hammer (MOC), or sparse Cholesky AMD fill-reducing ordering for 100k+ node metropolitan networks (current dense scaled-pivoting solver targets small-to-medium networks up to several hundred nodes cleanly in milliseconds).

---

## License & Provenance

Licensed under **Apache-2.0** ([`LICENSE`](LICENSE)). See [`SOURCES.md`](SOURCES.md) for academic algorithm citations and public benchmark attribution.
