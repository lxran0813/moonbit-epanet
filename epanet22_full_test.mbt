///|
fn find_q_val(vals : Array[(String, Double)], id : String) -> Double {
  for p in vals {
    if p.0 == id {
      return p.1
    }
  }
  abort("missing node quality: " + id)
}

///|
fn assert_near_v3(
  actual : Double,
  expected : Double,
  tol : Double,
) -> Unit raise {
  let diff = (actual - expected).abs()
  if diff > tol {
    fail(
      "expected " +
      expected.to_string() +
      ", got " +
      actual.to_string() +
      " (|diff|=" +
      diff.to_string() +
      " > " +
      tol.to_string() +
      ")",
    )
  }
}

///|
test "all four EPANET 2.2 tank mixing models (MIXED, 2COMP, FIFO, LIFO) physical ordering" {
  let net = @epanet.load_benchmark("tank_mixing").unwrap()
  assert_eq(net.tanks.length(), 4)
  assert_eq(net.tanks[0].mixing_model, @epanet.Mixed)
  assert_eq(net.tanks[1].mixing_model, @epanet.TwoComp(0.25))
  assert_eq(net.tanks[2].mixing_model, @epanet.Fifo)
  assert_eq(net.tanks[3].mixing_model, @epanet.Lifo)

  let eps = net.solve_eps().unwrap()
  assert_true(eps.summary.all_converged && eps.summary.all_certified)
  let qual = net.solve_water_quality(eps).unwrap()
  assert_eq(qual.snapshots.length(), 9) // 0..8h

  // During early drain (t = 5h, index 5):
  // - LIFO short-circuits newly filled 2.0 mg/L water straight back out (~2.0 mg/L)
  // - 2COMP(0.25) has concentrated mixing compartment > MIXED
  // - MIXED blends uniformly across entire tank volume
  // - FIFO releases initial oldest 0.0 mg/L water first (~0.0 mg/L)
  let snap5 = qual.snapshots[5].node_values
  let q_lifo = find_q_val(snap5, "J_L")
  let q_2c = find_q_val(snap5, "J_2")
  let q_mix = find_q_val(snap5, "J_M")
  let q_fifo = find_q_val(snap5, "J_F")

  assert_near_v3(q_fifo, 0.0, 1.0e-6)
  assert_near_v3(q_lifo, 2.0, 1.0e-3)
  assert_true(q_lifo > q_2c + 0.05)
  assert_true(q_2c > q_mix + 0.05)
  assert_true(q_mix > q_fifo + 0.1)
}

///|
test "2COMP with fraction 1.0 matches MIXED to machine precision" {
  let base_inp = @epanet.benchmark_tank_mixing_inp()
  let net = @epanet.Network::from_inp(base_inp).unwrap()
  let tanks_mod : Array[@epanet.Tank] = []
  for t in net.tanks {
    if t.id == "T_2C" {
      tanks_mod.push({ ..t, mixing_model: @epanet.TwoComp(1.0), })
    } else {
      tanks_mod.push(t)
    }
  }
  let net2 = { ..net, tanks: tanks_mod, }
  let eps = net2.solve_eps().unwrap()
  let qual = net2.solve_water_quality(eps).unwrap()
  for snap in qual.snapshots {
    let qm = find_q_val(snap.node_values, "T_MIX")
    let q2 = find_q_val(snap.node_values, "T_2C")
    assert_near_v3(q2, qm, 1.0e-9)
  }
}

///|
test "all four [SOURCES] modes (CONCEN, MASS, FLOWPACED, SETPOINT) with patterns" {
  // Simple 1-pipe gravity feed: R1 (Head 50m, InitQual 0.5) -> P1 (short, 10m) -> J1 (Dem 10 LPS) -> P2 (10m) -> J2 (Dem 10 LPS)
  // Flow through P1 = 20 LPS; flow through P2 = 10 LPS. Zero decay so concentrations are exact!
  let make_src_inp = fn(src_block : String) -> String {
    "[TITLE]\nSources test\n" +
    "[JUNCTIONS]\nJ1 10.0 10.0\nJ2 10.0 10.0\n" +
    "[RESERVOIRS]\nR1 50.0\n" +
    "[PIPES]\nP1 R1 J1 10.0 200.0 130.0 0.0 Open\nP2 J1 J2 10.0 200.0 130.0 0.0 Open\n" +
    "[PATTERNS]\nSPAT 1.0 2.0\n" +
    "[QUALITY]\nR1 0.5\nJ1 0.5\nJ2 0.5\n" +
    "[SOURCES]\n" +
    src_block +
    "\n[TIMES]\nDuration 2:00\nHydraulic Timestep 1:00\nQuality Timestep 0:05\nPattern Timestep 1:00\n" +
    "[OPTIONS]\nUnits LPS\nHeadloss H-W\nQuality Chlorine mg/L\n[END]\n"
  }

  // 1. CONCEN with pattern on R1: hour 0 -> 1.0 * 1.0 = 1.0, hour 1 -> 1.0 * 2.0 = 2.0
  let n_concen = @epanet.Network::from_inp(make_src_inp("R1 CONCEN 1.0 SPAT")).unwrap()
  let q_concen = n_concen
    .solve_water_quality(n_concen.solve_eps().unwrap())
    .unwrap()
  assert_near_v3(
    find_q_val(q_concen.snapshots[1].node_values, "J2"),
    1.0,
    1.0e-5,
  )
  assert_near_v3(
    find_q_val(q_concen.snapshots[2].node_values, "J2"),
    2.0,
    1.0e-5,
  )

  // 2. FLOWPACED on J1 (+0.4 * SPAT): R1=0.5 -> at hour 0 J1=0.9, at hour 1 J1=0.5+0.8=1.3
  let n_fp = @epanet.Network::from_inp(make_src_inp("J1 FLOWPACED 0.4 SPAT")).unwrap()
  let q_fp = n_fp.solve_water_quality(n_fp.solve_eps().unwrap()).unwrap()
  assert_near_v3(find_q_val(q_fp.snapshots[1].node_values, "J1"), 0.9, 1.0e-5)
  assert_near_v3(find_q_val(q_fp.snapshots[2].node_values, "J1"), 1.3, 1.0e-5)

  // 3. SETPOINT on J1 (1.2 mg/L): boosts 0.5 up to 1.2 mg/L
  let n_sp = @epanet.Network::from_inp(make_src_inp("J1 SETPOINT 1.2")).unwrap()
  let q_sp = n_sp.solve_water_quality(n_sp.solve_eps().unwrap()).unwrap()
  assert_near_v3(find_q_val(q_sp.snapshots[1].node_values, "J2"), 1.2, 1.0e-5)

  // 4. MASS on J1 (600 mg/min = 10 mg/s into 20 L/s flow -> +0.5 mg/L above 0.5 => 1.0 mg/L!)
  let n_mass = @epanet.Network::from_inp(make_src_inp("J1 MASS 600.0")).unwrap()
  let q_mass = n_mass.solve_water_quality(n_mass.solve_eps().unwrap()).unwrap()
  assert_near_v3(find_q_val(q_mass.snapshots[1].node_values, "J1"), 1.0, 1.0e-4)
  assert_near_v3(find_q_val(q_mass.snapshots[1].node_values, "J2"), 1.0, 1.0e-4)
}

