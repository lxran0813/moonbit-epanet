///|
fn build_report(name : String) -> Result[String, @epanet.EpanetError] {
  let net = match @epanet.load_benchmark(name) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  if net.options.duration_sec > 0 {
    let eps = match net.solve_eps() {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if net.options.quality_mode != @epanet.None {
      let qual = match net.solve_water_quality(eps) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(@epanet.render_eps_report_html(net, eps, quality=qual))
    } else {
      Ok(@epanet.render_eps_report_html(net, eps))
    }
  } else {
    let snap = match net.solve_steady_state() {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    Ok(@epanet.render_steady_report_html(net, snap))
  }
}

///|
/// Solve a named benchmark (`EPANET_BENCHMARK`, default `"net1"`) and emit a standalone
/// offline HTML + inline SVG engineering dashboard to stdout.
fn main {
  let name = match @env.get_env_var("EPANET_BENCHMARK") {
    Some(s) => s
    None => "net1"
  }
  match build_report(name) {
    Ok(html) => println(html)
    Err(e) => {
      let err_json : Json = {
        "ok": ToJson::to_json(false),
        "error": ToJson::to_json(e),
      }
      println(err_json.stringify())
    }
  }
}
