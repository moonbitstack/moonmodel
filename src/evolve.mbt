// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Schema evolution compatibility direction (Avro / Cambria semantics).
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) enum CompatMode {
  /// New schema must stay compatible with existing writers/consumers.
  Backward
  /// Old schema must be able to read data produced by the new schema.
  Forward
  /// Both `Backward` and `Forward` compatibility must hold simultaneously.
  Full
}

///|
pub extend CompatMode with Eq::{equal, not_equal}

///|
pub extend CompatMode with Debug::{to_repr}

///|
pub impl Default for CompatMode with fn default() -> CompatMode {
  Backward
}

///|
/// Category of a breaking schema evolution change.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) enum EvolutionKind {
  /// A required field without a default was removed.
  RemovedRequiredField
  /// A new required field without a default was added.
  AddedRequiredField
  /// A field changed to an incompatible type.
  IncompatibleTypeChange
  /// A numeric or length constraint became incompatible with the peer version.
  NarrowedBound
  /// Nullability constraint became incompatible with the peer version.
  TightenedNullability
  /// Closed enum values changed incompatibly.
  RemovedEnumOption
}

///|
pub extend EvolutionKind with Eq::{equal, not_equal}

///|
pub extend EvolutionKind with Debug::{to_repr}

///|
/// One breaking schema evolution diagnostic reported by [`check_compat`].
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) struct EvolutionIssue {
  /// Name of the offending field.
  field : String
  /// Classification of the breaking change.
  kind : EvolutionKind
  /// Human-readable explanation of the incompatibility.
  detail : String
}

///|
pub extend EvolutionIssue with Eq::{equal, not_equal}

///|
pub extend EvolutionIssue with Debug::{to_repr}

///|
fn type_accepts_old(old_ty : Type, new_ty : Type) -> Bool {
  if old_ty == new_ty {
    return true
  }
  match (old_ty, new_ty) {
    (Int, Big) | (Int, Real) | (_, Any) => true
    (List(a), List(b)) | (Dict(a), Dict(b)) => type_accepts_old(a, b)
    _ => false
  }
}

///|
fn ev(field : String, kind : EvolutionKind, detail : String) -> EvolutionIssue {
  { field, kind, detail, }
}

///|
fn check_lower(
  field : String,
  label : String,
  old_v : Double?,
  new_v : Double?,
  out : Array[EvolutionIssue],
) -> Unit {
  match (old_v, new_v) {
    (None, Some(b)) => out.push(ev(field, NarrowedBound, "added \{label}=\{b}"))
    (Some(a), Some(b)) if b > a =>
      out.push(ev(field, NarrowedBound, "raised \{label} from \{a} to \{b}"))
    _ => ()
  }
}

///|
fn check_upper(
  field : String,
  label : String,
  old_v : Double?,
  new_v : Double?,
  out : Array[EvolutionIssue],
) -> Unit {
  match (old_v, new_v) {
    (None, Some(b)) => out.push(ev(field, NarrowedBound, "added \{label}=\{b}"))
    (Some(a), Some(b)) if b < a =>
      out.push(ev(field, NarrowedBound, "lowered \{label} from \{a} to \{b}"))
    _ => ()
  }
}

///|
fn check_bounds_stricter(
  name : String,
  old_c : Check,
  new_c : Check,
  out : Array[EvolutionIssue],
) -> Unit {
  check_lower(name, "least", old_c.least, new_c.least, out)
  check_upper(name, "most", old_c.most, new_c.most, out)
  check_lower(name, "over", old_c.over, new_c.over, out)
  check_upper(name, "under", old_c.under, new_c.under, out)
  let s1 = old_c.shortest.map(v => v.to_double())
  let s2 = new_c.shortest.map(v => v.to_double())
  let l1 = old_c.longest.map(v => v.to_double())
  let l2 = new_c.longest.map(v => v.to_double())
  check_lower(name, "shortest", s1, s2, out)
  check_upper(name, "longest", l1, l2, out)
  if !new_c.options.is_empty() {
    if old_c.options.is_empty() {
      out.push(
        ev(name, RemovedEnumOption, "closed value set with enum options"),
      )
    } else {
      for opt in old_c.options {
        if !new_c.options.contains(opt) {
          let s = @moonjson.dumps(opt)
          out.push(ev(name, RemovedEnumOption, "removed option \{s}"))
        }
      }
    }
  }
}

///|
fn check_backward(old : Model, next : Model) -> Array[EvolutionIssue] {
  let out : Array[EvolutionIssue] = []
  for of in old.fields {
    match next.field(of.name) {
      None =>
        if of.required && of.default is None {
          out.push(ev(of.name, RemovedRequiredField, "removed required field"))
        }
      Some(nf) => {
        if !of.required && nf.required && nf.default is None {
          out.push(ev(nf.name, AddedRequiredField, "field became required"))
        }
        if !type_accepts_old(of.kind, nf.kind) {
          out.push(ev(nf.name, IncompatibleTypeChange, "incompatible type"))
        }
        if of.nullable && !nf.nullable {
          out.push(ev(nf.name, TightenedNullability, "no longer nullable"))
        }
        check_bounds_stricter(nf.name, of.check, nf.check, out)
      }
    }
  }
  for nf in next.fields {
    if old.field(nf.name) is None && nf.required && nf.default is None {
      out.push(ev(nf.name, AddedRequiredField, "added required field"))
    }
  }
  out
}

