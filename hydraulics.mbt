///|
/// Solve the implicit Colebrook-White equation:
/// `1/sqrt(f) = -2 * log10(rel_roughness / 3.7 + 2.51 / (Re * sqrt(f)))`
/// Seeded by Swamee-Jain and iterated with Newton's method on `x = 1/sqrt(f)` to `< 1e-13`.
/// Returns `(f, df/dRe)` using exact implicit differentiation of Colebrook-White.
pub fn colebrook_white_with_deriv(
  reynolds : Double,
  rel_roughness : Double,
) -> (Double, Double) {
  let eps = if rel_roughness < 0.0 { 0.0 } else { rel_roughness }
  let re = if reynolds < 2000.0 { 2000.0 } else { reynolds }
  // Swamee-Jain initial approximation for x = 1 / sqrt(f)
  let sj_arg = eps / 3.7 + 5.74 / @math.pow(re, 0.9)
  let mut x = -2.0 * @math.log10(sj_arg)
  let ln10 = @math.ln(10.0)
  for _ in 0..<20 {
    let a = eps / 3.7 + 2.51 * x / re
    let g = x + 2.0 * @math.log10(a)
    if g.abs() < 1.0e-13 {
      break
    }
    let dg = 1.0 + 2.0 * (2.51 / re) / (a * ln10)
    x -= g / dg
  }
  let f = 1.0 / (x * x)
  // Exact implicit differentiation of x + (2/ln10)*ln(eps/3.7 + 2.51*x/Re) = 0
  let a = eps / 3.7 + 2.51 * x / re
  let dx_dre = 5.02 * x / (re * (ln10 * re * a + 5.02))
  let df_dre = -2.0 / (x * x * x) * dx_dre
  (f, df_dre)
}

///|
/// Solve the implicit Colebrook-White equation to `< 1e-13` accuracy.
pub fn colebrook_white(reynolds : Double, rel_roughness : Double) -> Double {
  colebrook_white_with_deriv(reynolds, rel_roughness).0
}

///|
/// Exact Colebrook-White / Hagen-Poiseuille / C1 Hermite transitional Darcy-Weisbach
/// friction factor and exact analytical derivative `(f, df/dRe)`.
pub fn darcy_friction_factor_with_deriv(
  reynolds : Double,
  rel_roughness : Double,
) -> (Double, Double) {
  if reynolds <= 0.0 {
    return (64.0, 0.0)
  }
  if reynolds <= 2000.0 {
    // Hagen-Poiseuille laminar flow: f = 64 / Re
    return (64.0 / reynolds, -64.0 / (reynolds * reynolds))
  }
  let eps = if rel_roughness < 0.0 { 0.0 } else { rel_roughness }
  if reynolds >= 4000.0 {
    return colebrook_white_with_deriv(reynolds, eps)
  }
  // Exact C1 cubic Hermite transition between Re=2000 (laminar) and Re=4000 (turbulent)
  let f2000 = 64.0 / 2000.0
  let df2000 = -64.0 / (2000.0 * 2000.0)
  let (f4000, df4000) = colebrook_white_with_deriv(4000.0, eps)
  let span = 2000.0
  let t = (reynolds - 2000.0) / span
  let t2 = t * t
  let t3 = t2 * t
  let h00 = 2.0 * t3 - 3.0 * t2 + 1.0
  let h10 = t3 - 2.0 * t2 + t
  let h01 = -2.0 * t3 + 3.0 * t2
  let h11 = t3 - t2
  let f = h00 * f2000 + h10 * span * df2000 + h01 * f4000 + h11 * span * df4000
  let dh00 = 6.0 * t2 - 6.0 * t
  let dh10 = 3.0 * t2 - 4.0 * t + 1.0
  let dh01 = -6.0 * t2 + 6.0 * t
  let dh11 = 3.0 * t2 - 2.0 * t
  let df_dre = (
      dh00 * f2000 + dh10 * span * df2000 + dh01 * f4000 + dh11 * span * df4000
    ) /
    span
  (f, df_dre)
}

