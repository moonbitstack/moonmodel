// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "MM21: formal laws hold on representative inputs" {
  assert_true(@laws.law_layout_offset_monotone(0, 8, 64))
  assert_true(@laws.law_field_count_positive(0))
  assert_true(@laws.law_row_bitmap_bytes_bound(0))
  assert_true(@laws.law_row_bitmap_bytes_bound(1))
  assert_true(@laws.law_row_bitmap_bytes_bound(64))
  assert_true(@laws.law_row_bitmap_bytes_bound(65))
  assert_true(@laws.law_row_slots_disjoint_aligned(4, 0, 1))
  assert_true(@laws.law_row_slots_disjoint_aligned(10, 2, 9))
  assert_true(@laws.law_strict_subset_lax(true, false, false, false))
  assert_true(@laws.law_strict_subset_lax(false, true, true, false))
  assert_true(@laws.law_full_compat_equiv(true, true))
  assert_true(@laws.law_full_compat_equiv(true, false))
  assert_true(@laws.law_compat_reflexive(true, false, false, 0, 100))
  assert_true(@laws.law_sensitivity_redaction_monotone(0, 3))
  assert_true(@laws.law_sensitivity_redaction_monotone(2, 3))
}
