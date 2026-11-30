///|
/// Run a multi-step Extended-Period Simulation (EPS) across `[TIMES]` Duration
/// with demand/head/speed `[PATTERNS]`, cylindrical or curve-based `[TANKS]` volume
/// integration, tank min/max level protection, `[CONTROLS]`, compound `[RULES]`,
/// and time-of-use `[ENERGY]` pump tariff accounting.
pub fn Network::solve_eps(self : Network) -> Result[EpsResult, EpanetError] {
  match self.validate() {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let opts = self.options
  let units = opts.units
  let dt = opts.hydraulic_timestep_sec
  let duration = if opts.duration_sec < 0 { 0 } else { opts.duration_sec }

  // Mutable tank water levels in feet above tank bottom elevation
  let tank_levels_ft : Map[String, Double] = Map([])
  for t in self.tanks {
    tank_levels_ft[t.id] = length_to_ft(t.init_level, units)
  }

  // Persistent link status/setting overrides modified by [CONTROLS] and [RULES]
  let ctrl_status : Map[String, LinkStatus] = Map([])
  let ctrl_setting : Map[String, Double] = Map([])

  // State maps populated from the prior snapshot for [CONTROLS] and [RULES]
  let last_pressure : Map[String, Double] = Map([])
  let last_head : Map[String, Double] = Map([])
  let last_demand : Map[String, Double] = Map([])
  let last_link_status : Map[String, LinkStatus] = Map([])
  let last_link_flow : Map[String, Double] = Map([])
  let last_link_setting : Map[String, Double] = Map([])
  let mut last_sys_demand = 0.0

  for j in self.junctions {
    last_pressure[j.id] = 0.0
    last_head[j.id] = j.elevation
    last_demand[j.id] = j.base_demand
  }
  for r in self.reservoirs {
    last_head[r.id] = r.head
    last_pressure[r.id] = 0.0
    last_demand[r.id] = 0.0
  }
  for t in self.tanks {
    last_head[t.id] = t.elevation + t.init_level
    last_pressure[t.id] = head_ft_to_pressure(
      length_to_ft(t.init_level, units),
      units,
      opts.specific_gravity,
    )
    last_demand[t.id] = 0.0
  }
  for p in self.pipes {
    last_link_status[p.id] = p.initial_status
    last_link_flow[p.id] = 0.0
    last_link_setting[p.id] = p.roughness
  }
  for p in self.pumps {
    last_link_status[p.id] = p.initial_status
    last_link_flow[p.id] = 0.0
    last_link_setting[p.id] = p.speed
  }
  for v in self.valves {
    last_link_status[v.id] = v.initial_status
    last_link_flow[v.id] = 0.0
    last_link_setting[v.id] = v.setting
  }

  // Per-pump energy and cost accumulators
  let pump_run_sec : Map[String, Double] = Map([])
  let pump_kwh : Map[String, Double] = Map([])
  let pump_peak_kw : Map[String, Double] = Map([])
  let pump_energy_cost : Map[String, Double] = Map([])
  let pump_def : Map[String, Pump] = Map([])
  for p in self.pumps {
    pump_run_sec[p.id] = 0.0
    pump_kwh[p.id] = 0.0
    pump_peak_kw[p.id] = 0.0
    pump_energy_cost[p.id] = 0.0
    pump_def[p.id] = p
  }

  let snapshots : Array[HydraulicSnapshot] = []
  let mut all_conv = true
  let mut all_cert = true
  let mut min_p = 1.0e30
  let mut min_p_node = ""
  let mut min_p_time : Int32 = 0
  let mut max_p = -1.0e30
  let mut max_p_node = ""
  let mut max_v = 0.0
  let mut max_v_link = ""
  let mut min_dsr = 1.0
  let mut total_energy_kwh = 0.0
  let mut total_sim_sec = 0.0

  let mut cur_t : Int32 = 0
  let mut done = false
  while !done {
    let clock_t = (opts.start_clocktime_sec + cur_t) % 86400

    // 1. Evaluate simple [CONTROLS] before solving step at cur_t
    for ctrl in self.controls {
      let triggered = match ctrl.condition {
        AtTime(tc) => cur_t == tc
        AtClockTime(tc) => clock_t == tc
        NodeAbove(nid, thresh) =>
          match tank_levels_ft.get(nid) {
            Some(lvl_ft) => ft_to_length(lvl_ft, units) > thresh
            None =>
              match last_pressure.get(nid) {
                Some(pr) => snapshots.length() > 0 && pr > thresh
                None => false
              }
          }
        NodeBelow(nid, thresh) =>
          match tank_levels_ft.get(nid) {
            Some(lvl_ft) => ft_to_length(lvl_ft, units) < thresh
            None =>
              match last_pressure.get(nid) {
                Some(pr) => snapshots.length() > 0 && pr < thresh
                None => false
              }
          }
      }
      if triggered {
        match ctrl.action {
          SetStatus(st) => ctrl_status[ctrl.link_id] = st
          SetSetting(val) => {
            ctrl_setting[ctrl.link_id] = val
            ctrl_status[ctrl.link_id] = Open
          }
        }
      }
    }

    // 2. Evaluate compound [RULES] sorted by ascending priority
    if self.rules.length() > 0 {
      let node_level_u : Map[String, Double] = Map([])
      for t in self.tanks {
        node_level_u[t.id] = ft_to_length(tank_levels_ft[t.id], units)
      }
      let rule_ctx : RuleEvalContext = {
        time_sec: cur_t,
        clocktime_sec: clock_t,
        node_level: node_level_u,
        node_head: last_head,
        node_pressure: last_pressure,
        node_demand: last_demand,
        link_status: last_link_status,
        link_flow: last_link_flow,
        link_setting: last_link_setting,
        system_demand: last_sys_demand,
      }
      apply_operational_rules(self.rules, rule_ctx, ctrl_status, ctrl_setting)
    }

    // 3. Build SolveOverrides for cur_t
    let ov = SolveOverrides::none()
    let ov_t = { ..ov, time_sec: cur_t, }
    for t in self.tanks {
      let lvl_ft = tank_levels_ft[t.id]
      ov_t.tank_heads_ft[t.id] = length_to_ft(t.elevation, units) + lvl_ft
    }
    for j in self.junctions {
      ov_t.demand_mult_by_node[j.id] = self.pattern_multiplier_at(
        j.pattern_id,
        cur_t,
      )
    }
    for r in self.reservoirs {
      let m = match r.head_pattern_id {
        Some(pid) => self.pattern_multiplier_at(Some(pid), cur_t)
        None => 1.0
      }
      ov_t.reservoir_head_mult[r.id] = m
    }
    for p in self.pumps {
      let m = match p.speed_pattern_id {
        Some(pid) => self.pattern_multiplier_at(Some(pid), cur_t)
        None => 1.0
      }
      ov_t.pump_speed_mult[p.id] = m
    }
    ctrl_status.each(fn(k, v) { ov_t.link_status_override[k] = v })
    ctrl_setting.each(fn(k, v) { ov_t.link_setting_override[k] = v })

    // 4. Solve hydraulic step (and enforce tank full/empty inflow/outflow shutoff if needed)
    let mut snap = match self.solve_with_overrides(ov_t) {
      Ok(s) => s
      Err(e) => return Err(e)
    }

    let mut tank_clamped_re_solve = false
    for t in self.tanks {
      let lvl_ft = tank_levels_ft[t.id]
      let min_ft = length_to_ft(t.min_level, units)
      let max_ft = length_to_ft(t.max_level, units)
      let mut net_in_user = 0.0
      for nd in snap.nodes {
        if nd.id == t.id {
          net_in_user = nd.demand
          break
        }
      }
      if lvl_ft <= min_ft + 1.0e-6 && net_in_user < -1.0e-6 {
        for lr in snap.links {
          if (lr.node1 == t.id && lr.flow > 0.0) ||
            (lr.node2 == t.id && lr.flow < 0.0) {
            ov_t.link_status_override[lr.id] = Closed
            tank_clamped_re_solve = true
          }
        }
      } else if !t.can_overflow &&
        lvl_ft >= max_ft - 1.0e-6 &&
        net_in_user > 1.0e-6 {
        for lr in snap.links {
          if (lr.node2 == t.id && lr.flow > 0.0) ||
            (lr.node1 == t.id && lr.flow < 0.0) {
            ov_t.link_status_override[lr.id] = Closed
            tank_clamped_re_solve = true
          }
        }
      }
    }
    if tank_clamped_re_solve {
      match self.solve_with_overrides(ov_t) {
        Ok(s2) => snap = s2
        Err(_) => ()
      }
    }

    // 5. Update summary metrics & state caches for next step's [CONTROLS]/[RULES]
    if !snap.converged {
      all_conv = false
    }
    if !snap.audit.certified {
      all_cert = false
    }
    if snap.audit.demand_satisfaction_ratio < min_dsr {
      min_dsr = snap.audit.demand_satisfaction_ratio
    }
    last_sys_demand = snap.audit.total_demand
    for nd in snap.nodes {
      last_head[nd.id] = nd.head
      last_pressure[nd.id] = nd.pressure
      last_demand[nd.id] = nd.demand
      if nd.kind == JunctionNode {
        if nd.pressure < min_p {
          min_p = nd.pressure
          min_p_node = nd.id
          min_p_time = cur_t
        }
        if nd.pressure > max_p {
          max_p = nd.pressure
          max_p_node = nd.id
        }
      }
    }
    for lr in snap.links {
      last_link_status[lr.id] = lr.status
      last_link_flow[lr.id] = lr.flow
      if lr.velocity > max_v {
        max_v = lr.velocity
        max_v_link = lr.id
      }
    }

    snapshots.push(snap)

    if cur_t >= duration {
      done = true
    } else {
      let step_dt = if cur_t + dt > duration { duration - cur_t } else { dt }
      let dt_f = step_dt.to_double()
      let dt_hr = dt_f / 3600.0
      total_sim_sec += dt_f

      // Accumulate pump wire energy and time-of-use tariff costs over [cur_t, cur_t + step_dt]
      for lr in snap.links {
        if lr.kind == PumpLink && lr.power_kw > 0.0 {
          let kwh = lr.power_kw * dt_hr
          total_energy_kwh += kwh
          pump_run_sec[lr.id] = pump_run_sec[lr.id] + dt_f
          pump_kwh[lr.id] = pump_kwh[lr.id] + kwh
          if lr.power_kw > pump_peak_kw[lr.id] {
            pump_peak_kw[lr.id] = lr.power_kw
          }
          let pm = pump_def[lr.id]
          let base_price = match pm.energy_price {
            Some(pr) => pr
            None => opts.global_energy_price
          }
          let price_pat = match pm.energy_pattern_id {
            Some(pid) => Some(pid)
            None => opts.energy_price_pattern
          }
          let price_mult = match price_pat {
            Some(pid) => self.pattern_multiplier_at(Some(pid), cur_t)
            None => 1.0
          }
          pump_energy_cost[lr.id] = pump_energy_cost[lr.id] +
            kwh * base_price * price_mult
        }
      }

      // Integrate tank volumes (cylindrical or custom volume_curve_id) forward by step_dt
      for t in self.tanks {
        let mut net_in_user = 0.0
        for nd in snap.nodes {
          if nd.id == t.id {
            net_in_user = nd.demand
            break
          }
        }
        let q_net_cfs = flow_to_cfs(net_in_user, units)
        let cur_vol = tank_level_to_vol_ft3(
          t,
          tank_levels_ft[t.id],
          self.curves,
          units,
        )
        let next_vol = (cur_vol + q_net_cfs * dt_f).max(0.0)
        let raw_lvl_ft = tank_vol_ft3_to_level_ft(
          t,
          next_vol,
          self.curves,
          units,
        )
        let min_ft = length_to_ft(t.min_level, units)
        let max_ft = length_to_ft(t.max_level, units)
        tank_levels_ft[t.id] = raw_lvl_ft.max(min_ft).min(max_ft)
      }
      cur_t += step_dt
    }
  }

  // Finalize per-pump energy and tariff summaries
  let pump_summaries : Array[PumpEnergySummary] = []
  let mut total_cost = 0.0
  for p in self.pumps {
    let run_s = pump_run_sec[p.id]
    let util_pct = if total_sim_sec > 0.0 {
      run_s / total_sim_sec * 100.0
    } else {
      0.0
    }
    let kwh = pump_kwh[p.id]
    let avg_kw = if run_s > 0.0 { kwh / (run_s / 3600.0) } else { 0.0 }
    let peak_kw = pump_peak_kw[p.id]
    let e_cost = pump_energy_cost[p.id]
    let d_cost = peak_kw * opts.demand_charge
    let tot = e_cost + d_cost
    total_cost += tot
    pump_summaries.push({
      pump_id: p.id,
      utilization_pct: util_pct,
      avg_power_kw: avg_kw,
      peak_power_kw: peak_kw,
      total_energy_kwh: kwh,
      energy_cost: e_cost,
      demand_charge_cost: d_cost,
      total_cost: tot,
    })
  }

  if min_p > 1.0e29 {
    min_p = 0.0
  }
  if max_p < -1.0e29 {
    max_p = 0.0
  }

  Ok({
    units,
    snapshots,
    summary: {
      step_count: snapshots.length(),
      all_converged: all_conv,
      all_certified: all_cert,
      min_pressure: min_p,
      min_pressure_node: min_p_node,
      min_pressure_time_sec: min_p_time,
      max_pressure: max_p,
      max_pressure_node: max_p_node,
      max_velocity: max_v,
      max_velocity_link: max_v_link,
      min_demand_satisfaction: min_dsr,
      total_pump_energy_kwh: total_energy_kwh,
      total_energy_cost: total_cost,
      pump_energy: pump_summaries,
    },
  })
}
