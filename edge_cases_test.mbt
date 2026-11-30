///|
test "valve transitions: PRV open fallback, PRV reverse close, PSV active, FCV open fallback, TCV loss" {
  // 1. PRV switches to OPEN when upstream head is below setting (setting=80 m, R1=50 m)
  let prv_open_inp =
    #|[JUNCTIONS]
    #|J1 0 0
    #|J2 0 10
    #|[RESERVOIRS]
    #|R1 50
    #|[PIPES]
    #|P1 R1 J1 200 200 130 0 Open
    #|[VALVES]
    #|V1 J1 J2 200 PRV 80.0 0.2
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_po = @epanet.Network::from_inp(prv_open_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_po.audit.certified)
  assert_eq(find_link(s_po, "V1").status, @epanet.Open)
  assert_true(find_node(s_po, "J2").pressure < 50.0)

  // 2. PRV closes to prevent reverse flow when downstream reservoir is higher than upstream
  let prv_rev_inp =
    #|[JUNCTIONS]
    #|J1 0 5
    #|J2 0 5
    #|[RESERVOIRS]
    #|R_LOW 30
    #|R_HIGH 90
    #|[PIPES]
    #|P1 R_LOW J1 100 200 130 0 Open
    #|P2 R_HIGH J2 100 200 130 0 Open
    #|[VALVES]
    #|V1 J1 J2 200 PRV 40.0 0.2
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_pr = @epanet.Network::from_inp(prv_rev_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_pr.audit.certified)
  assert_eq(find_link(s_pr, "V1").status, @epanet.Closed)
  assert_approx(find_link(s_pr, "V1").flow, 0.0, 1.0e-12)

  // 3. PSV actively sustains upstream pressure at 45 m while discharging to low reservoir
  let psv_inp =
    #|[JUNCTIONS]
    #|J1 0 10
    #|J2 0 0
    #|[RESERVOIRS]
    #|R_HI 80
    #|R_LO 10
    #|[PIPES]
    #|P1 R_HI J1 400 200 130 0 Open
    #|P2 J2 R_LO 400 200 130 0 Open
    #|[VALVES]
    #|V_PSV J1 J2 200 PSV 45.0 0.2
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_psv = @epanet.Network::from_inp(psv_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_psv.audit.certified)
  assert_eq(find_link(s_psv, "V_PSV").status, @epanet.Active)
  assert_approx(find_node(s_psv, "J1").pressure, 45.0, 1.0e-5)
  assert_true(find_link(s_psv, "V_PSV").flow > 0.0)

  // 4. FCV falls back to OPEN when setting exceeds network capacity (setting=500 LPS, demand=10 LPS)
  let fcv_open_inp =
    #|[JUNCTIONS]
    #|J1 0 0
    #|J2 0 10
    #|[RESERVOIRS]
    #|R1 50
    #|[PIPES]
    #|P1 R1 J1 300 200 130 0 Open
    #|[VALVES]
    #|V_FCV J1 J2 200 FCV 500.0 0.2
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_fo = @epanet.Network::from_inp(fcv_open_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_fo.audit.certified)
  assert_eq(find_link(s_fo, "V_FCV").status, @epanet.Open)
  assert_approx(find_link(s_fo, "V_FCV").flow, 10.0, 1.0e-6)

  // 5. TCV produces exact minor loss K * v^2 / (2g)
  let tcv_inp =
    #|[JUNCTIONS]
    #|J1 0 0
    #|J2 0 20
    #|[RESERVOIRS]
    #|R1 50
    #|[PIPES]
    #|P1 R1 J1 100 200 130 0 Open
    #|[VALVES]
    #|V_TCV J1 J2 200 TCV 10.0 0.0
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_tcv = @epanet.Network::from_inp(tcv_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_tcv.audit.certified)
  let lk_tcv = find_link(s_tcv, "V_TCV")
  // D=0.2m, A=0.0314159 m^2, Q=0.02 m^3/s -> v=0.63662 m/s, h = 10 * v^2 / (2 * 9.80665)
  let area_m2 = 0.25 * @math.PI * 0.2 * 0.2
  let v_m = 0.02 / area_m2
  let g_m = @epanet.GRAVITY_FT_S2 * @epanet.METER_PER_FT
  let expected_hl = 10.0 * v_m * v_m / (2.0 * g_m)
  assert_approx(lk_tcv.headloss, expected_hl, 1.0e-4)
}

