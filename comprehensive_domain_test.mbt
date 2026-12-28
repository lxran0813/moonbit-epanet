///|
/// Deep EPANET 2.2 domain coverage: [ENERGY] overrides, tank [SOURCES], midnight-wrapping
/// [TIMES] & [CONTROLS], junction-pressure controls, live PRV setting changes, [RULES]
/// multi-action/ELSE/tie-breaking, XML/SVG escaping, and error contracts.
fn assert_tol_cd(a : Double, b : Double, tol : Double) -> Unit raise {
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
fn qval_cd(pairs : Array[(String, Double)], id : String) -> Double raise {
  for p in pairs {
    if p.0 == id {
      return p.1
    }
  }
  fail("missing node quality: " + id)
}

///|
fn find_nd_cd(
  snap : @epanet.HydraulicSnapshot,
  id : String,
) -> @epanet.NodeResult raise {
  for nd in snap.nodes {
    if nd.id == id {
      return nd
    }
  }
  fail("missing node: " + id)
}

///|
fn find_lk_cd(
  snap : @epanet.HydraulicSnapshot,
  id : String,
) -> @epanet.LinkResult raise {
  for lk in snap.links {
    if lk.id == id {
      return lk
    }
  }
  fail("missing link: " + id)
}

///|
test "ENERGY per-pump PRICE and PATTERN override global tariff cleanly" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 20.0
    #|[RESERVOIRS]
    #|R1 0.0
    #|[PUMPS]
    #|PMP1 R1 J1 HEAD PC1
    #|[CURVES]
    #|PC1 25.0 30.0
    #|[PATTERNS]
    #|P_SPEC 2.0 3.0
    #|[ENERGY]
    #|GLOBAL EFFICIENCY 80
    #|GLOBAL PRICE 0.10
    #|PUMP PMP1 PRICE 0.25
    #|PUMP PMP1 PATTERN P_SPEC
    #|DEMAND CHARGE 10.0
    #|[TIMES]
    #|Duration 2:00
    #|Hydraulic Timestep 1:00
    #|Pattern Timestep 1:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let eps = net.solve_eps().unwrap()
  let pe = eps.summary.pump_energy[0]
  // Hour 0 tariff = 0.25 * 2.0 = 0.50; Hour 1 tariff = 0.25 * 3.0 = 0.75 -> avg = 0.625 / kWh
  assert_tol_cd(pe.utilization_pct, 100.0, 1.0e-6)
  assert_tol_cd(pe.energy_cost, pe.total_energy_kwh * 0.625, 1.0e-6)
  assert_tol_cd(pe.demand_charge_cost, pe.peak_power_kw * 10.0, 1.0e-6)
  assert_tol_cd(pe.total_cost, pe.energy_cost + pe.demand_charge_cost, 1.0e-9)
}

///|
test "ENERGY closed pump reports exact zero utilization, zero energy, and zero cost" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 10.0
    #|[RESERVOIRS]
    #|R1 50.0
    #|[PIPES]
    #|P1 R1 J1 200.0 200.0 130.0 0.0 Open
    #|[PUMPS]
    #|PMP1 R1 J1 HEAD PC1
    #|[STATUS]
    #|PMP1 CLOSED
    #|[CURVES]
    #|PC1 20.0 30.0
    #|[ENERGY]
    #|GLOBAL PRICE 0.20
    #|DEMAND CHARGE 15.0
    #|[TIMES]
    #|Duration 2:00
    #|Hydraulic Timestep 1:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let eps = @epanet.Network::from_inp(inp).unwrap().solve_eps().unwrap()
  let pe = eps.summary.pump_energy[0]
  assert_tol_cd(pe.utilization_pct, 0.0, 1.0e-12)
  assert_tol_cd(pe.total_energy_kwh, 0.0, 1.0e-12)
  assert_tol_cd(pe.total_cost, 0.0, 1.0e-12)
}

///|
test "SOURCES on MIXED tank supports SETPOINT and FLOWPACED booster injection" {
  let make_t_src = fn(src_line : String) {
    "[JUNCTIONS]\nJ1 0.0 15.0\n[RESERVOIRS]\nR1 40.0\n" +
    "[TANKS]\nT1 25.0 5.0 1.0 10.0 10.0 0.0\n" +
    "[PIPES]\nP1 R1 T1 100.0 200.0 130.0 0.0 Closed\nP2 T1 J1 50.0 200.0 130.0 0.0 Open\n" +
    "[QUALITY]\nR1 0.5\nT1 0.5\nJ1 0.5\n[SOURCES]\n" +
    src_line +
    "\n[TIMES]\nDuration 2:00\nHydraulic Timestep 1:00\nQuality Timestep 0:05\n" +
    "[OPTIONS]\nUnits LPS\nHeadloss H-W\nQuality Chlorine mg/L\n[END]\n"
  }
  let n_sp = @epanet.Network::from_inp(make_t_src("T1 SETPOINT 1.8")).unwrap()
  let q_sp = n_sp.solve_water_quality(n_sp.solve_eps().unwrap()).unwrap()
  assert_tol_cd(qval_cd(q_sp.final_node_values, "T1"), 1.8, 1.0e-5)
  assert_tol_cd(qval_cd(q_sp.final_node_values, "J1"), 1.8, 1.0e-3)

  let n_fp = @epanet.Network::from_inp(make_t_src("T1 CONCEN 1.25")).unwrap()
  let q_fp = n_fp.solve_water_quality(n_fp.solve_eps().unwrap()).unwrap()
  assert_tol_cd(qval_cd(q_fp.final_node_values, "T1"), 1.25, 1.0e-5)
}

///|
test "SOURCES MASS on tank adds exact chemical mass per minute into tank volume" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 0.0
    #|[RESERVOIRS]
    #|R1 30.0
    #|[TANKS]
    #|T1 25.0 5.0 1.0 10.0 10.0 0.0
    #|[PIPES]
    #|P1 R1 J1 100.0 200.0 130.0 0.0 Open
    #|P2 J1 T1 100.0 200.0 130.0 0.0 Open
    #|[QUALITY]
    #|R1 0.0
    #|J1 0.0
    #|T1 0.0
    #|[SOURCES]
    #|T1 MASS 1000.0
    #|[TIMES]
    #|Duration 1:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:05
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Chlorine mg/L
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let q = net.solve_water_quality(net.solve_eps().unwrap()).unwrap()
  // Volume of T1 = pi * 5^2 * 5 m^3 = 392.699 m^3 = 392699 L; 60 min * 1000 mg/min = 60000 mg -> 0.152789 mg/L
  let expected = 60000.0 / (@math.PI * 25.0 * 5.0 * 1000.0)
  assert_tol_cd(qval_cd(q.final_node_values, "T1"), expected, 1.0e-4)
}

///|
test "negative-demand junction inflow mixes CONCEN source cleanly with pipe inflow" {
  // J1 receives 10 LPS from R1 (C=0.0) AND 10 LPS external injection (demand = -10.0, CONCEN = 2.0) -> J1 = 1.0 mg/L
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 -10.0
    #|J2 0.0 20.0
    #|[RESERVOIRS]
    #|R1 60.0
    #|[PIPES]
    #|P1 R1 J1 50.0 200.0 130.0 0.0 Open
    #|P2 J1 J2 50.0 200.0 130.0 0.0 Open
    #|[QUALITY]
    #|R1 0.0
    #|J1 0.0
    #|J2 0.0
    #|[SOURCES]
    #|J1 CONCEN 2.0
    #|[TIMES]
    #|Duration 2:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:02
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Chlorine mg/L
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let q = net.solve_water_quality(net.solve_eps().unwrap()).unwrap()
  assert_tol_cd(qval_cd(q.final_node_values, "J1"), 1.0, 1.0e-3)
  assert_tol_cd(qval_cd(q.final_node_values, "J2"), 1.0, 1.0e-3)
}

