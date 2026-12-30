///|
/// Internal compiled link descriptor used by the GGA solver in CFS/ft units.
priv struct InternalLink {
  id : String
  kind : LinkKind
  u : Int32 // node1 index
  v : Int32 // node2 index
  length_ft : Double
  diam_ft : Double
  roughness : Double
  minor_loss : Double
  has_check_valve : Bool
  pump_curve : FittedPumpCurve?
  pump_speed : Double
  pump_efficiency : Double
  pump_eff_curve_id : String?
  valve_type : ValveType?
  valve_setting_internal : Double // ft head for PRV/PSV/PBV, CFS for FCV, K for TCV
  gpv_curve : Array[(Double, Double)]?
}

///|
/// Internal compiled node descriptor used by the GGA solver in CFS/ft units.
priv struct InternalNode {
  id : String
  kind : NodeKind
  elev_ft : Double
  demand_cfs : Double
  emitter_internal : Double
  fixed_head_ft : Double
}

///|
/// Runtime override state for a single hydraulic solve (used by EPS, controls, and scenarios).
pub(all) struct SolveOverrides {
  time_sec : Int32
  tank_heads_ft : Map[String, Double]
  reservoir_head_mult : Map[String, Double]
  demand_mult_by_node : Map[String, Double]
  demand_override_by_node : Map[String, Double]
  link_status_override : Map[String, LinkStatus]
  link_setting_override : Map[String, Double]
  pump_speed_mult : Map[String, Double]
  extra_demand_user : Map[String, Double]
  initial_heads_ft : Map[String, Double]
  initial_flows_cfs : Map[String, Double]
}

///|
pub fn SolveOverrides::none() -> SolveOverrides {
  {
    time_sec: 0,
    tank_heads_ft: Map([]),
    reservoir_head_mult: Map([]),
    demand_mult_by_node: Map([]),
    demand_override_by_node: Map([]),
    link_status_override: Map([]),
    link_setting_override: Map([]),
    pump_speed_mult: Map([]),
    extra_demand_user: Map([]),
    initial_heads_ft: Map([]),
    initial_flows_cfs: Map([]),
  }
}

///|
/// Evaluate a named pattern multiplier at elapsed time `time_sec`.
pub fn Network::pattern_multiplier_at(
  self : Network,
  pattern_id : String?,
  time_sec : Int32,
) -> Double {
  let effective_id = match pattern_id {
    Some(pid) => Some(pid)
    None => self.options.default_pattern
  }
  match effective_id {
    None => 1.0
    Some(pid) => {
      for p in self.patterns {
        if p.id == pid && p.multipliers.length() > 0 {
          let step_sec = if self.options.pattern_timestep_sec > 0 {
            self.options.pattern_timestep_sec
          } else {
            3600
          }
          let elapsed = time_sec + self.options.pattern_start_sec
          let raw_idx = if elapsed < 0 { 0 } else { elapsed / step_sec }
          let idx = raw_idx % p.multipliers.length()
          return p.multipliers[idx]
        }
      }
      1.0
    }
  }
}

///|
/// Evaluate total patterned junction demand (in user flow units, before global `demand_multiplier`)
/// at elapsed time `time_sec`, honoring multi-category `[DEMANDS]` with independent `[PATTERNS]`.
pub fn Network::junction_demand_at(
  self : Network,
  j : Junction,
  time_sec : Int32,
) -> Double {
  if j.demand_categories.length() == 0 {
    return j.base_demand * self.pattern_multiplier_at(j.pattern_id, time_sec)
  }
  let mut total = 0.0
  for cat in j.demand_categories {
    total += cat.base_demand *
      self.pattern_multiplier_at(cat.pattern_id, time_sec)
  }
  total
}

///|
/// Solve steady-state hydraulics using the Todini-Pilati Global Gradient Algorithm (GGA)
/// with exact augmented-system Lagrange enforcement for active PRV/PSV control valves.
pub fn Network::solve_steady_state(
  self : Network,
) -> Result[HydraulicSnapshot, EpanetError] {
  let overrides = SolveOverrides::none()
  // Apply t=0 pattern multipliers (including multi-category [DEMANDS])
  for j in self.junctions {
    overrides.demand_override_by_node[j.id] = self.junction_demand_at(j, 0)
  }
  for r in self.reservoirs {
    let m = match r.head_pattern_id {
      Some(pid) => self.pattern_multiplier_at(Some(pid), 0)
      None => 1.0
    }
    overrides.reservoir_head_mult[r.id] = m
  }
  for p in self.pumps {
    let m = match p.speed_pattern_id {
      Some(pid) => self.pattern_multiplier_at(Some(pid), 0)
      None => 1.0
    }
    overrides.pump_speed_mult[p.id] = m
  }
  self.solve_with_overrides(overrides)
}

