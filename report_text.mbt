///|
fn rpt_pad_right(s : String, width : Int32) -> String {
  let sb = StringBuilder()
  sb.write_string(s)
  let mut rem = width - s.length()
  while rem > 0 {
    sb.write_char(' ')
    rem -= 1
  }
  sb.to_string()
}

///|
fn rpt_pad_left(s : String, width : Int32) -> String {
  let sb = StringBuilder()
  let mut rem = width - s.length()
  while rem > 0 {
    sb.write_char(' ')
    rem -= 1
  }
  sb.write_string(s)
  sb.to_string()
}

///|
fn rpt_fmt2(v : Double) -> String {
  let neg = v < 0.0
  let av = v.abs()
  let scaled = @math.round(av * 100.0).to_int64()
  let whole = scaled / 100L
  let frac = scaled % 100L
  let fstr = if frac < 10L { "0" + frac.to_string() } else { frac.to_string() }
  let prefix = if neg && scaled > 0L { "-" } else { "" }
  prefix + whole.to_string() + "." + fstr
}

///|
fn write_rpt_header(sb : StringBuilder, net : Network) -> Unit {
  sb.write_string(
    "  **********************************************************************\n",
  )
  sb.write_string(
    "  *               MoonBit EPANET 2.2 Engineering Report                *\n",
  )
  sb.write_string(
    "  **********************************************************************\n\n",
  )
  if net.title.length() > 0 {
    for line in net.title {
      sb.write_string("  " + line + "\n")
    }
    sb.write_string("\n")
  }
  sb.write_string(
    "  Input Summary: Junctions=" +
    net.junctions.length().to_string() +
    "  Reservoirs=" +
    net.reservoirs.length().to_string() +
    "  Tanks=" +
    net.tanks.length().to_string() +
    "  Pipes=" +
    net.pipes.length().to_string() +
    "  Pumps=" +
    net.pumps.length().to_string() +
    "  Valves=" +
    net.valves.length().to_string() +
    "\n",
  )
  sb.write_string(
    "  Options: Units=" +
    net.options.units.to_inp_name() +
    "  Headloss=" +
    net.options.headloss.to_inp_name() +
    "  DemandModel=" +
    net.options.demand_model.to_inp_name() +
    "  Statistic=" +
    net.options.statistic.to_inp_name() +
    "\n\n",
  )
}

///|
fn write_rpt_snapshot_tables(
  sb : StringBuilder,
  snap : HydraulicSnapshot,
) -> Unit {
  let u = snap.units
  let flow_u = u.to_inp_name()
  let head_u = if u.is_si() { "m" } else { "ft" }
  let pres_u = if u.is_si() { "m" } else { "psi" }
  let vel_u = if u.is_si() { "m/s" } else { "ft/s" }

  sb.write_string("  Node Results at " + format_hms(snap.time_sec) + ":\n")
  sb.write_string(
    "  ------------------------------------------------------------------------\n",
  )
  sb.write_string(
    "  " +
    rpt_pad_right("Node", 14) +
    rpt_pad_left("Demand(" + flow_u + ")", 14) +
    rpt_pad_left("Head(" + head_u + ")", 13) +
    rpt_pad_left("Pressure(" + pres_u + ")", 15) +
    "  Kind\n",
  )
  sb.write_string(
    "  ------------------------------------------------------------------------\n",
  )
  for nd in snap.nodes {
    let kind_s = match nd.kind {
      JunctionNode => "Junction"
      ReservoirNode => "Reservoir"
      TankNode => "Tank"
    }
    sb.write_string(
      "  " +
      rpt_pad_right(nd.id, 14) +
      rpt_pad_left(rpt_fmt2(nd.demand), 14) +
      rpt_pad_left(rpt_fmt2(nd.head), 13) +
      rpt_pad_left(rpt_fmt2(nd.pressure), 15) +
      "  " +
      kind_s +
      "\n",
    )
  }
  sb.write_string("\n")

  sb.write_string("  Link Results at " + format_hms(snap.time_sec) + ":\n")
  sb.write_string(
    "  ----------------------------------------------------------------------------\n",
  )
  sb.write_string(
    "  " +
    rpt_pad_right("Link", 14) +
    rpt_pad_left("Flow(" + flow_u + ")", 14) +
    rpt_pad_left("Vel(" + vel_u + ")", 12) +
    rpt_pad_left("Headloss(" + head_u + ")", 15) +
    rpt_pad_left("Power(kW)", 11) +
    "  Status\n",
  )
  sb.write_string(
    "  ----------------------------------------------------------------------------\n",
  )
  for lr in snap.links {
    sb.write_string(
      "  " +
      rpt_pad_right(lr.id, 14) +
      rpt_pad_left(rpt_fmt2(lr.flow), 14) +
      rpt_pad_left(rpt_fmt2(lr.velocity), 12) +
      rpt_pad_left(rpt_fmt2(lr.headloss), 15) +
      rpt_pad_left(rpt_fmt2(lr.power_kw), 11) +
      "  " +
      lr.status.to_inp_name() +
      "\n",
    )
  }
  sb.write_string("\n")
  let a = snap.audit
  sb.write_string(
    "  Audit Certificate: " +
    (if a.certified { "CERTIFIED" } else { "FAILED" }) +
    "  MaxMassImbalance=" +
    a.max_mass_imbalance.to_string() +
    " (" +
    a.max_mass_imbalance_node +
    ")  MaxHeadlossResidual=" +
    a.max_headloss_residual.to_string() +
    " (" +
    a.max_headloss_residual_link +
    ")  DemandSatisfaction=" +
    rpt_fmt2(a.demand_satisfaction_ratio * 100.0) +
    "%\n\n",
  )
}

