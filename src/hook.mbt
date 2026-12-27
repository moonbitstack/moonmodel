// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Execution stage for a [`FieldValidator`] hook.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) enum HookStage {
  /// Runs on raw input values before coercion and JSON Schema validation.
  Before
  /// Runs on coerced values after JSON Schema validation succeeds.
  After
  /// Runs around field validation (both pre-inspection and post-check).
  Wrap
}

///|
pub extend HookStage with Eq::{equal, not_equal}

///|
pub extend HookStage with Compare::{compare, lt, le, ge, gt}

///|
pub extend HookStage with Hash::{hash, hash_combine}

///|
pub extend HookStage with Debug::{to_repr}

///|
pub extend HookStage with ToJson::{to_json}

///|
pub extend HookStage with FromJson::{from_json}

///|
/// One collected validation issue carrying a JSON Pointer path, message, and
/// autofilled caller source location.
pub(all) struct ValidationIssue {
  /// JSON Pointer to the offending value (`""` for root-level invariants).
  path : String
  /// Human-readable description of why validation failed.
  message : String
  /// Caller source location captured via `#callsite(autofill(loc))`.
  loc : SourceLoc
}

///|
pub impl Eq for ValidationIssue with fn equal(self, other) {
  self.path == other.path &&
  self.message == other.message &&
  self.loc.to_string() == other.loc.to_string()
}

///|
pub extend ValidationIssue with Eq::{equal, not_equal}

///|
pub impl Show for ValidationIssue with fn output(self, logger) {
  let at = if self.path == "" { "/" } else { self.path }
  logger.write_string("\{at}: \{self.message} (\{self.loc})")
}

///|
pub extend ValidationIssue with Show::{output, to_string}

///|
/// Construct a [`ValidationIssue`] capturing the caller's source location.
#callsite(autofill(loc))
pub fn ValidationIssue::new(
  path : String,
  message : String,
  loc~ : SourceLoc,
) -> ValidationIssue {
  { path, message, loc, }
}

///|
/// Multi-error validation outcome produced by hook-aware validation pipelines.
pub(all) struct ValidationReport {
  /// `true` iff `issues` is empty.
  valid : Bool
  /// All collected field, schema, coercion, and cross-field issues.
  issues : Array[ValidationIssue]
}

///|
pub impl Eq for ValidationReport with fn equal(self, other) {
  self.valid == other.valid && self.issues == other.issues
}

///|
pub extend ValidationReport with Eq::{equal, not_equal}

///|
/// Construct a passing [`ValidationReport`] with zero issues.
pub fn ValidationReport::ok() -> ValidationReport {
  { valid: true, issues: [], }
}

///|
/// Construct a [`ValidationReport`] from collected `issues`.
pub fn ValidationReport::from_issues(
  issues : Array[ValidationIssue],
) -> ValidationReport {
  { valid: issues.is_empty(), issues, }
}

///|
/// Open contract for field-level validation and transformation hooks
/// (`Before` / `After` / `Wrap`).
pub(open) trait FieldValidator {
  fn stage(Self) -> HookStage
  fn field_name(Self) -> String
  fn validate(Self, Json) -> Result[Json, String]
}

///|
/// Open contract for cross-field model-level invariants (for example
/// `start_at <= end_at`), returning `(json_pointer_path, message)` pairs.
pub(open) trait ModelValidator {
  fn validate_model(Self, Json) -> Array[(String, String)]
}
