// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Type conversion discipline applied to input payloads.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) enum CoerceMode {
  /// Accept only values whose native JSON type already matches the model.
  Strict
  /// Accept lossless string/number/boolean conversions while rejecting
  /// precision loss, truncation, `NaN`, `Infinity`, and width overflow.
  Lax
}

///|
pub extend CoerceMode with Eq::{equal, not_equal}

///|
pub extend CoerceMode with Debug::{to_repr}

///|
pub impl Default for CoerceMode with fn default() -> CoerceMode {
  Strict
}

///|
/// Structured error raised when coercion or policy enforcement refuses an input.
#derive(Eq, Debug)
pub(all) suberror Refused {
  /// Input value had a JSON type incompatible with the target field.
  TypeMismatch(path~ : String, expected~ : String, got~ : String)
  /// Conversion would silently truncate or lose precision (e.g. `"3.14"` -> `Int`).
  PrecisionLoss(path~ : String, value~ : String, target~ : String)
  /// Numeric value exceeds the signed/unsigned bit-width bounds of the field.
  Overflow(path~ : String, value~ : String, target~ : String)
  /// Unknown key rejected under [`ExtraFields::Forbid`].
  ForbiddenField(path~ : String, field~ : String)
  /// Required field was absent and carried no default.
  MissingField(path~ : String, field~ : String)
  /// Authoritative semantic format check failed (UUID, timestamp, date, decimal, duration).
  InvalidFormat(path~ : String, format~ : String, value~ : String)
}

///|
pub extend Refused with Eq::{equal, not_equal}

///|
pub extend Refused with Debug::{to_repr}

///|
pub impl Show for Refused with fn output(self, logger) {
  let msg = match self {
    TypeMismatch(path~, expected~, got~) =>
      "\{path}: expected \{expected}, got \{got}"
    PrecisionLoss(path~, value~, target~) =>
      "\{path}: cannot convert \{value} to \{target} without precision loss"
    Overflow(path~, value~, target~) =>
      "\{path}: value \{value} overflows \{target}"
    ForbiddenField(path~, field~) =>
      "\{path}: unknown field `\{field}` is forbidden"
    MissingField(path~, field~) =>
      "\{path}: required field `\{field}` is missing"
    InvalidFormat(path~, format~, value~) =>
      "\{path}: invalid \{format} value `\{value}`"
  }
  logger.write_string(msg)
}

///|
pub extend Refused with Show::{output, to_string}

///|
fn json_kind_name(val : Json) -> String {
  match val {
    Null => "null"
    True | False => "boolean"
    Number(_, ..) => "number"
    String(_) => "string"
    Array(_) => "array"
    Object(_) => "object"
  }
}

///|
fn is_non_finite_word(s : String) -> Bool {
  let low = s.trim(chars=" ").to_lower().to_owned()
  let core = if low.has_prefix("+") || low.has_prefix("-") {
    low.exact_view(start=1).to_owned()
  } else {
    low
  }
  core == "nan" || core == "inf" || core == "infinity"
}

///|
fn parse_exact_int64(
  s : String,
  path : String,
  target : String,
) -> Int64 raise Refused {
  let trimmed = s.trim(chars=" ").to_owned()
  if trimmed == "" {
    raise TypeMismatch(path~, expected=target, got="string")
  }
  if is_non_finite_word(trimmed) ||
    trimmed.contains(".") ||
    trimmed.contains("e") ||
    trimmed.contains("E") {
    raise PrecisionLoss(path~, value=trimmed, target~)
  }
  let chars = trimmed.to_array()
  let start = if chars[0] == '+' || chars[0] == '-' { 1 } else { 0 }
  if start >= chars.length() {
    raise TypeMismatch(path~, expected=target, got="string")
  }
  for i = start; i < chars.length(); i = i + 1 {
    if chars[i] < '0' || chars[i] > '9' {
      raise TypeMismatch(path~, expected=target, got="string")
    }
  }
  @string.parse_int64(trimmed) catch {
    _ => raise Overflow(path~, value=trimmed, target~)
  }
}