///|
test "EPANET 2.2 [REACTIONS] 2nd-order bulk, limiting potential, 0th-order wall, and per-tank override" {
  // Static closed-inlet tank holding water for 1 day (24h) lets us check exact ODE integration!
  // 1. Second-order decay: dC/dt = kb * C^2, kb = -1.0, C0 = 2.0 => C(1 day) = C0 / (1 - kb * C0 * 1) = 2 / 3
  let inp_2nd =
    #|[TITLE]
    #|2nd order bulk reaction
    #|[JUNCTIONS]
    #|J1 0.0 0.0
    #|[RESERVOIRS]
    #|R1 20.0
    #|[TANKS]
    #|T1 15.0 5.0 1.0 10.0 10.0 0.0
    #|[PIPES]
    #|P1 R1 J1 100.0 200.0 130.0 0.0 Open
    #|P2 J1 T1 100.0 200.0 130.0 0.0 Open
    #|[QUALITY]
    #|R1 2.0
    #|J1 2.0
    #|T1 2.0
    #|[REACTIONS]
    #|ORDER BULK 2.0
    #|ORDER TANK 2.0
    #|GLOBAL BULK -1.0
    #|[TIMES]
    #|Duration 24:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:15
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Chlorine mg/L
    #|[END]
  let n2 = @epanet.Network::from_inp(inp_2nd).unwrap()
  let q2 = n2.solve_water_quality(n2.solve_eps().unwrap()).unwrap()
  let t1_final = find_q_val(q2.final_node_values, "T1")
  assert_near_v3(t1_final, 2.0 / 3.0, 1.0e-5)

  // 2. First-order growth toward LIMITING POTENTIAL C_L = 5.0 with per-tank TANK T1 0.5 (1/day):
  // Exact analytical: C(1 day) = 5.0 - (5.0 - 1.0) * exp(-0.5)
  let inp_lim =
    #|[TITLE]
    #|Limiting potential and per-tank override
    #|[JUNCTIONS]
    #|J1 0.0 0.0
    #|[RESERVOIRS]
    #|R1 20.0
    #|[TANKS]
    #|T1 15.0 5.0 1.0 10.0 10.0 0.0
    #|[PIPES]
    #|P1 R1 J1 100.0 200.0 130.0 0.0 Open
    #|P2 J1 T1 100.0 200.0 130.0 0.0 Open
    #|[QUALITY]
    #|R1 1.0
    #|J1 1.0
    #|T1 1.0
    #|[REACTIONS]
    #|ORDER BULK 1.0
    #|ORDER WALL 0.0
    #|ORDER TANK 1.0
    #|GLOBAL BULK 0.1
    #|GLOBAL WALL -0.05
    #|LIMITING POTENTIAL 5.0
    #|TANK T1 0.5
    #|[TIMES]
    #|Duration 24:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:15
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality THM mg/L
    #|[END]
  let n_lim = @epanet.Network::from_inp(inp_lim).unwrap()
  assert_eq(n_lim.tanks[0].bulk_coeff, Some(0.5))
  assert_eq(n_lim.options.wall_reaction_order, 0.0)
  let q_lim = n_lim.solve_water_quality(n_lim.solve_eps().unwrap()).unwrap()
  let expected_lim = 5.0 - 4.0 * @math.exp(-0.5)
  assert_near_v3(
    find_q_val(q_lim.final_node_values, "T1"),
    expected_lim,
    1.0e-5,
  )
}

