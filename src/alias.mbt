// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Automatic identifier casing strategy applied to wire field names.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) enum NamingCase {
  /// Keep the declared field name unchanged.
  Identity
  /// Lowercase words joined with underscores (`user_id`).
  Snake
  /// Lower camel case (`userId`).
  Camel
  /// Upper camel / Pascal case (`UserId`).
  Pascal
  /// Lowercase words joined with hyphens (`user-id`).
  Kebab
}

///|
pub extend NamingCase with Eq::{equal, not_equal}

///|
pub extend NamingCase with Compare::{compare, lt, le, ge, gt}

///|
pub extend NamingCase with Hash::{hash, hash_combine}

///|
pub extend NamingCase with Debug::{to_repr}

///|
pub extend NamingCase with ToJson::{to_json}

///|
pub extend NamingCase with FromJson::{from_json}

///|
pub impl Default for NamingCase with fn default() -> NamingCase {
  Identity
}

///|
fn is_upper(c : Char) -> Bool {
  c >= 'A' && c <= 'Z'
}

///|
fn is_lower(c : Char) -> Bool {
  c >= 'a' && c <= 'z'
}

///|
fn to_lower_ascii(c : Char) -> Char {
  if is_upper(c) {
    (c.to_int() + 32).unsafe_to_char()
  } else {
    c
  }
}

///|
fn to_upper_ascii(c : Char) -> Char {
  if is_lower(c) {
    (c.to_int() - 32).unsafe_to_char()
  } else {
    c
  }
}

///|
fn split_words(name : String) -> Array[String] {
  let chars = name.to_array()
  let words : Array[String] = []
  let cur = StringBuilder()
  let flush = fn() {
    let s = cur.to_string()
    if s.length() > 0 {
      words.push(s)
      cur.reset()
    }
  }
  for i = 0; i < chars.length(); i = i + 1 {
    let c = chars[i]
    if c == '_' || c == '-' || c == ' ' {
      flush()
      continue
    }
    if is_upper(c) && cur.to_string().length() > 0 {
      let prev = chars[i - 1]
      let next_lower = i + 1 < chars.length() && is_lower(chars[i + 1])
      if !is_upper(prev) || next_lower {
        flush()
      }
    }
    cur.write_char(to_lower_ascii(c))
  }
  flush()
  words
}

///|
fn capitalize(word : String) -> String {
  let chars = word.to_array()
  if chars.is_empty() {
    return ""
  }
  let out = StringBuilder()
  out.write_char(to_upper_ascii(chars[0]))
  for i = 1; i < chars.length(); i = i + 1 {
    out.write_char(chars[i])
  }
  out.to_string()
}

///|
/// Convert an identifier into the requested [`NamingCase`].
pub fn convert_case(name : String, style : NamingCase) -> String {
  match style {
    Identity => name
    Snake => split_words(name).join("_")
    Kebab => split_words(name).join("-")
    Pascal => split_words(name).map(capitalize).join("")
    Camel => {
      let words = split_words(name)
      if words.is_empty() {
        return ""
      }
      let out = StringBuilder()
      out.write_string(words[0])
      for i = 1; i < words.length(); i = i + 1 {
        out.write_string(capitalize(words[i]))
      }
      out.to_string()
    }
  }
}

///|
/// Nested extraction path through JSON objects and array indices (e.g.
/// `["meta", "items", "0"]`), modelled on Pydantic `AliasPath`.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) struct AliasPath {
  /// Ordered path segments; non-negative integer segments index arrays.
  segments : Array[String]
}

///|
pub extend AliasPath with Eq::{equal, not_equal}

///|
pub extend AliasPath with Compare::{compare, lt, le, ge, gt}

///|
pub extend AliasPath with Hash::{hash, hash_combine}

///|
pub extend AliasPath with Debug::{to_repr}

///|
pub extend AliasPath with ToJson::{to_json}

///|
pub extend AliasPath with FromJson::{from_json}

///|
/// Construct an [`AliasPath`] from ordered key/index segments.
pub fn AliasPath::new(segments : Array[String]) -> AliasPath {
  { segments, }
}

///|
/// Follow this path from `root`, returning the extracted JSON value when every
/// segment resolves.
pub fn AliasPath::lookup(self : AliasPath, root : Json) -> Json? {
  if self.segments.is_empty() {
    return None
  }
  let mut cur = root
  for seg in self.segments {
    match cur {
      Object(map) =>
        match map.get(seg) {
          Some(next) => cur = next
          None => return None
        }
      Array(items) => {
        let idx = parse_nonneg_index(seg)
        match idx {
          Some(i) if i >= 0 && i < items.length() => cur = items[i]
          _ => return None
        }
      }
      _ => return None
    }
  }
  Some(cur)
}

