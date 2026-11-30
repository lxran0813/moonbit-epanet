///|
/// Run all five built-in hydraulic benchmarks (Two-Loop, US EPA Net1 24h EPS + Chlorine + Age,
/// Hanoi 32-node, Multi-Zone PRV Darcy-Weisbach, and Three-Reservoir Analytical) and print
/// audited JSON summaries.
fn main {
  let names = ["two_loop", "hanoi", "prv_darcy", "three_reservoir"]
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
}
