///|
/// Run a multi-step Extended-Period Simulation (EPS) across `[TIMES]` Duration
/// with demand `[PATTERNS]`, cylindrical `[TANKS]` volume integration, tank min/max
/// level protection, and `[CONTROLS]` evaluation.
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

  // Persistent link status/setting overrides modified by [CONTROLS]
  let ctrl_status : Map[String, LinkStatus] = Map([])
  let ctrl_setting : Map[String, Double] = Map([])

  // Last-step junction pressures (in user pressure units) for IF NODE pressure controls
  let last_pressure : Map[String, Double] = Map([])
  for j in self.junctions {
    last_pressure[j.id] = 0.0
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
  let mut total_energy_kwh = 0.0

  let mut cur_t : Int32 = 0
  let mut done = false
  while !done {
    // Evaluate [CONTROLS] before solving step at cur_t
    let clock_t = (opts.start_clocktime_sec + cur_t) % 86400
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

    // Build SolveOverrides for cur_t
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

    // Solve hydraulic step (and enforce tank full/empty inflow/outflow shutoff if needed)
    let mut snap = match self.solve_with_overrides(ov_t) {
      Ok(s) => s
      Err(e) => return Err(e)
    }

    // Check if any tank at min_level is still draining or at max_level (!can_overflow) is still filling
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
        // Close links draining the empty tank (unless doing so isolates the network)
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
        Err(_) => () // Keep prior solved state if closing tank link would disconnect network
      }
    }

    // Update summary metrics
    if !snap.converged {
      all_conv = false
    }
    if !snap.audit.certified {
      all_cert = false
    }
    for nd in snap.nodes {
      if nd.kind == JunctionNode {
        last_pressure[nd.id] = nd.pressure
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
      // Accumulate pump energy over [cur_t, cur_t + step_dt]
      for lr in snap.links {
        if lr.kind == PumpLink && lr.power_kw > 0.0 {
          total_energy_kwh += lr.power_kw * (dt_f / 3600.0)
        }
      }
      // Integrate cylindrical tank volumes forward by step_dt
      for t in self.tanks {
        let mut net_in_user = 0.0
        for nd in snap.nodes {
          if nd.id == t.id {
            net_in_user = nd.demand // net inflow into tank in user flow units
            break
          }
        }
        let q_net_cfs = flow_to_cfs(net_in_user, units)
        let d_ft = length_to_ft(t.diameter, units)
        let area_ft2 = 0.25 * @math.PI * d_ft * d_ft
        let dh_ft = q_net_cfs * dt_f / area_ft2
        let min_ft = length_to_ft(t.min_level, units)
        let max_ft = length_to_ft(t.max_level, units)
        let next_lvl = (tank_levels_ft[t.id] + dh_ft).max(min_ft).min(max_ft)
        tank_levels_ft[t.id] = next_lvl
      }
      cur_t += step_dt
    }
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
      total_pump_energy_kwh: total_energy_kwh,
    },
  })
}