///|
fn parse_nonneg_index(seg : String) -> Int32? {
  let chars = seg.to_array()
  if chars.is_empty() {
    return None
  }
  let mut acc = 0
  for c in chars {
    if c < '0' || c > '9' {
      return None
    }
    acc = acc * 10 + (c.to_int() - '0'.to_int())
  }
  Some(acc)
}

///|
/// Ordered fallback candidates for reading a field value (`AliasChoices`).
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) struct AliasChoices {
  /// Candidate paths tried in declaration order; the first match wins.
  paths : Array[AliasPath]
}

///|
pub extend AliasChoices with Eq::{equal, not_equal}

///|
pub extend AliasChoices with Compare::{compare, lt, le, ge, gt}

///|
pub extend AliasChoices with Hash::{hash, hash_combine}

///|
pub extend AliasChoices with Debug::{to_repr}

///|
pub extend AliasChoices with ToJson::{to_json}

///|
pub extend AliasChoices with FromJson::{from_json}

///|
/// Construct an [`AliasChoices`] from explicit [`AliasPath`] candidates.
pub fn AliasChoices::new(paths : Array[AliasPath]) -> AliasChoices {
  { paths, }
}

///|
/// Construct an [`AliasChoices`] from flat top-level candidate names.
pub fn AliasChoices::from_names(names : Array[String]) -> AliasChoices {
  { paths: names.map(n => AliasPath::new([n])), }
}

///|
/// Asymmetric validation and serialization alias specification for a [`Field`].
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) struct AliasSpec {
  /// Flat legacy or alternate input key names accepted during validation.
  read_aliases : Array[String]
  /// Optional nested extraction path checked on input payloads.
  read_path : AliasPath?
  /// Optional ordered candidate paths checked on input payloads.
  choices : AliasChoices?
  /// Dedicated wire name used when projecting schemas or serializing outputs.
  send_as : String?
}

///|
pub extend AliasSpec with Eq::{equal, not_equal}

///|
pub extend AliasSpec with Compare::{compare, lt, le, ge, gt}

///|
pub extend AliasSpec with Hash::{hash, hash_combine}

///|
pub extend AliasSpec with Debug::{to_repr}

///|
pub extend AliasSpec with ToJson::{to_json}

///|
pub extend AliasSpec with FromJson::{from_json}

///|
/// Construct an [`AliasSpec`] with optional read aliases, path, choices, and
/// serialization name (`send_as`).
pub fn AliasSpec::new(
  read_aliases~ : Array[String] = [],
  read_path? : AliasPath,
  choices? : AliasChoices,
  send_as? : String,
) -> AliasSpec {
  { read_aliases, read_path, choices, send_as, }
}

///|
/// Compute the wire output name for `field` under `naming`: explicit
/// `aliases.send_as` takes precedence over `convert_case(field.name, naming)`.
pub fn output_name(field : Field, naming~ : NamingCase = Identity) -> String {
  match field.aliases {
    Some(spec) =>
      match spec.send_as {
        Some(name) if name != "" => name
        _ => convert_case(field.name, naming)
      }
    None => convert_case(field.name, naming)
  }
}

///|
/// Return all top-level input keys recognized for `field` under `naming`.
pub fn read_candidates(
  field : Field,
  naming~ : NamingCase = Identity,
) -> Array[String] {
  let out : Array[String] = []
  let push_uniq = fn(key : String) {
    if key != "" && !out.contains(key) {
      out.push(key)
    }
  }
  push_uniq(field.name)
  push_uniq(output_name(field, naming~))
  match field.aliases {
    Some(spec) => {
      for name in spec.read_aliases {
        push_uniq(name)
      }
      if spec.read_path is Some(path) && path.segments.length() == 1 {
        push_uniq(path.segments[0])
      }
      if spec.choices is Some(ch) {
        for p in ch.paths {
          if p.segments.length() == 1 {
            push_uniq(p.segments[0])
          }
        }
      }
    }
    None => ()
  }
  out
}

///|
/// Extract a field's input JSON value from `root` by checking `read_path`,
/// `choices`, `read_aliases`, the cased `output_name`, and `field.name`.
pub fn resolve_read_value(
  root : Json,
  field : Field,
  naming~ : NamingCase = Identity,
) -> Json? {
  match field.aliases {
    Some(spec) => {
      if spec.read_path is Some(path) {
        if path.lookup(root) is Some(v) {
          return Some(v)
        }
      }
      if spec.choices is Some(ch) {
        for p in ch.paths {
          if p.lookup(root) is Some(v) {
            return Some(v)
          }
        }
      }
      if root is Object(map) {
        for name in spec.read_aliases {
          if map.get(name) is Some(v) {
            return Some(v)
          }
        }
      }
    }
    None => ()
  }
  guard root is Object(map) else { return None }
  let wired = output_name(field, naming~)
  if map.get(wired) is Some(v) {
    return Some(v)
  }
  map.get(field.name)
}
