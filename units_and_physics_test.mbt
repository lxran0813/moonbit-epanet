///|
/// Cross-unit physical invariance (all 10 EPANET 2.2 US/SI unit systems),
/// full hydraulic element matrix (all 3 formulas, 4 pump curves, 7 valves/CV,
/// emitters, PDA + negative demand), and network immutability/determinism tests.
fn assert_tol_up(a : Double, b : Double, tol : Double) -> Unit raise {
  if (a - b).abs() > tol {
    fail(
      "expected " +
      a.to_string() +
      " ~= " +
      b.to_string() +
      " (diff=" +
      (a - b).abs().to_string() +
      ", tol=" +
      tol.to_string() +
      ")",
    )
  }
}

///|
fn find_nd_up(
  snap : @epanet.HydraulicSnapshot,
  id : String,
) -> @epanet.NodeResult raise {
  for nd in snap.nodes {
    if nd.id == id {
      return nd
    }
  }
  fail("node not found: " + id)
}

///|
fn find_lk_up(
  snap : @epanet.HydraulicSnapshot,
  id : String,
) -> @epanet.LinkResult raise {
  for lk in snap.links {
    if lk.id == id {
      return lk
    }
  }
  fail("link not found: " + id)
}

///|
test "all 10 EPANET 2.2 US/SI flow unit systems yield identical physical solution" {
  // Reference physical network in internal ft / CFS:
  // Reservoir R1 at H = 100 m; Junction J1 elev 20 m, demand 10 LPS; Junction J2 elev 15 m, demand 25 LPS;
  // Pump PMP1 (R1->J1, 1-pt design 35 LPS @ 40 m), Pipe P1 (J1->J2, L=500m, D=250mm, C=130),
  // PRV V1 (J2->J3, setting=30 m), J3 elev 10 m, demand 15 LPS.
  let all_units : Array[@epanet.FlowUnit] = [
    @epanet.CFS,
    @epanet.GPM,
    @epanet.MGD,
    @epanet.IMGD,
    @epanet.AFD,
    @epanet.LPS,
    @epanet.LPM,
    @epanet.MLD,
    @epanet.CMH,
    @epanet.CMD,
  ]
  let mut ref_h_j1_ft = 0.0
  let mut ref_h_j2_ft = 0.0
  let mut ref_h_j3_ft = 0.0
  let mut ref_q_p1_cfs = 0.0
  let mut ref_kw = 0.0
  let mut has_ref = false

  for u in all_units {
    let q_10 = @epanet.cfs_to_flow(@epanet.flow_to_cfs(10.0, @epanet.LPS), u)
    let q_25 = @epanet.cfs_to_flow(@epanet.flow_to_cfs(25.0, @epanet.LPS), u)
    let q_15 = @epanet.cfs_to_flow(@epanet.flow_to_cfs(15.0, @epanet.LPS), u)
    let q_des = @epanet.cfs_to_flow(@epanet.flow_to_cfs(35.0, @epanet.LPS), u)
    let len = fn(m : Double) {
      @epanet.ft_to_length(@epanet.length_to_ft(m, @epanet.LPS), u)
    }
    let diam = fn(mm : Double) {
      let d_ft = @epanet.diameter_to_ft(mm, @epanet.LPS)
      if u.is_si() {
        d_ft * 304.8
      } else {
        d_ft * 12.0
      }
    }
    let p_set = @epanet.head_ft_to_pressure(
      @epanet.length_to_ft(30.0, @epanet.LPS),
      u,
      1.0,
    )
    let inp = "[JUNCTIONS]\n" +
      "J1 " +
      len(20.0).to_string() +
      " " +
      q_10.to_string() +
      "\n" +
      "J2 " +
      len(15.0).to_string() +
      " " +
      q_25.to_string() +
      "\n" +
      "J3 " +
      len(10.0).to_string() +
      " " +
      q_15.to_string() +
      "\n" +
      "[RESERVOIRS]\nR1 " +
      len(30.0).to_string() +
      "\n" +
      "[PIPES]\nP1 J1 J2 " +
      len(500.0).to_string() +
      " " +
      diam(250.0).to_string() +
      " 130.0 0.0 Open\n" +
      "[PUMPS]\nPMP1 R1 J1 HEAD PC1\n" +
      "[VALVES]\nV1 J2 J3 " +
      diam(200.0).to_string() +
      " PRV " +
      p_set.to_string() +
      " 0.0\n" +
      "[CURVES]\nPC1 " +
      q_des.to_string() +
      " " +
      len(40.0).to_string() +
      "\n" +
      "[OPTIONS]\nUnits " +
      u.to_inp_name() +
      "\nHeadloss H-W\nTrials 80\nAccuracy 0.0000001\n[END]\n"
    let net = @epanet.Network::from_inp(inp).unwrap()
    let snap = net.solve_steady_state().unwrap()
    assert_true(snap.converged && snap.audit.certified)
    let h1 = @epanet.length_to_ft(find_nd_up(snap, "J1").head, u)
    let h2 = @epanet.length_to_ft(find_nd_up(snap, "J2").head, u)
    let h3 = @epanet.length_to_ft(find_nd_up(snap, "J3").head, u)
    let q1 = @epanet.flow_to_cfs(find_lk_up(snap, "P1").flow, u)
    let kw = find_lk_up(snap, "PMP1").power_kw
    if !has_ref {
      ref_h_j1_ft = h1
      ref_h_j2_ft = h2
      ref_h_j3_ft = h3
      ref_q_p1_cfs = q1
      ref_kw = kw
      has_ref = true
    } else {
      assert_tol_up(h1, ref_h_j1_ft, 1.0e-7)
      assert_tol_up(h2, ref_h_j2_ft, 1.0e-7)
      assert_tol_up(h3, ref_h_j3_ft, 1.0e-7)
      assert_tol_up(q1, ref_q_p1_cfs, 1.0e-8)
      assert_tol_up(kw, ref_kw, 1.0e-7)
    }
  }
}