///|
/// Exact Colebrook-White / Hagen-Poiseuille / C1 Hermite transitional Darcy-Weisbach friction factor.
/// Matches US EPA EPANET 2.2 flow regimes while converging turbulent Colebrook-White to machine precision.
pub fn darcy_friction_factor(
  reynolds : Double,
  rel_roughness : Double,
) -> Double {
  darcy_friction_factor_with_deriv(reynolds, rel_roughness).0
}

///|
/// Internal evaluation result of a pipe/valve/pump headloss & derivative in ft and ft/CFS.
/// Convention: `headloss = H_node1 - H_node2` (positive for friction loss in flow direction,
/// negative for pumps adding head when `q > 0`).
pub(all) struct LinkHeadlossEval {
  headloss_ft : Double
  derivative_ft_per_cfs : Double
  friction_factor : Double
}

///|
/// Compute pipe headloss (`H1 - H2` in ft), exact analytical/numerical derivative `dh/dQ` (ft/CFS),
/// and Darcy-equivalent friction factor in internal CFS/ft units.
pub fn eval_pipe_headloss(
  q_cfs : Double,
  length_ft : Double,
  diam_ft : Double,
  roughness : Double,
  minor_loss_k : Double,
  formula : HeadlossFormula,
  units : FlowUnit,
  rel_viscosity : Double,
) -> LinkHeadlossEval {
  let abs_q = q_cfs.abs()
  let sign_q = if q_cfs < 0.0 { -1.0 } else { 1.0 }
  let area = 0.25 * @math.PI * diam_ft * diam_ft
  let k_minor_factor = minor_loss_k / (2.0 * GRAVITY_FT_S2 * area * area)
  // Minimum linear resistance floor prevents singular Jacobians when Q -> 0
  let q_min = 1.0e-7

  match formula {
    HazenWilliams => {
      // EPANET 2.2 Hazen-Williams: h_f = 4.727 * L * C^(-1.852) * D^(-4.8704) * |Q|^1.852 * sgn(Q)
      let n = 1.852
      let r = 4.727 *
        length_ft *
        @math.pow(roughness, -n) *
        @math.pow(diam_ft, -4.8704)
      let q_eff = if abs_q < q_min { q_min } else { abs_q }
      let r_lin = r * @math.pow(q_eff, n - 1.0)
      let hf = if abs_q < q_min {
        r_lin * q_cfs
      } else {
        r * @math.pow(abs_q, n) * sign_q
      }
      let dhf = if abs_q < q_min {
        r_lin
      } else {
        n * r * @math.pow(abs_q, n - 1.0)
      }
      let hm = k_minor_factor * abs_q * q_cfs
      let dhm = 2.0 * k_minor_factor * abs_q
      // Equivalent Darcy f for reporting
      let f_eq = if abs_q > 1.0e-9 {
        let v = abs_q / area
        hf.abs() * diam_ft * 2.0 * GRAVITY_FT_S2 / (length_ft * v * v)
      } else {
        0.0
      }
      {
        headloss_ft: hf + hm,
        derivative_ft_per_cfs: (dhf + dhm).max(1.0e-7),
        friction_factor: f_eq,
      }
    }
    ChezyManning => {
      // EPANET 2.2 Chezy-Manning: h_f = 4.66 * L * n^2 * D^(-5.333) * |Q|^2 * sgn(Q)
      let r = 4.66 *
        length_ft *
        roughness *
        roughness *
        @math.pow(diam_ft, -5.333)
      let q_eff = if abs_q < q_min { q_min } else { abs_q }
      let hf = if abs_q < q_min { r * q_min * q_cfs } else { r * abs_q * q_cfs }
      let dhf = 2.0 * r * q_eff
      let hm = k_minor_factor * abs_q * q_cfs
      let dhm = 2.0 * k_minor_factor * abs_q
      let f_eq = if abs_q > 1.0e-9 {
        let v = abs_q / area
        hf.abs() * diam_ft * 2.0 * GRAVITY_FT_S2 / (length_ft * v * v)
      } else {
        0.0
      }
      {
        headloss_ft: hf + hm,
        derivative_ft_per_cfs: (dhf + dhm).max(1.0e-7),
        friction_factor: f_eq,
      }
    }
    DarcyWeisbach => {
      let nu = WATER_VISCOSITY_FT2S * rel_viscosity
      let eps_ft = dw_roughness_to_ft(roughness, units)
      let rel_eps = eps_ft / diam_ft
      let k_darcy = 8.0 *
        length_ft /
        (@math.PI * @math.PI * GRAVITY_FT_S2 * @math.pow(diam_ft, 5.0))
      let v = abs_q / area
      let re = v * diam_ft / nu
      if re <= 2000.0 {
        // Exact laminar Hagen-Poiseuille: h_f = (128 * nu * L / (pi * g * D^4)) * Q
        let r_lam = 128.0 *
          nu *
          length_ft /
          (@math.PI * GRAVITY_FT_S2 * @math.pow(diam_ft, 4.0))
        let hf = r_lam * q_cfs
        let hm = k_minor_factor * abs_q * q_cfs
        let dhm = 2.0 * k_minor_factor * abs_q
        let f = if re > 1.0e-6 { 64.0 / re } else { 64.0 }
        {
          headloss_ft: hf + hm,
          derivative_ft_per_cfs: (r_lam + dhm).max(1.0e-7),
          friction_factor: f,
        }
      } else {
        let (f, df_dre) = darcy_friction_factor_with_deriv(re, rel_eps)
        let hf = k_darcy * f * abs_q * q_cfs
        // Exact analytical derivative: d(k*f*|Q|*Q)/dQ = k * |Q| * (2*f + Re * df/dRe)
        let dhf = k_darcy * abs_q * (2.0 * f + re * df_dre)
        let hm = k_minor_factor * abs_q * q_cfs
        let dhm = 2.0 * k_minor_factor * abs_q
        {
          headloss_ft: hf + hm,
          derivative_ft_per_cfs: (dhf + dhm).max(1.0e-7),
          friction_factor: f,
        }
      }
    }
  }
}