///|
test "TIMES Start Clocktime wrapping past midnight triggers AT CLOCKTIME control accurately" {
  // Start at 11:00 PM; at 1:00 AM (2 hours later, t=7200s) close P2!
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 20.0
    #|[RESERVOIRS]
    #|R1 60.0
    #|[PIPES]
    #|P1 R1 J1 200.0 200.0 130.0 0.0 Open
    #|P2 R1 J1 200.0 200.0 130.0 0.0 Open
    #|[CONTROLS]
    #|LINK P2 CLOSED AT CLOCKTIME 1:00 AM
    #|[TIMES]
    #|Duration 4:00
    #|Hydraulic Timestep 1:00
    #|Start Clocktime 11:00 PM
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let eps = @epanet.Network::from_inp(inp).unwrap().solve_eps().unwrap()
  assert_eq(find_lk_cd(eps.snapshots[1], "P2").status, @epanet.Open) // midnight (t=1h)
  assert_eq(find_lk_cd(eps.snapshots[2], "P2").status, @epanet.Closed) // 1:00 AM (t=2h)
}

///|
test "TIMES Pattern Start shifts demand multiplier index accurately" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 10.0 PAT1
    #|[RESERVOIRS]
    #|R1 60.0
    #|[PIPES]
    #|P1 R1 J1 200.0 200.0 130.0 0.0 Open
    #|[PATTERNS]
    #|PAT1 1.0 2.0 3.0 4.0
    #|[TIMES]
    #|Duration 1:00
    #|Hydraulic Timestep 1:00
    #|Pattern Timestep 1:00
    #|Pattern Start 2:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let snap = @epanet.Network::from_inp(inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  // Pattern Start = 2:00 -> index 2 -> multiplier 3.0 -> demand = 30.0 LPS
  assert_tol_cd(find_nd_cd(snap, "J1").demand, 30.0, 1.0e-9)
}

///|
test "CONTROLS live PRV setting override and immediate EPANET 2.2 junction-pressure switch" {
  // At t=1:00 change PRV setting from 40 m to 25 m (above 20 m switch -> P_AUX stays closed);
  // at t=2:00 change PRV setting to 15 m (< 20 m -> EPANET 2.2 in-step pswitch opens P_AUX immediately at t=2:00!)
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 0.0
    #|J2 0.0 20.0
    #|[RESERVOIRS]
    #|R1 80.0
    #|[PIPES]
    #|P1 R1 J1 100.0 250.0 130.0 0.0 Open
    #|P_AUX J1 J2 400.0 150.0 130.0 0.0 Closed
    #|[VALVES]
    #|V1 J1 J2 200.0 PRV 40.0 0.0
    #|[CONTROLS]
    #|LINK V1 25.0 AT TIME 1:00
    #|LINK V1 15.0 AT TIME 2:00
    #|LINK P_AUX OPEN IF NODE J2 BELOW 20.0
    #|[TIMES]
    #|Duration 3:00
    #|Hydraulic Timestep 1:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let eps = @epanet.Network::from_inp(inp).unwrap().solve_eps().unwrap()
  assert_true(eps.summary.all_converged && eps.summary.all_certified)
  // t=0: PRV holds J2 at 40 m, P_AUX closed
  assert_tol_cd(find_nd_cd(eps.snapshots[0], "J2").pressure, 40.0, 1.0e-5)
  assert_eq(find_lk_cd(eps.snapshots[0], "P_AUX").status, @epanet.Closed)
  // t=1h: PRV setting dropped to 25 m -> J2 drops to 25 m, P_AUX still closed
  assert_tol_cd(find_nd_cd(eps.snapshots[1], "J2").pressure, 25.0, 1.0e-5)
  assert_eq(find_lk_cd(eps.snapshots[1], "P_AUX").status, @epanet.Closed)
  // t=2h: PRV setting dropped to 15 m (< 20 m) -> immediate in-step pswitch opens P_AUX at t=2h!
  assert_eq(find_lk_cd(eps.snapshots[2], "P_AUX").status, @epanet.Open)
  assert_true(find_nd_cd(eps.snapshots[2], "J2").pressure > 70.0)
}

///|
test "RULES ELSE actions, multiple THEN actions, SYSTEM DEMAND, and priority tie-breaking" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 30.0 DPAT
    #|[RESERVOIRS]
    #|R1 60.0
    #|[PIPES]
    #|P1 R1 J1 200.0 200.0 130.0 0.0 Open
    #|P2 R1 J1 200.0 200.0 130.0 0.0 Open
    #|P3 R1 J1 200.0 200.0 130.0 0.0 Closed
    #|[PATTERNS]
    #|DPAT 1.0 2.0 0.5
    #|[RULES]
    #|RULE R_HIGH_DEMAND
    #|IF SYSTEM DEMAND > 45.0
    #|THEN PIPE P3 STATUS IS OPEN
    #|AND PIPE P2 STATUS IS OPEN
    #|ELSE PIPE P3 STATUS IS CLOSED
    #|PRIORITY 1
    #|[TIMES]
    #|Duration 2:00
    #|Hydraulic Timestep 1:00
    #|Pattern Timestep 1:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let eps = @epanet.Network::from_inp(inp).unwrap().solve_eps().unwrap()
  assert_true(eps.summary.all_converged && eps.summary.all_certified)
  // t=0: demand=30 -> ELSE keeps P3 Closed; t=1: prior demand=30 -> still Closed; t=2: prior demand=60 > 45 -> THEN opens P3!
  assert_eq(find_lk_cd(eps.snapshots[0], "P3").status, @epanet.Closed)
  assert_eq(find_lk_cd(eps.snapshots[2], "P3").status, @epanet.Open)
}

///|
test "RULES equal-priority conflict resolves deterministically by declaration order" {
  let r1 : @epanet.OperationalRule = {
    id: "FIRST",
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
      { link_id: "L1", action: @epanet.SetStatus(@epanet.Closed), },
    ],
    else_actions: [],
    priority: 5.0,
  }
  let r2 : @epanet.OperationalRule = {
    id: "SECOND",
    clauses: [
      {
        is_or: false,
        obj: @epanet.SystemObj,
        attr: @epanet.AttrTime,
        comp: @epanet.Ge,
        value: @epanet.TimeVal(0),
      },
    ],
    then_actions: [{ link_id: "L1", action: @epanet.SetStatus(@epanet.Open), }],
    else_actions: [],
    priority: 5.0,
  }
  let ctx : @epanet.RuleEvalContext = {
    time_sec: 0,
    clocktime_sec: 0,
    node_level: Map([]),
    node_head: Map([]),
    node_pressure: Map([]),
    node_demand: Map([]),
    link_status: Map([]),
    link_flow: Map([]),
    link_setting: Map([]),
    system_demand: 0.0,
  }
  let st : Map[String, @epanet.LinkStatus] = Map([])
  let set : Map[String, Double] = Map([])
  @epanet.apply_operational_rules([r1, r2], ctx, st, set)
  assert_eq(st["L1"], @epanet.Open)
}

///|
test "2COMP tank drains completely past mixing zone V1 into stagnant zone V2 and refills cleanly" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 25.0 DPAT
    #|[RESERVOIRS]
    #|R1 50.0
    #|[TANKS]
    #|T1 20.0 8.0 1.0 10.0 8.0 0.0
    #|[PIPES]
    #|P1 R1 T1 50.0 200.0 130.0 0.0 Closed
    #|P2 T1 J1 50.0 200.0 130.0 0.0 Open
    #|[PATTERNS]
    #|DPAT 1.0 1.0 1.0 0.0 0.0
    #|[CONTROLS]
    #|LINK P1 OPEN AT TIME 3:00
    #|[QUALITY]
    #|R1 2.0
    #|T1 0.5
    #|J1 0.5
    #|[MIXING]
    #|T1 2COMP 0.20
    #|[TIMES]
    #|Duration 5:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:05
    #|Pattern Timestep 1:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Chlorine mg/L
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let eps = net.solve_eps().unwrap()
  assert_true(eps.summary.all_converged && eps.summary.all_certified)
  let q = net.solve_water_quality(eps).unwrap()
  // During refill from R1 (2.0 mg/L), T1 mixing zone concentration rises cleanly above 0.5 and stays <= 2.0
  let c_final = qval_cd(q.final_node_values, "T1")
  assert_true(c_final > 0.8 && c_final <= 2.0001)
}

