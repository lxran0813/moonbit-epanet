///|
fn run_audit_suite() -> Result[Json, @epanet.EpanetError] {
  let net = match @epanet.load_benchmark("two_loop") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let fire = match net.run_fire_flow_analysis(200.0, 20.0) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let n1 = match net.run_n1_contingency(20.0) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let base = match net.solve_steady_state() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cand_opts = { ..net.options, demand_multiplier: 1.05, }
  let cand_net = { ..net, options: cand_opts, }
  let cand = match cand_net.solve_steady_state() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let diff = match @epanet.compare_snapshots(base, cand, 5.0, 100.0) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  Ok({
    "fire_flow": ToJson::to_json(fire),
    "n1_contingency": ToJson::to_json(n1),
    "demand_plus_5pct_diff": ToJson::to_json(diff),
  })
}

///|
/// Demonstrate fire-flow adequacy analysis, N-1 single-pipe outage contingency ranking,
/// and baseline-vs-candidate snapshot regression comparison on the Two-Loop benchmark.
fn main {
  match run_audit_suite() {
    Ok(out) => println(out.stringify())
    Err(e) => {
      let err_json : Json = {
        "ok": ToJson::to_json(false),
        "error": ToJson::to_json(e),
      }
      println(err_json.stringify())
    }
  }
}
