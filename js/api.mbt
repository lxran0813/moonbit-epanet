///|
fn strip_bom(text : String) -> String {
  if !text.is_empty() && text[0] == 0xFEFF {
    text.exact_view(start=1, end=text.length()).to_owned()
  } else {
    text
  }
}

///|
/// Parse and solve steady-state hydraulics from an EPANET `.inp` document, returning JSON.
#export_name("solve_inp_json")
pub fn solve_inp_json(inp_text : String) -> String {
  let clean = strip_bom(inp_text)
  let out : Json = match @epanet.Network::from_inp(clean) {
    Err(e) => { "ok": ToJson::to_json(false), "error": ToJson::to_json(e) }
    Ok(net) =>
      match net.solve_steady_state() {
        Err(e) => { "ok": ToJson::to_json(false), "error": ToJson::to_json(e) }
        Ok(snap) =>
          { "ok": ToJson::to_json(true), "snapshot": ToJson::to_json(snap) }
      }
  }
  out.stringify()
}

///|
/// Parse and run Extended-Period Simulation (EPS) + optional water quality from `.inp`, returning JSON.
#export_name("solve_eps_json")
pub fn solve_eps_json(inp_text : String) -> String {
  let clean = strip_bom(inp_text)
  let out : Json = match @epanet.Network::from_inp(clean) {
    Err(e) => { "ok": ToJson::to_json(false), "error": ToJson::to_json(e) }
    Ok(net) =>
      match net.solve_eps() {
        Err(e) => { "ok": ToJson::to_json(false), "error": ToJson::to_json(e) }
        Ok(eps) =>
          if net.options.quality_mode != @epanet.None {
            match net.solve_water_quality(eps) {
              Ok(q) =>
                {
                  "ok": ToJson::to_json(true),
                  "eps": ToJson::to_json(eps),
                  "quality": ToJson::to_json(q),
                }
              Err(_) =>
                { "ok": ToJson::to_json(true), "eps": ToJson::to_json(eps) }
            }
          } else {
            { "ok": ToJson::to_json(true), "eps": ToJson::to_json(eps) }
          }
      }
  }
  out.stringify()
}

///|
/// Parse `.inp` and run fire-flow adequacy analysis, returning JSON.
#export_name("fire_flow_json")
pub fn fire_flow_json(
  inp_text : String,
  required_flow : Double,
  min_pressure : Double,
) -> String {
  let clean = strip_bom(inp_text)
  let out : Json = match @epanet.Network::from_inp(clean) {
    Err(e) => { "ok": ToJson::to_json(false), "error": ToJson::to_json(e) }
    Ok(net) =>
      match net.run_fire_flow_analysis(required_flow, min_pressure) {
        Err(e) => { "ok": ToJson::to_json(false), "error": ToJson::to_json(e) }
        Ok(rep) =>
          { "ok": ToJson::to_json(true), "report": ToJson::to_json(rep) }
      }
  }
  out.stringify()
}

///|
/// Parse `.inp` and run N-1 single-pipe outage contingency ranking, returning JSON.
#export_name("n1_contingency_json")
pub fn n1_contingency_json(inp_text : String, min_pressure : Double) -> String {
  let clean = strip_bom(inp_text)
  let out : Json = match @epanet.Network::from_inp(clean) {
    Err(e) => { "ok": ToJson::to_json(false), "error": ToJson::to_json(e) }
    Ok(net) =>
      match net.run_n1_contingency(min_pressure) {
        Err(e) => { "ok": ToJson::to_json(false), "error": ToJson::to_json(e) }
        Ok(rep) =>
          { "ok": ToJson::to_json(true), "report": ToJson::to_json(rep) }
      }
  }
  out.stringify()
}

///|
/// Parse `.inp`, solve steady-state hydraulics, and return SVG schematic markup (or JSON error).
#export_name("render_svg_from_inp")
pub fn render_svg_from_inp(inp_text : String) -> String {
  let clean = strip_bom(inp_text)
  match @epanet.Network::from_inp(clean) {
    Err(e) => {
      let err : Json = {
        "ok": ToJson::to_json(false),
        "error": ToJson::to_json(e),
      }
      err.stringify()
    }
    Ok(net) =>
      match net.solve_steady_state() {
        Err(e) => {
          let err : Json = {
            "ok": ToJson::to_json(false),
            "error": ToJson::to_json(e),
          }
          err.stringify()
        }
        Ok(snap) => @epanet.render_hydraulic_svg(net, snap)
      }
  }
}

///|
/// Parse `.inp`, run steady-state or EPS (+ water quality if enabled), and return a
/// standalone offline HTML engineering dashboard (or JSON error).
#export_name("render_report_html_from_inp")
pub fn render_report_html_from_inp(inp_text : String) -> String {
  let clean = strip_bom(inp_text)
  match @epanet.Network::from_inp(clean) {
    Err(e) => {
      let err : Json = {
        "ok": ToJson::to_json(false),
        "error": ToJson::to_json(e),
      }
      err.stringify()
    }
    Ok(net) =>
      if net.options.duration_sec > 0 {
        match net.solve_eps() {
          Err(e) => {
            let err : Json = {
              "ok": ToJson::to_json(false),
              "error": ToJson::to_json(e),
            }
            err.stringify()
          }
          Ok(eps) =>
            if net.options.quality_mode != @epanet.None {
              match net.solve_water_quality(eps) {
                Ok(q) => @epanet.render_eps_report_html(net, eps, quality=q)
                Err(_) => @epanet.render_eps_report_html(net, eps)
              }
            } else {
              @epanet.render_eps_report_html(net, eps)
            }
        }
      } else {
        match net.solve_steady_state() {
          Err(e) => {
            let err : Json = {
              "ok": ToJson::to_json(false),
              "error": ToJson::to_json(e),
            }
            err.stringify()
          }
          Ok(snap) => @epanet.render_steady_report_html(net, snap)
        }
      }
  }
}

///|
/// Parse `.inp`, run steady-state or EPS (+ water quality if enabled), and return an
/// EPANET 2.2-style plain-text `.rpt` engineering report (or JSON error).
#export_name("format_report_text_from_inp")
pub fn format_report_text_from_inp(inp_text : String) -> String {
  let clean = strip_bom(inp_text)
  match @epanet.Network::from_inp(clean) {
    Err(e) => {
      let err : Json = {
        "ok": ToJson::to_json(false),
        "error": ToJson::to_json(e),
      }
      err.stringify()
    }
    Ok(net) =>
      if net.options.duration_sec > 0 {
        match net.solve_eps() {
          Err(e) => {
            let err : Json = {
              "ok": ToJson::to_json(false),
              "error": ToJson::to_json(e),
            }
            err.stringify()
          }
          Ok(eps) =>
            if net.options.quality_mode != @epanet.None {
              match net.solve_water_quality(eps) {
                Ok(q) => @epanet.format_eps_report_text(net, eps, quality=q)
                Err(_) => @epanet.format_eps_report_text(net, eps)
              }
            } else {
              @epanet.format_eps_report_text(net, eps)
            }
        }
      } else {
        match net.solve_steady_state() {
          Err(e) => {
            let err : Json = {
              "ok": ToJson::to_json(false),
              "error": ToJson::to_json(e),
            }
            err.stringify()
          }
          Ok(snap) => @epanet.format_steady_report_text(net, snap)
        }
      }
  }
}