///|
test "pumps: constant-power pump, 4-point piecewise curve, and shutoff check" {
  // 1. Constant power pump (25 kW in SI LPS) lifting water from R1 (0 m) to J1 (40 m, 30 LPS)
  let pw_inp =
    #|[JUNCTIONS]
    #|J1 0 30
    #|J_P 0 0
    #|[RESERVOIRS]
    #|R1 0
    #|[PUMPS]
    #|PMP1 R1 J_P POWER 25
    #|[PIPES]
    #|P1 J_P J1 300 200 130 0 Open
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_pw = @epanet.Network::from_inp(pw_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_pw.audit.certified)
  let pm = find_link(s_pw, "PMP1")
  assert_approx(pm.flow, 30.0, 1.0e-5)
  // Added head = P / (gamma * Q) = 25000 W / (9806.65 * 0.03) ~ 85 m
  assert_true(-pm.headloss > 75.0 && -pm.headloss < 95.0)
  assert_true(pm.power_kw > 25.0) // wire power = shaft/efficiency

  // 2. 4-point piecewise pump curve
  let pw4_inp =
    #|[JUNCTIONS]
    #|J1 0 0
    #|J2 20 60
    #|[RESERVOIRS]
    #|R1 10
    #|[PUMPS]
    #|PMP4 R1 J1 HEAD C4
    #|[PIPES]
    #|P1 J1 J2 400 250 130 0 Open
    #|[CURVES]
    #|C4 0 80
    #|C4 40 72
    #|C4 80 56
    #|C4 120 20
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_4 = @epanet.Network::from_inp(pw4_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_4.audit.certified)
  // At Q=60 LPS, piecewise linear midpoint between (40,72) and (80,56) is exactly H=64 m
  assert_approx(-find_link(s_4, "PMP4").headloss, 64.0, 1.0e-5)

  // 3. Pump shutoff check: downstream reservoir exceeds shutoff head -> pump closes automatically
  let shut_inp =
    #|[JUNCTIONS]
    #|J1 0 10
    #|[RESERVOIRS]
    #|R_SRC 0
    #|R_HI 200
    #|[PUMPS]
    #|PMP_S R_SRC J1 HEAD CS
    #|[PIPES]
    #|P1 R_HI J1 100 300 130 0 Open
    #|[CURVES]
    #|CS 50 50
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_sh = @epanet.Network::from_inp(shut_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_sh.audit.certified)
  assert_eq(find_link(s_sh, "PMP_S").status, @epanet.Closed)
  assert_approx(find_link(s_sh, "PMP_S").flow, 0.0, 1.0e-12)
}

///|
test "chezy-manning and laminar/transitional darcy-weisbach full network solves" {
  // Chezy-Manning looped network
  let cm_inp =
    #|[JUNCTIONS]
    #|J1 0 1.5
    #|J2 0 1.0
    #|[RESERVOIRS]
    #|R1 50
    #|[PIPES]
    #|P1 R1 J1 500 12 0.013 0 Open
    #|P2 R1 J2 600 10 0.013 0 Open
    #|P3 J1 J2 400 8  0.013 0 Open
    #|[OPTIONS]
    #|Units CFS
    #|Headloss C-M
    #|Accuracy 0.0000001
    #|[END]
  let s_cm = @epanet.Network::from_inp(cm_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_cm.converged)
  assert_true(s_cm.audit.certified)
  assert_approx(s_cm.audit.total_supply, 2.5, 1.0e-6)

  // Laminar Darcy-Weisbach exact Hagen-Poiseuille check:
  // D = 200 mm (0.2 m), Q = 0.05 LPS -> v = 0.00005 / 0.0314159 = 0.00159 m/s, Re ~ 311 < 2000
  let lam_inp =
    #|[JUNCTIONS]
    #|J1 0 0.05
    #|[RESERVOIRS]
    #|R1 50
    #|[PIPES]
    #|P1 R1 J1 500 200 0.1 0 Open
    #|[OPTIONS]
    #|Units LPS
    #|Headloss D-W
    #|Accuracy 0.00000001
    #|[END]
  let s_lam = @epanet.Network::from_inp(lam_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_lam.audit.certified)
  let lk = find_link(s_lam, "P1")
  let d_ft = @epanet.diameter_to_ft(200.0, @epanet.LPS)
  let l_ft = @epanet.length_to_ft(500.0, @epanet.LPS)
  let q_cfs = @epanet.flow_to_cfs(0.05, @epanet.LPS)
  let expected_hl_ft = 128.0 *
    @epanet.WATER_VISCOSITY_FT2S *
    l_ft *
    q_cfs /
    (@math.PI * @epanet.GRAVITY_FT_S2 * @math.pow(d_ft, 4.0))
  assert_approx(
    lk.headloss,
    @epanet.ft_to_length(expected_hl_ft, @epanet.LPS),
    1.0e-7,
  )
}