///|
/// Fitted internal pump curve model in CFS / ft.
pub(all) enum FittedPumpCurve {
  /// Constant power pump: `h_gain = power_ftlbfs / (gamma * sg * Q)`.
  ConstPower(Double)
  /// Power-law centrifugal curve (1-point or 3-point EPANET fit): `h_gain = h0 - r * Q^n`.
  PowerLaw(Double, Double, Double) // (h0_ft, r, n)
  /// Piecewise-linear curve points `(q_cfs, h_ft)` with strictly increasing `q_cfs`.
  Piecewise(Array[(Double, Double)])
}

///|
/// Fit an EPANET pump specification into internal CFS/ft coordinates.
pub fn fit_pump_curve(
  spec : PumpSpec,
  curves : Array[Curve],
  units : FlowUnit,
) -> Result[FittedPumpCurve, EpanetError] {
  match spec {
    Power(pw) => Ok(ConstPower(pump_power_to_ftlbfs(pw, units)))
    HeadCurve(cid) => {
      let mut found : Curve? = None
      for c in curves {
        if c.id == cid {
          found = Some(c)
          break
        }
      }
      match found {
        None => Err(UnknownElement("pump curve: " + cid))
        Some(c) => {
          let pts : Array[(Double, Double)] = []
          for pt in c.points {
            pts.push((flow_to_cfs(pt.x, units), length_to_ft(pt.y, units)))
          }
          if pts.length() == 1 {
            // Standard EPANET 1-point design curve: h0 = 4/3 * Hd, n = 2, r = (h0 - Hd) / Qd^2
            let (qd, hd) = pts[0]
            let h0 = 4.0 / 3.0 * hd
            let r = (h0 - hd) / (qd * qd)
            Ok(PowerLaw(h0, r, 2.0))
          } else if pts.length() == 3 &&
            pts[0].0 == 0.0 &&
            pts[0].1 > pts[1].1 &&
            pts[1].1 > pts[2].1 {
            // Standard EPANET 3-point power-law fit: H = h0 - r * Q^n
            let h0 = pts[0].1
            let (q1, h1) = pts[1]
            let (q2, h2) = pts[2]
            let n = @math.ln((h0 - h2) / (h0 - h1)) / @math.ln(q2 / q1)
            let r = (h0 - h1) / @math.pow(q1, n)
            if n > 0.0 && r > 0.0 && n.is_finite() && r.is_finite() {
              Ok(PowerLaw(h0, r, n))
            } else {
              Ok(Piecewise(pts))
            }
          } else {
            Ok(Piecewise(pts))
          }
        }
      }
    }
  }
}

