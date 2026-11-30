///|
test "colebrook-white solves implicit equation to machine precision across turbulent regime" {
  let cases : Array[(Double, Double)] = [
    (4000.0, 0.0),
    (1.0e4, 0.0001),
    (5.0e4, 0.001),
    (1.0e5, 0.002),
    (1.0e6, 0.0005),
    (1.0e7, 0.01),
    (1.0e8, 0.05),
  ]
  for pair in cases {
    let (re, rel_eps) = pair
    let f = @epanet.colebrook_white(re, rel_eps)
    assert_true(f > 0.0 && f < 0.2)
    let lhs = 1.0 / f.sqrt()
    let rhs = -2.0 * @math.log10(rel_eps / 3.7 + 2.51 / (re * f.sqrt()))
    assert_approx(lhs, rhs, 1.0e-12)
  }
}

///|
test "darcy friction factor spans laminar transitional and turbulent regimes smoothly" {
  // Laminar Hagen-Poiseuille exact: f = 64 / Re
  assert_approx(
    @epanet.darcy_friction_factor(500.0, 0.001),
    64.0 / 500.0,
    1.0e-12,
  )
  assert_approx(@epanet.darcy_friction_factor(2000.0, 0.001), 0.032, 1.0e-12)

  // Transitional continuity at Re=2000 and Re=4000
  let f_trans_lo = @epanet.darcy_friction_factor(2000.01, 0.001)
  assert_approx(f_trans_lo, 0.032, 1.0e-4)
  let f_4000 = @epanet.colebrook_white(4000.0, 0.001)
  let f_trans_hi = @epanet.darcy_friction_factor(3999.99, 0.001)
  assert_approx(f_trans_hi, f_4000, 1.0e-4)
}

///|
test "pipe headloss formulas match analytical equations and numerical derivatives" {
  // Hazen-Williams: L=1000 ft, D=1 ft, C=100, Q=2 CFS
  // h = 4.727 * 1000 * 100^(-1.852) * 1^(-4.8704) * 2^1.852
  let ev_hw = @epanet.eval_pipe_headloss(
    2.0,
    1000.0,
    1.0,
    100.0,
    0.0,
    @epanet.HazenWilliams,
    @epanet.CFS,
    1.0,
  )
  let expected_hw = 4.727 *
    1000.0 *
    @math.pow(100.0, -1.852) *
    @math.pow(2.0, 1.852)
  assert_approx(ev_hw.headloss_ft, expected_hw, 1.0e-10)
  // Verify derivative against central difference
  let dq = 1.0e-6
  let h_p = @epanet.eval_pipe_headloss(
      2.0 + dq,
      1000.0,
      1.0,
      100.0,
      0.0,
      @epanet.HazenWilliams,
      @epanet.CFS,
      1.0,
    ).headloss_ft
  let h_m = @epanet.eval_pipe_headloss(
      2.0 - dq,
      1000.0,
      1.0,
      100.0,
      0.0,
      @epanet.HazenWilliams,
      @epanet.CFS,
      1.0,
    ).headloss_ft
  assert_approx(ev_hw.derivative_ft_per_cfs, (h_p - h_m) / (2.0 * dq), 1.0e-6)

  // Chezy-Manning: L=500 ft, D=2 ft, n=0.013, Q=5 CFS
  let ev_cm = @epanet.eval_pipe_headloss(
    5.0,
    500.0,
    2.0,
    0.013,
    0.0,
    @epanet.ChezyManning,
    @epanet.CFS,
    1.0,
  )
  let expected_cm = 4.66 * 500.0 * 0.013 * 0.013 * @math.pow(2.0, -5.333) * 25.0
  assert_approx(ev_cm.headloss_ft, expected_cm, 1.0e-10)

  // Antisymmetry for negative flow
  let ev_neg = @epanet.eval_pipe_headloss(
    -2.0,
    1000.0,
    1.0,
    100.0,
    0.5,
    @epanet.HazenWilliams,
    @epanet.CFS,
    1.0,
  )
  let ev_pos = @epanet.eval_pipe_headloss(
    2.0,
    1000.0,
    1.0,
    100.0,
    0.5,
    @epanet.HazenWilliams,
    @epanet.CFS,
    1.0,
  )
  assert_approx(ev_neg.headloss_ft, -ev_pos.headloss_ft, 1.0e-12)
  assert_approx(
    ev_neg.derivative_ft_per_cfs,
    ev_pos.derivative_ft_per_cfs,
    1.0e-12,
  )
}

///|
test "pump 1-point 3-point and affinity-law speed scaling" {
  // 1-point design curve: Qd = 1000 GPM, Hd = 200 ft -> h0 = 800/3 ft, H(Qd) = 200 ft
  let c1 : @epanet.Curve = { id: "C1", points: [{ x: 1000.0, y: 200.0, }], }
  let fc1 = @epanet.fit_pump_curve(@epanet.HeadCurve("C1"), [c1], @epanet.GPM).unwrap()
  let q_design = @epanet.flow_to_cfs(1000.0, @epanet.GPM)
  let ev_d = @epanet.eval_pump_headloss(q_design, fc1, 1.0, 1.0)
  assert_approx(-ev_d.headloss_ft, 200.0, 1.0e-9)
  assert_approx(@epanet.pump_shutoff_head_ft(fc1, 1.0), 800.0 / 3.0, 1.0e-9)
  // Affinity law at half speed: Q -> 0.5*Qd gives H -> 0.25*Hd = 50 ft
  let ev_half = @epanet.eval_pump_headloss(0.5 * q_design, fc1, 0.5, 1.0)
  assert_approx(-ev_half.headloss_ft, 50.0, 1.0e-9)

  // 3-point curve exact interpolation at all 3 points
  let c3 : @epanet.Curve = {
    id: "C3",
    points: [
      { x: 0.0, y: 100.0, },
      { x: 50.0, y: 80.0, },
      { x: 100.0, y: 20.0, },
    ],
  }
  let fc3 = @epanet.fit_pump_curve(@epanet.HeadCurve("C3"), [c3], @epanet.LPS).unwrap()
  assert_approx(
    @epanet.ft_to_length(@epanet.pump_shutoff_head_ft(fc3, 1.0), @epanet.LPS),
    100.0,
    1.0e-9,
  )
  let ev_p1 = @epanet.eval_pump_headloss(
    @epanet.flow_to_cfs(50.0, @epanet.LPS),
    fc3,
    1.0,
    1.0,
  )
  assert_approx(
    @epanet.ft_to_length(-ev_p1.headloss_ft, @epanet.LPS),
    80.0,
    1.0e-7,
  )
  let ev_p2 = @epanet.eval_pump_headloss(
    @epanet.flow_to_cfs(100.0, @epanet.LPS),
    fc3,
    1.0,
    1.0,
  )
  assert_approx(
    @epanet.ft_to_length(-ev_p2.headloss_ft, @epanet.LPS),
    20.0,
    1.0e-7,
  )
}
