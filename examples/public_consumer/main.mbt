///|
/// Standalone external public-package consumer importing ONLY the public API of `lxran0813/epanet`.
/// Exercises steady-state GGA, Wagner PDA, event-driven EPS, Sherwood + 4-model water quality,
/// fire-flow, N-1 contingency, snapshot regression diff, SVG, HTML, and .rpt text exporters.
fn main {
  // 1. Steady-state GGA + conservation audit + lossless round-trip + snapshot diff
  let two_loop = @epanet.load_benchmark("two_loop").unwrap()
  let snap_a = two_loop.solve_steady_state().unwrap()
  let rt = @epanet.Network::from_inp(two_loop.to_inp()).unwrap()
  let snap_b = rt.solve_steady_state().unwrap()
  let diff = @epanet.compare_snapshots(snap_a, snap_b, 1.0e-8, 1.0e-8).unwrap()

  // 2. Fire-flow adequacy & N-1 pipe outage ranking
  let ff = two_loop.run_fire_flow_analysis(200.0, 20.0).unwrap()
  let n1 = two_loop.run_n1_contingency(20.0).unwrap()

  // 3. Wagner PDA + GPV
  let pda = @epanet.load_benchmark("pda_gpv").unwrap()
  let pda_snap = pda.solve_steady_state().unwrap()

  // 4. Multi-zone full EPANET 2.2 EPS + event-coupled water quality + statistics + SVG/HTML/RPT
  let mz = @epanet.load_benchmark("multi_zone").unwrap()
  let eps = mz.solve_eps().unwrap()
  let qual = mz.solve_water_quality(eps).unwrap()
  let stats = @epanet.compute_eps_statistics(eps, @epanet.StatAverage).unwrap()
  let svg = @epanet.render_hydraulic_svg(mz, eps.snapshots[0])
  let html = @epanet.render_eps_report_html(mz, eps, quality=qual)
  let rpt = @epanet.format_eps_report_text(mz, eps, quality=qual)

  let ok = snap_a.converged &&
    snap_a.audit.certified &&
    diff.within_tolerance &&
    pda_snap.audit.certified &&
    pda_snap.audit.demand_model == @epanet.PDA &&
    eps.summary.all_converged &&
    eps.summary.all_certified &&
    eps.hydraulic_steps.length() > eps.snapshots.length() &&
    qual.snapshots.length() == eps.snapshots.length() &&
    stats.snapshot_count == eps.snapshots.length() &&
    svg.has_prefix("<svg ") &&
    html.has_prefix("<!doctype html>") &&
    rpt.contains("Audit Certificate: CERTIFIED")

  let report : Json = {
    "ok": ToJson::to_json(ok),
    "two_loop_certified": ToJson::to_json(snap_a.audit.certified),
    "round_trip_within_tol": ToJson::to_json(diff.within_tolerance),
    "fireflow_entries": ToJson::to_json(ff.entries.length()),
    "n1_most_critical_pipe": ToJson::to_json(n1.entries[0].closed_pipe_id),
    "pda_satisfaction_ratio": ToJson::to_json(
      pda_snap.audit.demand_satisfaction_ratio,
    ),
    "multi_zone_steps": ToJson::to_json(eps.snapshots.length()),
    "multi_zone_hydraulic_steps": ToJson::to_json(eps.hydraulic_steps.length()),
    "multi_zone_event_steps": ToJson::to_json(eps.summary.event_step_count),
    "multi_zone_quality_snapshots": ToJson::to_json(qual.snapshots.length()),
    "svg_bytes": ToJson::to_json(svg.length()),
    "html_bytes": ToJson::to_json(html.length()),
    "rpt_bytes": ToJson::to_json(rpt.length()),
  }
  println(report.stringify())
}