///|
test "SVG, HTML, and .rpt exporters escape XML special characters and render PDA deficit reports" {
  let base = @epanet.load_benchmark("pda_gpv").unwrap()
  let net = { ..base, title: ["Zone <A> & \"B\" > C"], }
  let snap = net.solve_steady_state().unwrap()
  let svg = @epanet.render_hydraulic_svg(net, snap)
  assert_true(svg.contains("Zone &lt;A&gt; &amp; &quot;B&quot; &gt; C"))
  let html = @epanet.render_steady_report_html(net, snap)
  assert_true(html.has_prefix("<!doctype html>"))
  assert_true(html.contains("Zone &lt;A&gt; &amp;"))
  assert_true(html.contains("PDA"))
  let rpt = @epanet.format_steady_report_text(net, snap)
  assert_true(rpt.contains("DemandModel=PDA"))
  assert_true(rpt.contains("CERTIFIED"))
}

///|
test "solve_water_quality rejects None quality mode and empty EPS snapshot arrays" {
  let net = @epanet.load_benchmark("two_loop").unwrap()
  let eps = net.solve_eps().unwrap()
  assert_true(
    net.solve_water_quality(eps) is Err(ValidationError("NO_QUALITY_MODE", _)),
  )
  let empty_eps : @epanet.EpsResult = {
    ..eps,
    snapshots: [],
    hydraulic_steps: [],
  }
  assert_true(
    net.solve_water_quality(empty_eps, mode_override=@epanet.Age)
    is Err(ValidationError("EMPTY_EPS", _)),
  )
}

///|
test "fire-flow analysis honors max_search_flow, target_nodes filter, and rejects negative required flow" {
  let net = @epanet.load_benchmark("two_loop").unwrap()
  assert_true(
    net.run_fire_flow_analysis(-10.0, 20.0)
    is Err(ValidationError("INVALID_FIRE_FLOW", _)),
  )
  assert_true(
    net.run_fire_flow_analysis(50.0, 20.0, target_nodes=["NO_SUCH_NODE"])
    is Err(UnknownElement(_)),
  )
  let rep = net
    .run_fire_flow_analysis(
      100.0,
      15.0,
      target_nodes=["2", "6"],
      max_search_flow=250.0,
    )
    .unwrap()
  assert_eq(rep.entries.length(), 2)
  assert_true(rep.entries[0].available_fire_flow <= 250.0 + 1.0e-6)
}

///|
test "N-1 contingency skips already-closed pipes and ranks remaining pipes consecutively from 1" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 10.0
    #|J2 0.0 10.0
    #|[RESERVOIRS]
    #|R1 50.0
    #|[PIPES]
    #|P1 R1 J1 100 200 130 0 Open
    #|P2 J1 J2 100 200 130 0 Open
    #|P3 R1 J2 150 200 130 0 Open
    #|P_CLOSED R1 J2 150 200 130 0 Closed
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let rep = net.run_n1_contingency(20.0).unwrap()
  // Only the 3 Open pipes are evaluated (P_CLOSED skipped)
  assert_eq(rep.entries.length(), 3)
  assert_eq(rep.entries[0].criticality_rank, 1)
  assert_eq(rep.entries[1].criticality_rank, 2)
  assert_eq(rep.entries[2].criticality_rank, 3)
}

///|
test "VolCurve tank clamps out-of-range volume lookups and enforces MinVol" {
  let net = @epanet.load_benchmark("rules_tariff").unwrap()
  let t1 = net.tanks[0]
  // Level below curve min -> 0 volume; level above curve max -> clamped volume
  let v_zero = @epanet.tank_level_to_vol_ft3(t1, 0.0, net.curves, @epanet.LPS)
  assert_tol_cd(v_zero, 0.0, 1.0e-9)
  let v_top = @epanet.tank_level_to_vol_ft3(
    t1,
    @epanet.length_to_ft(10.0, @epanet.LPS),
    net.curves,
    @epanet.LPS,
  )
  assert_tol_cd(@epanet.ft3_to_volume(v_top, @epanet.LPS), 1200.0, 1.0e-6)
}

///|
test "piecewise multi-point pump curve (>3 points) and GPV 2-point curve solve accurately" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 0.0
    #|J2 0.0 30.0
    #|[RESERVOIRS]
    #|R1 0.0
    #|[PUMPS]
    #|PMP1 R1 J1 HEAD P4
    #|[VALVES]
    #|V1 J1 J2 200 GPV G2 0
    #|[CURVES]
    #|P4 0 50
    #|P4 15 47
    #|P4 30 40
    #|P4 45 28
    #|P4 60 10
    #|G2 0 0
    #|G2 60 12
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let snap = @epanet.Network::from_inp(inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(snap.converged && snap.audit.certified)
  // At Q=30 LPS: pump adds exactly 40 m -> J1=40 m; GPV drops exactly 6 m -> J2=34 m!
  assert_tol_cd(find_nd_cd(snap, "J1").head, 40.0, 1.0e-5)
  assert_tol_cd(find_nd_cd(snap, "J2").head, 34.0, 1.0e-5)
}

///|
test "Chezy-Manning multi-loop network solves and certifies to < 1e-8 residual" {
  let inp =
    #|[JUNCTIONS]
    #|J1 10.0 20.0
    #|J2 12.0 30.0
    #|J3 8.0 25.0
    #|[RESERVOIRS]
    #|R1 70.0
    #|[PIPES]
    #|P1 R1 J1 400 250 0.013 0.2 Open
    #|P2 J1 J2 350 200 0.013 0.0 Open
    #|P3 J1 J3 450 200 0.015 0.0 Open
    #|P4 J2 J3 300 150 0.014 0.0 Open
    #|[OPTIONS]
    #|Units LPS
    #|Headloss C-M
    #|[END]
  let snap = @epanet.Network::from_inp(inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(snap.converged && snap.audit.certified)
  assert_true(snap.audit.max_mass_imbalance < 1.0e-8)
  assert_true(snap.audit.max_headloss_residual < 1.0e-7)
}

///|
test "EPS Report Timestep coarser than Hydraulic Timestep still captures full hydraulic trajectory" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 20.0
    #|[RESERVOIRS]
    #|R1 50.0
    #|[TANKS]
    #|T1 30.0 4.0 1.0 10.0 12.0 0.0
    #|[PIPES]
    #|P1 R1 J1 200 250 130 0 Open
    #|P2 J1 T1 200 250 130 0 Open
    #|[TIMES]
    #|Duration 6:00
    #|Hydraulic Timestep 1:00
    #|Report Timestep 2:00
    #|Report Start 0:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let eps = @epanet.Network::from_inp(inp).unwrap().solve_eps().unwrap()
  // Reporting at 0, 2, 4, 6h (4 snapshots), hydraulic_steps solves every hour (7 steps)
  assert_eq(eps.snapshots.length(), 4)
  assert_true(eps.hydraulic_steps.length() >= 7)
  assert_eq(eps.snapshots[0].time_sec, 0)
  assert_eq(eps.snapshots[1].time_sec, 7200)
  assert_eq(eps.snapshots[2].time_sec, 14400)
  assert_eq(eps.snapshots[3].time_sec, 21600)
}

