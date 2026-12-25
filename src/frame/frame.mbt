// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A columnar datatype for dataframe and Parquet-style table schemas.
#derive(Eq, Debug)
pub(all) enum Dtype {
  /// Boolean flag column.
  Bool
  /// Signed 32-bit integer column.
  Int32
  /// Signed 64-bit integer column.
  Int64
  /// IEEE 754 32-bit floating-point column.
  Float32
  /// IEEE 754 64-bit floating-point column.
  Float64
  /// UTF-8 string column.
  Utf8
  /// Raw byte-string column.
  Binary
  /// Calendar date column.
  Date
  /// Timestamp instant column.
  Timestamp
  /// Elapsed duration column.
  Duration
  /// Homogeneous list column.
  List(Dtype)
  /// Nested struct column.
  Struct(Array[Column])
}

///|
pub extend Dtype with Eq::{equal, not_equal}

///|
pub extend Dtype with Debug::{to_repr}

///|
/// One column in a projected columnar table schema.
#derive(Eq, Debug)
pub(all) struct Column {
  /// Column name.
  name : String
  /// Column datatype.
  dtype : Dtype
  /// Whether null values are allowed in this column.
  nullable : Bool
}

///|
pub extend Column with Eq::{equal, not_equal}

///|
pub extend Column with Debug::{to_repr}

///|
/// Constructs a column descriptor.
pub fn Column::new(
  name : String,
  dtype : Dtype,
  nullable~ : Bool = false,
) -> Column {
  { name, dtype, nullable, }
}

///|
/// A field that could not be projected into a columnar schema, and why.
#derive(Eq, Debug)
pub(all) struct Skipped {
  /// Name of the skipped model field.
  field : String
  /// Reason the field has no columnar representation.
  why : String
}

///|
pub extend Skipped with Eq::{equal, not_equal}

///|
pub extend Skipped with Debug::{to_repr}

///|
fn dtype_of(
  kind : @moonmodel.Type,
  format : String?,
  defs : Map[String, @moonmodel.Model],
  visiting : Array[String],
) -> Result[Dtype, String] {
  match kind {
    Bool => Ok(Dtype::Bool)
    Int => Ok(Dtype::Int32)
    Big => Ok(Dtype::Int64)
    Real => Ok(Dtype::Float64)
    Text =>
      match format {
        Some("date") => Ok(Dtype::Date)
        Some("duration") => Ok(Dtype::Duration)
        _ => Ok(Dtype::Utf8)
      }
    Bytes => Ok(Dtype::Binary)
    Stamp => Ok(Dtype::Timestamp)
    List(inner) =>
      match dtype_of(inner, None, defs, visiting) {
        Ok(item) => Ok(Dtype::List(item))
        Err(why) => Err(why)
      }
    Nest(nested) => Ok(Dtype::Struct(columns_of(nested, defs, visiting).0))
    Ref(name) => {
      if visiting.contains(name) {
        return Err("recursive reference `\{name}`")
      }
      match defs.get(name) {
        Some(target) => {
          visiting.push(name)
          let (cols, _skipped) = columns_of(target, defs, visiting)
          ignore(visiting.pop())
          Ok(Dtype::Struct(cols))
        }
        None => Err("unresolved reference `\{name}`")
      }
    }
    Wire(layout) =>
      match (layout.kind, layout.bits) {
        (Int | Big, Some(64)) => Ok(Dtype::Int64)
        (Int | Big, Some(8) | Some(16) | Some(32)) => Ok(Dtype::Int32)
        (Real, Some(32)) => Ok(Dtype::Float32)
        (Real, Some(64)) => Ok(Dtype::Float64)
        (inner, _) => dtype_of(inner, format, defs, visiting)
      }
    Dict(_) => Err("mapping field has no flat columnar type")
    Any => Err("untyped `Any` field has no columnar type")
    Raw(_) => Err("opaque `Raw` field has no columnar type")
  }
}

///|
fn columns_of(
  model : @moonmodel.Model,
  defs : Map[String, @moonmodel.Model],
  visiting : Array[String],
) -> (Array[Column], Array[Skipped]) {
  let columns = []
  let skipped = []
  for field in model.fields {
    match dtype_of(field.kind, field.check.format, defs, visiting) {
      Ok(dtype) =>
        columns.push({
          name: field.name,
          dtype,
          nullable: field.nullable || !field.required,
        })
      Err(why) => skipped.push({ field: field.name, why, })
    }
  }
  (columns, skipped)
}

///|
/// Projects a model into columnar table columns and reports any skipped fields.
pub fn of(
  model : @moonmodel.Model,
  defs~ : Map[String, @moonmodel.Model] = Map([]),
) -> (Array[Column], Array[Skipped]) {
  columns_of(model, defs, [model.name])
}
