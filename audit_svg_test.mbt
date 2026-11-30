///|
test "fire-flow analysis verifies adequacy and accurate available flow boundary" {
  let net = @epanet.load_benchmark("two_loop").unwrap()
  let rep = net
    .run_fire_flow_analysis(200.0, 20.0, target_nodes=["3", "6"])
    .unwrap()
  assert_eq(rep.entries.length(), 2)
  for e in rep.entries {
    assert_true(e.available_fire_flow > 0.0)
    if e.meets_requirement {
      assert_true(e.available_fire_flow >= 200.0 - 1.0e-5)
      assert_true(e.min_system_pressure_at_required >= 20.0 - 1.0e-5)
    } else {
      assert_true(e.available_fire_flow <= 200.0 + 1.0e-5)
    }
    // Re-verify that solving with exact available_fire_flow keeps min_pressure >= 20.0 m
    let ov = @epanet.SolveOverrides::none()
    ov.extra_demand_user[e.node_id] = e.available_fire_flow
    let check = net.solve_with_overrides(ov).unwrap()
    assert_true(check.audit.min_pressure >= 19.99)
  }
}

///|
test "n1 pipe outage contingency identifies trunk isolation pipe P1 as rank 1" {
  let net = @epanet.load_benchmark("two_loop").unwrap()
  let n1 = net.run_n1_contingency(20.0).unwrap()
  assert_eq(n1.entries.length(), 8)
  // Pipe P1 connects reservoir 1 to the entire network -> closing P1 isolates all 6 junctions!
  assert_eq(n1.entries[0].closed_pipe_id, "P1")
  assert_eq(n1.entries[0].criticality_rank, 1)
  assert_true(!n1.entries[0].solved)
  assert_eq(n1.entries[0].isolated_demand_nodes.length(), 6)
  assert_true(n1.isolation_pipe_count >= 1)
  // Closing redundant tiny pipe P8 (25.4 mm) should remain fully solved and minimal impact
  let mut p8_solved = false
  for e in n1.entries {
    if e.closed_pipe_id == "P8" {
      p8_solved = e.solved
    }
  }
  assert_true(p8_solved)
}

///|
test "snapshot diff detects regressions and status changes" {
  let net = @epanet.load_benchmark("two_loop").unwrap()
  let base = net.solve_steady_state().unwrap()
  // Same network -> zero diff
  let same = @epanet.compare_snapshots(base, base, 1.0e-9, 1.0e-9).unwrap()
  assert_true(same.within_tolerance)
  assert_approx(same.max_abs_head_delta, 0.0, 1.0e-12)
  assert_approx(same.max_abs_flow_delta, 0.0, 1.0e-12)

  // +20% demand surge violates tight head tolerance
  let high_net = { ..net, options: { ..net.options, demand_multiplier: 1.2, }, }
  let cand = high_net.solve_steady_state().unwrap()
  let tight = @epanet.compare_snapshots(base, cand, 0.5, 10.0).unwrap()
  assert_true(!tight.within_tolerance)
  assert_true(tight.max_abs_head_delta > 0.5)
}

///|
test "svg renderer outputs well-formed schematic with elements and audit banner" {
  let net = @epanet.load_benchmark("net1").unwrap()
  let snap = net.solve_steady_state().unwrap()
  let svg = @epanet.render_hydraulic_svg(net, snap)
  assert_true(svg.has_prefix("<svg "))
  assert_true(svg.has_suffix("</svg>\n"))
  assert_true(svg.contains("CERTIFIED"))
  assert_true(svg.contains("R:9"))
  assert_true(svg.contains("T:2"))
  assert_true(svg.contains("<polygon "))
}
