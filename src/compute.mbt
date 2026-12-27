// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A derived read-only field projected in output schemas (`readOnly: true`)
/// and excluded from write inputs (GraphQL `input`, SQL `INSERT`, and required
/// input validation).
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct ComputedField {
  /// Output property name.
  name : String
  /// Projected value type.
  kind : Type
  /// Optional human-readable documentation.
  doc : String
  /// Optional value bounds.
  check : Check
}

///|
pub extend ComputedField with Eq::{equal, not_equal}

///|
pub extend ComputedField with Debug::{to_repr}

///|
pub extend ComputedField with ToJson::{to_json}

///|
pub extend ComputedField with FromJson::{from_json}

///|
/// Construct a read-only [`ComputedField`].
pub fn ComputedField::new(
  name : String,
  kind : Type,
  doc~ : String = "",
  check~ : Check = check,
) -> ComputedField {
  { name, kind, doc, check, }
}

///|
/// Convert a [`ComputedField`] into an optional [`Field`] descriptor for
/// read-side schema emission.
pub fn ComputedField::to_field(self : ComputedField) -> Field {
  Field::new(
    self.name,
    self.kind,
    required=false,
    doc=self.doc,
    check=self.check,
  )
}
