///|
/// Comprehensive parser diagnostics, validator error-code coverage, syntax edge cases,
/// water-quality reversal/overflow/multi-source boundary tests, and snapshot diff error contracts.
fn assert_tol_bd(a : Double, b : Double, tol : Double) -> Unit raise {
  if (a - b).abs() > tol {
    fail(
      "expected " +
      a.to_string() +
      " ~= " +
      b.to_string() +
      " (diff=" +
      (a - b).abs().to_string() +
      ")",
    )
  }
}

///|
fn qval_bd(pairs : Array[(String, Double)], id : String) -> Double raise {
  for p in pairs {
    if p.0 == id {
      return p.1
    }
  }
  fail("missing node quality: " + id)
}

///|
test "parser rejects NaN, Infinity, bad numbers, and reports exact 1-based line numbers" {
  let bad_nan = "[JUNCTIONS]\nJ1 NaN 10\n[RESERVOIRS]\nR1 50\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(bad_nan) is Err(ParseError(2, "JUNCTIONS", _)),
  )

  let bad_inf = "[JUNCTIONS]\nJ1 0 10\n[RESERVOIRS]\nR1 Infinity\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(bad_inf) is Err(ParseError(4, "RESERVOIRS", _)),
  )

  let bad_unit = "[OPTIONS]\nUnits GALLONS\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(bad_unit) is Err(ParseError(2, "OPTIONS", _)),
  )

  let bad_hl = "[OPTIONS]\nHeadloss BERNOULLI\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(bad_hl) is Err(ParseError(2, "OPTIONS", _)),
  )

  let bad_dm = "[OPTIONS]\nDemand Model HYBRID\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(bad_dm) is Err(ParseError(2, "OPTIONS", _)),
  )

  let bad_stat = "[TIMES]\nStatistic MEDIAN\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(bad_stat) is Err(ParseError(2, "TIMES", _)),
  )

  let bad_mix = "[MIXING]\nT1 2COMP 1.5\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(bad_mix) is Err(ParseError(2, "MIXING", _)),
  )

  let bad_src = "[SOURCES]\nJ1 UNKNOWN 1.0\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(bad_src) is Err(ParseError(2, "SOURCES", _)),
  )

  let bad_rule = "[RULES]\nIF TANK T1 LEVEL > 5\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(bad_rule) is Err(ParseError(2, "RULES", _)),
  )

  let bad_valve = "[VALVES]\nV1 J1 J2 200 BOGUS 10 0\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(bad_valve) is Err(ParseError(2, "VALVES", _)),
  )
}

///|
test "validator catches every invalid option bound, duplicate ID, self-loop, and missing reference" {
  let base = @epanet.load_benchmark("two_loop").unwrap()
  assert_true(base.validate() is Ok(_))

  // No reservoir or tank
  let no_src = { ..base, reservoirs: [], tanks: [], }
  assert_true(no_src.validate() is Err(ValidationError("NO_HEAD_SOURCE", _)))

  // Option bounds
  assert_true(
    { ..base, options: { ..base.options, specific_gravity: -1.0, }, }.validate()
    is Err(ValidationError("INVALID_SG", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, viscosity: 0.0, }, }.validate()
    is Err(ValidationError("INVALID_VISCOSITY", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, accuracy: 0.0, }, }.validate()
    is Err(ValidationError("INVALID_ACCURACY", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, trials: 0, }, }.validate()
    is Err(ValidationError("INVALID_TRIALS", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, head_error: -0.1, }, }.validate()
    is Err(ValidationError("INVALID_HEADERROR", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, flow_change: -0.1, }, }.validate()
    is Err(ValidationError("INVALID_FLOWCHANGE", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, damp_limit: -0.1, }, }.validate()
    is Err(ValidationError("INVALID_DAMPLIMIT", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, check_freq: 0, }, }.validate()
    is Err(ValidationError("INVALID_CHECKFREQ", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, max_check: 0, }, }.validate()
    is Err(ValidationError("INVALID_MAXCHECK", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, diffusivity: -0.5, }, }.validate()
    is Err(ValidationError("INVALID_DIFFUSIVITY", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, quality_tolerance: -0.01, }, }.validate()
    is Err(ValidationError("INVALID_TOLERANCE", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, hydraulic_timestep_sec: 0, }, }.validate()
    is Err(ValidationError("INVALID_TIMESTEP", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, rule_timestep_sec: -10, }, }.validate()
    is Err(ValidationError("INVALID_RULE_TIMESTEP", _)),
  )
  assert_true(
    {
      ..base,
      options: {
        ..base.options,
        demand_model: @epanet.PDA,
        minimum_pressure: 20.0,
        required_pressure: 10.0,
      },
    }.validate()
    is Err(ValidationError("INVALID_PDA_PRESSURE", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, wall_reaction_order: 2.0, }, }.validate()
    is Err(ValidationError("INVALID_REACTION_ORDER", _)),
  )
  assert_true(
    { ..base, options: { ..base.options, limiting_potential: -1.0, }, }.validate()
    is Err(ValidationError("INVALID_LIMITING_POTENTIAL", _)),
  )
  assert_true(
    {
      ..base,
      options: { ..base.options, quality_mode: @epanet.Trace("NOPE"), },
    }.validate()
    is Err(ValidationError("UNKNOWN_TRACE_NODE", _)),
  )
}

