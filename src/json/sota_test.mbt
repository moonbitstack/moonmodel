// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "MM13/MM14/MM17/MM18/MM20: json projector, union_schema, computed readOnly, secret writeOnly, naming" {
  let model = @moonmodel.Model::new("User", [
    @moonmodel.Field::new(
      "user_id",
      Big,
      check=@moonmodel.Check::new(unique=true),
    ),
    @moonmodel.Field::new("api_token", Text, sensitivity=Secret),
  ]).with_computed(@moonmodel.ComputedField::new("display_name", Text))
  let cfg = @moonmodel.ModelConfig::resolve(naming=Camel, extra=Forbid)
  let (text, notes) = @moonmodel.project_with(
    @json.JsonProjector::new(),
    model,
    config=cfg,
  )
  assert_eq(notes.length(), 1)
  assert_eq(notes[0].field, "user_id")
  assert_true(text.contains("\"userId\""))
  assert_true(text.contains("\"writeOnly\": true"))
  assert_true(text.contains("\"readOnly\": true"))
  assert_true(text.contains("\"displayName\""))
  assert_true(text.contains("\"additionalProperties\": false"))
  // Union schema with discriminator
  let spec = @moonmodel.UnionSpec::new(
    "Event",
    [
      @moonmodel.UnionVariant::new(
        "Created",
        @moonmodel.Model::new("Created", [@moonmodel.Field::new("id", Int)]),
      ),
    ],
    mode=Internal(tag="type"),
  )
  let us = @json.union_schema(spec)
  guard us is Object(map) else { fail("not object") }
  assert_true(map.get("oneOf") is Some(Array(_)))
  assert_true(map.get("discriminator") is Some(Object(_)))
}
