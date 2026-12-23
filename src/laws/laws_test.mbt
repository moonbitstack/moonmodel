// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "model law invariants" {
  assert_true(@laws.law_layout_offset_monotone(0, 4, 16))
  assert_true(@laws.law_layout_offset_monotone(12, 4, 16))
  assert_true(@laws.law_field_count_positive(0))
  assert_true(@laws.law_field_count_positive(9))
}