///|
test "validator rejects duplicate node ID, self-loop pipe, disconnected island, and unknown control target" {
  let dup = "[JUNCTIONS]\nJ1 0 10\nJ1 0 20\n[RESERVOIRS]\nR1 50\n[PIPES]\nP1 R1 J1 100 200 130 0 Open\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(dup).unwrap().validate()
    is Err(ValidationError(_, _)),
  )

  let sloop = "[JUNCTIONS]\nJ1 0 10\n[RESERVOIRS]\nR1 50\n[PIPES]\nP1 R1 J1 100 200 130 0 Open\nP2 J1 J1 100 200 130 0 Open\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(sloop).unwrap().validate()
    is Err(ValidationError(_, _)),
  )

  let island = "[JUNCTIONS]\nJ1 0 10\nJ2 0 5\nJ3 0 5\n[RESERVOIRS]\nR1 50\n[PIPES]\nP1 R1 J1 100 200 130 0 Open\nP2 J2 J3 100 200 130 0 Open\n[END]\n"
  match @epanet.Network::from_inp(island).unwrap().validate() {
    Err(DisconnectedNetwork(nodes)) => {
      assert_eq(nodes.length(), 2)
      assert_true(nodes.contains("J2") && nodes.contains("J3"))
    }
    _ => fail("expected DisconnectedNetwork")
  }

  let bad_ctrl = "[JUNCTIONS]\nJ1 0 10\n[RESERVOIRS]\nR1 50\n[PIPES]\nP1 R1 J1 100 200 130 0 Open\n[CONTROLS]\nLINK P999 CLOSED AT TIME 1:00\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(bad_ctrl).unwrap().validate()
    is Err(ValidationError("UNKNOWN_CONTROL_LINK", _)),
  )
}

///|
test "parser handles case-insensitive keywords, CRLF, tabs, comments, metadata sections, and [STATUS] overrides" {
  let inp = "[title]\r\nCase & Metadata Test\r\n" +
    "[junctions]\r\nJ1\t10.0\t15.0 ; inline comment\r\n" +
    "[reservoirs]\r\nR1\t10.0\r\n" +
    "[pumps]\r\nPMP1\tR1\tJ1\thead\tPC1\r\n" +
    "[curves]\r\nPC1\t20.0\t35.0\r\n" +
    "[status]\r\nPMP1\t0.85\r\n" +
    "[tags]\r\nNODE\tJ1\tZONE_A\r\n" +
    "[labels]\r\n10 20 \"Pump Station\"\r\n" +
    "[backdrop]\r\nUNITS None\r\n" +
    "[report]\r\nStatus Yes\r\n" +
    "[options]\r\nunits lps\r\nheadloss h-w\r\n" +
    "[end]\r\n"
  let net = @epanet.Network::from_inp(inp).unwrap()
  assert_tol_bd(net.pumps[0].speed, 0.85, 1.0e-12)
  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.converged && snap.audit.certified)
}