///|
test "variable pump efficiency curve ([ENERGY] PUMP EFFICIENCY <curve>) and affinity scaling" {
  // Put [ENERGY] BEFORE [CURVES] with a numeric curve ID "2" to verify order-independent resolution!
  let inp =
    #|[TITLE]
    #|Pump Efficiency Curve Test
    #|[JUNCTIONS]
    #|J1 0.0 50.0
    #|[RESERVOIRS]
    #|R1 0.0
    #|[PIPES]
    #|P1 J1 R1 100.0 200.0 130.0 0.0 Closed
    #|[PUMPS]
    #|PMP1 R1 J1 HEAD 1
    #|[ENERGY]
    #|PUMP PMP1 EFFICIENCY 2
    #|[CURVES]
    #|1 50.0 40.0
    #|2 20.0 60.0
    #|2 50.0 85.0
    #|2 80.0 70.0
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  assert_eq(net.pumps[0].efficiency_curve_id, Some("2"))
  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.converged && snap.audit.certified)
  let mut pmp_kw = 0.0
  let mut pmp_hl = 0.0
  let mut pmp_q = 0.0
  for lr in snap.links {
    if lr.id == "PMP1" {
      pmp_kw = lr.power_kw
      pmp_hl = lr.headloss
      pmp_q = lr.flow
    }
  }
  // At Q = 50 LPS, curve "2" gives exact efficiency = 85% (0.85)
  let expected_kw = @epanet.hydraulic_power_kw(
    @epanet.flow_to_cfs(pmp_q, @epanet.LPS),
    @epanet.length_to_ft(-pmp_hl, @epanet.LPS),
    1.0,
    0.85,
  )
  assert_near_v3(pmp_kw, expected_kw, 1.0e-9)

  // Verify eval_pump_efficiency affinity scaling: at speed=0.5 and Q=25 LPS -> Q_ref=50 LPS -> 0.85!
  let eff_scaled = @epanet.eval_pump_efficiency(
    @epanet.flow_to_cfs(25.0, @epanet.LPS),
    0.5,
    0.75,
    Some("2"),
    net.curves,
    @epanet.LPS,
  )
  assert_near_v3(eff_scaled, 0.85, 1.0e-12)
}

///|
test "EPANET 2.2 tank Overflow YES allows spilling at max_level while NO closes inlet" {
  let make_ovf_inp = fn(ovf : String) -> String {
    "[TITLE]\nTank Overflow Test\n" +
    "[JUNCTIONS]\nJ1 0.0 5.0\n" +
    "[RESERVOIRS]\nR1 60.0\n" +
    "[TANKS]\nT1 20.0 10.0 1.0 10.0 5.0 0.0 * " +
    ovf +
    "\n[PIPES]\nP1 R1 J1 100.0 200.0 130.0 0.0 Open\nP2 J1 T1 100.0 200.0 130.0 0.0 Open\n" +
    "[TIMES]\nDuration 2:00\nHydraulic Timestep 1:00\n" +
    "[OPTIONS]\nUnits LPS\nHeadloss H-W\n[END]\n"
  }
  let n_no = @epanet.Network::from_inp(make_ovf_inp("NO")).unwrap()
  let e_no = n_no.solve_eps().unwrap()
  let mut p2_flow_no = 999.0
  for lr in e_no.snapshots[1].links {
    if lr.id == "P2" {
      p2_flow_no = lr.flow
    }
  }
  assert_near_v3(p2_flow_no, 0.0, 1.0e-9)

  let n_yes = @epanet.Network::from_inp(make_ovf_inp("YES")).unwrap()
  let e_yes = n_yes.solve_eps().unwrap()
  let mut p2_flow_yes = 0.0
  for lr in e_yes.snapshots[1].links {
    if lr.id == "P2" {
      p2_flow_yes = lr.flow
    }
  }
  assert_true(p2_flow_yes > 10.0) // tank stays open and spills excess inflow over weir
}

///|
test "to_inp round-trip preserves [MIXING], [SOURCES], [REACTIONS], and pump efficiency curves" {
  let net1 = @epanet.load_benchmark("tank_mixing").unwrap()
  let text = net1.to_inp()
  assert_true(text.contains("[MIXING]"))
  assert_true(text.contains("2COMP"))
  assert_true(text.contains("FIFO"))
  assert_true(text.contains("LIFO"))
  assert_true(text.contains("[SOURCES]"))
  assert_true(text.contains("CONCEN"))
  assert_true(text.contains("EFFICIENCY\tEFF1"))

  let net2 = @epanet.Network::from_inp(text).unwrap()
  assert_eq(net2.tanks.length(), net1.tanks.length())
  for i in 0..<net1.tanks.length() {
    assert_eq(net2.tanks[i].mixing_model, net1.tanks[i].mixing_model)
  }
  assert_eq(net2.sources, net1.sources)
  assert_eq(net2.pumps[0].efficiency_curve_id, Some("EFF1"))

  let q1 = net1.solve_water_quality(net1.solve_eps().unwrap()).unwrap()
  let q2 = net2.solve_water_quality(net2.solve_eps().unwrap()).unwrap()
  for i in 0..<q1.final_node_values.length() {
    assert_near_v3(
      q1.final_node_values[i].1,
      q2.final_node_values[i].1,
      1.0e-10,
    )
  }
}