///|
fn check_forward(old : Model, next : Model) -> Array[EvolutionIssue] {
  let out : Array[EvolutionIssue] = []
  for of in old.fields {
    match next.field(of.name) {
      None =>
        if of.required && of.default is None {
          out.push(ev(of.name, RemovedRequiredField, "dropped required field"))
        }
      Some(nf) => {
        if of.required && !nf.required && of.default is None {
          out.push(ev(nf.name, RemovedRequiredField, "made required optional"))
        }
        if !type_accepts_old(nf.kind, of.kind) {
          out.push(ev(nf.name, IncompatibleTypeChange, "old rejects new type"))
        }
        if !of.nullable && nf.nullable {
          out.push(ev(nf.name, TightenedNullability, "new allows null"))
        }
        check_bounds_stricter(nf.name, nf.check, of.check, out)
      }
    }
  }
  out
}

///|
/// Statically check schema evolution compatibility between `old` and `next`
/// under `mode` (`Backward`, `Forward`, or `Full`).
pub fn check_compat(
  old : Model,
  next : Model,
  mode~ : CompatMode = Backward,
) -> Array[EvolutionIssue] {
  match mode {
    Backward => check_backward(old, next)
    Forward => check_forward(old, next)
    Full => {
      let out = check_backward(old, next)
      for issue in check_forward(old, next) {
        if !out.contains(issue) {
          out.push(issue)
        }
      }
      out
    }
  }
}

///|
/// One pure payload migration lens step across schema versions.
pub(all) enum MigrationStep {
  /// Rename a top-level property key (`from` -> `to`).
  Rename(from~ : String, to~ : String)
  /// Populate `field` with `value` when absent.
  AddDefault(field~ : String, value~ : Json)
  /// Remove `field` from the payload (non-invertible).
  Drop(field~ : String)
  /// Apply pure transformation `forward` to `field` (invertible when `backward` is `Some`).
  Transform(
    field~ : String,
    forward~ : (Json) -> Json,
    backward~ : ((Json) -> Json)?,
  )
}

///|
/// Composable sequence of [`MigrationStep`] lenses transforming JSON payloads
/// across versions (e.g. `v1 -> v2 -> v3`).
pub struct MigrationChain {
  /// Ordered migration steps applied left to right.
  steps : Array[MigrationStep]
}

///|
/// Construct a [`MigrationChain`] from an optional initial list of steps.
pub fn MigrationChain::new(
  steps~ : Array[MigrationStep] = [],
) -> MigrationChain {
  { steps: steps.copy(), }
}

///|
/// Append one [`MigrationStep`] and return the extended chain.
pub fn MigrationChain::then(
  self : MigrationChain,
  step : MigrationStep,
) -> MigrationChain {
  let next = self.steps.copy()
  next.push(step)
  { steps: next, }
}

///|
/// Compose two migration chains (`self` followed by `other`).
pub fn MigrationChain::compose(
  self : MigrationChain,
  other : MigrationChain,
) -> MigrationChain {
  let next = self.steps.copy()
  for step in other.steps {
    next.push(step)
  }
  { steps: next, }
}

///|
/// Apply every step in this chain to a JSON object payload.
pub fn MigrationChain::apply(self : MigrationChain, payload : Json) -> Json {
  let mut cur = payload
  for step in self.steps {
    guard cur is Object(map) else { return cur }
    let next : Map[String, Json] = Map([])
    for k, v in map {
      next[k] = v
    }
    match step {
      Rename(from~, to~) =>
        if next.get(from) is Some(v) {
          next.remove(from)
          next[to] = v
        }
      AddDefault(field~, value~) =>
        if !next.contains(field) {
          next[field] = value
        }
      Drop(field~) => next.remove(field)
      Transform(field~, forward~, ..) =>
        if next.get(field) is Some(v) {
          next[field] = forward(v)
        }
    }
    cur = Json::object(next)
  }
  cur
}

///|
/// Whether every step in this chain has an exact inverse lens.
pub fn MigrationChain::is_invertible(self : MigrationChain) -> Bool {
  for step in self.steps {
    if step is (Drop(_) | Transform(backward=None, ..)) {
      return false
    }
  }
  true
}

///|
/// Construct the inverse [`MigrationChain`] when every step is invertible,
/// returning `None` if a non-invertible `Drop` or one-way `Transform` is present.
pub fn MigrationChain::reverse(self : MigrationChain) -> MigrationChain? {
  if !self.is_invertible() {
    return None
  }
  let inv : Array[MigrationStep] = []
  for i = self.steps.length() - 1; i >= 0; i = i - 1 {
    match self.steps[i] {
      Rename(from~, to~) => inv.push(Rename(from=to, to=from))
      AddDefault(field~, ..) => inv.push(Drop(field~))
      Transform(field~, forward~, backward=Some(back)) =>
        inv.push(Transform(field~, forward=back, backward=Some(forward)))
      _ => return None
    }
  }
  Some({ steps: inv, })
}