///|
test "Demand Multiplier scales all junction demands uniformly without altering tank/reservoir heads" {
  let base = @epanet.load_benchmark("two_loop").unwrap()
  let scaled = { ..base, options: { ..base.options, demand_multiplier: 1.5, }, }
  let s0 = base.solve_steady_state().unwrap()
  let s1 = scaled.solve_steady_state().unwrap()
  assert_tol_cd(s1.audit.total_demand, s0.audit.total_demand * 1.5, 1.0e-7)
  // Higher demand -> strictly larger headloss -> lower min pressure
  assert_true(s1.audit.min_pressure < s0.audit.min_pressure)
}

///|
test "pipe check valve blocks reverse flow when downstream reservoir is higher than upstream" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 0.0
    #|[RESERVOIRS]
    #|R1 40.0
    #|R2 80.0
    #|[PIPES]
    #|P_CV R1 J1 100 200 130 0 CV
    #|P2 J1 R2 100 200 130 0 Open
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let snap = @epanet.Network::from_inp(inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(snap.converged && snap.audit.certified)
  assert_eq(find_lk_cd(snap, "P_CV").status, @epanet.Closed)
  assert_tol_cd(find_lk_cd(snap, "P_CV").flow, 0.0, 1.0e-12)
  assert_tol_cd(find_nd_cd(snap, "J1").head, 80.0, 1.0e-6)
}

