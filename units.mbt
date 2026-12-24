///|
/// Physical constants used internally in consistent US hydraulic units (ft, s, CFS).
/// These constants match US EPA EPANET 2.2 internal unit architecture.
pub const FT_PER_METER : Double = 3.280839895013123

///|
pub const METER_PER_FT : Double = 0.3048

///|
pub const GRAVITY_FT_S2 : Double = 32.174

///|
/// Kinematic viscosity of water at 20 deg C in ft^2/s (EPANET 2.2 `VISCOS`).
pub const WATER_VISCOSITY_FT2S : Double = 0.000011

///|
/// Specific weight of water in lb/ft^3 (62.4 lb/ft^3 -> 0.433333... psi/ft).
pub const WATER_GAMMA_LB_FT3 : Double = 62.4

///|
/// psi per foot of water column at SG = 1.0 (`62.4 / 144.0`).
pub const PSI_PER_FT : Double = 0.43333333333333335

///|
/// Watts per horsepower (mechanical / hydraulic HP).
pub const KW_PER_HP : Double = 0.7456998715822702

///|
/// ft-lbf/s per horsepower.
pub const FTLBFS_PER_HP : Double = 550.0

///|
/// Returns true if the flow unit system uses SI metric lengths/pressures/diameters.
pub fn FlowUnit::is_si(self : FlowUnit) -> Bool {
  match self {
    LPS | LPM | MLD | CMH | CMD => true
    CFS | GPM | MGD | IMGD | AFD => false
  }
}

///|
/// Number of user flow units equal to 1.0 cubic foot per second (CFS).
pub fn FlowUnit::per_cfs(self : FlowUnit) -> Double {
  match self {
    CFS => 1.0
    GPM => 448.83116883116884
    MGD => 0.6463168831168832
    IMGD => 0.5381713467222792
    AFD => 1.9834710743801653
    LPS => 28.316846592
    LPM => 1699.01079552
    MLD => 2.4465755455488
    CMH => 101.9406477312
    CMD => 2446.5755455488
  }
}

///|
/// Convert a volumetric flow from user units to internal CFS (ft^3/s).
pub fn flow_to_cfs(q : Double, units : FlowUnit) -> Double {
  q / units.per_cfs()
}

///|
/// Convert a volumetric flow from internal CFS (ft^3/s) to user units.
pub fn cfs_to_flow(q_cfs : Double, units : FlowUnit) -> Double {
  q_cfs * units.per_cfs()
}

///|
/// Convert a length or elevation or head from user units (ft or m) to internal feet.
pub fn length_to_ft(x : Double, units : FlowUnit) -> Double {
  if units.is_si() {
    x * FT_PER_METER
  } else {
    x
  }
}

///|
/// Convert a length or elevation or head from internal feet to user units (ft or m).
pub fn ft_to_length(x_ft : Double, units : FlowUnit) -> Double {
  if units.is_si() {
    x_ft * METER_PER_FT
  } else {
    x_ft
  }
}

///|
/// Convert a pipe or valve diameter from user units (inches for US, mm for SI) to internal feet.
pub fn diameter_to_ft(d : Double, units : FlowUnit) -> Double {
  if units.is_si() {
    d / 304.8
  } else {
    d / 12.0
  }
}

///|
/// Convert a pipe or valve diameter from internal feet to user units (inches or mm).
pub fn ft_to_diameter(d_ft : Double, units : FlowUnit) -> Double {
  if units.is_si() {
    d_ft * 304.8
  } else {
    d_ft * 12.0
  }
}

///|
/// Convert Darcy-Weisbach roughness from user units (millifeet for US, mm for SI) to feet.
pub fn dw_roughness_to_ft(eps : Double, units : FlowUnit) -> Double {
  if units.is_si() {
    eps / 304.8
  } else {
    eps / 1000.0
  }
}

///|
/// Convert pressure head `(head_ft - elev_ft)` in feet into user pressure units (psi for US, m for SI).
pub fn head_ft_to_pressure(
  pressure_head_ft : Double,
  units : FlowUnit,
  sp_grav : Double,
) -> Double {
  if units.is_si() {
    pressure_head_ft * METER_PER_FT * sp_grav
  } else {
    pressure_head_ft * PSI_PER_FT * sp_grav
  }
}

///|
/// Convert user pressure (psi for US, m for SI) into pressure head in feet.
pub fn pressure_to_head_ft(
  pressure : Double,
  units : FlowUnit,
  sp_grav : Double,
) -> Double {
  if units.is_si() {
    pressure * FT_PER_METER / sp_grav
  } else {
    pressure / (PSI_PER_FT * sp_grav)
  }
}

///|
/// Convert user pump power (HP for US, kW for SI) into internal ft-lbf/s.
pub fn pump_power_to_ftlbfs(power : Double, units : FlowUnit) -> Double {
  if units.is_si() {
    power / KW_PER_HP * FTLBFS_PER_HP
  } else {
    power * FTLBFS_PER_HP
  }
}