///|
fn coerce_whole(
  val : Json,
  lo : Int64,
  hi : Int64,
  target : String,
  path : String,
  mode : CoerceMode,
) -> Json raise Refused {
  match val {
    Number(n, ..) => {
      if n.is_nan() || n.is_inf() || n != n.trunc() {
        raise PrecisionLoss(path~, value=n.to_string(), target~)
      }
      if n < lo.to_double() || n > hi.to_double() {
        raise Overflow(path~, value=n.to_string(), target~)
      }
      val
    }
    String(s) if mode is Lax => {
      let parsed = parse_exact_int64(s, path, target)
      if parsed < lo || parsed > hi {
        raise Overflow(path~, value=parsed.to_string(), target~)
      }
      Json::number(parsed.to_double())
    }
    _ => raise bad_type(path, target, val)
  }
}

///|
fn coerce_real(
  val : Json,
  path : String,
  mode : CoerceMode,
) -> Json raise Refused {
  match val {
    Number(n, ..) =>
      if n.is_nan() || n.is_inf() {
        raise PrecisionLoss(path~, value=n.to_string(), target="real")
      } else {
        val
      }
    String(s) if mode is Lax => {
      let trimmed = s.trim(chars=" ").to_owned()
      if is_non_finite_word(trimmed) {
        raise PrecisionLoss(path~, value=trimmed, target="real")
      }
      let n = @string.parse_double(trimmed) catch {
        _ => raise TypeMismatch(path~, expected="real", got="string")
      }
      if n.is_nan() || n.is_inf() {
        raise PrecisionLoss(path~, value=trimmed, target="real")
      }
      Json::number(n)
    }
    _ => raise bad_type(path, "real", val)
  }
}

///|
fn coerce_bool(
  val : Json,
  path : String,
  mode : CoerceMode,
) -> Json raise Refused {
  match val {
    True | False => val
    String(s) if mode is Lax =>
      match s.trim(chars=" ").to_lower() {
        "true" | "1" => Json::boolean(true)
        "false" | "0" => Json::boolean(false)
        _ => raise bad_type(path, "boolean", val)
      }
    Number(n, ..) if mode is Lax =>
      if n == 1.0 {
        Json::boolean(true)
      } else if n == 0.0 {
        Json::boolean(false)
      } else {
        raise bad_type(path, "boolean", val)
      }
    _ => raise bad_type(path, "boolean", val)
  }
}

///|
fn wire_bounds(bits : Int32, unsigned : Bool) -> (Int64, Int64, String) {
  match (bits, unsigned) {
    (8, false) => (-128L, 127L, "int8")
    (8, true) => (0L, 255L, "uint8")
    (16, false) => (-32768L, 32767L, "int16")
    (16, true) => (0L, 65535L, "uint16")
    (32, false) => (-2147483648L, 2147483647L, "int32")
    (32, true) => (0L, 4294967295L, "uint32")
    (64, true) => (0L, 9223372036854775807L, "uint64")
    _ => (-9223372036854775808L, 9223372036854775807L, "int64")
  }
}

///|
fn looks_iso_stamp(s : String) -> Bool {
  let c = s.to_array()
  c.length() >= 19 &&
  c[4] == '-' &&
  c[7] == '-' &&
  (c[10] == 'T' || c[10] == 't' || c[10] == ' ') &&
  c[13] == ':' &&
  c[16] == ':'
}

///|

///|
fn bad_type(path : String, expected : String, val : Json) -> Refused {
  TypeMismatch(path~, expected~, got=json_kind_name(val))
}

