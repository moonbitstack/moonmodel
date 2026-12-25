// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "row layout computes bitmap width, offsets, wire widths, maps, and skipped fields" {
  let user = @moonmodel.Model::new("User", [
    @moonmodel.Field::new(
      "flag",
      @moonmodel.Wire(@moonmodel.Layout::new(@moonmodel.Int, bits=8)),
    ),
    @moonmodel.Field::new(
      "short",
      @moonmodel.Wire(@moonmodel.Layout::new(@moonmodel.Int, bits=16)),
    ),
    @moonmodel.Field::new("name", @moonmodel.Text),
    @moonmodel.Field::new("scores", @moonmodel.Dict(@moonmodel.Real)),
    @moonmodel.Field::new(
      "u16",
      @moonmodel.Wire(
        @moonmodel.Layout::new(@moonmodel.Int, bits=16, unsigned=true),
      ),
    ),
    @moonmodel.Field::new("raw", @moonmodel.Any),
  ])
  let (layout, skipped) = @row.of(user)
  assert_eq(layout.bitmap_bytes, 8)
  assert_eq(layout.fixed_bytes, 32)
  assert_eq(layout.slots.length(), 4)
  assert_eq(layout.slots[0].kind, @row.SlotKind::Int8)
  assert_eq(layout.slots[0].offset, 8)
  assert_eq(layout.slots[0].variable, false)
  assert_eq(layout.slots[1].kind, @row.SlotKind::Int16)
  assert_eq(layout.slots[1].offset, 16)
  assert_eq(layout.slots[2].kind, @row.SlotKind::String)
  assert_eq(layout.slots[2].offset, 24)
  assert_eq(layout.slots[2].variable, true)
  assert_eq(
    layout.slots[3].kind,
    @row.SlotKind::Map(@row.SlotKind::String, @row.SlotKind::Float64),
  )
  assert_eq(layout.slots[3].offset, 32)
  assert_eq(skipped.length(), 2)
  assert_eq(skipped[0].field, "u16")
  assert_eq(skipped[1].field, "raw")
}
