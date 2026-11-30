///|
/// Flow and dimensional unit system used by an EPANET network.
/// US customary systems (`CFS`, `GPM`, `MGD`, `IMGD`, `AFD`) use feet, inches, and psi.
/// SI metric systems (`LPS`, `LPM`, `MLD`, `CMH`, `CMD`) use meters, millimeters, and meters of head.
#derive(Debug, Eq, ToJson)
pub(all) enum FlowUnit {
  CFS
  GPM
  MGD
  IMGD
  AFD
  LPS
  LPM
  MLD
  CMH
  CMD
}

///|
/// Headloss formula for pipes.
#derive(Debug, Eq, ToJson)
pub(all) enum HeadlossFormula {
  HazenWilliams
  DarcyWeisbach
  ChezyManning
}

///|
/// Operational status of a link (pipe, pump, or valve).
#derive(Debug, Eq, ToJson)
pub(all) enum LinkStatus {
  Open
  Closed
  Active
}

///|
/// Valve type supported by the hydraulic solver.
#derive(Debug, Eq, ToJson)
pub(all) enum ValveType {
  PRV // Pressure Reducing Valve
  PSV // Pressure Sustaining Valve
  PBV // Pressure Breaker Valve
  FCV // Flow Control Valve
  TCV // Throttle Control Valve
}

///|
/// Water quality simulation mode.
#derive(Debug, Eq, ToJson)
pub(all) enum QualityMode {
  None
  Chemical(String)
  Age
  Trace(String)
}

///|
/// Pump hydraulic characteristic specification.
#derive(Debug, Eq, ToJson)
pub(all) enum PumpSpec {
  /// Constant power pump (horsepower in US units, kW in SI units).
  Power(Double)
  /// Head-flow curve ID referencing `Network.curves`.
  HeadCurve(String)
}

///|
/// A 2D (x, y) point on a pump, efficiency, or volume curve.
#derive(Debug, Eq, ToJson)
pub(all) struct CurvePoint {
  x : Double
  y : Double
}

///|
/// Named curve (e.g. pump head-flow curve).
#derive(Debug, Eq, ToJson)
pub(all) struct Curve {
  id : String
  points : Array[CurvePoint]
}

///|
/// Named time-varying demand/speed multiplier pattern.
#derive(Debug, Eq, ToJson)
pub(all) struct TimePattern {
  id : String
  multipliers : Array[Double]
}

///|
/// Demand junction node.
#derive(Debug, Eq, ToJson)
pub(all) struct Junction {
  id : String
  elevation : Double
  base_demand : Double
  pattern_id : String?
  emitter_coeff : Double
  initial_quality : Double
  x : Double?
  y : Double?
}

///|
/// Fixed-head infinite reservoir node.
#derive(Debug, Eq, ToJson)
pub(all) struct Reservoir {
  id : String
  head : Double
  head_pattern_id : String?
  initial_quality : Double
  x : Double?
  y : Double?
}

///|
/// Variable-head cylindrical storage tank node.
#derive(Debug, Eq, ToJson)
pub(all) struct Tank {
  id : String
  elevation : Double
  init_level : Double
  min_level : Double
  max_level : Double
  diameter : Double
  min_volume : Double
  can_overflow : Bool
  initial_quality : Double
  x : Double?
  y : Double?
}

///|
/// Pressurized conduit pipe link.
#derive(Debug, Eq, ToJson)
pub(all) struct Pipe {
  id : String
  node1 : String
  node2 : String
  length : Double
  diameter : Double
  roughness : Double
  minor_loss : Double
  initial_status : LinkStatus
  has_check_valve : Bool
  bulk_coeff : Double?
  wall_coeff : Double?
}

///|
/// Centrifugal or constant-power pump link.
#derive(Debug, Eq, ToJson)
pub(all) struct Pump {
  id : String
  node1 : String
  node2 : String
  spec : PumpSpec
  speed : Double
  speed_pattern_id : String?
  initial_status : LinkStatus
  efficiency : Double
}

///|
/// Control valve link (PRV, PSV, PBV, FCV, or TCV).
#derive(Debug, Eq, ToJson)
pub(all) struct Valve {
  id : String
  node1 : String
  node2 : String
  diameter : Double
  valve_type : ValveType
  setting : Double
  minor_loss : Double
  initial_status : LinkStatus
}

///|
/// Action performed by a simple control statement.
#derive(Debug, Eq, ToJson)
pub(all) enum ControlAction {
  SetStatus(LinkStatus)
  SetSetting(Double)
}

///|
/// Trigger condition for a simple control statement.
#derive(Debug, Eq, ToJson)
pub(all) enum ControlCondition {
  NodeBelow(String, Double)
  NodeAbove(String, Double)
  AtTime(Int32) // elapsed seconds from simulation start
  AtClockTime(Int32) // seconds past midnight (0..86399)
}

