// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Policy for unknown properties not declared on a [`Model`].
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) enum ExtraFields {
  /// Preserve unrecognized keys on the payload (JSON Schema default).
  Allow
  /// Silently strip unrecognized keys during coercion.
  Ignore
  /// Reject unrecognized keys with [`Refused::ForbiddenField`] and emit
  /// `additionalProperties: false`.
  Forbid
}

///|
pub extend ExtraFields with Eq::{equal, not_equal}

///|
pub extend ExtraFields with Compare::{compare, lt, le, ge, gt}

///|
pub extend ExtraFields with Hash::{hash, hash_combine}

///|
pub extend ExtraFields with Debug::{to_repr}

///|
pub extend ExtraFields with ToJson::{to_json}

///|
pub extend ExtraFields with FromJson::{from_json}

///|
pub impl Default for ExtraFields with fn default() -> ExtraFields {
  Allow
}

///|
/// Modeling, coercion, redaction, and projection policy merged through
/// `@moonknob.Merge` (`Preset < ModelConfig < Flat`).
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) struct ModelConfig {
  /// Default field naming style applied during projection and serialization.
  naming : NamingCase
  /// How unknown fields outside the model are handled.
  extra : ExtraFields
  /// Whether coercion accepts only native JSON types (`Strict`) or lossless
  /// conversions (`Lax`).
  coerce : CoerceMode
  /// Whether sensitive fields are masked automatically during serialization/logging.
  redact : Bool
  /// Whether unresolved `Ref` targets fail validation instead of passing through.
  strict_refs : Bool
}

///|
pub extend ModelConfig with Eq::{equal, not_equal}

///|
pub extend ModelConfig with Compare::{compare, lt, le, ge, gt}

///|
pub extend ModelConfig with Hash::{hash, hash_combine}

///|
pub extend ModelConfig with Debug::{to_repr}

///|
pub extend ModelConfig with ToJson::{to_json}

///|
pub extend ModelConfig with FromJson::{from_json}

///|
/// Library preset for [`ModelConfig`]: identity field names, unknown keys
/// allowed, strict coercion, redaction enabled, and strict reference resolution.
pub let model_config : ModelConfig = {
  naming: Identity,
  extra: Allow,
  coerce: Strict,
  redact: true,
  strict_refs: true,
}

///|
pub impl Default for ModelConfig with fn default() -> ModelConfig {
  model_config
}

///|
pub impl @moonknob.Mergeable for ModelConfig with fn merge_into(
  self,
  other,
  merge,
  prefix,
) {
  let key = fn(name : String) -> String {
    if prefix.length() == 0 {
      name
    } else {
      @moonknob.Merge::scoped_name(prefix, name)
    }
  }
  {
    naming: merge.pick(key("naming"), self.naming, Some(other.naming)),
    extra: merge.pick(key("extra"), self.extra, Some(other.extra)),
    coerce: merge.pick(key("coerce"), self.coerce, Some(other.coerce)),
    redact: merge.pick(key("redact"), self.redact, Some(other.redact)),
    strict_refs: merge.pick(
      key("strict_refs"),
      self.strict_refs,
      Some(other.strict_refs),
    ),
  }
}

///|
/// Resolve a base [`ModelConfig`] against flat parameter overrides through
/// `@moonknob.Merge` (`Preset < ModelConfig < Flat`).
#callsite(autofill(loc))
pub fn ModelConfig::resolve(
  config~ : ModelConfig = model_config,
  naming? : NamingCase,
  extra? : ExtraFields,
  coerce? : CoerceMode,
  redact? : Bool,
  strict_refs? : Bool,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[ModelConfig] = Ignore,
  loc~ : SourceLoc,
) -> ModelConfig {
  let m = @moonknob.Merge::new(wins)
  let merged : ModelConfig = {
    naming: m.pick("naming", config.naming, naming),
    extra: m.pick("extra", config.extra, extra),
    coerce: m.pick("coerce", config.coerce, coerce),
    redact: m.pick("redact", config.redact, redact),
    strict_refs: m.pick("strict_refs", config.strict_refs, strict_refs),
  }
  m.settle(clash, config, merged, "moonmodel: model_config and arguments", loc~)
}

///|
/// Resolve a [`ModelConfig`] while recording full `@moonknob.Provenance`
/// traces for each knob (`Preset < ModelConfig < Flat`).
#callsite(autofill(loc))
pub fn ModelConfig::resolve_traced(
  config~ : ModelConfig = model_config,
  naming? : NamingCase,
  extra? : ExtraFields,
  coerce? : CoerceMode,
  redact? : Bool,
  strict_refs? : Bool,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[ModelConfig] = Ignore,
  loc~ : SourceLoc,
) -> (ModelConfig, @moonknob.Provenance) {
  let m = @moonknob.Merge::new(wins)
  let prov = @moonknob.Provenance::new()
  let base_origin = if config == model_config {
    @moonknob.Origin::Preset
  } else {
    @moonknob.Origin::Record("ModelConfig")
  }
  let merged : ModelConfig = {
    naming: m.pick_traced(
      prov,
      "naming",
      config.naming,
      base_origin,
      naming,
      @moonknob.Origin::here_flat("naming", loc~),
    ),
    extra: m.pick_traced(
      prov,
      "extra",
      config.extra,
      base_origin,
      extra,
      @moonknob.Origin::here_flat("extra", loc~),
    ),
    coerce: m.pick_traced(
      prov,
      "coerce",
      config.coerce,
      base_origin,
      coerce,
      @moonknob.Origin::here_flat("coerce", loc~),
    ),
    redact: m.pick_traced(
      prov,
      "redact",
      config.redact,
      base_origin,
      redact,
      @moonknob.Origin::here_flat("redact", loc~),
    ),
    strict_refs: m.pick_traced(
      prov,
      "strict_refs",
      config.strict_refs,
      base_origin,
      strict_refs,
      @moonknob.Origin::here_flat("strict_refs", loc~),
    ),
  }
  let settled = m.settle(
    clash,
    config,
    merged,
    "moonmodel: model_config and arguments",
    loc~,
  )
  (settled, prov)
}
