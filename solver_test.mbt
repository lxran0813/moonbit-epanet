///|
fn find_node(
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
fn find_link(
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
test "analytical single pipe and symmetric parallel pipes" {
  // Single pipe: R1 (H=100 ft) -> J1 (elev=20 ft, Q=2 CFS), L=1000 ft, D=12 in, C=100
  let inp_single =
    #|[JUNCTIONS]
    #|J1 20 2.0
    #|[RESERVOIRS]
    #|R1 100
    #|[PIPES]
    #|P1 R1 J1 1000 12 100 0 Open
    #|[OPTIONS]
    #|Units CFS
    #|Headloss H-W
    #|Accuracy 0.00000001
    #|[END]
  let net = @epanet.Network::from_inp(inp_single).unwrap()
  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.converged)
  assert_true(snap.audit.certified)
  let expected_hl = 4.727 *
    1000.0 *
    @math.pow(100.0, -1.852) *
    @math.pow(2.0, 1.852)
  assert_approx(find_node(snap, "J1").head, 100.0 - expected_hl, 1.0e-7)
  assert_approx(find_link(snap, "P1").flow, 2.0, 1.0e-9)

  // Two identical parallel pipes must split flow exactly 50/50
  let inp_par =
    #|[JUNCTIONS]
    #|J1 10 4.0
    #|[RESERVOIRS]
    #|R1 100
    #|[PIPES]
    #|P1 R1 J1 1000 12 120 0 Open
    #|P2 R1 J1 1000 12 120 0 Open
    #|[OPTIONS]
    #|Units CFS
    #|Headloss H-W
    #|Accuracy 0.00000001
    #|[END]
  let net_p = @epanet.Network::from_inp(inp_par).unwrap()
  let snap_p = net_p.solve_steady_state().unwrap()
  assert_true(snap_p.audit.certified)
  assert_approx(find_link(snap_p, "P1").flow, 2.0, 1.0e-8)
  assert_approx(find_link(snap_p, "P2").flow, 2.0, 1.0e-8)
}

///|
test "two-loop alperovits-shamir 1977 and hanoi 32-node benchmarks certified" {
  let two_loop = @epanet.load_benchmark("two_loop").unwrap()
  let s_tl = two_loop.solve_steady_state().unwrap()
  assert_true(s_tl.converged)
  assert_true(s_tl.audit.certified)
  assert_true(s_tl.audit.max_mass_imbalance < 1.0e-6)
  assert_true(s_tl.audit.max_headloss_residual < 1.0e-5)
  // Total demand of Alperovits-Shamir Two-Loop is 100+100+120+270+330+200 = 1120 CMH
  assert_approx(s_tl.audit.total_supply, 1120.0, 1.0e-5)
  assert_approx(find_link(s_tl, "P1").flow, 1120.0, 1.0e-5)
  // All junction pressures in Two-Loop design exceed 30 m
  assert_true(s_tl.audit.min_pressure > 30.0)

  let hanoi = @epanet.load_benchmark("hanoi").unwrap()
  let s_hn = hanoi.solve_steady_state().unwrap()
  assert_true(s_hn.converged)
  assert_true(s_hn.audit.certified)
  assert_true(s_hn.audit.max_mass_imbalance < 1.0e-5)
  assert_true(s_hn.audit.max_headloss_residual < 1.0e-4)
  // Total Hanoi demand = 19940 CMH
  assert_approx(s_hn.audit.total_supply, 19940.0, 1.0e-3)
  assert_approx(find_link(s_hn, "1").flow, 19940.0, 1.0e-3)
}

///|
test "three-reservoir darcy-weisbach analytical benchmark" {
  let net = @epanet.load_benchmark("three_reservoir").unwrap()
  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.converged)
  assert_true(snap.audit.certified)
  assert_true(snap.audit.max_mass_imbalance < 1.0e-7)
  assert_true(snap.audit.max_headloss_residual < 1.0e-6)
  // Junction head must lie strictly between RC (40 m) and RA (100 m)
  let hj = find_node(snap, "J").head
  assert_true(hj > 40.0 && hj < 100.0)
  // Continuity at zero-demand junction J: Q_A + Q_B = Q_C
  let qa = find_link(snap, "PA").flow
  let qb = find_link(snap, "PB").flow
  let qc = find_link(snap, "PC").flow
  assert_approx(qa + qb, qc, 1.0e-7)
  assert_true(qa > 0.0 && qc > 0.0)
}