///|
test "audit detects negative pressures and EPS honors time controls and reservoir patterns" {
  // High-elevation junction creates negative pressure flagged by audit certificate
  let neg_inp =
    #|[JUNCTIONS]
    #|J_HIGH 120 10
    #|[RESERVOIRS]
    #|R1 100
    #|[PIPES]
    #|P1 R1 J_HIGH 100 200 130 0 Open
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_neg = @epanet.Network::from_inp(neg_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_neg.audit.certified)
  assert_eq(s_neg.audit.negative_pressure_nodes, ["J_HIGH"])
  assert_true(s_neg.audit.min_pressure < -20.0)

  // EPS with reservoir head pattern + AT TIME control closing a parallel pipe at t=2h
  let eps_inp =
    #|[JUNCTIONS]
    #|J1 10 20
    #|[RESERVOIRS]
    #|R1 60 HPAT
    #|[PIPES]
    #|P1 R1 J1 500 200 130 0 Open
    #|P2 R1 J1 500 200 130 0 Open
    #|[PATTERNS]
    #|HPAT 1.0 1.1 1.2 1.0
    #|[CONTROLS]
    #|LINK P2 CLOSED AT TIME 2:00
    #|LINK P2 OPEN AT TIME 3:00
    #|[TIMES]
    #|Duration 3:00
    #|Hydraulic Timestep 1:00
    #|Pattern Timestep 1:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let eps = @epanet.Network::from_inp(eps_inp).unwrap().solve_eps().unwrap()
  assert_eq(eps.snapshots.length(), 4)
  assert_true(eps.summary.all_certified)
  // Reservoir head follows HPAT: 60, 66, 72, 60
  assert_approx(find_node(eps.snapshots[0], "R1").head, 60.0, 1.0e-8)
  assert_approx(find_node(eps.snapshots[1], "R1").head, 66.0, 1.0e-8)
  assert_approx(find_node(eps.snapshots[2], "R1").head, 72.0, 1.0e-8)
  assert_approx(find_node(eps.snapshots[3], "R1").head, 60.0, 1.0e-8)
  // Pipe P2 closed at t=2h (snapshot[2]), reopened at t=3h (snapshot[3])
  assert_eq(find_link(eps.snapshots[1], "P2").status, @epanet.Open)
  assert_eq(find_link(eps.snapshots[2], "P2").status, @epanet.Closed)
  assert_eq(find_link(eps.snapshots[3], "P2").status, @epanet.Open)
}

///|
test "linear solver accuracy and singular matrix detection" {
  // 3x3 well-conditioned system:
  // 2x + y - z = 8
  // -3x - y + 2z = -11
  // -2x + y + 2z = -3
  // Exact solution: x = 2, y = 3, z = -1
  let a = [2.0, 1.0, -1.0, -3.0, -1.0, 2.0, -2.0, 1.0, 2.0]
  let b = [8.0, -11.0, -3.0]
  let x = @epanet.solve_linear_system(3, a, b, 1).unwrap()
  assert_approx(x[0], 2.0, 1.0e-12)
  assert_approx(x[1], 3.0, 1.0e-12)
  assert_approx(x[2], -1.0, 1.0e-12)

  // Singular matrix rejected explicitly
  let sing = [1.0, 2.0, 2.0, 4.0]
  let res = @epanet.solve_linear_system(2, sing, [3.0, 6.0], 5)
  assert_true(res is Err(@epanet.SingularMatrix(5, _)))
}

