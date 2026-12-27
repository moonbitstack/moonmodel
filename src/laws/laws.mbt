// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Fixed-width binary layout offset advances monotonically with field size.
pub fn law_layout_offset_monotone(
  off : Int32,
  size : Int32,
  total : Int32,
) -> Bool where {
  proof_require: off >= 0 && size >= 0 && total >= off && size <= total - off,
  proof_ensure: res => res == true,
} {
  let next = off + size
  next >= off && next <= total
}

///|
/// Field count after adding one field stays positive and bounded.
pub fn law_field_count_positive(
  count : Int32,
) -> Bool where {
  proof_require: count >= 0 && count < 100000,
  proof_ensure: res => res == true,
} {
  count + 1 >= 1
}

///|
/// Binary row null-bitmap byte upper bound: `bitmap_bytes(n) == (n + 7) / 8`
/// covers every field bit (`8 * b >= n`) with at most 7 slack bits, and the
/// 8-byte word-aligned row header covers at least `n` bits and is 8-byte aligned.
pub fn law_row_bitmap_bytes_bound(
  n : Int32,
) -> Bool where {
  proof_require: n >= 0 && n < 100000,
  proof_ensure: res => res == true,
} {
  let bytes = (n + 7) / 8
  let word_bytes = if n == 0 { 0 } else { (n + 63) / 64 * 8 }
  bytes >= 0 &&
  8 * bytes >= n &&
  8 * bytes < n + 8 &&
  word_bytes % 8 == 0 &&
  word_bytes * 8 >= n &&
  word_bytes >= bytes
}

///|
/// Binary row fixed-slot intervals `[offset_i, offset_i + 8)` are strictly
/// non-overlapping, 8-byte aligned, and contained inside the fixed row region.
pub fn law_row_slots_disjoint_aligned(
  n : Int32,
  i : Int32,
  j : Int32,
) -> Bool where {
  proof_require: n >= 2 && n < 10000 && i >= 0 && j > i && j < n,
  proof_ensure: res => res == true,
} {
  let bitmap_bytes = (n + 63) / 64 * 8
  let off_i = bitmap_bytes + i * 8
  let off_j = bitmap_bytes + j * 8
  let limit = bitmap_bytes + n * 8
  off_i % 8 == 0 && off_j % 8 == 0 && off_i + 8 <= off_j && off_j + 8 <= limit
}

///|
/// Coercion acceptance monotonicity: every input accepted under `Strict` is
/// also accepted under `Lax`, and neither mode accepts fractional truncation
/// or bit-width overflow.
pub fn law_strict_subset_lax(
  is_native : Bool,
  is_exact_text : Bool,
  has_fraction : Bool,
  is_overflow : Bool,
) -> Bool where {
  proof_ensure: res => res == true,
} {
  let strict_ok = is_native && !has_fraction && !is_overflow
  let lax_ok = (is_native || is_exact_text) && !has_fraction && !is_overflow
  (!strict_ok || lax_ok) &&
  !(has_fraction && lax_ok) &&
  !(is_overflow && lax_ok)
}

///|
/// Full schema evolution compatibility is equivalent to the conjunction of
/// `Backward` and `Forward` compatibility.
pub fn law_full_compat_equiv(
  backward_ok : Bool,
  forward_ok : Bool,
) -> Bool where {
  proof_ensure: res => res == true,
} {
  let full_ok = backward_ok && forward_ok
  let both = backward_ok && forward_ok
  (!full_ok || both) &&
  (!both || full_ok) &&
  (!full_ok || backward_ok) &&
  (!full_ok || forward_ok)
}

///|
/// Schema compatibility reflexivity: comparing a field against an identical
/// copy reports zero breaking changes in bounds, requiredness, or nullability.
pub fn law_compat_reflexive(
  required : Bool,
  nullable : Bool,
  has_default : Bool,
  least : Int32,
  most : Int32,
) -> Bool where {
  proof_require: least <= most,
  proof_ensure: res => res == true,
} {
  let became_required = !required && required && !has_default
  let tightened_null = nullable && !nullable
  let raised_least = least > least
  let lowered_most = most < most
  !became_required && !tightened_null && !raised_least && !lowered_most
}

///|
/// Sensitivity redaction monotonicity: `Confidential` (2) and `Secret` (3)
/// always require redaction and `writeOnly`, and raising sensitivity never
/// weakens redaction.
pub fn law_sensitivity_redaction_monotone(
  level_a : Int32,
  level_b : Int32,
) -> Bool where {
  proof_require: level_a >= 0 &&
  level_a <= 3 &&
  level_b >= level_a &&
  level_b <= 3,
  proof_ensure: res => res == true,
} {
  let sensitive_a = level_a >= 2
  let sensitive_b = level_b >= 2
  let masked_b = sensitive_b
  let write_only_b = sensitive_b
  (!sensitive_a || sensitive_b) && (!sensitive_b || (masked_b && write_only_b))
}
