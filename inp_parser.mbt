///|
priv suberror ParseFault {
  Bad(Int32, String, String)
}

///|
fn ascii_upper(s : String) -> String {
  let sb = StringBuilder()
  for c in s {
    if c >= 'a' && c <= 'z' {
      sb.write_char(Int32::unsafe_to_char(c.to_int() - 32))
    } else {
      sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
fn strip_comment(line : String) -> String {
  let sb = StringBuilder()
  for c in line {
    if c == ';' {
      break
    }
    if c != '\r' {
      sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
fn trim_ascii(s : String) -> String {
  let chars : Array[Char] = []
  for c in s {
    chars.push(c)
  }
  let mut lo = 0
  let mut hi = chars.length()
  while lo < hi &&
        (
          chars[lo] == ' ' ||
          chars[lo] == '\t' ||
          chars[lo] == '\r' ||
          chars[lo] == '\n'
        ) {
    lo += 1
  }
  while hi > lo &&
        (
          chars[hi - 1] == ' ' ||
          chars[hi - 1] == '\t' ||
          chars[hi - 1] == '\r' ||
          chars[hi - 1] == '\n'
        ) {
    hi -= 1
  }
  let sb = StringBuilder()
  for i in lo..<hi {
    sb.write_char(chars[i])
  }
  sb.to_string()
}

///|
fn split_lines(input : String) -> Array[String] {
  let lines : Array[String] = []
  let sb = StringBuilder()
  for c in input {
    if c == '\n' {
      lines.push(sb.to_string())
      sb.reset()
    } else if c != '\r' {
      sb.write_char(c)
    }
  }
  lines.push(sb.to_string())
  lines
}

///|
fn split_tokens(line : String) -> Array[String] {
  let out : Array[String] = []
  let sb = StringBuilder()
  let mut in_tok = false
  for c in line {
    if c == ' ' || c == '\t' || c == '\r' {
      if in_tok {
        out.push(sb.to_string())
        sb.reset()
        in_tok = false
      }
    } else {
      sb.write_char(c)
      in_tok = true
    }
  }
  if in_tok {
    out.push(sb.to_string())
  }
  out
}

///|
fn split_char(s : String, sep : Char) -> Array[String] {
  let out : Array[String] = []
  let sb = StringBuilder()
  for c in s {
    if c == sep {
      out.push(sb.to_string())
      sb.reset()
    } else {
      sb.write_char(c)
    }
  }
  out.push(sb.to_string())
  out
}

///|
fn parse_f64_strict(
  tok : String,
  line : Int32,
  section : String,
  field : String,
) -> Double raise ParseFault {
  let v = @strings.parse_double(tok) catch {
    _ =>
      raise Bad(
        line,
        section,
        "invalid numeric value for " + field + ": " + tok,
      )
  }
  if !v.is_finite() {
    raise Bad(
      line,
      section,
      "non-finite numeric value for " + field + ": " + tok,
    )
  }
  v
}

///|
fn parse_i32_strict(
  tok : String,
  line : Int32,
  section : String,
  field : String,
) -> Int32 raise ParseFault {
  let v = @strings.parse_int(tok) catch {
    _ => raise Bad(line, section, "invalid integer for " + field + ": " + tok)
  }
  v
}

///|
/// Parse EPANET time values such as `24:00`, `1:30:15`, `24`, `30 MIN`, `2 HRS`, `60 SEC`, `2 DAYS`, `6:00 AM`, `2:00 PM`.
fn parse_epanet_time_sec(
  tokens : Array[String],
  start_idx : Int32,
  line : Int32,
  section : String,
  field : String,
  is_clocktime : Bool,
) -> Int32 raise ParseFault {
  if start_idx >= tokens.length() {
    raise Bad(line, section, "missing time value for " + field)
  }
  let raw = tokens[start_idx]
  let parts = split_char(raw, ':')
  let mut secs : Double = 0.0
  if parts.length() == 1 {
    let val = parse_f64_strict(raw, line, section, field)
    let unit = if start_idx + 1 < tokens.length() {
      ascii_upper(tokens[start_idx + 1])
    } else {
      "HOURS"
    }
    if unit == "SEC" || unit == "SECS" || unit == "SECOND" || unit == "SECONDS" {
      secs = val
    } else if unit == "MIN" ||
      unit == "MINS" ||
      unit == "MINUTE" ||
      unit == "MINUTES" {
      secs = val * 60.0
    } else if unit == "HR" || unit == "HRS" || unit == "HOUR" || unit == "HOURS" {
      secs = val * 3600.0
    } else if unit == "DAY" || unit == "DAYS" {
      secs = val * 86400.0
    } else if is_clocktime && (unit == "AM" || unit == "PM") {
      let mut h = val
      if unit == "AM" {
        if h >= 12.0 && h < 13.0 {
          h -= 12.0
        }
      } else if h < 12.0 {
        h += 12.0
      }
      secs = h * 3600.0
    } else {
      secs = val * 3600.0
    }
  } else if parts.length() == 2 || parts.length() == 3 {
    let mut h = parse_f64_strict(parts[0], line, section, field)
    let m = parse_f64_strict(parts[1], line, section, field)
    let s = if parts.length() == 3 {
      parse_f64_strict(parts[2], line, section, field)
    } else {
      0.0
    }
    if h < 0.0 || m < 0.0 || s < 0.0 {
      raise Bad(
        line,
        section,
        "negative time component for " + field + ": " + raw,
      )
    }
    if is_clocktime && start_idx + 1 < tokens.length() {
      let ampm = ascii_upper(tokens[start_idx + 1])
      if ampm == "AM" {
        if h >= 12.0 && h < 13.0 {
          h -= 12.0
        }
      } else if ampm == "PM" {
        if h < 12.0 {
          h += 12.0
        }
      }
    }
    secs = h * 3600.0 + m * 60.0 + s
  } else {
    raise Bad(line, section, "malformed time syntax for " + field + ": " + raw)
  }
  if secs < 0.0 {
    raise Bad(line, section, "negative time for " + field)
  }
  let rounded = @math.round(secs).to_int()
  if is_clocktime {
    rounded % 86400
  } else {
    rounded
  }
}

///|
fn parse_flow_unit(
  tok : String,
  line : Int32,
  section : String,
) -> FlowUnit raise ParseFault {
  match ascii_upper(tok) {
    "CFS" => CFS
    "GPM" => GPM
    "MGD" => MGD
    "IMGD" => IMGD
    "AFD" => AFD
    "LPS" => LPS
    "LPM" => LPM
    "MLD" => MLD
    "CMH" => CMH
    "CMD" => CMD
    _ => raise Bad(line, section, "unsupported flow unit: " + tok)
  }
}

///|
fn parse_headloss_formula(
  tok : String,
  line : Int32,
  section : String,
) -> HeadlossFormula raise ParseFault {
  match ascii_upper(tok) {
    "H-W" | "HW" | "HAZEN-WILLIAMS" => HazenWilliams
    "D-W" | "DW" | "DARCY-WEISBACH" => DarcyWeisbach
    "C-M" | "CM" | "CHEZY-MANNING" => ChezyManning
    _ => raise Bad(line, section, "unsupported headloss formula: " + tok)
  }
}

///|
fn parse_valve_type(
  tok : String,
  line : Int32,
  section : String,
) -> ValveType raise ParseFault {
  match ascii_upper(tok) {
    "PRV" => PRV
    "PSV" => PSV
    "PBV" => PBV
    "FCV" => FCV
    "TCV" => TCV
    "GPV" => GPV
    _ => raise Bad(line, section, "unsupported valve type: " + tok)
  }
}

///|
fn parse_rule_comp(
  toks : Array[String],
  pos : Int32,
  line : Int32,
) -> (RuleComp, Int32) raise ParseFault {
  if pos >= toks.length() {
    raise Bad(line, "RULES", "missing comparison operator in rule premise")
  }
  let k = ascii_upper(toks[pos])
  if k == "IS" {
    if pos + 1 < toks.length() {
      let k2 = ascii_upper(toks[pos + 1])
      if k2 == "NOT" {
        (Ne, pos + 2)
      } else if k2 == "ABOVE" || k2 == ">" {
        (Gt, pos + 2)
      } else if k2 == "BELOW" || k2 == "<" {
        (Lt, pos + 2)
      } else if k2 == ">=" {
        (Ge, pos + 2)
      } else if k2 == "<=" {
        (Le, pos + 2)
      } else {
        (Eq, pos + 1)
      }
    } else {
      (Eq, pos + 1)
    }
  } else if k == "=" {
    (Eq, pos + 1)
  } else if k == "<>" || k == "!=" {
    (Ne, pos + 1)
  } else if k == "<" || k == "BELOW" {
    (Lt, pos + 1)
  } else if k == "<=" {
    (Le, pos + 1)
  } else if k == ">" || k == "ABOVE" {
    (Gt, pos + 1)
  } else if k == ">=" {
    (Ge, pos + 1)
  } else {
    raise Bad(
      line,
      "RULES",
      "unsupported rule comparison operator: " + toks[pos],
    )
  }
}

///|
fn parse_rule_clause(
  toks : Array[String],
  is_or : Bool,
  line : Int32,
) -> RuleClause raise ParseFault {
  // Forms:
  //   IF/AND/OR SYSTEM <TIME|CLOCKTIME|DEMAND> <comp> <val...>
  //   IF/AND/OR NODE|JUNCTION|TANK|RESERVOIR <id> <LEVEL|HEAD|PRESSURE|DEMAND> <comp> <val>
  //   IF/AND/OR LINK|PIPE|PUMP|VALVE <id> <STATUS|FLOW|SETTING> <comp> <val>
  if toks.length() < 4 {
    raise Bad(line, "RULES", "incomplete rule premise clause")
  }
  let obj_kw = ascii_upper(toks[1])
  let (obj, attr_pos) = if obj_kw == "SYSTEM" {
    (SystemObj, 2)
  } else if obj_kw == "NODE" ||
    obj_kw == "JUNCTION" ||
    obj_kw == "TANK" ||
    obj_kw == "RESERVOIR" {
    if toks.length() < 5 {
      raise Bad(line, "RULES", "incomplete node premise clause")
    }
    (NodeObj(toks[2]), 3)
  } else if obj_kw == "LINK" ||
    obj_kw == "PIPE" ||
    obj_kw == "PUMP" ||
    obj_kw == "VALVE" {
    if toks.length() < 5 {
      raise Bad(line, "RULES", "incomplete link premise clause")
    }
    (LinkObj(toks[2]), 3)
  } else {
    raise Bad(line, "RULES", "unknown rule object keyword: " + toks[1])
  }
  let attr = match ascii_upper(toks[attr_pos]) {
    "LEVEL" => AttrLevel
    "HEAD" => AttrHead
    "PRESSURE" => AttrPressure
    "DEMAND" => AttrDemand
    "STATUS" => AttrStatus
    "FLOW" => AttrFlow
    "SETTING" => AttrSetting
    "TIME" => AttrTime
    "CLOCKTIME" => AttrClockTime
    _ => raise Bad(line, "RULES", "unknown rule attribute: " + toks[attr_pos])
  }
  let (comp, val_pos) = parse_rule_comp(toks, attr_pos + 1, line)
  if val_pos >= toks.length() {
    raise Bad(line, "RULES", "missing comparison value in rule premise")
  }
  let value = match attr {
    AttrStatus =>
      match ascii_upper(toks[val_pos]) {
        "OPEN" => StatusVal(Open)
        "CLOSED" => StatusVal(Closed)
        "ACTIVE" => StatusVal(Active)
        _ =>
          raise Bad(
            line,
            "RULES",
            "invalid link status in rule: " + toks[val_pos],
          )
      }
    AttrTime =>
      TimeVal(
        parse_epanet_time_sec(toks, val_pos, line, "RULES", "TIME", false),
      )
    AttrClockTime =>
      TimeVal(
        parse_epanet_time_sec(toks, val_pos, line, "RULES", "CLOCKTIME", true),
      )
    _ => NumVal(parse_f64_strict(toks[val_pos], line, "RULES", "rule_value"))
  }
  { is_or, obj, attr, comp, value, }
}

///|
fn parse_rule_action(
  toks : Array[String],
  line : Int32,
) -> RuleAction raise ParseFault {
  // Forms: THEN/ELSE/AND LINK|PIPE|PUMP|VALVE <id> STATUS|SETTING IS|= <val>
  if toks.length() < 6 {
    raise Bad(line, "RULES", "incomplete rule action clause")
  }
  let obj_kw = ascii_upper(toks[1])
  if obj_kw != "LINK" &&
    obj_kw != "PIPE" &&
    obj_kw != "PUMP" &&
    obj_kw != "VALVE" {
    raise Bad(
      line,
      "RULES",
      "rule action target must be LINK/PIPE/PUMP/VALVE: " + toks[1],
    )
  }
  let link_id = toks[2]
  let attr_kw = ascii_upper(toks[3])
  let val_idx = if ascii_upper(toks[4]) == "IS" || toks[4] == "=" {
    5
  } else {
    4
  }
  if val_idx >= toks.length() {
    raise Bad(line, "RULES", "missing value in rule action")
  }
  let action = if attr_kw == "STATUS" {
    match ascii_upper(toks[val_idx]) {
      "OPEN" => SetStatus(Open)
      "CLOSED" => SetStatus(Closed)
      "ACTIVE" => SetStatus(Active)
      _ => raise Bad(line, "RULES", "invalid action status: " + toks[val_idx])
    }
  } else if attr_kw == "SETTING" {
    SetSetting(parse_f64_strict(toks[val_idx], line, "RULES", "action_setting"))
  } else {
    raise Bad(
      line,
      "RULES",
      "rule action attribute must be STATUS or SETTING: " + toks[3],
    )
  }
  { link_id, action, }
}

///|
fn opt_id_tok(tok : String) -> String? {
  if tok == "*" {
    None
  } else {
    Some(tok)
  }
}

///|
fn find_pattern_idx(patterns : Array[TimePattern], id : String) -> Int32? {
  for i in 0..<patterns.length() {
    if patterns[i].id == id {
      return Some(i)
    }
  }
  None
}

///|
fn find_curve_idx(curves : Array[Curve], id : String) -> Int32? {
  for i in 0..<curves.length() {
    if curves[i].id == id {
      return Some(i)
    }
  }
  None
}

///|
/// Parse an EPANET 2.2 `.inp` text document into a typed `Network`.
/// Performs strict line-numbered syntax diagnostics without silent fallbacks.
pub fn Network::from_inp(input : String) -> Result[Network, EpanetError] {
  parse_inp_inner(input) catch {
    Bad(line, section, msg) => Err(ParseError(line, section, msg))
  }
}

///|
fn parse_inp_inner(
  input : String,
) -> Result[Network, EpanetError] raise ParseFault {
  let title : Array[String] = []
  let junctions : Array[Junction] = []
  let reservoirs : Array[Reservoir] = []
  let tanks : Array[Tank] = []
  let pipes : Array[Pipe] = []
  let pumps : Array[Pump] = []
  let valves : Array[Valve] = []
  let patterns : Array[TimePattern] = []
  let curves : Array[Curve] = []
  let controls : Array[SimpleControl] = []
  let rules : Array[OperationalRule] = []
  let sources : Array[QualitySource] = []
  let mut cur_rule : OperationalRule? = None
  let mut rule_phase = 0 // 0=none, 1=premise, 2=then, 3=else
  let mut opts = SimulationOptions::default()

  // Deferred updates applied after all elements are read
  let emitters : Array[(String, Double, Int32)] = []
  let status_overrides : Array[(String, String, Int32)] = []
  let init_qualities : Array[(String, Double, Int32)] = []
  let tank_mix_overrides : Array[(String, TankMixingModel, Int32)] = []
  let tank_bulk_overrides : Array[(String, Double, Int32)] = []
  let coords : Array[(String, Double, Double)] = []
  let pipe_bulk_overrides : Array[(String, Double, Int32)] = []
  let pipe_wall_overrides : Array[(String, Double, Int32)] = []
  let pump_eff_raw_overrides : Array[(String, String, Int32)] = []
  let pump_price_overrides : Array[(String, Double, Int32)] = []
  let pump_pat_overrides : Array[(String, String, Int32)] = []
  let extra_demands : Array[(String, Double, String?, Int32)] = []
  let demand_reset_seen : Map[String, Bool] = Map([])
  let mut explicit_pressure_unit : (String, Int32)? = None

  // Strip a single optional leading UTF-8 BOM (\u{FEFF}) common in Windows EPANET .inp exports
  let clean_input = if input.has_prefix("\u{FEFF}") {
    input.exact_view(start=1, end=input.length()).to_owned()
  } else {
    input
  }
  let lines = split_lines(clean_input)
  let mut section = ""
  for idx in 0..<lines.length() {
    let line_no : Int32 = idx + 1
    let raw_line = lines[idx]
    let clean = trim_ascii(strip_comment(raw_line))
    if clean.length() == 0 {
      continue
    }
    if clean.has_prefix("[") && clean.has_suffix("]") {
      if section == "RULES" {
        if cur_rule is Some(prev) {
          rules.push(prev)
          cur_rule = None
          rule_phase = 0
        }
      }
      let inner = trim_ascii(
        clean.exact_view(start=1, end=clean.length() - 1).to_owned(),
      )
      section = ascii_upper(inner)
      if section == "END" {
        break
      }
      continue
    }
    if section == "TITLE" {
      title.push(clean)
      continue
    }
    let toks = split_tokens(clean)
    if toks.length() == 0 {
      continue
    }
    match section {
      "JUNCTIONS" => {
        if toks.length() < 2 {
          raise Bad(
            line_no, section, "junction requires at least ID and elevation",
          )
        }
        let id = toks[0]
        let elev = parse_f64_strict(toks[1], line_no, section, "elevation")
        let demand = if toks.length() >= 3 {
          parse_f64_strict(toks[2], line_no, section, "demand")
        } else {
          0.0
        }
        let pat = if toks.length() >= 4 { opt_id_tok(toks[3]) } else { None }
        junctions.push({
          id,
          elevation: elev,
          base_demand: demand,
          pattern_id: pat,
          demand_categories: [],
          emitter_coeff: 0.0,
          initial_quality: 0.0,
          x: None,
          y: None,
        })
      }
      "RESERVOIRS" => {
        if toks.length() < 2 {
          raise Bad(line_no, section, "reservoir requires ID and total head")
        }
        let id = toks[0]
        let head = parse_f64_strict(toks[1], line_no, section, "head")
        let pat = if toks.length() >= 3 { opt_id_tok(toks[2]) } else { None }
        reservoirs.push({
          id,
          head,
          head_pattern_id: pat,
          initial_quality: 0.0,
          x: None,
          y: None,
        })
      }
      "TANKS" => {
        if toks.length() < 6 {
          raise Bad(
            line_no, section, "tank requires ID, elevation, init_level, min_level, max_level, diameter",
          )
        }
        let id = toks[0]
        let elev = parse_f64_strict(toks[1], line_no, section, "elevation")
        let init_lvl = parse_f64_strict(toks[2], line_no, section, "init_level")
        let min_lvl = parse_f64_strict(toks[3], line_no, section, "min_level")
        let max_lvl = parse_f64_strict(toks[4], line_no, section, "max_level")
        let diam = parse_f64_strict(toks[5], line_no, section, "diameter")
        let min_vol = if toks.length() >= 7 {
          parse_f64_strict(toks[6], line_no, section, "min_volume")
        } else {
          0.0
        }
        let vol_curve = if toks.length() >= 8 && toks[7] != "*" {
          Some(toks[7])
        } else {
          None
        }
        let can_overflow = if toks.length() >= 9 {
          match ascii_upper(toks[8]) {
            "YES" => true
            "NO" | "*" => false
            _ =>
              raise Bad(
                line_no,
                section,
                "invalid tank overflow flag (expected YES, NO, or *): " +
                toks[8],
              )
          }
        } else {
          false
        }
        tanks.push({
          id,
          elevation: elev,
          init_level: init_lvl,
          min_level: min_lvl,
          max_level: max_lvl,
          diameter: diam,
          min_volume: min_vol,
          volume_curve_id: vol_curve,
          can_overflow,
          mixing_model: Mixed,
          bulk_coeff: None,
          initial_quality: 0.0,
          x: None,
          y: None,
        })
      }
      "PIPES" => {
        if toks.length() < 6 {
          raise Bad(
            line_no, section, "pipe requires ID, node1, node2, length, diameter, roughness",
          )
        }
        let id = toks[0]
        let node1 = toks[1]
        let node2 = toks[2]
        let length = parse_f64_strict(toks[3], line_no, section, "length")
        let diameter = parse_f64_strict(toks[4], line_no, section, "diameter")
        let roughness = parse_f64_strict(toks[5], line_no, section, "roughness")
        let minor_loss = if toks.length() >= 7 {
          parse_f64_strict(toks[6], line_no, section, "minor_loss")
        } else {
          0.0
        }
        let mut status = Open
        let mut has_cv = false
        if toks.length() >= 8 {
          match ascii_upper(toks[7]) {
            "OPEN" => status = Open
            "CLOSED" => status = Closed
            "CV" => {
              status = Open
              has_cv = true
            }
            _ => raise Bad(line_no, section, "invalid pipe status: " + toks[7])
          }
        }
        pipes.push({
          id,
          node1,
          node2,
          length,
          diameter,
          roughness,
          minor_loss,
          initial_status: status,
          has_check_valve: has_cv,
          bulk_coeff: None,
          wall_coeff: None,
        })
      }
      "PUMPS" => {
        if toks.length() < 5 {
          raise Bad(
            line_no, section, "pump requires ID, node1, node2, and keyword parameters (HEAD or POWER)",
          )
        }
        let id = toks[0]
        let node1 = toks[1]
        let node2 = toks[2]
        if (toks.length() - 3) % 2 != 0 {
          raise Bad(line_no, section, "pump keyword parameter missing value")
        }
        let mut spec : PumpSpec? = None
        let mut speed = 1.0
        let mut speed_pat : String? = None
        let mut i = 3
        while i + 1 < toks.length() {
          let key = ascii_upper(toks[i])
          let val = toks[i + 1]
          match key {
            "POWER" => {
              let p = parse_f64_strict(val, line_no, section, "POWER")
              spec = Some(Power(p))
            }
            "HEAD" => spec = Some(HeadCurve(val))
            "SPEED" => speed = parse_f64_strict(val, line_no, section, "SPEED")
            "PATTERN" => speed_pat = opt_id_tok(val)
            _ =>
              raise Bad(
                line_no,
                section,
                "unknown pump parameter keyword: " + toks[i],
              )
          }
          i += 2
        }
        match spec {
          Some(s) =>
            pumps.push({
              id,
              node1,
              node2,
              spec: s,
              speed,
              speed_pattern_id: speed_pat,
              initial_status: Open,
              efficiency: opts.pump_efficiency,
              efficiency_curve_id: None,
              energy_price: None,
              energy_pattern_id: None,
            })
          None =>
            raise Bad(
              line_no, section, "pump missing HEAD curve or POWER rating",
            )
        }
      }
      "VALVES" => {
        if toks.length() < 6 {
          raise Bad(
            line_no, section, "valve requires ID, node1, node2, diameter, type, setting",
          )
        }
        let id = toks[0]
        let node1 = toks[1]
        let node2 = toks[2]
        let diameter = parse_f64_strict(toks[3], line_no, section, "diameter")
        let vtype = parse_valve_type(toks[4], line_no, section)
        let (setting, curve_id) = match vtype {
          GPV => (0.0, Some(toks[5]))
          _ => (parse_f64_strict(toks[5], line_no, section, "setting"), None)
        }
        let minor_loss = if toks.length() >= 7 {
          parse_f64_strict(toks[6], line_no, section, "minor_loss")
        } else {
          0.0
        }
        valves.push({
          id,
          node1,
          node2,
          diameter,
          valve_type: vtype,
          setting,
          curve_id,
          minor_loss,
          initial_status: Active,
        })
      }
      "EMITTERS" => {
        if toks.length() < 2 {
          raise Bad(
            line_no, section, "emitter requires junction ID and coefficient",
          )
        }
        let coeff = parse_f64_strict(toks[1], line_no, section, "emitter_coeff")
        emitters.push((toks[0], coeff, line_no))
      }
      "DEMANDS" => {
        if toks.length() < 2 {
          raise Bad(
            line_no, section, "demand entry requires junction ID and base demand",
          )
        }
        let q = parse_f64_strict(toks[1], line_no, section, "demand")
        let pat = if toks.length() >= 3 { opt_id_tok(toks[2]) } else { None }
        extra_demands.push((toks[0], q, pat, line_no))
      }
      "PATTERNS" => {
        if toks.length() < 2 {
          raise Bad(
            line_no, section, "pattern requires ID and at least one multiplier",
          )
        }
        let pid = toks[0]
        let vals : Array[Double] = []
        for k in 1..<toks.length() {
          vals.push(parse_f64_strict(toks[k], line_no, section, "multiplier"))
        }
        match find_pattern_idx(patterns, pid) {
          Some(pidx) =>
            for v in vals {
              patterns[pidx].multipliers.push(v)
            }
          None => patterns.push({ id: pid, multipliers: vals, })
        }
      }
      "CURVES" => {
        if toks.length() < 3 {
          raise Bad(line_no, section, "curve requires ID, X value, and Y value")
        }
        let cid = toks[0]
        let x = parse_f64_strict(toks[1], line_no, section, "curve_x")
        let y = parse_f64_strict(toks[2], line_no, section, "curve_y")
        match find_curve_idx(curves, cid) {
          Some(cidx) => curves[cidx].points.push({ x, y, })
          None => curves.push({ id: cid, points: [{ x, y, }], })
        }
      }
      "STATUS" => {
        if toks.length() < 2 {
          raise Bad(
            line_no, section, "status entry requires link ID and status/setting",
          )
        }
        status_overrides.push((toks[0], toks[1], line_no))
      }
      "CONTROLS" => {
        // LINK|PIPE|PUMP|VALVE <id> <OPEN|CLOSED|setting> IF NODE|TANK|JUNCTION <nid> <ABOVE|BELOW> <val>
        // LINK <id> <OPEN|CLOSED|setting> AT TIME <t>
        // LINK <id> <OPEN|CLOSED|setting> AT CLOCKTIME <t> [AM|PM]
        let subj_kw = ascii_upper(toks[0])
        if toks.length() < 6 ||
          (
            subj_kw != "LINK" &&
            subj_kw != "PIPE" &&
            subj_kw != "PUMP" &&
            subj_kw != "VALVE"
          ) {
          raise Bad(
            line_no, section, "expected 'LINK <id> <status/setting> IF/AT ...'",
          )
        }
        let link_id = toks[1]
        let act_tok = ascii_upper(toks[2])
        let action = match act_tok {
          "OPEN" => SetStatus(Open)
          "CLOSED" => SetStatus(Closed)
          _ =>
            SetSetting(
              parse_f64_strict(toks[2], line_no, section, "control_setting"),
            )
        }
        let kw3 = ascii_upper(toks[3])
        if kw3 == "IF" {
          let node_kw = if toks.length() >= 5 {
            ascii_upper(toks[4])
          } else {
            ""
          }
          if toks.length() < 8 ||
            (node_kw != "NODE" && node_kw != "TANK" && node_kw != "JUNCTION") {
            raise Bad(
              line_no, section, "expected 'IF NODE <id> ABOVE|BELOW <value>'",
            )
          }
          let nid = toks[5]
          let cmp = ascii_upper(toks[6])
          let thresh = parse_f64_strict(
            toks[7],
            line_no,
            section,
            "control_threshold",
          )
          let cond = match cmp {
            "ABOVE" => NodeAbove(nid, thresh)
            "BELOW" => NodeBelow(nid, thresh)
            _ =>
              raise Bad(
                line_no,
                section,
                "expected ABOVE or BELOW, got: " + toks[6],
              )
          }
          controls.push({ link_id, action, condition: cond, })
        } else if kw3 == "AT" {
          let kw4 = ascii_upper(toks[4])
          if kw4 == "TIME" {
            let tsec = parse_epanet_time_sec(
              toks, 5, line_no, section, "AT TIME", false,
            )
            controls.push({ link_id, action, condition: AtTime(tsec), })
          } else if kw4 == "CLOCKTIME" {
            let tsec = parse_epanet_time_sec(
              toks, 5, line_no, section, "AT CLOCKTIME", true,
            )
            controls.push({ link_id, action, condition: AtClockTime(tsec), })
          } else {
            raise Bad(line_no, section, "expected TIME or CLOCKTIME after AT")
          }
        } else {
          raise Bad(line_no, section, "expected IF or AT in control statement")
        }
      }
      "QUALITY" => {
        if toks.length() < 2 {
          raise Bad(
            line_no, section, "quality entry requires node ID and initial quality",
          )
        }
        let q = parse_f64_strict(toks[1], line_no, section, "initial_quality")
        init_qualities.push((toks[0], q, line_no))
      }
      "REACTIONS" => {
        let k0 = ascii_upper(toks[0])
        if k0 == "ORDER" {
          if toks.length() < 3 {
            raise Bad(
              line_no, section, "incomplete [REACTIONS] ORDER directive",
            )
          }
          let k1 = ascii_upper(toks[1])
          let v = parse_f64_strict(toks[2], line_no, section, "reaction_order")
          if k1 == "BULK" {
            opts = { ..opts, bulk_reaction_order: v, }
          } else if k1 == "WALL" {
            opts = { ..opts, wall_reaction_order: v, }
          } else if k1 == "TANK" {
            opts = { ..opts, tank_reaction_order: v, }
          } else {
            raise Bad(
              line_no,
              section,
              "unknown [REACTIONS] ORDER target: " + toks[1],
            )
          }
        } else if k0 == "GLOBAL" {
          if toks.length() < 3 {
            raise Bad(
              line_no, section, "incomplete [REACTIONS] GLOBAL directive",
            )
          }
          let k1 = ascii_upper(toks[1])
          let v = parse_f64_strict(toks[2], line_no, section, "reaction_coeff")
          if k1 == "BULK" {
            opts = { ..opts, global_bulk_coeff: v, }
          } else if k1 == "WALL" {
            opts = { ..opts, global_wall_coeff: v, }
          } else {
            raise Bad(
              line_no,
              section,
              "unknown [REACTIONS] GLOBAL target: " + toks[1],
            )
          }
        } else if k0 == "LIMITING" &&
          toks.length() >= 3 &&
          ascii_upper(toks[1]) == "POTENTIAL" {
          let v = parse_f64_strict(
            toks[2],
            line_no,
            section,
            "LIMITING POTENTIAL",
          )
          opts = { ..opts, limiting_potential: v, }
        } else if k0 == "ROUGHNESS" &&
          toks.length() >= 3 &&
          ascii_upper(toks[1]) == "CORRELATION" {
          let v = parse_f64_strict(
            toks[2],
            line_no,
            section,
            "ROUGHNESS CORRELATION",
          )
          opts = { ..opts, roughness_correlation: v, }
        } else if k0 == "BULK" && toks.length() >= 3 {
          let v = parse_f64_strict(toks[2], line_no, section, "pipe_bulk_coeff")
          pipe_bulk_overrides.push((toks[1], v, line_no))
        } else if k0 == "WALL" && toks.length() >= 3 {
          let v = parse_f64_strict(toks[2], line_no, section, "pipe_wall_coeff")
          pipe_wall_overrides.push((toks[1], v, line_no))
        } else if k0 == "TANK" && toks.length() >= 3 {
          let v = parse_f64_strict(toks[2], line_no, section, "tank_bulk_coeff")
          tank_bulk_overrides.push((toks[1], v, line_no))
        } else {
          raise Bad(
            line_no,
            section,
            "unknown or incomplete [REACTIONS] directive: " + clean,
          )
        }
      }
      "SOURCES" => {
        if toks.length() < 3 {
          raise Bad(
            line_no, section, "source entry requires node ID, type (CONCEN/MASS/FLOWPACED/SETPOINT), and strength",
          )
        }
        let nid = toks[0]
        let stype = match ascii_upper(toks[1]) {
          "CONCEN" => Concen
          "MASS" => Mass
          "FLOWPACED" => FlowPaced
          "SETPOINT" => Setpoint
          _ =>
            raise Bad(
              line_no,
              section,
              "unsupported [SOURCES] type: " + toks[1],
            )
        }
        let strength = parse_f64_strict(
          toks[2],
          line_no,
          section,
          "source_strength",
        )
        let pat = if toks.length() >= 4 { opt_id_tok(toks[3]) } else { None }
        sources.push({
          node_id: nid,
          source_type: stype,
          strength,
          pattern_id: pat,
        })
      }
      "MIXING" => {
        if toks.length() < 2 {
          raise Bad(
            line_no, section, "mixing entry requires tank ID and mixing model (MIXED/2COMP/FIFO/LIFO)",
          )
        }
        let tid = toks[0]
        let model = match ascii_upper(toks[1]) {
          "MIXED" => Mixed
          "2COMP" => {
            let frac = if toks.length() >= 3 {
              parse_f64_strict(toks[2], line_no, section, "mixing_fraction")
            } else {
              1.0
            }
            if frac <= 0.0 || frac > 1.0 {
              raise Bad(
                line_no, section, "2COMP mixing fraction must be in (0, 1]",
              )
            }
            TwoComp(frac)
          }
          "FIFO" => Fifo
          "LIFO" => Lifo
          _ =>
            raise Bad(
              line_no,
              section,
              "unsupported [MIXING] model: " + toks[1],
            )
        }
        tank_mix_overrides.push((tid, model, line_no))
      }
      "ENERGY" => {
        let k0 = ascii_upper(toks[0])
        if k0 == "GLOBAL" {
          if toks.length() < 3 {
            raise Bad(line_no, section, "incomplete [ENERGY] GLOBAL directive")
          }
          let k1 = ascii_upper(toks[1])
          if k1 == "EFFICIENCY" {
            let eff_pct = parse_f64_strict(
              toks[2],
              line_no,
              section,
              "GLOBAL EFFICIENCY",
            )
            if eff_pct <= 0.0 || eff_pct > 100.0 {
              raise Bad(line_no, section, "pump efficiency must be in (0, 100]")
            }
            opts = { ..opts, pump_efficiency: eff_pct / 100.0, }
          } else if k1 == "PRICE" {
            let pr = parse_f64_strict(toks[2], line_no, section, "GLOBAL PRICE")
            opts = { ..opts, global_energy_price: pr, }
          } else if k1 == "PATTERN" {
            opts = { ..opts, energy_price_pattern: opt_id_tok(toks[2]), }
          } else {
            raise Bad(
              line_no,
              section,
              "unknown [ENERGY] GLOBAL parameter: " + toks[1],
            )
          }
        } else if k0 == "DEMAND" &&
          toks.length() >= 3 &&
          ascii_upper(toks[1]) == "CHARGE" {
          let dc = parse_f64_strict(toks[2], line_no, section, "DEMAND CHARGE")
          opts = { ..opts, demand_charge: dc, }
        } else if k0 == "PUMP" {
          if toks.length() < 4 {
            raise Bad(line_no, section, "incomplete [ENERGY] PUMP directive")
          }
          let pid = toks[1]
          let param = ascii_upper(toks[2])
          if param == "EFFICIENCY" {
            // Defer resolution until after [CURVES] is parsed so numeric curve IDs work in any section order
            pump_eff_raw_overrides.push((pid, toks[3], line_no))
          } else if param == "PRICE" {
            let pr = parse_f64_strict(toks[3], line_no, section, "PUMP PRICE")
            pump_price_overrides.push((pid, pr, line_no))
          } else if param == "PATTERN" {
            if opt_id_tok(toks[3]) is Some(pid_pat) {
              pump_pat_overrides.push((pid, pid_pat, line_no))
            }
          } else {
            raise Bad(
              line_no,
              section,
              "unknown [ENERGY] PUMP parameter: " + toks[2],
            )
          }
        } else {
          raise Bad(
            line_no,
            section,
            "unknown or incomplete [ENERGY] directive: " + clean,
          )
        }
      }
      "TIMES" => {
        if toks.length() < 2 {
          raise Bad(line_no, section, "incomplete [TIMES] directive: " + clean)
        }
        let k0 = ascii_upper(toks[0])
        if k0 == "DURATION" {
          let sec = parse_epanet_time_sec(
            toks, 1, line_no, section, "DURATION", false,
          )
          opts = { ..opts, duration_sec: sec, }
        } else if k0 == "STATISTIC" {
          let st = match ascii_upper(toks[1]) {
            "NONE" => StatNone
            "AVERAGE" | "AVERAGED" => StatAverage
            "MINIMUM" => StatMinimum
            "MAXIMUM" => StatMaximum
            "RANGE" => StatRange
            _ =>
              raise Bad(
                line_no,
                section,
                "unsupported [TIMES] STATISTIC: " + toks[1],
              )
          }
          opts = { ..opts, statistic: st, }
        } else if toks.length() >= 3 {
          let pair = k0 + " " + ascii_upper(toks[1])
          match pair {
            "HYDRAULIC TIMESTEP" => {
              let sec = parse_epanet_time_sec(
                toks, 2, line_no, section, pair, false,
              )
              opts = { ..opts, hydraulic_timestep_sec: sec, }
            }
            "QUALITY TIMESTEP" => {
              let sec = parse_epanet_time_sec(
                toks, 2, line_no, section, pair, false,
              )
              opts = { ..opts, quality_timestep_sec: sec, }
            }
            "RULE TIMESTEP" => {
              let sec = parse_epanet_time_sec(
                toks, 2, line_no, section, pair, false,
              )
              opts = { ..opts, rule_timestep_sec: sec, }
            }
            "PATTERN TIMESTEP" => {
              let sec = parse_epanet_time_sec(
                toks, 2, line_no, section, pair, false,
              )
              opts = { ..opts, pattern_timestep_sec: sec, }
            }
            "PATTERN START" => {
              let sec = parse_epanet_time_sec(
                toks, 2, line_no, section, pair, false,
              )
              opts = { ..opts, pattern_start_sec: sec, }
            }
            "REPORT TIMESTEP" => {
              let sec = parse_epanet_time_sec(
                toks, 2, line_no, section, pair, false,
              )
              opts = { ..opts, report_timestep_sec: sec, }
            }
            "REPORT START" => {
              let sec = parse_epanet_time_sec(
                toks, 2, line_no, section, pair, false,
              )
              opts = { ..opts, report_start_sec: sec, }
            }
            "START CLOCKTIME" => {
              let sec = parse_epanet_time_sec(
                toks, 2, line_no, section, pair, true,
              )
              opts = { ..opts, start_clocktime_sec: sec, }
            }
            _ =>
              raise Bad(line_no, section, "unknown [TIMES] directive: " + clean)
          }
        } else {
          raise Bad(
            line_no,
            section,
            "unknown or incomplete [TIMES] directive: " + clean,
          )
        }
      }
      "OPTIONS" => {
        let k0 = ascii_upper(toks[0])
        if k0 == "MAP" {
          // Optional GUI map filename (display metadata only; may be blank)
          continue
        }
        if toks.length() < 2 {
          raise Bad(
            line_no,
            section,
            "incomplete [OPTIONS] directive: " + clean,
          )
        }
        match k0 {
          "UNITS" =>
            opts = {
              ..opts,
              units: parse_flow_unit(toks[1], line_no, section),
            }
          "HEADLOSS" =>
            opts = {
              ..opts,
              headloss: parse_headloss_formula(toks[1], line_no, section),
            }
          "TRIALS" => {
            let t = parse_i32_strict(toks[1], line_no, section, "TRIALS")
            opts = { ..opts, trials: t, }
          }
          "UNBALANCED" => {
            let u_mode = ascii_upper(toks[1])
            if u_mode == "STOP" {
              opts = { ..opts, unbalanced_continue: 0, }
            } else if u_mode == "CONTINUE" {
              let extra = if toks.length() >= 3 {
                parse_i32_strict(
                  toks[2],
                  line_no,
                  section,
                  "UNBALANCED CONTINUE",
                )
              } else {
                10
              }
              opts = { ..opts, unbalanced_continue: extra.max(1), }
            } else {
              raise Bad(
                line_no,
                section,
                "unsupported [OPTIONS] UNBALANCED mode: " + toks[1],
              )
            }
          }
          "ACCURACY" => {
            let a = parse_f64_strict(toks[1], line_no, section, "ACCURACY")
            opts = { ..opts, accuracy: a, }
          }
          "HEADERROR" => {
            let v = parse_f64_strict(toks[1], line_no, section, "HEADERROR")
            opts = { ..opts, head_error: v, }
          }
          "FLOWCHANGE" => {
            let v = parse_f64_strict(toks[1], line_no, section, "FLOWCHANGE")
            opts = { ..opts, flow_change: v, }
          }
          "DAMPLIMIT" => {
            let v = parse_f64_strict(toks[1], line_no, section, "DAMPLIMIT")
            opts = { ..opts, damp_limit: v, }
          }
          "CHECKFREQ" => {
            let v = parse_i32_strict(toks[1], line_no, section, "CHECKFREQ")
            opts = { ..opts, check_freq: v, }
          }
          "MAXCHECK" => {
            let v = parse_i32_strict(toks[1], line_no, section, "MAXCHECK")
            opts = { ..opts, max_check: v, }
          }
          "DIFFUSIVITY" => {
            let v = parse_f64_strict(toks[1], line_no, section, "DIFFUSIVITY")
            opts = { ..opts, diffusivity: v, }
          }
          "TOLERANCE" => {
            let v = parse_f64_strict(toks[1], line_no, section, "TOLERANCE")
            opts = { ..opts, quality_tolerance: v, }
          }
          "VISCOSITY" => {
            let v = parse_f64_strict(toks[1], line_no, section, "VISCOSITY")
            opts = { ..opts, viscosity: v, }
          }
          "SEGMENTS" => {
            // Legacy EPANET 2.0 water-quality segment hint (validated as integer)
            let _ = parse_i32_strict(toks[1], line_no, section, "SEGMENTS")
          }
          "HYDRAULICS" => {
            let hmode = ascii_upper(toks[1])
            if hmode == "SAVE" {
              // Optional binary hydraulics output path (does not change physics)
              ()
            } else if hmode == "USE" {
              raise Bad(
                line_no, section, "external binary HYDRAULICS USE files are not supported in pure-memory solver",
              )
            } else {
              raise Bad(
                line_no,
                section,
                "unsupported [OPTIONS] HYDRAULICS mode: " + toks[1],
              )
            }
          }
          "PATTERN" => opts = { ..opts, default_pattern: opt_id_tok(toks[1]), }
          "QUALITY" => {
            let qkind = ascii_upper(toks[1])
            if qkind == "NONE" {
              opts = { ..opts, quality_mode: None, }
            } else if qkind == "AGE" {
              opts = { ..opts, quality_mode: Age, }
            } else if qkind == "TRACE" {
              if toks.length() < 3 {
                raise Bad(
                  line_no, section, "QUALITY TRACE requires a source node ID",
                )
              }
              opts = { ..opts, quality_mode: Trace(toks[2]), }
            } else {
              opts = { ..opts, quality_mode: Chemical(toks[1]), }
            }
          }
          "PRESSURE" =>
            if toks.length() >= 3 && ascii_upper(toks[1]) == "EXPONENT" {
              let pe = parse_f64_strict(
                toks[2],
                line_no,
                section,
                "PRESSURE EXPONENT",
              )
              opts = { ..opts, pressure_exponent: pe, }
            } else {
              explicit_pressure_unit = Some((ascii_upper(toks[1]), line_no))
            }
          _ =>
            if toks.length() >= 3 {
              let pair = k0 + " " + ascii_upper(toks[1])
              match pair {
                "SPECIFIC GRAVITY" => {
                  let sg = parse_f64_strict(toks[2], line_no, section, pair)
                  opts = { ..opts, specific_gravity: sg, }
                }
                "DEMAND MULTIPLIER" => {
                  let dm = parse_f64_strict(toks[2], line_no, section, pair)
                  opts = { ..opts, demand_multiplier: dm, }
                }
                "EMITTER EXPONENT" => {
                  let ee = parse_f64_strict(toks[2], line_no, section, pair)
                  opts = { ..opts, emitter_exponent: ee, }
                }
                "DEMAND MODEL" => {
                  let dm_tok = ascii_upper(toks[2])
                  if dm_tok == "DDA" {
                    opts = { ..opts, demand_model: DDA, }
                  } else if dm_tok == "PDA" {
                    opts = { ..opts, demand_model: PDA, }
                  } else {
                    raise Bad(
                      line_no,
                      section,
                      "unsupported DEMAND MODEL: " + toks[2],
                    )
                  }
                }
                "MINIMUM PRESSURE" => {
                  let mp = parse_f64_strict(toks[2], line_no, section, pair)
                  opts = { ..opts, minimum_pressure: mp, }
                }
                "REQUIRED PRESSURE" => {
                  let rp = parse_f64_strict(toks[2], line_no, section, pair)
                  opts = { ..opts, required_pressure: rp, }
                }
                "HEAD ERROR" => {
                  let v = parse_f64_strict(toks[2], line_no, section, pair)
                  opts = { ..opts, head_error: v, }
                }
                "FLOW CHANGE" => {
                  let v = parse_f64_strict(toks[2], line_no, section, pair)
                  opts = { ..opts, flow_change: v, }
                }
                "DAMP LIMIT" => {
                  let v = parse_f64_strict(toks[2], line_no, section, pair)
                  opts = { ..opts, damp_limit: v, }
                }
                "CHECK FREQ" => {
                  let v = parse_i32_strict(toks[2], line_no, section, pair)
                  opts = { ..opts, check_freq: v, }
                }
                "MAX CHECK" => {
                  let v = parse_i32_strict(toks[2], line_no, section, pair)
                  opts = { ..opts, max_check: v, }
                }
                _ =>
                  raise Bad(
                    line_no,
                    section,
                    "unknown or unsupported [OPTIONS] directive: " + clean,
                  )
              }
            } else {
              raise Bad(
                line_no,
                section,
                "unknown or unsupported [OPTIONS] directive: " + clean,
              )
            }
        }
      }
      "RULES" => {
        let kw = ascii_upper(toks[0])
        if kw == "RULE" {
          if cur_rule is Some(prev) {
            rules.push(prev)
          }
          if toks.length() < 2 {
            raise Bad(line_no, section, "RULE header requires rule ID")
          }
          cur_rule = Some({
            id: toks[1],
            clauses: [],
            then_actions: [],
            else_actions: [],
            priority: 0.0,
          })
          rule_phase = 1
        } else {
          match cur_rule {
            None =>
              raise Bad(line_no, section, "rule statement outside RULE block")
            Some(r) =>
              if kw == "IF" {
                r.clauses.push(parse_rule_clause(toks, false, line_no))
                rule_phase = 1
              } else if kw == "OR" {
                if rule_phase != 1 {
                  raise Bad(
                    line_no, section, "OR clause only valid inside IF premise",
                  )
                }
                r.clauses.push(parse_rule_clause(toks, true, line_no))
              } else if kw == "THEN" {
                r.then_actions.push(parse_rule_action(toks, line_no))
                rule_phase = 2
              } else if kw == "ELSE" {
                r.else_actions.push(parse_rule_action(toks, line_no))
                rule_phase = 3
              } else if kw == "AND" {
                if rule_phase == 1 {
                  r.clauses.push(parse_rule_clause(toks, false, line_no))
                } else if rule_phase == 2 {
                  r.then_actions.push(parse_rule_action(toks, line_no))
                } else if rule_phase == 3 {
                  r.else_actions.push(parse_rule_action(toks, line_no))
                } else {
                  raise Bad(
                    line_no, section, "unexpected AND inside RULE block",
                  )
                }
              } else if kw == "PRIORITY" {
                if toks.length() < 2 {
                  raise Bad(
                    line_no, section, "PRIORITY requires a numeric value",
                  )
                }
                let p = parse_f64_strict(toks[1], line_no, section, "PRIORITY")
                cur_rule = Some({ ..r, priority: p, })
              } else {
                raise Bad(
                  line_no,
                  section,
                  "unknown keyword inside [RULES]: " + toks[0],
                )
              }
          }
        }
      }
      "COORDINATES" => {
        if toks.length() < 3 {
          raise Bad(line_no, section, "coordinate requires node ID, X, and Y")
        }
        let x = parse_f64_strict(toks[1], line_no, section, "coord_x")
        let y = parse_f64_strict(toks[2], line_no, section, "coord_y")
        coords.push((toks[0], x, y))
      }
      // Non-hydraulic display/metadata sections standard in EPANET 2.2 .inp files
      "TAGS" | "REPORT" | "VERTICES" | "LABELS" | "BACKDROP" => ()
      _ =>
        raise Bad(
          line_no, section, "unrecognized or missing section header before line",
        )
    }
  }

  if cur_rule is Some(last_rule) {
    rules.push(last_rule)
  }

  // Fail-closed validation of explicit [OPTIONS] PRESSURE unit directive against resolved flow units
  if explicit_pressure_unit is Some((pu, lno)) {
    let matches_system = if opts.units.is_si() {
      pu == "METERS" || pu == "M"
    } else {
      pu == "PSI"
    }
    if !matches_system {
      raise Bad(
        lno,
        "OPTIONS",
        "unsupported explicit PRESSURE unit override '" +
        pu +
        "' for flow units " +
        opts.units.to_inp_name(),
      )
    }
  }

  // Apply deferred pump default efficiency & per-pump [ENERGY] overrides
  for i in 0..<pumps.length() {
    pumps[i] = { ..pumps[i], efficiency: opts.pump_efficiency, }
  }
  for entry in pump_eff_raw_overrides {
    let (pid, raw_val, lno) = entry
    let mut found = false
    for i in 0..<pumps.length() {
      if pumps[i].id == pid {
        match find_curve_idx(curves, raw_val) {
          Some(_) =>
            pumps[i] = { ..pumps[i], efficiency_curve_id: Some(raw_val), }
          None => {
            let parsed_num : Double? = try {
              let v = @strings.parse_double(raw_val)
              if v.is_finite() {
                Some(v)
              } else {
                None
              }
            } catch {
              _ => None
            }
            match parsed_num {
              Some(eff_pct) => {
                if eff_pct <= 0.0 || eff_pct > 100.0 {
                  raise Bad(
                    lno, "ENERGY", "pump efficiency must be in (0, 100]",
                  )
                }
                pumps[i] = { ..pumps[i], efficiency: eff_pct / 100.0, }
              }
              None =>
                pumps[i] = { ..pumps[i], efficiency_curve_id: Some(raw_val), }
            }
          }
        }
        found = true
        break
      }
    }
    if !found {
      raise Bad(lno, "ENERGY", "unknown pump ID in PUMP EFFICIENCY: " + pid)
    }
  }
  for entry in pump_price_overrides {
    let (pid, pr, lno) = entry
    let mut found = false
    for i in 0..<pumps.length() {
      if pumps[i].id == pid {
        pumps[i] = { ..pumps[i], energy_price: Some(pr), }
        found = true
        break
      }
    }
    if !found {
      raise Bad(lno, "ENERGY", "unknown pump ID in PUMP PRICE: " + pid)
    }
  }
  for entry in pump_pat_overrides {
    let (pid, pat_id, lno) = entry
    let mut found = false
    for i in 0..<pumps.length() {
      if pumps[i].id == pid {
        pumps[i] = { ..pumps[i], energy_pattern_id: Some(pat_id), }
        found = true
        break
      }
    }
    if !found {
      raise Bad(lno, "ENERGY", "unknown pump ID in PUMP PATTERN: " + pid)
    }
  }

  // Apply deferred [EMITTERS]
  for entry in emitters {
    let (jid, coeff, lno) = entry
    let mut found = false
    for i in 0..<junctions.length() {
      if junctions[i].id == jid {
        junctions[i] = { ..junctions[i], emitter_coeff: coeff, }
        found = true
        break
      }
    }
    if !found {
      raise Bad(lno, "EMITTERS", "unknown junction ID in [EMITTERS]: " + jid)
    }
  }

  // Apply deferred [DEMANDS] (replaces junction inline demand on first entry, appends multi-pattern categories)
  for entry in extra_demands {
    let (jid, q, pat, lno) = entry
    let mut found = false
    for i in 0..<junctions.length() {
      if junctions[i].id == jid {
        let already = match demand_reset_seen.get(jid) {
          Some(true) => true
          _ => false
        }
        let next_q = if already { junctions[i].base_demand + q } else { q }
        let next_pat = match pat {
          Some(p) => Some(p)
          None => junctions[i].pattern_id
        }
        let next_cats : Array[DemandCategory] = if already {
          let cs = junctions[i].demand_categories
          cs.push({ base_demand: q, pattern_id: pat, })
          cs
        } else {
          [{ base_demand: q, pattern_id: pat, }]
        }
        junctions[i] = {
          ..junctions[i],
          base_demand: next_q,
          pattern_id: next_pat,
          demand_categories: next_cats,
        }
        demand_reset_seen[jid] = true
        found = true
        break
      }
    }
    if !found {
      raise Bad(lno, "DEMANDS", "unknown junction ID in [DEMANDS]: " + jid)
    }
  }

  // Apply deferred [STATUS]
  for entry in status_overrides {
    let (lid, val, lno) = entry
    let up = ascii_upper(val)
    let mut found = false
    for i in 0..<pipes.length() {
      if pipes[i].id == lid {
        if up == "OPEN" {
          pipes[i] = { ..pipes[i], initial_status: Open, }
        } else if up == "CLOSED" {
          pipes[i] = { ..pipes[i], initial_status: Closed, }
        } else {
          raise Bad(lno, "STATUS", "pipe status must be OPEN or CLOSED: " + val)
        }
        found = true
        break
      }
    }
    if !found {
      for i in 0..<pumps.length() {
        if pumps[i].id == lid {
          if up == "OPEN" {
            pumps[i] = { ..pumps[i], initial_status: Open, }
          } else if up == "CLOSED" {
            pumps[i] = { ..pumps[i], initial_status: Closed, }
          } else {
            let spd = parse_f64_strict(val, lno, "STATUS", "pump_speed")
            if spd <= 0.0 {
              pumps[i] = { ..pumps[i], speed: 0.0, initial_status: Closed, }
            } else {
              pumps[i] = { ..pumps[i], speed: spd, initial_status: Open, }
            }
          }
          found = true
          break
        }
      }
    }
    if !found {
      for i in 0..<valves.length() {
        if valves[i].id == lid {
          if up == "OPEN" {
            valves[i] = { ..valves[i], initial_status: Open, }
          } else if up == "CLOSED" {
            valves[i] = { ..valves[i], initial_status: Closed, }
          } else {
            let s = parse_f64_strict(val, lno, "STATUS", "valve_setting")
            valves[i] = { ..valves[i], setting: s, initial_status: Active, }
          }
          found = true
          break
        }
      }
    }
    if !found {
      raise Bad(lno, "STATUS", "unknown link ID in [STATUS]: " + lid)
    }
  }

  // Apply deferred [QUALITY]
  for entry in init_qualities {
    let (nid, qval, lno) = entry
    let mut found = false
    for i in 0..<junctions.length() {
      if junctions[i].id == nid {
        junctions[i] = { ..junctions[i], initial_quality: qval, }
        found = true
        break
      }
    }
    if !found {
      for i in 0..<reservoirs.length() {
        if reservoirs[i].id == nid {
          reservoirs[i] = { ..reservoirs[i], initial_quality: qval, }
          found = true
          break
        }
      }
    }
    if !found {
      for i in 0..<tanks.length() {
        if tanks[i].id == nid {
          tanks[i] = { ..tanks[i], initial_quality: qval, }
          found = true
          break
        }
      }
    }
    if !found {
      raise Bad(lno, "QUALITY", "unknown node ID in [QUALITY]: " + nid)
    }
  }

  // Apply deferred pipe reaction overrides
  for entry in pipe_bulk_overrides {
    let (pid, v, lno) = entry
    let mut found = false
    for i in 0..<pipes.length() {
      if pipes[i].id == pid {
        pipes[i] = { ..pipes[i], bulk_coeff: Some(v), }
        found = true
        break
      }
    }
    if !found {
      raise Bad(lno, "REACTIONS", "unknown pipe ID in BULK reaction: " + pid)
    }
  }
  for entry in pipe_wall_overrides {
    let (pid, v, lno) = entry
    let mut found = false
    for i in 0..<pipes.length() {
      if pipes[i].id == pid {
        pipes[i] = { ..pipes[i], wall_coeff: Some(v), }
        found = true
        break
      }
    }
    if !found {
      raise Bad(lno, "REACTIONS", "unknown pipe ID in WALL reaction: " + pid)
    }
  }
  for entry in tank_bulk_overrides {
    let (tid, v, lno) = entry
    let mut found = false
    for i in 0..<tanks.length() {
      if tanks[i].id == tid {
        tanks[i] = { ..tanks[i], bulk_coeff: Some(v), }
        found = true
        break
      }
    }
    if !found {
      raise Bad(lno, "REACTIONS", "unknown tank ID in TANK reaction: " + tid)
    }
  }
  for entry in tank_mix_overrides {
    let (tid, model, lno) = entry
    let mut found = false
    for i in 0..<tanks.length() {
      if tanks[i].id == tid {
        tanks[i] = { ..tanks[i], mixing_model: model, }
        found = true
        break
      }
    }
    if !found {
      raise Bad(lno, "MIXING", "unknown tank ID in [MIXING]: " + tid)
    }
  }

  // Apply deferred [COORDINATES]
  for entry in coords {
    let (nid, x, y) = entry
    let mut found = false
    for i in 0..<junctions.length() {
      if junctions[i].id == nid {
        junctions[i] = { ..junctions[i], x: Some(x), y: Some(y), }
        found = true
        break
      }
    }
    if !found {
      for i in 0..<reservoirs.length() {
        if reservoirs[i].id == nid {
          reservoirs[i] = { ..reservoirs[i], x: Some(x), y: Some(y), }
          found = true
          break
        }
      }
    }
    if !found {
      for i in 0..<tanks.length() {
        if tanks[i].id == nid {
          tanks[i] = { ..tanks[i], x: Some(x), y: Some(y), }
          found = true
          break
        }
      }
    }
  }

  Ok({
    title,
    junctions,
    reservoirs,
    tanks,
    pipes,
    pumps,
    valves,
    patterns,
    curves,
    controls,
    rules,
    sources,
    options: opts,
  })
}