///|
/// Format a steady-state hydraulic solution into an EPANET 2.2-style plain-text `.rpt` report.
pub fn format_steady_report_text(
  net : Network,
  snap : HydraulicSnapshot,
) -> String {
  let sb = StringBuilder()
  write_rpt_header(sb, net)
  write_rpt_snapshot_tables(sb, snap)
  sb.to_string()
}

///|
/// Format an Extended-Period Simulation (EPS) and optional water quality solution
/// into an EPANET 2.2-style plain-text `.rpt` report (including Energy Usage and Statistics).
pub fn format_eps_report_text(
  net : Network,
  eps : EpsResult,
  quality? : QualityResult,
) -> String {
  let sb = StringBuilder()
  write_rpt_header(sb, net)
  let s = eps.summary
  sb.write_string(
    "  EPS Summary: ReportingSteps=" +
    s.step_count.to_string() +
    "  IntermediateEvents=" +
    s.event_step_count.to_string() +
    "  AllConverged=" +
    s.all_converged.to_string() +
    "  AllCertified=" +
    s.all_certified.to_string() +
    "\n",
  )
  sb.write_string(
    "  Pressure Envelope: Min=" +
    rpt_fmt2(s.min_pressure) +
    " @" +
    s.min_pressure_node +
    " (" +
    format_hms(s.min_pressure_time_sec) +
    ")  Max=" +
    rpt_fmt2(s.max_pressure) +
    " @" +
    s.max_pressure_node +
    "  MaxVel=" +
    rpt_fmt2(s.max_velocity) +
    " @" +
    s.max_velocity_link +
    "\n\n",
  )

  if s.pump_energy.length() > 0 {
    sb.write_string("  Energy Usage:\n")
    sb.write_string(
      "  ------------------------------------------------------------------------\n",
    )
    sb.write_string(
      "  " +
      rpt_pad_right("Pump", 12) +
      rpt_pad_left("Util(%)", 10) +
      rpt_pad_left("Avg(kW)", 11) +
      rpt_pad_left("Peak(kW)", 11) +
      rpt_pad_left("Energy(kWh)", 14) +
      rpt_pad_left("TotalCost", 12) +
      "\n",
    )
    sb.write_string(
      "  ------------------------------------------------------------------------\n",
    )
    for pe in s.pump_energy {
      sb.write_string(
        "  " +
        rpt_pad_right(pe.pump_id, 12) +
        rpt_pad_left(rpt_fmt2(pe.utilization_pct), 10) +
        rpt_pad_left(rpt_fmt2(pe.avg_power_kw), 11) +
        rpt_pad_left(rpt_fmt2(pe.peak_power_kw), 11) +
        rpt_pad_left(rpt_fmt2(pe.total_energy_kwh), 14) +
        rpt_pad_left(rpt_fmt2(pe.total_cost), 12) +
        "\n",
      )
    }
    sb.write_string("\n")
  }

  if net.options.statistic != StatNone {
    match compute_eps_statistics(eps, net.options.statistic) {
      Ok(st) => {
        sb.write_string(
          "  Time-Series Node Statistics (" +
          st.statistic.to_inp_name() +
          " across " +
          st.snapshot_count.to_string() +
          " steps):\n",
        )
        sb.write_string(
          "  ------------------------------------------------------------\n",
        )
        for nd in st.nodes {
          sb.write_string(
            "  " +
            rpt_pad_right(nd.id, 14) +
            rpt_pad_left(rpt_fmt2(nd.demand), 14) +
            rpt_pad_left(rpt_fmt2(nd.head), 14) +
            rpt_pad_left(rpt_fmt2(nd.pressure), 14) +
            "\n",
          )
        }
        sb.write_string("\n")
      }
      Err(e) =>
        sb.write_string(
          "  Time-Series Statistics unavailable: " +
          ToJson::to_json(e).stringify() +
          "\n\n",
        )
    }
  }

  if eps.snapshots.length() > 0 {
    write_rpt_snapshot_tables(sb, eps.snapshots[eps.snapshots.length() - 1])
  }

  match quality {
    Some(q) => {
      sb.write_string(
        "  Water Quality Final Values (Min=" +
        rpt_fmt2(q.min_node_value) +
        ", Max=" +
        rpt_fmt2(q.max_node_value) +
        "):\n",
      )
      for pair in q.final_node_values {
        sb.write_string(
          "    " +
          rpt_pad_right(pair.0, 14) +
          rpt_pad_left(rpt_fmt2(pair.1), 12) +
          "\n",
        )
      }
      sb.write_string("\n")
    }
    None => ()
  }
  sb.to_string()
}