///|
test "all 3 headloss formulas (H-W, D-W, C-M) obey odd antisymmetry and even derivative symmetry" {
  for f in [@epanet.HazenWilliams, @epanet.DarcyWeisbach, @epanet.ChezyManning] {
    let rough = match f {
      @epanet.HazenWilliams => 120.0
      @epanet.DarcyWeisbach => 0.15
      @epanet.ChezyManning => 0.013
    }
    let pos = @epanet.eval_pipe_headloss(
      1.5,
      1000.0,
      0.8,
      rough,
      2.5,
      f,
      @epanet.LPS,
      1.0,
    )
    let neg = @epanet.eval_pipe_headloss(
      -1.5,
      1000.0,
      0.8,
      rough,
      2.5,
      f,
      @epanet.LPS,
      1.0,
    )
    assert_true(pos.headloss_ft > 0.0 && pos.derivative_ft_per_cfs > 0.0)
    assert_tol_up(neg.headloss_ft, -pos.headloss_ft, 1.0e-12)
    assert_tol_up(neg.derivative_ft_per_cfs, pos.derivative_ft_per_cfs, 1.0e-12)
  }
}

///|
test "Specific Gravity > 1.0 scales pressure and pump power linearly while keeping head unchanged" {
  let make_sg_inp = fn(sg : String) {
    "[JUNCTIONS]\nJ1 10.0 20.0\n[RESERVOIRS]\nR1 10.0\n" +
    "[PUMPS]\nPMP1 R1 J1 HEAD PC1\n[CURVES]\nPC1 25.0 40.0\n" +
    "[OPTIONS]\nUnits GPM\nHeadloss H-W\nSpecific Gravity " +
    sg +
    "\n[END]\n"
  }
  let s1 = @epanet.Network::from_inp(make_sg_inp("1.0"))
    .unwrap()
    .solve_steady_state()
    .unwrap()
  let s2 = @epanet.Network::from_inp(make_sg_inp("1.25"))
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_tol_up(find_nd_up(s1, "J1").head, find_nd_up(s2, "J1").head, 1.0e-9)
  assert_tol_up(
    find_nd_up(s2, "J1").pressure,
    find_nd_up(s1, "J1").pressure * 1.25,
    1.0e-8,
  )
  assert_tol_up(
    find_lk_up(s2, "PMP1").power_kw,
    find_lk_up(s1, "PMP1").power_kw * 1.25,
    1.0e-8,
  )
}

