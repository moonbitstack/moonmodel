// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "MM13/MM20: RowProjector and of_union emit leading tag slot and aligned layout" {
  let circle = @moonmodel.Model::new("Circle", [
    @moonmodel.Field::new("radius", Real),
  ])
  let rect = @moonmodel.Model::new("Rect", [
    @moonmodel.Field::new("w", Real),
    @moonmodel.Field::new("h", Real),
  ])
  let spec = @moonmodel.UnionSpec::new(
    "Shape",
    [
      @moonmodel.UnionVariant::new("Circle", circle),
      @moonmodel.UnionVariant::new("Rect", rect),
    ],
    mode=Internal(tag="kind"),
  )
  let (layout, skipped) = @row.of_union(spec)
  assert_eq(skipped.length(), 0)
  assert_eq(layout.bitmap_bytes, 8)
  assert_eq(layout.slots.length(), 3)
  assert_eq(layout.slots[0].name, "kind")
  assert_eq(layout.slots[0].kind, @row.SlotKind::Int32)
  assert_eq(layout.slots[0].nullable, false)
  assert_eq(layout.slots[1].name, "Circle")
  assert_eq(layout.slots[2].name, "Rect")
  let (text, notes) = @moonmodel.project_with(
    @row.RowProjector::new(),
    circle,
    config=@moonmodel.ModelConfig::resolve(),
  )
  assert_eq(notes.length(), 0)
  assert_true(text.contains("\"bitmap_bytes\""))
}