///|
test "zero-demand hydrostatic network solves to exact uniform head and zero flow" {
  let inp =
    #|[JUNCTIONS]
    #|J1 10.0 0.0
    #|J2 25.0 0.0
    #|J3 5.0 0.0
    #|[RESERVOIRS]
    #|R1 65.0
    #|[PIPES]
    #|P1 R1 J1 300 200 130 0 Open
    #|P2 J1 J2 400 150 130 0 Open
    #|P3 J2 J3 250 150 130 0 Open
    #|P4 J1 J3 500 200 130 0 Open
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let snap = @epanet.Network::from_inp(inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(snap.converged && snap.audit.certified)
  for nd in snap.nodes {
    assert_tol_bd(nd.head, 65.0, 1.0e-7)
  }
  for lk in snap.links {
    assert_tol_bd(lk.flow, 0.0, 1.0e-6)
  }
}

///|
test "zero-duration EPS produces single snapshot at t=0 and valid statistics" {
  let net = @epanet.load_benchmark("two_loop").unwrap()
  let eps = net.solve_eps().unwrap()
  assert_eq(eps.snapshots.length(), 1)
  assert_eq(eps.hydraulic_steps.length(), 1)
  assert_eq(eps.snapshots[0].time_sec, 0)
  let st = @epanet.compute_eps_statistics(eps, @epanet.StatRange).unwrap()
  for nd in st.nodes {
    assert_tol_bd(nd.pressure, 0.0, 1.0e-12) // single snapshot -> range == 0
  }
}

///|
test "water quality pipe flow reversal transports tracer accurately in both directions" {
  // Hour 0..2: RA (H=60, C=2.0) feeds J1 (demand=20 LPS) while RB (H=40, C=0.5) is closed -> flow P_MID: J1 -> J2?
  // Simpler: RA(60, C=2.0) --P1-- J1(dem=15) --P2-- RB(H=50->70 via pattern, C=0.4).
  // At 0..2h RB head=50*0.8=40 < RA=60 => flow P2 goes J1 -> RB (J1 gets 2.0 from RA).
  // At 2..4h RB head=50*1.6=80 > RA=60 => flow P2 REVERSES RB -> J1 -> RA (J1 gets 0.4 from RB)!
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 15.0
    #|[RESERVOIRS]
    #|RA 60.0
    #|RB 50.0 HPAT
    #|[PIPES]
    #|P1 RA J1 30.0 200.0 130.0 0.0 Open
    #|P2 J1 RB 30.0 200.0 130.0 0.0 Open
    #|[PATTERNS]
    #|HPAT 0.8 0.8 1.6 1.6
    #|[QUALITY]
    #|RA 2.0
    #|RB 0.4
    #|J1 0.0
    #|[TIMES]
    #|Duration 4:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:02
    #|Pattern Timestep 1:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Chlorine mg/L
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let eps = net.solve_eps().unwrap()
  assert_true(eps.summary.all_converged && eps.summary.all_certified)
  // Verify P2 actually reversed flow between t=0 and t=2h!
  let mut q_p2_t0 = 0.0
  let mut q_p2_t2 = 0.0
  for lr in eps.snapshots[0].links {
    if lr.id == "P2" {
      q_p2_t0 = lr.flow
    }
  }
  for lr in eps.snapshots[2].links {
    if lr.id == "P2" {
      q_p2_t2 = lr.flow
    }
  }
  assert_true(q_p2_t0 > 0.0 && q_p2_t2 < 0.0)

  let q = net.solve_water_quality(eps).unwrap()
  // At t=1h (before reversal), J1 receives 2.0 mg/L from RA
  assert_tol_bd(qval_bd(q.snapshots[1].node_values, "J1"), 2.0, 1.0e-3)
  // At t=4h (after reversal), J1 receives 0.4 mg/L from RB
  assert_tol_bd(qval_bd(q.snapshots[4].node_values, "J1"), 0.4, 1.0e-3)
}

///|
test "3-reservoir asymmetric Trace obeys exact 100 percent partition of unity" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 200.0
    #|[RESERVOIRS]
    #|RA 90.0
    #|RB 88.0
    #|RC 86.0
    #|[PIPES]
    #|PA RA J1 200.0 200.0 130.0 0.0 Open
    #|PB RB J1 250.0 180.0 130.0 0.0 Open
    #|PC RC J1 300.0 160.0 130.0 0.0 Open
    #|[TIMES]
    #|Duration 2:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:02
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Trace RA
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let eps = net.solve_eps().unwrap()
  let ta = net
    .solve_water_quality(eps, mode_override=@epanet.Trace("RA"))
    .unwrap()
  let tb = net
    .solve_water_quality(eps, mode_override=@epanet.Trace("RB"))
    .unwrap()
  let tc = net
    .solve_water_quality(eps, mode_override=@epanet.Trace("RC"))
    .unwrap()
  let pa = qval_bd(ta.final_node_values, "J1")
  let pb = qval_bd(tb.final_node_values, "J1")
  let pc = qval_bd(tc.final_node_values, "J1")
  assert_true(pa > pb && pb > pc && pc > 0.0)
  assert_tol_bd(pa + pb + pc, 100.0, 1.0e-3)
}