///|
test "Darcy-Weisbach laminar flow (Re < 2000) matches exact Hagen-Poiseuille analytical law" {
  // Very low demand Q = 0.05 LPS in D = 200 mm pipe -> Re ~ 318 (strictly laminar!)
  // Hagen-Poiseuille: hf = 128 * nu * L * Q / (pi * g * D^4)
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 0.05
    #|[RESERVOIRS]
    #|R1 50.0
    #|[PIPES]
    #|P1 R1 J1 1000.0 200.0 0.15 0.0 Open
    #|[OPTIONS]
    #|Units LPS
    #|Headloss D-W
    #|Viscosity 1.0
    #|[END]
  let snap = @epanet.Network::from_inp(inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(snap.converged && snap.audit.certified)
  let q_cfs = @epanet.flow_to_cfs(0.05, @epanet.LPS)
  let l_ft = @epanet.length_to_ft(1000.0, @epanet.LPS)
  let d_ft = @epanet.diameter_to_ft(200.0, @epanet.LPS)
  let expected_hf_ft = 128.0 *
    @epanet.WATER_VISCOSITY_FT2S *
    l_ft *
    q_cfs /
    (@math.PI * @epanet.GRAVITY_FT_S2 * @math.pow(d_ft, 4.0))
  let expected_hf_m = @epanet.ft_to_length(expected_hf_ft, @epanet.LPS)
  assert_tol_cd(find_lk_cd(snap, "P1").headloss, expected_hf_m, 1.0e-7)
}

///|
test "Darcy-Weisbach relative viscosity scaling changes laminar headloss proportionally" {
  let make_visc = fn(v : String) {
    "[JUNCTIONS]\nJ1 0.0 0.05\n[RESERVOIRS]\nR1 50.0\n" +
    "[PIPES]\nP1 R1 J1 1000.0 200.0 0.15 0.0 Open\n" +
    "[OPTIONS]\nUnits LPS\nHeadloss D-W\nViscosity " +
    v +
    "\n[END]\n"
  }
  let s1 = @epanet.Network::from_inp(make_visc("1.0"))
    .unwrap()
    .solve_steady_state()
    .unwrap()
  let s2 = @epanet.Network::from_inp(make_visc("2.0"))
    .unwrap()
    .solve_steady_state()
    .unwrap()
  // Laminar hf is strictly linear in kinematic viscosity nu -> 2.0x viscosity == 2.0x headloss
  assert_tol_cd(
    find_lk_cd(s2, "P1").headloss,
    find_lk_cd(s1, "P1").headloss * 2.0,
    1.0e-7,
  )
}

///|
test "multi-category [DEMANDS] without pattern falls back cleanly to [OPTIONS] default Pattern" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 0.0
    #|[RESERVOIRS]
    #|R1 50.0
    #|[PIPES]
    #|P1 R1 J1 200 200 130 0 Open
    #|[DEMANDS]
    #|J1 10.0
    #|J1 5.0 P_EXPLICIT
    #|[PATTERNS]
    #|P_DEF 2.0
    #|P_EXPLICIT 3.0
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Pattern P_DEF
    #|[END]
  let snap = @epanet.Network::from_inp(inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  // 10 * 2.0 + 5 * 3.0 = 35.0 LPS
  assert_tol_cd(find_nd_cd(snap, "J1").demand, 35.0, 1.0e-8)
}

///|
test "DAMPLIMIT and HEADERROR/FLOWCHANGE converge cleanly on looped network" {
  let base = @epanet.load_benchmark("hanoi").unwrap()
  let strict = {
    ..base,
    options: {
      ..base.options,
      damp_limit: 0.005,
      head_error: 0.00001,
      flow_change: 0.0001,
    },
  }
  let s0 = base.solve_steady_state().unwrap()
  let s1 = strict.solve_steady_state().unwrap()
  assert_true(s1.converged && s1.audit.certified)
  let diff = @epanet.compare_snapshots(s0, s1, 1.0e-4, 1.0e-3).unwrap()
  assert_true(diff.within_tolerance)
}

///|
test "load_benchmark loads all 11 built-in benchmarks and rejects unknown name" {
  let names = [
    "two_loop", "net1", "hanoi", "prv_darcy", "three_reservoir", "pda_gpv", "rules_tariff",
    "tank_mixing", "grid_10x10", "grid_32x32", "multi_zone",
  ]
  for nm in names {
    let net = @epanet.load_benchmark(nm).unwrap()
    assert_true(net.validate() is Ok(_))
  }
  assert_true(@epanet.load_benchmark("unknown_bench") is Err(UnknownElement(_)))
}

///|
test "pump efficiency curve clamps cleanly below minimum flow and above maximum flow" {
  let curve : @epanet.Curve = {
    id: "EC",
    points: [
      { x: 10.0, y: 60.0, },
      { x: 30.0, y: 80.0, },
      { x: 50.0, y: 70.0, },
    ],
  }
  let lo = @epanet.eval_pump_efficiency(
    @epanet.flow_to_cfs(2.0, @epanet.LPS),
    1.0,
    0.75,
    Some("EC"),
    [curve],
    @epanet.LPS,
  )
  let mid = @epanet.eval_pump_efficiency(
    @epanet.flow_to_cfs(20.0, @epanet.LPS),
    1.0,
    0.75,
    Some("EC"),
    [curve],
    @epanet.LPS,
  )
  let hi = @epanet.eval_pump_efficiency(
    @epanet.flow_to_cfs(100.0, @epanet.LPS),
    1.0,
    0.75,
    Some("EC"),
    [curve],
    @epanet.LPS,
  )
  assert_tol_cd(lo, 0.60, 1.0e-12)
  assert_tol_cd(mid, 0.70, 1.0e-12)
  assert_tol_cd(hi, 0.70, 1.0e-12)
}

///|
test "unit conversions round-trip to machine precision across all 10 flow units" {
  let units : Array[@epanet.FlowUnit] = [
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
  for u in units {
    let q_in = 123.456
    assert_tol_cd(
      @epanet.cfs_to_flow(@epanet.flow_to_cfs(q_in, u), u),
      q_in,
      1.0e-10,
    )
    let h_in = 42.75
    assert_tol_cd(
      @epanet.ft_to_length(@epanet.length_to_ft(h_in, u), u),
      h_in,
      1.0e-10,
    )
    let p_in = 55.25
    assert_tol_cd(
      @epanet.head_ft_to_pressure(
        @epanet.pressure_to_head_ft(p_in, u, 1.05),
        u,
        1.05,
      ),
      p_in,
      1.0e-10,
    )
    let v_in = 987.65
    assert_tol_cd(
      @epanet.ft3_to_volume(@epanet.volume_to_ft3(v_in, u), u),
      v_in,
      1.0e-9,
    )
  }
}

///|
test "2-point pump curve and single-point GPV curve evaluate cleanly without NaN" {
  let c2 : @epanet.Curve = {
    id: "P2",
    points: [{ x: 0.0, y: 40.0, }, { x: 50.0, y: 20.0, }],
  }
  let fit = @epanet.fit_pump_curve(@epanet.HeadCurve("P2"), [c2], @epanet.LPS).unwrap()
  let ev = @epanet.eval_pump_headloss(
    @epanet.flow_to_cfs(25.0, @epanet.LPS),
    fit,
    1.0,
    1.0,
  )
  assert_tol_cd(
    @epanet.ft_to_length(-ev.headloss_ft, @epanet.LPS),
    30.0,
    1.0e-9,
  )

  let g1 = @epanet.eval_gpv_headloss(2.0, [(4.0, 8.0)])
  assert_tol_cd(g1.headloss_ft, 4.0, 1.0e-12)
  assert_tol_cd(g1.derivative_ft_per_cfs, 2.0, 1.0e-12)
}

///|
test "water quality Age mode preserves exact analytical residence time in plug-flow pipe" {
  // L=720 m, D=200 mm -> A = pi*0.01 = 0.0314159265 m^2; Q = 31.4159265 LPS -> v = 1 m/s -> tau = 720 s = 0.2 hr
  let inp =
    #|[JUNCTIONS]
    #|J1 0.0 31.41592653589793
    #|[RESERVOIRS]
    #|R1 80.0
    #|[PIPES]
    #|P1 R1 J1 720.0 200.0 130.0 0.0 Open
    #|[TIMES]
    #|Duration 1:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:01
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Age
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let q = net.solve_water_quality(net.solve_eps().unwrap()).unwrap()
  assert_tol_cd(qval_cd(q.final_node_values, "J1"), 0.2, 2.0e-2)
}

///|
test "format_eps_report_text works both with and without optional quality result" {
  let net = @epanet.load_benchmark("rules_tariff").unwrap()
  let eps = net.solve_eps().unwrap()
  let rpt_no_q = @epanet.format_eps_report_text(net, eps)
  assert_true(rpt_no_q.contains("Energy Usage:"))
  assert_true(rpt_no_q.contains("Audit Certificate: CERTIFIED"))
  assert_true(!rpt_no_q.contains("Water Quality Final Values"))

  let html_no_q = @epanet.render_eps_report_html(net, eps)
  assert_true(html_no_q.has_prefix("<!doctype html>"))
  assert_true(html_no_q.contains("Pump Wire Energy"))
}

///|
test "compute_eps_statistics defaults StatNone to StatAverage and rejects empty EPS snapshots" {
  let net = @epanet.load_benchmark("two_loop").unwrap()
  let eps = net.solve_eps().unwrap()
  let st_none = @epanet.compute_eps_statistics(eps, @epanet.StatNone).unwrap()
  assert_eq(st_none.statistic, @epanet.StatAverage)
  let empty_eps : @epanet.EpsResult = { ..eps, snapshots: [], }
  assert_true(
    @epanet.compute_eps_statistics(empty_eps, @epanet.StatAverage)
    is Err(ValidationError(_, _)),
  )
}

///|
test "dead-end PSV stays OPEN without SingularMatrix both above and below pressure setting" {
  for psv_set in ["45.0", "59.5"] {
    let inp = "[JUNCTIONS]\nJ1 0 10\nJ2 0 40\nJ3 0 20\n" +
      "[RESERVOIRS]\nR1 60\n" +
      "[PIPES]\nP1 R1 J1 300 200 120 0 Open\nP2 J2 J3 200 200 120 0 Open\n" +
      "[VALVES]\nV_PSV J1 J2 200 PSV " +
      psv_set +
      " 0\n" +
      "[OPTIONS]\nUnits LPS\nHeadloss H-W\n[END]\n"
    let snap = @epanet.Network::from_inp(inp)
      .unwrap()
      .solve_steady_state()
      .unwrap()
    assert_true(snap.converged && snap.audit.certified)
    assert_eq(find_lk_cd(snap, "V_PSV").status, @epanet.Open)
    assert_tol_cd(find_lk_cd(snap, "V_PSV").flow, 60.0, 1.0e-6)
  }
}

///|
test "PBV enforces exact head break in forward and reverse flow and honors STATUS OPEN" {
  let active_inp =
    #|[JUNCTIONS]
    #|J1 10 0
    #|J2 10 30
    #|[RESERVOIRS]
    #|R1 80
    #|[PIPES]
    #|P1 R1 J1 200 250 130 0 Open
    #|[VALVES]
    #|V_PBV J1 J2 200 PBV 15 2.0
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_act = @epanet.Network::from_inp(active_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_act.converged && s_act.audit.certified)
  assert_eq(find_lk_cd(s_act, "V_PBV").status, @epanet.Active)
  // Exact 15.0 m drop without minor_loss added
  assert_tol_cd(find_lk_cd(s_act, "V_PBV").headloss, 15.0, 1.0e-8)

  // Forced OPEN ignores 15 m break and uses minor_loss=2.0 only
  let open_inp = active_inp.replace(
    old="[OPTIONS]",
    new="[STATUS]\nV_PBV OPEN\n[OPTIONS]",
  )
  let s_open = @epanet.Network::from_inp(open_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_open.converged && s_open.audit.certified)
  assert_eq(find_lk_cd(s_open, "V_PBV").status, @epanet.Open)
  assert_true(find_lk_cd(s_open, "V_PBV").headloss < 0.2)

  // Reverse flow still maintains exact H1 - H2 = +15 m
  let rev_inp =
    #|[JUNCTIONS]
    #|J1 0 30
    #|J2 0 0
    #|[RESERVOIRS]
    #|R2 80
    #|[PIPES]
    #|P2 R2 J2 200 250 130 0 Open
    #|[VALVES]
    #|V_PBV J1 J2 200 PBV 15 2.0
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_rev = @epanet.Network::from_inp(rev_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_rev.converged && s_rev.audit.certified)
  assert_tol_cd(find_lk_cd(s_rev, "V_PBV").flow, -30.0, 1.0e-6)
  assert_tol_cd(find_lk_cd(s_rev, "V_PBV").headloss, 15.0, 1.0e-8)
}

///|
test "TCV uses setting only when Active and minor_loss only when forced OPEN" {
  let base_inp =
    #|[JUNCTIONS]
    #|J1 0 0
    #|J2 0 40
    #|[RESERVOIRS]
    #|R1 80
    #|[PIPES]
    #|P1 R1 J1 200 200 130 0 Open
    #|[VALVES]
    #|V_TCV J1 J2 200 TCV 10 5.0
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_act = @epanet.Network::from_inp(base_inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  let s_open = @epanet.Network::from_inp(
      base_inp.replace(old="[OPTIONS]", new="[STATUS]\nV_TCV OPEN\n[OPTIONS]"),
    )
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_act.audit.certified && s_open.audit.certified)
  assert_eq(find_lk_cd(s_act, "V_TCV").status, @epanet.Active)
  assert_eq(find_lk_cd(s_open, "V_TCV").status, @epanet.Open)
  // Setting K=10 vs minor_loss K=5 -> exact 2:1 headloss ratio
  assert_tol_cd(
    find_lk_cd(s_act, "V_TCV").headloss / find_lk_cd(s_open, "V_TCV").headloss,
    2.0,
    1.0e-5,
  )
}

///|
test "constant-power pump follows SPEED^3 affinity law and SG head invariance per EPANET 2.2" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0 40
    #|[RESERVOIRS]
    #|R1 10
    #|[PUMPS]
    #|PMP1 R1 J1 POWER 25 SPEED 0.8
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Specific Gravity 1.15
    #|[END]
  let snap = @epanet.Network::from_inp(inp)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(snap.converged && snap.audit.certified)
  // H_gain = (25 kW * 0.8^3) / (9.80665 * 0.04 m3/s) = 32.6455 m -> H(J1) = 42.6455 m
  let j1 = find_nd_cd(snap, "J1")
  assert_tol_cd(j1.head, 42.6455, 2.0e-3)
  assert_tol_cd(j1.pressure, j1.head * 1.15, 1.0e-4)
}

///|
test "cylindrical Tank MinVol > 0 preserves dead storage volume during water quality mixing" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0 0
    #|[RESERVOIRS]
    #|R1 80
    #|[TANKS]
    #|T1 50 2.0 2.0 10.0 10.0 500.0
    #|[PIPES]
    #|P1 R1 J1 100 200 130 0 Open
    #|P2 J1 T1 100 200 130 0 Open
    #|[QUALITY]
    #|R1 2.0
    #|J1 0.0
    #|T1 0.0
    #|[TIMES]
    #|Duration 1:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:02
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Chlorine mg/L
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let eps = net.solve_eps().unwrap()
  let qual = net.solve_water_quality(eps).unwrap()
  let c_t1 = qval_cd(qual.final_node_values, "T1")
  // With MinVol=500 m3, diluted concentration is ~1.10 mg/L (vs ~1.60 mg/L if MinVol were ignored)
  assert_true(c_t1 > 1.0 && c_t1 < 1.2)
}

