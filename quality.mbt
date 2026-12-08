///|
/// A water parcel segment inside a pipe or plug-flow storage tank for Lagrangian transport.
priv struct Parcel {
  mut vol_ft3 : Double
  mut quality : Double
}

///|
/// Internal runtime water quality state for each storage tank supporting all four
/// EPANET 2.2 `[MIXING]` models (`MIXED`, `2COMP`, `FIFO`, `LIFO`).
priv enum TankMixState {
  StateMixed(Double) // current volume ft^3 (quality stored in node_q[i])
  StateTwoComp(Double, Double, Double, Double, Double) // (v1_max, v1, c1, v2, c2)
  StateFifo(Array[Parcel]) // front = oldest (exits first), back = newest (enters last)
  StateLifo(Array[Parcel]) // index 0 = oldest, back = newest (enters & exits at top)
}

///|
/// Liters per cubic foot for `[SOURCES] MASS` (mg/min -> mg/L) conversion.
const LITERS_PER_FT3 : Double = 28.316846592

///|
/// Reference molecular diffusivity of chlorine in water at 20 C (`ft^2/s`, EPANET 2.2 `DIFFUS`).
const CHLORINE_DIFFUSIVITY_FT2S : Double = 1.3e-8

///|
/// Compute EPANET 2.2 boundary-layer pipe wall mass-transfer coefficient `kf` (ft/day)
/// from flow `|Q|` (CFS), pipe diameter `d_ft` (ft), pipe length `l_ft` (ft),
/// relative kinematic viscosity `rel_visc`, and relative molecular diffusivity `rel_diff`.
/// Follows Rossman (2020) EPANET 2.2 User Manual Eq. 3.21–3.24 (Notter-Sleicher turbulent
/// Sherwood correlation for `Re >= 2300`, Edwards laminar correlation for `1 <= Re < 2300`,
/// and stagnant limit `Sh = 2.0` for `Re < 1`). Returns `0.0` when `rel_diff <= 0.0`.
pub fn pipe_wall_mass_transfer_kf_ft_day(
  abs_q_cfs : Double,
  d_ft : Double,
  l_ft : Double,
  rel_visc : Double,
  rel_diff : Double,
) -> Double {
  if rel_diff <= 0.0 || d_ft <= 1.0e-9 {
    return 0.0
  }
  let d_mol = rel_diff * CHLORINE_DIFFUSIVITY_FT2S
  let nu = WATER_VISCOSITY_FT2S * rel_visc.max(1.0e-6)
  let sc = nu / d_mol
  let area = 0.25 * @math.PI * d_ft * d_ft
  let vel = abs_q_cfs / area
  let re = vel * d_ft / nu
  let sh = if re < 1.0 {
    2.0
  } else if re >= 2300.0 {
    0.0149 * @math.pow(re, 0.88) * @math.pow(sc, 1.0 / 3.0)
  } else {
    let y = d_ft / l_ft.max(1.0e-6) * re * sc
    3.65 + 0.0668 * y / (1.0 + 0.04 * @math.pow(y, 2.0 / 3.0))
  }
  sh * (d_mol / d_ft) * 86400.0
}

///|
/// Compute instantaneous chemical reaction rate `dC/dt` (concentration / day) following
/// EPANET 2.2 bulk & wall reaction kinetics (arbitrary bulk order, 0th/1st wall order,
/// mass-transfer limitation `kf_eff_day = 4 * kf / D`, and optional limiting potential `c_lim`).
fn reaction_rate_per_day(
  c : Double,
  kb : Double,
  order_b : Double,
  kw_eff : Double,
  order_w : Double,
  kf_eff : Double,
  c_lim : Double,
) -> Double {
  let c_pos = c.max(0.0)
  // Bulk reaction rate
  let mut rb = 0.0
  if kb != 0.0 {
    if c_lim > 0.0 {
      if kb > 0.0 {
        // Growth toward limiting potential c_lim
        if c_pos < c_lim {
          rb = if (order_b - 1.0).abs() < 1.0e-12 {
            kb * (c_lim - c_pos)
          } else {
            kb * (c_lim - c_pos) * @math.pow(c_pos.max(1.0e-12), order_b - 1.0)
          }
        }
      } else if c_pos > c_lim {
        // Decay down toward limiting potential c_lim
        rb = if (order_b - 1.0).abs() < 1.0e-12 {
          kb * (c_pos - c_lim)
        } else {
          kb * (c_pos - c_lim) * @math.pow(c_pos.max(1.0e-12), order_b - 1.0)
        }
      }
    } else if order_b == 0.0 {
      rb = if kb < 0.0 && c_pos <= 0.0 { 0.0 } else { kb }
    } else if (order_b - 1.0).abs() < 1.0e-12 {
      rb = kb * c_pos
    } else {
      rb = kb * @math.pow(c_pos, order_b)
    }
  }
  // Wall reaction rate (pipes only; for 1st-order kw_eff already incorporates kf series resistance;
  // for 0th-order with kf_eff > 0, consumption magnitude is capped by boundary-layer flux kf_eff * C)
  let mut rw = 0.0
  if kw_eff != 0.0 {
    if order_w == 0.0 {
      if kw_eff < 0.0 {
        if c_pos <= 0.0 {
          rw = 0.0
        } else if kf_eff > 0.0 {
          rw = -kw_eff.abs().min(kf_eff * c_pos)
        } else {
          rw = kw_eff
        }
      } else {
        rw = kw_eff
      }
    } else {
      rw = kw_eff * c_pos
    }
  }
  rb + rw
}