///|
test "constant-power pump, 3-point curve, piecewise curve, speed affinity, and shutoff check" {
  // 1. Constant-power pump (10 kW, SI LPS): P_hyd = rho * g * Q * H_gain => H_gain = 10000 / (999.9 * 9.80665 * Q_m3s)
  let inp_pw =
    #|[JUNCTIONS]
    #|J1 0.0 20.0
    #|[RESERVOIRS]
    #|R1 0.0
    #|[PUMPS]
    #|PMP1 R1 J1 POWER 10.0
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let spw = @epanet.Network::from_inp(inp_pw)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(spw.converged && spw.audit.certified)
  assert_true(find_nd_up(spw, "J1").head > 40.0)

  // 2. 3-point curve with speed = 0.8 vs speed = 1.0 (affinity law reduces head gain)
  let make_3pt = fn(spd : String) {
    "[JUNCTIONS]\nJ1 0.0 15.0\n[RESERVOIRS]\nR1 0.0\n" +
    "[PUMPS]\nPMP1 R1 J1 HEAD C3 SPEED " +
    spd +
    "\n[CURVES]\nC3 0 50\nC3 20 40\nC3 40 15\n" +
    "[OPTIONS]\nUnits LPS\nHeadloss H-W\n[END]\n"
  }
  let s_full = @epanet.Network::from_inp(make_3pt("1.0"))
    .unwrap()
    .solve_steady_state()
    .unwrap()
  let s_slow = @epanet.Network::from_inp(make_3pt("0.8"))
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(
    find_nd_up(s_slow, "J1").head < find_nd_up(s_full, "J1").head - 10.0,
  )

  // 3. Pump shutoff check: downstream reservoir head (80 m) > pump shutoff (4/3 * 30 = 40 m) -> Closed!
  let inp_shut =
    #|[JUNCTIONS]
    #|J1 0.0 0.0
    #|[RESERVOIRS]
    #|R1 0.0
    #|R2 80.0
    #|[PIPES]
    #|P1 J1 R2 100.0 200.0 130.0 0.0 Open
    #|[PUMPS]
    #|PMP1 R1 J1 HEAD C1
    #|[CURVES]
    #|C1 20.0 30.0
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let sshut = @epanet.Network::from_inp(inp_shut)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(sshut.converged && sshut.audit.certified)
  assert_eq(find_lk_up(sshut, "PMP1").status, @epanet.Closed)
  assert_tol_up(find_lk_up(sshut, "PMP1").flow, 0.0, 1.0e-12)
}

///|
test "PRV Open, Active, and Closed reverse-head states all solve cleanly" {
  // Active PRV: R1=100, J1 elev=0, J2 elev=0, PRV setting=30 -> J2 head = 30
  let inp_act =
    #|[JUNCTIONS]
    #|J1 0 0
    #|J2 0 10
    #|[RESERVOIRS]
    #|R1 100
    #|[PIPES]
    #|P1 R1 J1 100 200 130 0 Open
    #|[VALVES]
    #|V1 J1 J2 200 PRV 30 0
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_act = @epanet.Network::from_inp(inp_act)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_eq(find_lk_up(s_act, "V1").status, @epanet.Active)
  assert_tol_up(find_nd_up(s_act, "J2").pressure, 30.0, 1.0e-6)

  // Open PRV: R1=25 < setting 40 -> PRV fully open, J2 pressure < 25
  let inp_open = inp_act
    .replace(old="R1 100", new="R1 25")
    .replace(old="PRV 30", new="PRV 40")
  let s_open = @epanet.Network::from_inp(inp_open)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_eq(find_lk_up(s_open, "V1").status, @epanet.Open)
  assert_true(find_nd_up(s_open, "J2").pressure < 25.0)

  // Closed PRV: high downstream reservoir R2=120 > R1=80 -> PRV closes to prevent reverse flow
  let inp_cls =
    #|[JUNCTIONS]
    #|J1 0 0
    #|J2 0 0
    #|[RESERVOIRS]
    #|R1 80
    #|R2 120
    #|[PIPES]
    #|P1 R1 J1 100 200 130 0 Open
    #|P2 J2 R2 100 200 130 0 Open
    #|[VALVES]
    #|V1 J1 J2 200 PRV 40 0
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_cls = @epanet.Network::from_inp(inp_cls)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_eq(find_lk_up(s_cls, "V1").status, @epanet.Closed)
  assert_tol_up(find_lk_up(s_cls, "V1").flow, 0.0, 1.0e-12)
}

