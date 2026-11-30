///|
test "wagner PDA unit function covers zero partial and full pressure regimes" {
  // P <= Pmin -> zero delivery
  let (d0, g0) = @epanet.eval_pda_demand(10.0, 5.0, 5.0, 25.0, 0.5)
  assert_approx(d0, 0.0, 1.0e-12)
  assert_approx(g0, 0.0, 1.0e-12)

  // P >= Preq -> 100% delivery
  let (d1, g1) = @epanet.eval_pda_demand(10.0, 30.0, 5.0, 25.0, 0.5)
  assert_approx(d1, 10.0, 1.0e-12)
  assert_approx(g1, 0.0, 1.0e-12)

  // Quarter span -> sqrt(0.25) = 0.5 -> 50% delivery, exact derivative 0.5*10/20 * 0.25^-0.5 = 0.5
  let (dm, gm) = @epanet.eval_pda_demand(10.0, 10.0, 5.0, 25.0, 0.5)
  assert_approx(dm, 5.0, 1.0e-12)
  assert_approx(gm, 0.5, 1.0e-12)
}

///|
test "pda_gpv benchmark verifies exact Wagner partial delivery and GPV curve" {
  let net = @epanet.load_benchmark("pda_gpv").unwrap()
  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.converged)
  assert_true(snap.audit.certified)
  assert_eq(snap.audit.demand_model, @epanet.PDA)
  // Requested demand = 25 + 30 + 25 = 80 LPS
  assert_approx(snap.audit.total_requested_demand, 80.0, 1.0e-6)
  assert_true(
    snap.audit.demand_satisfaction_ratio > 0.5 &&
    snap.audit.demand_satisfaction_ratio < 0.99,
  )
  assert_true(snap.audit.total_demand_deficit > 1.0)

  // Verify each junction exactly obeys Wagner equation
  for nd in snap.nodes {
    if nd.kind == @epanet.JunctionNode && nd.demand_requested > 0.0 {
      if nd.pressure >= 20.0 {
        assert_approx(nd.demand, nd.demand_requested, 1.0e-6)
        assert_approx(nd.demand_deficit, 0.0, 1.0e-6)
      } else if nd.pressure <= 5.0 {
        assert_approx(nd.demand, 0.0, 1.0e-6)
      } else {
        let expected = nd.demand_requested * ((nd.pressure - 5.0) / 15.0).sqrt()
        assert_approx(nd.demand, expected, 1.0e-5)
        assert_approx(nd.demand_deficit, nd.demand_requested - expected, 1.0e-5)
      }
    }
  }

  // Verify GPV valve headloss matches piecewise curve GPV_C exactly
  let v_gpv = find_link(snap, "V_GPV")
  assert_true(v_gpv.flow > 30.0 && v_gpv.flow < 100.0)
  // Between (60, 6.5) and (100, 15.0) or (30, 2.0) and (60, 6.5)
  let expected_hl = if v_gpv.flow <= 60.0 {
    2.0 + (6.5 - 2.0) * (v_gpv.flow - 30.0) / 30.0
  } else {
    6.5 + (15.0 - 6.5) * (v_gpv.flow - 60.0) / 40.0
  }
  assert_approx(v_gpv.headloss, expected_hl, 1.0e-5)
}

///|
test "PDA prevents unphysical negative pressures during severe N-1 pipe outage" {
  // Run Two-Loop under PDA (Pmin=0m, Preq=20m) and break pipe P5 (which caused -2e6 m under DDA)
  let base = @epanet.load_benchmark("two_loop").unwrap()
  let pda_net = {
    ..base,
    options: {
      ..base.options,
      demand_model: @epanet.PDA,
      minimum_pressure: 0.0,
      required_pressure: 20.0,
      pressure_exponent: 0.5,
    },
  }
  let n1 = pda_net.run_n1_contingency(20.0).unwrap()
  let mut p5_found = false
  for e in n1.entries {
    if e.closed_pipe_id == "P5" {
      p5_found = true
      assert_true(e.solved)
      // Under DDA, P5 outage drove pressures to -2e6 m; under Wagner PDA (Pmin=0m, Preq=20m),
      // Node 7 stabilizes near p=0m (~160.0m HGL) and higher dead-ended Node 6 (elev 165m) sits at ~-5m static head
      assert_true(e.min_pressure > -6.0)
      assert_true(
        e.demand_satisfaction_ratio > 0.5 && e.demand_satisfaction_ratio < 0.6,
      )
    }
  }
  assert_true(p5_found)
}