///|
/// Advance a parcel or tank concentration over `dt_day` using exact analytical exponential
/// for standard first-order unlimited kinetics, or 4-substep RK4 for general order / limiting potential.
fn advance_chemical(
  c0 : Double,
  dt_day : Double,
  kb : Double,
  order_b : Double,
  kw_eff : Double,
  order_w : Double,
  kf_eff : Double,
  c_lim : Double,
) -> Double {
  if kb == 0.0 && kw_eff == 0.0 {
    return c0
  }
  // Exact analytical solution for standard 1st-order unlimited reaction
  if (order_b - 1.0).abs() < 1.0e-12 &&
    c_lim <= 0.0 &&
    (kw_eff == 0.0 || (order_w - 1.0).abs() < 1.0e-12) {
    return (c0 * @math.exp((kb + kw_eff) * dt_day)).max(0.0)
  }
  // Exact analytical solution for 1st-order bulk with limiting potential and no wall reaction
  if (order_b - 1.0).abs() < 1.0e-12 && c_lim > 0.0 && kw_eff == 0.0 {
    if kb > 0.0 && c0 < c_lim {
      return (c_lim - (c_lim - c0) * @math.exp(-kb * dt_day)).min(c_lim)
    } else if kb < 0.0 && c0 > c_lim {
      return (c_lim + (c0 - c_lim) * @math.exp(kb * dt_day)).max(c_lim)
    } else {
      return c0
    }
  }
  // General nonlinear/zero-order integration via 4-substep RK4
  let n_sub = 4
  let h = dt_day / n_sub.to_double()
  let mut c = c0.max(0.0)
  for _ in 0..<n_sub {
    let k1 = reaction_rate_per_day(
      c, kb, order_b, kw_eff, order_w, kf_eff, c_lim,
    )
    let k2 = reaction_rate_per_day(
      (c + 0.5 * h * k1).max(0.0),
      kb,
      order_b,
      kw_eff,
      order_w,
      kf_eff,
      c_lim,
    )
    let k3 = reaction_rate_per_day(
      (c + 0.5 * h * k2).max(0.0),
      kb,
      order_b,
      kw_eff,
      order_w,
      kf_eff,
      c_lim,
    )
    let k4 = reaction_rate_per_day(
      (c + h * k3).max(0.0),
      kb,
      order_b,
      kw_eff,
      order_w,
      kf_eff,
      c_lim,
    )
    c = (c + h / 6.0 * (k1 + 2.0 * k2 + 2.0 * k3 + k4)).max(0.0)
    if c_lim > 0.0 {
      if kb > 0.0 && c0 <= c_lim && c > c_lim {
        c = c_lim
      } else if kb < 0.0 && c0 >= c_lim && c < c_lim {
        c = c_lim
      }
    }
  }
  c
}

///|
/// Peek the volume-weighted average quality of `v_req` withdrawn from the front of `segs` (FIFO).
fn peek_front_quality(segs : Array[Parcel], v_req : Double) -> Double {
  if segs.length() == 0 {
    return 0.0
  }
  if v_req <= 1.0e-12 {
    return segs[0].quality
  }
  let mut rem = v_req
  let mut mass = 0.0
  let mut got = 0.0
  for p in segs {
    if rem <= 1.0e-12 {
      break
    }
    let take = p.vol_ft3.min(rem)
    mass += take * p.quality
    got += take
    rem -= take
  }
  if got > 1.0e-12 {
    mass / got
  } else {
    segs[0].quality
  }
}

///|
/// Peek the volume-weighted average quality of `v_req` withdrawn from the back/top of `segs` (LIFO).
fn peek_back_quality(segs : Array[Parcel], v_req : Double) -> Double {
  let n = segs.length()
  if n == 0 {
    return 0.0
  }
  if v_req <= 1.0e-12 {
    return segs[n - 1].quality
  }
  let mut rem = v_req
  let mut mass = 0.0
  let mut got = 0.0
  let mut idx = n - 1
  while idx >= 0 && rem > 1.0e-12 {
    let p = segs[idx]
    let take = p.vol_ft3.min(rem)
    mass += take * p.quality
    got += take
    rem -= take
    idx -= 1
  }
  if got > 1.0e-12 {
    mass / got
  } else {
    segs[n - 1].quality
  }
}

///|
/// Pop up to `v_pop` from the front of `segs`, preserving at least a tiny residual parcel if emptied.
fn pop_front_parcels(
  segs : Array[Parcel],
  v_pop : Double,
  min_keep : Double,
) -> Array[Parcel] {
  if segs.length() == 0 || v_pop <= 1.0e-12 {
    return segs
  }
  let mut tot = 0.0
  for p in segs {
    tot += p.vol_ft3
  }
  let max_pop = (tot - min_keep).max(0.0)
  let mut rem = v_pop.min(max_pop)
  let mut idx = 0
  while rem > 1.0e-12 && idx < segs.length() {
    if segs[idx].vol_ft3 <= rem + 1.0e-12 {
      rem -= segs[idx].vol_ft3
      segs[idx].vol_ft3 = 0.0
      idx += 1
    } else {
      segs[idx].vol_ft3 -= rem
      rem = 0.0
    }
  }
  let kept : Array[Parcel] = []
  for i in idx..<segs.length() {
    if segs[i].vol_ft3 > 1.0e-12 {
      kept.push(segs[i])
    }
  }
  if kept.length() == 0 {
    kept.push({
      vol_ft3: min_keep.max(1.0e-6),
      quality: segs[segs.length() - 1].quality,
    })
  }
  kept
}