///|
/// Evaluate pump headloss (`H1 - H2 = -H_gain` in ft) and derivative `dh/dQ` (always positive
/// because head gain decreases with increasing flow) at relative speed `speed`.
pub fn eval_pump_headloss(
  q_cfs : Double,
  curve : FittedPumpCurve,
  speed : Double,
  sp_grav : Double,
) -> LinkHeadlossEval {
  let spd = if speed <= 1.0e-6 { 1.0e-6 } else { speed }
  let q_pos = if q_cfs < 1.0e-6 { 1.0e-6 } else { q_cfs }
  match curve {
    ConstPower(pw_ftlbfs) => {
      // EPANET 2.2 constant-power pump: H_gain = (P * speed^3) / (gamma_water * Q)
      let _ = sp_grav
      let coeff = pw_ftlbfs * spd * spd * spd / WATER_GAMMA_LB_FT3
      let h_gain = coeff / q_pos
      let dh_dq = coeff / (q_pos * q_pos)
      // Smooth clamping near zero flow to keep Jacobian finite
      let max_h = 1.0e6
      let h_clamped = if h_gain > max_h { max_h } else { h_gain }
      {
        headloss_ft: -h_clamped,
        derivative_ft_per_cfs: dh_dq.max(1.0e-4).min(1.0e8),
        friction_factor: 0.0,
      }
    }
    PowerLaw(h0, r, n) => {
      // Affinity laws: H(Q, s) = s^2 * H(Q / s, 1) = s^2 * h0 - r * s^(2 - n) * Q^n
      let h_shutoff = spd * spd * h0
      let r_eff = r * @math.pow(spd, 2.0 - n)
      if q_cfs <= 0.0 {
        // Steep positive slope for reverse flow to push solver back to Q >= 0
        let slope = (n * r_eff * @math.pow(1.0e-4, n - 1.0)).max(1.0)
        {
          headloss_ft: -h_shutoff + slope * q_cfs,
          derivative_ft_per_cfs: slope,
          friction_factor: 0.0,
        }
      } else {
        let h_gain = h_shutoff - r_eff * @math.pow(q_cfs, n)
        let dh = (n * r_eff * @math.pow(q_cfs, n - 1.0)).max(1.0e-5)
        {
          headloss_ft: -h_gain,
          derivative_ft_per_cfs: dh,
          friction_factor: 0.0,
        }
      }
    }
    Piecewise(pts) => {
      // Affinity law scaling: q_ref = q / spd, h_gain = spd^2 * h_ref(q_ref)
      let q_ref = q_cfs / spd
      let npts = pts.length()
      if npts == 1 {
        let h_gain = spd * spd * pts[0].1
        return {
          headloss_ft: -h_gain,
          derivative_ft_per_cfs: 1.0e-3,
          friction_factor: 0.0,
        }
      }
      let mut seg = 0
      if q_ref <= pts[0].0 {
        seg = 0
      } else if q_ref >= pts[npts - 1].0 {
        seg = npts - 2
      } else {
        for i in 0..<(npts - 1) {
          if q_ref >= pts[i].0 && q_ref <= pts[i + 1].0 {
            seg = i
            break
          }
        }
      }
      let (x0, y0) = pts[seg]
      let (x1, y1) = pts[seg + 1]
      let slope_ref = (y1 - y0) / (x1 - x0) // <= 0
      let h_ref = y0 + slope_ref * (q_ref - x0)
      let h_gain = spd * spd * h_ref
      // d(-h_gain)/dQ = -spd * slope_ref >= 0
      let dh = (-spd * slope_ref).max(1.0e-5)
      { headloss_ft: -h_gain, derivative_ft_per_cfs: dh, friction_factor: 0.0, }
    }
  }
}

