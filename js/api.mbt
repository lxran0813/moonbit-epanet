///|
const SCHEMA_V1 : String = "moonbit.epanet.v1"

///|
fn strip_bom(text : String) -> String {
  if !text.is_empty() && text[0] == 0xFEFF {
    text.exact_view(start=1, end=text.length()).to_owned()
  } else {
    text
  }
}

///|
fn error_envelope(e : @epanet.EpanetError) -> Json {
  {
    "ok": ToJson::to_json(false),
    "schema": ToJson::to_json(SCHEMA_V1),
    "error": ToJson::to_json(e),
  }
}

///|
/// Parse and validate an EPANET `.inp` network without running hydraulic simulation, returning JSON.
#export_name("validate_inp_json")
pub fn validate_inp_json(inp_text : String) -> String {
  let clean = strip_bom(inp_text)
  let out : Json = match @epanet.Network::from_inp(clean) {
    Err(e) => error_envelope(e)
    Ok(net) =>
      match net.validate() {
        Err(e) => error_envelope(e)
        Ok(_) =>
          {
            "ok": ToJson::to_json(true),
            "schema": ToJson::to_json(SCHEMA_V1),
            "summary": {
              "junctions": ToJson::to_json(net.junctions.length()),
              "reservoirs": ToJson::to_json(net.reservoirs.length()),
              "tanks": ToJson::to_json(net.tanks.length()),
              "pipes": ToJson::to_json(net.pipes.length()),
              "pumps": ToJson::to_json(net.pumps.length()),
              "valves": ToJson::to_json(net.valves.length()),
              "patterns": ToJson::to_json(net.patterns.length()),
              "curves": ToJson::to_json(net.curves.length()),
              "controls": ToJson::to_json(net.controls.length()),
              "rules": ToJson::to_json(net.rules.length()),
              "sources": ToJson::to_json(net.sources.length()),
              "units": ToJson::to_json(net.options.units),
              "headloss": ToJson::to_json(net.options.headloss),
              "demand_model": ToJson::to_json(net.options.demand_model),
              "duration_sec": ToJson::to_json(net.options.duration_sec),
              "quality_mode": ToJson::to_json(net.options.quality_mode),
            },
          }
      }
  }
  out.stringify()
}

///|
/// Parse and solve steady-state hydraulics from an EPANET `.inp` document, returning JSON.
#export_name("solve_inp_json")
pub fn solve_inp_json(inp_text : String) -> String {
  let clean = strip_bom(inp_text)
  let out : Json = match @epanet.Network::from_inp(clean) {
    Err(e) => error_envelope(e)
    Ok(net) =>
      match net.solve_steady_state() {
        Err(e) => error_envelope(e)
        Ok(snap) =>
          {
            "ok": ToJson::to_json(true),
            "schema": ToJson::to_json(SCHEMA_V1),
            "snapshot": ToJson::to_json(snap),
          }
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
    Err(e) => error_envelope(e)
    Ok(net) =>
      match net.solve_eps() {
        Err(e) => error_envelope(e)
        Ok(eps) =>
          if net.options.quality_mode != @epanet.None {
            match net.solve_water_quality(eps) {
              Ok(q) =>
                {
                  "ok": ToJson::to_json(true),
                  "schema": ToJson::to_json(SCHEMA_V1),
                  "eps": ToJson::to_json(eps),
                  "quality": ToJson::to_json(q),
                }
              Err(_) =>
                {
                  "ok": ToJson::to_json(true),
                  "schema": ToJson::to_json(SCHEMA_V1),
                  "eps": ToJson::to_json(eps),
                }
            }
          } else {
            {
              "ok": ToJson::to_json(true),
              "schema": ToJson::to_json(SCHEMA_V1),
              "eps": ToJson::to_json(eps),
            }
          }
      }
  }
  out.stringify()
}

///|
/// Parse and solve both baseline and candidate `.inp` networks and compute regression `SnapshotDiff`.
#export_name("diff_inp_json")
pub fn diff_inp_json(
  baseline_inp : String,
  candidate_inp : String,
  head_tolerance : Double,
  flow_tolerance : Double,
) -> String {
  let out : Json = match @epanet.Network::from_inp(strip_bom(baseline_inp)) {
    Err(e) => error_envelope(e)
    Ok(net_b) =>
      match @epanet.Network::from_inp(strip_bom(candidate_inp)) {
        Err(e) => error_envelope(e)
        Ok(net_c) =>
          match net_b.solve_steady_state() {
            Err(e) => error_envelope(e)
            Ok(snap_b) =>
              match net_c.solve_steady_state() {
                Err(e) => error_envelope(e)
                Ok(snap_c) =>
                  match
                    @epanet.compare_snapshots(
                      snap_b, snap_c, head_tolerance, flow_tolerance,
                    ) {
                    Err(e) => error_envelope(e)
                    Ok(diff) =>
                      {
                        "ok": ToJson::to_json(true),
                        "schema": ToJson::to_json(SCHEMA_V1),
                        "diff": ToJson::to_json(diff),
                      }
                  }
              }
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
    Err(e) => error_envelope(e)
    Ok(net) =>
      match net.run_fire_flow_analysis(required_flow, min_pressure) {
        Err(e) => error_envelope(e)
        Ok(rep) =>
          {
            "ok": ToJson::to_json(true),
            "schema": ToJson::to_json(SCHEMA_V1),
            "report": ToJson::to_json(rep),
          }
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
    Err(e) => error_envelope(e)
    Ok(net) =>
      match net.run_n1_contingency(min_pressure) {
        Err(e) => error_envelope(e)
        Ok(rep) =>
          {
            "ok": ToJson::to_json(true),
            "schema": ToJson::to_json(SCHEMA_V1),
            "report": ToJson::to_json(rep),
          }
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
    Err(e) => error_envelope(e).stringify()
    Ok(net) =>
      match net.solve_steady_state() {
        Err(e) => error_envelope(e).stringify()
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
    Err(e) => error_envelope(e).stringify()
    Ok(net) =>
      if net.options.duration_sec > 0 {
        match net.solve_eps() {
          Err(e) => error_envelope(e).stringify()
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
          Err(e) => error_envelope(e).stringify()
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
    Err(e) => error_envelope(e).stringify()
    Ok(net) =>
      if net.options.duration_sec > 0 {
        match net.solve_eps() {
          Err(e) => error_envelope(e).stringify()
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
          Err(e) => error_envelope(e).stringify()
          Ok(snap) => @epanet.format_steady_report_text(net, snap)
        }
      }
  }
}