///|
/// EPANET `[CONTROLS]` simple operational control rule.
#derive(Debug, Eq, ToJson)
pub(all) struct SimpleControl {
  link_id : String
  action : ControlAction
  condition : ControlCondition
}

///|
/// Simulation timing, solver tolerance, and water quality parameters.
#derive(Debug, Eq, ToJson)
pub(all) struct SimulationOptions {
  units : FlowUnit
  headloss : HeadlossFormula
  specific_gravity : Double
  viscosity : Double
  trials : Int32
  accuracy : Double
  demand_multiplier : Double
  emitter_exponent : Double
  default_pattern : String?
  duration_sec : Int32
  hydraulic_timestep_sec : Int32
  quality_timestep_sec : Int32
  pattern_timestep_sec : Int32
  pattern_start_sec : Int32
  report_timestep_sec : Int32
  report_start_sec : Int32
  start_clocktime_sec : Int32
  quality_mode : QualityMode
  global_bulk_coeff : Double // 1/day
  global_wall_coeff : Double // ft/day or m/day
  pump_efficiency : Double // default 0.75 (75%)
}

///|
/// Complete pressurized water distribution network model.
#derive(Debug, Eq, ToJson)
pub(all) struct Network {
  title : Array[String]
  junctions : Array[Junction]
  reservoirs : Array[Reservoir]
  tanks : Array[Tank]
  pipes : Array[Pipe]
  pumps : Array[Pump]
  valves : Array[Valve]
  patterns : Array[TimePattern]
  curves : Array[Curve]
  controls : Array[SimpleControl]
  options : SimulationOptions
}

///|
/// Kind of network node in solver outputs.
#derive(Debug, Eq, ToJson)
pub(all) enum NodeKind {
  JunctionNode
  ReservoirNode
  TankNode
}

///|
/// Kind of network link in solver outputs.
#derive(Debug, Eq, ToJson)
pub(all) enum LinkKind {
  PipeLink
  PumpLink
  ValveLink
}

///|
/// Solved hydraulic state of a single node in user display units.
#derive(Debug, Eq, ToJson)
pub(all) struct NodeResult {
  id : String
  kind : NodeKind
  elevation : Double
  demand : Double
  emitter_flow : Double
  head : Double
  pressure : Double
}

///|
/// Solved hydraulic state of a single link in user display units.
#derive(Debug, Eq, ToJson)
pub(all) struct LinkResult {
  id : String
  kind : LinkKind
  node1 : String
  node2 : String
  flow : Double
  velocity : Double
  unit_headloss : Double // per 1000 ft (US) or per 1000 m (SI)
  headloss : Double // total H1 - H2 (negative for pumps adding head)
  friction_factor : Double
  status : LinkStatus
  power_kw : Double
}

///|
/// Independent post-solve hydraulic conservation and quality audit certificate.
#derive(Debug, Eq, ToJson)
pub(all) struct AuditCertificate {
  certified : Bool
  max_mass_imbalance : Double // in user flow units
  max_mass_imbalance_node : String
  max_headloss_residual : Double // in user head units (ft or m)
  max_headloss_residual_link : String
  total_supply : Double
  total_demand : Double
  net_system_balance : Double
  min_pressure : Double
  min_pressure_node : String
  max_pressure : Double
  max_pressure_node : String
  max_velocity : Double
  max_velocity_link : String
  negative_pressure_nodes : Array[String]
  closed_links : Array[String]
  active_valves : Array[String]
}

///|
/// Complete solved hydraulic snapshot at a single instant.
#derive(Debug, Eq, ToJson)
pub(all) struct HydraulicSnapshot {
  time_sec : Int32
  converged : Bool
  iterations : Int32
  relative_flow_change : Double
  units : FlowUnit
  headloss_formula : HeadlossFormula
  nodes : Array[NodeResult]
  links : Array[LinkResult]
  audit : AuditCertificate
}

///|
/// Summary statistics across an extended-period simulation.
#derive(Debug, Eq, ToJson)
pub(all) struct EpsSummary {
  step_count : Int32
  all_converged : Bool
  all_certified : Bool
  min_pressure : Double
  min_pressure_node : String
  min_pressure_time_sec : Int32
  max_pressure : Double
  max_pressure_node : String
  max_velocity : Double
  max_velocity_link : String
  total_pump_energy_kwh : Double
}

///|
/// Complete result of an extended-period hydraulic simulation (EPS).
#derive(Debug, Eq, ToJson)
pub(all) struct EpsResult {
  units : FlowUnit
  snapshots : Array[HydraulicSnapshot]
  summary : EpsSummary
}

///|
/// Water quality state at a single reporting time step.
#derive(Debug, Eq, ToJson)
pub(all) struct QualitySnapshot {
  time_sec : Int32
  node_values : Array[(String, Double)]
  link_avg_values : Array[(String, Double)]
}