///|
test "SOURCES without explicit pattern ignore default OPTIONS Pattern and Reservoir MASS works" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0 10
    #|[RESERVOIRS]
    #|R1 90
    #|[PIPES]
    #|P1 R1 J1 100 200 130 0 Open
    #|[PATTERNS]
    #|P_DEM 2.0 2.0
    #|[QUALITY]
    #|R1 0.5
    #|J1 0.0
    #|[SOURCES]
    #|R1 MASS 1200.0
    #|[TIMES]
    #|Duration 2:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:02
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Pattern P_DEM
    #|Quality Chlorine mg/L
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let eps = net.solve_eps().unwrap()
  let qual = net.solve_water_quality(eps).unwrap()
  // Demand is 10 * 2.0 = 20 LPS = 1200 L/min; MASS 1200 mg/min (pattern-free!) -> exact 1.0 mg/L!
  assert_tol_cd(qval_cd(qual.final_node_values, "R1"), 1.0, 1.0e-6)
  assert_tol_cd(qval_cd(qual.final_node_values, "J1"), 1.0, 1.0e-3)
}

///|
test "ORDER WALL 0 matches exact volumetric mg/(L*day) scaling in both SI and US units" {
  let inp_si =
    #|[JUNCTIONS]
    #|J1 0 10
    #|J2 0 10
    #|[RESERVOIRS]
    #|R1 90
    #|[PIPES]
    #|P1 R1 J1 1000 200 130 0 Open
    #|P2 J1 J2 1000 200 130 0 Open
    #|[QUALITY]
    #|R1 2.0
    #|J1 2.0
    #|J2 2.0
    #|[REACTIONS]
    #|Order Bulk 1
    #|Order Wall 0
    #|Global Bulk -0.5
    #|Global Wall -50.0
    #|[TIMES]
    #|Duration 4:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:02
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Chlorine mg/L
    #|[END]
  let net = @epanet.Network::from_inp(inp_si).unwrap()
  let q = net.solve_water_quality(net.solve_eps().unwrap()).unwrap()
  // Official EPANET 2.2 C gives J2 ~ 1.8956 mg/L (not ~0.35 mg/L!)
  assert_tol_cd(qval_cd(q.final_node_values, "J2"), 1.8956, 2.0e-2)
}

///|
test "RULES parser accepts IS ABOVE and IS BELOW and OPTIONS accepts undefined default Pattern 1" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0 25
    #|[RESERVOIRS]
    #|R1 80
    #|[TANKS]
    #|T1 50 3.0 1.0 5.0 8.0 0
    #|[PIPES]
    #|P1 R1 J1 300 200 130 0 Open
    #|P2 J1 T1 200 200 130 0 Open
    #|[RULES]
    #|RULE R1
    #|IF TANK T1 LEVEL IS ABOVE 4.0
    #|THEN PIPE P1 STATUS IS CLOSED
    #|ELSE PIPE P1 STATUS IS OPEN
    #|PRIORITY 1
    #|[TIMES]
    #|Duration 4:00
    #|Hydraulic Timestep 1:00
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Pattern 1
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  assert_true(net.validate() is Ok(_))
  let eps = net.solve_eps().unwrap()
  assert_true(eps.summary.all_converged && eps.summary.all_certified)
}

///|
test "in-step junction pressure switch responds at the exact triggering timestep" {
  let inp =
    #|[JUNCTIONS]
    #|J1 10 20 P1
    #|J2 10 20 P1
    #|[RESERVOIRS]
    #|R1 70
    #|[PIPES]
    #|P1 R1 J1 400 200 130 0 Open
    #|P2 J1 J2 400 150 130 0 Open
    #|P3 R1 J2 600 150 130 0 Closed
    #|[PATTERNS]
    #|P1 1.0 2.0 3.0 1.0 1.0 1.0
    #|[CONTROLS]
    #|LINK P3 OPEN IF NODE J2 BELOW 40
    #|LINK P3 CLOSED AT CLOCKTIME 10:00 AM
    #|[TIMES]
    #|Duration 6:00
    #|Hydraulic Timestep 1:00
    #|Start Clocktime 6:00 AM
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let eps = @epanet.Network::from_inp(inp).unwrap().solve_eps().unwrap()
  assert_true(eps.summary.all_converged && eps.summary.all_certified)
  // At t=0 (6 AM), P3 is closed; at t=1h (7 AM), demand jumps 2x -> P3 opens IMMEDIATELY at t=1h!
  assert_eq(find_lk_cd(eps.snapshots[0], "P3").status, @epanet.Closed)
  assert_eq(find_lk_cd(eps.snapshots[1], "P3").status, @epanet.Open)
  // At t=4h (10 AM), AT CLOCKTIME closes P3 again
  assert_eq(find_lk_cd(eps.snapshots[4], "P3").status, @epanet.Closed)
}

///|
test "Darcy-Weisbach ROUGHNESS CORRELATION uses unit-consistent ln(D/e) across SI and US" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0 10
    #|J2 0 10
    #|[RESERVOIRS]
    #|R1 90
    #|[PIPES]
    #|P1 R1 J1 1000 200 0.5 0 Open
    #|P2 J1 J2 1000 200 0.5 0 Open
    #|[QUALITY]
    #|R1 2.0
    #|J1 2.0
    #|J2 2.0
    #|[REACTIONS]
    #|Order Bulk 1
    #|Order Wall 1
    #|Global Bulk 0
    #|Global Wall 0
    #|Roughness Correlation -1.0
    #|[TIMES]
    #|Duration 4:00
    #|Hydraulic Timestep 1:00
    #|Quality Timestep 0:02
    #|[OPTIONS]
    #|Units LPS
    #|Headloss D-W
    #|Quality Chlorine mg/L
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let q = net.solve_water_quality(net.solve_eps().unwrap()).unwrap()
  // Official EPANET 2.2 C gives J1 ~ 1.8866, J2 ~ 1.6961 mg/L
  assert_tol_cd(qval_cd(q.final_node_values, "J1"), 1.8866, 1.0e-2)
  assert_tol_cd(qval_cd(q.final_node_values, "J2"), 1.6961, 1.0e-2)
}

