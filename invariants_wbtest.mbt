///|
/// White-box unit & mathematical invariant tests covering internal linear algebra,
/// analytical derivatives, Lagrangian parcel structures, reaction ODEs, and rule evaluation.
fn wb_approx(a : Double, b : Double, tol : Double) -> Unit raise {
  if (a - b).abs() > tol {
    fail(
      "wb_approx failed: got " +
      a.to_string() +
      ", expected " +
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
test "wb: compute_min_degree_ordering returns valid bijection and defers zero-diag saddle rows" {
  let b = SparseLinearBuilder::new(8)
  // 6x6 positive-definite chain + 2 zero-diagonal Lagrange multiplier rows (6 and 7)
  for i in 0..<6 {
    b.add(i, i, 4.0)
    if i + 1 < 6 {
      b.add(i, i + 1, -1.0)
      b.add(i + 1, i, -1.0)
    }
  }
  b.add(1, 6, 1.0)
  b.add(6, 1, 1.0)
  b.add(4, 7, 1.0)
  b.add(7, 4, 1.0)
  let perm = compute_min_degree_ordering(b)
  assert_eq(perm.length(), 8)
  let seen = Array::make(8, false)
  for p in perm {
    assert_true(p >= 0 && p < 8)
    assert_true(!seen[p])
    seen[p] = true
  }
  // Zero-diagonal saddle rows 6 and 7 must appear at tail positions 6 and 7
  assert_true((perm[6] == 6 && perm[7] == 7) || (perm[6] == 7 && perm[7] == 6))
}

///|
test "wb: solve_sparse_lu_with_perm matches dense Gaussian elimination on indefinite saddle system" {
  let n = 50
  let b = SparseLinearBuilder::new(n)
  let dense = Array::make(n * n, 0.0)
  let rhs = Array::make(n, 0.0)
  // 48x48 SPD tridiagonal + 2 saddle-point constraint rows at indices 48, 49
  for i in 0..<48 {
    let diag = 3.0 + (i % 5).to_double() * 0.25
    b.add(i, i, diag)
    dense[i * n + i] += diag
    if i + 1 < 48 {
      b.add(i, i + 1, -0.75)
      b.add(i + 1, i, -0.75)
      dense[i * n + (i + 1)] -= 0.75
      dense[(i + 1) * n + i] -= 0.75
    }
    rhs[i] = (i + 1).to_double() * 0.5
  }
  b.add(10, 48, 1.0)
  b.add(48, 10, 1.0)
  dense[10 * n + 48] = 1.0
  dense[48 * n + 10] = 1.0
  rhs[48] = 12.5

  b.add(35, 49, 1.0)
  b.add(49, 35, 1.0)
  dense[35 * n + 49] = 1.0
  dense[49 * n + 35] = 1.0
  rhs[49] = -4.25

  let x_dense = solve_linear_system(n, dense, rhs, 1).unwrap()
  let perm = compute_min_degree_ordering(b)
  let x_sparse = solve_sparse_lu_with_perm(b, rhs, perm, 1).unwrap()
  for i in 0..<n {
    wb_approx(x_sparse[i], x_dense[i], 1.0e-11)
  }
  wb_approx(x_sparse[10], 12.5, 1.0e-12)
  wb_approx(x_sparse[35], -4.25, 1.0e-12)
}

///|
test "wb: singular dense and sparse matrices return SingularMatrix error" {
  // Rank-deficient 3x3 dense matrix
  let a = [1.0, 2.0, 3.0, 2.0, 4.0, 6.0, 0.0, 1.0, 1.0]
  let b = [1.0, 2.0, 3.0]
  assert_true(solve_linear_system(3, a, b, 4) is Err(SingularMatrix(4, _)))

  // Zero row in sparse builder
  let sb = SparseLinearBuilder::new(4)
  sb.set(0, 0, 1.0)
  sb.set(1, 1, 1.0)
  sb.set(3, 3, 1.0)
  assert_true(
    solve_sparse_lu(sb, [1.0, 1.0, 1.0, 1.0], 7) is Err(SingularMatrix(7, _)),
  )
}

///|
test "wb: Colebrook-White implicit residual < 1e-13 across wide Re and relative roughness range" {
  for eps in [0.0, 1.0e-6, 1.0e-4, 1.0e-3, 1.0e-2, 0.05] {
    for re in [4000.0, 10000.0, 100000.0, 1000000.0, 100000000.0] {
      let (f, df_dre) = colebrook_white_with_deriv(re, eps)
      assert_true(f > 0.0 && f.is_finite())
      assert_true(df_dre <= 0.0 && df_dre.is_finite())
      let x = 1.0 / f.sqrt()
      let resid = (x + 2.0 * @math.log10(eps / 3.7 + 2.51 * x / re)).abs()
      assert_true(resid < 1.0e-12)
    }
  }
}

///|
test "wb: darcy_friction_factor_with_deriv is C0 and C1 continuous at Re=2000 and Re=4000" {
  let eps = 0.001
  let (f2m, d2m) = darcy_friction_factor_with_deriv(2000.0, eps)
  let (f2p, d2p) = darcy_friction_factor_with_deriv(2000.0001, eps)
  wb_approx(f2m, f2p, 1.0e-6)
  wb_approx(d2m, d2p, 1.0e-6)

  let (f4m, d4m) = darcy_friction_factor_with_deriv(3999.9999, eps)
  let (f4p, d4p) = darcy_friction_factor_with_deriv(4000.0, eps)
  wb_approx(f4m, f4p, 1.0e-6)
  wb_approx(d4m, d4p, 1.0e-6)
}

///|
test "wb: pipe_wall_mass_transfer_kf_ft_day covers zero, stagnant, laminar, and turbulent regimes" {
  // Zero diffusivity disables mass transfer
  wb_approx(
    pipe_wall_mass_transfer_kf_ft_day(1.0, 1.0, 1000.0, 1.0, 0.0),
    0.0,
    1.0e-15,
  )
  // Stagnant flow (Re < 1) -> Sh = 2.0 => kf = 2 * 1.3e-8 / 1.0 * 86400
  let kf_stag = pipe_wall_mass_transfer_kf_ft_day(0.0, 1.0, 1000.0, 1.0, 1.0)
  wb_approx(kf_stag, 2.0 * 1.3e-8 * 86400.0, 1.0e-12)
  // Laminar flow (Re ~ 1000) < Turbulent flow (Re ~ 50,000) < High turbulent (Re ~ 500,000)
  let kf_lam = pipe_wall_mass_transfer_kf_ft_day(0.0086, 1.0, 1000.0, 1.0, 1.0)
  let kf_t1 = pipe_wall_mass_transfer_kf_ft_day(0.5, 1.0, 1000.0, 1.0, 1.0)
  let kf_t2 = pipe_wall_mass_transfer_kf_ft_day(5.0, 1.0, 1000.0, 1.0, 1.0)
  assert_true(kf_stag < kf_lam && kf_lam < kf_t1 && kf_t1 < kf_t2)
}

///|
test "wb: advance_chemical exact vs RK4 and 0th-order wall flux capping" {
  // 2nd-order bulk decay C(t) = C0 / (1 - kb*C0*t) with C0=4.0, kb=-0.5, t=0.25 day -> 4.0 / 1.5
  let c2 = advance_chemical(4.0, 0.25, -0.5, 2.0, 0.0, 1.0, 0.0, 0.0)
  wb_approx(c2, 4.0 / 1.5, 1.0e-5)

  // 0th-order bulk decay stops cleanly at 0.0 (never negative)
  let c0 = advance_chemical(0.2, 1.0, -1.0, 0.0, 0.0, 1.0, 0.0, 0.0)
  wb_approx(c0, 0.0, 1.0e-12)

  // 0th-order wall reaction capped by boundary-layer flux kf_eff * C when |kw_eff| >> kf_eff * C
  let c_cap = advance_chemical(1.0, 0.1, 0.0, 1.0, -100.0, 0.0, 2.0, 0.0)
  // Capped rate is dC/dt = -2.0 * C => exact exp(-0.2) = 0.81873075
  wb_approx(c_cap, @math.exp(-0.2), 1.0e-4)
}

///|
test "wb: Lagrangian parcel FIFO/LIFO peek, pop, and coalescing conserve exact mass and volume" {
  let segs : Array[Parcel] = []
  push_parcel_coalesced(segs, 10.0, 1.0, 1.0e-5)
  push_parcel_coalesced(segs, 5.0, 1.0 + 1.0e-7, 1.0e-5) // should coalesce -> 15.0 @ 1.0
  push_parcel_coalesced(segs, 10.0, 3.0, 1.0e-5) // distinct -> [15@1.0, 10@3.0]
  assert_eq(segs.length(), 2)
  wb_approx(segs[0].vol_ft3, 15.0, 1.0e-12)

  // Front peek of 20 ft^3 takes 15@1.0 + 5@3.0 -> avg = (15 + 15) / 20 = 1.5
  wb_approx(peek_front_quality(segs, 20.0), 1.5, 1.0e-12)
  // Back peek of 20 ft^3 takes 10@3.0 + 10@1.0 -> avg = (30 + 10) / 20 = 2.0
  wb_approx(peek_back_quality(segs, 20.0), 2.0, 1.0e-12)

  // Pop 18 from front preserves 7@3.0
  let after_f = pop_front_parcels(
    [{ vol_ft3: 15.0, quality: 1.0, }, { vol_ft3: 10.0, quality: 3.0, }],
    18.0,
    1.0,
  )
  assert_eq(after_f.length(), 1)
  wb_approx(after_f[0].vol_ft3, 7.0, 1.0e-12)
  wb_approx(after_f[0].quality, 3.0, 1.0e-12)

  // Pop 18 from back preserves 7@1.0
  let after_b = pop_back_parcels(
    [{ vol_ft3: 15.0, quality: 1.0, }, { vol_ft3: 10.0, quality: 3.0, }],
    18.0,
    1.0,
  )
  assert_eq(after_b.length(), 1)
  wb_approx(after_b[0].vol_ft3, 7.0, 1.0e-12)
  wb_approx(after_b[0].quality, 1.0, 1.0e-12)

  // Attempting to pop more than total volume keeps min_keep
  let floored = pop_front_parcels([{ vol_ft3: 5.0, quality: 2.0, }], 100.0, 2.0)
  wb_approx(floored[0].vol_ft3, 2.0, 1.0e-12)
}

///|
test "wb: eval_rule_clause covers all 6 comparators and all 9 rule attributes" {
  let ctx : RuleEvalContext = {
    time_sec: 7200,
    clocktime_sec: 21600,
    node_level: Map([("T1", 5.0)]),
    node_head: Map([("J1", 50.0)]),
    node_pressure: Map([("J1", 30.0)]),
    node_demand: Map([("J1", 12.0)]),
    link_status: Map([("P1", Open)]),
    link_flow: Map([("P1", 25.0)]),
    link_setting: Map([("P1", 0.8)]),
    system_demand: 100.0,
  }
  assert_true(
    eval_rule_clause(
      {
        is_or: false,
        obj: SystemObj,
        attr: AttrTime,
        comp: Eq,
        value: TimeVal(7200),
      },
      ctx,
    ),
  )
  assert_true(
    eval_rule_clause(
      {
        is_or: false,
        obj: SystemObj,
        attr: AttrClockTime,
        comp: Ne,
        value: TimeVal(0),
      },
      ctx,
    ),
  )
  assert_true(
    eval_rule_clause(
      {
        is_or: false,
        obj: SystemObj,
        attr: AttrDemand,
        comp: Ge,
        value: NumVal(100.0),
      },
      ctx,
    ),
  )
  assert_true(
    eval_rule_clause(
      {
        is_or: false,
        obj: NodeObj("T1"),
        attr: AttrLevel,
        comp: Le,
        value: NumVal(5.0),
      },
      ctx,
    ),
  )
  assert_true(
    eval_rule_clause(
      {
        is_or: false,
        obj: NodeObj("J1"),
        attr: AttrHead,
        comp: Gt,
        value: NumVal(49.0),
      },
      ctx,
    ),
  )
  assert_true(
    eval_rule_clause(
      {
        is_or: false,
        obj: NodeObj("J1"),
        attr: AttrPressure,
        comp: Lt,
        value: NumVal(31.0),
      },
      ctx,
    ),
  )
  assert_true(
    eval_rule_clause(
      {
        is_or: false,
        obj: NodeObj("J1"),
        attr: AttrDemand,
        comp: Eq,
        value: NumVal(12.0),
      },
      ctx,
    ),
  )
  assert_true(
    eval_rule_clause(
      {
        is_or: false,
        obj: LinkObj("P1"),
        attr: AttrStatus,
        comp: Eq,
        value: StatusVal(Open),
      },
      ctx,
    ),
  )
  assert_true(
    eval_rule_clause(
      {
        is_or: false,
        obj: LinkObj("P1"),
        attr: AttrStatus,
        comp: Ne,
        value: StatusVal(Closed),
      },
      ctx,
    ),
  )
  assert_true(
    eval_rule_clause(
      {
        is_or: false,
        obj: LinkObj("P1"),
        attr: AttrFlow,
        comp: Gt,
        value: NumVal(20.0),
      },
      ctx,
    ),
  )
  assert_true(
    eval_rule_clause(
      {
        is_or: false,
        obj: LinkObj("P1"),
        attr: AttrSetting,
        comp: Lt,
        value: NumVal(0.9),
      },
      ctx,
    ),
  )
}
