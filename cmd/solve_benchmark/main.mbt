///|
/// Solve a named benchmark (`EPANET_BENCHMARK`, default `"two_loop"`) in steady-state
/// or EPS + water-quality mode (`EPANET_MODE=eps`), emitting full machine-readable JSON.
/// Runs identically across JS, Wasm-GC, and Native targets.
fn main {
  let name = match @env.get_env_var("EPANET_BENCHMARK") {
    Some(s) => s
    None => "two_loop"
  }
  let mode = match @env.get_env_var("EPANET_MODE") {
    Some(s) => s
    None => "steady"
  }
  match @epanet.load_benchmark(name) {
    Err(e) => {
      let err_json : Json = {
        "ok": ToJson::to_json(false),
        "error": ToJson::to_json(e),
      }
      println(err_json.stringify())
      @env.exit(2)
    }
    Ok(net) =>
      if mode == "quality" {
        match net.solve_eps() {
          Err(e) => {
            let err_json : Json = {
              "ok": ToJson::to_json(false),
              "error": ToJson::to_json(e),
            }
            println(err_json.stringify())
            @env.exit(3)
          }
          Ok(eps) =>
            match net.solve_water_quality(eps) {
              Err(e) => {
                let err_json : Json = {
                  "ok": ToJson::to_json(false),
                  "error": ToJson::to_json(e),
                }
                println(err_json.stringify())
                @env.exit(3)
              }
              Ok(qual) => {
                let out : Json = {
                  "ok": ToJson::to_json(true),
                  "eps": ToJson::to_json(eps),
                  "quality": ToJson::to_json(qual),
                }
                println(out.stringify())
              }
            }
        }
      } else if mode == "eps" {
        match net.solve_eps() {
          Err(e) => {
            let err_json : Json = {
              "ok": ToJson::to_json(false),
              "error": ToJson::to_json(e),
            }
            println(err_json.stringify())
            @env.exit(3)
          }
          Ok(eps) => {
            let out : Json = {
              "ok": ToJson::to_json(true),
              "eps": ToJson::to_json(eps),
            }
            println(out.stringify())
          }
        }
      } else {
        match net.solve_steady_state() {
          Err(e) => {
            let err_json : Json = {
              "ok": ToJson::to_json(false),
              "error": ToJson::to_json(e),
            }
            println(err_json.stringify())
            @env.exit(3)
          }
          Ok(snap) => {
            let out : Json = {
              "ok": ToJson::to_json(true),
              "snapshot": ToJson::to_json(snap),
            }
            println(out.stringify())
          }
        }
      }
  }
}
