///|
test "net1 24-hour EPS runs with pump controls tank dynamics and water quality" {
  let net1 = @epanet.load_benchmark("net1").unwrap()
  let eps = net1.solve_eps().unwrap()
  assert_eq(eps.summary.step_count, 25) // 0:00 through 24:00 hourly
  assert_true(eps.summary.all_converged)
  assert_true(eps.summary.all_certified)
  assert_true(eps.summary.total_pump_energy_kwh > 0.0)

  // Verify tank 2 head varies over the 24h cycle and stays within [min, max] = [950, 1000] ft
  let mut min_tank_h = 1.0e30
  let mut max_tank_h = -1.0e30
  let mut pump_closed_seen = false
  let mut pump_open_seen = false
  for snap in eps.snapshots {
    for nd in snap.nodes {
      if nd.id == "2" {
        if nd.head < min_tank_h {
          min_tank_h = nd.head
        }
        if nd.head > max_tank_h {
          max_tank_h = nd.head
        }
      }
    }
    for lk in snap.links {
      if lk.id == "9" {
        if lk.status == @epanet.Closed {
          pump_closed_seen = true
        }
        if lk.status == @epanet.Open {
          pump_open_seen = true
        }
      }
    }
  }
  assert_true(min_tank_h >= 949.999 && max_tank_h <= 1000.001)
  assert_true(max_tank_h - min_tank_h > 5.0)
  assert_true(pump_open_seen)
  assert_true(pump_closed_seen)

  // Chlorine decay stays strictly within [0, 1.0] mg/L and decays downstream from 1.0 mg/L source
  let chl = net1.solve_water_quality(eps).unwrap()
  assert_eq(chl.snapshots.length(), 25)
  assert_true(chl.min_node_value >= 0.0 && chl.max_node_value <= 1.0001)
  // Far node 32 should have lower chlorine than reservoir 9 (1.0 mg/L)
  let mut q32 = 1.0
  for pair in chl.final_node_values {
    if pair.0 == "32" {
      q32 = pair.1
    }
  }
  assert_true(q32 > 0.0 && q32 < 0.95)

  // Water Age increases over time and stays positive at junctions
  let age = net1.solve_water_quality(eps, mode_override=@epanet.Age).unwrap()
  assert_true(age.max_node_value > 5.0)
}

///|
test "lagrangian plug-flow chlorine decay matches exact analytical exp(kb * tau)" {
  // Single pipe: L=1000 m, D=200 mm -> A = pi*(0.1)^2 = 0.0314159265 m^2, V = 31.4159265 m^3
  // Flow Q = 31.4159265 L/s = 0.0314159265 m^3/s -> velocity v = 1.0 m/s -> travel time tau = 1000 s
  // Bulk decay kb = -2.0 / day -> C_out = C_in * exp(-2.0 * 1000 / 86400)
  let inp =
    #|[JUNCTIONS]
    #|J1 0 31.41592653589793
    #|[RESERVOIRS]
    #|R1 100
    #|[PIPES]
    #|P1 R1 J1 1000.0 200.0 130.0 0.0 Open
    #|[QUALITY]
    #|R1 2.0
    #|J1 0.0
    #|[REACTIONS]
    #|Global Bulk -2.0
    #|Global Wall 0.0
    #|[TIMES]
    #|Duration 2:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:01
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Chlorine
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let eps = net.solve_eps().unwrap()
  let res = net.solve_water_quality(eps).unwrap()
  let mut c_j1 = 0.0
  for pair in res.final_node_values {
    if pair.0 == "J1" {
      c_j1 = pair.1
    }
  }
  let expected = 2.0 * @math.exp(-2.0 * 1000.0 / 86400.0)
  assert_approx(c_j1, expected, 5.0e-3)
}

///|
test "source tracing sums to 100 percent across dual-reservoir blended junction" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0 40
    #|[RESERVOIRS]
    #|RA 80
    #|RB 80
    #|[PIPES]
    #|PA RA J1 200 200 130 0 Open
    #|PB RB J1 200 200 130 0 Open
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
  let trace_a = net
    .solve_water_quality(eps, mode_override=@epanet.Trace("RA"))
    .unwrap()
  let trace_b = net
    .solve_water_quality(eps, mode_override=@epanet.Trace("RB"))
    .unwrap()
  let mut pa = 0.0
  let mut pb = 0.0
  for pair in trace_a.final_node_values {
    if pair.0 == "J1" {
      pa = pair.1
    }
  }
  for pair in trace_b.final_node_values {
    if pair.0 == "J1" {
      pb = pair.1
    }
  }
  // Symmetric feeds -> 50% from RA and 50% from RB, sum = 100%
  assert_approx(pa, 50.0, 1.0e-4)
  assert_approx(pb, 50.0, 1.0e-4)
  assert_approx(pa + pb, 100.0, 1.0e-4)
}
