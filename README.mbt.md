# MoonBit EPANET Executable Public API Guide (`README.mbt.md`)

- **Mooncakes Package**: [`lxran0813/epanet`](https://mooncakes.io/docs/lxran0813/epanet) — install with `moon add lxran0813/epanet`
- **Repository**: [lxran0813/moonbit-epanet](https://github.com/lxran0813/moonbit-epanet) (`moonc >= 1.0.0-rc3`, Apache-2.0, zero third-party runtime dependencies)

| Area | Core Public API |
| --- | --- |
| Parse / Validate / Serialize | `Network::from_inp`, `Network::validate`, `Network::to_inp`, `load_benchmark` |
| Steady & PDA Hydraulics | `Network::solve_steady_state`, `Network::solve_with_overrides`, `compare_snapshots` |
| Event-Driven EPS & Quality | `Network::solve_eps`, `Network::solve_water_quality`, `compute_eps_statistics` |
| Resilience & Exporters | `Network::run_fire_flow_analysis`, `Network::run_n1_contingency`, `render_hydraulic_svg`, `render_eps_report_html`, `format_eps_report_text` |

All code examples below are executable MoonBit documentation tests (`mbt check`) compiled and run automatically by `moon test` (debug and `--release`) across JavaScript (`js`), WebAssembly GC (`wasm-gc`), and Native (`native`).

## 1. Steady-State Hydraulic Solve, Round-Trip, and Regression Diff

```mbt check
///|
test "readme steady solve, round-trip, and regression diff" {
  let net = @epanet.load_benchmark("two_loop").unwrap()
  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.converged && snap.audit.certified)
  assert_true(snap.audit.max_mass_imbalance < 1.0e-8)

  // Lossless canonical .inp serialization round-trip
  let rt = @epanet.Network::from_inp(net.to_inp()).unwrap()
  let snap_rt = rt.solve_steady_state().unwrap()
  let diff = @epanet.compare_snapshots(snap, snap_rt, 1.0e-8, 1.0e-8).unwrap()
  assert_true(diff.within_tolerance)
}
```

## 2. Wagner Pressure-Driven Analysis (PDA) & General Purpose Valve (GPV)

```mbt check
///|
test "readme wagner pda and gpv curve" {
  let net = @epanet.load_benchmark("pda_gpv").unwrap()
  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.converged && snap.audit.certified)
  assert_eq(snap.audit.demand_model, @epanet.PDA)
  assert_true(snap.audit.demand_satisfaction_ratio > 0.5)
  assert_true(snap.audit.demand_satisfaction_ratio < 0.9)
}
```

## 3. Event-Driven EPS, All 4 `[MIXING]` Tank Models, Sherwood Wall Kinetics, and Reports

```mbt check
///|
test "readme eps, all-4 tank mixing models, and offline reports" {
  let net = @epanet.load_benchmark("tank_mixing").unwrap()
  let eps = net.solve_eps().unwrap()
  assert_true(eps.summary.all_converged && eps.summary.all_certified)

  let qual = net.solve_water_quality(eps).unwrap()
  assert_eq(qual.snapshots.length(), eps.snapshots.length())

  // Export SVG schematic, offline HTML dashboard, and EPANET .rpt text report
  let svg = @epanet.render_hydraulic_svg(net, eps.snapshots[0])
  let html = @epanet.render_eps_report_html(net, eps, quality=qual)
  let rpt = @epanet.format_eps_report_text(net, eps, quality=qual)
  assert_true(svg.has_prefix("<svg "))
  assert_true(html.has_prefix("<!doctype html>"))
  assert_true(rpt.contains("Audit Certificate: CERTIFIED"))
}
```

## 4. Fire-Flow Adequacy & N-1 Pipe Outage Contingency Audit

```mbt check
///|
test "readme fire-flow adequacy and n-1 pipe contingency" {
  let net = @epanet.load_benchmark("two_loop").unwrap()
  let ff = net.run_fire_flow_analysis(200.0, 20.0).unwrap()
  assert_eq(ff.entries.length(), 6)

  let n1 = net.run_n1_contingency(20.0).unwrap()
  assert_eq(n1.entries[0].closed_pipe_id, "P1")
  assert_eq(n1.entries[0].criticality_rank, 1)
}
```
