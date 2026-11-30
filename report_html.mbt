///|
fn render_svg_timeseries(
  title : String,
  y_unit : String,
  times_hr : Array[Double],
  series : Array[(String, String, Array[Double])], // (label, color, values)
  width~ : Int32 = 460,
  height~ : Int32 = 220,
) -> String {
  let w = width.to_double()
  let h = height.to_double()
  let pad_l = 52.0
  let pad_r = 18.0
  let pad_t = 32.0
  let pad_b = 34.0
  let pw = w - pad_l - pad_r
  let ph = h - pad_t - pad_b

  let mut min_t = 0.0
  let mut max_t = 1.0
  if times_hr.length() > 0 {
    min_t = times_hr[0]
    max_t = times_hr[times_hr.length() - 1]
    if max_t <= min_t {
      max_t = min_t + 1.0
    }
  }
  let mut min_y = 1.0e30
  let mut max_y = -1.0e30
  for s in series {
    for v in s.2 {
      if v < min_y {
        min_y = v
      }
      if v > max_y {
        max_y = v
      }
    }
  }
  if min_y > 1.0e29 {
    min_y = 0.0
    max_y = 1.0
  }
  if (max_y - min_y).abs() < 1.0e-6 {
    min_y -= 1.0
    max_y += 1.0
  }
  let span_t = max_t - min_t
  let span_y = max_y - min_y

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
  sb.write_string(
    "  <rect width=\"100%\" height=\"100%\" rx=\"8\" fill=\"#ffffff\" stroke=\"#e2e8f0\"/>\n",
  )
  sb.write_string(
    "  <text x=\"16\" y=\"20\" font-family=\"system-ui,sans-serif\" font-size=\"12\" font-weight=\"600\" fill=\"#0f172a\">" +
    xml_escape(title) +
    " (" +
    xml_escape(y_unit) +
    ")</text>\n",
  )

  // Horizontal grid lines (4 intervals)
  for g in 0..<=4 {
    let frac = g.to_double() / 4.0
    let y = pad_t + ph * (1.0 - frac)
    let val = min_y + span_y * frac
    sb.write_string(
      "  <line x1=\"" +
      fmt_dec2(pad_l) +
      "\" y1=\"" +
      fmt_dec2(y) +
      "\" x2=\"" +
      fmt_dec2(w - pad_r) +
      "\" y2=\"" +
      fmt_dec2(y) +
      "\" stroke=\"#f1f5f9\" stroke-width=\"1\"/>\n",
    )
    sb.write_string(
      "  <text x=\"" +
      fmt_dec2(pad_l - 6.0) +
      "\" y=\"" +
      fmt_dec2(y + 3.0) +
      "\" text-anchor=\"end\" font-family=\"monospace\" font-size=\"9\" fill=\"#64748b\">" +
      fmt_dec2(val) +
      "</text>\n",
    )
  }

  // Axes
  sb.write_string(
    "  <line x1=\"" +
    fmt_dec2(pad_l) +
    "\" y1=\"" +
    fmt_dec2(pad_t + ph) +
    "\" x2=\"" +
    fmt_dec2(w - pad_r) +
    "\" y2=\"" +
    fmt_dec2(pad_t + ph) +
    "\" stroke=\"#94a3b8\" stroke-width=\"1\"/>\n",
  )
  sb.write_string(
    "  <text x=\"" +
    fmt_dec2(pad_l) +
    "\" y=\"" +
    fmt_dec2(h - 10.0) +
    "\" font-family=\"monospace\" font-size=\"9\" fill=\"#64748b\">" +
    fmt_dec2(min_t) +
    "h</text>\n",
  )
  sb.write_string(
    "  <text x=\"" +
    fmt_dec2(w - pad_r) +
    "\" y=\"" +
    fmt_dec2(h - 10.0) +
    "\" text-anchor=\"end\" font-family=\"monospace\" font-size=\"9\" fill=\"#64748b\">" +
    fmt_dec2(max_t) +
    "h</text>\n",
  )

  // Series polylines + legend items
  let mut lx = w - pad_r
  for s in series {
    let (label, color, vals) = s
    if vals.length() > 0 {
      let pts = StringBuilder()
      for i in 0..<vals.length() {
        let tx = if i < times_hr.length() { times_hr[i] } else { max_t }
        let px = pad_l + (tx - min_t) / span_t * pw
        let py = pad_t + ph * (1.0 - (vals[i] - min_y) / span_y)
        if i > 0 {
          pts.write_char(' ')
        }
        pts.write_string(fmt_dec2(px) + "," + fmt_dec2(py))
      }
      sb.write_string(
        "  <polyline fill=\"none\" stroke=\"" +
        color +
        "\" stroke-width=\"2\" points=\"" +
        pts.to_string() +
        "\"/>\n",
      )
      sb.write_string(
        "  <text x=\"" +
        fmt_dec2(lx) +
        "\" y=\"20\" text-anchor=\"end\" font-family=\"monospace\" font-size=\"9.5\" font-weight=\"600\" fill=\"" +
        color +
        "\">" +
        xml_escape(label) +
        "</text>\n",
      )
      lx -= label.length().to_double() * 6.5 + 14.0
    }
  }

  sb.write_string("</svg>\n")
  sb.to_string()
}

