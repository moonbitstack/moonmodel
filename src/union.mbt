// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Discriminator encoding strategy for algebraic sum types (`serde`-compatible).
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) enum TagMode {
  /// Tag lives inside the variant object (`{ "<tag>": "<Variant>", ...fields }`).
  Internal(tag~ : String)
  /// Tag and payload sit side by side (`{ "<tag>": "<Variant>", "<content>": {...} }`).
  Adjacent(tag~ : String, content~ : String)
  /// Variant name wraps its payload as a single-key object (`{ "<Variant>": {...} }`).
  External
  /// Bare payload matched structurally by variant fields (`{ ...fields }`).
  Untagged
}

///|
pub extend TagMode with Eq::{equal, not_equal}

///|
pub extend TagMode with Compare::{compare, lt, le, ge, gt}

///|
pub extend TagMode with Hash::{hash, hash_combine}

///|
pub extend TagMode with Debug::{to_repr}

///|
pub extend TagMode with ToJson::{to_json}

///|
pub extend TagMode with FromJson::{from_json}

///|
/// One branch of a discriminated [`UnionSpec`].
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct UnionVariant {
  /// Variant identifier in MoonBit / target schemas.
  name : String
  /// Wire discriminator tag value (defaults to `name`).
  tag_value : String
  /// Payload model describing this variant's fields.
  model : Model
  /// Optional variant documentation.
  doc : String
}

///|
pub extend UnionVariant with Eq::{equal, not_equal}

///|
pub extend UnionVariant with Debug::{to_repr}

///|
pub extend UnionVariant with ToJson::{to_json}

///|
pub extend UnionVariant with FromJson::{from_json}

///|
/// Construct a [`UnionVariant`], defaulting `tag_value` to `name` when empty.
pub fn UnionVariant::new(
  name : String,
  model : Model,
  tag_value~ : String = "",
  doc~ : String = "",
) -> UnionVariant {
  {
    name,
    tag_value: if tag_value == "" {
      name
    } else {
      tag_value
    },
    model,
    doc,
  }
}

///|
/// Discriminated union / algebraic sum descriptor projected across JSON Schema,
/// OpenAPI, GraphQL `union`, and binary `row` tag layouts.
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct UnionSpec {
  /// Union type name.
  name : String
  /// Discriminator encoding strategy.
  mode : TagMode
  /// Ordered union branches.
  variants : Array[UnionVariant]
  /// Optional union documentation.
  doc : String
}

///|
pub extend UnionSpec with Eq::{equal, not_equal}

///|
pub extend UnionSpec with Debug::{to_repr}

///|
pub extend UnionSpec with ToJson::{to_json}

///|
pub extend UnionSpec with FromJson::{from_json}

///|
/// Construct a [`UnionSpec`] (defaults to `External` tagging).
pub fn UnionSpec::new(
  name : String,
  variants : Array[UnionVariant],
  mode~ : TagMode = External,
  doc~ : String = "",
) -> UnionSpec {
  { name, mode, variants, doc, }
}

///|
/// Find a variant by either its `name` or its wire `tag_value`.
pub fn UnionSpec::variant(self : UnionSpec, key : String) -> UnionVariant? {
  for v in self.variants {
    if v.name == key || v.tag_value == key {
      return Some(v)
    }
  }
  None
}

///|
/// Return the ordered variant names in this union.
pub fn UnionSpec::variant_names(self : UnionSpec) -> Array[String] {
  self.variants.map(v => v.name)
}

///|
/// Encode a `(variant_name, payload)` pair using this union's [`TagMode`]
/// in `serde_json`-compatible JSON form.
pub fn UnionSpec::encode_json(
  self : UnionSpec,
  variant_name : String,
  payload : Json,
) -> Json? {
  guard self.variant(variant_name) is Some(v) else { return None }
  match self.mode {
    Internal(tag~) =>
      match payload {
        Object(fields) => {
          let out : Map[String, Json] = Map([])
          out[tag] = Json::string(v.tag_value)
          for k, val in fields {
            out[k] = val
          }
          Some(Json::object(out))
        }
        _ => None
      }
    Adjacent(tag~, content~) =>
      Some(
        Json::object(
          Map([(tag, Json::string(v.tag_value)), (content, payload)]),
        ),
      )
    External => Some(Json::object(Map([(v.tag_value, payload)])))
    Untagged => Some(payload)
  }
}

///|
/// Decode a `serde_json`-compatible JSON value back into `(variant_name, payload)`
/// according to this union's [`TagMode`].
pub fn UnionSpec::decode_json(
  self : UnionSpec,
  value : Json,
) -> (String, Json)? {
  match self.mode {
    Internal(tag~) => {
      guard value is Object(fields) else { return None }
      guard fields.get(tag) is Some(String(tag_val)) else { return None }
      guard self.variant(tag_val) is Some(v) else { return None }
      let payload : Map[String, Json] = Map([])
      for k, val in fields {
        if k != tag {
          payload[k] = val
        }
      }
      Some((v.name, Json::object(payload)))
    }
    Adjacent(tag~, content~) => {
      guard value is Object(fields) else { return None }
      guard fields.get(tag) is Some(String(tag_val)) else { return None }
      guard fields.get(content) is Some(payload) else { return None }
      guard self.variant(tag_val) is Some(v) else { return None }
      Some((v.name, payload))
    }
    External => {
      guard value is Object(fields) && fields.length() == 1 else { return None }
      for k, payload in fields {
        match self.variant(k) {
          Some(v) => return Some((v.name, payload))
          None => return None
        }
      }
      None
    }
    Untagged => {
      guard value is Object(fields) else { return None }
      for v in self.variants {
        if matches_untagged(v.model, fields) {
          return Some((v.name, value))
        }
      }
      None
    }
  }
}

///|
fn matches_untagged(model : Model, fields : Map[String, Json]) -> Bool {
  for f in model.fields {
    if f.required && !fields.contains(f.name) {
      return false
    }
  }
  for k, _ in fields {
    if model.field(k) is None {
      return false
    }
  }
  true
}