///|
/// Shutoff head (at Q = 0) of a fitted pump curve at relative speed `speed` in ft.
pub fn pump_shutoff_head_ft(curve : FittedPumpCurve, speed : Double) -> Double {
  let spd = if speed <= 0.0 { 0.0 } else { speed }
  match curve {
    ConstPower(_) => 1.0e9
    PowerLaw(h0, _, _) => spd * spd * h0
    Piecewise(pts) =>
      if pts.length() == 0 {
        0.0
      } else if pts.length() == 1 || pts[0].0 == 0.0 {
        spd * spd * pts[0].1
      } else {
        let (x0, y0) = pts[0]
        let (x1, y1) = pts[1]
        let slope = (y1 - y0) / (x1 - x0)
        spd * spd * (y0 - slope * x0)
      }
  }
}

///|
/// Evaluate pump wire-to-water efficiency fraction in `(0, 1]` at flow `q_cfs` and relative speed `speed`.
/// When `efficiency_curve_id` is `Some(cid)`, performs EPANET 2.2 piecewise-linear interpolation on
/// `(Q_ref, eff_pct)` with affinity-law speed scaling (`Q_ref = |Q| / speed`), clamped to curve endpoints.
pub fn eval_pump_efficiency(
  q_cfs : Double,
  speed : Double,
  base_eff : Double,
  efficiency_curve_id : String?,
  curves : Array[Curve],
  units : FlowUnit,
) -> Double {
  match efficiency_curve_id {
    None => base_eff.max(0.01).min(1.0)
    Some(cid) => {
      for c in curves {
        if c.id == cid && c.points.length() > 0 {
          let spd = if speed > 1.0e-9 { speed } else { 1.0 }
          let q_u = cfs_to_flow(q_cfs.abs() / spd, units)
          let pts = c.points
          let n = pts.length()
          let eff_pct = if n == 1 || q_u <= pts[0].x {
            pts[0].y
          } else if q_u >= pts[n - 1].x {
            pts[n - 1].y
          } else {
            let mut val = pts[0].y
            for i in 0..<(n - 1) {
              if q_u >= pts[i].x && q_u <= pts[i + 1].x {
                let dx = pts[i + 1].x - pts[i].x
                let frac = if dx.abs() > 1.0e-12 {
                  (q_u - pts[i].x) / dx
                } else {
                  0.0
                }
                val = pts[i].y + frac * (pts[i + 1].y - pts[i].y)
                break
              }
            }
            val
          }
          return (eff_pct / 100.0).max(0.01).min(1.0)
        }
      }
      base_eff.max(0.01).min(1.0)
    }
  }
}

///|
/// Evaluate open minor-loss valve headloss: `h = (K / (2*g*A^2)) * |Q| * Q` (plus small linear floor).
pub fn eval_minor_loss_valve(
  q_cfs : Double,
  diam_ft : Double,
  minor_loss_k : Double,
) -> LinkHeadlossEval {
  let area = 0.25 * @math.PI * diam_ft * diam_ft
  let k_eff = if minor_loss_k > 0.0 { minor_loss_k } else { 0.02 }
  let r = k_eff / (2.0 * GRAVITY_FT_S2 * area * area)
  let abs_q = q_cfs.abs()
  let q_eff = abs_q.max(1.0e-7)
  let h = if abs_q < 1.0e-7 { r * 1.0e-7 * q_cfs } else { r * abs_q * q_cfs }
  let dh = (2.0 * r * q_eff).max(1.0e-7)
  { headloss_ft: h, derivative_ft_per_cfs: dh, friction_factor: 0.0, }
}

///|
/// Fit a General Purpose Valve (`GPV`) headloss-vs-flow curve into internal `(Q_cfs, h_ft)` points.
pub fn fit_gpv_curve(
  curve_id : String,
  curves : Array[Curve],
  units : FlowUnit,
) -> Result[Array[(Double, Double)], EpanetError] {
  for c in curves {
    if c.id == curve_id {
      let pts : Array[(Double, Double)] = []
      for pt in c.points {
        pts.push((flow_to_cfs(pt.x, units), length_to_ft(pt.y, units)))
      }
      return Ok(pts)
    }
  }
  Err(UnknownElement("GPV headloss curve: " + curve_id))
}