///|
fn report_html_head(title : String) -> String {
  "<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\"/>\n<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"/>\n<title>" +
  xml_escape(title) +
  "</title>\n<style>\n" +
  "body{font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#f1f5f9;color:#0f172a;margin:0;padding:24px;line-height:1.5}\n" +
  ".wrap{max-width:1120px;margin:0 auto}\n" +
  ".hero{background:#0f172a;color:#f8fafc;padding:20px 24px;border-radius:12px;margin-bottom:20px;display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:12px}\n" +
  ".hero h1{margin:0;font-size:20px}.meta{font-size:12px;color:#94a3b8;font-family:monospace}\n" +
  ".badge{padding:6px 12px;border-radius:999px;font-weight:700;font-size:12px;font-family:monospace}\n" +
  ".ok{background:#10b981;color:#052e16}.warn{background:#ef4444;color:#ffffff}\n" +
  ".grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(175px,1fr));gap:12px;margin-bottom:20px}\n" +
  ".card{background:#ffffff;border:1px solid #e2e8f0;border-radius:10px;padding:14px 16px}\n" +
  ".card .k{font-size:11px;text-transform:uppercase;color:#64748b;letter-spacing:.04em}\n" +
  ".card .v{font-size:20px;font-weight:700;margin-top:4px;font-family:monospace}\n" +
  ".card .s{font-size:11px;color:#64748b;margin-top:2px;font-family:monospace}\n" +
  ".panel{background:#ffffff;border:1px solid #e2e8f0;border-radius:12px;padding:18px;margin-bottom:20px;overflow-x:auto}\n" +
  ".panel h2{margin:0 0 12px;font-size:15px;color:#0f172a}\n" +
  ".charts{display:grid;grid-template-columns:repeat(auto-fit,minmax(420px,1fr));gap:14px;margin-bottom:20px}\n" +
  "table{width:100%;border-collapse:collapse;font-size:12px;font-family:monospace}\n" +
  "th,td{padding:7px 10px;border-bottom:1px solid #e2e8f0;text-align:right}\n" +
  "th:first-child,td:first-child,th:nth-child(2),td:nth-child(2){text-align:left}\n" +
  "th{background:#f8fafc;color:#475569;font-weight:600}\n" +
  "tr:hover td{background:#f8fafc}\n" +
  "footer{text-align:center;font-size:11px;color:#64748b;margin-top:18px;font-family:monospace}\n" +
  "</style>\n</head>\n<body>\n<div class=\"wrap\">\n"
}

