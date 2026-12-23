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
