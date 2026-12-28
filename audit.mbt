///|
/// Independently verify nodal mass conservation and link headloss/regulation equations
/// directly from solved `node_results` and `link_results`.
pub fn compute_audit_certificate(
  net : Network,
  node_results : Array[NodeResult],
  link_results : Array[LinkResult],
  ov : SolveOverrides,
) -> AuditCertificate {
  let opts = net.options
  let units = opts.units
  let sp_grav = opts.specific_gravity

  let mut audit_valid = node_results.length() > 0
  let node_map : Map[String, NodeResult] = Map([])
  for nd in node_results {
    if !nd.head.is_finite() ||
      !nd.pressure.is_finite() ||
      !nd.demand.is_finite() ||
      !nd.emitter_flow.is_finite() ||
      !nd.elevation.is_finite() {
      audit_valid = false
    }
    node_map[nd.id] = nd
  }

  // 1. Recompute nodal flow balance for every node from raw link flows
  let net_inflow : Map[String, Double] = Map([])
  for nd in node_results {
    net_inflow[nd.id] = 0.0
  }
  let closed_links : Array[String] = []
  let active_valves : Array[String] = []
  let mut max_vel = 0.0
  let mut max_vel_link = ""
  let mut max_mass_err = 0.0
  let mut max_mass_node = ""

  for lr in link_results {
    if !lr.flow.is_finite() ||
      !lr.velocity.is_finite() ||
      !lr.headloss.is_finite() {
      audit_valid = false
    }
    if lr.status == Closed {
      closed_links.push(lr.id)
      if lr.flow.abs() > 1.0e-9 {
        audit_valid = false
        if lr.flow.abs() > max_mass_err {
          max_mass_err = lr.flow.abs()
          max_mass_node = lr.id
        }
      }
    } else if lr.kind == ValveLink && lr.status == Active {
      active_valves.push(lr.id)
    }
    if lr.velocity > max_vel {
      max_vel = lr.velocity
      max_vel_link = lr.id
    }
    match (net_inflow.get(lr.node1), net_inflow.get(lr.node2)) {
      (Some(in1), Some(in2)) => {
        net_inflow[lr.node1] = in1 - lr.flow
        net_inflow[lr.node2] = in2 + lr.flow
      }
      _ => audit_valid = false
    }
  }

  let mut total_supply = 0.0
  let mut total_demand = 0.0
  let mut total_req_junc = 0.0
  let mut total_deliv_junc = 0.0
  let mut total_deficit = 0.0
  let mut min_p = 1.0e30
  let mut min_p_node = ""
  let mut max_p = -1.0e30
  let mut max_p_node = ""
  let neg_p_nodes : Array[String] = []

  for nd in node_results {
    if nd.kind == JunctionNode {
      let outflow_req = nd.demand + nd.emitter_flow
      let err = (net_inflow[nd.id] - outflow_req).abs()
      if err > max_mass_err {
        max_mass_err = err
        max_mass_node = nd.id
      }
      if nd.demand_requested > 0.0 {
        total_req_junc += nd.demand_requested
        total_deliv_junc += nd.demand.max(0.0)
        total_deficit += nd.demand_deficit
      }
      if outflow_req >= 0.0 {
        total_demand += outflow_req
      } else {
        total_supply += -outflow_req
      }
      if nd.pressure < min_p {
        min_p = nd.pressure
        min_p_node = nd.id
      }
      if nd.pressure > max_p {
        max_p = nd.pressure
        max_p_node = nd.id
      }
      if nd.pressure < -1.0e-6 {
        neg_p_nodes.push(nd.id)
      }
    } else {
      // Reservoir or tank: negative net_inflow = supplying network, positive = filling tank
      let net_in = net_inflow[nd.id]
      if net_in < 0.0 {
        total_supply += -net_in
      } else {
        total_demand += net_in
      }
    }
  }

  // 2. Independently recompute link headloss or valve target residuals
  let pipe_map : Map[String, Pipe] = Map([])
  for p in net.pipes {
    pipe_map[p.id] = p
  }
  let pump_map : Map[String, Pump] = Map([])
  for p in net.pumps {
    pump_map[p.id] = p
  }
  let valve_map : Map[String, Valve] = Map([])
  for v in net.valves {
    valve_map[v.id] = v
  }

  let mut max_hl_err = 0.0
  let mut max_hl_link = ""

  for lr in link_results {
    if lr.status == Closed {
      continue
    }
    let (n1, n2) = match (node_map.get(lr.node1), node_map.get(lr.node2)) {
      (Some(a), Some(b)) => (a, b)
      _ => {
        audit_valid = false
        continue
      }
    }
    let hl_actual_ft = length_to_ft(n1.head - n2.head, units)
    let q_cfs = flow_to_cfs(lr.flow, units)

    let err_ft = match lr.kind {
      PipeLink =>
        match pipe_map.get(lr.id) {
          Some(p) => {
            let ev = eval_pipe_headloss(
              q_cfs,
              length_to_ft(p.length, units),
              diameter_to_ft(p.diameter, units),
              p.roughness,
              p.minor_loss,
              opts.headloss,
              units,
              opts.viscosity,
            )
            (hl_actual_ft - ev.headloss_ft).abs()
          }
          None => {
            audit_valid = false
            0.0
          }
        }
      PumpLink =>
        match pump_map.get(lr.id) {
          Some(pm) => {
            let spd_o = match ov.link_setting_override.get(pm.id) {
              Some(s) => s
              None => pm.speed
            }
            let spd_m = match ov.pump_speed_mult.get(pm.id) {
              Some(m) => m
              None => 1.0
            }
            match fit_pump_curve(pm.spec, net.curves, units) {
              Ok(fc) => {
                let ev = eval_pump_headloss(q_cfs, fc, spd_o * spd_m, sp_grav)
                (hl_actual_ft - ev.headloss_ft).abs()
              }
              Err(_) => {
                audit_valid = false
                0.0
              }
            }
          }
          None => {
            audit_valid = false
            0.0
          }
        }
      ValveLink =>
        match valve_map.get(lr.id) {
          None => {
            audit_valid = false
            0.0
          }
          Some(vl) => {
            let raw_set = match ov.link_setting_override.get(vl.id) {
              Some(s) => s
              None => vl.setting
            }
            let d_ft = diameter_to_ft(vl.diameter, units)
            match vl.valve_type {
              PRV =>
                if lr.status == Active {
                  let target_h = length_to_ft(n2.elevation, units) +
                    pressure_to_head_ft(raw_set, units, sp_grav)
                  (length_to_ft(n2.head, units) - target_h).abs()
                } else {
                  let ev = eval_minor_loss_valve(q_cfs, d_ft, vl.minor_loss)
                  (hl_actual_ft - ev.headloss_ft).abs()
                }
              PSV =>
                if lr.status == Active {
                  let target_h = length_to_ft(n1.elevation, units) +
                    pressure_to_head_ft(raw_set, units, sp_grav)
                  (length_to_ft(n1.head, units) - target_h).abs()
                } else {
                  let ev = eval_minor_loss_valve(q_cfs, d_ft, vl.minor_loss)
                  (hl_actual_ft - ev.headloss_ft).abs()
                }
              FCV =>
                if lr.status == Active {
                  // Active FCV enforces flow Q == raw_set (checked in user flow units below)
                  0.0
                } else {
                  let ev = eval_minor_loss_valve(q_cfs, d_ft, vl.minor_loss)
                  (hl_actual_ft - ev.headloss_ft).abs()
                }
              PBV =>
                if lr.status == Active {
                  let pbv_ft = pressure_to_head_ft(raw_set, units, sp_grav)
                  (hl_actual_ft - pbv_ft).abs()
                } else {
                  let ev = eval_minor_loss_valve(q_cfs, d_ft, vl.minor_loss)
                  (hl_actual_ft - ev.headloss_ft).abs()
                }
              TCV => {
                let k_loss = if lr.status == Active {
                  raw_set
                } else {
                  vl.minor_loss
                }
                let ev = eval_minor_loss_valve(q_cfs, d_ft, k_loss)
                (hl_actual_ft - ev.headloss_ft).abs()
              }
              GPV =>
                match vl.curve_id {
                  Some(cid) =>
                    match fit_gpv_curve(cid, net.curves, units) {
                      Ok(pts) => {
                        let ev = eval_gpv_headloss(q_cfs, pts)
                        (hl_actual_ft - ev.headloss_ft).abs()
                      }
                      Err(_) => {
                        audit_valid = false
                        0.0
                      }
                    }
                  None => {
                    audit_valid = false
                    0.0
                  }
                }
            }
          }
        }
    }
    let err_user = ft_to_length(err_ft, units)
    if !err_user.is_finite() {
      audit_valid = false
    } else if err_user > max_hl_err {
      max_hl_err = err_user
      max_hl_link = lr.id
    }
    if lr.kind == ValveLink && lr.status == Active {
      if valve_map.get(lr.id) is Some(vl) && vl.valve_type == FCV {
        let raw_set = match ov.link_setting_override.get(vl.id) {
          Some(s) => s
          None => vl.setting
        }
        let fcv_flow_err = (lr.flow - raw_set).abs()
        if fcv_flow_err > max_mass_err {
          max_mass_err = fcv_flow_err
          max_mass_node = lr.id
        }
      }
    }
  }

  if min_p > 1.0e29 {
    min_p = 0.0
  }
  if max_p < -1.0e29 {
    max_p = 0.0
  }
  let net_sys = total_supply - total_demand
  let dsr = if total_req_junc > 1.0e-12 {
    (total_deliv_junc / total_req_junc).min(1.0).max(0.0)
  } else {
    1.0
  }
  let mass_tol = (total_demand.abs() + 1.0) * 1.0e-4
  let hl_tol = 1.0e-3
  let certified = audit_valid &&
    max_mass_err.is_finite() &&
    max_hl_err.is_finite() &&
    max_mass_err <= mass_tol &&
    max_hl_err <= hl_tol

  {
    certified,
    demand_model: opts.demand_model,
    max_mass_imbalance: max_mass_err,
    max_mass_imbalance_node: max_mass_node,
    max_headloss_residual: max_hl_err,
    max_headloss_residual_link: max_hl_link,
    total_supply,
    total_demand,
    total_requested_demand: total_req_junc,
    total_demand_deficit: total_deficit,
    demand_satisfaction_ratio: dsr,
    net_system_balance: net_sys,
    min_pressure: min_p,
    min_pressure_node: min_p_node,
    max_pressure: max_p,
    max_pressure_node: max_p_node,
    max_velocity: max_vel,
    max_velocity_link: max_vel_link,
    negative_pressure_nodes: neg_p_nodes,
    closed_links,
    active_valves,
  }
}