///|
/// Evaluate General Purpose Valve (`GPV`) piecewise-linear headloss `h(Q)` and derivative `dh/dQ`
/// in internal CFS / ft units (antisymmetric for reverse flow).
pub fn eval_gpv_headloss(
  q_cfs : Double,
  pts : Array[(Double, Double)],
) -> LinkHeadlossEval {
  let n = pts.length()
  if n == 0 {
    return {
      headloss_ft: 0.0,
      derivative_ft_per_cfs: 1.0,
      friction_factor: 0.0,
    }
  }
  if n == 1 {
    let slope = if pts[0].0 > 1.0e-9 {
      (pts[0].1 / pts[0].0).max(1.0e-5)
    } else {
      1.0
    }
    return {
      headloss_ft: slope * q_cfs,
      derivative_ft_per_cfs: slope,
      friction_factor: 0.0,
    }
  }
  let aq = q_cfs.abs()
  let sgn = if q_cfs < 0.0 { -1.0 } else { 1.0 }
  let mut seg = 0
  if aq <= pts[0].0 {
    seg = 0
  } else if aq >= pts[n - 1].0 {
    seg = n - 2
  } else {
    for i in 0..<(n - 1) {
      if aq >= pts[i].0 && aq <= pts[i + 1].0 {
        seg = i
        break
      }
    }
  }
  let (x0, y0) = pts[seg]
  let (x1, y1) = pts[seg + 1]
  let slope = ((y1 - y0) / (x1 - x0)).max(1.0e-6)
  let h_mag = if aq < pts[0].0 && pts[0].0 > 1.0e-9 && pts[0].1 > 0.0 {
    pts[0].1 / pts[0].0 * aq
  } else {
    y0 + slope * (aq - x0)
  }
  {
    headloss_ft: sgn * h_mag,
    derivative_ft_per_cfs: slope,
    friction_factor: 0.0,
  }
}

///|
/// Convert a tank water level (`level_ft` above tank bottom) into stored volume (`ft^3`),
/// supporting both cylindrical geometry and custom `[TANKS]` `volume_curve_id`.
pub fn tank_level_to_vol_ft3(
  tank : Tank,
  level_ft : Double,
  curves : Array[Curve],
  units : FlowUnit,
) -> Double {
  match tank.volume_curve_id {
    None => {
      let d_ft = length_to_ft(tank.diameter, units)
      let area = 0.25 * @math.PI * d_ft * d_ft
      if tank.min_volume > 0.0 {
        let min_lvl_ft = length_to_ft(tank.min_level, units)
        let v_min_ft3 = volume_to_ft3(tank.min_volume, units)
        (v_min_ft3 + area * (level_ft - min_lvl_ft)).max(0.0)
      } else {
        area * level_ft.max(0.0)
      }
    }
    Some(cid) => {
      for c in curves {
        if c.id == cid && c.points.length() >= 2 {
          let lvl_u = ft_to_length(level_ft, units)
          let pts = c.points
          let n = pts.length()
          let mut seg = 0
          if lvl_u <= pts[0].x {
            seg = 0
          } else if lvl_u >= pts[n - 1].x {
            seg = n - 2
          } else {
            for i in 0..<(n - 1) {
              if lvl_u >= pts[i].x && lvl_u <= pts[i + 1].x {
                seg = i
                break
              }
            }
          }
          let dx = pts[seg + 1].x - pts[seg].x
          let frac = if dx.abs() > 1.0e-12 {
            (lvl_u - pts[seg].x) / dx
          } else {
            0.0
          }
          let vol_u = pts[seg].y + frac * (pts[seg + 1].y - pts[seg].y)
          return volume_to_ft3(vol_u.max(0.0), units)
        }
      }
      let d_ft = length_to_ft(tank.diameter, units)
      0.25 * @math.PI * d_ft * d_ft * level_ft.max(0.0)
    }
  }
}