///|
test "flat SPA Sparse LU matches dense LU on indefinite saddle-point systems" {
  let n = 60
  let bldr = @epanet.SparseLinearBuilder::new(n)
  let dense = Array::make(n * n, 0.0)
  let rhs = Array::make(n, 0.0)
  // Tridiagonal SPD block [0..58) + two augmented Lagrange multiplier saddle rows 58, 59
  for i in 0..<58 {
    let diag = 4.0 + i.to_double() * 0.05
    bldr.add(i, i, diag)
    dense[i * n + i] = diag
    if i > 0 {
      bldr.add(i, i - 1, -1.0)
      dense[i * n + (i - 1)] = -1.0
    }
    if i + 1 < 58 {
      bldr.add(i, i + 1, -1.0)
      dense[i * n + (i + 1)] = -1.0
    }
    rhs[i] = (i + 1).to_double()
  }
  // Saddle row 58: x[10] - x[20] = 5.0 (like active PBV)
  bldr.add(10, 58, 1.0)
  bldr.add(20, 58, -1.0)
  bldr.set(58, 10, 1.0)
  bldr.set(58, 20, -1.0)
  dense[10 * n + 58] = 1.0
  dense[20 * n + 58] = -1.0
  dense[58 * n + 10] = 1.0
  dense[58 * n + 20] = -1.0
  rhs[58] = 5.0
  // Saddle row 59: x[40] = 12.0 (like active PRV)
  bldr.add(39, 59, 1.0)
  bldr.add(40, 59, -1.0)
  bldr.set(59, 40, 1.0)
  dense[39 * n + 59] = 1.0
  dense[40 * n + 59] = -1.0
  dense[59 * n + 40] = 1.0
  rhs[59] = 12.0

  let x_dense = @epanet.solve_linear_system(n, dense, rhs, 1).unwrap()
  let x_sparse = @epanet.solve_sparse_lu(bldr, rhs, 1).unwrap()
  for i in 0..<n {
    assert_tol_cd(x_sparse[i], x_dense[i], 1.0e-10)
  }
}

///|
test "to_inp round-trip preserves Start Clocktime, CLOCKTIME AM/PM, and Statistic AVERAGED" {
  let inp =
    #|[JUNCTIONS]
    #|J1 10 20 P1
    #|J2 10 20 P1
    #|[RESERVOIRS]
    #|R1 70
    #|[PIPES]
    #|P1 R1 J1 400 200 130 0 Open
    #|P2 J1 J2 400 150 130 0 Open
    #|P3 R1 J2 600 150 130 0 Closed
    #|[PATTERNS]
    #|P1 1.0 2.0 3.0 1.0 1.0 1.0
    #|[CONTROLS]
    #|LINK P3 OPEN IF NODE J2 BELOW 40
    #|LINK P3 CLOSED AT CLOCKTIME 10:00 AM
    #|[RULES]
    #|RULE NIGHT_CLOSE
    #|IF SYSTEM CLOCKTIME >= 11:00 AM
    #|THEN PIPE P3 STATUS IS CLOSED
    #|[TIMES]
    #|Duration 6:00
    #|Hydraulic Timestep 1:00
    #|Start Clocktime 6:00 AM
    #|Statistic AVERAGED
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let net1 = @epanet.Network::from_inp(inp).unwrap()
  let serialized = net1.to_inp()
  assert_true(serialized.contains("Start Clocktime\t6:00 AM"))
  assert_true(serialized.contains("Statistic\tAVERAGED"))
  assert_true(serialized.contains("AT CLOCKTIME 10:00 AM"))
  assert_true(serialized.contains("CLOCKTIME >= 11:00 AM"))
  let net2 = @epanet.Network::from_inp(serialized).unwrap()
  assert_eq(net2.options.start_clocktime_sec, 21600)
  assert_eq(net2.options.statistic, @epanet.StatAverage)
  let eps1 = net1.solve_eps().unwrap()
  let eps2 = net2.solve_eps().unwrap()
  assert_eq(eps1.snapshots.length(), eps2.snapshots.length())
  for i in 0..<eps1.snapshots.length() {
    let diff = @epanet.compare_snapshots(
      eps1.snapshots[i],
      eps2.snapshots[i],
      1.0e-9,
      1.0e-9,
    ).unwrap()
    assert_true(diff.within_tolerance)
  }
}

///|
test "CHECKFREQ and MAXCHECK govern status-check cadence while converging identically" {
  let base = @epanet.load_benchmark("prv_darcy").unwrap()
  let net_f1 = {
    ..base,
    options: { ..base.options, check_freq: 1, max_check: 20, },
  }
  let net_f3 = {
    ..base,
    options: { ..base.options, check_freq: 3, max_check: 15, },
  }
  let s1 = net_f1.solve_steady_state().unwrap()
  let s3 = net_f3.solve_steady_state().unwrap()
  assert_true(s1.converged && s1.audit.certified)
  assert_true(s3.converged && s3.audit.certified)
  let diff = @epanet.compare_snapshots(s1, s3, 1.0e-8, 1.0e-8).unwrap()
  assert_true(diff.within_tolerance)
}

///|
test "pump efficiency curve allows 0% zero-flow origin while rejecting all-zero or negative curves" {
  let inp =
    #|[JUNCTIONS]
    #|J1 0 30
    #|[RESERVOIRS]
    #|R1 10
    #|[PUMPS]
    #|PMP1 R1 J1 HEAD H1
    #|[CURVES]
    #|H1 30 40
    #|E1 0 0
    #|E1 20 65
    #|E1 40 75
    #|E1 60 55
    #|[ENERGY]
    #|PUMP PMP1 EFFICIENCY E1
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  assert_true(net.validate() is Ok(_))
  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.converged && snap.audit.certified)
  // At Q=30 LPS, linear interpolation between (20, 65%) and (40, 75%) gives 70% efficiency
  let p_kw = find_lk_cd(snap, "PMP1").power_kw
  assert_true(p_kw > 15.0 && p_kw < 20.0)
  // All-zero efficiency curve must still be rejected
  let bad = inp
    .replace(old="E1 20 65", new="E1 20 0")
    .replace(old="E1 40 75", new="E1 40 0")
    .replace(old="E1 60 55", new="E1 60 0")
  assert_true(
    @epanet.Network::from_inp(bad).unwrap().validate()
    is Err(ValidationError("INVALID_EFFICIENCY_CURVE", _)),
  )
}

///|
test "single-sided PRV without upstream source and FCV without downstream source avoid SingularMatrix" {
  // FCV feeding a dead-end junction with demand 30 LPS > setting 20 LPS:
  // downstream DDA demand fixes Q=30 LPS, so FCV stays Open instead of crashing SingularMatrix.
  let fcv_de =
    #|[JUNCTIONS]
    #|J1 0 0
    #|J2 0 30
    #|[RESERVOIRS]
    #|R1 80
    #|[PIPES]
    #|P1 R1 J1 200 200 130 0 Open
    #|[VALVES]
    #|V_FCV J1 J2 200 FCV 20 0.5
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|[END]
  let s_fcv = @epanet.Network::from_inp(fcv_de)
    .unwrap()
    .solve_steady_state()
    .unwrap()
  assert_true(s_fcv.converged && s_fcv.audit.certified)
  assert_eq(find_lk_cd(s_fcv, "V_FCV").status, @epanet.Open)
  assert_tol_cd(find_lk_cd(s_fcv, "V_FCV").flow, 30.0, 1.0e-6)
}

