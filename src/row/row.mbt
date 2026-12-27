// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The element kind stored in a standard eight-byte-slot binary row.
#derive(Eq, Debug, ToJson, FromJson)
pub(all) enum SlotKind {
  /// Boolean flag value.
  Bool
  /// Signed 8-bit integer value.
  Int8
  /// Signed 16-bit integer value.
  Int16
  /// Signed 32-bit integer value.
  Int32
  /// Signed 64-bit integer value.
  Int64
  /// IEEE 754 32-bit floating-point value.
  Float32
  /// IEEE 754 64-bit floating-point value.
  Float64
  /// Variable-length UTF-8 string value.
  String
  /// Variable-length binary byte value.
  Binary
  /// Timestamp instant (microseconds since epoch).
  Timestamp
  /// Calendar date (days since epoch).
  Date
  /// Elapsed duration (microseconds).
  Duration
  /// Variable-length homogeneous array value.
  Array(SlotKind)
  /// Variable-length key-value map.
  Map(SlotKind, SlotKind)
  /// Variable-length nested struct row.
  Struct(Array[Slot])
}

///|
pub extend SlotKind with Eq::{equal, not_equal}

///|
pub extend SlotKind with Debug::{to_repr}

///|
pub extend SlotKind with ToJson::{to_json}

///|
pub extend SlotKind with FromJson::{from_json}

///|
/// One field slot inside a standard binary row layout.
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct Slot {
  /// Zero-based slot index within the row.
  index : Int32
  /// Byte offset of this eight-byte slot from the start of the row.
  offset : Int32
  /// Field name.
  name : String
  /// Slot element kind.
  kind : SlotKind
  /// Whether null values are allowed for this slot.
  nullable : Bool
  /// Whether the payload lives in the trailing variable-length region.
  variable : Bool
}

///|
pub extend Slot with Eq::{equal, not_equal}

///|
pub extend Slot with Debug::{to_repr}

///|
pub extend Slot with ToJson::{to_json}

///|
pub extend Slot with FromJson::{from_json}

///|
/// The computed layout of a standard binary row.
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct Layout {
  /// Byte width of the leading null bitmap, rounded up to 8-byte words.
  bitmap_bytes : Int32
  /// Byte width of the fixed slot table (`slots.length() * 8`).
  fixed_bytes : Int32
  /// Ordered field slots.
  slots : Array[Slot]
}

///|
pub extend Layout with Eq::{equal, not_equal}

///|
pub extend Layout with Debug::{to_repr}

///|
pub extend Layout with ToJson::{to_json}

///|
pub extend Layout with FromJson::{from_json}

///|
/// A field that could not be projected into a standard binary row layout, and why.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) struct Skipped {
  /// Name of the skipped model field.
  field : String
  /// Reason the field has no standard row representation.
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
fn is_variable(kind : SlotKind) -> Bool {
  match kind {
    String | Binary | Array(_) | Map(_, _) | Struct(_) => true
    _ => false
  }
}

///|
fn slot_kind_of(
  kind : @moonmodel.Type,
  format : String?,
  defs : Map[String, @moonmodel.Model],
  visiting : Array[String],
  naming : @moonmodel.NamingCase,
) -> Result[SlotKind, String] {
  match kind {
    Bool => Ok(SlotKind::Bool)
    Int => Ok(SlotKind::Int32)
    Big => Ok(SlotKind::Int64)
    Real => Ok(SlotKind::Float64)
    Text =>
      match format {
        Some("date") => Ok(SlotKind::Date)
        Some("duration") => Ok(SlotKind::Duration)
        _ => Ok(SlotKind::String)
      }
    Bytes => Ok(SlotKind::Binary)
    Stamp => Ok(SlotKind::Timestamp)
    List(inner) =>
      match slot_kind_of(inner, None, defs, visiting, naming) {
        Ok(item) => Ok(SlotKind::Array(item))
        Err(why) => Err(why)
      }
    Dict(val) =>
      match slot_kind_of(val, None, defs, visiting, naming) {
        Ok(item) => Ok(SlotKind::Map(SlotKind::String, item))
        Err(why) => Err(why)
      }
    Nest(nested) =>
      Ok(SlotKind::Struct(layout_of(nested, defs, visiting, naming).0.slots))
    Ref(name) => {
      if visiting.contains(name) {
        return Err("recursive reference `\{name}`")
      }
      match defs.get(name) {
        Some(target) => {
          visiting.push(name)
          let (sub, _skipped) = layout_of(target, defs, visiting, naming)
          ignore(visiting.pop())
          Ok(SlotKind::Struct(sub.slots))
        }
        None => Err("unresolved reference `\{name}`")
      }
    }
    Wire(layout) =>
      if layout.unsigned {
        Err("unsigned wire integer is unsupported in standard row layout")
      } else {
        match (layout.kind, layout.bits) {
          (Int | Big, Some(8)) => Ok(SlotKind::Int8)
          (Int | Big, Some(16)) => Ok(SlotKind::Int16)
          (Int | Big, Some(32)) => Ok(SlotKind::Int32)
          (Int | Big, Some(64)) => Ok(SlotKind::Int64)
          (Real, Some(32)) => Ok(SlotKind::Float32)
          (Real, Some(64)) => Ok(SlotKind::Float64)
          (inner, _) => slot_kind_of(inner, format, defs, visiting, naming)
        }
      }
    Any => Err("untyped `Any` field has no standard row layout")
    Raw(_) => Err("opaque `Raw` field has no standard row layout")
  }
}