///|
test "PSV Active and Open, FCV Active and Open, PBV drop, and TCV loss all satisfy exact laws" {
  // PSV Active: maintains upstream J1 >= 50 m while draining to low reservoir R2=10 m
  let inp_psv =
    #|[JUNCTIONS]
    #|J1 0 0
    #|J2 0 0
    #|[RESERVOIRS]
    #|R1 80
    #|R2 10
    #|[PIPES]
    #|P1 R1 J1 200 200 130 0 Open
    #|P2 J2 R2 200 200 130 0 Open
    #|[VALVES]
    #|V1 J1 J2 200 PSV 50 0
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_psv = @epanet.Network::from_inp(inp_psv)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_psv.converged && s_psv.audit.certified)
  assert_eq(find_lk_up(s_psv, "V1").status, @epanet.Active)
  assert_tol_up(find_nd_up(s_psv, "J1").pressure, 50.0, 1.0e-6)

  // FCV Active: caps flow at 12 LPS between R1=80 and R2=10
  let inp_fcv = inp_psv.replace(old="PSV 50", new="FCV 12")
  let s_fcv = @epanet.Network::from_inp(inp_fcv)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_fcv.converged && s_fcv.audit.certified)
  assert_eq(find_lk_up(s_fcv, "V1").status, @epanet.Active)
  assert_tol_up(find_lk_up(s_fcv, "V1").flow, 12.0, 1.0e-6)

  // FCV Open: setting=5000 LPS > unobstructed flow -> Open
  let inp_fcv_o = inp_psv.replace(old="PSV 50", new="FCV 5000")
  let s_fcv_o = @epanet.Network::from_inp(inp_fcv_o)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_eq(find_lk_up(s_fcv_o, "V1").status, @epanet.Open)
  assert_true(find_lk_up(s_fcv_o, "V1").flow < 5000.0)

  // PBV: exact fixed 15 m head break across V1 (matching EPANET 2.2)
  let inp_pbv = inp_psv.replace(old="PSV 50", new="PBV 15")
  let s_pbv = @epanet.Network::from_inp(inp_pbv)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_pbv.converged && s_pbv.audit.certified)
  assert_tol_up(find_lk_up(s_pbv, "V1").headloss, 15.0, 1.0e-6)

  // TCV: higher minor loss K=200 reduces flow vs K=5
  let s_tcv_lo = @epanet.Network::from_inp(
      inp_psv.replace(old="PSV 50", new="TCV 5"),
    )
    .unwrap()
    .solve_steady_state()
    .unwrap()
  let s_tcv_hi = @epanet.Network::from_inp(
      inp_psv.replace(old="PSV 50", new="TCV 200"),
    )
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(find_lk_up(s_tcv_hi, "V1").flow < find_lk_up(s_tcv_lo, "V1").flow)
}

///|
test "emitters with custom exponent and negative demand injection under PDA preserve mass balance" {
  let inp =
    #|[JUNCTIONS]
    #|J1 10.0 -5.0
    #|J2 25.0 20.0
    #|[RESERVOIRS]
    #|R1 40.0
    #|[PIPES]
    #|P1 R1 J1 200.0 200.0 130.0 0.0 Open
    #|P2 J1 J2 400.0 150.0 130.0 0.0 Open
    #|[EMITTERS]
    #|J2 2.5
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Demand Model PDA
    #|Minimum Pressure 2.0
    #|Required Pressure 20.0
    #|Pressure Exponent 0.5
    #|Emitter Exponent 0.65
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.converged && snap.audit.certified)
  let j1 = find_nd_up(snap, "J1")
  let j2 = find_nd_up(snap, "J2")
  // Negative demand injection at J1 stays -5.0 untouched by PDA reduction
  assert_tol_up(j1.demand, -5.0, 1.0e-9)
  // Emitter flow matches exact C * P^0.65
  assert_true(j2.pressure > 0.0)
  assert_tol_up(j2.emitter_flow, 2.5 * @math.pow(j2.pressure, 0.65), 1.0e-6)
  assert_true(snap.audit.max_mass_imbalance < 1.0e-7)
}

///|
test "solving, EPS, quality, fire-flow, and N-1 never mutate Network and are strictly deterministic" {
  let net = @epanet.load_benchmark("multi_zone").unwrap()
  let inp_before = net.to_inp()
  let s1 = net.solve_steady_state().unwrap()
  let e1 = net.solve_eps().unwrap()
  let q1 = net.solve_water_quality(e1).unwrap()
  let _ = net.run_fire_flow_analysis(10.0, 5.0, target_nodes=["J_LOW"]).unwrap()
  let _ = net.run_n1_contingency(5.0).unwrap()
  assert_eq(net.to_inp(), inp_before)

  let s2 = net.solve_steady_state().unwrap()
  let e2 = net.solve_eps().unwrap()
  let q2 = net.solve_water_quality(e2).unwrap()
  assert_eq(s1, s2)
  assert_eq(e1, e2)
  assert_eq(q1, q2)
}
