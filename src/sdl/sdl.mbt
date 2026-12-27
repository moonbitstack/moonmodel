// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A field GraphQL has no type for, and why.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) struct Skipped {
  field : String
  why : String
}

///|
pub extend Skipped with Eq::{equal, not_equal}

///|
pub extend Skipped with Compare::{compare, lt, le, ge, gt}

///|
pub extend Skipped with Hash::{hash, hash_combine}

///|
pub extend Skipped with Debug::{to_repr}

///|
pub extend Skipped with ToJson::{to_json}

///|
pub extend Skipped with FromJson::{from_json}

///|
/// The scalar a `Stamp` is written as.
///
/// GraphQL has five built-in scalars and no date among them, so every schema
/// that carries one declares a custom scalar. `DateTime` is what the
/// ecosystem settled on; a schema using another name says so here.
pub let stamp : String = "DateTime"

///|
/// The scalar bytes are written as, for the same reason.
pub let bytes : String = "Base64"

///|
/// A model as a GraphQL object type.
///
/// `input` writes `input` instead of `type`, which is the same shape under a
/// different keyword and the one GraphQL requires for arguments.
pub fn of(
  model : @moonmodel.Model,
  input~ : Bool = false,
  stamp~ : String = stamp,
  bytes~ : String = bytes,
) -> (String, Array[Skipped]) {
  of_config(model, input~, stamp~, bytes~, naming=Identity)
}

///|
/// Project a model to GraphQL SDL honouring `naming` casing; read-only computed
/// fields appear on output `type` declarations and are excluded from `input`.
pub fn of_config(
  model : @moonmodel.Model,
  input~ : Bool = false,
  stamp~ : String = stamp,
  bytes~ : String = bytes,
  naming~ : @moonmodel.NamingCase = Identity,
) -> (String, Array[Skipped]) {
  let skipped = []
  let out = StringBuilder()
  if model.doc != "" {
    out.write_string("\"\"\"\n")
    out.write_string(model.doc)
    out.write_string("\n\"\"\"\n")
  }
  out.write_string(if input { "input " } else { "type " })
  out.write_string(model.name)
  out.write_string(" {\n")
  for field in model.fields {
    let fname = @moonmodel.output_name(field, naming~)
    match written(field.kind, stamp, bytes) {
      None => skipped.push({ field: fname, why: untypeable(field.kind), })
      Some(kind) => {
        if field.doc != "" {
          out.write_string("  \"\{field.doc}\"\n")
        }
        out.write_string("  \{fname}: \{kind}")
        if field.required && !field.nullable {
          out.write_string("!")
        }
        out.write_string("\n")
      }
    }
  }
  if !input {
    for comp in model.computed {
      let cname = @moonmodel.convert_case(comp.name, naming)
      match written(comp.kind, stamp, bytes) {
        None => skipped.push({ field: cname, why: untypeable(comp.kind), })
        Some(kind) => {
          if comp.doc != "" {
            out.write_string("  \"\{comp.doc}\"\n")
          }
          out.write_string("  \{cname}: \{kind}!\n")
        }
      }
    }
  }
  out.write_string("}")
  (out.to_string(), skipped)
}

///|
/// Project a discriminated [`@moonmodel.UnionSpec`] to a GraphQL `union` declaration.
pub fn union_sdl(spec : @moonmodel.UnionSpec) -> String {
  let out = StringBuilder()
  if spec.doc != "" {
    out.write_string("\"\"\"\n")
    out.write_string(spec.doc)
    out.write_string("\n\"\"\"\n")
  }
  let members = spec.variants.map(v => v.name).join(" | ")
  out.write_string("union \{spec.name} = \{members}")
  out.to_string()
}