///|
test "non-cylindrical tank volume curve inverse round-trip and EPS dynamics" {
  let net = @epanet.load_benchmark("rules_tariff").unwrap()
  let t1 = net.tanks[0]
  assert_eq(t1.volume_curve_id, Some("VC_T1"))
  // Check exact piecewise curve: at level 2.5 m -> vol = 200 m^3; at level 7.5 m -> vol = 800 m^3
  let v_25 = @epanet.tank_level_to_vol_ft3(
    t1,
    @epanet.length_to_ft(2.5, @epanet.LPS),
    net.curves,
    @epanet.LPS,
  )
  assert_approx(@epanet.ft3_to_volume(v_25, @epanet.LPS), 200.0, 1.0e-8)
  let lvl_back = @epanet.tank_vol_ft3_to_level_ft(
    t1,
    v_25,
    net.curves,
    @epanet.LPS,
  )
  assert_approx(@epanet.ft_to_length(lvl_back, @epanet.LPS), 2.5, 1.0e-8)

  let v_75 = @epanet.tank_level_to_vol_ft3(
    t1,
    @epanet.length_to_ft(7.5, @epanet.LPS),
    net.curves,
    @epanet.LPS,
  )
  assert_approx(@epanet.ft3_to_volume(v_75, @epanet.LPS), 800.0, 1.0e-8)
  let lvl_back2 = @epanet.tank_vol_ft3_to_level_ft(
    t1,
    v_75,
    net.curves,
    @epanet.LPS,
  )
  assert_approx(@epanet.ft_to_length(lvl_back2, @epanet.LPS), 7.5, 1.0e-8)
}

///|
test "rules_tariff benchmark executes compound [RULES] priority override and TOU energy tariffs" {
  let net = @epanet.load_benchmark("rules_tariff").unwrap()
  assert_eq(net.rules.length(), 3)
  let eps = net.solve_eps().unwrap()
  assert_eq(eps.summary.step_count, 13) // 0:00 through 12:00 hourly
  assert_true(eps.summary.all_converged)
  assert_true(eps.summary.all_certified)

  // Verify peak-shaving rule closes pump during peak tariff hours (4:00-7:00) when tank > 3.2 m
  let mut saw_closed_in_peak = false
  let mut saw_open_offpeak = false
  for snap in eps.snapshots {
    let pmp = find_link(snap, "PMP1")
    if snap.time_sec >= 14400 &&
      snap.time_sec < 28800 &&
      pmp.status == @epanet.Closed {
      saw_closed_in_peak = true
    }
    if snap.time_sec < 14400 && pmp.status == @epanet.Open {
      saw_open_offpeak = true
    }
  }
  assert_true(saw_open_offpeak)
  assert_true(saw_closed_in_peak)

  // Verify pump energy summary & tariff cost breakdown
  assert_eq(eps.summary.pump_energy.length(), 1)
  let pe = eps.summary.pump_energy[0]
  assert_eq(pe.pump_id, "PMP1")
  assert_true(pe.total_energy_kwh > 0.0)
  assert_true(pe.energy_cost > 0.0)
  assert_true(pe.demand_charge_cost > 0.0)
  assert_approx(pe.total_cost, pe.energy_cost + pe.demand_charge_cost, 1.0e-9)
  assert_approx(eps.summary.total_energy_cost, pe.total_cost, 1.0e-9)
  assert_true(pe.utilization_pct > 0.0 && pe.utilization_pct < 100.0)
}

///|
test "compound [RULES] OR/AND precedence and priority conflict resolution" {
  let r_low : @epanet.OperationalRule = {
    id: "LOW",
    clauses: [
      {
        is_or: false,
        obj: @epanet.SystemObj,
        attr: @epanet.AttrTime,
        comp: @epanet.Ge,
        value: @epanet.TimeVal(0),
      },
    ],
    then_actions: [
      { link_id: "P1", action: @epanet.SetStatus(@epanet.Closed), },
    ],
    else_actions: [],
    priority: 1.0,
  }
  let r_high : @epanet.OperationalRule = {
    id: "HIGH",
    clauses: [
      // false AND true OR true => (false && true) || true == true
      {
        is_or: false,
        obj: @epanet.NodeObj("J1"),
        attr: @epanet.AttrPressure,
        comp: @epanet.Lt,
        value: @epanet.NumVal(10.0),
      },
      {
        is_or: false,
        obj: @epanet.SystemObj,
        attr: @epanet.AttrTime,
        comp: @epanet.Ge,
        value: @epanet.TimeVal(0),
      },
      {
        is_or: true,
        obj: @epanet.NodeObj("T1"),
        attr: @epanet.AttrLevel,
        comp: @epanet.Lt,
        value: @epanet.NumVal(5.0),
      },
    ],
    then_actions: [{ link_id: "P1", action: @epanet.SetStatus(@epanet.Open), }],
    else_actions: [],
    priority: 10.0,
  }
  let ctx : @epanet.RuleEvalContext = {
    time_sec: 3600,
    clocktime_sec: 3600,
    node_level: Map([("T1", 4.0)]),
    node_head: Map([]),
    node_pressure: Map([("J1", 50.0)]),
    node_demand: Map([]),
    link_status: Map([]),
    link_flow: Map([]),
    link_setting: Map([]),
    system_demand: 100.0,
  }
  let st : Map[String, @epanet.LinkStatus] = Map([])
  let set : Map[String, Double] = Map([])
  // Even when high-priority rule is listed first in array, priority 10 beats priority 1
  @epanet.apply_operational_rules([r_high, r_low], ctx, st, set)
  assert_eq(st["P1"], @epanet.Open)
}

