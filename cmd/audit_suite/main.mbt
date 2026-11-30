///|
/// Demonstrate fire-flow adequacy analysis, N-1 single-pipe outage contingency ranking,
/// and baseline-vs-candidate snapshot regression comparison on the Two-Loop benchmark.
fn main {
  let net = @epanet.load_benchmark("two_loop").unwrap()
  let fire = net.run_fire_flow_analysis(200.0, 20.0).unwrap()
  let n1 = net.run_n1_contingency(20.0).unwrap()

  let base = net.solve_steady_state().unwrap()
  let cand_opts = { ..net.options, demand_multiplier: 1.05, }
  let cand_net = { ..net, options: cand_opts, }
  let cand = cand_net.solve_steady_state().unwrap()
  let diff = @epanet.compare_snapshots(base, cand, 5.0, 100.0).unwrap()

  let out : Json = {
    "fire_flow": ToJson::to_json(fire),
    "n1_contingency": ToJson::to_json(n1),
    "demand_plus_5pct_diff": ToJson::to_json(diff),
  }
  println(out.stringify())
}
