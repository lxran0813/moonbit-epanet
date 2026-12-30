///|
fn run_consumer() -> Result[Json, @epanet.EpanetError] {
  // 1. Steady-state GGA + conservation audit + lossless round-trip + snapshot diff
  let two_loop = match @epanet.load_benchmark("two_loop") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let snap_a = match two_loop.solve_steady_state() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let rt = match @epanet.Network::from_inp(two_loop.to_inp()) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let snap_b = match rt.solve_steady_state() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let diff = match @epanet.compare_snapshots(snap_a, snap_b, 1.0e-8, 1.0e-8) {
    Ok(v) => v
    Err(e) => return Err(e)
  }

  // 2. Fire-flow adequacy & N-1 pipe outage ranking
  let ff = match two_loop.run_fire_flow_analysis(200.0, 20.0) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let n1 = match two_loop.run_n1_contingency(20.0) {
    Ok(v) => v
    Err(e) => return Err(e)
  }

  // 3. Wagner PDA + GPV
  let pda = match @epanet.load_benchmark("pda_gpv") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let pda_snap = match pda.solve_steady_state() {
    Ok(v) => v
    Err(e) => return Err(e)
  }

  // 4. Multi-zone full EPANET 2.2 EPS + event-coupled water quality + statistics + SVG/HTML/RPT
  let mz = match @epanet.load_benchmark("multi_zone") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let eps = match mz.solve_eps() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let qual = match mz.solve_water_quality(eps) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let stats = match @epanet.compute_eps_statistics(eps, @epanet.StatAverage) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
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

  Ok({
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
  })
}

///|
/// Standalone external public-package consumer importing ONLY the public API of `lxran0813/epanet`.
/// Exercises steady-state GGA, Wagner PDA, event-driven EPS, Sherwood + 4-model water quality,
/// fire-flow, N-1 contingency, snapshot regression diff, SVG, HTML, and .rpt text exporters.
fn main {
  match run_consumer() {
    Ok(report) => println(report.stringify())
    Err(e) => {
      let err_json : Json = {
        "ok": ToJson::to_json(false),
        "error": ToJson::to_json(e),
      }
      println(err_json.stringify())
    }
  }
}
