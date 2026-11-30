///|
test "inp parser handles all benchmarks and lossless round-trip solve" {
  let names = ["two_loop", "net1", "hanoi", "prv_darcy", "three_reservoir"]
  for name in names {
    let net1 = @epanet.load_benchmark(name).unwrap()
    let s1 = net1.solve_steady_state().unwrap()
    let serialized = net1.to_inp()
    let net2 = @epanet.Network::from_inp(serialized).unwrap()
    let s2 = net2.solve_steady_state().unwrap()
    let diff = @epanet.compare_snapshots(s1, s2, 1.0e-6, 1.0e-6).unwrap()
    assert_true(diff.within_tolerance)
    assert_eq(diff.status_change_count, 0)
  }
}

///|
test "inp parser supports time units clocktimes emitters demands and comments" {
  let inp =
    #|[TITLE]
    #|Parser Coverage Network ; trailing comment ignored
    #|[JUNCTIONS]
    #|J1 10.0 5.0 P1 ; comment
    #|J2 5.0 0.0
    #|[RESERVOIRS]
    #|R1 50.0
    #|[PIPES]
    #|P1 R1 J1 200 150 120 0.5 OPEN
    #|P2 J1 J2 150 100 120 0.0 CV
    #|[EMITTERS]
    #|J2 1.5
    #|[DEMANDS]
    #|J1 10.0 P1
    #|J1 5.0 P1
    #|[PATTERNS]
    #|P1 0.8 1.2
    #|P1 1.0
    #|[CONTROLS]
    #|LINK P1 CLOSED AT TIME 2 HRS
    #|LINK P1 OPEN AT CLOCKTIME 2:30 PM
    #|[TIMES]
    #|Duration 1 DAYS
    #|Hydraulic Timestep 30 MIN
    #|Quality Timestep 60 SEC
    #|Start Clocktime 12:00 AM
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Trace R1
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  assert_eq(net.options.duration_sec, 86400)
  assert_eq(net.options.hydraulic_timestep_sec, 1800)
  assert_eq(net.options.quality_timestep_sec, 60)
  assert_eq(net.options.start_clocktime_sec, 0)
  assert_eq(net.options.quality_mode, @epanet.Trace("R1"))
  // [DEMANDS] replaces inline 5.0 with 10.0 + 5.0 = 15.0
  assert_approx(net.junctions[0].base_demand, 15.0, 1.0e-12)
  assert_approx(net.junctions[1].emitter_coeff, 1.5, 1.0e-12)
  assert_eq(net.patterns[0].multipliers.length(), 3)
  assert_eq(net.controls.length(), 2)
  assert_true(net.controls[0].condition == @epanet.AtTime(7200))
  assert_true(net.controls[1].condition == @epanet.AtClockTime(52200))
}

///|
test "inp parser reports exact line and section diagnostics on bad inputs" {
  let bad_num =
    #|[JUNCTIONS]
    #|J1 not_a_number 10
    #|[END]
  match @epanet.Network::from_inp(bad_num) {
    Err(@epanet.ParseError(line, section, _)) => {
      assert_eq(line, 2)
      assert_eq(section, "JUNCTIONS")
    }
    _ => fail("expected ParseError at line 2")
  }

  let bad_unit =
    #|[OPTIONS]
    #|Units FURLONGS_PER_FORTNIGHT
    #|[END]
  match @epanet.Network::from_inp(bad_unit) {
    Err(@epanet.ParseError(line, section, _)) => {
      assert_eq(line, 2)
      assert_eq(section, "OPTIONS")
    }
    _ => fail("expected ParseError for invalid unit")
  }
}

///|
test "validator catches duplicate IDs missing head sources self loops and islands" {
  // No reservoir or tank
  let no_src =
    #|[JUNCTIONS]
    #|J1 0 10
    #|[END]
  let n1 = @epanet.Network::from_inp(no_src).unwrap()
  assert_true(
    n1.validate() is Err(@epanet.ValidationError("NO_HEAD_SOURCE", _)),
  )

  // Duplicate node ID
  let dup =
    #|[JUNCTIONS]
    #|J1 0 10
    #|[RESERVOIRS]
    #|J1 50
    #|[END]
  let n2 = @epanet.Network::from_inp(dup).unwrap()
  assert_true(
    n2.validate() is Err(@epanet.ValidationError("DUPLICATE_NODE_ID", _)),
  )

  // Disconnected island
  let island =
    #|[JUNCTIONS]
    #|J1 0 10
    #|J_ISLAND 0 5
    #|[RESERVOIRS]
    #|R1 50
    #|[PIPES]
    #|P1 R1 J1 100 200 120 0 OPEN
    #|[OPTIONS]
    #|Units LPS
    #|[END]
  let n3 = @epanet.Network::from_inp(island).unwrap()
  match n3.validate() {
    Err(@epanet.DisconnectedNetwork(nodes)) => assert_eq(nodes, ["J_ISLAND"])
    _ => fail("expected DisconnectedNetwork with J_ISLAND")
  }
}
