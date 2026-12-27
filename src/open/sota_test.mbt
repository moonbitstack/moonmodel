// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "MM13/MM17/MM18/MM20: OpenProjector, union_schema, writeOnly, readOnly, and naming" {
  let model = @moonmodel.Model::new("SecretUser", [
    @moonmodel.Field::new("first_name", Text),
    @moonmodel.Field::new("secret_key", Text, sensitivity=Secret),
  ]).with_computed(@moonmodel.ComputedField::new("full_name", Text))
  let cfg = @moonmodel.ModelConfig::resolve(naming=Camel)
  let (text, notes) = @moonmodel.project_with(
    @open.OpenProjector::new(dialect=OpenApi31),
    model,
    config=cfg,
  )
  assert_eq(notes.length(), 0)
  assert_true(text.contains("\"firstName\""))
  assert_true(text.contains("\"writeOnly\": true"))
  assert_true(text.contains("\"readOnly\": true"))
  assert_true(text.contains("\"fullName\""))
  let spec = @moonmodel.UnionSpec::new(
    "Pet",
    [
      @moonmodel.UnionVariant::new(
        "Cat",
        @moonmodel.Model::new("Cat", [@moonmodel.Field::new("meows", Bool)]),
      ),
    ],
    mode=Internal(tag="petType"),
  )
  guard @open.union_schema(spec, dialect=OpenApi31) is Object(u) else {
    fail("not object")
  }
  assert_true(u.get("oneOf") is Some(_))
  assert_true(u.get("discriminator") is Some(_))
}