///|
test "FIFO and LIFO tanks with Overflow YES remain bounded and physically ordered during spill" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 0.0
    #|[RESERVOIRS]
    #|R1 50.0
    #|[TANKS]
    #|T_F 20.0 4.8 1.0 5.0 6.0 0.0 * YES
    #|T_L 20.0 4.8 1.0 5.0 6.0 0.0 * YES
    #|[PIPES]
    #|P0 R1 J1 50.0 250.0 130.0 0.0 Open
    #|PF J1 T_F 50.0 200.0 130.0 0.0 Open
    #|PL J1 T_L 50.0 200.0 130.0 0.0 Open
    #|[QUALITY]
    #|R1 2.0
    #|J1 2.0
    #|T_F 0.0
    #|T_L 0.0
    #|[MIXING]
    #|T_F FIFO
    #|T_L LIFO
    #|[TIMES]
    #|Duration 3:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:05
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Chlorine mg/L
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let eps = net.solve_eps().unwrap()
  assert_true(eps.summary.all_converged && eps.summary.all_certified)
  // Both tanks stay clamped at max_level = 5.0 m (head = 25.0 m) while spilling
  for nd in eps.snapshots[3].nodes {
    if nd.id == "T_F" || nd.id == "T_L" {
      assert_tol_bd(nd.head, 25.0, 1.0e-5)
    }
  }
  let q = net.solve_water_quality(eps).unwrap()
  assert_true(q.min_node_value >= 0.0 && q.max_node_value <= 2.0001)
}

///|
test "ROUGHNESS CORRELATION produces distinct pipe wall decay across H-W, D-W, and C-M" {
  let make_rc = fn(hl : String, r_hi : String, r_lo : String) {
    "[JUNCTIONS]\nJ1 0 15\nJ2 0 15\n[RESERVOIRS]\nR1 80\n" +
    "[PIPES]\nP1 R1 J1 500 200 " +
    r_hi +
    " 0 Open\nP2 R1 J2 500 200 " +
    r_lo +
    " 0 Open\n" +
    "[QUALITY]\nR1 2.0\nJ1 2.0\nJ2 2.0\n" +
    "[REACTIONS]\nROUGHNESS CORRELATION -10.0\n" +
    "[TIMES]\nDuration 2:00\nHydraulic Timestep 1:00\nQuality Timestep 0:02\n" +
    "[OPTIONS]\nUnits LPS\nHeadloss " +
    hl +
    "\nQuality Chlorine mg/L\nDiffusivity 0.0\n[END]\n"
  }
  // H-W: lower C (80) is rougher => faster decay than smoother C (140) => C(J2) < C(J1)
  let nhw = @epanet.Network::from_inp(make_rc("H-W", "140", "80")).unwrap()
  let qhw = nhw.solve_water_quality(nhw.solve_eps().unwrap()).unwrap()
  assert_true(
    qval_bd(qhw.final_node_values, "J2") <
    qval_bd(qhw.final_node_values, "J1") - 0.01,
  )

  // C-M: higher n (0.020) is rougher => faster decay than smoother n (0.010) => C(J2) < C(J1)
  let ncm = @epanet.Network::from_inp(make_rc("C-M", "0.010", "0.020")).unwrap()
  let qcm = ncm.solve_water_quality(ncm.solve_eps().unwrap()).unwrap()
  assert_true(
    qval_bd(qcm.final_node_values, "J2") <
    qval_bd(qcm.final_node_values, "J1") - 0.001,
  )

  // D-W: higher eps (2.0 mm) is rougher => faster decay than smooth (0.02 mm) => C(J2) < C(J1)
  let ndw = @epanet.Network::from_inp(make_rc("D-W", "0.02", "2.0")).unwrap()
  let qdw = ndw.solve_water_quality(ndw.solve_eps().unwrap()).unwrap()
  assert_true(
    qval_bd(qdw.final_node_values, "J2") <
    qval_bd(qdw.final_node_values, "J1") - 0.01,
  )
}

///|
test "compare_snapshots rejects unit or topology mismatches and counts status transitions" {
  let s_cmh = @epanet.load_benchmark("two_loop")
    .unwrap()
    .solve_steady_state()
    .unwrap()
  let s_gpm = @epanet.load_benchmark("net1")
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(
    @epanet.compare_snapshots(s_cmh, s_gpm, 1.0, 1.0)
    is Err(IncompatibleSnapshots(_)),
  )

  // Closing P8 in candidate changes status count == 1
  let base_net = @epanet.load_benchmark("two_loop").unwrap()
  let ov = @epanet.SolveOverrides::none()
  for j in base_net.junctions {
    ov.demand_override_by_node[j.id] = base_net.junction_demand_at(j, 0)
  }
  ov.link_status_override["P8"] = @epanet.Closed
  let s_closed = base_net.solve_with_overrides(ov).unwrap()
  let diff = @epanet.compare_snapshots(s_cmh, s_closed, 1.0e-4, 1.0e-4).unwrap()
  assert_eq(diff.status_change_count, 1)
  assert_true(!diff.within_tolerance)
}