///|
test "validator rejects invalid [MIXING], [SOURCES], efficiency curves, and reaction orders" {
  // Invalid 2COMP fraction > 1.0 in parser
  let bad_mix =
    #|[JUNCTIONS]
    #|J1 0 10
    #|[TANKS]
    #|T1 10 5 1 10 10 0
    #|[PIPES]
    #|P1 T1 J1 100 200 130 0 Open
    #|[MIXING]
    #|T1 2COMP 1.5
    #|[END]
  assert_true(@epanet.Network::from_inp(bad_mix) is Err(_))

  // Unknown source node & unknown efficiency curve rejected by validate()
  let bad_src =
    #|[JUNCTIONS]
    #|J1 0 10
    #|[RESERVOIRS]
    #|R1 50
    #|[PIPES]
    #|P1 R1 J1 100 200 130 0 Open
    #|[SOURCES]
    #|GHOST SETPOINT 1.0
    #|[END]
  let n_bs = @epanet.Network::from_inp(bad_src).unwrap()
  assert_true(n_bs.validate() is Err(_))

  let bad_eff =
    #|[JUNCTIONS]
    #|J1 0 10
    #|[RESERVOIRS]
    #|R1 0
    #|[PUMPS]
    #|P1 R1 J1 HEAD HC
    #|[CURVES]
    #|HC 20 40
    #|BAD_E 10 120
    #|[ENERGY]
    #|PUMP P1 EFFICIENCY BAD_E
    #|[END]
  let n_be = @epanet.Network::from_inp(bad_eff).unwrap()
  assert_true(n_be.validate() is Err(_))

  let bad_ord =
    #|[JUNCTIONS]
    #|J1 0 10
    #|[RESERVOIRS]
    #|R1 50
    #|[PIPES]
    #|P1 R1 J1 100 200 130 0 Open
    #|[REACTIONS]
    #|ORDER WALL 2.0
    #|[END]
  let n_bo = @epanet.Network::from_inp(bad_ord).unwrap()
  assert_true(n_bo.validate() is Err(_))
}

///|
test "sparse MD-ordered LU matches dense Gaussian elimination on SPD and saddle-point systems" {
  // 6x6 indefinite saddle-point matrix (4 SPD junction rows + 2 augmented PRV Lagrange rows)
  let n = 6
  let sb = @epanet.SparseLinearBuilder::new(n)
  let dense = Array::make(n * n, 0.0)
  let set_entry = fn(r : Int32, c : Int32, v : Double) {
    sb.add(r, c, v)
    dense[r * n + c] += v
  }
  set_entry(0, 0, 5.0)
  set_entry(0, 1, -2.0)
  set_entry(1, 0, -2.0)
  set_entry(1, 1, 6.0)
  set_entry(1, 2, -1.5)
  set_entry(2, 1, -1.5)
  set_entry(2, 2, 4.5)
  set_entry(2, 3, -1.0)
  set_entry(3, 2, -1.0)
  set_entry(3, 3, 3.5)
  // Augmented PRV constraints (zero diagonal at rows 4 and 5!)
  set_entry(0, 4, 1.0)
  set_entry(1, 4, -1.0)
  set_entry(4, 1, 1.0)
  set_entry(2, 5, 1.0)
  set_entry(3, 5, -1.0)
  set_entry(5, 3, 1.0)

  let rhs = [10.0, -3.0, 7.0, 2.0, 42.5, 31.0]
  let x_dense = @epanet.solve_linear_system(n, dense, rhs, 1).unwrap()
  let x_sparse = @epanet.solve_sparse_lu(sb, rhs, 1).unwrap()
  for i in 0..<n {
    assert_near_v3(x_sparse[i], x_dense[i], 1.0e-12)
  }
}

///|
test "sparse MD LU solves 10x10 (101-node) and 20x20 (401-node) looped grids with active PRV" {
  let g10 = @epanet.load_benchmark("grid_10x10").unwrap()
  let s10 = g10.solve_steady_state().unwrap()
  assert_true(s10.converged && s10.audit.certified)
  assert_true(s10.audit.max_mass_imbalance < 1.0e-9)
  assert_true(s10.audit.max_headloss_residual < 1.0e-9)
  assert_true(s10.audit.active_valves.contains("V_PRV"))
  // Verify PRV regulates N_0_0 pressure to exact 55.0 m (head = elev 10 + 55 = 65 m)
  for nd in s10.nodes {
    if nd.id == "N_0_0" {
      assert_near_v3(nd.pressure, 55.0, 1.0e-9)
    }
  }

  // 20x20 looped municipal grid: 400 junctions + 1 reservoir, 760 pipes + 1 active PRV (dim=401)
  let g20 = @epanet.Network::from_inp(@epanet.benchmark_grid_inp(20, 20)).unwrap()
  let s20 = g20.solve_steady_state().unwrap()
  assert_true(s20.converged && s20.audit.certified)
  assert_eq(s20.nodes.length(), 401)
  assert_eq(s20.links.length(), 761)
  assert_true(s20.audit.max_mass_imbalance < 1.0e-8)
  assert_true(s20.audit.max_headloss_residual < 1.0e-8)
}

///|
test "EPANET 2.2 metadata sections and extended OPTIONS/TIMES parse without error" {
  let inp =
    #|[TITLE]
    #|Full EPANET 2.2 Section Compatibility
    #|[JUNCTIONS]
    #|J1 10.0 15.0
    #|[RESERVOIRS]
    #|R1 50.0
    #|[PIPES]
    #|P1 R1 J1 200.0 200.0 130.0 0.0 Open
    #|[TAGS]
    #|NODE J1 ZONE_A
    #|[VERTICES]
    #|P1 50.0 25.0
    #|[LABELS]
    #|10.0 10.0 "District A"
    #|[BACKDROP]
    #|DIMENSIONS 0.0 0.0 100.0 100.0
    #|UNITS Meters
    #|[REPORT]
    #|Status Yes
    #|Summary No
    #|[TIMES]
    #|Duration 0:00
    #|Statistic AVERAGE
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Unbalanced Continue 10
    #|Checkfreq 2
    #|Maxcheck 10
    #|Damplimit 0
    #|Diffusivity 1.0
    #|Tolerance 0.01
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.converged && snap.audit.certified)
}