///|
fn coerce_value(
  kind : Type,
  val : Json,
  path : String,
  config : ModelConfig,
  mode : CoerceMode,
  known : Array[Model],
) -> Json raise Refused {
  match kind {
    Bool => coerce_bool(val, path, mode)
    Int => coerce_whole(val, -2147483648L, 2147483647L, "int32", path, mode)
    Big =>
      coerce_whole(
        val, -9223372036854775808L, 9223372036854775807L, "int64", path, mode,
      )
    Real => coerce_real(val, path, mode)
    Text | Bytes =>
      if val is String(_) {
        val
      } else {
        raise bad_type(path, "string", val)
      }
    Stamp =>
      match val {
        String(s) if looks_iso_stamp(s) => val
        String(s) => raise InvalidFormat(path~, format="date-time", value=s)
        _ => raise bad_type(path, "date-time string", val)
      }
    List(inner) =>
      if val is Array(items) {
        let out : Array[Json] = []
        for i, item in items {
          out.push(
            coerce_value(inner, item, "\{path}/\{i}", config, mode, known),
          )
        }
        Json::array(out)
      } else {
        raise bad_type(path, "array", val)
      }
    Dict(inner) =>
      if val is Object(map) {
        let out : Map[String, Json] = Map([])
        for k, v in map {
          out[k] = coerce_value(inner, v, "\{path}/\{k}", config, mode, known)
        }
        Json::object(out)
      } else {
        raise bad_type(path, "object", val)
      }
    Nest(sub) => coerce_object(sub, val, path, config, mode, known)
    Ref(name) => {
      for one in known {
        if one.name == name {
          return coerce_object(one, val, path, config, mode, known)
        }
      }
      val
    }
    Wire(layout) =>
      match (layout.kind, layout.bits) {
        (Int | Big, Some(bits)) => {
          let (lo, hi, label) = wire_bounds(bits, layout.unsigned)
          coerce_whole(val, lo, hi, label, path, mode)
        }
        (inner, _) => coerce_value(inner, val, path, config, mode, known)
      }
    Any | Raw(_) =>
      if val is Number(n, ..) && (n.is_nan() || n.is_inf()) {
        raise PrecisionLoss(path~, value=n.to_string(), target="number")
      } else {
        val
      }
  }
}

///|
fn coerce_object(
  model : Model,
  input : Json,
  prefix : String,
  config : ModelConfig,
  mode : CoerceMode,
  known : Array[Model],
) -> Json raise Refused {
  guard input is Object(raw_map) else {
    raise bad_type(prefix, "object", input)
  }
  let all_known = known.copy()
  if !all_known.contains(model) {
    all_known.push(model)
  }
  let consumed : Map[String, Unit] = Map([])
  let out : Map[String, Json] = Map([])
  for field in model.fields {
    for cand in read_candidates(field, naming=config.naming) {
      consumed[cand] = ()
    }
    if field.aliases is Some(spec) &&
      spec.read_path is Some(p) &&
      !p.segments.is_empty() {
      consumed[p.segments[0]] = ()
    }
    let path = "\{prefix}/\{field.name}"
    match resolve_read_value(input, field, naming=config.naming) {
      None => if field.default is Some(def) { out[field.name] = def }
      Some(Null) =>
        if field.nullable {
          out[field.name] = Json::null()
        } else {
          raise TypeMismatch(path~, expected="non-null", got="null")
        }
      Some(val) =>
        out[field.name] = coerce_value(
          field.kind,
          val,
          path,
          config,
          mode,
          all_known,
        )
    }
  }
  for k, v in raw_map {
    if !consumed.contains(k) {
      match config.extra {
        Allow => out[k] = v
        Ignore => ()
        Forbid => raise ForbiddenField(path="\{prefix}/\{k}", field=k)
      }
    }
  }
  Json::object(out)
}

///|
/// Coerce an input JSON object according to `model`, resolving aliases,
/// enforcing [`ExtraFields`], applying defaults, and checking lossless
/// [`CoerceMode::Strict`] / [`CoerceMode::Lax`] conversions.
pub fn coerce_json(
  model : Model,
  input : Json,
  config~ : ModelConfig = model_config,
  mode? : CoerceMode,
  known~ : Array[Model] = [],
) -> Json raise Refused {
  let effective_mode = mode.unwrap_or(config.coerce)
  coerce_object(model, input, "", config, effective_mode, known)
}