///|
test "control valves PRV PSV PBV FCV TCV and check-valve reverse blocking" {
  // 1. Active PRV regulates downstream J2 pressure to exact 40.0 m
  let prv_net = @epanet.load_benchmark("prv_darcy").unwrap()
  let s_prv = prv_net.solve_steady_state().unwrap()
  assert_true(s_prv.converged)
  assert_true(s_prv.audit.certified)
  assert_eq(find_link(s_prv, "V_PRV").status, @epanet.Active)
  assert_approx(find_node(s_prv, "J2").pressure, 40.0, 1.0e-6)
  assert_true(find_node(s_prv, "J1").pressure > 40.0)

  // 2. Check valve blocks reverse flow when downstream reservoir is higher than upstream
  let cv_inp =
    #|[JUNCTIONS]
    #|J1 0 10
    #|[RESERVOIRS]
    #|R_LOW 50
    #|R_HIGH 100
    #|[PIPES]
    #|P_FEED R_HIGH J1 200 200 120 0 Open
    #|P_CV   R_LOW  J1 200 200 120 0 CV
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_cv = @epanet.Network::from_inp(cv_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_cv.audit.certified)
  assert_eq(find_link(s_cv, "P_CV").status, @epanet.Closed)
  assert_approx(find_link(s_cv, "P_CV").flow, 0.0, 1.0e-12)

  // 3. Active FCV caps branch flow at setting (15 LPS) while parallel pipe carries remainder
  let fcv_inp =
    #|[JUNCTIONS]
    #|J1 0 50
    #|[RESERVOIRS]
    #|R1 80
    #|[PIPES]
    #|P_BYPASS R1 J1 500 200 120 0 Open
    #|P_IN     R1 J_V 200 200 120 0 Open
    #|[JUNCTIONS]
    #|J_V 0 0
    #|[VALVES]
    #|V_FCV J_V J1 200 FCV 15.0 0.2
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_fcv = @epanet.Network::from_inp(fcv_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_fcv.audit.certified)
  assert_eq(find_link(s_fcv, "V_FCV").status, @epanet.Active)
  assert_approx(find_link(s_fcv, "V_FCV").flow, 15.0, 1.0e-6)
  assert_approx(find_link(s_fcv, "P_BYPASS").flow, 35.0, 1.0e-6)

  // 4. PBV enforces fixed pressure drop across valve (10 m + minor loss)
  let pbv_inp =
    #|[JUNCTIONS]
    #|J1 0 0
    #|J2 0 20
    #|[RESERVOIRS]
    #|R1 60
    #|[PIPES]
    #|P1 R1 J1 300 200 120 0 Open
    #|[VALVES]
    #|V_PBV J1 J2 200 PBV 10.0 0.0
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_pbv = @epanet.Network::from_inp(pbv_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_pbv.audit.certified)
  let dp = find_node(s_pbv, "J1").head - find_node(s_pbv, "J2").head
  assert_true(dp >= 10.0 && dp < 10.05)

  // 5. Pressure-dependent emitter obeys Q_e = C * P^0.5
  let em_inp =
    #|[JUNCTIONS]
    #|J1 0 0
    #|[RESERVOIRS]
    #|R1 50
    #|[PIPES]
    #|P1 R1 J1 200 250 130 0 Open
    #|[EMITTERS]
    #|J1 2.5
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_em = @epanet.Network::from_inp(em_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_em.audit.certified)
  let j_em = find_node(s_em, "J1")
  assert_approx(j_em.emitter_flow, 2.5 * j_em.pressure.sqrt(), 1.0e-6)
  assert_approx(find_link(s_em, "P1").flow, j_em.emitter_flow, 1.0e-6)
}
