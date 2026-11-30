///|
fn xml_escape(s : String) -> String {
  let sb = StringBuilder()
  for c in s {
    match c {
      '&' => sb.write_string("&amp;")
      '<' => sb.write_string("&lt;")
      '>' => sb.write_string("&gt;")
      '"' => sb.write_string("&quot;")
      _ => sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
fn fmt_dec2(v : Double) -> String {
  let rounded = @math.round(v * 100.0) / 100.0
  rounded.to_string()
}

///|
/// Map normalized [0, 1] scalar (pressure or velocity) to a clean colorblind-friendly hex palette.
fn palette_pressure(t : Double) -> String {
  let x = t.max(0.0).min(1.0)
  if x < 0.25 {
    "#d93829" // low pressure red
  } else if x < 0.50 {
    "#e68a1e" // caution amber
  } else if x < 0.75 {
    "#2a9d8f" // nominal teal
  } else {
    "#1d4ed8" // high pressure blue
  }
}

///|
fn palette_velocity(t : Double) -> String {
  let x = t.max(0.0).min(1.0)
  if x < 0.33 {
    "#64748b" // low velocity slate
  } else if x < 0.67 {
    "#0284c7" // moderate flow sky
  } else {
    "#b91c1c" // high velocity crimson
  }
}

///|
/// Render a self-contained SVG hydraulic schematic showing junctions colored by pressure,
/// reservoirs/tanks, pumps/valves, pipes scaled by velocity with flow direction arrows, and a legend.
/// Uses `[COORDINATES]` when present, or a deterministic circular fallback layout otherwise.
pub fn render_hydraulic_svg(
  net : Network,
  snap : HydraulicSnapshot,
  width~ : Int32 = 960,
  height~ : Int32 = 640,
) -> String {
  let w = (if width < 400 { 400 } else { width }).to_double()
  let h = (if height < 300 { 300 } else { height }).to_double()
  let pad_x = 72.0
  let pad_y = 76.0
  let legend_h = 56.0

  // Gather coordinates for every node (fallback to deterministic circle if coordinates missing)
  let raw_x : Map[String, Double] = Map([])
  let raw_y : Map[String, Double] = Map([])
  let mut missing_any = false
  for j in net.junctions {
    match (j.x, j.y) {
      (Some(xv), Some(yv)) => {
        raw_x[j.id] = xv
        raw_y[j.id] = yv
      }
      _ => missing_any = true
    }
  }
  for r in net.reservoirs {
    match (r.x, r.y) {
      (Some(xv), Some(yv)) => {
        raw_x[r.id] = xv
        raw_y[r.id] = yv
      }
      _ => missing_any = true
    }
  }
  for t in net.tanks {
    match (t.x, t.y) {
      (Some(xv), Some(yv)) => {
        raw_x[t.id] = xv
        raw_y[t.id] = yv
      }
      _ => missing_any = true
    }
  }
  if missing_any {
    let n = snap.nodes.length()
    for i in 0..<n {
      let id = snap.nodes[i].id
      if !raw_x.contains(id) {
        let ang = 2.0 * @math.PI * i.to_double() / n.max(1).to_double()
        raw_x[id] = 100.0 * @math.cos(ang)
        raw_y[id] = 100.0 * @math.sin(ang)
      }
    }
  }

  let mut min_x = 1.0e30
  let mut max_x = -1.0e30
  let mut min_y = 1.0e30
  let mut max_y = -1.0e30
  for nd in snap.nodes {
    let xv = raw_x[nd.id]
    let yv = raw_y[nd.id]
    if xv < min_x {
      min_x = xv
    }
    if xv > max_x {
      max_x = xv
    }
    if yv < min_y {
      min_y = yv
    }
    if yv > max_y {
      max_y = yv
    }
  }
  let span_x = (max_x - min_x).max(1.0)
  let span_y = (max_y - min_y).max(1.0)
  let draw_w = w - 2.0 * pad_x
  let draw_h = h - pad_y - legend_h - 48.0
  let scale = (draw_w / span_x).min(draw_h / span_y)
  let offset_x = pad_x + 0.5 * (draw_w - span_x * scale)
  let offset_y = pad_y + 0.5 * (draw_h - span_y * scale)

  let sx : Map[String, Double] = Map([])
  let sy : Map[String, Double] = Map([])
  for nd in snap.nodes {
    sx[nd.id] = offset_x + (raw_x[nd.id] - min_x) * scale
    // Flip Y so north is up
    sy[nd.id] = offset_y + (max_y - raw_y[nd.id]) * scale
  }

  let p_min = snap.audit.min_pressure
  let p_max = snap.audit.max_pressure
  let p_span = (p_max - p_min).max(1.0e-6)
  let v_max = snap.audit.max_velocity.max(1.0e-6)

  let sb = StringBuilder()
  sb.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"" +
    fmt_dec2(w) +
    "\" height=\"" +
    fmt_dec2(h) +
    "\" viewBox=\"0 0 " +
    fmt_dec2(w) +
    " " +
    fmt_dec2(h) +
    "\">\n",
  )
  sb.write_string("  <rect width=\"100%\" height=\"100%\" fill=\"#f8fafc\"/>\n")

  // Title header
  let title_txt = if net.title.length() > 0 {
    net.title[0]
  } else {
    "MoonBit EPANET Hydraulic Network"
  }
  let cert_tag = if snap.audit.certified { "CERTIFIED" } else { "UNVERIFIED" }
  sb.write_string(
    "  <text x=\"24\" y=\"32\" font-family=\"monospace\" font-size=\"16\" font-weight=\"bold\" fill=\"#0f172a\">" +
    xml_escape(title_txt) +
    "</text>\n",
  )
  sb.write_string(
    "  <text x=\"24\" y=\"52\" font-family=\"monospace\" font-size=\"11\" fill=\"#475569\">Units: " +
    snap.units.to_inp_name() +
    " | Formula: " +
    snap.headloss_formula.to_inp_name() +
    " | t=" +
    snap.time_sec.to_string() +
    "s | Audit: " +
    cert_tag +
    "</text>\n",
  )

  // Draw links + midpoint direction arrows
  for lr in snap.links {
    let x1 = sx[lr.node1]
    let y1 = sy[lr.node1]
    let x2 = sx[lr.node2]
    let y2 = sy[lr.node2]
    let mx = 0.5 * (x1 + x2)
    let my = 0.5 * (y1 + y2)
    let color = if lr.status == Closed {
      "#cbd5e1"
    } else if lr.kind == PumpLink {
      "#7c3aed"
    } else if lr.kind == ValveLink {
      "#0d9488"
    } else {
      palette_velocity(lr.velocity / v_max)
    }
    let stroke_w = if lr.status == Closed {
      1.5
    } else {
      2.0 + 3.0 * (lr.velocity / v_max).min(1.0)
    }
    let dash = if lr.status == Closed {
      " stroke-dasharray=\"6,4\""
    } else {
      ""
    }
    sb.write_string(
      "  <line x1=\"" +
      fmt_dec2(x1) +
      "\" y1=\"" +
      fmt_dec2(y1) +
      "\" x2=\"" +
      fmt_dec2(x2) +
      "\" y2=\"" +
      fmt_dec2(y2) +
      "\" stroke=\"" +
      color +
      "\" stroke-width=\"" +
      fmt_dec2(stroke_w) +
      "\"" +
      dash +
      "/>\n",
    )

    // Direction arrow when open and flowing
    if lr.status != Closed && lr.flow.abs() > 1.0e-6 {
      let dx = if lr.flow >= 0.0 { x2 - x1 } else { x1 - x2 }
      let dy = if lr.flow >= 0.0 { y2 - y1 } else { y1 - y2 }
      let len = @math.hypot(dx, dy).max(1.0)
      let ux = dx / len
      let uy = dy / len
      let px = -uy
      let py = ux
      let tip_x = mx + 6.0 * ux
      let tip_y = my + 6.0 * uy
      let b1_x = mx - 4.0 * ux + 4.0 * px
      let b1_y = my - 4.0 * uy + 4.0 * py
      let b2_x = mx - 4.0 * ux - 4.0 * px
      let b2_y = my - 4.0 * uy - 4.0 * py
      sb.write_string(
        "  <polygon points=\"" +
        fmt_dec2(tip_x) +
        "," +
        fmt_dec2(tip_y) +
        " " +
        fmt_dec2(b1_x) +
        "," +
        fmt_dec2(b1_y) +
        " " +
        fmt_dec2(b2_x) +
        "," +
        fmt_dec2(b2_y) +
        "\" fill=\"" +
        color +
        "\"/>\n",
      )
    }

    // Pump / Valve symbol badge
    if lr.kind == PumpLink {
      sb.write_string(
        "  <circle cx=\"" +
        fmt_dec2(mx) +
        "\" cy=\"" +
        fmt_dec2(my) +
        "\" r=\"8\" fill=\"#ede9fe\" stroke=\"#7c3aed\" stroke-width=\"2\"/>\n",
      )
    } else if lr.kind == ValveLink {
      sb.write_string(
        "  <rect x=\"" +
        fmt_dec2(mx - 6.0) +
        "\" y=\"" +
        fmt_dec2(my - 6.0) +
        "\" width=\"12\" height=\"12\" fill=\"#ccfbf1\" stroke=\"#0d9488\" stroke-width=\"2\"/>\n",
      )
    }
  }

  // Draw nodes with labels
  for nd in snap.nodes {
    let x = sx[nd.id]
    let y = sy[nd.id]
    match nd.kind {
      ReservoirNode => {
        sb.write_string(
          "  <rect x=\"" +
          fmt_dec2(x - 10.0) +
          "\" y=\"" +
          fmt_dec2(y - 10.0) +
          "\" width=\"20\" height=\"20\" fill=\"#0f172a\" stroke=\"#38bdf8\" stroke-width=\"2\"/>\n",
        )
        sb.write_string(
          "  <text x=\"" +
          fmt_dec2(x + 13.0) +
          "\" y=\"" +
          fmt_dec2(y + 4.0) +
          "\" font-family=\"monospace\" font-size=\"10\" font-weight=\"bold\" fill=\"#0f172a\">R:" +
          xml_escape(nd.id) +
          " (H=" +
          fmt_dec2(nd.head) +
          ")</text>\n",
        )
      }
      TankNode => {
        sb.write_string(
          "  <rect x=\"" +
          fmt_dec2(x - 9.0) +
          "\" y=\"" +
          fmt_dec2(y - 11.0) +
          "\" width=\"18\" height=\"22\" rx=\"4\" fill=\"#0369a1\" stroke=\"#bae6fd\" stroke-width=\"2\"/>\n",
        )
        sb.write_string(
          "  <text x=\"" +
          fmt_dec2(x + 13.0) +
          "\" y=\"" +
          fmt_dec2(y + 4.0) +
          "\" font-family=\"monospace\" font-size=\"10\" font-weight=\"bold\" fill=\"#0369a1\">T:" +
          xml_escape(nd.id) +
          " (P=" +
          fmt_dec2(nd.pressure) +
          ")</text>\n",
        )
      }
      JunctionNode => {
        let col = palette_pressure((nd.pressure - p_min) / p_span)
        sb.write_string(
          "  <circle cx=\"" +
          fmt_dec2(x) +
          "\" cy=\"" +
          fmt_dec2(y) +
          "\" r=\"6.5\" fill=\"" +
          col +
          "\" stroke=\"#ffffff\" stroke-width=\"1.5\"/>\n",
        )
        sb.write_string(
          "  <text x=\"" +
          fmt_dec2(x + 9.0) +
          "\" y=\"" +
          fmt_dec2(y + 3.0) +
          "\" font-family=\"monospace\" font-size=\"9.5\" fill=\"#1e293b\">" +
          xml_escape(nd.id) +
          " (" +
          fmt_dec2(nd.pressure) +
          ")</text>\n",
        )
      }
    }
  }

  // Footer legend bar
  let ly = h - 32.0
  sb.write_string(
    "  <line x1=\"24\" y1=\"" +
    fmt_dec2(ly - 18.0) +
    "\" x2=\"" +
    fmt_dec2(w - 24.0) +
    "\" y2=\"" +
    fmt_dec2(ly - 18.0) +
    "\" stroke=\"#cbd5e1\" stroke-width=\"1\"/>\n",
  )
  sb.write_string(
    "  <text x=\"24\" y=\"" +
    fmt_dec2(ly) +
    "\" font-family=\"monospace\" font-size=\"10.5\" fill=\"#334155\">Pressure range: [" +
    fmt_dec2(p_min) +
    ", " +
    fmt_dec2(p_max) +
    "] | Max velocity: " +
    fmt_dec2(snap.audit.max_velocity) +
    " | Supply: " +
    fmt_dec2(snap.audit.total_supply) +
    " | Max mass err: " +
    snap.audit.max_mass_imbalance.to_string() +
    "</text>\n",
  )
  sb.write_string("</svg>\n")
  sb.to_string()
}