///|
test "multi-category [DEMANDS] with independent time patterns and to_inp round-trip" {
  let inp =
    #|[TITLE]
    #|Multi-Category Demands
    #|[JUNCTIONS]
    #|J1 10.0 999.0 *
    #|[RESERVOIRS]
    #|R1 60.0 *
    #|[PIPES]
    #|P1 R1 J1 200.0 250.0 130.0 0.0 Open
    #|[DEMANDS]
    #|J1 10.0 P_RES
    #|J1 20.0 P_COM
    #|J1 5.0 *
    #|[PATTERNS]
    #|P_RES 0.5 2.0
    #|P_COM 1.5 0.25
    #|[TIMES]
    #|Duration 1:00
    #|Hydraulic Timestep 1:00
    #|Pattern Timestep 1:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  assert_eq(net.junctions[0].demand_categories.length(), 3)
  // t=0: 10*0.5 + 20*1.5 + 5*1.0 = 5 + 30 + 5 = 40.0 LPS
  // t=1h: 10*2.0 + 20*0.25 + 5*1.0 = 20 + 5 + 5 = 30.0 LPS
  let eps = net.solve_eps().unwrap()
  assert_eq(eps.snapshots.length(), 2)
  assert_near_v3(eps.snapshots[0].nodes[0].demand, 40.0, 1.0e-9)
  assert_near_v3(eps.snapshots[1].nodes[0].demand, 30.0, 1.0e-9)

  // Round-trip via to_inp preserves independent demand categories
  let rt = @epanet.Network::from_inp(net.to_inp()).unwrap()
  let eps_rt = rt.solve_eps().unwrap()
  assert_near_v3(eps_rt.snapshots[0].nodes[0].demand, 40.0, 1.0e-9)
  assert_near_v3(eps_rt.snapshots[1].nodes[0].demand, 30.0, 1.0e-9)
}

///|
test "event-driven EPS executes exact mid-hour AT TIME control and tank full clamping" {
  // Single tank filled by constant flow until pump closes at mid-hour AT TIME 0:30 (1800s)
  let inp =
    #|[TITLE]
    #|Mid-Hour Event Step Test
    #|[JUNCTIONS]
    #|J1 0.0 0.0
    #|[RESERVOIRS]
    #|R1 0.0
    #|[TANKS]
    #|T1 20.0 2.0 0.0 10.0 10.0 0.0
    #|[PIPES]
    #|P1 J1 T1 50.0 250.0 130.0 0.0 Open
    #|[PUMPS]
    #|PMP1 R1 J1 HEAD PC1
    #|[CURVES]
    #|PC1 20.0 30.0
    #|[CONTROLS]
    #|PUMP PMP1 CLOSED AT TIME 0:30
    #|[TIMES]
    #|Duration 1:00
    #|Hydraulic Timestep 1:00
    #|Report Timestep 1:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let eps = net.solve_eps().unwrap()
  assert_eq(eps.summary.step_count, 2) // 0:00 and 1:00 reporting snapshots
  assert_true(eps.summary.event_step_count >= 1) // intermediate event at 0:30 fired!
  // Pump utilization must be exact 50% (ran 0:00..0:30, closed 0:30..1:00)
  assert_near_v3(eps.summary.pump_energy[0].utilization_pct, 50.0, 1.0e-6)
  // Pump must be CLOSED at t=1:00
  let mut pmp_st = @epanet.Open
  for lr in eps.snapshots[1].links {
    if lr.id == "PMP1" {
      pmp_st = lr.status
    }
  }
  assert_eq(pmp_st, @epanet.Closed)
}

///|
test "VolCurve tank with Diameter=0, pump STATUS 0->Closed, and UNBALANCED CONTINUE" {
  let inp =
    #|[TITLE]
    #|Real-World EPANET 2.2 Corner Cases
    #|[JUNCTIONS]
    #|J1 0.0 10.0 *
    #|[RESERVOIRS]
    #|R1 0.0 *
    #|[TANKS]
    #|T1 30.0 4.0 1.0 8.0 0.0 0.0 VC1 NO
    #|[PIPES]
    #|P1 T1 J1 100.0 200.0 130.0 0.0 Open
    #|[PUMPS]
    #|PMP1 R1 J1 HEAD HC1
    #|[CURVES]
    #|HC1 20.0 40.0
    #|VC1 0.0 0.0
    #|VC1 8.0 800.0
    #|[STATUS]
    #|PMP1 0
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Unbalanced Continue 15
    #|Pattern *
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  assert_eq(net.tanks[0].diameter, 0.0)
  assert_eq(net.pumps[0].initial_status, @epanet.Closed)
  assert_eq(net.options.unbalanced_continue, 15)
  assert_eq(net.options.default_pattern, None)
  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.converged && snap.audit.certified)
  for lr in snap.links {
    if lr.id == "PMP1" {
      assert_eq(lr.status, @epanet.Closed)
      assert_near_v3(lr.flow, 0.0, 1.0e-12)
    }
  }
}

