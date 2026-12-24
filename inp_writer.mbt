///|
fn format_hms(total_sec : Int32) -> String {
  let hrs = total_sec / 3600
  let rem = total_sec % 3600
  let mins = rem / 60
  let secs = rem % 60
  let m_str = if mins < 10 { "0" + mins.to_string() } else { mins.to_string() }
  if secs == 0 {
    hrs.to_string() + ":" + m_str
  } else {
    let s_str = if secs < 10 {
      "0" + secs.to_string()
    } else {
      secs.to_string()
    }
    hrs.to_string() + ":" + m_str + ":" + s_str
  }
}

///|
fn format_clocktime_ampm(total_sec : Int32) -> String {
  let s = (total_sec % 86400 + 86400) % 86400
  let h24 = s / 3600
  let mins = s % 3600 / 60
  let secs = s % 60
  let ampm = if h24 < 12 { "AM" } else { "PM" }
  let h12 = if h24 % 12 == 0 { 12 } else { h24 % 12 }
  let m_str = if mins < 10 { "0" + mins.to_string() } else { mins.to_string() }
  if secs == 0 {
    h12.to_string() + ":" + m_str + " " + ampm
  } else {
    let s_str = if secs < 10 {
      "0" + secs.to_string()
    } else {
      secs.to_string()
    }
    h12.to_string() + ":" + m_str + ":" + s_str + " " + ampm
  }
}