///|
/// Several models, and every scalar they need declared, in one document.
pub fn document(
  models : ArrayView[@moonmodel.Model],
  stamp~ : String = stamp,
  bytes~ : String = bytes,
) -> String {
  let scalars = []
  for model in models {
    for field in model.fields {
      if uses(field.kind, Stamp) && !scalars.contains(stamp) {
        scalars.push(stamp)
      }
      if uses(field.kind, Bytes) && !scalars.contains(bytes) {
        scalars.push(bytes)
      }
    }
    for comp in model.computed {
      if uses(comp.kind, Stamp) && !scalars.contains(stamp) {
        scalars.push(stamp)
      }
      if uses(comp.kind, Bytes) && !scalars.contains(bytes) {
        scalars.push(bytes)
      }
    }
  }
  let out = StringBuilder()
  for one in scalars {
    out.write_string("scalar \{one}\n")
  }
  if scalars.length() > 0 {
    out.write_string("\n")
  }
  for i = 0; i < models.length(); i = i + 1 {
    let (text, _skipped) = of(models[i], stamp~, bytes~)
    out.write_string(text)
    out.write_string("\n")
    if i + 1 < models.length() {
      out.write_string("\n")
    }
  }
  out.to_string()
}

///|
/// Built-in [`@moonmodel.Projector`] emitting GraphQL SDL declarations.
#derive(Eq, Debug)
pub(all) struct SdlProjector {
  /// Emit `input` when `true`, `type` when `false`.
  input : Bool
  /// Custom scalar name used for `Stamp`.
  stamp : String
  /// Custom scalar name used for `Bytes`.
  bytes : String
}

///|
pub extend SdlProjector with Eq::{equal, not_equal}

///|
pub extend SdlProjector with Debug::{to_repr}

///|
/// Construct an [`SdlProjector`] for GraphQL SDL output.
pub fn SdlProjector::new(
  input~ : Bool = false,
  stamp~ : String = stamp,
  bytes~ : String = bytes,
) -> SdlProjector {
  { input, stamp, bytes, }
}

///|
pub impl @moonmodel.Projector for SdlProjector with fn name(_self) {
  "graphql-sdl"
}

///|
pub impl @moonmodel.Projector for SdlProjector with fn project(
  self,
  model,
  config,
) {
  let (text, skipped) = of_config(
    model,
    input=self.input,
    stamp=self.stamp,
    bytes=self.bytes,
    naming=config.naming,
  )
  (text, skipped.map(s => @moonmodel.ProjectionNote::new(s.field, s.why)))
}

///|
fn uses(kind : @moonmodel.Type, want : @moonmodel.Type) -> Bool {
  if kind == want {
    return true
  }
  match kind {
    List(inner) | Dict(inner) => uses(inner, want)
    Wire(layout) => uses(layout.kind, want)
    _ => false
  }
}

///|
fn written(kind : @moonmodel.Type, stamp : String, bytes : String) -> String? {
  match kind {
    Bool => Some("Boolean")
    Int => Some("Int")
    Big => Some("String")
    Real => Some("Float")
    Text => Some("String")
    Bytes => Some(bytes)
    Stamp => Some(stamp)
    List(inner) => written(inner, stamp, bytes).map(t => "[" + t + "!]")
    Ref(name) => Some(name)
    Wire(layout) =>
      match layout.kind {
        Int | Big =>
          match layout.bits {
            Some(bits) =>
              if bits > 32 || (layout.unsigned && bits >= 32) {
                Some("String")
              } else {
                Some("Int")
              }
            None =>
              if layout.unsigned || layout.kind is Big {
                Some("String")
              } else {
                Some("Int")
              }
          }
        other => written(other, stamp, bytes)
      }
    Dict(_) | Nest(_) | Any | Raw(_) => None
  }
}

///|
fn untypeable(kind : @moonmodel.Type) -> String {
  match kind {
    Dict(_) =>
      "a mapping with open keys has no GraphQL type; declare a list of pairs"
    Nest(_) =>
      "every GraphQL type is named; give this model a name and refer to it"
    Any => "anything at all has no GraphQL type"
    Raw(_) => "a schema written out by hand has no GraphQL type"
    Wire(layout) => untypeable(layout.kind)
    List(_) => "the element has no GraphQL type"
    _ => "no GraphQL type"
  }
}