///|
/// Complete result of a Lagrangian water quality simulation.
#derive(Debug, Eq, ToJson)
pub(all) struct QualityResult {
  mode : QualityMode
  snapshots : Array[QualitySnapshot]
  min_node_value : Double
  max_node_value : Double
  final_node_values : Array[(String, Double)]
}

///|
/// Fire-flow adequacy result for a single candidate hydrant junction.
#derive(Debug, Eq, ToJson)
pub(all) struct FireFlowEntry {
  node_id : String
  baseline_pressure : Double
  pressure_at_required_flow : Double
  min_system_pressure_at_required : Double
  limiting_node_at_required : String
  meets_requirement : Bool
  available_fire_flow : Double
  limiting_node_at_available : String
}

///|
/// Network-wide fire-flow adequacy report.
#derive(Debug, Eq, ToJson)
pub(all) struct FireFlowReport {
  units : FlowUnit
  required_fire_flow : Double
  min_residual_pressure : Double
  all_passed : Bool
  entries : Array[FireFlowEntry]
}

///|
/// N-1 single-pipe outage contingency entry.
#derive(Debug, Eq, ToJson)
pub(all) struct N1OutageEntry {
  closed_pipe_id : String
  isolated_demand_nodes : Array[String]
  solved : Bool
  min_pressure : Double
  min_pressure_node : String
  pressure_drop_from_baseline : Double
  max_velocity : Double
  violates_min_pressure : Bool
  criticality_rank : Int32
}

///|
/// Complete N-1 pipe-outage resilience audit report.
#derive(Debug, Eq, ToJson)
pub(all) struct N1ContingencyReport {
  units : FlowUnit
  baseline_min_pressure : Double
  min_pressure_threshold : Double
  critical_pipe_count : Int32
  isolation_pipe_count : Int32
  entries : Array[N1OutageEntry]
}

///|
/// Node-level delta between baseline and candidate hydraulic snapshots.
#derive(Debug, Eq, ToJson)
pub(all) struct NodeDiffEntry {
  id : String
  head_delta : Double
  pressure_delta : Double
  demand_delta : Double
}

///|
/// Link-level delta between baseline and candidate hydraulic snapshots.
#derive(Debug, Eq, ToJson)
pub(all) struct LinkDiffEntry {
  id : String
  flow_delta : Double
  velocity_delta : Double
  headloss_delta : Double
  status_changed : Bool
}

///|
/// Snapshot regression diff for CI hydraulic verification gates.
#derive(Debug, Eq, ToJson)
pub(all) struct SnapshotDiff {
  within_tolerance : Bool
  head_tolerance : Double
  flow_tolerance : Double
  max_abs_head_delta : Double
  max_abs_pressure_delta : Double
  max_abs_flow_delta : Double
  status_change_count : Int32
  node_diffs : Array[NodeDiffEntry]
  link_diffs : Array[LinkDiffEntry]
}

///|
/// Structured error type covering parsing, validation, and solving failures.
#derive(Debug, Eq, ToJson)
pub(all) enum EpanetError {
  ParseError(Int32, String, String) // (1-based line, section, message)
  ValidationError(String, String) // (code, message)
  DisconnectedNetwork(Array[String]) // node IDs unreachable from any reservoir/tank
  SingularMatrix(Int32, String) // (iteration, detail)
  ConvergenceFailure(Int32, Double) // (trials, final relative_flow_change)
  UnknownElement(String)
  IncompatibleSnapshots(String)
}

///|
/// Default simulation options matching US EPA EPANET 2.2 defaults (with tight `1e-6` accuracy).
pub fn SimulationOptions::default() -> SimulationOptions {
  {
    units: GPM,
    headloss: HazenWilliams,
    specific_gravity: 1.0,
    viscosity: 1.0,
    trials: 80,
    accuracy: 0.000001,
    demand_multiplier: 1.0,
    emitter_exponent: 0.5,
    default_pattern: None,
    duration_sec: 0,
    hydraulic_timestep_sec: 3600,
    quality_timestep_sec: 300,
    pattern_timestep_sec: 3600,
    pattern_start_sec: 0,
    report_timestep_sec: 3600,
    report_start_sec: 0,
    start_clocktime_sec: 0,
    quality_mode: None,
    global_bulk_coeff: 0.0,
    global_wall_coeff: 0.0,
    pump_efficiency: 0.75,
  }
}

///|
/// Create an empty network with default options.
pub fn Network::empty() -> Network {
  {
    title: [],
    junctions: [],
    reservoirs: [],
    tanks: [],
    pipes: [],
    pumps: [],
    valves: [],
    patterns: [],
    curves: [],
    controls: [],
    options: SimulationOptions::default(),
  }
}