///|
/// Run fire-flow adequacy analysis on candidate hydrant junctions (or all junctions if `target_nodes` is empty).
/// Tests whether adding `required_fire_flow` (in network flow units) keeps ALL network junctions at or above
/// `min_residual_pressure` (in network pressure units), and solves maximum available fire flow via bisection.
pub fn Network::run_fire_flow_analysis(
  self : Network,
  required_fire_flow : Double,
  min_residual_pressure : Double,
  target_nodes~ : Array[String] = [],
  max_search_flow~ : Double = 0.0,
) -> Result[FireFlowReport, EpanetError] {
  if required_fire_flow < 0.0 || !required_fire_flow.is_finite() {
    return Err(
      ValidationError(
        "INVALID_FIRE_FLOW", "required_fire_flow must be finite and >= 0",
      ),
    )
  }
  let baseline = match self.solve_steady_state() {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let base_p : Map[String, Double] = Map([])
  for nd in baseline.nodes {
    if nd.kind == JunctionNode {
      base_p[nd.id] = nd.pressure
    }
  }

  let targets : Array[String] = if target_nodes.length() > 0 {
    for id in target_nodes {
      if !base_p.contains(id) {
        return Err(UnknownElement("fire-flow target junction: " + id))
      }
    }
    target_nodes
  } else {
    let all : Array[String] = []
    for j in self.junctions {
      all.push(j.id)
    }
    all
  }

  let cap_flow = if max_search_flow > 0.0 {
    max_search_flow
  } else {
    (required_fire_flow * 6.0).max(100.0)
  }

  // Helper to solve with extra fire demand at node `nid`
  let eval_with_extra = fn(
    nid : String,
    q_add : Double,
  ) -> Result[(Double, Double, String), EpanetError] {
    let ov = SolveOverrides::none()
    for j in self.junctions {
      ov.demand_override_by_node[j.id] = self.junction_demand_at(j, 0)
    }
    for r in self.reservoirs {
      let m = match r.head_pattern_id {
        Some(pid) => self.pattern_multiplier_at(Some(pid), 0)
        None => 1.0
      }
      ov.reservoir_head_mult[r.id] = m
    }
    for p in self.pumps {
      let m = match p.speed_pattern_id {
        Some(pid) => self.pattern_multiplier_at(Some(pid), 0)
        None => 1.0
      }
      ov.pump_speed_mult[p.id] = m
    }
    ov.extra_demand_user[nid] = q_add
    match self.solve_with_overrides(ov) {
      Err(e) => Err(e)
      Ok(snap) => {
        let mut p_node = 0.0
        for nd in snap.nodes {
          if nd.id == nid {
            p_node = nd.pressure
            break
          }
        }
        Ok((p_node, snap.audit.min_pressure, snap.audit.min_pressure_node))
      }
    }
  }

  let entries : Array[FireFlowEntry] = []
  let mut all_passed = true

  for nid in targets {
    let bp = base_p[nid]
    let (p_req, min_sys_req, lim_req) = match
      eval_with_extra(nid, required_fire_flow) {
      Ok(r) => r
      Err(e) => return Err(e)
    }
    let meets = min_sys_req >= min_residual_pressure - 1.0e-6
    if !meets {
      all_passed = false
    }

    // Solve maximum available fire flow via bracketed bisection
    let mut avail = 0.0
    let mut lim_avail = baseline.audit.min_pressure_node
    if baseline.audit.min_pressure >= min_residual_pressure - 1.0e-6 {
      let mut lo = 0.0
      let mut hi = if meets { required_fire_flow } else { required_fire_flow }
      if meets {
        // Expand hi until min pressure drops below threshold or reaches cap_flow
        lo = required_fire_flow
        let mut probe = (required_fire_flow * 2.0).max(1.0)
        let mut found_upper = false
        while probe <= cap_flow {
          match eval_with_extra(nid, probe) {
            Ok((_, mp, ln)) =>
              if mp < min_residual_pressure {
                hi = probe
                lim_avail = ln
                found_upper = true
                break
              } else {
                lo = probe
                lim_avail = ln
                probe *= 2.0
              }
            Err(_) => {
              hi = probe
              found_upper = true
              break
            }
          }
        }
        if !found_upper {
          hi = cap_flow
          match eval_with_extra(nid, cap_flow) {
            Ok((_, mp, ln)) =>
              if mp >= min_residual_pressure {
                lo = cap_flow
                lim_avail = ln
              }
            Err(_) => ()
          }
        }
      }
      // Bisect between lo and hi (24 iterations -> < 1e-7 relative resolution)
      if hi > lo + 1.0e-6 {
        for _ in 0..<24 {
          let mid = 0.5 * (lo + hi)
          match eval_with_extra(nid, mid) {
            Ok((_, mp, ln)) =>
              if mp >= min_residual_pressure {
                lo = mid
                lim_avail = ln
              } else {
                hi = mid
                lim_avail = ln
              }
            Err(_) => hi = mid
          }
        }
      }
      avail = lo
    }

    entries.push({
      node_id: nid,
      baseline_pressure: bp,
      pressure_at_required_flow: p_req,
      min_system_pressure_at_required: min_sys_req,
      limiting_node_at_required: lim_req,
      meets_requirement: meets,
      available_fire_flow: avail,
      limiting_node_at_available: lim_avail,
    })
  }

  Ok({
    units: self.options.units,
    required_fire_flow,
    min_residual_pressure,
    all_passed,
    entries,
  })
}

///|
/// Run N-1 single-pipe outage contingency audit across all currently open pipes.
/// Isolates each pipe one at a time, identifies stranded demand nodes (hydraulic isolation)
/// or pressure violations, and ranks pipes by criticality (1 = most critical).
pub fn Network::run_n1_contingency(
  self : Network,
  min_pressure_threshold : Double,
) -> Result[N1ContingencyReport, EpanetError] {
  let baseline = match self.solve_steady_state() {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let base_min_p = baseline.audit.min_pressure
  let raw_entries : Array[N1OutageEntry] = []
  let mut critical_cnt : Int32 = 0
  let mut iso_cnt : Int32 = 0

  for p in self.pipes {
    if p.initial_status == Closed {
      continue
    }
    let ov = SolveOverrides::none()
    for j in self.junctions {
      ov.demand_override_by_node[j.id] = self.junction_demand_at(j, 0)
    }
    for r in self.reservoirs {
      let m = match r.head_pattern_id {
        Some(pid) => self.pattern_multiplier_at(Some(pid), 0)
        None => 1.0
      }
      ov.reservoir_head_mult[r.id] = m
    }
    for pm in self.pumps {
      let m = match pm.speed_pattern_id {
        Some(pid) => self.pattern_multiplier_at(Some(pid), 0)
        None => 1.0
      }
      ov.pump_speed_mult[pm.id] = m
    }
    ov.link_status_override[p.id] = Closed
    match self.solve_with_overrides(ov) {
      Ok(snap) => {
        let drop = base_min_p - snap.audit.min_pressure
        let viol = snap.audit.min_pressure < min_pressure_threshold
        if viol {
          critical_cnt += 1
        }
        raw_entries.push({
          closed_pipe_id: p.id,
          isolated_demand_nodes: [],
          solved: true,
          min_pressure: snap.audit.min_pressure,
          min_pressure_node: snap.audit.min_pressure_node,
          pressure_drop_from_baseline: drop,
          demand_satisfaction_ratio: snap.audit.demand_satisfaction_ratio,
          max_velocity: snap.audit.max_velocity,
          violates_min_pressure: viol,
          criticality_rank: 0,
        })
      }
      Err(DisconnectedNetwork(iso_nodes)) => {
        critical_cnt += 1
        iso_cnt += 1
        raw_entries.push({
          closed_pipe_id: p.id,
          isolated_demand_nodes: iso_nodes,
          solved: false,
          min_pressure: 0.0,
          min_pressure_node: if iso_nodes.length() > 0 {
            iso_nodes[0]
          } else {
            ""
          },
          pressure_drop_from_baseline: base_min_p,
          demand_satisfaction_ratio: 0.0,
          max_velocity: 0.0,
          violates_min_pressure: true,
          criticality_rank: 0,
        })
      }
      Err(_) => {
        critical_cnt += 1
        raw_entries.push({
          closed_pipe_id: p.id,
          isolated_demand_nodes: [],
          solved: false,
          min_pressure: 0.0,
          min_pressure_node: "",
          pressure_drop_from_baseline: base_min_p,
          demand_satisfaction_ratio: 0.0,
          max_velocity: 0.0,
          violates_min_pressure: true,
          criticality_rank: 0,
        })
      }
    }
  }

  // Sort by severity: disconnected/unsolved first (more isolated nodes first), then lowest min_pressure, then ID
  raw_entries.sort_by(fn(a, b) {
    if a.solved != b.solved {
      return if !a.solved { -1 } else { 1 }
    }
    if !a.solved &&
      a.isolated_demand_nodes.length() != b.isolated_demand_nodes.length() {
      return b.isolated_demand_nodes.length() - a.isolated_demand_nodes.length()
    }
    if (a.min_pressure - b.min_pressure).abs() > 1.0e-9 {
      return if a.min_pressure < b.min_pressure { -1 } else { 1 }
    }
    a.closed_pipe_id.compare(b.closed_pipe_id)
  })

  let ranked : Array[N1OutageEntry] = []
  for i in 0..<raw_entries.length() {
    let e = raw_entries[i]
    ranked.push({ ..e, criticality_rank: i + 1, })
  }

  Ok({
    units: self.options.units,
    baseline_min_pressure: base_min_p,
    min_pressure_threshold,
    critical_pipe_count: critical_cnt,
    isolation_pipe_count: iso_cnt,
    entries: ranked,
  })
}

///|
/// Compare a baseline and candidate hydraulic snapshot for CI regression gating.
pub fn compare_snapshots(
  baseline : HydraulicSnapshot,
  candidate : HydraulicSnapshot,
  head_tolerance : Double,
  flow_tolerance : Double,
) -> Result[SnapshotDiff, EpanetError] {
  if baseline.units != candidate.units {
    return Err(
      IncompatibleSnapshots(
        "cannot compare snapshots with different flow unit systems",
      ),
    )
  }
  if baseline.nodes.length() != candidate.nodes.length() ||
    baseline.links.length() != candidate.links.length() {
    return Err(
      IncompatibleSnapshots("node or link count mismatch between snapshots"),
    )
  }

  let cand_nodes : Map[String, NodeResult] = Map([])
  for nd in candidate.nodes {
    cand_nodes[nd.id] = nd
  }
  let cand_links : Map[String, LinkResult] = Map([])
  for lk in candidate.links {
    cand_links[lk.id] = lk
  }

  let node_diffs : Array[NodeDiffEntry] = []
  let mut max_dh = 0.0
  let mut max_dp = 0.0
  for bn in baseline.nodes {
    match cand_nodes.get(bn.id) {
      None =>
        return Err(
          IncompatibleSnapshots("node missing in candidate snapshot: " + bn.id),
        )
      Some(cn) => {
        let dh = cn.head - bn.head
        let dp = cn.pressure - bn.pressure
        let dd = cn.demand - bn.demand
        if dh.abs() > max_dh {
          max_dh = dh.abs()
        }
        if dp.abs() > max_dp {
          max_dp = dp.abs()
        }
        node_diffs.push({
          id: bn.id,
          head_delta: dh,
          pressure_delta: dp,
          demand_delta: dd,
        })
      }
    }
  }

  let link_diffs : Array[LinkDiffEntry] = []
  let mut max_dq = 0.0
  let mut status_changes : Int32 = 0
  for bl in baseline.links {
    match cand_links.get(bl.id) {
      None =>
        return Err(
          IncompatibleSnapshots("link missing in candidate snapshot: " + bl.id),
        )
      Some(cl) => {
        let dq = cl.flow - bl.flow
        let dv = cl.velocity - bl.velocity
        let dhl = cl.headloss - bl.headloss
        let sc = bl.status != cl.status
        if dq.abs() > max_dq {
          max_dq = dq.abs()
        }
        if sc {
          status_changes += 1
        }
        link_diffs.push({
          id: bl.id,
          flow_delta: dq,
          velocity_delta: dv,
          headloss_delta: dhl,
          status_changed: sc,
        })
      }
    }
  }

  let ok = max_dh <= head_tolerance &&
    max_dq <= flow_tolerance &&
    status_changes == 0

  Ok({
    within_tolerance: ok,
    head_tolerance,
    flow_tolerance,
    max_abs_head_delta: max_dh,
    max_abs_pressure_delta: max_dp,
    max_abs_flow_delta: max_dq,
    status_change_count: status_changes,
    node_diffs,
    link_diffs,
  })
}