///|
test "EPS [TIMES] STATISTIC aggregation (AVERAGE, MINIMUM, MAXIMUM, RANGE)" {
  let net1 = @epanet.load_benchmark("net1").unwrap()
  let eps = net1.solve_eps().unwrap()
  let avg = @epanet.compute_eps_statistics(eps, @epanet.StatAverage).unwrap()
  let min_s = @epanet.compute_eps_statistics(eps, @epanet.StatMinimum).unwrap()
  let max_s = @epanet.compute_eps_statistics(eps, @epanet.StatMaximum).unwrap()
  let rng = @epanet.compute_eps_statistics(eps, @epanet.StatRange).unwrap()
  assert_eq(avg.snapshot_count, 25)
  for i in 0..<avg.nodes.length() {
    assert_true(min_s.nodes[i].pressure <= avg.nodes[i].pressure + 1.0e-9)
    assert_true(avg.nodes[i].pressure <= max_s.nodes[i].pressure + 1.0e-9)
    assert_near_v3(
      rng.nodes[i].pressure,
      max_s.nodes[i].pressure - min_s.nodes[i].pressure,
      1.0e-9,
    )
  }
}

///|
test "multi_zone full EPANET 2.2 integration benchmark, .rpt report, and round-trip" {
  let net = @epanet.load_benchmark("multi_zone").unwrap()
  assert_eq(net.options.statistic, @epanet.StatAverage)
  assert_eq(net.options.unbalanced_continue, 10)
  let eps = net.solve_eps().unwrap()
  assert_eq(eps.summary.step_count, 13)
  assert_true(eps.summary.all_converged && eps.summary.all_certified)
  assert_true(eps.summary.event_step_count >= 1) // mid-hour AT TIME 2:30 fired
  assert_true(eps.summary.total_pump_energy_kwh > 0.0)
  assert_true(eps.summary.total_energy_cost > 0.0)

  let chl = net.solve_water_quality(eps).unwrap()
  let age = net.solve_water_quality(eps, mode_override=@epanet.Age).unwrap()
  let trc = net
    .solve_water_quality(eps, mode_override=@epanet.Trace("River"))
    .unwrap()
  assert_eq(chl.snapshots.length(), 13)
  assert_true(chl.min_node_value >= 0.0 && chl.max_node_value <= 1.5001)
  assert_true(age.max_node_value > 2.0)
  assert_true(trc.max_node_value <= 100.0001)

  // Verify EPANET-style plain-text .rpt export includes Energy Usage, Statistics, Quality, and Audit
  let rpt = @epanet.format_eps_report_text(net, eps, quality=chl)
  assert_true(rpt.contains("MoonBit EPANET 2.2 Engineering Report"))
  assert_true(rpt.contains("Energy Usage:"))
  assert_true(rpt.contains("Time-Series Node Statistics (AVERAGE"))
  assert_true(rpt.contains("Water Quality Final Values"))
  assert_true(rpt.contains("Audit Certificate: CERTIFIED"))

  // Verify steady-state .rpt export
  let steady_rpt = @epanet.format_steady_report_text(net, eps.snapshots[0])
  assert_true(steady_rpt.contains("Node Results at 0:00:"))
  assert_true(steady_rpt.contains("Link Results at 0:00:"))

  // Verify lossless to_inp -> from_inp round-trip
  let rt = @epanet.Network::from_inp(net.to_inp()).unwrap()
  let rt_eps = rt.solve_eps().unwrap()
  assert_eq(rt_eps.summary.step_count, eps.summary.step_count)
  assert_near_v3(
    rt_eps.summary.total_energy_cost,
    eps.summary.total_energy_cost,
    1.0e-6,
  )
}

///|
test "analytical Darcy-Weisbach Colebrook-White and Hermite transition derivatives match finite difference" {
  let eps = 0.0005
  // Test laminar (Re=1200), transitional (2500, 3000, 3500), and turbulent (1e4, 1e5, 1e6)
  for re in [1200.0, 2500.0, 3000.0, 3500.0, 10000.0, 100000.0, 1000000.0] {
    let (_, df_analyt) = @epanet.darcy_friction_factor_with_deriv(re, eps)
    let h = re * 1.0e-6
    let fp = @epanet.darcy_friction_factor(re + h, eps)
    let fm = @epanet.darcy_friction_factor(re - h, eps)
    let df_num = (fp - fm) / (2.0 * h)
    let tol = df_num.abs() * 1.0e-5 + 1.0e-12
    assert_near_v3(df_analyt, df_num, tol)
  }
}

///|
test "EPANET 2.2 [OPTIONS] HEADERROR, FLOWCHANGE, DAMPLIMIT, CHECKFREQ, MAXCHECK, DIFFUSIVITY, TOLERANCE & RULE TIMESTEP round-trip" {
  let inp =
    #|[TITLE]
    #|Extended EPANET 2.2 Options Round-Trip
    #|[JUNCTIONS]
    #|J1 10.0 20.0
    #|[RESERVOIRS]
    #|R1 60.0
    #|[PIPES]
    #|P1 R1 J1 500.0 200.0 130.0 0.0 Open
    #|[TIMES]
    #|Duration 2:00
    #|Hydraulic Timestep 1:00
    #|Rule Timestep 0:10
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Accuracy 0.00001
    #|Headerror 0.0005
    #|Flowchange 0.0005
    #|Damplimit 0.01
    #|Checkfreq 3
    #|Maxcheck 12
    #|Diffusivity 0.85
    #|Tolerance 0.005
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  assert_near_v3(net.options.head_error, 0.0005, 1.0e-12)
  assert_near_v3(net.options.flow_change, 0.0005, 1.0e-12)
  assert_near_v3(net.options.damp_limit, 0.01, 1.0e-12)
  assert_eq(net.options.check_freq, 3)
  assert_eq(net.options.max_check, 12)
  assert_near_v3(net.options.diffusivity, 0.85, 1.0e-12)
  assert_near_v3(net.options.quality_tolerance, 0.005, 1.0e-12)
  assert_eq(net.options.rule_timestep_sec, 600)

  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.converged && snap.audit.certified)

  let rt = @epanet.Network::from_inp(net.to_inp()).unwrap()
  assert_near_v3(rt.options.head_error, 0.0005, 1.0e-12)
  assert_near_v3(rt.options.flow_change, 0.0005, 1.0e-12)
  assert_near_v3(rt.options.damp_limit, 0.01, 1.0e-12)
  assert_eq(rt.options.check_freq, 3)
  assert_eq(rt.options.max_check, 12)
  assert_near_v3(rt.options.diffusivity, 0.85, 1.0e-12)
  assert_near_v3(rt.options.quality_tolerance, 0.005, 1.0e-12)
  assert_eq(rt.options.rule_timestep_sec, 600)
}

