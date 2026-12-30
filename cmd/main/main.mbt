///|
fn run_benchmarks() -> Result[Unit, @epanet.EpanetError] {
  let names = [
    "two_loop", "hanoi", "prv_darcy", "three_reservoir", "pda_gpv", "grid_10x10",
  ]
  for name in names {
    let net = match @epanet.load_benchmark(name) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let snap = match net.solve_steady_state() {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let summary : Json = {
      "benchmark": ToJson::to_json(name),
      "converged": ToJson::to_json(snap.converged),
      "iterations": ToJson::to_json(snap.iterations),
      "units": ToJson::to_json(snap.units.to_inp_name()),
      "headloss": ToJson::to_json(snap.headloss_formula.to_inp_name()),
      "audit": ToJson::to_json(snap.audit),
    }
    println(summary.stringify())
  }

  // US EPA Net1 24-hour EPS + Chlorine Decay + Water Age
  let net1 = match @epanet.load_benchmark("net1") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let eps = match net1.solve_eps() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let chl = match net1.solve_water_quality(eps) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let age = match net1.solve_water_quality(eps, mode_override=@epanet.Age) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let eps_out : Json = {
    "benchmark": ToJson::to_json("net1_24h_eps"),
    "summary": ToJson::to_json(eps.summary),
    "chlorine_min_mg_l": ToJson::to_json(chl.min_node_value),
    "chlorine_max_mg_l": ToJson::to_json(chl.max_node_value),
    "water_age_max_hr": ToJson::to_json(age.max_node_value),
  }
  println(eps_out.stringify())

  // Compound [RULES] + Non-Cylindrical Tank Volume Curve + [ENERGY] TOU Tariff EPS
  let rt = match @epanet.load_benchmark("rules_tariff") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let rt_eps = match rt.solve_eps() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let rt_out : Json = {
    "benchmark": ToJson::to_json("rules_tariff_24h_eps"),
    "snapshots": ToJson::to_json(rt_eps.snapshots.length()),
    "summary": ToJson::to_json(rt_eps.summary),
  }
  println(rt_out.stringify())

  // EPANET 2.2 All-4 Tank Mixing Models (MIXED, 2COMP, FIFO, LIFO) + [SOURCES] + Efficiency Curve
  let tm = match @epanet.load_benchmark("tank_mixing") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let tm_eps = match tm.solve_eps() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let tm_q = match tm.solve_water_quality(tm_eps) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let tm_out : Json = {
    "benchmark": ToJson::to_json("tank_mixing_4models"),
    "summary": ToJson::to_json(tm_eps.summary),
    "quality_final": ToJson::to_json(tm_q.final_node_values),
  }
  println(tm_out.stringify())

  // Multi-Zone All-Feature EPS + Water Quality + STATISTIC AVERAGED
  let mz = match @epanet.load_benchmark("multi_zone") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let mz_eps = match mz.solve_eps() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let mz_q = match mz.solve_water_quality(mz_eps) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let mz_stat = match
    @epanet.compute_eps_statistics(mz_eps, mz.options.statistic) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let mz_out : Json = {
    "benchmark": ToJson::to_json("multi_zone_12h_eps"),
    "summary": ToJson::to_json(mz_eps.summary),
    "statistic_nodes": ToJson::to_json(mz_stat.nodes.length()),
    "chlorine_min_mg_l": ToJson::to_json(mz_q.min_node_value),
    "chlorine_max_mg_l": ToJson::to_json(mz_q.max_node_value),
  }
  println(mz_out.stringify())
  Ok(())
}

///|
/// Run the built-in EPANET 2.2 benchmark suite (Two-Loop, Hanoi 32-node, Multi-Zone PRV
/// Darcy-Weisbach, Three-Reservoir Analytical, Wagner PDA + GPV, 101-node Sparse MD LU Grid,
/// US EPA Net1 24h EPS + Chlorine + Water Age, Compound [RULES] + Non-Cylindrical Tank + TOU
/// Tariff EPS, All-4 Tank Mixing Models, and Multi-Zone All-Feature EPS + Quality)
/// and print audited JSON summaries.
fn main {
  match run_benchmarks() {
    Ok(_) => ()
    Err(e) => {
      let err_json : Json = {
        "ok": ToJson::to_json(false),
        "error": ToJson::to_json(e),
      }
      println(err_json.stringify())
    }
  }
}
