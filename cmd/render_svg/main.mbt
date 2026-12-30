///|
fn build_svg(name : String) -> Result[String, @epanet.EpanetError] {
  let net = match @epanet.load_benchmark(name) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let snap = match net.solve_steady_state() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  Ok(@epanet.render_hydraulic_svg(net, snap))
}

///|
/// Solve a named benchmark (`EPANET_BENCHMARK`, default `"net1"`) and emit a self-contained
/// SVG pressure/velocity schematic to stdout.
fn main {
  let name = match @env.get_env_var("EPANET_BENCHMARK") {
    Some(s) => s
    None => "net1"
  }
  match build_svg(name) {
    Ok(svg) => println(svg)
    Err(e) => {
      let err_json : Json = {
        "ok": ToJson::to_json(false),
        "error": ToJson::to_json(e),
      }
      println(err_json.stringify())
    }
  }
}
