///|
/// Run all seven built-in hydraulic benchmarks (Two-Loop, Hanoi 32-node, Multi-Zone PRV
/// Darcy-Weisbach, Three-Reservoir Analytical, Wagner PDA + GPV, US EPA Net1 24h EPS +
/// Chlorine + Water Age, and Compound [RULES] + Non-Cylindrical Tank + TOU Tariff EPS)
/// and print audited JSON summaries.
fn main {
  let names = ["two_loop", "hanoi", "prv_darcy", "three_reservoir", "pda_gpv"]
  for name in names {
    let net = @epanet.load_benchmark(name).unwrap()
    let snap = net.solve_steady_state().unwrap()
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
  let net1 = @epanet.load_benchmark("net1").unwrap()
  let eps = net1.solve_eps().unwrap()
  let chl = net1.solve_water_quality(eps).unwrap()
  let age = net1.solve_water_quality(eps, mode_override=@epanet.Age).unwrap()
  let eps_out : Json = {
    "benchmark": ToJson::to_json("net1_24h_eps"),
    "summary": ToJson::to_json(eps.summary),
    "chlorine_min_mg_l": ToJson::to_json(chl.min_node_value),
    "chlorine_max_mg_l": ToJson::to_json(chl.max_node_value),
    "water_age_max_hr": ToJson::to_json(age.max_node_value),
  }
  println(eps_out.stringify())

  // Compound [RULES] + Non-Cylindrical Tank Volume Curve + [ENERGY] TOU Tariff EPS
  let rt = @epanet.load_benchmark("rules_tariff").unwrap()
  let rt_eps = rt.solve_eps().unwrap()
  let rt_out : Json = {
    "benchmark": ToJson::to_json("rules_tariff_24h_eps"),
    "snapshots": ToJson::to_json(rt_eps.snapshots.length()),
    "summary": ToJson::to_json(rt_eps.summary),
  }
  println(rt_out.stringify())
}
