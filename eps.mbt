///|
/// Compute the earliest intermediate EPANET 2.2 hydraulic event time strictly inside
/// `(cur_t, target_t)` caused by:
/// 1. `[CONTROLS]` `AT TIME` / `AT CLOCKTIME` statements falling mid-step,
/// 2. Tank filling to `max_level` (when `!can_overflow`) or emptying to `min_level`,
/// 3. Tank-level `[CONTROLS]` (`NodeAbove` / `NodeBelow`) crossing their threshold mid-step.
fn find_next_event_time(
  net : Network,
  cur_t : Int32,
  target_t : Int32,
  tank_levels_ft : Map[String, Double],
  snap : HydraulicSnapshot,
  last_head : Map[String, Double],
  last_pressure : Map[String, Double],
  last_demand : Map[String, Double],
  last_link_status : Map[String, LinkStatus],
  last_link_flow : Map[String, Double],
  last_link_setting : Map[String, Double],
  last_sys_demand : Double,
  ctrl_status : Map[String, LinkStatus],
  ctrl_setting : Map[String, Double],
) -> Int32 {
  let opts = net.options
  let units = opts.units
  let mut best_t = target_t
  let max_dt = target_t - cur_t
  if max_dt <= 1 {
    return target_t
  }

  // Build quick map of tank net inflow in CFS
  let tank_q_cfs : Map[String, Double] = Map([])
  for nd in snap.nodes {
    if nd.kind == TankNode {
      tank_q_cfs[nd.id] = flow_to_cfs(nd.demand, units)
    }
  }
  let tank_by_id : Map[String, Tank] = Map([])
  for t in net.tanks {
    tank_by_id[t.id] = t
  }

  // 1. Time / Clocktime [CONTROLS] strictly inside (cur_t, best_t)
  let cur_clock = (opts.start_clocktime_sec + cur_t) % 86400
  for ctrl in net.controls {
    match ctrl.condition {
      AtTime(tc) => if tc > cur_t && tc < best_t { best_t = tc }
      AtClockTime(tc) => {
        let mut delta = (tc - cur_clock) % 86400
        if delta <= 0 {
          delta += 86400
        }
        let t_hit = cur_t + delta
        if t_hit > cur_t && t_hit < best_t {
          best_t = t_hit
        }
      }
      NodeAbove(nid, thresh) =>
        match (tank_by_id.get(nid), tank_q_cfs.get(nid)) {
          (Some(tk), Some(q_cfs)) =>
            if q_cfs > 1.0e-9 {
              let cur_lvl_ft = tank_levels_ft[tk.id]
              let th_ft = length_to_ft(thresh, units)
              if cur_lvl_ft < th_ft - 1.0e-5 &&
                th_ft <= length_to_ft(tk.max_level, units) {
                let v_cur = tank_level_to_vol_ft3(
                  tk,
                  cur_lvl_ft,
                  net.curves,
                  units,
                )
                let v_th = tank_level_to_vol_ft3(tk, th_ft, net.curves, units)
                let dt_cross = @math.ceil((v_th - v_cur) / q_cfs).to_int() + 1
                if dt_cross >= 1 && cur_t + dt_cross < best_t {
                  best_t = cur_t + dt_cross
                }
              }
            }
          _ => ()
        }
      NodeBelow(nid, thresh) =>
        match (tank_by_id.get(nid), tank_q_cfs.get(nid)) {
          (Some(tk), Some(q_cfs)) =>
            if q_cfs < -1.0e-9 {
              let cur_lvl_ft = tank_levels_ft[tk.id]
              let th_ft = length_to_ft(thresh, units)
              if cur_lvl_ft > th_ft + 1.0e-5 &&
                th_ft >= length_to_ft(tk.min_level, units) {
                let v_cur = tank_level_to_vol_ft3(
                  tk,
                  cur_lvl_ft,
                  net.curves,
                  units,
                )
                let v_th = tank_level_to_vol_ft3(tk, th_ft, net.curves, units)
                let dt_cross = @math.ceil((v_cur - v_th) / -q_cfs).to_int() + 1
                if dt_cross >= 1 && cur_t + dt_cross < best_t {
                  best_t = cur_t + dt_cross
                }
              }
            }
          _ => ()
        }
    }
  }

  // 2. EPANET 2.2 RULE TIMESTEP evaluation clock: project tank levels forward on rule_dt grid
  //    (default hydraulic_timestep / 10) and only trigger an event substep when a rule action
  //    actually changes a link status or setting (matching EPANET 2.2 checkrules() with zero chattering).
  if net.rules.length() > 0 {
    let rule_dt = if opts.rule_timestep_sec > 0 {
      opts.rule_timestep_sec
    } else {
      (opts.hydraulic_timestep_sec / 10).max(1)
    }
    // Align to integer multiples of rule_dt strictly inside (cur_t, best_t)
    let first_tick = (cur_t / rule_dt + 1) * rule_dt
    let mut t_r = first_tick
    while t_r < best_t {
      let dt_proj = (t_r - cur_t).to_double()
      let proj_level_u : Map[String, Double] = Map([])
      for tk in net.tanks {
        let q_cfs = match tank_q_cfs.get(tk.id) {
          Some(v) => v
          None => 0.0
        }
        let cur_vol = tank_level_to_vol_ft3(
          tk,
          tank_levels_ft[tk.id],
          net.curves,
          units,
        )
        let next_vol = (cur_vol + q_cfs * dt_proj).max(0.0)
        let raw_lvl_ft = tank_vol_ft3_to_level_ft(
          tk,
          next_vol,
          net.curves,
          units,
        )
        let min_ft = length_to_ft(tk.min_level, units)
        let max_ft = length_to_ft(tk.max_level, units)
        proj_level_u[tk.id] = ft_to_length(
          raw_lvl_ft.max(min_ft).min(max_ft),
          units,
        )
      }
      let trial_status : Map[String, LinkStatus] = Map([])
      let trial_setting : Map[String, Double] = Map([])
      ctrl_status.each(fn(k, v) { trial_status[k] = v })
      ctrl_setting.each(fn(k, v) { trial_setting[k] = v })
      let r_ctx : RuleEvalContext = {
        time_sec: t_r,
        clocktime_sec: (opts.start_clocktime_sec + t_r) % 86400,
        node_level: proj_level_u,
        node_head: last_head,
        node_pressure: last_pressure,
        node_demand: last_demand,
        link_status: last_link_status,
        link_flow: last_link_flow,
        link_setting: last_link_setting,
        system_demand: last_sys_demand,
      }
      apply_operational_rules(net.rules, r_ctx, trial_status, trial_setting)
      let mut changed = false
      trial_status.each(fn(k, v) {
        let prev = match ctrl_status.get(k) {
          Some(s) => s
          None =>
            match last_link_status.get(k) {
              Some(s) => s
              None => Open
            }
        }
        if prev != v {
          changed = true
        }
      })
      if !changed {
        trial_setting.each(fn(k, v) {
          let prev = match ctrl_setting.get(k) {
            Some(s) => s
            None =>
              match last_link_setting.get(k) {
                Some(s) => s
                None => 0.0
              }
          }
          if (prev - v).abs() > 1.0e-9 {
            changed = true
          }
        })
      }
      if changed {
        best_t = t_r
        break
      }
      t_r += rule_dt
    }
  }

  // 3. Tank reaching max_level (if !can_overflow) or min_level mid-step
  for tk in net.tanks {
    let q_cfs = match tank_q_cfs.get(tk.id) {
      Some(v) => v
      None => 0.0
    }
    let cur_lvl_ft = tank_levels_ft[tk.id]
    let min_ft = length_to_ft(tk.min_level, units)
    let max_ft = length_to_ft(tk.max_level, units)
    if !tk.can_overflow && q_cfs > 1.0e-9 && cur_lvl_ft < max_ft - 1.0e-5 {
      let v_cur = tank_level_to_vol_ft3(tk, cur_lvl_ft, net.curves, units)
      let v_max = tank_level_to_vol_ft3(tk, max_ft, net.curves, units)
      let dt_hit = @math.ceil((v_max - v_cur) / q_cfs).to_int()
      if dt_hit >= 1 && cur_t + dt_hit < best_t {
        best_t = cur_t + dt_hit
      }
    } else if q_cfs < -1.0e-9 && cur_lvl_ft > min_ft + 1.0e-5 {
      let v_cur = tank_level_to_vol_ft3(tk, cur_lvl_ft, net.curves, units)
      let v_min = tank_level_to_vol_ft3(tk, min_ft, net.curves, units)
      let dt_hit = @math.ceil((v_cur - v_min) / -q_cfs).to_int()
      if dt_hit >= 1 && cur_t + dt_hit < best_t {
        best_t = cur_t + dt_hit
      }
    }
  }

  best_t
}