///|
test "EPANET 2.2 Sherwood boundary-layer mass-transfer wall kinetics (Diffusivity 1.0 vs 0.0)" {
  // Single pipe: L=1000 m, D=200 mm (0.656168 ft), Q=31.4159265 LPS (v=1.0 m/s, tau=1000 s)
  // Global Wall = -1.0 m/day (1st-order), Global Bulk = 0.0
  // Compare DIFFUSIVITY 0.0 (pure kw_eff = 4*kw/D) vs DIFFUSIVITY 1.0 (series resistance with Sherwood kf)
  let make_wall_inp = fn(diff_str : String) {
    let head =
      #|[JUNCTIONS]
      #|J1 0.0 31.41592653589793
      #|[RESERVOIRS]
      #|R1 100.0
      #|[PIPES]
      #|P1 R1 J1 1000.0 200.0 130.0 0.0 Open
      #|[QUALITY]
      #|R1 2.0
      #|J1 2.0
      #|[REACTIONS]
      #|Global Bulk 0.0
      #|Global Wall -1.0
      #|[TIMES]
      #|Duration 1:00
      #|Hydraulic Timestep 1:00
      #|Quality Timestep 0:01
      #|[OPTIONS]
      #|Units LPS
      #|Headloss H-W
      #|Quality Chlorine mg/L
      #|Diffusivity 
    head + diff_str + "\n[END]\n"
  }
  let n0 = @epanet.Network::from_inp(make_wall_inp("0.0")).unwrap()
  let q0 = n0.solve_water_quality(n0.solve_eps().unwrap()).unwrap()
  let c_no_mt = find_q_val(q0.final_node_values, "J1")

  let n1 = @epanet.Network::from_inp(make_wall_inp("1.0")).unwrap()
  let q1 = n1.solve_water_quality(n1.solve_eps().unwrap()).unwrap()
  let c_with_mt = find_q_val(q1.final_node_values, "J1")

  // Exact analytical check:
  // Without mass transfer: kw_eff = 4 * (-1.0 m/day) / (0.2 m) = -20.0 / day
  let tau_day = 1000.0 / 86400.0
  let exp_no_mt = 2.0 * @math.exp(-20.0 * tau_day)
  assert_near_v3(c_no_mt, exp_no_mt, 3.0e-3)

  // With Sherwood mass transfer: kf_ft_day finite -> |k_series| < |kw| -> slower decay -> c_with_mt > c_no_mt!
  let q_cfs = @epanet.flow_to_cfs(31.41592653589793, @epanet.LPS)
  let d_ft = @epanet.diameter_to_ft(200.0, @epanet.LPS)
  let l_ft = @epanet.length_to_ft(1000.0, @epanet.LPS)
  let kw_ft_day = @epanet.length_to_ft(-1.0, @epanet.LPS)
  let kf_ft_day = @epanet.pipe_wall_mass_transfer_kf_ft_day(
    q_cfs, d_ft, l_ft, 1.0, 1.0,
  )
  assert_true(kf_ft_day > 1.0 && kf_ft_day < 100.0)
  let kw_eff_mt = 4.0 *
    (kw_ft_day * kf_ft_day / (kw_ft_day.abs() + kf_ft_day)) /
    d_ft
  let exp_with_mt = 2.0 * @math.exp(kw_eff_mt * tau_day)
  assert_true(c_with_mt > c_no_mt + 0.05)
  assert_near_v3(c_with_mt, exp_with_mt, 3.0e-3)
}

