///|
/// Solve a named benchmark (`EPANET_BENCHMARK`, default `"net1"`) and emit a standalone
/// offline HTML + inline SVG engineering dashboard to stdout.
fn main {
  let name = match @env.get_env_var("EPANET_BENCHMARK") {
    Some(s) => s
    None => "net1"
  }
  let net = @epanet.load_benchmark(name).unwrap()
  if net.options.duration_sec > 0 {
    let eps = net.solve_eps().unwrap()
    if net.options.quality_mode != @epanet.None {
      let qual = net.solve_water_quality(eps).unwrap()
      println(@epanet.render_eps_report_html(net, eps, quality=qual))
    } else {
      println(@epanet.render_eps_report_html(net, eps))
    }
  } else {
    let snap = net.solve_steady_state().unwrap()
    println(@epanet.render_steady_report_html(net, snap))
  }
}