///|
/// Pop up to `v_pop` from the back/top of `segs`, preserving at least `min_keep`.
fn pop_back_parcels(
  segs : Array[Parcel],
  v_pop : Double,
  min_keep : Double,
) -> Array[Parcel] {
  if segs.length() == 0 || v_pop <= 1.0e-12 {
    return segs
  }
  let mut tot = 0.0
  for p in segs {
    tot += p.vol_ft3
  }
  let max_pop = (tot - min_keep).max(0.0)
  let mut rem = v_pop.min(max_pop)
  let mut last = segs.length() - 1
  while rem > 1.0e-12 && last >= 0 {
    if segs[last].vol_ft3 <= rem + 1.0e-12 {
      rem -= segs[last].vol_ft3
      segs[last].vol_ft3 = 0.0
      last -= 1
    } else {
      segs[last].vol_ft3 -= rem
      rem = 0.0
    }
  }
  let kept : Array[Parcel] = []
  for i in 0..<=last {
    if segs[i].vol_ft3 > 1.0e-12 {
      kept.push(segs[i])
    }
  }
  if kept.length() == 0 {
    kept.push({ vol_ft3: min_keep.max(1.0e-6), quality: segs[0].quality, })
  }
  kept
}

///|
/// Push a new parcel onto the back of `segs`, coalescing when quality matches within `merge_tol`.
fn push_parcel_coalesced(
  segs : Array[Parcel],
  vol : Double,
  quality : Double,
  merge_tol : Double,
) -> Unit {
  if vol <= 1.0e-12 {
    return
  }
  let n = segs.length()
  if n > 0 && (segs[n - 1].quality - quality).abs() < merge_tol {
    segs[n - 1].vol_ft3 += vol
  } else {
    segs.push({ vol_ft3: vol, quality, })
  }
}