///|
test "validator and parser edge error diagnostics" {
  // Invalid tank levels (init > max)
  let bad_tank =
    #|[TANKS]
    #|T1 100 60 10 50 20 0
    #|[END]
  let nt = @epanet.Network::from_inp(bad_tank).unwrap()
  assert_true(
    nt.validate() is Err(@epanet.ValidationError("INVALID_TANK_LEVELS", _)),
  )

  // Self-loop pipe
  let self_loop =
    #|[RESERVOIRS]
    #|R1 100
    #|[PIPES]
    #|P1 R1 R1 100 200 130 0 Open
    #|[END]
  let ns = @epanet.Network::from_inp(self_loop).unwrap()
  assert_true(ns.validate() is Err(@epanet.ValidationError("SELF_LOOP", _)))

  // Unknown pump curve
  let bad_curve =
    #|[JUNCTIONS]
    #|J1 0 10
    #|[RESERVOIRS]
    #|R1 50
    #|[PUMPS]
    #|PMP R1 J1 HEAD MISSING_CURVE
    #|[END]
  let nc = @epanet.Network::from_inp(bad_curve).unwrap()
  assert_true(nc.validate() is Err(@epanet.ValidationError("UNKNOWN_CURVE", _)))

  // Unknown trace node
  let bad_trace =
    #|[RESERVOIRS]
    #|R1 50
    #|[OPTIONS]
    #|Quality Trace NO_SUCH_NODE
    #|[END]
  let ntr = @epanet.Network::from_inp(bad_trace).unwrap()
  assert_true(
    ntr.validate() is Err(@epanet.ValidationError("UNKNOWN_TRACE_NODE", _)),
  )

  // Non-monotonic pump curve
  let bad_mono =
    #|[JUNCTIONS]
    #|J1 0 10
    #|[RESERVOIRS]
    #|R1 50
    #|[PUMPS]
    #|PMP R1 J1 HEAD BAD_C
    #|[CURVES]
    #|BAD_C 0 50
    #|BAD_C 10 60
    #|[END]
  let nm = @epanet.Network::from_inp(bad_mono).unwrap()
  assert_true(
    nm.validate() is Err(@epanet.ValidationError("INVALID_PUMP_CURVE", _)),
  )
}

///|
test "svg renderer fallback layout without coordinates and xml escaping" {
  // Hanoi benchmark has no [COORDINATES] section -> deterministic circular layout
  let hanoi = @epanet.load_benchmark("hanoi").unwrap()
  let snap = hanoi.solve_steady_state().unwrap()
  let svg = @epanet.render_hydraulic_svg(hanoi, snap, width=800, height=600)
  assert_true(svg.has_prefix("<svg "))
  assert_true(svg.has_suffix("</svg>\n"))
  assert_true(svg.contains("Fujiwara &amp; Khang"))
  assert_true(svg.contains("CERTIFIED"))
}

///|
test "water quality handles tank mixing and flow reversal cleanly" {
  // Tank fills during hours 0-2 (reservoir head high) and drains during hours 2-4 (reservoir head low)
  let rev_inp =
    #|[JUNCTIONS]
    #|J1 0 5
    #|[RESERVOIRS]
    #|R1 50 RPAT
    #|[TANKS]
    #|T1 0 40 10 60 15 0
    #|[PIPES]
    #|P_R R1 J1 200 250 130 0 Open
    #|P_T J1 T1 200 250 130 0 Open
    #|[PATTERNS]
    #|RPAT 1.4 1.4 0.5 0.5
    #|[QUALITY]
    #|R1 2.0
    #|T1 0.2
    #|J1 0.5
    #|[REACTIONS]
    #|Global Bulk -0.5
    #|[TIMES]
    #|Duration 4:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:05
    #|Pattern Timestep 1:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Chlorine
    #|[END]
  let net = @epanet.Network::from_inp(rev_inp).unwrap()
  let eps = net.solve_eps().unwrap()
  assert_true(eps.summary.all_certified)
  // Verify pipe P_T reverses flow between t=0 (filling tank, flow > 0) and t=2h (draining tank, flow < 0)
  assert_true(find_link(eps.snapshots[0], "P_T").flow > 0.0)
  assert_true(find_link(eps.snapshots[2], "P_T").flow < 0.0)
  let q = net.solve_water_quality(eps).unwrap()
  assert_eq(q.snapshots.length(), 5)
  assert_true(q.min_node_value >= 0.0 && q.max_node_value <= 2.0001)
}