///|
/// Run a multi-step Extended-Period Simulation (EPS) across `[TIMES]` Duration
/// with multi-category `[DEMANDS]` & `[PATTERNS]`, cylindrical or curve-based `[TANKS]`
/// volume integration (`VolCurve` + `Overflow`), event-driven intermediate sub-stepping,
/// `[CONTROLS]`, compound `[RULES]`, and time-of-use `[ENERGY]` pump tariff accounting.
pub fn Network::solve_eps(self : Network) -> Result[EpsResult, EpanetError] {
  match self.validate() {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let opts = self.options
  let units = opts.units
  let dt = opts.hydraulic_timestep_sec
  let duration = if opts.duration_sec < 0 { 0 } else { opts.duration_sec }
  let rep_step = if opts.report_timestep_sec > 0 {
    opts.report_timestep_sec
  } else {
    dt
  }
  let rep_start = if opts.report_start_sec > 0 {
    opts.report_start_sec
  } else {
    0
  }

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
  let hydraulic_steps : Array[HydraulicSnapshot] = []
  let prev_heads_ft : Map[String, Double] = Map([])
  let prev_flows_cfs : Map[String, Double] = Map([])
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
  let mut event_step_count : Int32 = 0
  let mut solved_any = false

  let mut cur_t : Int32 = 0
  let mut next_hyd_t : Int32 = if duration == 0 { 0 } else { dt.min(duration) }
  let mut next_rep_t : Int32 = if duration == 0 { 0 } else { rep_start }
  let mut substeps_in_interval : Int32 = 0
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
            None => false
          }
        NodeBelow(nid, thresh) =>
          match tank_levels_ft.get(nid) {
            Some(lvl_ft) => ft_to_length(lvl_ft, units) < thresh
            None => false
          }
      }
      if triggered {
        match ctrl.action {
          SetStatus(st) => ctrl_status[ctrl.link_id] = st
          SetSetting(val) => {
            ctrl_setting[ctrl.link_id] = val
            ctrl_status[ctrl.link_id] = Active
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

    // 3. Build SolveOverrides for cur_t (honoring multi-category [DEMANDS])
    let ov = SolveOverrides::none()
    let ov_t = { ..ov, time_sec: cur_t, }
    for t in self.tanks {
      let lvl_ft = tank_levels_ft[t.id]
      ov_t.tank_heads_ft[t.id] = length_to_ft(t.elevation, units) + lvl_ft
    }
    for j in self.junctions {
      ov_t.demand_override_by_node[j.id] = self.junction_demand_at(j, cur_t)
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
    if solved_any {
      prev_heads_ft.each(fn(k, v) { ov_t.initial_heads_ft[k] = v })
      prev_flows_cfs.each(fn(k, v) { ov_t.initial_flows_cfs[k] = v })
    }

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

    // 4b. Evaluate EPANET 2.2 in-step junction pressure-switch [CONTROLS] (`pswitch()`):
    //     junction ABOVE/BELOW pressure controls act immediately at the current timestep
    //     rather than waiting until the next hydraulic interval.
    let mut pswitch_passes = 0
    while pswitch_passes < 6 {
      let cur_junc_p : Map[String, Double] = Map([])
      for nd in snap.nodes {
        if nd.kind == JunctionNode {
          cur_junc_p[nd.id] = nd.pressure
        }
      }
      let cur_lk_st : Map[String, LinkStatus] = Map([])
      for lr in snap.links {
        cur_lk_st[lr.id] = lr.status
      }
      let mut switched = false
      for ctrl in self.controls {
        let triggered = match ctrl.condition {
          NodeAbove(nid, thresh) =>
            match cur_junc_p.get(nid) {
              Some(pr) => pr > thresh
              None => false
            }
          NodeBelow(nid, thresh) =>
            match cur_junc_p.get(nid) {
              Some(pr) => pr < thresh
              None => false
            }
          _ => false
        }
        if triggered {
          match ctrl.action {
            SetStatus(st) => {
              let prev_st = match ctrl_status.get(ctrl.link_id) {
                Some(s) => s
                None =>
                  match cur_lk_st.get(ctrl.link_id) {
                    Some(s) => s
                    None => Open
                  }
              }
              if prev_st != st {
                ctrl_status[ctrl.link_id] = st
                ov_t.link_status_override[ctrl.link_id] = st
                switched = true
              }
            }
            SetSetting(val) => {
              let prev_val = match ctrl_setting.get(ctrl.link_id) {
                Some(v) => v
                None => -1.0e30
              }
              if (prev_val - val).abs() > 1.0e-9 {
                ctrl_setting[ctrl.link_id] = val
                ctrl_status[ctrl.link_id] = Active
                ov_t.link_setting_override[ctrl.link_id] = val
                ov_t.link_status_override[ctrl.link_id] = Active
                switched = true
              }
            }
          }
        }
      }
      if !switched {
        break
      }
      match self.solve_with_overrides(ov_t) {
        Ok(s2) => snap = s2
        Err(_) => break
      }
      pswitch_passes += 1
    }
    solved_any = true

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
      prev_heads_ft[nd.id] = length_to_ft(nd.head, units)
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
      prev_flows_cfs[lr.id] = if lr.status == Closed {
        0.0
      } else {
        flow_to_cfs(lr.flow, units)
      }
      if lr.velocity > max_v {
        max_v = lr.velocity
        max_v_link = lr.id
      }
    }
    ctrl_setting.each(fn(k, v) { last_link_setting[k] = v })

    // Always record into complete event-driven hydraulic trajectory (used by water quality)
    hydraulic_steps.push(snap)

    // Record snapshot on the scheduled reporting grid (honoring Report Start / Report Timestep)
    if cur_t == next_rep_t || (duration == 0 && cur_t == 0) {
      snapshots.push(snap)
      next_rep_t += rep_step
    }

    if cur_t >= duration {
      done = true
    } else {
      // Advance grid targets if reached
      if cur_t >= next_hyd_t {
        next_hyd_t = (cur_t + dt).min(duration)
        substeps_in_interval = 0
      }
      let nominal_next = next_hyd_t.min(next_rep_t).min(duration)
      let max_substeps = if self.rules.length() > 0 {
        let rdt = if opts.rule_timestep_sec > 0 {
          opts.rule_timestep_sec
        } else {
          (dt / 10).max(1)
        }
        (dt / rdt + 4).max(12)
      } else {
        8
      }
      let next_t = if substeps_in_interval < max_substeps {
        find_next_event_time(
          self, cur_t, nominal_next, tank_levels_ft, snap, last_head, last_pressure,
          last_demand, last_link_status, last_link_flow, last_link_setting, last_sys_demand,
          ctrl_status, ctrl_setting,
        )
      } else {
        nominal_next
      }
      if next_t < nominal_next {
        event_step_count += 1
        substeps_in_interval += 1
      }
      let step_dt = (next_t - cur_t).max(1)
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
    hydraulic_steps,
    summary: {
      step_count: snapshots.length(),
      event_step_count,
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

///|
/// Aggregate EPS reporting snapshots according to EPANET 2.2 `[TIMES] STATISTIC`
/// (`StatAverage`, `StatMinimum`, `StatMaximum`, or `StatRange`).
pub fn compute_eps_statistics(
  eps : EpsResult,
  statistic : TimeStatistic,
) -> Result[EpsStatisticsReport, EpanetError] {
  let n_snaps = eps.snapshots.length()
  if n_snaps == 0 {
    return Err(
      ValidationError("EMPTY_EPS", "EPS result contains no hydraulic snapshots"),
    )
  }
  let stat = if statistic == StatNone { StatAverage } else { statistic }
  let n_nodes = eps.snapshots[0].nodes.length()
  let n_links = eps.snapshots[0].links.length()
  let nf = n_snaps.to_double()

  let node_out : Array[NodeStatisticEntry] = []
  for i in 0..<n_nodes {
    let base = eps.snapshots[0].nodes[i]
    let mut sum_d = 0.0
    let mut sum_h = 0.0
    let mut sum_p = 0.0
    let mut min_d = base.demand
    let mut max_d = base.demand
    let mut min_h = base.head
    let mut max_h = base.head
    let mut min_p = base.pressure
    let mut max_p = base.pressure
    for s in 0..<n_snaps {
      let nd = eps.snapshots[s].nodes[i]
      sum_d += nd.demand
      sum_h += nd.head
      sum_p += nd.pressure
      if nd.demand < min_d {
        min_d = nd.demand
      }
      if nd.demand > max_d {
        max_d = nd.demand
      }
      if nd.head < min_h {
        min_h = nd.head
      }
      if nd.head > max_h {
        max_h = nd.head
      }
      if nd.pressure < min_p {
        min_p = nd.pressure
      }
      if nd.pressure > max_p {
        max_p = nd.pressure
      }
    }
    let (d, h, p) = match stat {
      StatAverage | StatNone => (sum_d / nf, sum_h / nf, sum_p / nf)
      StatMinimum => (min_d, min_h, min_p)
      StatMaximum => (max_d, max_h, max_p)
      StatRange => (max_d - min_d, max_h - min_h, max_p - min_p)
    }
    node_out.push({
      id: base.id,
      kind: base.kind,
      demand: d,
      head: h,
      pressure: p,
    })
  }

  let link_out : Array[LinkStatisticEntry] = []
  for k in 0..<n_links {
    let base = eps.snapshots[0].links[k]
    let mut sum_q = 0.0
    let mut sum_v = 0.0
    let mut sum_hl = 0.0
    let mut min_q = base.flow
    let mut max_q = base.flow
    let mut min_v = base.velocity
    let mut max_v = base.velocity
    let mut min_hl = base.headloss
    let mut max_hl = base.headloss
    for s in 0..<n_snaps {
      let lr = eps.snapshots[s].links[k]
      sum_q += lr.flow
      sum_v += lr.velocity
      sum_hl += lr.headloss
      if lr.flow < min_q {
        min_q = lr.flow
      }
      if lr.flow > max_q {
        max_q = lr.flow
      }
      if lr.velocity < min_v {
        min_v = lr.velocity
      }
      if lr.velocity > max_v {
        max_v = lr.velocity
      }
      if lr.headloss < min_hl {
        min_hl = lr.headloss
      }
      if lr.headloss > max_hl {
        max_hl = lr.headloss
      }
    }
    let (q, v, hl) = match stat {
      StatAverage | StatNone => (sum_q / nf, sum_v / nf, sum_hl / nf)
      StatMinimum => (min_q, min_v, min_hl)
      StatMaximum => (max_q, max_v, max_hl)
      StatRange => (max_q - min_q, max_v - min_v, max_hl - min_hl)
    }
    link_out.push({
      id: base.id,
      kind: base.kind,
      flow: q,
      velocity: v,
      headloss: hl,
    })
  }

  Ok({
    statistic: stat,
    units: eps.units,
    snapshot_count: n_snaps,
    nodes: node_out,
    links: link_out,
  })
}
