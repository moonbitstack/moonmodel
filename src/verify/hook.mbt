// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Run the full multi-stage validation pipeline on `input`:
/// `Before` field hooks -> alias resolution & lossless coercion ->
/// `@moonschema` + authoritative format validation -> `After`/`Wrap` field
/// hooks -> cross-field `ModelValidator` invariants, collecting all errors
/// with JSON Pointers and caller `SourceLoc`.
#callsite(autofill(loc))
pub fn validate_with(
  model : @moonmodel.Model,
  input : Json,
  config~ : @moonmodel.ModelConfig = @moonmodel.model_config,
  mode? : @moonmodel.CoerceMode,
  known~ : Array[@moonmodel.Model] = [],
  field_hooks~ : Array[&@moonmodel.FieldValidator] = [],
  model_hooks~ : Array[&@moonmodel.ModelValidator] = [],
  loc~ : SourceLoc,
) -> @moonmodel.ValidationReport {
  let issues : Array[@moonmodel.ValidationIssue] = []
  guard input is Object(raw_map) else {
    issues.push({ path: "", message: "expected JSON object", loc, })
    return @moonmodel.ValidationReport::from_issues(issues)
  }
  let staged : Map[String, Json] = Map([])
  for k, v in raw_map {
    staged[k] = v
  }
  // Stage 1: Before hooks on resolved field inputs (writing into canonical field key).
  for field in model.fields {
    let mut cur = @moonmodel.resolve_read_value(
      input,
      field,
      naming=config.naming,
    )
    for hook in field_hooks {
      if hook.field_name() == field.name && hook.stage() is Before {
        if cur is Some(val) {
          match hook.validate(val) {
            Ok(next) => cur = Some(next)
            Err(msg) =>
              issues.push({ path: "/\{field.name}", message: msg, loc, })
          }
        }
      }
    }
    if cur is Some(val) {
      staged[field.name] = val
    }
  }
  // Stage 2: Coercion + ExtraFields + authoritative semantic formats.
  let coerced = coerce(model, Json::object(staged), config~, mode?, known~) catch {
    err => {
      issues.push(issue_from_refused(err, loc))
      Json::object(staged)
    }
  }
  // Stage 3: JSON Schema 2020-12 structural and constraint validation.
  let schema_faults = faults(model, coerced, known~) catch {
    err => {
      issues.push({ path: "", message: "\{err}", loc, })
      []
    }
  }
  for f in schema_faults {
    issues.push({ path: f.at, message: "\{f.keyword}: \{f.message}", loc, })
  }
  // Stage 4: After and Wrap field hooks on coerced object.
  let final_map : Map[String, Json] = Map([])
  if coerced is Object(cmap) {
    for k, v in cmap {
      final_map[k] = v
    }
  }
  for field in model.fields {
    if final_map.get(field.name) is Some(val) {
      let mut cur = val
      for hook in field_hooks {
        if hook.field_name() == field.name &&
          (hook.stage() is After || hook.stage() is Wrap) {
          match hook.validate(cur) {
            Ok(next) => cur = next
            Err(msg) =>
              issues.push({ path: "/\{field.name}", message: msg, loc, })
          }
        }
      }
      final_map[field.name] = cur
    }
  }
  let checked = Json::object(final_map)
  // Stage 5: Cross-field model validators.
  for mhook in model_hooks {
    for pair in mhook.validate_model(checked) {
      let (path, message) = pair
      issues.push({ path, message, loc, })
    }
  }
  @moonmodel.ValidationReport::from_issues(issues)
}

///|
fn issue_from_refused(
  err : @moonmodel.Refused,
  loc : SourceLoc,
) -> @moonmodel.ValidationIssue {
  let path = match err {
    TypeMismatch(path~, ..)
    | PrecisionLoss(path~, ..)
    | Overflow(path~, ..)
    | ForbiddenField(path~, ..)
    | MissingField(path~, ..)
    | InvalidFormat(path~, ..) => path
  }
  { path, message: err.to_string(), loc, }
}
