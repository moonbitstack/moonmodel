// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Emit `T::make(...)` and immutable `T::with_<field>(self, value)` updaters.
fn emit_data(
  name : String,
  fields : Array[@gen.Field],
  public : Bool,
) -> String {
  let vis = if public { "pub " } else { "" }
  let params = []
  let inits = []
  let updaters = []
  for field in fields {
    match inner_option(field.ty) {
      Some(inner) => params.push("\{field.name}? : \{inner}")
      None => params.push("\{field.name}~ : \{field.ty}")
    }
    inits.push("\{field.name}")
    updaters.push(
      (
        $|\{vis}fn \{name}::with_\{field.name}(self : \{name}, \{field.name} : \{field.ty}) -> \{name} {
        $|  { ..self, \{field.name}, }
        $|}
      ),
    )
  }
  let make_fn =
    $|\{vis}fn \{name}::make(\{params.join(", ")}) -> \{name} {
    $|  { \{inits.join(", ")}, }
    $|}
  if updaters.is_empty() {
    make_fn
  } else {
    make_fn + "\n\n" + updaters.join("\n\n")
  }
}

///|
/// Emit `<Name>Builder` with optional slots, fluent setters, and `build() -> Name?`.
fn emit_builder(
  name : String,
  fields : Array[@gen.Field],
  public : Bool,
) -> String {
  let vis = if public { "pub " } else { "" }
  let bname = "\{name}Builder"
  let struct_fields = []
  let empties = []
  let setters = []
  let guards = []
  let assigns = []
  for field in fields {
    let is_opt = inner_option(field.ty) is Some(_)
    let inner = inner_option(field.ty).unwrap_or(field.ty)
    let slot_ty = if is_opt { field.ty } else { "\{inner}?" }
    struct_fields.push("  \{field.name} : \{slot_ty}")
    empties.push("\{field.name}: None")
    setters.push(
      (
        $|\{vis}fn \{bname}::\{field.name}(self : \{bname}, value : \{inner}) -> \{bname} {
        $|  { ..self, \{field.name}: Some(value), }
        $|}
      ),
    )
    if is_opt {
      assigns.push("\{field.name}: self.\{field.name}")
    } else {
      guards.push(
        "  guard self.\{field.name} is Some(\{field.name}) else { return None }",
      )
      assigns.push("\{field.name}")
    }
  }
  let guard_block = if guards.is_empty() {
    ""
  } else {
    guards.join("\n") + "\n"
  }
  (
    $|\{vis}struct \{bname} {
    $|\{struct_fields.join("\n")}
    $|}
    $|
    $|\{vis}fn \{name}::builder() -> \{bname} {
    $|  { \{empties.join(", ")}, }
    $|}
    $|
    $|\{setters.join("\n\n")}
    $|
    $|\{vis}fn \{bname}::build(self : \{bname}) -> \{name}? {
    $|\{guard_block}  Some({ \{assigns.join(", ")}, })
    $|}
  )
}

///|
/// Emit `<Name>::to_<snake(Target)>(self) -> Target` mapping non-skipped fields.
fn emit_mapper(
  note : @attribute.Attribute,
  name : String,
  fields : Array[@gen.Field],
  public : Bool,
  file : String,
) -> String raise {
  let args = mapper_spec.bind(note)
  let target = args.str("to").unwrap_or("")
  if target == "" {
    fail("\{at(note, file)}: `#model.mapper` requires a non-empty `to`")
  }
  let vis = if public { "pub " } else { "" }
  let assigns = []
  for field in fields {
    let mut skip = false
    let mut renamed = None
    for attr in model_attrs(field.attrs, file) {
      match @attr.name_of(attr) {
        Some("model.skip") => skip = true
        Some("model.field") => renamed = field_spec.bind(attr).str("name")
        None =>
          if parse_raw_kv(attr.raw, "model.field") is Some(kv) {
            renamed = kv.get("name")
          }
        _ => ()
      }
    }
    if skip {
      continue
    }
    let dst = renamed.unwrap_or(field.name)
    assigns.push("\{dst}: self.\{field.name}")
  }
  let fn_name = "to_" + snake(target)
  (
    $|\{vis}fn \{name}::\{fn_name}(self : \{name}) -> \{target} {
    $|  { \{assigns.join(", ")}, }
    $|}
  )
}

///|
/// Emit `<Name>::validate_hooks(instance : Json) -> Array[(String, String)]`
/// wiring compile-time `#model.validate` callbacks.
fn emit_validators(
  name : String,
  validators : Array[(String, String, String)],
  public : Bool,
) -> String {
  let vis = if public { "pub " } else { "" }
  let body : Array[String] = ["  let out : Array[(String, String)] = []"]
  for v in validators {
    let (fn_name, _stage, _field) = v
    body.push("  for issue in \{fn_name}(instance) { out.push(issue) }")
  }
  body.push("  out")
  (
    $|\{vis}fn \{name}::validate_hooks(instance : Json) -> Array[(String, String)] {
    $|\{body.join("\n")}
    $|}
  )
}
