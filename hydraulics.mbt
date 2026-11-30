///|
/// Exact Colebrook-White / Hagen-Poiseuille / Dunlop transitional Darcy-Weisbach friction factor.
/// Matches US EPA EPANET 2.2 flow regimes while converging turbulent Colebrook-White to machine precision.
pub fn darcy_friction_factor(
  reynolds : Double,
  rel_roughness : Double,
) -> Double {
  if reynolds <= 0.0 {
    return 64.0
  }
  if reynolds <= 2000.0 {
    // Hagen-Poiseuille laminar flow
    return 64.0 / reynolds
  }
  let eps = if rel_roughness < 0.0 { 0.0 } else { rel_roughness }
  if reynolds >= 4000.0 {
    return colebrook_white(reynolds, eps)
  }
  // Smooth cubic transition between Re=2000 (laminar) and Re=4000 (turbulent),
  // matching EPANET 2.2 Dunlop/cubic interpolation behavior for C1 continuity.
  let f2000 = 64.0 / 2000.0
  let f4000 = colebrook_white(4000.0, eps)
  let df2000 = -64.0 / (2000.0 * 2000.0)
  // Numerical slope of turbulent f at Re=4000
  let h = 1.0
  let df4000 = (
      colebrook_white(4000.0 + h, eps) - colebrook_white(4000.0 - h, eps)
    ) /
    (2.0 * h)
  let span = 2000.0
  let t = (reynolds - 2000.0) / span
  let t2 = t * t
  let t3 = t2 * t
  let h00 = 2.0 * t3 - 3.0 * t2 + 1.0
  let h10 = t3 - 2.0 * t2 + t
  let h01 = -2.0 * t3 + 3.0 * t2
  let h11 = t3 - t2
  h00 * f2000 + h10 * span * df2000 + h01 * f4000 + h11 * span * df4000
}

///|
/// Solve the implicit Colebrook-White equation:
/// `1/sqrt(f) = -2 * log10(rel_roughness / 3.7 + 2.51 / (Re * sqrt(f)))`
/// Seeded by Swamee-Jain and iterated with Newton's method on `x = 1/sqrt(f)` to `< 1e-13`.
pub fn colebrook_white(reynolds : Double, rel_roughness : Double) -> Double {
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
  1.0 / (x * x)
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
        let f = darcy_friction_factor(re, rel_eps)
        let hf = k_darcy * f * abs_q * q_cfs
        // Derivative including df/dQ via central finite difference on Re
        let dq = abs_q * 1.0e-5 + 1.0e-9
        let re_p = (abs_q + dq) / area * diam_ft / nu
        let re_m = (abs_q - dq).max(1.0e-12) / area * diam_ft / nu
        let f_p = darcy_friction_factor(re_p, rel_eps)
        let f_m = darcy_friction_factor(re_m, rel_eps)
        let df_dq = (f_p - f_m) / (abs_q + dq - (abs_q - dq).max(1.0e-12))
        let dhf = k_darcy * (2.0 * f * abs_q + df_dq * abs_q * abs_q)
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
      // H_gain = P / (gamma * sg * Q), scaled by speed^3? Standard EPANET constant-power ignores speed or scales P
      let coeff = pw_ftlbfs / (WATER_GAMMA_LB_FT3 * sp_grav)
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