///|
test "event-coupled water quality honors mid-step controls and Report Start > 0" {
  // Two symmetric reservoirs: RA (C=2.0 mg/L) via PA and RB (C=0.0 mg/L) via PB feeding J1 (Q=20 LPS).
  // Short pipes (10 m, D=200 mm -> travel time ~30 s) so J1 responds immediately to link status.
  // At 0:00..0:30 both open -> J1 = 1.0 mg/L. At 0:30 PB closes -> only RA supplies -> J1 = 2.0 mg/L BEFORE 1:00!
  // Also set Report Start = 1:00 so eps.snapshots only starts at 1:00, verifying quality integrates from t=0!
  let inp =
    #|[TITLE]
    #|Mid-step Event-Coupled Quality & Report Start Test
    #|[JUNCTIONS]
    #|J1 0.0 20.0
    #|[RESERVOIRS]
    #|RA 50.0
    #|RB 50.0
    #|[PIPES]
    #|PA RA J1 10.0 200.0 130.0 0.0 Open
    #|PB RB J1 10.0 200.0 130.0 0.0 Open
    #|[CONTROLS]
    #|LINK PB CLOSED AT TIME 0:30
    #|[QUALITY]
    #|RA 2.0
    #|RB 0.0
    #|J1 0.0
    #|[TIMES]
    #|Duration 2:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:02
    #|Report Timestep 1:00
    #|Report Start 1:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Chlorine mg/L
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let eps = net.solve_eps().unwrap()
  // Reporting grid: [1:00, 2:00] (2 snapshots), while hydraulic_steps includes t=0, 0:30, 1:00, 2:00!
  assert_eq(eps.snapshots.length(), 2)
  assert_eq(eps.snapshots[0].time_sec, 3600)
  assert_true(eps.hydraulic_steps.length() >= 4)
  assert_true(eps.summary.event_step_count >= 1)

  let q = net.solve_water_quality(eps).unwrap()
  assert_eq(q.snapshots.length(), 2)
  assert_eq(q.snapshots[0].time_sec, 3600)
  assert_eq(q.snapshots[1].time_sec, 7200)
  // Because PB closed at 0:30 (halfway through hour 0..1), by t=1:00 J1 MUST already be ~2.0 mg/L!
  // (Without hydraulic_steps coupling, it would have stayed 1.0 mg/L at t=1:00!)
  assert_near_v3(find_q_val(q.snapshots[0].node_values, "J1"), 2.0, 1.0e-3)
  assert_near_v3(find_q_val(q.snapshots[1].node_values, "J1"), 2.0, 1.0e-3)
}

///|
test "[RULES] live SETTING premise, mid-step clocktime trigger, and patterned-pump N-1 consistency" {
  // Rule 1 reduces pump speed setting to 0.75 at 0:30 (mid-hour);
  // Rule 2 inspects PUMP PMP1 SETTING < 0.80 at 1:00 and closes bypass pipe P_BYP!
  let inp =
    #|[TITLE]
    #|Live Rule SETTING Premise & Mid-Step Clocktime Rule
    #|[JUNCTIONS]
    #|J1 10.0 0.0
    #|J2 10.0 20.0
    #|[RESERVOIRS]
    #|R1 10.0
    #|[PIPES]
    #|P1 J1 J2 300.0 250.0 130.0 0.0 Open
    #|P_BYP J1 J2 400.0 200.0 130.0 0.0 Open
    #|[PUMPS]
    #|PMP1 R1 J1 HEAD PC1 SPEED 1.0 PATTERN SPAT
    #|[CURVES]
    #|PC1 30.0 40.0
    #|[PATTERNS]
    #|SPAT 1.0 1.0 1.0
    #|[RULES]
    #|RULE R_SLOWDOWN
    #|IF SYSTEM CLOCKTIME >= 12:30 AM
    #|THEN PUMP PMP1 SETTING IS 0.75
    #|PRIORITY 2
    #|
    #|RULE R_CLOSE_BYP_WHEN_SLOW
    #|IF PUMP PMP1 SETTING < 0.80
    #|THEN PIPE P_BYP STATUS IS CLOSED
    #|PRIORITY 3
    #|[TIMES]
    #|Duration 2:00
    #|Hydraulic Timestep 1:00
    #|Start Clocktime 12:00 AM
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let eps = net.solve_eps().unwrap()
  assert_true(eps.summary.all_converged && eps.summary.all_certified)
  assert_true(eps.summary.event_step_count >= 1) // 0:30 mid-hour [RULES] clocktime fired
  // At t=0 P_BYP is Open; at t=1:00 (after 0:30 set SETTING=0.75), R_CLOSE_BYP_WHEN_SLOW closes P_BYP!
  let mut byp_t0 = @epanet.Closed
  let mut byp_t1 = @epanet.Open
  for lr in eps.snapshots[0].links {
    if lr.id == "P_BYP" {
      byp_t0 = lr.status
    }
  }
  for lr in eps.snapshots[1].links {
    if lr.id == "P_BYP" {
      byp_t1 = lr.status
    }
  }
  assert_eq(byp_t0, @epanet.Open)
  assert_eq(byp_t1, @epanet.Closed)

  // Verify run_n1_contingency & run_fire_flow_analysis work cleanly with speed-patterned pump
  let n1 = net.run_n1_contingency(5.0).unwrap()
  assert_eq(n1.entries.length(), 2)
  let ff = net.run_fire_flow_analysis(5.0, 5.0, target_nodes=["J2"]).unwrap()
  assert_eq(ff.entries.length(), 1)
  assert_true(ff.entries[0].available_fire_flow > 0.0)
}

///|
test "large-scale 32x32 municipal grid (1025 nodes, 1985 links, active PRV) with cached MD Sparse LU" {
  let net = @epanet.load_benchmark("grid_32x32").unwrap()
  assert_eq(net.junctions.length(), 1024)
  assert_eq(net.pipes.length(), 1984)
  assert_eq(net.valves.length(), 1)
  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.converged)
  assert_true(snap.audit.certified)
  assert_true(snap.audit.max_mass_imbalance < 1.0e-7)
  assert_true(snap.audit.max_headloss_residual < 1.0e-6)
  assert_true(snap.audit.min_pressure > 10.0) // physically positive pressures across all 1,024 junctions!
  // Active PRV holds N_0_0 exactly at 60.0 m pressure (head = 70.0 m)
  let mut n00_p = 0.0
  for nd in snap.nodes {
    if nd.id == "N_0_0" {
      n00_p = nd.pressure
      break
    }
  }
  assert_near_v3(n00_p, 60.0, 1.0e-6)
  assert_near_v3(snap.audit.total_demand, 256.0, 1.0e-6)
}
