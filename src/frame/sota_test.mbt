// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "MM20: FrameProjector emits Arrow-style columnar schema with naming and notes" {
  let model = @moonmodel.Model::new("Event", [
    @moonmodel.Field::new("event_id", Big),
    @moonmodel.Field::date("event_date"),
    @moonmodel.Field::new("raw", Any),
  ])
  let (text, notes) = @moonmodel.project_with(
    @frame.FrameProjector::new(),
    model,
    config=@moonmodel.ModelConfig::resolve(naming=Camel),
  )
  assert_true(text.contains("\"eventId\""))
  assert_true(text.contains("\"eventDate\""))
  assert_eq(notes.length(), 1)
  assert_eq(notes[0].field, "raw")
}
