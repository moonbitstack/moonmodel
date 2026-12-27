// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A model feature a projection could not express directly, and why.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) struct ProjectionNote {
  /// Name of the field or union branch that degraded or was skipped.
  field : String
  /// Human-readable reason the target dialect could not carry the feature.
  why : String
}

///|
pub extend ProjectionNote with Eq::{equal, not_equal}

///|
pub extend ProjectionNote with Compare::{compare, lt, le, ge, gt}

///|
pub extend ProjectionNote with Hash::{hash, hash_combine}

///|
pub extend ProjectionNote with Debug::{to_repr}

///|
pub extend ProjectionNote with ToJson::{to_json}

///|
pub extend ProjectionNote with FromJson::{from_json}

///|
/// Construct a [`ProjectionNote`] reporting an unprojected feature.
pub fn ProjectionNote::new(field : String, why : String) -> ProjectionNote {
  { field, why, }
}

///|
/// Open self-description contract for any value or witness that exposes a
/// [`Model`] descriptor.
pub(open) trait Describe {
  fn describe(Self) -> Model
}

///|
pub impl Describe for Model with fn describe(self) {
  self
}

///|
/// Return the [`Model`] exposed by any value implementing [`Describe`].
pub fn describe_of(value : &Describe) -> Model {
  value.describe()
}

///|
/// Open projection bridge (`P01`) allowing built-in and external third-party
/// target emitters (such as Protobuf, Avro, TypeScript, or C ABI headers) to
/// project a [`Model`] under [`ModelConfig`] without modifying `moonmodel`.
pub(open) trait Projector {
  fn name(Self) -> String
  fn project(Self, Model, ModelConfig) -> (String, Array[ProjectionNote])
}

///|
/// Project a [`Model`] through any [`Projector`] under `config` (defaults to
/// [`model_config`]).
pub fn project_with(
  projector : &Projector,
  model : Model,
  config~ : ModelConfig = model_config,
) -> (String, Array[ProjectionNote]) {
  projector.project(model, config)
}