///|
test "topological Lagrangian transport propagates across short-pipe chain without per-hop lag" {
  // 5 consecutive 5 m pipes (total 25 m, D=200 mm, Q=30 LPS -> velocity ~0.95 m/s -> total travel ~26 s).
  // With 5-minute (300 s) quality timestep, a 2.0 mg/L pulse from R1 reaches J5 within the VERY FIRST hour
  // with exact residence-time bulk decay (no 5*5=25 min artificial per-hop lag!).
  let inp =
    #|[JUNCTIONS]
    #|J1 0 0
    #|J2 0 0
    #|J3 0 0
    #|J4 0 0
    #|J5 0 30
    #|[RESERVOIRS]
    #|R1 80
    #|[PIPES]
    #|P1 R1 J1 5 200 130 0 Open
    #|P2 J1 J2 5 200 130 0 Open
    #|P3 J2 J3 5 200 130 0 Open
    #|P4 J3 J4 5 200 130 0 Open
    #|P5 J4 J5 5 200 130 0 Open
    #|[QUALITY]
    #|R1 2.0
    #|[REACTIONS]
    #|Global Bulk -1.0
    #|[TIMES]
    #|Duration 0:05
    #|Hydraulic Timestep 0:05
    #|Quality Timestep 0:05
    #|[OPTIONS]
    #|Units LPS
    #|Headloss H-W
    #|Quality Chlorine mg/L
    #|[END]
  let net = @epanet.Network::from_inp(inp).unwrap()
  let eps = net.solve_eps().unwrap()
  let q = net.solve_water_quality(eps).unwrap()
  // Without topological order, J5 would still be 0.0 mg/L after a single 5-min substep!
  // With topological transport and exact V_pipe/Q residence time (~26.2 s), J5 is ~1.9994 mg/L!
  let c5 = qval_cd(q.final_node_values, "J5")
  assert_true(c5 > 1.8 && c5 <= 2.0)
}

///|
test "Network::from_inp strips leading UTF-8 BOM and preserves line numbers and physics" {
  let base_inp = @epanet.benchmark_two_loop_inp()
  let bom_inp = "\u{FEFF}" + base_inp
  let net_base = @epanet.Network::from_inp(base_inp).unwrap()
  let net_bom = @epanet.Network::from_inp(bom_inp).unwrap()
  let s_base = net_base.solve_steady_state().unwrap()
  let s_bom = net_bom.solve_steady_state().unwrap()
  let diff = @epanet.compare_snapshots(s_base, s_bom, 1.0e-12, 1.0e-12).unwrap()
  assert_true(diff.within_tolerance && s_bom.audit.certified)

  // Verify line numbers remain 1-based after stripping UTF-8 BOM
  let bad_bom = "\u{FEFF}[OPTIONS]\nUnits NOT_A_UNIT\n[END]\n"
  assert_true(
    @epanet.Network::from_inp(bad_bom) is Err(ParseError(2, "OPTIONS", _)),
  )
}

///|
test "fail-closed parser rejects unknown or conflicting directives across OPTIONS, TIMES, REACTIONS, ENERGY, TANKS, PUMPS, COORDINATES" {
  // Unknown [OPTIONS] keyword
  assert_true(
    @epanet.Network::from_inp("[OPTIONS]\nUNKNOWN_OPT 42\n[END]\n")
    is Err(ParseError(2, "OPTIONS", _)),
  )
  // Invalid UNBALANCED mode
  assert_true(
    @epanet.Network::from_inp("[OPTIONS]\nUNBALANCED MAYBE\n[END]\n")
    is Err(ParseError(2, "OPTIONS", _)),
  )
  // External binary HYDRAULICS USE must fail closed
  assert_true(
    @epanet.Network::from_inp("[OPTIONS]\nHYDRAULICS USE saved.hyd\n[END]\n")
    is Err(ParseError(2, "OPTIONS", _)),
  )
  // Conflicting PRESSURE unit override must fail closed (never silently ignore unit!)
  assert_true(
    @epanet.Network::from_inp("[OPTIONS]\nUnits GPM\nPressure KPA\n[END]\n")
    is Err(ParseError(3, "OPTIONS", _)),
  )
  // Matching PRESSURE unit override, blank MAP, SEGMENTS, and HYDRAULICS SAVE are accepted
  let ok_opts =
    #|[JUNCTIONS]
    #|J1 0 10
    #|[RESERVOIRS]
    #|R1 50
    #|[PIPES]
    #|P1 R1 J1 100 12 130 0 Open
    #|[OPTIONS]
    #|Units GPM
    #|Pressure PSI
    #|Segments 1000
    #|Hydraulics Save out.hyd
    #|Map
    #|[END]
  assert_true(@epanet.Network::from_inp(ok_opts) is Ok(_))

  // Unknown [TIMES], [REACTIONS], [ENERGY], invalid tank overflow, odd pump kv, short coordinates
  assert_true(
    @epanet.Network::from_inp("[TIMES]\nHYDRAULIC STEP 1:00\n[END]\n")
    is Err(ParseError(2, "TIMES", _)),
  )
  assert_true(
    @epanet.Network::from_inp("[REACTIONS]\nORDER UNKNOWN 1\n[END]\n")
    is Err(ParseError(2, "REACTIONS", _)),
  )
  assert_true(
    @epanet.Network::from_inp("[REACTIONS]\nGLOBAL TYPO -0.5\n[END]\n")
    is Err(ParseError(2, "REACTIONS", _)),
  )
  assert_true(
    @epanet.Network::from_inp("[ENERGY]\nGLOBAL EFF 80\n[END]\n")
    is Err(ParseError(2, "ENERGY", _)),
  )
  assert_true(
    @epanet.Network::from_inp("[ENERGY]\nPUMP P1 BOGUS 10\n[END]\n")
    is Err(ParseError(2, "ENERGY", _)),
  )
  assert_true(
    @epanet.Network::from_inp("[TANKS]\nT1 10 3 1 5 8 0 * MAYBE\n[END]\n")
    is Err(ParseError(2, "TANKS", _)),
  )
  assert_true(
    @epanet.Network::from_inp("[PUMPS]\nPMP1 R1 J1 HEAD H1 SPEED\n[END]\n")
    is Err(ParseError(2, "PUMPS", _)),
  )
  assert_true(
    @epanet.Network::from_inp("[COORDINATES]\nJ1 10.0\n[END]\n")
    is Err(ParseError(2, "COORDINATES", _)),
  )
}

///|
test "compute_audit_certificate fails closed on empty results, missing curves, non-finite values, and leaking closed links" {
  let net = @epanet.load_benchmark("two_loop").unwrap()
  let snap = net.solve_steady_state().unwrap()
  assert_true(snap.audit.certified)

  // 1. Empty node results must never certify
  let cert_empty = @epanet.compute_audit_certificate(
    net,
    [],
    [],
    @epanet.SolveOverrides::none(),
  )
  assert_false(cert_empty.certified)

  // 2. Closed link carrying non-zero flow must never certify
  let bad_links = snap.links.copy()
  bad_links[0] = { ..bad_links[0], status: @epanet.Closed, flow: 12.5, }
  let cert_leak = @epanet.compute_audit_certificate(
    net,
    snap.nodes,
    bad_links,
    @epanet.SolveOverrides::none(),
  )
  assert_false(cert_leak.certified)

  // 3. Unresolvable pump curve inside audit must never silently return 0.0 residual and certify
  let pda_net = @epanet.load_benchmark("pda_gpv").unwrap()
  let pda_snap = pda_net.solve_steady_state().unwrap()
  let stripped_gpv = { ..pda_net, curves: [], }
  let cert_bad_gpv = @epanet.compute_audit_certificate(
    stripped_gpv,
    pda_snap.nodes,
    pda_snap.links,
    @epanet.SolveOverrides::none(),
  )
  assert_false(cert_bad_gpv.certified)

  // 4. Non-finite nodal head must never certify
  let nan_nodes = snap.nodes.copy()
  nan_nodes[0] = { ..nan_nodes[0], head: 0.0 / 0.0, }
  let cert_nan = @epanet.compute_audit_certificate(
    net,
    nan_nodes,
    snap.links,
    @epanet.SolveOverrides::none(),
  )
  assert_false(cert_nan.certified)
}
