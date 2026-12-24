///|
/// State snapshot passed to the EPANET `[RULES]` evaluator at each hydraulic timestep.
pub(all) struct RuleEvalContext {
  time_sec : Int32
  clocktime_sec : Int32
  node_level : Map[String, Double]
  node_head : Map[String, Double]
  node_pressure : Map[String, Double]
  node_demand : Map[String, Double]
  link_status : Map[String, LinkStatus]
  link_flow : Map[String, Double]
  link_setting : Map[String, Double]
  system_demand : Double
}

///|
fn eval_num_comp(lhs : Double, comp : RuleComp, rhs : Double) -> Bool {
  let tol = 1.0e-9
  match comp {
    Eq => (lhs - rhs).abs() <= tol
    Ne => (lhs - rhs).abs() > tol
    Lt => lhs < rhs - tol
    Le => lhs <= rhs + tol
    Gt => lhs > rhs + tol
    Ge => lhs >= rhs - tol
  }
}

///|
fn eval_time_comp(lhs : Int32, comp : RuleComp, rhs : Int32) -> Bool {
  match comp {
    Eq => lhs == rhs
    Ne => lhs != rhs
    Lt => lhs < rhs
    Le => lhs <= rhs
    Gt => lhs > rhs
    Ge => lhs >= rhs
  }
}

///|
fn eval_status_comp(
  lhs : LinkStatus,
  comp : RuleComp,
  rhs : LinkStatus,
) -> Bool {
  match comp {
    Eq => lhs == rhs
    Ne => lhs != rhs
    _ => false
  }
}

///|
/// Evaluate a single premise clause against the current hydraulic state.
pub fn eval_rule_clause(clause : RuleClause, ctx : RuleEvalContext) -> Bool {
  match clause.obj {
    SystemObj =>
      match (clause.attr, clause.value) {
        (AttrTime, TimeVal(t)) => eval_time_comp(ctx.time_sec, clause.comp, t)
        (AttrClockTime, TimeVal(t)) =>
          eval_time_comp(ctx.clocktime_sec, clause.comp, t)
        (AttrDemand, NumVal(v)) =>
          eval_num_comp(ctx.system_demand, clause.comp, v)
        _ => false
      }
    NodeObj(nid) =>
      match (clause.attr, clause.value) {
        (AttrLevel, NumVal(v)) =>
          match ctx.node_level.get(nid) {
            Some(x) => eval_num_comp(x, clause.comp, v)
            None => false
          }
        (AttrHead, NumVal(v)) =>
          match ctx.node_head.get(nid) {
            Some(x) => eval_num_comp(x, clause.comp, v)
            None => false
          }
        (AttrPressure, NumVal(v)) =>
          match ctx.node_pressure.get(nid) {
            Some(x) => eval_num_comp(x, clause.comp, v)
            None => false
          }
        (AttrDemand, NumVal(v)) =>
          match ctx.node_demand.get(nid) {
            Some(x) => eval_num_comp(x, clause.comp, v)
            None => false
          }
        _ => false
      }
    LinkObj(lid) =>
      match (clause.attr, clause.value) {
        (AttrStatus, StatusVal(st)) =>
          match ctx.link_status.get(lid) {
            Some(cur) => eval_status_comp(cur, clause.comp, st)
            None => false
          }
        (AttrFlow, NumVal(v)) =>
          match ctx.link_flow.get(lid) {
            Some(x) => eval_num_comp(x, clause.comp, v)
            None => false
          }
        (AttrSetting, NumVal(v)) =>
          match ctx.link_setting.get(lid) {
            Some(x) => eval_num_comp(x, clause.comp, v)
            None => false
          }
        _ => false
      }
  }
}

///|
/// Evaluate all clauses of a rule using EPANET 2.2 precedence:
/// `AND` binds tighter than `OR` (Disjunctive Normal Form of AND-groups separated by OR).
pub fn eval_rule_condition(
  rule : OperationalRule,
  ctx : RuleEvalContext,
) -> Bool {
  if rule.clauses.length() == 0 {
    return false
  }
  let mut or_acc = false
  let mut and_acc = eval_rule_clause(rule.clauses[0], ctx)
  for i in 1..<rule.clauses.length() {
    let cl = rule.clauses[i]
    let val = eval_rule_clause(cl, ctx)
    if cl.is_or {
      or_acc = or_acc || and_acc
      and_acc = val
    } else {
      and_acc = and_acc && val
    }
  }
  or_acc || and_acc
}

///|
/// Evaluate all operational rules sorted by ascending priority (so higher-priority rules
/// override lower-priority rules on conflicting link actions, matching EPANET 2.2).
pub fn apply_operational_rules(
  rules : Array[OperationalRule],
  ctx : RuleEvalContext,
  status_out : Map[String, LinkStatus],
  setting_out : Map[String, Double],
) -> Unit {
  if rules.length() == 0 {
    return
  }
  // Stable index-based ordering by ascending priority
  let order : Array[Int32] = []
  for i in 0..<rules.length() {
    order.push(i)
  }
  order.sort_by(fn(a, b) {
    let pa = rules[a].priority
    let pb = rules[b].priority
    if (pa - pb).abs() > 1.0e-12 {
      if pa < pb {
        -1
      } else {
        1
      }
    } else {
      a - b
    }
  })

  for idx in order {
    let rule = rules[idx]
    let matched = eval_rule_condition(rule, ctx)
    let actions = if matched { rule.then_actions } else { rule.else_actions }
    for act in actions {
      match act.action {
        SetStatus(st) => status_out[act.link_id] = st
        SetSetting(v) => {
          setting_out[act.link_id] = v
          status_out[act.link_id] = Active
        }
      }
    }
  }
}

///|
fn rule_comp_to_inp(c : RuleComp) -> String {
  match c {
    Eq => "IS"
    Ne => "IS NOT"
    Lt => "BELOW"
    Le => "<="
    Gt => "ABOVE"
    Ge => ">="
  }
}

///|
fn rule_attr_to_inp(a : RuleAttr) -> String {
  match a {
    AttrLevel => "LEVEL"
    AttrHead => "HEAD"
    AttrPressure => "PRESSURE"
    AttrDemand => "DEMAND"
    AttrStatus => "STATUS"
    AttrFlow => "FLOW"
    AttrSetting => "SETTING"
    AttrTime => "TIME"
    AttrClockTime => "CLOCKTIME"
  }
}

///|
fn format_rule_clause(cl : RuleClause, is_first : Bool) -> String {
  let kw = if is_first { "IF " } else if cl.is_or { "OR " } else { "AND " }
  let target = match cl.obj {
    SystemObj => "SYSTEM "
    NodeObj(id) => "NODE " + id + " "
    LinkObj(id) => "LINK " + id + " "
  }
  let val_str = match cl.value {
    NumVal(v) => v.to_string()
    StatusVal(st) => st.to_inp_name()
    TimeVal(sec) =>
      if cl.attr == AttrClockTime {
        format_clocktime_ampm(sec)
      } else {
        format_hms(sec)
      }
  }
  kw +
  target +
  rule_attr_to_inp(cl.attr) +
  " " +
  rule_comp_to_inp(cl.comp) +
  " " +
  val_str
}

///|
fn format_rule_action(act : RuleAction, prefix : String) -> String {
  match act.action {
    SetStatus(st) =>
      prefix + "LINK " + act.link_id + " STATUS IS " + st.to_inp_name()
    SetSetting(v) =>
      prefix + "LINK " + act.link_id + " SETTING IS " + v.to_string()
  }
}