///|
/// Convert internal hydraulic shaft power (`gamma * Q_cfs * head_gain_ft` in ft-lbf/s) to wire kW.
pub fn hydraulic_power_kw(
  q_cfs : Double,
  head_gain_ft : Double,
  sp_grav : Double,
  efficiency : Double,
) -> Double {
  if q_cfs <= 0.0 || head_gain_ft <= 0.0 {
    return 0.0
  }
  let eff = if efficiency > 0.01 { efficiency } else { 0.75 }
  let hp = WATER_GAMMA_LB_FT3 *
    sp_grav *
    q_cfs *
    head_gain_ft /
    (FTLBFS_PER_HP * eff)
  hp * KW_PER_HP
}

///|
/// Convert user emitter coefficient `C_u` (such that `Q_u = C_u * P_u^gamma`) to internal CFS / ft^gamma.
pub fn emitter_coeff_to_internal(
  c_user : Double,
  units : FlowUnit,
  sp_grav : Double,
  exponent : Double,
) -> Double {
  if c_user <= 0.0 {
    return 0.0
  }
  // Q_cfs = Q_u / per_cfs = (c_user / per_cfs) * (head_ft * p_per_ft)^exponent
  let p_per_ft = if units.is_si() {
    METER_PER_FT * sp_grav
  } else {
    PSI_PER_FT * sp_grav
  }
  c_user / units.per_cfs() * @math.pow(p_per_ft, exponent)
}

///|
/// Canonical uppercase name of a `FlowUnit` for `.inp` output.
pub fn FlowUnit::to_inp_name(self : FlowUnit) -> String {
  match self {
    CFS => "CFS"
    GPM => "GPM"
    MGD => "MGD"
    IMGD => "IMGD"
    AFD => "AFD"
    LPS => "LPS"
    LPM => "LPM"
    MLD => "MLD"
    CMH => "CMH"
    CMD => "CMD"
  }
}

///|
/// Canonical EPANET code of a `HeadlossFormula` for `.inp` output.
pub fn HeadlossFormula::to_inp_name(self : HeadlossFormula) -> String {
  match self {
    HazenWilliams => "H-W"
    DarcyWeisbach => "D-W"
    ChezyManning => "C-M"
  }
}

///|
/// Convert a volume from user units (`ft^3` for US, `m^3` for SI) to internal `ft^3`.
pub fn volume_to_ft3(vol : Double, units : FlowUnit) -> Double {
  if units.is_si() {
    vol * FT_PER_METER * FT_PER_METER * FT_PER_METER
  } else {
    vol
  }
}

///|
/// Convert a volume from internal `ft^3` to user units (`ft^3` for US, `m^3` for SI).
pub fn ft3_to_volume(vol_ft3 : Double, units : FlowUnit) -> Double {
  if units.is_si() {
    vol_ft3 * METER_PER_FT * METER_PER_FT * METER_PER_FT
  } else {
    vol_ft3
  }
}

///|
/// Canonical EPANET code of a `DemandModel`.
pub fn DemandModel::to_inp_name(self : DemandModel) -> String {
  match self {
    DDA => "DDA"
    PDA => "PDA"
  }
}

///|
/// Canonical EPANET code of a `ValveType` for `.inp` output.
pub fn ValveType::to_inp_name(self : ValveType) -> String {
  match self {
    PRV => "PRV"
    PSV => "PSV"
    PBV => "PBV"
    FCV => "FCV"
    TCV => "TCV"
    GPV => "GPV"
  }
}

///|
/// Canonical EPANET status keyword.
pub fn LinkStatus::to_inp_name(self : LinkStatus) -> String {
  match self {
    Open => "OPEN"
    Closed => "CLOSED"
    Active => "ACTIVE"
  }
}

///|
/// Canonical EPANET `[MIXING]` keyword for a `TankMixingModel`.
pub fn TankMixingModel::to_inp_name(self : TankMixingModel) -> String {
  match self {
    Mixed => "MIXED"
    TwoComp(_) => "2COMP"
    Fifo => "FIFO"
    Lifo => "LIFO"
  }
}

///|
/// Canonical EPANET `[SOURCES]` keyword for a `SourceType`.
pub fn SourceType::to_inp_name(self : SourceType) -> String {
  match self {
    Concen => "CONCEN"
    Mass => "MASS"
    FlowPaced => "FLOWPACED"
    Setpoint => "SETPOINT"
  }
}

///|
/// Canonical EPANET `[TIMES] STATISTIC` keyword.
pub fn TimeStatistic::to_inp_name(self : TimeStatistic) -> String {
  match self {
    StatNone => "NONE"
    StatAverage => "AVERAGED"
    StatMinimum => "MINIMUM"
    StatMaximum => "MAXIMUM"
    StatRange => "RANGE"
  }
}