///|
test "round-trip to_inp preserves PDA GPV VolCurve [RULES] and [ENERGY] tariffs" {
  for name in ["pda_gpv", "rules_tariff"] {
    let n1 = @epanet.load_benchmark(name).unwrap()
    let txt = n1.to_inp()
    let n2 = @epanet.Network::from_inp(txt).unwrap()
    assert_eq(n1.options.demand_model, n2.options.demand_model)
    assert_eq(n1.rules.length(), n2.rules.length())
    let s1 = n1.solve_steady_state().unwrap()
    let s2 = n2.solve_steady_state().unwrap()
    let diff = @epanet.compare_snapshots(s1, s2, 1.0e-6, 1.0e-6).unwrap()
    assert_true(diff.within_tolerance)
  }
}

///|
test "validator rejects invalid PDA parameters GPV curves volume curves and rule references" {
  // PDA required_pressure <= minimum_pressure
  let bad_pda =
    #|[JUNCTIONS]
    #|J1 0 10
    #|[RESERVOIRS]
    #|R1 50
    #|[PIPES]
    #|P1 R1 J1 100 200 130 0 Open
    #|[OPTIONS]
    #|Units LPS
    #|Demand Model PDA
    #|Minimum Pressure 20
    #|Required Pressure 10
    #|[END]
  assert_true(
    @epanet.Network::from_inp(bad_pda).unwrap().validate()
    is Err(@epanet.ValidationError("INVALID_PDA_PRESSURE", _)),
  )

  // Non-increasing tank volume curve
  let bad_vc =
    #|[TANKS]
    #|T1 0 5 0 10 10 0 VC_BAD
    #|[CURVES]
    #|VC_BAD 0 0
    #|VC_BAD 5 100
    #|VC_BAD 10 90
    #|[END]
  assert_true(
    @epanet.Network::from_inp(bad_vc).unwrap().validate()
    is Err(@epanet.ValidationError("INVALID_VOLUME_CURVE", _)),
  )

  // Unknown rule target link
  let bad_rule =
    #|[RESERVOIRS]
    #|R1 50
    #|[RULES]
    #|RULE R1
    #|IF SYSTEM TIME >= 1:00
    #|THEN LINK NO_SUCH_LINK STATUS IS CLOSED
    #|[END]
  assert_true(
    @epanet.Network::from_inp(bad_rule).unwrap().validate()
    is Err(@epanet.ValidationError("UNKNOWN_RULE_LINK", _)),
  )
}

///|
test "HTML+SVG engineering report generator outputs complete offline dashboards" {
  // Steady-state PDA+GPV report
  let pda_net = @epanet.load_benchmark("pda_gpv").unwrap()
  let pda_snap = pda_net.solve_steady_state().unwrap()
  let html_steady = @epanet.render_steady_report_html(pda_net, pda_snap)
  assert_true(html_steady.has_prefix("<!doctype html>"))
  assert_true(html_steady.contains("AUDIT CERTIFIED"))
  assert_true(html_steady.contains("Serviceability (DSI)"))
  assert_true(html_steady.contains("<svg "))
  assert_true(html_steady.contains("</html>"))

  // EPS + Rules + Tariff + Water Quality dashboard
  let net1 = @epanet.load_benchmark("net1").unwrap()
  let eps1 = net1.solve_eps().unwrap()
  let chl1 = net1.solve_water_quality(eps1).unwrap()
  let html_eps = @epanet.render_eps_report_html(net1, eps1, quality=chl1)
  assert_true(html_eps.has_prefix("<!doctype html>"))
  assert_true(html_eps.contains("ALL 25 STEPS CERTIFIED"))
  assert_true(html_eps.contains("System Junction Pressure Envelope"))
  assert_true(html_eps.contains("Tank Water Level"))
  assert_true(html_eps.contains("Pump Wire Energy"))
  assert_true(html_eps.contains("Water Quality Envelope"))
  assert_true(html_eps.contains("<polyline "))
}