///|
fn write_nodes_and_links_tables(
  sb : StringBuilder,
  snap : HydraulicSnapshot,
) -> Unit {
  sb.write_string(
    "<div class=\"panel\"><h2>Node Hydraulic State (t=" +
    snap.time_sec.to_string() +
    "s)</h2><table>\n",
  )
  sb.write_string(
    "<thead><tr><th>ID</th><th>Kind</th><th>Elev</th><th>Req Demand</th><th>Delivered</th><th>Deficit</th><th>Head</th><th>Pressure</th></tr></thead><tbody>\n",
  )
  for nd in snap.nodes {
    let kstr = match nd.kind {
      JunctionNode => "Junction"
      ReservoirNode => "Reservoir"
      TankNode => "Tank"
    }
    sb.write_string(
      "<tr><td>" +
      xml_escape(nd.id) +
      "</td><td>" +
      kstr +
      "</td><td>" +
      fmt_dec2(nd.elevation) +
      "</td><td>" +
      fmt_dec2(nd.demand_requested) +
      "</td><td>" +
      fmt_dec2(nd.demand) +
      "</td><td>" +
      fmt_dec2(nd.demand_deficit) +
      "</td><td>" +
      fmt_dec2(nd.head) +
      "</td><td>" +
      fmt_dec2(nd.pressure) +
      "</td></tr>\n",
    )
  }
  sb.write_string("</tbody></table></div>\n")

  sb.write_string("<div class=\"panel\"><h2>Link Hydraulic State</h2><table>\n")
  sb.write_string(
    "<thead><tr><th>ID</th><th>Route</th><th>Status</th><th>Flow</th><th>Velocity</th><th>Headloss</th><th>Friction f</th><th>Power (kW)</th></tr></thead><tbody>\n",
  )
  for lk in snap.links {
    sb.write_string(
      "<tr><td>" +
      xml_escape(lk.id) +
      "</td><td>" +
      xml_escape(lk.node1) +
      " -> " +
      xml_escape(lk.node2) +
      "</td><td>" +
      lk.status.to_inp_name() +
      "</td><td>" +
      fmt_dec2(lk.flow) +
      "</td><td>" +
      fmt_dec2(lk.velocity) +
      "</td><td>" +
      fmt_dec2(lk.headloss) +
      "</td><td>" +
      fmt_dec2(lk.friction_factor) +
      "</td><td>" +
      fmt_dec2(lk.power_kw) +
      "</td></tr>\n",
    )
  }
  sb.write_string("</tbody></table></div>\n")
}

///|
/// Generate a self-contained offline HTML engineering report (KPI cards, embedded SVG
/// network schematic, conservation audit certificate, and full node/link tables) for a
/// steady-state hydraulic snapshot.
pub fn render_steady_report_html(
  net : Network,
  snap : HydraulicSnapshot,
) -> String {
  let title = if net.title.length() > 0 {
    net.title[0]
  } else {
    "MoonBit EPANET Hydraulic Report"
  }
  let a = snap.audit
  let sb = StringBuilder()
  sb.write_string(report_html_head(title))

  let badge_cls = if a.certified { "badge ok" } else { "badge warn" }
  let badge_txt = if a.certified { "AUDIT CERTIFIED" } else { "AUDIT FAILED" }
  sb.write_string(
    "<div class=\"hero\"><div><h1>" +
    xml_escape(title) +
    "</h1><div class=\"meta\">Model: " +
    a.demand_model.to_inp_name() +
    " | Formula: " +
    snap.headloss_formula.to_inp_name() +
    " | Units: " +
    snap.units.to_inp_name() +
    " | GGA Iterations: " +
    snap.iterations.to_string() +
    "</div></div><span class=\"" +
    badge_cls +
    "\">" +
    badge_txt +
    "</span></div>\n",
  )

  sb.write_string("<div class=\"grid\">\n")
  sb.write_string(
    "<div class=\"card\"><div class=\"k\">Total Supply</div><div class=\"v\">" +
    fmt_dec2(a.total_supply) +
    "</div><div class=\"s\">" +
    snap.units.to_inp_name() +
    "</div></div>\n",
  )
  sb.write_string(
    "<div class=\"card\"><div class=\"k\">Serviceability (DSI)</div><div class=\"v\">" +
    fmt_dec2(a.demand_satisfaction_ratio * 100.0) +
    "%</div><div class=\"s\">Deficit: " +
    fmt_dec2(a.total_demand_deficit) +
    "</div></div>\n",
  )
  sb.write_string(
    "<div class=\"card\"><div class=\"k\">Pressure Envelope</div><div class=\"v\">" +
    fmt_dec2(a.min_pressure) +
    " .. " +
    fmt_dec2(a.max_pressure) +
    "</div><div class=\"s\">Min @ " +
    xml_escape(a.min_pressure_node) +
    "</div></div>\n",
  )
  sb.write_string(
    "<div class=\"card\"><div class=\"k\">Peak Velocity</div><div class=\"v\">" +
    fmt_dec2(a.max_velocity) +
    "</div><div class=\"s\">Link " +
    xml_escape(a.max_velocity_link) +
    "</div></div>\n",
  )
  sb.write_string(
    "<div class=\"card\"><div class=\"k\">Mass Residual</div><div class=\"v\">" +
    a.max_mass_imbalance.to_string() +
    "</div><div class=\"s\">Headloss err: " +
    a.max_headloss_residual.to_string() +
    "</div></div>\n",
  )
  sb.write_string("</div>\n")

  sb.write_string("<div class=\"panel\"><h2>Hydraulic Network Map</h2>\n")
  sb.write_string(render_hydraulic_svg(net, snap, width=960, height=520))
  sb.write_string("</div>\n")

  write_nodes_and_links_tables(sb, snap)
  sb.write_string(
    "<footer>Generated by pure MoonBit lxran0813/epanet (zero external dependencies)</footer>\n</div>\n</body>\n</html>\n",
  )
  sb.to_string()
}