///|
/// Inverse of `tank_level_to_vol_ft3`: convert stored volume (`ft^3`) back into water level (`ft`).
pub fn tank_vol_ft3_to_level_ft(
  tank : Tank,
  vol_ft3 : Double,
  curves : Array[Curve],
  units : FlowUnit,
) -> Double {
  match tank.volume_curve_id {
    None => {
      let d_ft = length_to_ft(tank.diameter, units)
      let area = 0.25 * @math.PI * d_ft * d_ft
      if tank.min_volume > 0.0 {
        let min_lvl_ft = length_to_ft(tank.min_level, units)
        let v_min_ft3 = volume_to_ft3(tank.min_volume, units)
        (min_lvl_ft + (vol_ft3 - v_min_ft3) / area).max(0.0)
      } else {
        vol_ft3.max(0.0) / area
      }
    }
    Some(cid) => {
      for c in curves {
        if c.id == cid && c.points.length() >= 2 {
          let vol_u = ft3_to_volume(vol_ft3.max(0.0), units)
          let pts = c.points
          let n = pts.length()
          let mut seg = 0
          if vol_u <= pts[0].y {
            seg = 0
          } else if vol_u >= pts[n - 1].y {
            seg = n - 2
          } else {
            for i in 0..<(n - 1) {
              if vol_u >= pts[i].y && vol_u <= pts[i + 1].y {
                seg = i
                break
              }
            }
          }
          let dy = pts[seg + 1].y - pts[seg].y
          let frac = if dy.abs() > 1.0e-12 {
            (vol_u - pts[seg].y) / dy
          } else {
            0.0
          }
          let lvl_u = pts[seg].x + frac * (pts[seg + 1].x - pts[seg].x)
          return length_to_ft(lvl_u, units)
        }
      }
      let d_ft = length_to_ft(tank.diameter, units)
      vol_ft3.max(0.0) / (0.25 * @math.PI * d_ft * d_ft)
    }
  }
}

///|
/// Evaluate Wagner (1988) / EPANET 2.2 Pressure-Driven Analysis (PDA) delivered demand (in CFS)
/// and its analytical head derivative `d(demand)/dH` (in CFS/ft).
pub fn eval_pda_demand(
  req_cfs : Double,
  pressure_head_ft : Double,
  pmin_ft : Double,
  preq_ft : Double,
  exponent : Double,
) -> (Double, Double) {
  if req_cfs <= 0.0 {
    return (req_cfs, 0.0)
  }
  if pressure_head_ft <= pmin_ft {
    return (0.0, 0.0)
  }
  if pressure_head_ft >= preq_ft {
    return (req_cfs, 0.0)
  }
  let span = preq_ft - pmin_ft
  let s = (pressure_head_ft - pmin_ft) / span
  let delivered = req_cfs * @math.pow(s, exponent)
  let s_deriv = s.max(1.0e-6)
  let deriv = exponent * req_cfs / span * @math.pow(s_deriv, exponent - 1.0)
  (delivered, deriv)
}

///|
/// Evaluate the inverse virtual-link headloss `h_pda(q) = (Preq - Pmin) * (q / D_req)^(1 / beta)`
/// and its derivative `dh/dq` for Todini / EPANET 2.2 virtual-link Global Gradient PDA.
/// Reformulating Wagner PDA as a monotone virtual link removes the infinite `dD/dH` singularity
/// at `P -> Pmin+` and prevents cross-band Newton oscillation during severe pipe outages.
pub fn eval_pda_virtual_link(
  q_cfs : Double,
  req_cfs : Double,
  span_ft : Double,
  exponent : Double,
) -> LinkHeadlossEval {
  let req = req_cfs.max(1.0e-12)
  let span = span_ft.max(1.0e-6)
  let beta = exponent.max(1.0e-3)
  let inv_exp = 1.0 / beta
  let q_eps = (1.0e-7 * req).max(1.0e-11)
  if q_cfs <= q_eps {
    let r_lin = span / req * @math.pow(q_eps / req, inv_exp - 1.0)
    return {
      headloss_ft: r_lin * q_cfs,
      derivative_ft_per_cfs: r_lin.max(1.0e-7),
      friction_factor: 0.0,
    }
  }
  let frac = q_cfs / req
  let hl = span * @math.pow(frac, inv_exp)
  let dh = (inv_exp * span / req * @math.pow(frac, inv_exp - 1.0)).max(1.0e-7)
  { headloss_ft: hl, derivative_ft_per_cfs: dh, friction_factor: 0.0, }
}
