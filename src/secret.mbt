// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Data sensitivity classification driving redaction and OpenAPI/JSON Schema
/// `writeOnly: true` emission.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) enum Sensitivity {
  /// Ordinary non-sensitive field.
  Public
  /// Internal telemetry or metadata not masked by default.
  Internal
  /// Sensitive PII (masked by `redact_json`, emitted as `writeOnly: true`).
  Confidential
  /// High-sensitivity credential or secret (masked by `redact_json`, emitted
  /// as `writeOnly: true`).
  Secret
}

///|
pub extend Sensitivity with Eq::{equal, not_equal}

///|
pub extend Sensitivity with Compare::{compare, lt, le, ge, gt}

///|
pub extend Sensitivity with Hash::{hash, hash_combine}

///|
pub extend Sensitivity with Debug::{to_repr}

///|
pub extend Sensitivity with ToJson::{to_json}

///|
pub extend Sensitivity with FromJson::{from_json}

///|
pub impl Default for Sensitivity with fn default() -> Sensitivity {
  Public
}

///|
/// Whether this sensitivity level requires masking and `writeOnly: true`.
pub fn Sensitivity::is_sensitive(self : Sensitivity) -> Bool {
  match self {
    Confidential | Secret => true
    Public | Internal => false
  }
}

///|
/// Masking strategy applied when redacting sensitive field values.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) enum RedactionMask {
  /// Replace the entire value with `"***"`.
  Full
  /// Preserve only the final four characters prefixed by `"***"` (values of
  /// length `<= 4` are fully masked to `"***"`).
  LastFour
  /// Replace the value with a caller-supplied sentinel string.
  Custom(String)
}

///|
pub extend RedactionMask with Eq::{equal, not_equal}

///|
pub extend RedactionMask with Compare::{compare, lt, le, ge, gt}

///|
pub extend RedactionMask with Hash::{hash, hash_combine}

///|
pub extend RedactionMask with Debug::{to_repr}

///|
pub extend RedactionMask with ToJson::{to_json}

///|
pub extend RedactionMask with FromJson::{from_json}

///|
pub impl Default for RedactionMask with fn default() -> RedactionMask {
  Full
}

///|
/// Mask a plaintext string according to `mask`.
pub fn redact_string(raw : String, mask~ : RedactionMask = Full) -> String {
  match mask {
    Full => "***"
    Custom(label) => label
    LastFour => {
      let chars = raw.to_array()
      if chars.length() <= 4 {
        "***"
      } else {
        let out = StringBuilder()
        out.write_string("***")
        for i = chars.length() - 4; i < chars.length(); i = i + 1 {
          out.write_char(chars[i])
        }
        out.to_string()
      }
    }
  }
}

///|
/// Whether `model` declares at least one `Confidential` or `Secret` field.
pub fn Model::has_secrets(self : Model) -> Bool {
  for field in self.fields {
    if field.sensitivity.is_sensitive() {
      return true
    }
    if field.kind is Nest(sub) && sub.has_secrets() {
      return true
    }
  }
  false
}

///|
fn redact_leaf(val : Json, mask : RedactionMask) -> Json {
  match val {
    Null => Json::null()
    String(s) => Json::string(redact_string(s, mask~))
    _ =>
      Json::string(
        match mask {
          Custom(label) => label
          Full | LastFour => "***"
        },
      )
  }
}

///|
fn redact_typed(
  kind : Type,
  val : Json,
  mask : RedactionMask?,
  known : Array[Model],
) -> Json {
  match (kind, val) {
    (Nest(sub), Object(_)) => redact_json(sub, val, mask?, known~)
    (Ref(name), Object(_)) => {
      for one in known {
        if one.name == name {
          return redact_json(one, val, mask?, known~)
        }
      }
      val
    }
    (List(inner), Array(items)) =>
      Json::array(items.map(item => redact_typed(inner, item, mask, known)))
    (Dict(inner), Object(map)) => {
      let out : Map[String, Json] = Map([])
      for k, v in map {
        out[k] = redact_typed(inner, v, mask, known)
      }
      Json::object(out)
    }
    (Wire(layout), _) => redact_typed(layout.kind, val, mask, known)
    _ => val
  }
}

///|
/// Recursively mask all `Confidential` and `Secret` fields in `input` per
/// `model`, guaranteeing zero plaintext secret leakage.
pub fn redact_json(
  model : Model,
  input : Json,
  mask? : RedactionMask,
  known~ : Array[Model] = [],
) -> Json {
  guard input is Object(map) else { return input }
  let all_known = known.copy()
  if !all_known.contains(model) {
    all_known.push(model)
  }
  let out : Map[String, Json] = Map([])
  for k, v in map {
    out[k] = v
  }
  for field in model.fields {
    let effective_mask = mask.unwrap_or(field.mask)
    for key in read_candidates(field) {
      if out.get(key) is Some(val) {
        if field.sensitivity.is_sensitive() {
          out[key] = redact_leaf(val, effective_mask)
        } else {
          out[key] = redact_typed(field.kind, val, mask, all_known)
        }
      }
    }
  }
  Json::object(out)
}

///|
/// Serialize a canonical model JSON object to its wire representation: applies
/// `output_name(field, naming=config.naming)` and redacts sensitive fields when
/// `config.redact` is true.
pub fn serialize_json(
  model : Model,
  input : Json,
  config~ : ModelConfig = model_config,
  known~ : Array[Model] = [],
) -> Json {
  let prepared = if config.redact {
    redact_json(model, input, known~)
  } else {
    input
  }
  guard prepared is Object(map) else { return prepared }
  let out : Map[String, Json] = Map([])
  let mapped : Map[String, Unit] = Map([])
  for field in model.fields {
    mapped[field.name] = ()
    if map.get(field.name) is Some(v) {
      out[output_name(field, naming=config.naming)] = v
    }
  }
  for k, v in map {
    if !mapped.contains(k) {
      out[k] = v
    }
  }
  Json::object(out)
}