///|
/// Run Lagrangian water quality simulation (`Age`, `Chemical`, or `Trace(node)`)
/// driven by an already-solved `EpsResult` hydraulic trajectory.
/// Supports all four EPANET 2.2 tank mixing models (`MIXED`, `2COMP`, `FIFO`, `LIFO`),
/// all four `[SOURCES]` injection modes (`CONCEN`, `MASS`, `FLOWPACED`, `SETPOINT`),
/// and full `[REACTIONS]` bulk/wall/tank orders and limiting potentials.
pub fn Network::solve_water_quality(
  self : Network,
  eps : EpsResult,
  mode_override? : QualityMode,
) -> Result[QualityResult, EpanetError] {
  let mode = match mode_override {
    Some(m) => m
    None => self.options.quality_mode
  }
  if mode == None {
    return Err(
      ValidationError(
        "NO_QUALITY_MODE", "water quality mode is None; specify Age, Chemical, or Trace",
      ),
    )
  }
  if eps.snapshots.length() == 0 {
    return Err(
      ValidationError("EMPTY_EPS", "EPS result contains no hydraulic snapshots"),
    )
  }

  let opts = self.options
  let units = opts.units
  let qdt_sec = if opts.quality_timestep_sec > 0 {
    opts.quality_timestep_sec
  } else {
    300
  }

  // Index nodes & classify kinds
  let node_ids : Array[String] = []
  let node_kind : Array[NodeKind] = []
  let node_idx : Map[String, Int32] = Map([])
  let node_q : Array[Double] = []
  let res_base_q : Map[Int32, Double] = Map([])
  let tank_state : Map[Int32, TankMixState] = Map([])
  let tank_min_vol_ft3 : Map[Int32, Double] = Map([])
  let tank_max_vol_ft3 : Map[Int32, Double] = Map([])
  let tank_overflow : Map[Int32, Bool] = Map([])
  let tank_kb : Map[Int32, Double] = Map([])

  for j in self.junctions {
    let i = node_ids.length()
    node_idx[j.id] = i
    node_ids.push(j.id)
    node_kind.push(JunctionNode)
    let init_v = match mode {
      Age => 0.0
      Chemical(_) => j.initial_quality
      Trace(src) => if j.id == src { 100.0 } else { 0.0 }
      None => 0.0
    }
    node_q.push(init_v)
  }
  for r in self.reservoirs {
    let i = node_ids.length()
    node_idx[r.id] = i
    node_ids.push(r.id)
    node_kind.push(ReservoirNode)
    let init_v = match mode {
      Age => 0.0
      Chemical(_) => r.initial_quality
      Trace(src) => if r.id == src { 100.0 } else { 0.0 }
      None => 0.0
    }
    node_q.push(init_v)
    res_base_q[i] = init_v
  }
  for t in self.tanks {
    let i = node_ids.length()
    node_idx[t.id] = i
    node_ids.push(t.id)
    node_kind.push(TankNode)
    let init_v = match mode {
      Age => 0.0
      Chemical(_) => t.initial_quality
      Trace(src) => if t.id == src { 100.0 } else { 0.0 }
      None => 0.0
    }
    node_q.push(init_v)
    let v_init = tank_level_to_vol_ft3(
      t,
      length_to_ft(t.init_level, units),
      self.curves,
      units,
    ).max(1.0e-3)
    let v_min = tank_level_to_vol_ft3(
      t,
      length_to_ft(t.min_level, units),
      self.curves,
      units,
    ).max(1.0e-3)
    let v_max = tank_level_to_vol_ft3(
      t,
      length_to_ft(t.max_level, units),
      self.curves,
      units,
    ).max(v_init)
    tank_min_vol_ft3[i] = v_min
    tank_max_vol_ft3[i] = v_max
    tank_overflow[i] = t.can_overflow
    tank_kb[i] = match t.bulk_coeff {
      Some(kb) => kb
      None => opts.global_bulk_coeff
    }
    let st = match t.mixing_model {
      Mixed => StateMixed(v_init)
      TwoComp(frac) => {
        let f_clamped = frac.max(1.0e-4).min(1.0)
        let v1_max = (f_clamped * v_max).max(1.0e-3)
        let v1 = v_init.min(v1_max)
        let v2 = (v_init - v1).max(0.0)
        StateTwoComp(v1_max, v1, init_v, v2, init_v)
      }
      Fifo => StateFifo([{ vol_ft3: v_init, quality: init_v, }])
      Lifo => StateLifo([{ vol_ft3: v_init, quality: init_v, }])
    }
    tank_state[i] = st
  }
  let n_nodes = node_ids.length()

  // Index [SOURCES] by node index
  let source_by_node : Map[Int32, QualitySource] = Map([])
  for src in self.sources {
    match node_idx.get(src.node_id) {
      Some(ni) => source_by_node[ni] = src
      None => ()
    }
  }

  // Use complete event-driven hydraulic trajectory (from t=0 across all mid-step events)
  // while emitting quality snapshots strictly on the reporting timestamps of `eps.snapshots`.
  let traj = if eps.hydraulic_steps.length() > 0 {
    eps.hydraulic_steps
  } else {
    eps.snapshots
  }
  let rep_times : Array[Int32] = []
  for rs in eps.snapshots {
    rep_times.push(rs.time_sec)
  }
  let merge_tol = (opts.quality_tolerance * 0.01).max(1.0e-6)

  // Compile link metadata matching snapshot link order (pipes, pumps, valves)
  let n_pipes = self.pipes.length()
  let n_links = traj[0].links.length()
  let pipe_vol_ft3 = Array::make(n_links, 0.0)
  let pipe_len_ft = Array::make(n_links, 0.0)
  let pipe_diam_ft = Array::make(n_links, 0.0)
  let pipe_kb = Array::make(n_links, 0.0)
  let pipe_kw_ft_day = Array::make(n_links, 0.0)
  let segments : Array[Array[Parcel]] = []
  let seg_flow_dir = Array::make(n_links, 1) // +1: node1->node2, -1: node2->node1

  for k in 0..<n_links {
    let lr = traj[0].links[k]
    let u = node_idx[lr.node1]
    let v = node_idx[lr.node2]
    if k < n_pipes {
      let p = self.pipes[k]
      let l_ft = length_to_ft(p.length, units)
      let d_ft = diameter_to_ft(p.diameter, units)
      let vol = 0.25 * @math.PI * d_ft * d_ft * l_ft
      pipe_vol_ft3[k] = vol
      pipe_len_ft[k] = l_ft
      pipe_diam_ft[k] = d_ft
      let kb = match p.bulk_coeff {
        Some(c) => c
        None => opts.global_bulk_coeff
      }
      let kw_user = match p.wall_coeff {
        Some(c) => c
        None =>
          if opts.global_wall_coeff != 0.0 {
            opts.global_wall_coeff
          } else if opts.roughness_correlation != 0.0 {
            match opts.headloss {
              HazenWilliams => opts.roughness_correlation / p.roughness
              ChezyManning => opts.roughness_correlation * p.roughness
              DarcyWeisbach => {
                let e_ft = dw_roughness_to_ft(p.roughness, units).max(1.0e-12)
                opts.roughness_correlation /
                @math.ln(d_ft / e_ft).abs().max(1.0e-6)
              }
            }
          } else {
            0.0
          }
      }
      pipe_kb[k] = kb
      // Per EPANET 2.2:
      //   1st-order wall: kw_user in ft/day (US) or m/day (SI) -> length_to_ft(kw_user, units)
      //   0th-order wall: kw_user in mass/ft^2/day (US) or mass/m^2/day (SI);
      //                   volumetric rate is (4/D_ft) * kw_per_ft2_day / LITERS_PER_FT3.
      pipe_kw_ft_day[k] = if opts.wall_reaction_order == 0.0 {
        let kw_per_ft2_day = if units.is_si() {
          kw_user / (FT_PER_METER * FT_PER_METER)
        } else {
          kw_user
        }
        kw_per_ft2_day / LITERS_PER_FT3
      } else {
        length_to_ft(kw_user, units)
      }
      let init_seg_q = 0.5 * (node_q[u] + node_q[v])
      segments.push([{ vol_ft3: vol, quality: init_seg_q, }])
      seg_flow_dir[k] = if lr.flow < 0.0 { -1 } else { 1 }
    } else {
      segments.push([])
    }
  }

  // Note: at t=0, EPANET 2.2 reports initial [QUALITY] before [SOURCES] inject during t >= 0 transport.
  // Per EPANET 2.2, [SOURCES] without an explicit pattern ALWAYS use multiplier 1.0
  // (never inheriting [OPTIONS] default demand pattern).
  let source_pat_mult = fn(pat_id : String?, t_s : Int32) -> Double {
    match pat_id {
      Some(pid) => self.pattern_multiplier_at(Some(pid), t_s)
      None => 1.0
    }
  }

  let snapshots_out : Array[QualitySnapshot] = []
  let mut min_val = 1.0e30
  let mut max_val = -1.0e30

  let record_snapshot = fn(t_sec : Int32) {
    let nvals : Array[(String, Double)] = []
    for i in 0..<n_nodes {
      let v = node_q[i]
      nvals.push((node_ids[i], v))
      if v < min_val {
        min_val = v
      }
      if v > max_val {
        max_val = v
      }
    }
    let lvals : Array[(String, Double)] = []
    for k in 0..<n_links {
      let lr = traj[0].links[k]
      if k < n_pipes {
        let segs = segments[k]
        let mut num = 0.0
        let mut den = 0.0
        for s in segs {
          num += s.vol_ft3 * s.quality
          den += s.vol_ft3
        }
        let avg = if den > 1.0e-12 { num / den } else { 0.0 }
        lvals.push((lr.id, avg))
      } else {
        let u = node_idx[lr.node1]
        lvals.push((lr.id, node_q[u]))
      }
    }
    snapshots_out.push({
      time_sec: t_sec,
      node_values: nvals,
      link_avg_values: lvals,
    })
  }

  // Record initial snapshot if t=0 is on the reporting schedule
  let mut rep_idx = 0
  if rep_idx < rep_times.length() && traj[0].time_sec == rep_times[rep_idx] {
    record_snapshot(traj[0].time_sec)
    rep_idx += 1
  }

  // Step through every hydraulic interval [traj[s].time_sec, traj[s+1].time_sec]
  for s in 0..<(traj.length() - 1) {
    let cur_snap = traj[s]
    let next_snap = traj[s + 1]
    let t_start = cur_snap.time_sec
    let t_end = next_snap.time_sec
    // Index snapshot nodal demands for [SOURCES] negative-demand inflow & MASS dilution
    let node_dem_cfs = Array::make(n_nodes, 0.0)
    for nd in cur_snap.nodes {
      match node_idx.get(nd.id) {
        Some(ni) => node_dem_cfs[ni] = flow_to_cfs(nd.demand, units)
        None => ()
      }
    }
    // Precompute flow-dependent EPANET 2.2 Sherwood mass-transfer wall kinetics for this hydraulic interval
    let pipe_kw_eff = Array::make(n_pipes, 0.0)
    let pipe_kf_eff = Array::make(n_pipes, 0.0)
    for k in 0..<n_pipes {
      let kw_fd = pipe_kw_ft_day[k]
      if kw_fd != 0.0 {
        let d_ft = pipe_diam_ft[k]
        let lr = cur_snap.links[k]
        let abs_q_cfs = if lr.status == Closed {
          0.0
        } else {
          flow_to_cfs(lr.flow, units).abs()
        }
        let kf_fd = pipe_wall_mass_transfer_kf_ft_day(
          abs_q_cfs,
          d_ft,
          pipe_len_ft[k],
          opts.viscosity,
          opts.diffusivity,
        )
        if kf_fd > 0.0 {
          if (opts.wall_reaction_order - 1.0).abs() < 1.0e-12 {
            // 1st-order wall reaction with series boundary-layer resistance: kw_eff = (4/D) * kw*kf / (|kw| + kf)
            let k_series = kw_fd * kf_fd / (kw_fd.abs() + kf_fd)
            pipe_kw_eff[k] = 4.0 * k_series / d_ft
          } else {
            pipe_kw_eff[k] = 4.0 * kw_fd / d_ft
            pipe_kf_eff[k] = 4.0 * kf_fd / d_ft
          }
        } else {
          // diffusivity == 0 disables film mass-transfer resistance
          pipe_kw_eff[k] = 4.0 * kw_fd / d_ft
        }
      }
    }

    let mut t = t_start
    while t < t_end {
      let mut next_t = if t + qdt_sec > t_end { t_end } else { t + qdt_sec }
      if rep_idx < rep_times.length() &&
        rep_times[rep_idx] > t &&
        rep_times[rep_idx] < next_t {
        next_t = rep_times[rep_idx]
      }
      let sub_dt = next_t - t
      let dt_s = sub_dt.to_double()
      let dt_hr = dt_s / 3600.0
      let dt_day = dt_s / 86400.0

      // 0. Update time-varying reservoir [SOURCES] at start of substep
      match mode {
        Chemical(_) =>
          for i in 0..<n_nodes {
            if node_kind[i] == ReservoirNode {
              match source_by_node.get(i) {
                Some(src) => {
                  let mult = source_pat_mult(src.pattern_id, t)
                  let sval = src.strength * mult
                  match src.source_type {
                    Concen => node_q[i] = sval
                    FlowPaced => node_q[i] = res_base_q[i] + sval
                    Setpoint => node_q[i] = res_base_q[i].max(sval)
                    Mass => {
                      let q_out_cfs = (-node_dem_cfs[i]).max(0.0)
                      if q_out_cfs > 1.0e-9 {
                        node_q[i] = (sval / (q_out_cfs * LITERS_PER_FT3 * 60.0)).max(
                          0.0,
                        )
                      }
                    }
                  }
                }
                None => ()
              }
            }
          }
        _ => ()
      }

      // 1. Reaction / aging inside all pipe parcels and all storage tanks (all 4 mixing models)
      for k in 0..<n_pipes {
        let segs = segments[k]
        match mode {
          Age =>
            for p in segs {
              p.quality += dt_hr
            }
          Chemical(_) =>
            for p in segs {
              p.quality = advance_chemical(
                p.quality,
                dt_day,
                pipe_kb[k],
                opts.bulk_reaction_order,
                pipe_kw_eff[k],
                opts.wall_reaction_order,
                pipe_kf_eff[k],
                opts.limiting_potential,
              )
            }
          Trace(_) | None => ()
        }
      }
      for i in 0..<n_nodes {
        if node_kind[i] == TankNode {
          let tkb = tank_kb[i]
          let tord = opts.tank_reaction_order
          match tank_state[i] {
            StateMixed(_) =>
              match mode {
                Age => node_q[i] += dt_hr
                Chemical(_) =>
                  node_q[i] = advance_chemical(
                    node_q[i],
                    dt_day,
                    tkb,
                    tord,
                    0.0,
                    1.0,
                    0.0,
                    opts.limiting_potential,
                  )
                Trace(_) | None => ()
              }
            StateTwoComp(v1_max, v1, c1, v2, c2) => {
              let (nc1, nc2) = match mode {
                Age => (c1 + dt_hr, c2 + dt_hr)
                Chemical(_) =>
                  (
                    advance_chemical(
                      c1,
                      dt_day,
                      tkb,
                      tord,
                      0.0,
                      1.0,
                      0.0,
                      opts.limiting_potential,
                    ),
                    advance_chemical(
                      c2,
                      dt_day,
                      tkb,
                      tord,
                      0.0,
                      1.0,
                      0.0,
                      opts.limiting_potential,
                    ),
                  )
                Trace(_) | None => (c1, c2)
              }
              tank_state[i] = StateTwoComp(v1_max, v1, nc1, v2, nc2)
              node_q[i] = nc1
            }
            StateFifo(segs) | StateLifo(segs) =>
              match mode {
                Age =>
                  for p in segs {
                    p.quality += dt_hr
                  }
                Chemical(_) =>
                  for p in segs {
                    p.quality = advance_chemical(
                      p.quality,
                      dt_day,
                      tkb,
                      tord,
                      0.0,
                      1.0,
                      0.0,
                      opts.limiting_potential,
                    )
                  }
                Trace(_) | None => ()
              }
          }
        }
      }

      // Pre-compute total outgoing volume per node & exact outflow quality for every tank
      // (essential so FIFO/LIFO/2COMP send exact popped parcel quality to outgoing links)
      let planned_out_vol = Array::make(n_nodes, 0.0)
      for k in 0..<n_links {
        let lr = cur_snap.links[k]
        if lr.status == Closed {
          continue
        }
        let q_cfs = flow_to_cfs(lr.flow, units)
        if q_cfs.abs() < 1.0e-7 {
          continue
        }
        let u = node_idx[lr.node1]
        let v = node_idx[lr.node2]
        let up = if q_cfs >= 0.0 { u } else { v }
        planned_out_vol[up] += q_cfs.abs() * dt_s
      }
      let tank_out_q = Array::make(n_nodes, 0.0)
      for i in 0..<n_nodes {
        if node_kind[i] == TankNode {
          let v_out = planned_out_vol[i]
          tank_out_q[i] = match tank_state[i] {
            StateMixed(_) => node_q[i]
            StateTwoComp(_, v1, c1, _, c2) =>
              if v_out <= v1 || v_out <= 1.0e-12 {
                c1
              } else {
                (v1 * c1 + (v_out - v1) * c2) / v_out
              }
            StateFifo(segs) => peek_front_quality(segs, v_out)
            StateLifo(segs) => peek_back_quality(segs, v_out)
          }
        } else {
          tank_out_q[i] = node_q[i]
        }
      }

      // 2. Release downstream volumes from flowing links & accumulate nodal inflow mass.
      //    First propagate zero-length links (pumps & valves) instantaneously so downstream
      //    discharge junctions feed outgoing pipes within the same substep (matching EPANET 2.2).
      let in_vol = Array::make(n_nodes, 0.0)
      let in_mass = Array::make(n_nodes, 0.0)
      let out_vol = Array::make(n_nodes, 0.0)
      let pre_q = Array::make(n_nodes, 0.0)
      for i in 0..<n_nodes {
        pre_q[i] = tank_out_q[i]
      }
      let mut pass_zl = 0
      while pass_zl < 2 {
        let zl_vol = Array::make(n_nodes, 0.0)
        let zl_mass = Array::make(n_nodes, 0.0)
        for k in n_pipes..<n_links {
          let lr = cur_snap.links[k]
          if lr.status == Closed {
            continue
          }
          let q_cfs = flow_to_cfs(lr.flow, units)
          if q_cfs.abs() < 1.0e-7 {
            continue
          }
          let u = node_idx[lr.node1]
          let v = node_idx[lr.node2]
          let (up, down) = if q_cfs >= 0.0 { (u, v) } else { (v, u) }
          let v_move = q_cfs.abs() * dt_s
          zl_vol[down] += v_move
          zl_mass[down] += v_move * pre_q[up]
        }
        for i in 0..<n_nodes {
          if node_kind[i] == JunctionNode && zl_vol[i] > 1.0e-12 {
            pre_q[i] = zl_mass[i] / zl_vol[i]
          }
        }
        pass_zl += 1
      }

      for k in 0..<n_links {
        let lr = cur_snap.links[k]
        if lr.status == Closed {
          continue
        }
        let q_cfs = flow_to_cfs(lr.flow, units)
        if q_cfs.abs() < 1.0e-7 {
          continue
        }
        let u = node_idx[lr.node1]
        let v = node_idx[lr.node2]
        let (up, down, dir) = if q_cfs >= 0.0 { (u, v, 1) } else { (v, u, -1) }
        let v_move = q_cfs.abs() * dt_s
        out_vol[up] += v_move
        let up_q = pre_q[up]

        if k < n_pipes {
          let segs = segments[k]
          if dir != seg_flow_dir[k] {
            segs.rev_in_place()
            seg_flow_dir[k] = dir
          }
          let mut rem = v_move
          let mut released_mass = 0.0
          let mut consumed_idx = 0
          while rem > 1.0e-12 && consumed_idx < segs.length() {
            let p = segs[consumed_idx]
            if p.vol_ft3 <= rem + 1.0e-12 {
              released_mass += p.vol_ft3 * p.quality
              rem -= p.vol_ft3
              p.vol_ft3 = 0.0
              consumed_idx += 1
            } else {
              released_mass += rem * p.quality
              p.vol_ft3 -= rem
              rem = 0.0
            }
          }
          if consumed_idx > 0 {
            let kept : Array[Parcel] = []
            for idx in consumed_idx..<segs.length() {
              if segs[idx].vol_ft3 > 1.0e-12 {
                kept.push(segs[idx])
              }
            }
            segments[k] = kept
          }
          if rem > 1.0e-12 {
            let frac = rem / v_move
            let direct_q = match mode {
              Age => up_q + dt_hr * frac
              Chemical(_) =>
                advance_chemical(
                  up_q,
                  dt_day * frac,
                  pipe_kb[k],
                  opts.bulk_reaction_order,
                  pipe_kw_eff[k],
                  opts.wall_reaction_order,
                  pipe_kf_eff[k],
                  opts.limiting_potential,
                )
              _ => up_q
            }
            released_mass += rem * direct_q
          }
          in_vol[down] += v_move
          in_mass[down] += released_mass
        } else {
          // Zero-length pump or valve: immediate transport from upstream to downstream
          in_vol[down] += v_move
          in_mass[down] += v_move * up_q
        }
      }

      // 3. Mix inflows at junctions & tanks (all 4 tank models) + apply [SOURCES]
      for i in 0..<n_nodes {
        match mode {
          Trace(src) =>
            if node_ids[i] == src {
              node_q[i] = 100.0
              continue
            }
          _ => ()
        }
        match node_kind[i] {
          ReservoirNode => () // already updated from base + [SOURCES]
          JunctionNode => {
            // Handle negative demand (external inflow into junction) with optional CONCEN source
            let ext_in_vol = if node_dem_cfs[i] < -1.0e-12 {
              -node_dem_cfs[i] * dt_s
            } else {
              0.0
            }
            let mut tot_in_v = in_vol[i]
            let mut tot_in_m = in_mass[i]
            if ext_in_vol > 1.0e-12 {
              let ext_q = match (mode, source_by_node.get(i)) {
                (Chemical(_), Some(src)) =>
                  if src.source_type == Concen {
                    src.strength * source_pat_mult(src.pattern_id, t)
                  } else {
                    0.0
                  }
                _ => 0.0
              }
              tot_in_v += ext_in_vol
              tot_in_m += ext_in_vol * ext_q
            }
            if tot_in_v > 1.0e-12 {
              node_q[i] = tot_in_m / tot_in_v
            } else {
              match mode {
                Age => node_q[i] += dt_hr
                Chemical(_) =>
                  node_q[i] = advance_chemical(
                    node_q[i],
                    dt_day,
                    opts.global_bulk_coeff,
                    opts.bulk_reaction_order,
                    0.0,
                    1.0,
                    0.0,
                    opts.limiting_potential,
                  )
                Trace(_) | None => ()
              }
            }
            // Apply booster sources (MASS, FLOWPACED, SETPOINT, or zero-inflow CONCEN)
            match (mode, source_by_node.get(i)) {
              (Chemical(_), Some(src)) => {
                let sval = src.strength * source_pat_mult(src.pattern_id, t)
                match src.source_type {
                  Concen =>
                    if tot_in_v <= 1.0e-12 && ext_in_vol <= 1.0e-12 {
                      node_q[i] = sval
                    }
                  FlowPaced => node_q[i] = (node_q[i] + sval).max(0.0)
                  Setpoint => node_q[i] = node_q[i].max(sval)
                  Mass => {
                    let dem_out = if node_dem_cfs[i] > 0.0 {
                      node_dem_cfs[i] * dt_s
                    } else {
                      0.0
                    }
                    let flow_vol = (out_vol[i] + dem_out).max(tot_in_v)
                    if flow_vol > 1.0e-12 {
                      let mass_added = sval * (dt_s / 60.0)
                      node_q[i] = (node_q[i] +
                      mass_added / (flow_vol * LITERS_PER_FT3)).max(0.0)
                    }
                  }
                }
              }
              _ => ()
            }
          }
          TankNode => {
            let v_min = tank_min_vol_ft3[i]
            let v_max = tank_max_vol_ft3[i]
            let ovf = tank_overflow[i]
            let c_in = if in_vol[i] > 1.0e-12 {
              in_mass[i] / in_vol[i]
            } else {
              node_q[i]
            }
            match tank_state[i] {
              StateMixed(cur_vol) => {
                let denom = cur_vol + in_vol[i]
                if denom > 1.0e-12 {
                  node_q[i] = (cur_vol * node_q[i] + in_mass[i]) / denom
                }
                let mut next_vol = (cur_vol + in_vol[i] - out_vol[i]).max(v_min)
                if ovf && next_vol > v_max {
                  next_vol = v_max
                }
                tank_state[i] = StateMixed(next_vol)
              }
              StateTwoComp(v1_max, v1_0, c1_0, v2_0, c2_0) => {
                let mut v1 = v1_0
                let mut c1 = c1_0
                let mut v2 = v2_0
                let mut c2 = c2_0
                let dv = in_vol[i] - out_vol[i]
                if dv >= 0.0 {
                  // Filling: incoming water mixes into compartment 1; overflow above v1_max enters compartment 2
                  if v1 + in_vol[i] > 1.0e-12 {
                    c1 = (v1 * c1 + in_mass[i]) / (v1 + in_vol[i])
                  }
                  let v1_after = v1 + dv
                  if v1_after > v1_max {
                    let v_xfer = v1_after - v1_max
                    if v2 + v_xfer > 1.0e-12 {
                      c2 = (v2 * c2 + v_xfer * c1) / (v2 + v_xfer)
                    }
                    v2 += v_xfer
                    v1 = v1_max
                  } else {
                    v1 = v1_after.max(0.0)
                  }
                } else {
                  // Emptying: water leaves compartment 1 and compartment 2 replenishes compartment 1
                  let net_out = -dv
                  let v_from_2 = v2.min(net_out)
                  let rem_v1 = (v1 - out_vol[i]).max(0.0)
                  let denom = rem_v1 + in_vol[i] + v_from_2
                  if denom > 1.0e-12 {
                    c1 = (rem_v1 * c1 + in_mass[i] + v_from_2 * c2) / denom
                  } else {
                    c1 = c2
                  }
                  v1 = (v1 - net_out + v_from_2).max(0.0)
                  v2 = (v2 - v_from_2).max(0.0)
                }
                if v1 + v2 < v_min {
                  v1 = (v_min - v2).max(0.0)
                }
                if ovf && v1 + v2 > v_max {
                  v2 = (v_max - v1).max(0.0)
                }
                tank_state[i] = StateTwoComp(v1_max, v1, c1, v2, c2)
                node_q[i] = c1
              }
              StateFifo(segs) => {
                // First pop outflow from front (oldest), then push inflow to back (newest)
                let kept = pop_front_parcels(segs, out_vol[i], v_min)
                if in_vol[i] > 1.0e-12 {
                  push_parcel_coalesced(kept, in_vol[i], c_in, merge_tol)
                }
                let final_segs = if ovf {
                  let mut tot = 0.0
                  for p in kept {
                    tot += p.vol_ft3
                  }
                  if tot > v_max + 1.0e-9 {
                    pop_front_parcels(kept, tot - v_max, v_min)
                  } else {
                    kept
                  }
                } else {
                  kept
                }
                tank_state[i] = StateFifo(final_segs)
                node_q[i] = final_segs[0].quality
              }
              StateLifo(segs) => {
                // First pop outflow from back/top (newest), then push inflow onto back/top
                let kept = pop_back_parcels(segs, out_vol[i], v_min)
                if in_vol[i] > 1.0e-12 {
                  push_parcel_coalesced(kept, in_vol[i], c_in, merge_tol)
                }
                let final_segs = if ovf {
                  let mut tot = 0.0
                  for p in kept {
                    tot += p.vol_ft3
                  }
                  if tot > v_max + 1.0e-9 {
                    pop_back_parcels(kept, tot - v_max, v_min)
                  } else {
                    kept
                  }
                } else {
                  kept
                }
                tank_state[i] = StateLifo(final_segs)
                node_q[i] = final_segs[final_segs.length() - 1].quality
              }
            }
            // Apply optional [SOURCES] booster on TankNode in Chemical mode
            match (mode, source_by_node.get(i)) {
              (Chemical(_), Some(src)) => {
                let sval = src.strength * source_pat_mult(src.pattern_id, t)
                let boosted = match src.source_type {
                  Concen => sval
                  FlowPaced => (node_q[i] + sval).max(0.0)
                  Setpoint => node_q[i].max(sval)
                  Mass => {
                    let v_ref = match tank_state[i] {
                      StateMixed(v) => v
                      StateTwoComp(_, v1, _, _, _) => v1.max(1.0e-3)
                      _ => out_vol[i].max(in_vol[i]).max(1.0e-3)
                    }
                    (node_q[i] + sval * (dt_s / 60.0) / (v_ref * LITERS_PER_FT3)).max(
                      0.0,
                    )
                  }
                }
                node_q[i] = boosted
                match tank_state[i] {
                  StateTwoComp(v1_max, v1, _, v2, c2) =>
                    tank_state[i] = StateTwoComp(v1_max, v1, boosted, v2, c2)
                  StateFifo(segs) => segs[0].quality = boosted
                  StateLifo(segs) => segs[segs.length() - 1].quality = boosted
                  StateMixed(_) => ()
                }
              }
              _ => ()
            }
          }
        }
      }

      // 4. Push newly entered upstream volumes into pipe segment tails
      for k in 0..<n_pipes {
        let lr = cur_snap.links[k]
        if lr.status == Closed {
          continue
        }
        let q_cfs = flow_to_cfs(lr.flow, units)
        if q_cfs.abs() < 1.0e-7 {
          continue
        }
        let u = node_idx[lr.node1]
        let v = node_idx[lr.node2]
        let up = if q_cfs >= 0.0 { u } else { v }
        let v_add = (q_cfs.abs() * dt_s).min(pipe_vol_ft3[k])
        // For tank upstream nodes, use the exact withdrawn parcel average quality for this substep;
        // for junctions/reservoirs, use the freshly mixed nodal quality.
        let q_in = if node_kind[up] == TankNode {
          tank_out_q[up]
        } else {
          node_q[up]
        }
        let segs = segments[k]
        push_parcel_coalesced(segs, v_add, q_in, merge_tol)
        let mut tot = 0.0
        for p in segs {
          tot += p.vol_ft3
        }
        if tot > 1.0e-12 &&
          (tot - pipe_vol_ft3[k]).abs() > 1.0e-9 * pipe_vol_ft3[k] {
          let scale = pipe_vol_ft3[k] / tot
          for p in segs {
            p.vol_ft3 *= scale
          }
        }
      }

      t += sub_dt
      if rep_idx < rep_times.length() && t == rep_times[rep_idx] {
        record_snapshot(t)
        rep_idx += 1
      }
    }
  }

  let finals : Array[(String, Double)] = []
  for i in 0..<n_nodes {
    finals.push((node_ids[i], node_q[i]))
  }
  if min_val > 1.0e29 {
    min_val = 0.0
  }
  if max_val < -1.0e29 {
    max_val = 0.0
  }
  Ok({
    mode,
    snapshots: snapshots_out,
    min_node_value: min_val,
    max_node_value: max_val,
    final_node_values: finals,
  })
}