///|
fn layout_of(
  model : @moonmodel.Model,
  defs : Map[String, @moonmodel.Model],
  visiting : Array[String],
  naming : @moonmodel.NamingCase,
) -> (Layout, Array[Skipped]) {
  let kept : Array[(String, SlotKind, Bool)] = []
  let skipped = []
  for field in model.fields {
    let fname = @moonmodel.output_name(field, naming~)
    match slot_kind_of(field.kind, field.check.format, defs, visiting, naming) {
      Ok(kind) => kept.push((fname, kind, field.nullable || !field.required))
      Err(why) => skipped.push({ field: fname, why, })
    }
  }
  build_layout(kept, skipped)
}

///|
fn build_layout(
  kept : Array[(String, SlotKind, Bool)],
  skipped : Array[Skipped],
) -> (Layout, Array[Skipped]) {
  let n = kept.length()
  let bitmap_bytes = if n == 0 { 0 } else { (n + 63) / 64 * 8 }
  let fixed_bytes = n * 8
  let slots = []
  for i = 0; i < n; i = i + 1 {
    let (name, kind, nullable) = kept[i]
    slots.push({
      index: i,
      offset: bitmap_bytes + i * 8,
      name,
      kind,
      nullable,
      variable: is_variable(kind),
    })
  }
  ({ bitmap_bytes, fixed_bytes, slots, }, skipped)
}

///|
/// Projects a model into a standard eight-byte-slot binary row layout and reports skipped fields.
pub fn of(
  model : @moonmodel.Model,
  defs~ : Map[String, @moonmodel.Model] = Map([]),
) -> (Layout, Array[Skipped]) {
  layout_of(model, defs, [model.name], Identity)
}

///|
/// Project a discriminated [`@moonmodel.UnionSpec`] into a binary row layout
/// carrying a leading non-null `Int32` tag slot followed by one nullable struct
/// slot per variant.
pub fn of_union(
  spec : @moonmodel.UnionSpec,
  defs~ : Map[String, @moonmodel.Model] = Map([]),
) -> (Layout, Array[Skipped]) {
  let tag_name = match spec.mode {
    Internal(tag~) | Adjacent(tag~, ..) => tag
    External | Untagged => "_tag"
  }
  let kept : Array[(String, SlotKind, Bool)] = [
    (tag_name, SlotKind::Int32, false),
  ]
  let skipped : Array[Skipped] = []
  for v in spec.variants {
    let (sub, sub_skip) = layout_of(
      v.model,
      defs,
      [spec.name, v.name],
      Identity,
    )
    kept.push((v.name, SlotKind::Struct(sub.slots), true))
    for s in sub_skip {
      skipped.push({ field: "\{v.name}.\{s.field}", why: s.why, })
    }
  }
  build_layout(kept, skipped)
}

///|
/// Built-in [`@moonmodel.Projector`] emitting JSON-serialized binary row layouts.
#derive(Eq, Debug)
pub(all) struct RowProjector {
  /// Named models available when resolving `Ref` struct slots.
  defs : Map[String, @moonmodel.Model]
}

///|
pub extend RowProjector with Eq::{equal, not_equal}

///|
pub extend RowProjector with Debug::{to_repr}

///|
/// Construct a [`RowProjector`] with optional referenced model definitions.
pub fn RowProjector::new(
  defs~ : Map[String, @moonmodel.Model] = Map([]),
) -> RowProjector {
  { defs, }
}

///|
pub impl @moonmodel.Projector for RowProjector with fn name(_self) {
  "row"
}

///|
pub impl @moonmodel.Projector for RowProjector with fn project(
  self,
  model,
  config,
) {
  let (layout, skipped) = layout_of(
    model,
    self.defs,
    [model.name],
    config.naming,
  )
  let notes = skipped.map(s => @moonmodel.ProjectionNote::new(s.field, s.why))
  (layout.to_json().stringify(indent=2), notes)
}
