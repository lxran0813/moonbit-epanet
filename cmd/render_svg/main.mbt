///|
/// Solve a named benchmark (`EPANET_BENCHMARK`, default `"net1"`) and emit a self-contained
/// SVG pressure/velocity schematic to stdout.
fn main {
  let name = match @env.get_env_var("EPANET_BENCHMARK") {
    Some(s) => s
    None => "net1"
  }
  let net = @epanet.load_benchmark(name).unwrap()
  let snap = net.solve_steady_state().unwrap()
  println(@epanet.render_hydraulic_svg(net, snap))
}
