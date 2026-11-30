///|
fn assert_approx(
  actual : Double,
  expected : Double,
  tol : Double,
) -> Unit raise {
  let diff = (actual - expected).abs()
  if diff > tol {
    fail(
      "expected " +
      expected.to_string() +
      " +/- " +
      tol.to_string() +
      ", got " +
      actual.to_string() +
      " (diff=" +
      diff.to_string() +
      ")",
    )
  }
}

///|
test "units flow round-trip across all 10 unit systems" {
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
  for u in all_units {
    let q_in = 123.456
    let q_cfs = @epanet.flow_to_cfs(q_in, u)
    let q_back = @epanet.cfs_to_flow(q_cfs, u)
    assert_approx(q_back, q_in, 1.0e-11)
  }
  assert_true(!@epanet.GPM.is_si())
  assert_true(@epanet.LPS.is_si())
  assert_true(@epanet.CMH.is_si())
  // 1 CFS = 28.316846592 LPS = 448.83116883116884 GPM
  assert_approx(@epanet.cfs_to_flow(1.0, @epanet.LPS), 28.316846592, 1.0e-9)
  assert_approx(
    @epanet.cfs_to_flow(1.0, @epanet.GPM),
    448.83116883116884,
    1.0e-9,
  )
}

///|
test "units length diameter pressure and power conversions" {
  // 100 m <-> ft
  let ft = @epanet.length_to_ft(100.0, @epanet.LPS)
  assert_approx(ft, 328.0839895013123, 1.0e-9)
  assert_approx(@epanet.ft_to_length(ft, @epanet.LPS), 100.0, 1.0e-11)
  assert_approx(@epanet.length_to_ft(100.0, @epanet.GPM), 100.0, 1.0e-12)

  // Diameter: 12 inches = 1 ft; 304.8 mm = 1 ft
  assert_approx(@epanet.diameter_to_ft(12.0, @epanet.GPM), 1.0, 1.0e-12)
  assert_approx(@epanet.diameter_to_ft(304.8, @epanet.LPS), 1.0, 1.0e-12)
  assert_approx(@epanet.ft_to_diameter(1.0, @epanet.LPS), 304.8, 1.0e-12)

  // Pressure round-trip US psi & SI m-head with SG=1.05
  let h_us = @epanet.pressure_to_head_ft(50.0, @epanet.GPM, 1.05)
  assert_approx(
    @epanet.head_ft_to_pressure(h_us, @epanet.GPM, 1.05),
    50.0,
    1.0e-11,
  )
  let h_si = @epanet.pressure_to_head_ft(40.0, @epanet.LPS, 1.0)
  assert_approx(
    @epanet.head_ft_to_pressure(h_si, @epanet.LPS, 1.0),
    40.0,
    1.0e-11,
  )

  // Hydraulic pump power: Q = 1 CFS, H = 100 ft, SG = 1.0, eff = 0.75
  // HP = 62.4 * 100 / (550 * 0.75) = 15.1272727... HP -> * 0.74569987 = 11.280405 kW
  let kw = @epanet.hydraulic_power_kw(1.0, 100.0, 1.0, 0.75)
  assert_approx(kw, 62.4 * 100.0 / (550.0 * 0.75) * @epanet.KW_PER_HP, 1.0e-11)
  assert_eq(@epanet.hydraulic_power_kw(0.0, 100.0, 1.0, 0.75), 0.0)
}
