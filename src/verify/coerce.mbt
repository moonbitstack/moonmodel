// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Coerce an input JSON object according to `model` and verify authoritative
/// semantic scalar formats (`Stamp`/`date-time`, `date`, `duration`, `uuid`,
/// `decimal`) via `@moondate`, `@moonuuid`, and `@moonnum/dec`.
pub fn coerce(
  model : @moonmodel.Model,
  input : Json,
  config~ : @moonmodel.ModelConfig = @moonmodel.model_config,
  mode? : @moonmodel.CoerceMode,
  known~ : Array[@moonmodel.Model] = [],
) -> Json raise @moonmodel.Refused {
  let normalized = @moonmodel.coerce_json(model, input, config~, mode?, known~)
  let all_known = known.copy()
  if !all_known.contains(model) {
    all_known.push(model)
  }
  verify_formats_object(model, normalized, "", all_known)
  normalized
}

///|
fn verify_formats_object(
  model : @moonmodel.Model,
  obj : Json,
  prefix : String,
  known : Array[@moonmodel.Model],
) -> Unit raise @moonmodel.Refused {
  guard obj is Object(map) else { return }
  for field in model.fields {
    guard map.get(field.name) is Some(val) else { continue }
    if val is Null {
      continue
    }
    let path = "\{prefix}/\{field.name}"
    verify_format_value(field.kind, field.check.format, val, path, known)
  }
}

///|
fn verify_format_value(
  kind : @moonmodel.Type,
  format : String?,
  val : Json,
  path : String,
  known : Array[@moonmodel.Model],
) -> Unit raise @moonmodel.Refused {
  match kind {
    Stamp =>
      if val is String(s) && !check_timestamp(s) {
        raise @moonmodel.Refused::InvalidFormat(
          path~,
          format="date-time",
          value=s,
        )
      }
    Text =>
      match (format, val) {
        (Some(fmt), String(s)) if !check_format(fmt, s) =>
          raise @moonmodel.Refused::InvalidFormat(path~, format=fmt, value=s)
        _ => ()
      }
    List(inner) =>
      if val is Array(items) {
        for i, item in items {
          verify_format_value(inner, None, item, "\{path}/\{i}", known)
        }
      }
    Dict(inner) =>
      if val is Object(map) {
        for k, v in map {
          verify_format_value(inner, None, v, "\{path}/\{k}", known)
        }
      }
    Nest(sub) => verify_formats_object(sub, val, path, known)
    Ref(name) =>
      for one in known {
        if one.name == name {
          verify_formats_object(one, val, path, known)
          break
        }
      }
    Wire(layout) => verify_format_value(layout.kind, format, val, path, known)
    _ => ()
  }
}