///|
/// Serialize a `Network` back into canonical EPANET 2.2 `.inp` text format.
pub fn Network::to_inp(self : Network) -> String {
  let sb = StringBuilder()
  sb.write_string("[TITLE]\n")
  for line in self.title {
    sb.write_string(line + "\n")
  }
  sb.write_string("\n[JUNCTIONS]\n;ID\tElev\tDemand\tPattern\n")
  for j in self.junctions {
    sb.write_string(
      j.id + "\t" + j.elevation.to_string() + "\t" + j.base_demand.to_string(),
    )
    if j.pattern_id is Some(p) {
      sb.write_string("\t" + p)
    }
    sb.write_string("\n")
  }

  sb.write_string("\n[RESERVOIRS]\n;ID\tHead\tPattern\n")
  for r in self.reservoirs {
    sb.write_string(r.id + "\t" + r.head.to_string())
    if r.head_pattern_id is Some(p) {
      sb.write_string("\t" + p)
    }
    sb.write_string("\n")
  }

  sb.write_string(
    "\n[TANKS]\n;ID\tElevation\tInitLevel\tMinLevel\tMaxLevel\tDiameter\tMinVol\tVolCurve\n",
  )
  for t in self.tanks {
    let vc = match t.volume_curve_id {
      Some(cid) => cid
      None => "*"
    }
    let ovf = if t.can_overflow { "\tYES" } else { "" }
    sb.write_string(
      t.id +
      "\t" +
      t.elevation.to_string() +
      "\t" +
      t.init_level.to_string() +
      "\t" +
      t.min_level.to_string() +
      "\t" +
      t.max_level.to_string() +
      "\t" +
      t.diameter.to_string() +
      "\t" +
      t.min_volume.to_string() +
      "\t" +
      vc +
      ovf +
      "\n",
    )
  }

  sb.write_string(
    "\n[PIPES]\n;ID\tNode1\tNode2\tLength\tDiameter\tRoughness\tMinorLoss\tStatus\n",
  )
  for p in self.pipes {
    let st = if p.has_check_valve {
      "CV"
    } else {
      p.initial_status.to_inp_name()
    }
    sb.write_string(
      p.id +
      "\t" +
      p.node1 +
      "\t" +
      p.node2 +
      "\t" +
      p.length.to_string() +
      "\t" +
      p.diameter.to_string() +
      "\t" +
      p.roughness.to_string() +
      "\t" +
      p.minor_loss.to_string() +
      "\t" +
      st +
      "\n",
    )
  }

  if self.pumps.length() > 0 {
    sb.write_string("\n[PUMPS]\n;ID\tNode1\tNode2\tParameters\n")
    for p in self.pumps {
      sb.write_string(p.id + "\t" + p.node1 + "\t" + p.node2 + "\t")
      match p.spec {
        Power(pw) => sb.write_string("POWER " + pw.to_string())
        HeadCurve(cid) => sb.write_string("HEAD " + cid)
      }
      if p.speed != 1.0 {
        sb.write_string(" SPEED " + p.speed.to_string())
      }
      if p.speed_pattern_id is Some(pid) {
        sb.write_string(" PATTERN " + pid)
      }
      sb.write_string("\n")
    }
  }

  if self.valves.length() > 0 {
    sb.write_string(
      "\n[VALVES]\n;ID\tNode1\tNode2\tDiameter\tType\tSetting\tMinorLoss\n",
    )
    for v in self.valves {
      let set_str = match (v.valve_type, v.curve_id) {
        (GPV, Some(cid)) => cid
        _ => v.setting.to_string()
      }
      sb.write_string(
        v.id +
        "\t" +
        v.node1 +
        "\t" +
        v.node2 +
        "\t" +
        v.diameter.to_string() +
        "\t" +
        v.valve_type.to_inp_name() +
        "\t" +
        set_str +
        "\t" +
        v.minor_loss.to_string() +
        "\n",
      )
    }
  }

  let has_emitters = self.junctions.iter().any(fn(j) { j.emitter_coeff > 0.0 })
  if has_emitters {
    sb.write_string("\n[EMITTERS]\n;Junction\tCoefficient\n")
    for j in self.junctions {
      if j.emitter_coeff > 0.0 {
        sb.write_string(j.id + "\t" + j.emitter_coeff.to_string() + "\n")
      }
    }
  }

  let has_multi_demands = self.junctions
    .iter()
    .any(fn(j) { j.demand_categories.length() > 0 })
  if has_multi_demands {
    sb.write_string("\n[DEMANDS]\n;Junction\tDemand\tPattern\n")
    for j in self.junctions {
      for cat in j.demand_categories {
        sb.write_string(j.id + "\t" + cat.base_demand.to_string())
        if cat.pattern_id is Some(pid) {
          sb.write_string("\t" + pid)
        }
        sb.write_string("\n")
      }
    }
  }

  if self.patterns.length() > 0 {
    sb.write_string("\n[PATTERNS]\n;ID\tMultipliers\n")
    for pat in self.patterns {
      sb.write_string(pat.id)
      for m in pat.multipliers {
        sb.write_string("\t" + m.to_string())
      }
      sb.write_string("\n")
    }
  }

  if self.curves.length() > 0 {
    sb.write_string("\n[CURVES]\n;ID\tX-Value\tY-Value\n")
    for c in self.curves {
      for pt in c.points {
        sb.write_string(
          c.id + "\t" + pt.x.to_string() + "\t" + pt.y.to_string() + "\n",
        )
      }
    }
  }

  let has_status = self.pumps.iter().any(fn(p) { p.initial_status == Closed }) ||
    self.valves.iter().any(fn(v) { v.initial_status != Active })
  if has_status {
    sb.write_string("\n[STATUS]\n;ID\tStatus\n")
    for p in self.pumps {
      if p.initial_status == Closed {
        sb.write_string(p.id + "\tCLOSED\n")
      }
    }
    for v in self.valves {
      if v.initial_status != Active {
        sb.write_string(v.id + "\t" + v.initial_status.to_inp_name() + "\n")
      }
    }
  }

  if self.controls.length() > 0 {
    sb.write_string("\n[CONTROLS]\n")
    for ctrl in self.controls {
      sb.write_string("LINK " + ctrl.link_id + " ")
      match ctrl.action {
        SetStatus(st) => sb.write_string(st.to_inp_name())
        SetSetting(v) => sb.write_string(v.to_string())
      }
      match ctrl.condition {
        NodeAbove(nid, th) =>
          sb.write_string(" IF NODE " + nid + " ABOVE " + th.to_string() + "\n")
        NodeBelow(nid, th) =>
          sb.write_string(" IF NODE " + nid + " BELOW " + th.to_string() + "\n")
        AtTime(t) => sb.write_string(" AT TIME " + format_hms(t) + "\n")
        AtClockTime(t) =>
          sb.write_string(" AT CLOCKTIME " + format_clocktime_ampm(t) + "\n")
      }
    }
  }

  if self.rules.length() > 0 {
    sb.write_string("\n[RULES]\n")
    for r in self.rules {
      sb.write_string("RULE " + r.id + "\n")
      for i in 0..<r.clauses.length() {
        sb.write_string(format_rule_clause(r.clauses[i], i == 0) + "\n")
      }
      for i in 0..<r.then_actions.length() {
        let pfx = if i == 0 { "THEN " } else { "AND " }
        sb.write_string(format_rule_action(r.then_actions[i], pfx) + "\n")
      }
      for i in 0..<r.else_actions.length() {
        let pfx = if i == 0 { "ELSE " } else { "AND " }
        sb.write_string(format_rule_action(r.else_actions[i], pfx) + "\n")
      }
      if r.priority != 0.0 {
        sb.write_string("PRIORITY " + r.priority.to_string() + "\n")
      }
      sb.write_string("\n")
    }
  }

  let has_energy = self.options.pump_efficiency != 0.75 ||
    self.options.global_energy_price != 0.0 ||
    self.options.energy_price_pattern is Some(_) ||
    self.options.demand_charge != 0.0 ||
    self.pumps
    .iter()
    .any(fn(p) {
      p.efficiency_curve_id is Some(_) ||
      p.efficiency != self.options.pump_efficiency ||
      p.energy_price is Some(_) ||
      p.energy_pattern_id is Some(_)
    })
  if has_energy {
    sb.write_string("\n[ENERGY]\n")
    sb.write_string(
      "GLOBAL EFFICIENCY\t" +
      (self.options.pump_efficiency * 100.0).to_string() +
      "\n",
    )
    if self.options.global_energy_price != 0.0 {
      sb.write_string(
        "GLOBAL PRICE\t" + self.options.global_energy_price.to_string() + "\n",
      )
    }
    if self.options.energy_price_pattern is Some(ep) {
      sb.write_string("GLOBAL PATTERN\t" + ep + "\n")
    }
    if self.options.demand_charge != 0.0 {
      sb.write_string(
        "DEMAND CHARGE\t" + self.options.demand_charge.to_string() + "\n",
      )
    }
    for p in self.pumps {
      if p.efficiency_curve_id is Some(cid) {
        sb.write_string("PUMP\t" + p.id + "\tEFFICIENCY\t" + cid + "\n")
      } else if (p.efficiency - self.options.pump_efficiency).abs() > 1.0e-12 {
        sb.write_string(
          "PUMP\t" +
          p.id +
          "\tEFFICIENCY\t" +
          (p.efficiency * 100.0).to_string() +
          "\n",
        )
      }
      if p.energy_price is Some(pr) {
        sb.write_string("PUMP\t" + p.id + "\tPRICE\t" + pr.to_string() + "\n")
      }
      if p.energy_pattern_id is Some(pid) {
        sb.write_string("PUMP\t" + p.id + "\tPATTERN\t" + pid + "\n")
      }
    }
  }

  let has_quality = self.junctions
    .iter()
    .any(fn(j) { j.initial_quality != 0.0 }) ||
    self.reservoirs.iter().any(fn(r) { r.initial_quality != 0.0 }) ||
    self.tanks.iter().any(fn(t) { t.initial_quality != 0.0 })
  if has_quality {
    sb.write_string("\n[QUALITY]\n;Node\tInitQual\n")
    for j in self.junctions {
      if j.initial_quality != 0.0 {
        sb.write_string(j.id + "\t" + j.initial_quality.to_string() + "\n")
      }
    }
    for r in self.reservoirs {
      if r.initial_quality != 0.0 {
        sb.write_string(r.id + "\t" + r.initial_quality.to_string() + "\n")
      }
    }
    for t in self.tanks {
      if t.initial_quality != 0.0 {
        sb.write_string(t.id + "\t" + t.initial_quality.to_string() + "\n")
      }
    }
  }

  if self.sources.length() > 0 {
    sb.write_string("\n[SOURCES]\n;Node\tType\tQuality\tPattern\n")
    for src in self.sources {
      sb.write_string(
        src.node_id +
        "\t" +
        src.source_type.to_inp_name() +
        "\t" +
        src.strength.to_string(),
      )
      if src.pattern_id is Some(pid) {
        sb.write_string("\t" + pid)
      }
      sb.write_string("\n")
    }
  }

  let has_mixing = self.tanks.iter().any(fn(t) { t.mixing_model != Mixed })
  if has_mixing {
    sb.write_string("\n[MIXING]\n;Tank\tModel\tFraction\n")
    for t in self.tanks {
      match t.mixing_model {
        Mixed => ()
        TwoComp(frac) =>
          sb.write_string(t.id + "\t2COMP\t" + frac.to_string() + "\n")
        Fifo => sb.write_string(t.id + "\tFIFO\n")
        Lifo => sb.write_string(t.id + "\tLIFO\n")
      }
    }
  }

  let has_reactions = self.options.global_bulk_coeff != 0.0 ||
    self.options.global_wall_coeff != 0.0 ||
    self.options.bulk_reaction_order != 1.0 ||
    self.options.wall_reaction_order != 1.0 ||
    self.options.tank_reaction_order != 1.0 ||
    self.options.limiting_potential != 0.0 ||
    self.options.roughness_correlation != 0.0 ||
    self.pipes
    .iter()
    .any(fn(p) { p.bulk_coeff is Some(_) || p.wall_coeff is Some(_) }) ||
    self.tanks.iter().any(fn(t) { t.bulk_coeff is Some(_) })
  if has_reactions {
    sb.write_string("\n[REACTIONS]\n")
    if self.options.bulk_reaction_order != 1.0 {
      sb.write_string(
        "ORDER BULK\t" + self.options.bulk_reaction_order.to_string() + "\n",
      )
    }
    if self.options.wall_reaction_order != 1.0 {
      sb.write_string(
        "ORDER WALL\t" + self.options.wall_reaction_order.to_string() + "\n",
      )
    }
    if self.options.tank_reaction_order != 1.0 {
      sb.write_string(
        "ORDER TANK\t" + self.options.tank_reaction_order.to_string() + "\n",
      )
    }
    if self.options.global_bulk_coeff != 0.0 {
      sb.write_string(
        "GLOBAL BULK\t" + self.options.global_bulk_coeff.to_string() + "\n",
      )
    }
    if self.options.global_wall_coeff != 0.0 {
      sb.write_string(
        "GLOBAL WALL\t" + self.options.global_wall_coeff.to_string() + "\n",
      )
    }
    if self.options.limiting_potential != 0.0 {
      sb.write_string(
        "LIMITING POTENTIAL\t" +
        self.options.limiting_potential.to_string() +
        "\n",
      )
    }
    if self.options.roughness_correlation != 0.0 {
      sb.write_string(
        "ROUGHNESS CORRELATION\t" +
        self.options.roughness_correlation.to_string() +
        "\n",
      )
    }
    for p in self.pipes {
      if p.bulk_coeff is Some(kb) {
        sb.write_string("BULK\t" + p.id + "\t" + kb.to_string() + "\n")
      }
      if p.wall_coeff is Some(kw) {
        sb.write_string("WALL\t" + p.id + "\t" + kw.to_string() + "\n")
      }
    }
    for t in self.tanks {
      if t.bulk_coeff is Some(kb) {
        sb.write_string("TANK\t" + t.id + "\t" + kb.to_string() + "\n")
      }
    }
  }

  sb.write_string("\n[TIMES]\n")
  sb.write_string("Duration\t" + format_hms(self.options.duration_sec) + "\n")
  sb.write_string(
    "Hydraulic Timestep\t" +
    format_hms(self.options.hydraulic_timestep_sec) +
    "\n",
  )
  sb.write_string(
    "Quality Timestep\t" + format_hms(self.options.quality_timestep_sec) + "\n",
  )
  if self.options.rule_timestep_sec > 0 {
    sb.write_string(
      "Rule Timestep\t" + format_hms(self.options.rule_timestep_sec) + "\n",
    )
  }
  sb.write_string(
    "Pattern Timestep\t" + format_hms(self.options.pattern_timestep_sec) + "\n",
  )
  sb.write_string(
    "Pattern Start\t" + format_hms(self.options.pattern_start_sec) + "\n",
  )
  sb.write_string(
    "Report Timestep\t" + format_hms(self.options.report_timestep_sec) + "\n",
  )
  sb.write_string(
    "Report Start\t" + format_hms(self.options.report_start_sec) + "\n",
  )
  if self.options.start_clocktime_sec != 0 {
    sb.write_string(
      "Start Clocktime\t" +
      format_clocktime_ampm(self.options.start_clocktime_sec) +
      "\n",
    )
  }
  if self.options.statistic != StatNone {
    sb.write_string("Statistic\t" + self.options.statistic.to_inp_name() + "\n")
  }

  sb.write_string("\n[OPTIONS]\n")
  sb.write_string("Units\t" + self.options.units.to_inp_name() + "\n")
  sb.write_string("Headloss\t" + self.options.headloss.to_inp_name() + "\n")
  if self.options.demand_model == PDA {
    sb.write_string("Demand Model\tPDA\n")
    sb.write_string(
      "Minimum Pressure\t" + self.options.minimum_pressure.to_string() + "\n",
    )
    sb.write_string(
      "Required Pressure\t" + self.options.required_pressure.to_string() + "\n",
    )
    sb.write_string(
      "Pressure Exponent\t" + self.options.pressure_exponent.to_string() + "\n",
    )
  }
  sb.write_string(
    "Specific Gravity\t" + self.options.specific_gravity.to_string() + "\n",
  )
  sb.write_string("Viscosity\t" + self.options.viscosity.to_string() + "\n")
  sb.write_string("Trials\t" + self.options.trials.to_string() + "\n")
  if self.options.unbalanced_continue > 0 {
    sb.write_string(
      "Unbalanced\tContinue " +
      self.options.unbalanced_continue.to_string() +
      "\n",
    )
  }
  sb.write_string("Accuracy\t" + self.options.accuracy.to_string() + "\n")
  if self.options.head_error > 0.0 {
    sb.write_string("Headerror\t" + self.options.head_error.to_string() + "\n")
  }
  if self.options.flow_change > 0.0 {
    sb.write_string(
      "Flowchange\t" + self.options.flow_change.to_string() + "\n",
    )
  }
  if self.options.damp_limit > 0.0 {
    sb.write_string("Damplimit\t" + self.options.damp_limit.to_string() + "\n")
  }
  if self.options.check_freq != 2 {
    sb.write_string("Checkfreq\t" + self.options.check_freq.to_string() + "\n")
  }
  if self.options.max_check != 10 {
    sb.write_string("Maxcheck\t" + self.options.max_check.to_string() + "\n")
  }
  if self.options.diffusivity != 1.0 {
    sb.write_string(
      "Diffusivity\t" + self.options.diffusivity.to_string() + "\n",
    )
  }
  if self.options.quality_tolerance != 0.01 {
    sb.write_string(
      "Tolerance\t" + self.options.quality_tolerance.to_string() + "\n",
    )
  }
  sb.write_string(
    "Demand Multiplier\t" + self.options.demand_multiplier.to_string() + "\n",
  )
  sb.write_string(
    "Emitter Exponent\t" + self.options.emitter_exponent.to_string() + "\n",
  )
  if self.options.default_pattern is Some(p) {
    sb.write_string("Pattern\t" + p + "\n")
  }
  match self.options.quality_mode {
    None => sb.write_string("Quality\tNone\n")
    Age => sb.write_string("Quality\tAge\n")
    Chemical(name) => sb.write_string("Quality\t" + name + "\n")
    Trace(src) => sb.write_string("Quality\tTrace " + src + "\n")
  }

  let has_coords = self.junctions
    .iter()
    .any(fn(j) { j.x is Some(_) && j.y is Some(_) }) ||
    self.reservoirs.iter().any(fn(r) { r.x is Some(_) && r.y is Some(_) }) ||
    self.tanks.iter().any(fn(t) { t.x is Some(_) && t.y is Some(_) })
  if has_coords {
    sb.write_string("\n[COORDINATES]\n;Node\tX-Coord\tY-Coord\n")
    for j in self.junctions {
      if j.x is Some(xv) && j.y is Some(yv) {
        sb.write_string(
          j.id + "\t" + xv.to_string() + "\t" + yv.to_string() + "\n",
        )
      }
    }
    for r in self.reservoirs {
      if r.x is Some(xv) && r.y is Some(yv) {
        sb.write_string(
          r.id + "\t" + xv.to_string() + "\t" + yv.to_string() + "\n",
        )
      }
    }
    for t in self.tanks {
      if t.x is Some(xv) && t.y is Some(yv) {
        sb.write_string(
          t.id + "\t" + xv.to_string() + "\t" + yv.to_string() + "\n",
        )
      }
    }
  }

  sb.write_string("\n[END]\n")
  sb.to_string()
}