///|
/// Internal steady-state GGA solver supporting tank heads, pattern multipliers, and controls.
pub fn Network::solve_with_overrides(
  self : Network,
  ov : SolveOverrides,
) -> Result[HydraulicSnapshot, EpanetError] {
  match self.validate() {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let opts = self.options
  let units = opts.units
  let sp_grav = opts.specific_gravity

  // Index nodes: junctions [0..nj), reservoirs & tanks [nj..n_tot)
  let nodes : Array[InternalNode] = []
  let node_index : Map[String, Int32] = Map([])
  for j in self.junctions {
    let patterned_d = match ov.demand_override_by_node.get(j.id) {
      Some(v) => v
      None => {
        let pat_m = match ov.demand_mult_by_node.get(j.id) {
          Some(v) => v
          None => 1.0
        }
        j.base_demand * pat_m
      }
    }
    let extra_u = match ov.extra_demand_user.get(j.id) {
      Some(v) => v
      None => 0.0
    }
    let d_user = patterned_d * opts.demand_multiplier + extra_u
    let idx = nodes.length()
    node_index[j.id] = idx
    nodes.push({
      id: j.id,
      kind: JunctionNode,
      elev_ft: length_to_ft(j.elevation, units),
      demand_cfs: flow_to_cfs(d_user, units),
      emitter_internal: emitter_coeff_to_internal(
        j.emitter_coeff,
        units,
        sp_grav,
        opts.emitter_exponent,
      ),
      fixed_head_ft: 0.0,
    })
  }
  let nj = nodes.length()

  for r in self.reservoirs {
    let hm = match ov.reservoir_head_mult.get(r.id) {
      Some(v) => v
      None => 1.0
    }
    let h_ft = length_to_ft(r.head * hm, units)
    let idx = nodes.length()
    node_index[r.id] = idx
    nodes.push({
      id: r.id,
      kind: ReservoirNode,
      elev_ft: h_ft,
      demand_cfs: 0.0,
      emitter_internal: 0.0,
      fixed_head_ft: h_ft,
    })
  }
  for t in self.tanks {
    let h_ft = match ov.tank_heads_ft.get(t.id) {
      Some(v) => v
      None => length_to_ft(t.elevation + t.init_level, units)
    }
    let idx = nodes.length()
    node_index[t.id] = idx
    nodes.push({
      id: t.id,
      kind: TankNode,
      elev_ft: length_to_ft(t.elevation, units),
      demand_cfs: 0.0,
      emitter_internal: 0.0,
      fixed_head_ft: h_ft,
    })
  }
  let n_tot = nodes.length()

  // Compile links into internal representation
  let links : Array[InternalLink] = []
  let statuses : Array[LinkStatus] = []
  let fixed_closed : Array[Bool] = []
  let fixed_open : Array[Bool] = []

  for p in self.pipes {
    let u = node_index[p.node1]
    let v = node_index[p.node2]
    let st = match ov.link_status_override.get(p.id) {
      Some(Closed) => Closed
      Some(_) => Open
      None => p.initial_status
    }
    links.push({
      id: p.id,
      kind: PipeLink,
      u,
      v,
      length_ft: length_to_ft(p.length, units),
      diam_ft: diameter_to_ft(p.diameter, units),
      roughness: p.roughness,
      minor_loss: p.minor_loss,
      has_check_valve: p.has_check_valve,
      pump_curve: None,
      pump_speed: 1.0,
      pump_efficiency: 0.75,
      pump_eff_curve_id: None,
      valve_type: None,
      valve_setting_internal: 0.0,
      gpv_curve: None,
    })
    statuses.push(st)
    fixed_closed.push(st == Closed)
    fixed_open.push(false)
  }

  for p in self.pumps {
    let u = node_index[p.node1]
    let v = node_index[p.node2]
    let fitted = match fit_pump_curve(p.spec, self.curves, units) {
      Ok(fc) => fc
      Err(e) => return Err(e)
    }
    let st = match ov.link_status_override.get(p.id) {
      Some(Closed) => Closed
      Some(_) => Open
      None => p.initial_status
    }
    let spd_override = match ov.link_setting_override.get(p.id) {
      Some(s) => s
      None => p.speed
    }
    let spd_m = match ov.pump_speed_mult.get(p.id) {
      Some(m) => m
      None => 1.0
    }
    let eff_speed = spd_override * spd_m
    let eff_status = if eff_speed <= 0.0 { Closed } else { st }
    links.push({
      id: p.id,
      kind: PumpLink,
      u,
      v,
      length_ft: 0.0,
      diam_ft: 1.0,
      roughness: 0.0,
      minor_loss: 0.0,
      has_check_valve: true,
      pump_curve: Some(fitted),
      pump_speed: eff_speed,
      pump_efficiency: p.efficiency,
      pump_eff_curve_id: p.efficiency_curve_id,
      valve_type: None,
      valve_setting_internal: 0.0,
      gpv_curve: None,
    })
    statuses.push(eff_status)
    fixed_closed.push(eff_status == Closed)
    fixed_open.push(false)
  }

  for vl in self.valves {
    let u = node_index[vl.node1]
    let v = node_index[vl.node2]
    let st = match ov.link_status_override.get(vl.id) {
      Some(s) => s
      None => vl.initial_status
    }
    let raw_set = match ov.link_setting_override.get(vl.id) {
      Some(s) => s
      None => vl.setting
    }
    let set_internal = match vl.valve_type {
      PRV => nodes[v].elev_ft + pressure_to_head_ft(raw_set, units, sp_grav)
      PSV => nodes[u].elev_ft + pressure_to_head_ft(raw_set, units, sp_grav)
      PBV => pressure_to_head_ft(raw_set, units, sp_grav)
      FCV => flow_to_cfs(raw_set, units)
      TCV => raw_set
      GPV => 0.0
    }
    let gpv_pts : Array[(Double, Double)]? = match
      (vl.valve_type, vl.curve_id) {
      (GPV, Some(cid)) =>
        match fit_gpv_curve(cid, self.curves, units) {
          Ok(pts) => Some(pts)
          Err(e) => return Err(e)
        }
      _ => None
    }
    let init_st = match vl.valve_type {
      // PRV/PSV/FCV start Open on iteration 1 (like EPANET 2.2) so dead-end subtrees never
      // decouple before initial heads are solved; PBV/TCV honor Active vs forced-Open vs Closed.
      PRV | PSV | FCV | GPV => if st == Closed { Closed } else { Open }
      PBV | TCV => st
    }
    links.push({
      id: vl.id,
      kind: ValveLink,
      u,
      v,
      length_ft: 0.0,
      diam_ft: diameter_to_ft(vl.diameter, units),
      roughness: 0.0,
      minor_loss: vl.minor_loss,
      has_check_valve: vl.valve_type == PRV || vl.valve_type == PSV,
      pump_curve: None,
      pump_speed: 1.0,
      pump_efficiency: 0.75,
      pump_eff_curve_id: None,
      valve_type: Some(vl.valve_type),
      valve_setting_internal: set_internal,
      gpv_curve: gpv_pts,
    })
    statuses.push(init_st)
    fixed_closed.push(st == Closed)
    fixed_open.push(
      st == Open &&
      (
        vl.valve_type == PRV ||
        vl.valve_type == PSV ||
        vl.valve_type == FCV ||
        vl.valve_type == PBV ||
        vl.valve_type == TCV
      ),
    )
  }
  let n_links = links.length()

  // Verify dynamic connectivity under current runtime link overrides
  if nj > 0 {
    let reachable = Array::make(n_tot, false)
    let bfs : Array[Int32] = []
    for i in nj..<n_tot {
      reachable[i] = true
      bfs.push(i)
    }
    let mut bh = 0
    while bh < bfs.length() {
      let cur = bfs[bh]
      bh += 1
      for k in 0..<n_links {
        if statuses[k] == Closed {
          continue
        }
        if links[k].u == cur && !reachable[links[k].v] {
          reachable[links[k].v] = true
          bfs.push(links[k].v)
        } else if links[k].v == cur && !reachable[links[k].u] {
          reachable[links[k].u] = true
          bfs.push(links[k].u)
        }
      }
    }
    let iso : Array[String] = []
    for i in 0..<nj {
      if !reachable[i] {
        iso.push(nodes[i].id)
      }
    }
    if iso.length() > 0 {
      return Err(DisconnectedNetwork(iso))
    }
  }

  // Initialize heads and flows (EPANET 2.2 style: velocity = 1 ft/s initial flow guess)
  let mut avg_fixed_head = 0.0
  for i in nj..<n_tot {
    avg_fixed_head += nodes[i].fixed_head_ft
  }
  avg_fixed_head = avg_fixed_head / (n_tot - nj).to_double()

  let heads = Array::make(n_tot, avg_fixed_head)
  for i in 0..<nj {
    match ov.initial_heads_ft.get(nodes[i].id) {
      Some(h0) => if h0.is_finite() { heads[i] = h0 }
      None => ()
    }
  }
  for i in nj..<n_tot {
    heads[i] = nodes[i].fixed_head_ft
  }

  let flows = Array::make(n_links, 0.0)
  for k in 0..<n_links {
    if statuses[k] == Closed {
      flows[k] = 0.0
    } else {
      match ov.initial_flows_cfs.get(links[k].id) {
        Some(q0) if q0.is_finite() && q0.abs() > 1.0e-7 => flows[k] = q0
        _ =>
          match links[k].kind {
            PipeLink => {
              let area = 0.25 * @math.PI * links[k].diam_ft * links[k].diam_ft
              flows[k] = area * 1.0 // 1 ft/s initial guess
            }
            PumpLink =>
              match links[k].pump_curve {
                Some(PowerLaw(h0, r, n)) => {
                  let q_est = @math.pow((h0 * 0.25 / r).max(1.0e-6), 1.0 / n)
                  flows[k] = q_est * links[k].pump_speed
                }
                Some(Piecewise(pts)) => {
                  let mid = pts[pts.length() / 2].0
                  flows[k] = if mid > 0.0 {
                    mid * links[k].pump_speed
                  } else {
                    1.0
                  }
                }
                _ => flows[k] = 1.0
              }
            ValveLink =>
              match links[k].valve_type {
                Some(FCV) =>
                  flows[k] = links[k].valve_setting_internal.max(1.0e-4)
                _ => {
                  let area = 0.25 *
                    @math.PI *
                    links[k].diam_ft *
                    links[k].diam_ft
                  flows[k] = area * 1.0
                }
              }
          }
      }
    }
  }

  // Precompute Pressure-Driven Analysis (Wagner 1988 / EPANET 2.2) virtual-link state
  // Mode per junction: 0 = Zero (p <= Pmin), 1 = Partial (Pmin < p < Preq), 2 = Full (p >= Preq)
  let is_pda = opts.demand_model == PDA
  let pmin_ft = pressure_to_head_ft(opts.minimum_pressure, units, sp_grav)
  let preq_ft = pressure_to_head_ft(opts.required_pressure, units, sp_grav)
  let pda_span_ft = (preq_ft - pmin_ft).max(1.0e-6)
  let pda_mode : Array[Int32] = Array::make(nj, 2)
  let pda_q : Array[Double] = Array::make(nj, 0.0)
  if is_pda {
    for i in 0..<nj {
      if nodes[i].demand_cfs > 0.0 {
        pda_mode[i] = 1
        pda_q[i] = 0.5 * nodes[i].demand_cfs
      } else {
        pda_q[i] = nodes[i].demand_cfs
      }
    }
  }

  // GGA outer iteration loop (honors [OPTIONS] UNBALANCED CONTINUE N, HEADERROR, FLOWCHANGE, DAMPLIMIT, CHECKFREQ, MAXCHECK)
  let base_trials = if opts.trials < 10 { 10 } else { opts.trials }
  let max_trials = base_trials + opts.unbalanced_continue.max(0)
  let head_error_limit_ft = if opts.head_error > 0.0 {
    length_to_ft(opts.head_error, units)
  } else {
    1.0e-5
  }
  let flow_change_limit_cfs = if opts.flow_change > 0.0 {
    flow_to_cfs(opts.flow_change, units)
  } else {
    0.0
  }
  let mut converged = false
  let mut iters_done : Int32 = 0
  let mut rel_flow_change = 1.0
  let mut cached_md_perm : Array[Int32] = []
  let mut perm_dirty = true

  for iter in 1..<=max_trials {
    iters_done = iter
    // Evaluate link headlosses and derivatives
    let link_hl = Array::make(n_links, 0.0)
    let link_dh = Array::make(n_links, 1.0)
    // Collect active PRV/PSV indices that require exact augmented Lagrange multiplier rows
    let aug_links : Array[Int32] = []
    let aug_slot = Array::make(n_links, -1)

    for k in 0..<n_links {
      if statuses[k] == Closed {
        link_hl[k] = 0.0
        link_dh[k] = 1.0
        continue
      }
      let lk = links[k]
      match lk.kind {
        PipeLink => {
          let ev = eval_pipe_headloss(
            flows[k],
            lk.length_ft,
            lk.diam_ft,
            lk.roughness,
            lk.minor_loss,
            opts.headloss,
            units,
            opts.viscosity,
          )
          link_hl[k] = ev.headloss_ft
          link_dh[k] = ev.derivative_ft_per_cfs
        }
        PumpLink =>
          match lk.pump_curve {
            Some(pc) => {
              let ev = eval_pump_headloss(flows[k], pc, lk.pump_speed, sp_grav)
              link_hl[k] = ev.headloss_ft
              link_dh[k] = ev.derivative_ft_per_cfs
            }
            None => ()
          }
        ValveLink =>
          match lk.valve_type {
            Some(PRV) | Some(PSV) =>
              if statuses[k] == Active {
                aug_slot[k] = aug_links.length()
                aug_links.push(k)
              } else {
                let ev = eval_minor_loss_valve(
                  flows[k],
                  lk.diam_ft,
                  lk.minor_loss,
                )
                link_hl[k] = ev.headloss_ft
                link_dh[k] = ev.derivative_ft_per_cfs
              }
            Some(FCV) =>
              if statuses[k] != Active {
                let ev = eval_minor_loss_valve(
                  flows[k],
                  lk.diam_ft,
                  lk.minor_loss,
                )
                link_hl[k] = ev.headloss_ft
                link_dh[k] = ev.derivative_ft_per_cfs
              }
            Some(PBV) =>
              if statuses[k] == Active {
                aug_slot[k] = aug_links.length()
                aug_links.push(k)
              } else {
                let ev = eval_minor_loss_valve(
                  flows[k],
                  lk.diam_ft,
                  lk.minor_loss,
                )
                link_hl[k] = ev.headloss_ft
                link_dh[k] = ev.derivative_ft_per_cfs
              }
            Some(TCV) => {
              let k_loss = if statuses[k] == Active {
                lk.valve_setting_internal
              } else {
                lk.minor_loss
              }
              let ev = eval_minor_loss_valve(flows[k], lk.diam_ft, k_loss)
              link_hl[k] = ev.headloss_ft
              link_dh[k] = ev.derivative_ft_per_cfs
            }
            Some(GPV) =>
              match lk.gpv_curve {
                Some(pts) => {
                  let ev = eval_gpv_headloss(flows[k], pts)
                  link_hl[k] = ev.headloss_ft
                  link_dh[k] = ev.derivative_ft_per_cfs
                }
                None => ()
              }
            None => ()
          }
      }
    }

    let n_aug = aug_links.length()
    let dim = nj + n_aug
    let mat = SparseLinearBuilder::new(dim)
    let rhs = Array::make(dim, 0.0)

    // Assemble nodal demand (DDA or virtual-link Wagner PDA) & pressure-dependent emitters
    let pda_p = Array::make(nj, 0.0)
    let pda_y = Array::make(nj, 0.0)
    for i in 0..<nj {
      let p_head = heads[i] - nodes[i].elev_ft
      if is_pda && nodes[i].demand_cfs > 0.0 {
        if pda_mode[i] == 0 {
          ()
        } else if pda_mode[i] == 2 {
          rhs[i] -= nodes[i].demand_cfs
        } else {
          let ev = eval_pda_virtual_link(
            pda_q[i],
            nodes[i].demand_cfs,
            pda_span_ft,
            opts.pressure_exponent,
          )
          let p_i = 1.0 / ev.derivative_ft_per_cfs
          let y_i = ev.headloss_ft / ev.derivative_ft_per_cfs
          pda_p[i] = p_i
          pda_y[i] = y_i
          let h_min_i = nodes[i].elev_ft + pmin_ft
          mat.add(i, i, p_i)
          rhs[i] += p_i * h_min_i - (pda_q[i] - y_i)
        }
      } else {
        rhs[i] -= nodes[i].demand_cfs
      }
      let ce = nodes[i].emitter_internal
      if ce > 0.0 {
        if p_head > 0.0 {
          let gamma = opts.emitter_exponent
          let qe = ce * @math.pow(p_head, gamma)
          let ge = gamma * ce * @math.pow(p_head, gamma - 1.0)
          mat.add(i, i, ge)
          rhs[i] += ge * heads[i] - qe
        }
      }
    }

    // Assemble normal open links, active FCVs, and augmented active PRV/PSV rows
    for k in 0..<n_links {
      if statuses[k] == Closed {
        continue
      }
      let lk = links[k]
      let u = lk.u
      let v = lk.v

      if lk.kind == ValveLink &&
        lk.valve_type == Some(FCV) &&
        statuses[k] == Active {
        let qset = lk.valve_setting_internal
        if u < nj {
          rhs[u] -= qset
        }
        if v < nj {
          rhs[v] += qset
        }
        continue
      }

      if aug_slot[k] >= 0 {
        let r_idx = nj + aug_slot[k]
        // Upstream u loses Q_k (+1 * Q_k in outflow-inflow=0); downstream v gains Q_k (-1 * Q_k)
        if u < nj {
          mat.add(u, r_idx, 1.0)
        }
        if v < nj {
          mat.add(v, r_idx, -1.0)
        }
        match lk.valve_type {
          Some(PBV) =>
            // Exact EPANET 2.2 PBV pressure-break constraint: H_u - H_v = setting
            if u < nj || v < nj {
              let mut rhs_pbv = lk.valve_setting_internal
              if u < nj {
                mat.set(r_idx, u, 1.0)
              } else {
                rhs_pbv -= nodes[u].fixed_head_ft
              }
              if v < nj {
                mat.set(r_idx, v, -1.0)
              } else {
                rhs_pbv += nodes[v].fixed_head_ft
              }
              rhs[r_idx] = rhs_pbv
            } else {
              mat.set(r_idx, r_idx, 1.0)
              rhs[r_idx] = 0.0
            }
          _ => {
            // Pressure target equation on controlled node (PRV controls v, PSV controls u)
            let ctrl_node = match lk.valve_type {
              Some(PRV) => v
              _ => u // PSV
            }
            if ctrl_node < nj {
              mat.set(r_idx, ctrl_node, 1.0)
              rhs[r_idx] = lk.valve_setting_internal
            } else {
              // Controlled node is fixed-head: valve flow must be zero or unconstrained -> unit diagonal
              mat.set(r_idx, r_idx, 1.0)
              rhs[r_idx] = 0.0
            }
          }
        }
        continue
      }

      // Standard GGA link contribution
      let p_k = 1.0 / link_dh[k]
      let y_k = link_hl[k] / link_dh[k]
      let q_minus_y = flows[k] - y_k

      if u < nj {
        mat.add(u, u, p_k)
        if v < nj {
          mat.add(u, v, -p_k)
        } else {
          rhs[u] += p_k * nodes[v].fixed_head_ft
        }
        rhs[u] -= q_minus_y
      }
      if v < nj {
        mat.add(v, v, p_k)
        if u < nj {
          mat.add(v, u, -p_k)
        } else {
          rhs[v] += p_k * nodes[u].fixed_head_ft
        }
        rhs[v] += q_minus_y
      }
    }

    // Solve for new nodal heads & active PRV/PSV flows (dense for small, cached MD sparse LU for large)
    let sol = if dim > 0 {
      if dim > 40 && (perm_dirty || cached_md_perm.length() != dim) {
        cached_md_perm = compute_min_degree_ordering(mat)
        perm_dirty = false
      }
      match
        solve_sparse_linear_system_with_perm(mat, rhs, cached_md_perm, iter) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      []
    }

    // Update heads (fixed-head nodes remain unchanged)
    let new_heads = Array::make(n_tot, 0.0)
    for i in 0..<nj {
      new_heads[i] = sol[i]
    }
    for i in nj..<n_tot {
      new_heads[i] = nodes[i].fixed_head_ft
    }

    // Compute new link flows
    let new_flows = Array::make(n_links, 0.0)
    for k in 0..<n_links {
      if statuses[k] == Closed {
        new_flows[k] = 0.0
        continue
      }
      let lk = links[k]
      if lk.kind == ValveLink &&
        lk.valve_type == Some(FCV) &&
        statuses[k] == Active {
        new_flows[k] = lk.valve_setting_internal
      } else if aug_slot[k] >= 0 {
        new_flows[k] = sol[nj + aug_slot[k]]
      } else {
        let p_k = 1.0 / link_dh[k]
        let y_k = link_hl[k] / link_dh[k]
        let dh_new = new_heads[lk.u] - new_heads[lk.v]
        new_flows[k] = flows[k] - y_k + p_k * dh_new
      }
    }

    // Compute new virtual PDA outflow demands
    let new_pda_q = Array::make(nj, 0.0)
    if is_pda {
      for i in 0..<nj {
        if nodes[i].demand_cfs > 0.0 {
          if pda_mode[i] == 0 {
            new_pda_q[i] = 0.0
          } else if pda_mode[i] == 2 {
            new_pda_q[i] = nodes[i].demand_cfs
          } else {
            let h_min_i = nodes[i].elev_ft + pmin_ft
            new_pda_q[i] = pda_q[i] -
              pda_y[i] +
              pda_p[i] * (new_heads[i] - h_min_i)
          }
        }
      }
    }

    // Compute preliminary convergence metrics before status-check cadence decision
    let mut sum_dq = 0.0
    let mut sum_q = 0.0
    let mut max_dh_iter = 0.0
    let mut max_dq_iter = 0.0
    for k in 0..<n_links {
      let dq_k = (new_flows[k] - flows[k]).abs()
      sum_dq += dq_k
      sum_q += new_flows[k].abs()
      if dq_k > max_dq_iter {
        max_dq_iter = dq_k
      }
    }
    if is_pda {
      for i in 0..<nj {
        if nodes[i].demand_cfs > 0.0 {
          sum_dq += (new_pda_q[i] - pda_q[i]).abs()
          sum_q += new_pda_q[i].abs()
        }
      }
    }
    for i in 0..<nj {
      let dh_i = (new_heads[i] - heads[i]).abs()
      if dh_i > max_dh_iter {
        max_dh_iter = dh_i
      }
    }
    rel_flow_change = if sum_q > 1.0e-12 { sum_dq / sum_q } else { sum_dq }

    // Helper: check whether `start_node` retains a head/PDA/emitter reference without crossing `skip_k`.
    // Prevents activating or closing a PRV/PSV/FCV when doing so would isolate a DDA subnetwork
    // into a floating singular component (matching EPANET 2.2 valve behavior).
    let node_has_head_ref_without = fn(
      start_node : Int32,
      skip_k : Int32,
    ) -> Bool {
      if is_pda {
        return true
      }
      let seen = Array::make(n_tot, false)
      let q_bfs : Array[Int32] = [start_node]
      seen[start_node] = true
      let mut qh = 0
      while qh < q_bfs.length() {
        let cur = q_bfs[qh]
        qh += 1
        if cur >= nj || nodes[cur].emitter_internal > 0.0 {
          return true
        }
        for m in 0..<n_links {
          if m == skip_k || statuses[m] == Closed {
            continue
          }
          let lm = links[m]
          if lm.kind == ValveLink && statuses[m] == Active {
            match lm.valve_type {
              Some(PRV) => {
                if cur == lm.v {
                  return true
                }
                continue
              }
              Some(PSV) => {
                if cur == lm.u {
                  return true
                }
                continue
              }
              Some(FCV) => continue
              Some(PBV) | Some(TCV) | Some(GPV) | None => ()
            }
          }
          if lm.u == cur && !seen[lm.v] {
            seen[lm.v] = true
            q_bfs.push(lm.v)
          } else if lm.v == cur && !seen[lm.u] {
            seen[lm.u] = true
            q_bfs.push(lm.u)
          }
        }
      }
      false
    }

    // Check status transitions for virtual PDA links (always) and check valves/pumps/PRV/PSV/FCV
    // following EPANET 2.2 [OPTIONS] CHECKFREQ and MAXCHECK cadence (plus mandatory final check
    // whenever convergence tolerances are met so no solution converges with an invalid link status).
    let mut status_changed = false
    let pda_switched = Array::make(nj, false)
    if is_pda {
      for i in 0..<nj {
        let req = nodes[i].demand_cfs
        if req <= 0.0 {
          continue
        }
        let p_new = new_heads[i] - nodes[i].elev_ft
        let qn = new_pda_q[i]
        if pda_mode[i] == 1 {
          if qn < -1.0e-9 || (qn.abs() <= 1.0e-9 && p_new < pmin_ft - 1.0e-6) {
            pda_mode[i] = 0
            new_pda_q[i] = 0.0
            pda_switched[i] = true
            status_changed = true
          } else if qn > req + 1.0e-9 {
            pda_mode[i] = 2
            new_pda_q[i] = req
            pda_switched[i] = true
            status_changed = true
          } else if qn < 0.0 {
            new_pda_q[i] = 0.0
          }
        } else if pda_mode[i] == 0 {
          if p_new > pmin_ft + 1.0e-5 {
            pda_mode[i] = 1
            let (d_est, _) = eval_pda_demand(
              req,
              p_new,
              pmin_ft,
              preq_ft,
              opts.pressure_exponent,
            )
            new_pda_q[i] = d_est.min(0.5 * req).max(1.0e-5 * req)
            pda_switched[i] = true
            status_changed = true
          }
        } else if pda_mode[i] == 2 {
          if p_new < preq_ft - 1.0e-5 {
            pda_mode[i] = 1
            let (d_est, _) = eval_pda_demand(
              req,
              p_new,
              pmin_ft,
              preq_ft,
              opts.pressure_exponent,
            )
            new_pda_q[i] = d_est.min(0.95 * req).max(1.0e-5 * req)
            pda_switched[i] = true
            status_changed = true
          }
        }
      }
    }
    let flow_change_prelim_ok = if flow_change_limit_cfs > 0.0 {
      max_dq_iter <= flow_change_limit_cfs
    } else {
      true
    }
    let prelim_converged = rel_flow_change <= opts.accuracy &&
      max_dh_iter <= head_error_limit_ft &&
      flow_change_prelim_ok
    let do_link_status_check = iter == 1 ||
      (iter <= opts.max_check && iter % opts.check_freq == 0) ||
      prelim_converged
    let mut cv_closed_this_iter = false
    if do_link_status_check {
      for k in 0..<n_links {
        if fixed_closed[k] || fixed_open[k] {
          continue
        }
        let lk = links[k]
        let hu = new_heads[lk.u]
        let hv = new_heads[lk.v]
        let qn = new_flows[k]
        match lk.kind {
          PipeLink =>
            if lk.has_check_valve {
              if statuses[k] == Open &&
                (qn < -1.0e-7 || (qn.abs() < 1.0e-7 && hu < hv - 1.0e-6)) {
                statuses[k] = Closed
                new_flows[k] = 0.0
                cv_closed_this_iter = true
                status_changed = true
              } else if statuses[k] == Closed && hu > hv + 1.0e-5 {
                statuses[k] = Open
                status_changed = true
              }
            }
          PumpLink =>
            match lk.pump_curve {
              Some(pc) => {
                let h_shut = pump_shutoff_head_ft(pc, lk.pump_speed)
                if statuses[k] == Open &&
                  (qn < -1.0e-7 || hv - hu > h_shut + 1.0e-4) {
                  statuses[k] = Closed
                  new_flows[k] = 0.0
                  status_changed = true
                } else if statuses[k] == Closed && hv - hu < h_shut - 1.0e-4 {
                  statuses[k] = Open
                  new_flows[k] = 1.0e-2
                  status_changed = true
                }
              }
              None => ()
            }
          ValveLink =>
            match lk.valve_type {
              Some(PRV) => {
                let hset = lk.valve_setting_internal
                let h_min = eval_minor_loss_valve(
                    qn.max(0.0),
                    lk.diam_ft,
                    lk.minor_loss,
                  ).headloss_ft
                if statuses[k] == Active {
                  if !cv_closed_this_iter &&
                    qn < -1.0e-7 &&
                    node_has_head_ref_without(lk.u, k) &&
                    node_has_head_ref_without(lk.v, k) {
                    statuses[k] = Closed
                    new_flows[k] = 0.0
                    status_changed = true
                  } else if hu < hset + h_min - 1.0e-6 {
                    statuses[k] = Open
                    status_changed = true
                  }
                } else if statuses[k] == Open {
                  if !cv_closed_this_iter &&
                    qn < -1.0e-7 &&
                    node_has_head_ref_without(lk.u, k) &&
                    node_has_head_ref_without(lk.v, k) {
                    statuses[k] = Closed
                    new_flows[k] = 0.0
                    status_changed = true
                  } else if hv > hset + 1.0e-5 &&
                    node_has_head_ref_without(lk.u, k) {
                    statuses[k] = Active
                    status_changed = true
                  }
                } else if statuses[k] == Closed {
                  if hu > hv + 1.0e-5 && hv < hset - 1.0e-5 {
                    statuses[k] = if hu >= hset &&
                      node_has_head_ref_without(lk.u, k) {
                      Active
                    } else {
                      Open
                    }
                    status_changed = true
                  }
                }
              }
              Some(PSV) => {
                let hset = lk.valve_setting_internal
                let h_min = eval_minor_loss_valve(
                    qn.max(0.0),
                    lk.diam_ft,
                    lk.minor_loss,
                  ).headloss_ft
                if statuses[k] == Active {
                  if !cv_closed_this_iter &&
                    qn < -1.0e-7 &&
                    node_has_head_ref_without(lk.u, k) &&
                    node_has_head_ref_without(lk.v, k) {
                    statuses[k] = Closed
                    new_flows[k] = 0.0
                    status_changed = true
                  } else if hv > hset - h_min + 1.0e-6 {
                    statuses[k] = Open
                    status_changed = true
                  }
                } else if statuses[k] == Open {
                  if !cv_closed_this_iter &&
                    qn < -1.0e-7 &&
                    node_has_head_ref_without(lk.u, k) &&
                    node_has_head_ref_without(lk.v, k) {
                    statuses[k] = Closed
                    new_flows[k] = 0.0
                    status_changed = true
                  } else if hu < hset - 1.0e-5 &&
                    node_has_head_ref_without(lk.v, k) {
                    statuses[k] = Active
                    status_changed = true
                  }
                } else if statuses[k] == Closed {
                  if hu > hset + 1.0e-5 && hu > hv + 1.0e-5 {
                    statuses[k] = if node_has_head_ref_without(lk.v, k) {
                      Active
                    } else {
                      Open
                    }
                    status_changed = true
                  }
                }
              }
              Some(FCV) => {
                let qset = lk.valve_setting_internal
                let h_min = eval_minor_loss_valve(
                    qset,
                    lk.diam_ft,
                    lk.minor_loss,
                  ).headloss_ft
                if statuses[k] == Active {
                  if hu - hv < h_min - 1.0e-5 {
                    statuses[k] = Open
                    status_changed = true
                  }
                } else if statuses[k] == Open {
                  if qn > qset + 1.0e-7 &&
                    node_has_head_ref_without(lk.u, k) &&
                    node_has_head_ref_without(lk.v, k) {
                    statuses[k] = Active
                    new_flows[k] = qset
                    status_changed = true
                  }
                }
              }
              Some(PBV) | Some(TCV) | Some(GPV) | None => ()
            }
        }
      }
    }
    if status_changed {
      perm_dirty = true
    }

    // Damping: honor EPANET 2.2 [OPTIONS] DAMPLIMIT (0.6 relaxation) + late-trial oscillation damping
    let damp = if opts.damp_limit > 0.0 && rel_flow_change <= opts.damp_limit {
      0.6
    } else if iter > base_trials ||
      (iter > 35 && rel_flow_change > opts.accuracy * 10.0) {
      0.55
    } else {
      1.0
    }
    for i in 0..<n_tot {
      heads[i] = heads[i] + damp * (new_heads[i] - heads[i])
    }
    for k in 0..<n_links {
      if statuses[k] == Closed {
        flows[k] = 0.0
      } else {
        flows[k] = flows[k] + damp * (new_flows[k] - flows[k])
      }
    }
    if is_pda {
      for i in 0..<nj {
        if nodes[i].demand_cfs > 0.0 {
          if pda_switched[i] || pda_mode[i] != 1 {
            pda_q[i] = new_pda_q[i]
          } else {
            pda_q[i] = (pda_q[i] + damp * (new_pda_q[i] - pda_q[i])).max(0.0)
          }
        }
      }
    }

    let flow_change_ok = if flow_change_limit_cfs > 0.0 {
      max_dq_iter <= flow_change_limit_cfs
    } else {
      true
    }
    if !status_changed &&
      rel_flow_change <= opts.accuracy &&
      max_dh_iter <= head_error_limit_ft &&
      flow_change_ok {
      // Also confirm link headloss residual is small before declaring convergence
      let mut max_hl_err = 0.0
      for k in 0..<n_links {
        if statuses[k] == Closed || aug_slot[k] >= 0 {
          continue
        }
        let lk = links[k]
        if lk.kind == ValveLink &&
          lk.valve_type == Some(FCV) &&
          statuses[k] == Active {
          continue
        }
        let hl_actual = heads[lk.u] - heads[lk.v]
        let hl_model = match lk.kind {
          PipeLink =>
            eval_pipe_headloss(
              flows[k],
              lk.length_ft,
              lk.diam_ft,
              lk.roughness,
              lk.minor_loss,
              opts.headloss,
              units,
              opts.viscosity,
            ).headloss_ft
          PumpLink =>
            match lk.pump_curve {
              Some(pc) =>
                eval_pump_headloss(flows[k], pc, lk.pump_speed, sp_grav).headloss_ft
              None => 0.0
            }
          ValveLink =>
            match lk.valve_type {
              Some(PBV) =>
                if statuses[k] == Active {
                  lk.valve_setting_internal
                } else {
                  eval_minor_loss_valve(flows[k], lk.diam_ft, lk.minor_loss).headloss_ft
                }
              Some(TCV) => {
                let k_loss = if statuses[k] == Active {
                  lk.valve_setting_internal
                } else {
                  lk.minor_loss
                }
                eval_minor_loss_valve(flows[k], lk.diam_ft, k_loss).headloss_ft
              }
              Some(GPV) =>
                match lk.gpv_curve {
                  Some(pts) => eval_gpv_headloss(flows[k], pts).headloss_ft
                  None => 0.0
                }
              _ =>
                eval_minor_loss_valve(flows[k], lk.diam_ft, lk.minor_loss).headloss_ft
            }
        }
        let err = (hl_actual - hl_model).abs()
        if err > max_hl_err {
          max_hl_err = err
        }
      }
      // Also confirm nodal continuity residual (especially under Wagner PDA) in O(N + M)
      let mut max_pda_mass_err = 0.0
      if is_pda {
        let pda_net_in = Array::make(n_tot, 0.0)
        for k in 0..<n_links {
          pda_net_in[links[k].v] += flows[k]
          pda_net_in[links[k].u] -= flows[k]
        }
        for i in 0..<nj {
          let p_head = heads[i] - nodes[i].elev_ft
          let (d_act, _) = eval_pda_demand(
            nodes[i].demand_cfs,
            p_head,
            pmin_ft,
            preq_ft,
            opts.pressure_exponent,
          )
          let qe = if nodes[i].emitter_internal > 0.0 && p_head > 0.0 {
            nodes[i].emitter_internal * @math.pow(p_head, opts.emitter_exponent)
          } else {
            0.0
          }
          let merr = (pda_net_in[i] - (d_act + qe)).abs()
          if merr > max_pda_mass_err {
            max_pda_mass_err = merr
          }
        }
      }
      if max_hl_err <= 1.0e-4 && max_pda_mass_err <= 1.0e-6 {
        converged = true
        break
      }
    }
  }

  if !converged {
    return Err(ConvergenceFailure(iters_done, rel_flow_change))
  }

  // Build user-unit NodeResults and LinkResults (O(N + M) net-inflow accumulation)
  let pmin_out_ft = pressure_to_head_ft(opts.minimum_pressure, units, sp_grav)
  let preq_out_ft = pressure_to_head_ft(opts.required_pressure, units, sp_grav)
  let node_net_in = Array::make(n_tot, 0.0)
  for k in 0..<n_links {
    node_net_in[links[k].v] += flows[k]
    node_net_in[links[k].u] -= flows[k]
  }
  let node_results : Array[NodeResult] = []
  for i in 0..<n_tot {
    let nd = nodes[i]
    let p_head_ft = heads[i] - nd.elev_ft
    let emitter_cfs = if nd.kind == JunctionNode &&
      nd.emitter_internal > 0.0 &&
      p_head_ft > 0.0 {
      nd.emitter_internal * @math.pow(p_head_ft, opts.emitter_exponent)
    } else {
      0.0
    }
    let (eff_demand_cfs, req_demand_cfs) = if nd.kind == JunctionNode {
      if opts.demand_model == PDA && nd.demand_cfs > 0.0 {
        let (d_act, _) = eval_pda_demand(
          nd.demand_cfs,
          p_head_ft,
          pmin_out_ft,
          preq_out_ft,
          opts.pressure_exponent,
        )
        (d_act, nd.demand_cfs)
      } else {
        (nd.demand_cfs, nd.demand_cfs)
      }
    } else {
      // For reservoirs and tanks, net demand = inflow - outflow (negative means net supply into system)
      let net_in = node_net_in[i]
      (net_in, net_in)
    }
    let dem_u = cfs_to_flow(eff_demand_cfs, units)
    let req_u = cfs_to_flow(req_demand_cfs, units)
    let deficit_u = if nd.kind == JunctionNode {
      (req_u - dem_u).max(0.0)
    } else {
      0.0
    }
    node_results.push({
      id: nd.id,
      kind: nd.kind,
      elevation: ft_to_length(nd.elev_ft, units),
      demand: dem_u,
      demand_requested: req_u,
      demand_deficit: deficit_u,
      emitter_flow: cfs_to_flow(emitter_cfs, units),
      head: ft_to_length(heads[i], units),
      pressure: head_ft_to_pressure(p_head_ft, units, sp_grav),
    })
  }

  let link_results : Array[LinkResult] = []
  for k in 0..<n_links {
    let lk = links[k]
    let q_cfs = flows[k]
    let area = 0.25 * @math.PI * lk.diam_ft * lk.diam_ft
    let vel_fts = if lk.kind == PumpLink { 0.0 } else { q_cfs.abs() / area }
    let hl_ft = heads[lk.u] - heads[lk.v]
    let f_factor = if lk.kind == PipeLink && statuses[k] != Closed {
      eval_pipe_headloss(
        q_cfs,
        lk.length_ft,
        lk.diam_ft,
        lk.roughness,
        lk.minor_loss,
        opts.headloss,
        units,
        opts.viscosity,
      ).friction_factor
    } else {
      0.0
    }
    let unit_hl = if lk.kind == PipeLink && lk.length_ft > 0.0 {
      hl_ft.abs() / lk.length_ft * 1000.0
    } else {
      0.0
    }
    let pw_kw = if lk.kind == PumpLink && statuses[k] != Closed {
      let eff = eval_pump_efficiency(
        q_cfs,
        lk.pump_speed,
        lk.pump_efficiency,
        lk.pump_eff_curve_id,
        self.curves,
        units,
      )
      hydraulic_power_kw(q_cfs, -hl_ft, sp_grav, eff)
    } else {
      0.0
    }
    link_results.push({
      id: lk.id,
      kind: lk.kind,
      node1: nodes[lk.u].id,
      node2: nodes[lk.v].id,
      flow: cfs_to_flow(q_cfs, units),
      velocity: ft_to_length(vel_fts, units),
      unit_headloss: unit_hl,
      headloss: ft_to_length(hl_ft, units),
      friction_factor: f_factor,
      status: statuses[k],
      power_kw: pw_kw,
    })
  }

  // Independent post-solve conservation audit certificate
  let audit = compute_audit_certificate(self, node_results, link_results, ov)

  Ok({
    time_sec: ov.time_sec,
    converged,
    iterations: iters_done,
    relative_flow_change: rel_flow_change,
    units,
    headloss_formula: opts.headloss,
    nodes: node_results,
    links: link_results,
    audit,
  })
}