///|
/// Generate a self-contained offline HTML engineering dashboard for an Extended-Period
/// Simulation (EPS) with optional water quality results, embedding multi-panel SVG
/// time-series charts, pump energy/tariff breakdowns, network schematic, and final tables.
pub fn render_eps_report_html(
  net : Network,
  eps : EpsResult,
  quality? : QualityResult,
) -> String {
  if eps.snapshots.length() == 0 {
    return report_html_head("Empty EPS Report") + "</div></body></html>\n"
  }
  let title = if net.title.length() > 0 {
    net.title[0]
  } else {
    "MoonBit EPANET Extended-Period Dashboard"
  }
  let s = eps.summary
  let last_snap = eps.snapshots[eps.snapshots.length() - 1]
  let sb = StringBuilder()
  sb.write_string(report_html_head(title))

  let badge_cls = if s.all_certified && s.all_converged {
    "badge ok"
  } else {
    "badge warn"
  }
  let badge_txt = if s.all_certified && s.all_converged {
    "ALL " + s.step_count.to_string() + " STEPS CERTIFIED"
  } else {
    "AUDIT WARNING"
  }
  sb.write_string(
    "<div class=\"hero\"><div><h1>" +
    xml_escape(title) +
    "</h1><div class=\"meta\">EPS Steps: " +
    s.step_count.to_string() +
    " | Model: " +
    net.options.demand_model.to_inp_name() +
    " | Formula: " +
    net.options.headloss.to_inp_name() +
    " | Units: " +
    eps.units.to_inp_name() +
    "</div></div><span class=\"" +
    badge_cls +
    "\">" +
    badge_txt +
    "</span></div>\n",
  )

  // KPI cards
  sb.write_string("<div class=\"grid\">\n")
  sb.write_string(
    "<div class=\"card\"><div class=\"k\">Min / Max Pressure</div><div class=\"v\">" +
    fmt_dec2(s.min_pressure) +
    " / " +
    fmt_dec2(s.max_pressure) +
    "</div><div class=\"s\">Min @ " +
    xml_escape(s.min_pressure_node) +
    " (t=" +
    s.min_pressure_time_sec.to_string() +
    "s)</div></div>\n",
  )
  sb.write_string(
    "<div class=\"card\"><div class=\"k\">Min Serviceability</div><div class=\"v\">" +
    fmt_dec2(s.min_demand_satisfaction * 100.0) +
    "%</div><div class=\"s\">" +
    net.options.demand_model.to_inp_name() +
    "</div></div>\n",
  )
  sb.write_string(
    "<div class=\"card\"><div class=\"k\">Pump Energy</div><div class=\"v\">" +
    fmt_dec2(s.total_pump_energy_kwh) +
    " kWh</div><div class=\"s\">Tariff Cost: " +
    fmt_dec2(s.total_energy_cost) +
    "</div></div>\n",
  )
  sb.write_string(
    "<div class=\"card\"><div class=\"k\">Peak Velocity</div><div class=\"v\">" +
    fmt_dec2(s.max_velocity) +
    "</div><div class=\"s\">Link " +
    xml_escape(s.max_velocity_link) +
    "</div></div>\n",
  )
  if quality is Some(qr) {
    sb.write_string(
      "<div class=\"card\"><div class=\"k\">Water Quality Range</div><div class=\"v\">" +
      fmt_dec2(qr.min_node_value) +
      " .. " +
      fmt_dec2(qr.max_node_value) +
      "</div><div class=\"s\">Lagrangian Transport</div></div>\n",
    )
  }
  sb.write_string("</div>\n")

  // Extract time series for SVG charts
  let times_hr : Array[Double] = []
  let min_p_series : Array[Double] = []
  let max_p_series : Array[Double] = []
  let pump_kw_series : Array[Double] = []
  let tank_series : Array[(String, String, Array[Double])] = []
  let tank_colors = ["#0284c7", "#7c3aed", "#0d9488", "#d97706"]
  for ti in 0..<net.tanks.length() {
    tank_series.push(
      ("Tank " + net.tanks[ti].id, tank_colors[ti % tank_colors.length()], []),
    )
  }

  for snap in eps.snapshots {
    times_hr.push(snap.time_sec.to_double() / 3600.0)
    min_p_series.push(snap.audit.min_pressure)
    max_p_series.push(snap.audit.max_pressure)
    let mut kw_step = 0.0
    for lk in snap.links {
      kw_step += lk.power_kw
    }
    pump_kw_series.push(kw_step)
    for ti in 0..<net.tanks.length() {
      let tid = net.tanks[ti].id
      let elev = net.tanks[ti].elevation
      for nd in snap.nodes {
        if nd.id == tid {
          tank_series[ti].2.push(nd.head - elev)
          break
        }
      }
    }
  }

  let p_unit = if eps.units.is_si() { "m" } else { "psi" }
  let l_unit = if eps.units.is_si() { "m" } else { "ft" }
  sb.write_string("<div class=\"charts\">\n")
  sb.write_string(
    render_svg_timeseries(
      "System Junction Pressure Envelope",
      p_unit,
      times_hr,
      [("Max P", "#1d4ed8", max_p_series), ("Min P", "#d93829", min_p_series)],
    ),
  )
  if tank_series.length() > 0 {
    sb.write_string(
      render_svg_timeseries("Tank Water Level", l_unit, times_hr, tank_series),
    )
  }
  if net.pumps.length() > 0 {
    sb.write_string(
      render_svg_timeseries("Total Pump Power", "kW", times_hr, [
        ("Wire kW", "#7c3aed", pump_kw_series),
      ]),
    )
  }
  if quality is Some(qr) {
    let q_t : Array[Double] = []
    let q_min_s : Array[Double] = []
    let q_max_s : Array[Double] = []
    for qs in qr.snapshots {
      q_t.push(qs.time_sec.to_double() / 3600.0)
      let mut lo = 1.0e30
      let mut hi = -1.0e30
      for pair in qs.node_values {
        if pair.1 < lo {
          lo = pair.1
        }
        if pair.1 > hi {
          hi = pair.1
        }
      }
      q_min_s.push(if lo > 1.0e29 { 0.0 } else { lo })
      q_max_s.push(if hi < -1.0e29 { 0.0 } else { hi })
    }
    let q_unit = match qr.mode {
      Age => "hours"
      Trace(_) => "%"
      Chemical(name) => name
      None => ""
    }
    sb.write_string(
      render_svg_timeseries("Water Quality Envelope", q_unit, q_t, [
        ("Max", "#0d9488", q_max_s),
        ("Min", "#e68a1e", q_min_s),
      ]),
    )
  }
  sb.write_string("</div>\n")

  // Pump energy tariff breakdown table
  if s.pump_energy.length() > 0 {
    sb.write_string(
      "<div class=\"panel\"><h2>Pump Wire Energy &amp; Tariff Breakdown</h2><table>\n",
    )
    sb.write_string(
      "<thead><tr><th>Pump ID</th><th>Utilization (%)</th><th>Avg kW</th><th>Peak kW</th><th>Energy (kWh)</th><th>Energy Cost</th><th>Demand Charge</th><th>Total Cost</th></tr></thead><tbody>\n",
    )
    for pe in s.pump_energy {
      sb.write_string(
        "<tr><td>" +
        xml_escape(pe.pump_id) +
        "</td><td>" +
        fmt_dec2(pe.utilization_pct) +
        "</td><td>" +
        fmt_dec2(pe.avg_power_kw) +
        "</td><td>" +
        fmt_dec2(pe.peak_power_kw) +
        "</td><td>" +
        fmt_dec2(pe.total_energy_kwh) +
        "</td><td>" +
        fmt_dec2(pe.energy_cost) +
        "</td><td>" +
        fmt_dec2(pe.demand_charge_cost) +
        "</td><td>" +
        fmt_dec2(pe.total_cost) +
        "</td></tr>\n",
      )
    }
    sb.write_string("</tbody></table></div>\n")
  }

  sb.write_string(
    "<div class=\"panel\"><h2>Final Step Hydraulic Schematic</h2>\n",
  )
  sb.write_string(render_hydraulic_svg(net, last_snap, width=960, height=520))
  sb.write_string("</div>\n")

  write_nodes_and_links_tables(sb, last_snap)
  sb.write_string(
    "<footer>Generated by pure MoonBit lxran0813/epanet (zero external dependencies)</footer>\n</div>\n</body>\n</html>\n",
  )
  sb.to_string()
}
