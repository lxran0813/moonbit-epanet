///|
/// A water parcel segment inside a pipe for Lagrangian advection-reaction transport.
priv struct Parcel {
  mut vol_ft3 : Double
  mut quality : Double
}

///|
/// Run Lagrangian water quality simulation (`Age`, `Chemical`, or `Trace(node)`)
/// driven by an already-solved `EpsResult` hydraulic trajectory.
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

  let units = self.options.units
  let qdt_sec = if self.options.quality_timestep_sec > 0 {
    self.options.quality_timestep_sec
  } else {
    300
  }

  // Index nodes & classify kinds
  let node_ids : Array[String] = []
  let node_kind : Array[NodeKind] = []
  let node_idx : Map[String, Int32] = Map([])
  let node_q : Array[Double] = []
  let tank_vol_ft3 : Map[Int32, Double] = Map([])
  let tank_min_vol_ft3 : Map[Int32, Double] = Map([])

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
    tank_vol_ft3[i] = tank_level_to_vol_ft3(
      t,
      length_to_ft(t.init_level, units),
      self.curves,
      units,
    )
    tank_min_vol_ft3[i] = tank_level_to_vol_ft3(
      t,
      length_to_ft(t.min_level, units),
      self.curves,
      units,
    ).max(1.0)
  }
  let n_nodes = node_ids.length()

  // Compile link metadata matching snapshot link order (pipes, pumps, valves)
  let n_pipes = self.pipes.length()
  let n_links = eps.snapshots[0].links.length()
  let pipe_vol_ft3 = Array::make(n_links, 0.0)
  let pipe_k_per_day = Array::make(n_links, 0.0)
  let segments : Array[Array[Parcel]] = []
  let seg_flow_dir = Array::make(n_links, 1) // +1: node1->node2, -1: node2->node1

  for k in 0..<n_links {
    let lr = eps.snapshots[0].links[k]
    let u = node_idx[lr.node1]
    let v = node_idx[lr.node2]
    if k < n_pipes {
      let p = self.pipes[k]
      let l_ft = length_to_ft(p.length, units)
      let d_ft = diameter_to_ft(p.diameter, units)
      let vol = 0.25 * @math.PI * d_ft * d_ft * l_ft
      pipe_vol_ft3[k] = vol
      // Effective first-order decay rate in 1/day: kb + 4*kw / D
      let kb = match p.bulk_coeff {
        Some(c) => c
        None => self.options.global_bulk_coeff
      }
      let kw_user = match p.wall_coeff {
        Some(c) => c
        None => self.options.global_wall_coeff
      }
      let kw_ft_day = length_to_ft(kw_user, units)
      pipe_k_per_day[k] = kb + 4.0 * kw_ft_day / d_ft
      let init_seg_q = 0.5 * (node_q[u] + node_q[v])
      segments.push([{ vol_ft3: vol, quality: init_seg_q, }])
      seg_flow_dir[k] = if lr.flow < 0.0 { -1 } else { 1 }
    } else {
      segments.push([])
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
      let lr = eps.snapshots[0].links[k]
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

  // Record t = 0 snapshot
  record_snapshot(eps.snapshots[0].time_sec)

  // Step through each hydraulic interval [snap[s].time_sec, snap[s+1].time_sec]
  for s in 0..<(eps.snapshots.length() - 1) {
    let cur_snap = eps.snapshots[s]
    let next_snap = eps.snapshots[s + 1]
    let t_start = cur_snap.time_sec
    let t_end = next_snap.time_sec
    let mut t = t_start
    while t < t_end {
      let sub_dt = if t + qdt_sec > t_end { t_end - t } else { qdt_sec }
      let dt_s = sub_dt.to_double()
      let dt_hr = dt_s / 3600.0
      let dt_day = dt_s / 86400.0

      // 1. Reaction / aging inside all pipe parcels and storage tanks
      for k in 0..<n_pipes {
        let segs = segments[k]
        match mode {
          Age =>
            for p in segs {
              p.quality += dt_hr
            }
          Chemical(_) => {
            let decay = @math.exp(pipe_k_per_day[k] * dt_day)
            for p in segs {
              p.quality *= decay
            }
          }
          Trace(_) | None => ()
        }
      }
      for i in 0..<n_nodes {
        if node_kind[i] == TankNode {
          match mode {
            Age => node_q[i] += dt_hr
            Chemical(_) => {
              let decay = @math.exp(self.options.global_bulk_coeff * dt_day)
              node_q[i] *= decay
            }
            Trace(_) | None => ()
          }
        }
      }

      // 2. Release downstream volumes from flowing links & accumulate nodal inflow mass
      let in_vol = Array::make(n_nodes, 0.0)
      let in_mass = Array::make(n_nodes, 0.0)
      let out_vol = Array::make(n_nodes, 0.0)

      for k in 0..<n_links {
        let lr = cur_snap.links[k]
        if lr.status == Closed {
          continue
        }
        let q_cfs = flow_to_cfs(lr.flow, units)
        if q_cfs.abs() < 1.0e-12 {
          continue
        }
        let u = node_idx[lr.node1]
        let v = node_idx[lr.node2]
        let (up, down, dir) = if q_cfs >= 0.0 { (u, v, 1) } else { (v, u, -1) }
        let v_move = q_cfs.abs() * dt_s
        out_vol[up] += v_move

        if k < n_pipes {
          let segs = segments[k]
          // If flow reversed since previous substep, reverse segment ordering
          if dir != seg_flow_dir[k] {
            segs.rev_in_place()
            seg_flow_dir[k] = dir
          }
          // Pop v_move from the front (downstream end) of segments[k]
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
          // Remove fully emptied leading parcels
          if consumed_idx > 0 {
            let kept : Array[Parcel] = []
            for idx in consumed_idx..<segs.length() {
              if segs[idx].vol_ft3 > 1.0e-12 {
                kept.push(segs[idx])
              }
            }
            segments[k] = kept
          }
          // If v_move exceeded the entire pipe volume, remainder comes straight from upstream node
          if rem > 1.0e-12 {
            let direct_q = match mode {
              Age => node_q[up] + dt_hr * (rem / v_move)
              Chemical(_) =>
                node_q[up] *
                @math.exp(pipe_k_per_day[k] * dt_day * (rem / v_move))
              _ => node_q[up]
            }
            released_mass += rem * direct_q
          }
          in_vol[down] += v_move
          in_mass[down] += released_mass
        } else {
          // Zero-length pump or valve: immediate transport from upstream to downstream
          in_vol[down] += v_move
          in_mass[down] += v_move * node_q[up]
        }
      }

      // 3. Mix inflows at junctions & tanks; keep boundary values at reservoirs / trace source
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
          ReservoirNode => () // constant boundary quality
          JunctionNode =>
            if in_vol[i] > 1.0e-12 {
              node_q[i] = in_mass[i] / in_vol[i]
            } else if mode == Age {
              node_q[i] += dt_hr
            }
          TankNode => {
            let cur_vol = tank_vol_ft3[i]
            let new_mass = cur_vol * node_q[i] + in_mass[i]
            let denom = cur_vol + in_vol[i]
            if denom > 1.0e-12 {
              node_q[i] = new_mass / denom
            }
            let next_vol = (cur_vol + in_vol[i] - out_vol[i]).max(
              tank_min_vol_ft3[i],
            )
            tank_vol_ft3[i] = next_vol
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
        if q_cfs.abs() < 1.0e-12 {
          continue
        }
        let u = node_idx[lr.node1]
        let v = node_idx[lr.node2]
        let up = if q_cfs >= 0.0 { u } else { v }
        let v_add = (q_cfs.abs() * dt_s).min(pipe_vol_ft3[k])
        let q_in = node_q[up]
        let segs = segments[k]
        // Coalesce with tail parcel if quality matches closely
        let n_seg = segs.length()
        if n_seg > 0 && (segs[n_seg - 1].quality - q_in).abs() < 1.0e-6 {
          segs[n_seg - 1].vol_ft3 += v_add
        } else {
          segs.push({ vol_ft3: v_add, quality: q_in, })
        }
        // Renormalize total parcel volume to exact pipe volume to prevent floating drift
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
    }
    record_snapshot(t_end)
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
