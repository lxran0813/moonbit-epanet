///|
/// Validate network topology, physical bounds, curve/pattern references, and
/// hydraulic connectivity to at least one fixed-head boundary (reservoir or tank).
pub fn Network::validate(self : Network) -> Result[Unit, EpanetError] {
  if self.reservoirs.length() + self.tanks.length() == 0 {
    return Err(
      ValidationError(
        "NO_HEAD_SOURCE", "network must contain at least one reservoir or tank to establish a hydraulic head reference",
      ),
    )
  }
  if self.options.specific_gravity <= 0.0 ||
    !self.options.specific_gravity.is_finite() {
    return Err(
      ValidationError(
        "INVALID_SG", "specific_gravity must be finite and positive",
      ),
    )
  }
  if self.options.viscosity <= 0.0 || !self.options.viscosity.is_finite() {
    return Err(
      ValidationError(
        "INVALID_VISCOSITY", "viscosity must be finite and positive",
      ),
    )
  }
  if self.options.accuracy <= 0.0 || !self.options.accuracy.is_finite() {
    return Err(
      ValidationError(
        "INVALID_ACCURACY", "accuracy must be finite and positive",
      ),
    )
  }
  if self.options.trials <= 0 {
    return Err(ValidationError("INVALID_TRIALS", "trials must be >= 1"))
  }
  if self.options.head_error < 0.0 || !self.options.head_error.is_finite() {
    return Err(
      ValidationError("INVALID_HEADERROR", "head_error must be finite and >= 0"),
    )
  }
  if self.options.flow_change < 0.0 || !self.options.flow_change.is_finite() {
    return Err(
      ValidationError(
        "INVALID_FLOWCHANGE", "flow_change must be finite and >= 0",
      ),
    )
  }
  if self.options.damp_limit < 0.0 || !self.options.damp_limit.is_finite() {
    return Err(
      ValidationError("INVALID_DAMPLIMIT", "damp_limit must be finite and >= 0"),
    )
  }
  if self.options.check_freq <= 0 {
    return Err(ValidationError("INVALID_CHECKFREQ", "check_freq must be >= 1"))
  }
  if self.options.max_check <= 0 {
    return Err(ValidationError("INVALID_MAXCHECK", "max_check must be >= 1"))
  }
  if self.options.diffusivity < 0.0 || !self.options.diffusivity.is_finite() {
    return Err(
      ValidationError(
        "INVALID_DIFFUSIVITY", "diffusivity must be finite and >= 0",
      ),
    )
  }
  if self.options.quality_tolerance < 0.0 ||
    !self.options.quality_tolerance.is_finite() {
    return Err(
      ValidationError(
        "INVALID_TOLERANCE", "quality_tolerance must be finite and >= 0",
      ),
    )
  }
  if self.options.hydraulic_timestep_sec <= 0 {
    return Err(
      ValidationError("INVALID_TIMESTEP", "hydraulic_timestep_sec must be > 0"),
    )
  }
  if self.options.rule_timestep_sec < 0 {
    return Err(
      ValidationError("INVALID_RULE_TIMESTEP", "rule_timestep_sec must be >= 0"),
    )
  }
  if self.options.demand_model == PDA {
    if !self.options.minimum_pressure.is_finite() ||
      !self.options.required_pressure.is_finite() ||
      self.options.required_pressure <= self.options.minimum_pressure {
      return Err(
        ValidationError(
          "INVALID_PDA_PRESSURE", "PDA requires required_pressure > minimum_pressure",
        ),
      )
    }
    if self.options.pressure_exponent <= 0.0 ||
      !self.options.pressure_exponent.is_finite() {
      return Err(
        ValidationError(
          "INVALID_PDA_EXPONENT", "PDA pressure_exponent must be finite and > 0",
        ),
      )
    }
  }

  // Unique node IDs
  let node_ids : Map[String, NodeKind] = Map([])
  for j in self.junctions {
    if j.id.length() == 0 {
      return Err(ValidationError("EMPTY_NODE_ID", "junction has empty ID"))
    }
    if node_ids.contains(j.id) {
      return Err(
        ValidationError("DUPLICATE_NODE_ID", "duplicate node ID: " + j.id),
      )
    }
    if !j.elevation.is_finite() ||
      !j.base_demand.is_finite() ||
      j.emitter_coeff < 0.0 {
      return Err(
        ValidationError(
          "INVALID_JUNCTION",
          "invalid parameters on junction: " + j.id,
        ),
      )
    }
    node_ids[j.id] = JunctionNode
  }
  for r in self.reservoirs {
    if r.id.length() == 0 {
      return Err(ValidationError("EMPTY_NODE_ID", "reservoir has empty ID"))
    }
    if node_ids.contains(r.id) {
      return Err(
        ValidationError("DUPLICATE_NODE_ID", "duplicate node ID: " + r.id),
      )
    }
    if !r.head.is_finite() {
      return Err(
        ValidationError(
          "INVALID_RESERVOIR",
          "non-finite head on reservoir: " + r.id,
        ),
      )
    }
    node_ids[r.id] = ReservoirNode
  }
  for t in self.tanks {
    if t.id.length() == 0 {
      return Err(ValidationError("EMPTY_NODE_ID", "tank has empty ID"))
    }
    if node_ids.contains(t.id) {
      return Err(
        ValidationError("DUPLICATE_NODE_ID", "duplicate node ID: " + t.id),
      )
    }
    if !t.diameter.is_finite() ||
      t.diameter < 0.0 ||
      (t.volume_curve_id is None && t.diameter <= 0.0) {
      return Err(
        ValidationError("INVALID_TANK", "tank diameter must be > 0: " + t.id),
      )
    }
    if t.min_level < 0.0 ||
      t.init_level < t.min_level ||
      t.init_level > t.max_level ||
      t.max_level <= t.min_level {
      return Err(
        ValidationError(
          "INVALID_TANK_LEVELS",
          "tank levels must satisfy 0 <= min_level <= init_level <= max_level and max_level > min_level: " +
          t.id,
        ),
      )
    }
    match t.mixing_model {
      TwoComp(frac) =>
        if frac <= 0.0 || frac > 1.0 || !frac.is_finite() {
          return Err(
            ValidationError(
              "INVALID_TANK_MIXING",
              "2COMP mixing fraction must be in (0, 1]: " + t.id,
            ),
          )
        }
      _ => ()
    }
    node_ids[t.id] = TankNode
  }

  // Unique patterns and curves
  let pattern_ids : Map[String, Bool] = Map([])
  for p in self.patterns {
    if p.multipliers.length() == 0 {
      return Err(
        ValidationError("EMPTY_PATTERN", "pattern has no multipliers: " + p.id),
      )
    }
    pattern_ids[p.id] = true
  }
  let curve_map : Map[String, Curve] = Map([])
  for c in self.curves {
    if c.points.length() == 0 {
      return Err(ValidationError("EMPTY_CURVE", "curve has no points: " + c.id))
    }
    curve_map[c.id] = c
  }

  // Note: Per EPANET 2.2 spec (and official EPA GUI exports with `Pattern 1`),
  // an undefined `[OPTIONS] Pattern` defaults cleanly to multiplier 1.0,
  // whereas explicit node/link/source/energy pattern references are strictly validated below.
  if self.options.energy_price_pattern is Some(ep) {
    if !pattern_ids.contains(ep) {
      return Err(
        ValidationError(
          "UNKNOWN_PATTERN",
          "unknown global energy price pattern: " + ep,
        ),
      )
    }
  }
  // Validate tank volume curves
  for t in self.tanks {
    if t.volume_curve_id is Some(cid) {
      match curve_map.get(cid) {
        None =>
          return Err(
            ValidationError(
              "UNKNOWN_CURVE",
              "tank " + t.id + " references unknown volume curve: " + cid,
            ),
          )
        Some(c) => {
          if c.points.length() < 2 {
            return Err(
              ValidationError(
                "INVALID_VOLUME_CURVE",
                "tank volume curve requires at least 2 points: " + cid,
              ),
            )
          }
          for k in 1..<c.points.length() {
            if c.points[k].x <= c.points[k - 1].x ||
              c.points[k].y <= c.points[k - 1].y {
              return Err(
                ValidationError(
                  "INVALID_VOLUME_CURVE",
                  "tank volume curve level and volume must strictly increase: " +
                  cid,
                ),
              )
            }
          }
        }
      }
    }
  }
  for j in self.junctions {
    if j.pattern_id is Some(pid) && !pattern_ids.contains(pid) {
      return Err(
        ValidationError(
          "UNKNOWN_PATTERN",
          "junction " + j.id + " references unknown pattern: " + pid,
        ),
      )
    }
    for cat in j.demand_categories {
      if !cat.base_demand.is_finite() {
        return Err(
          ValidationError(
            "INVALID_DEMAND",
            "non-finite demand category on junction: " + j.id,
          ),
        )
      }
      if cat.pattern_id is Some(pid) && !pattern_ids.contains(pid) {
        return Err(
          ValidationError(
            "UNKNOWN_PATTERN",
            "junction " + j.id + " [DEMANDS] references unknown pattern: " + pid,
          ),
        )
      }
    }
  }
  for r in self.reservoirs {
    if r.head_pattern_id is Some(pid) && !pattern_ids.contains(pid) {
      return Err(
        ValidationError(
          "UNKNOWN_PATTERN",
          "reservoir " + r.id + " references unknown pattern: " + pid,
        ),
      )
    }
  }

  // Validate links and unique link IDs
  let link_ids : Map[String, LinkKind] = Map([])
  for p in self.pipes {
    if link_ids.contains(p.id) {
      return Err(
        ValidationError("DUPLICATE_LINK_ID", "duplicate link ID: " + p.id),
      )
    }
    if !node_ids.contains(p.node1) {
      return Err(
        ValidationError(
          "UNKNOWN_NODE",
          "pipe " + p.id + " references unknown node1: " + p.node1,
        ),
      )
    }
    if !node_ids.contains(p.node2) {
      return Err(
        ValidationError(
          "UNKNOWN_NODE",
          "pipe " + p.id + " references unknown node2: " + p.node2,
        ),
      )
    }
    if p.node1 == p.node2 {
      return Err(
        ValidationError("SELF_LOOP", "pipe connects node to itself: " + p.id),
      )
    }
    if p.length <= 0.0 || !p.length.is_finite() {
      return Err(
        ValidationError("INVALID_PIPE", "pipe length must be > 0: " + p.id),
      )
    }
    if p.diameter <= 0.0 || !p.diameter.is_finite() {
      return Err(
        ValidationError("INVALID_PIPE", "pipe diameter must be > 0: " + p.id),
      )
    }
    if p.roughness <= 0.0 || !p.roughness.is_finite() {
      return Err(
        ValidationError("INVALID_PIPE", "pipe roughness must be > 0: " + p.id),
      )
    }
    if p.minor_loss < 0.0 || !p.minor_loss.is_finite() {
      return Err(
        ValidationError("INVALID_PIPE", "pipe minor_loss must be >= 0: " + p.id),
      )
    }
    link_ids[p.id] = PipeLink
  }

  for p in self.pumps {
    if link_ids.contains(p.id) {
      return Err(
        ValidationError("DUPLICATE_LINK_ID", "duplicate link ID: " + p.id),
      )
    }
    if !node_ids.contains(p.node1) || !node_ids.contains(p.node2) {
      return Err(
        ValidationError(
          "UNKNOWN_NODE",
          "pump " + p.id + " references unknown node",
        ),
      )
    }
    if p.node1 == p.node2 {
      return Err(
        ValidationError("SELF_LOOP", "pump connects node to itself: " + p.id),
      )
    }
    if p.speed < 0.0 || !p.speed.is_finite() {
      return Err(
        ValidationError("INVALID_PUMP", "pump speed must be >= 0: " + p.id),
      )
    }
    match p.spec {
      Power(pw) =>
        if pw <= 0.0 || !pw.is_finite() {
          return Err(
            ValidationError("INVALID_PUMP", "pump power must be > 0: " + p.id),
          )
        }
      HeadCurve(cid) =>
        match curve_map.get(cid) {
          None =>
            return Err(
              ValidationError(
                "UNKNOWN_CURVE",
                "pump " + p.id + " references unknown curve: " + cid,
              ),
            )
          Some(c) =>
            if c.points.length() == 1 {
              if c.points[0].x <= 0.0 || c.points[0].y <= 0.0 {
                return Err(
                  ValidationError(
                    "INVALID_PUMP_CURVE",
                    "1-point pump curve must have positive Q and H: " + cid,
                  ),
                )
              }
            } else {
              for k in 1..<c.points.length() {
                if c.points[k].x <= c.points[k - 1].x {
                  return Err(
                    ValidationError(
                      "INVALID_PUMP_CURVE",
                      "pump curve X values must strictly increase: " + cid,
                    ),
                  )
                }
                if c.points[k].y > c.points[k - 1].y {
                  return Err(
                    ValidationError(
                      "INVALID_PUMP_CURVE",
                      "pump curve H values must be non-increasing: " + cid,
                    ),
                  )
                }
              }
            }
        }
    }
    if p.speed_pattern_id is Some(pid) && !pattern_ids.contains(pid) {
      return Err(
        ValidationError(
          "UNKNOWN_PATTERN",
          "pump " + p.id + " references unknown speed pattern: " + pid,
        ),
      )
    }
    if p.energy_pattern_id is Some(pid) && !pattern_ids.contains(pid) {
      return Err(
        ValidationError(
          "UNKNOWN_PATTERN",
          "pump " + p.id + " references unknown energy pattern: " + pid,
        ),
      )
    }
    if p.efficiency_curve_id is Some(cid) {
      match curve_map.get(cid) {
        None =>
          return Err(
            ValidationError(
              "UNKNOWN_CURVE",
              "pump " + p.id + " references unknown efficiency curve: " + cid,
            ),
          )
        Some(c) => {
          let mut has_pos_eff = false
          for k in 0..<c.points.length() {
            if c.points[k].y < 0.0 ||
              c.points[k].y > 100.0 ||
              !c.points[k].y.is_finite() {
              return Err(
                ValidationError(
                  "INVALID_EFFICIENCY_CURVE",
                  "pump efficiency curve values must be in [0, 100]: " + cid,
                ),
              )
            }
            if c.points[k].y > 0.0 {
              has_pos_eff = true
            }
            if k > 0 && c.points[k].x <= c.points[k - 1].x {
              return Err(
                ValidationError(
                  "INVALID_EFFICIENCY_CURVE",
                  "pump efficiency curve flows must strictly increase: " + cid,
                ),
              )
            }
          }
          if !has_pos_eff {
            return Err(
              ValidationError(
                "INVALID_EFFICIENCY_CURVE",
                "pump efficiency curve must contain at least one positive value: " +
                cid,
              ),
            )
          }
        }
      }
    }
    link_ids[p.id] = PumpLink
  }

  for v in self.valves {
    if link_ids.contains(v.id) {
      return Err(
        ValidationError("DUPLICATE_LINK_ID", "duplicate link ID: " + v.id),
      )
    }
    if !node_ids.contains(v.node1) || !node_ids.contains(v.node2) {
      return Err(
        ValidationError(
          "UNKNOWN_NODE",
          "valve " + v.id + " references unknown node",
        ),
      )
    }
    if v.node1 == v.node2 {
      return Err(
        ValidationError("SELF_LOOP", "valve connects node to itself: " + v.id),
      )
    }
    if v.diameter <= 0.0 || !v.diameter.is_finite() {
      return Err(
        ValidationError("INVALID_VALVE", "valve diameter must be > 0: " + v.id),
      )
    }
    if v.minor_loss < 0.0 || !v.minor_loss.is_finite() || !v.setting.is_finite() {
      return Err(
        ValidationError("INVALID_VALVE", "invalid parameters on valve: " + v.id),
      )
    }
    if v.valve_type == GPV {
      match v.curve_id {
        None =>
          return Err(
            ValidationError(
              "MISSING_GPV_CURVE",
              "GPV valve missing headloss curve: " + v.id,
            ),
          )
        Some(cid) =>
          match curve_map.get(cid) {
            None =>
              return Err(
                ValidationError(
                  "UNKNOWN_CURVE",
                  "GPV valve " + v.id + " references unknown curve: " + cid,
                ),
              )
            Some(c) =>
              for k in 1..<c.points.length() {
                if c.points[k].x <= c.points[k - 1].x ||
                  c.points[k].y < c.points[k - 1].y {
                  return Err(
                    ValidationError(
                      "INVALID_GPV_CURVE",
                      "GPV headloss curve must have strictly increasing flow and non-decreasing headloss: " +
                      cid,
                    ),
                  )
                }
              }
          }
      }
    }
    link_ids[v.id] = ValveLink
  }

  // Validate operational [RULES] references
  for r in self.rules {
    for cl in r.clauses {
      match cl.obj {
        NodeObj(nid) =>
          if !node_ids.contains(nid) {
            return Err(
              ValidationError(
                "UNKNOWN_RULE_NODE",
                "rule " + r.id + " references unknown node: " + nid,
              ),
            )
          }
        LinkObj(lid) =>
          if !link_ids.contains(lid) {
            return Err(
              ValidationError(
                "UNKNOWN_RULE_LINK",
                "rule " + r.id + " references unknown link: " + lid,
              ),
            )
          }
        SystemObj => ()
      }
    }
    for act in r.then_actions {
      if !link_ids.contains(act.link_id) {
        return Err(
          ValidationError(
            "UNKNOWN_RULE_LINK",
            "rule " + r.id + " THEN references unknown link: " + act.link_id,
          ),
        )
      }
    }
    for act in r.else_actions {
      if !link_ids.contains(act.link_id) {
        return Err(
          ValidationError(
            "UNKNOWN_RULE_LINK",
            "rule " + r.id + " ELSE references unknown link: " + act.link_id,
          ),
        )
      }
    }
  }

  // Validate control references
  for ctrl in self.controls {
    if !link_ids.contains(ctrl.link_id) {
      return Err(
        ValidationError(
          "UNKNOWN_CONTROL_LINK",
          "control references unknown link: " + ctrl.link_id,
        ),
      )
    }
    match ctrl.condition {
      NodeAbove(nid, _) | NodeBelow(nid, _) =>
        if !node_ids.contains(nid) {
          return Err(
            ValidationError(
              "UNKNOWN_CONTROL_NODE",
              "control references unknown node: " + nid,
            ),
          )
        }
      AtTime(_) | AtClockTime(_) => ()
    }
  }

  // Validate [SOURCES] references and reaction options
  for src in self.sources {
    if !node_ids.contains(src.node_id) {
      return Err(
        ValidationError(
          "UNKNOWN_SOURCE_NODE",
          "[SOURCES] references unknown node: " + src.node_id,
        ),
      )
    }
    if src.strength < 0.0 || !src.strength.is_finite() {
      return Err(
        ValidationError(
          "INVALID_SOURCE_STRENGTH",
          "[SOURCES] strength must be finite and >= 0 on node: " + src.node_id,
        ),
      )
    }
    if src.pattern_id is Some(pid) && !pattern_ids.contains(pid) {
      return Err(
        ValidationError(
          "UNKNOWN_PATTERN",
          "[SOURCES] on node " +
          src.node_id +
          " references unknown pattern: " +
          pid,
        ),
      )
    }
  }
  if self.options.wall_reaction_order != 0.0 &&
    self.options.wall_reaction_order != 1.0 {
    return Err(
      ValidationError("INVALID_REACTION_ORDER", "ORDER WALL must be 0 or 1"),
    )
  }
  if self.options.limiting_potential < 0.0 ||
    !self.options.limiting_potential.is_finite() {
    return Err(
      ValidationError(
        "INVALID_LIMITING_POTENTIAL", "LIMITING POTENTIAL must be finite and >= 0",
      ),
    )
  }

  // Validate trace source if Trace mode
  match self.options.quality_mode {
    Trace(src) =>
      if !node_ids.contains(src) {
        return Err(
          ValidationError(
            "UNKNOWN_TRACE_NODE",
            "QUALITY TRACE references unknown node: " + src,
          ),
        )
      }
    _ => ()
  }

  // Connectivity check: every junction must be reachable from a reservoir or tank via non-closed links
  let adj : Map[String, Array[String]] = Map([])
  for j in self.junctions {
    adj[j.id] = []
  }
  for r in self.reservoirs {
    adj[r.id] = []
  }
  for t in self.tanks {
    adj[t.id] = []
  }
  for p in self.pipes {
    if p.initial_status != Closed {
      adj[p.node1].push(p.node2)
      adj[p.node2].push(p.node1)
    }
  }
  for p in self.pumps {
    if p.initial_status != Closed {
      adj[p.node1].push(p.node2)
      adj[p.node2].push(p.node1)
    }
  }
  for v in self.valves {
    if v.initial_status != Closed {
      adj[v.node1].push(v.node2)
      adj[v.node2].push(v.node1)
    }
  }

  let visited : Map[String, Bool] = Map([])
  let queue : Array[String] = []
  for r in self.reservoirs {
    visited[r.id] = true
    queue.push(r.id)
  }
  for t in self.tanks {
    visited[t.id] = true
    queue.push(t.id)
  }
  let mut head_idx = 0
  while head_idx < queue.length() {
    let cur = queue[head_idx]
    head_idx += 1
    match adj.get(cur) {
      Some(nbrs) =>
        for nb in nbrs {
          if !visited.contains(nb) {
            visited[nb] = true
            queue.push(nb)
          }
        }
      None => ()
    }
  }

  let isolated_nodes : Array[String] = []
  for j in self.junctions {
    if !visited.contains(j.id) {
      isolated_nodes.push(j.id)
    }
  }
  if isolated_nodes.length() > 0 {
    return Err(DisconnectedNetwork(isolated_nodes))
  }

  Ok(())
}
