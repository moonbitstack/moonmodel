// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "MM13/MM17/MM20: SdlProjector, union_sdl, and computed fields excluded from GraphQL input" {
  let model = @moonmodel.Model::new("User", [
    @moonmodel.Field::new("first_name", Text),
  ]).with_computed(@moonmodel.ComputedField::new("display_name", Text))
  let (out_type, _) = @sdl.of(model, input=false)
  assert_true(out_type.contains("display_name: String!"))
  let (in_type, _) = @sdl.of(model, input=true)
  assert_false(in_type.contains("display_name"))
  let (proj, notes) = @moonmodel.project_with(
    @sdl.SdlProjector::new(),
    model,
    config=@moonmodel.ModelConfig::resolve(naming=Camel),
  )
  assert_eq(notes.length(), 0)
  assert_true(proj.contains("firstName: String!"))
  assert_true(proj.contains("displayName: String!"))
  let spec = @moonmodel.UnionSpec::new("SearchResult", [
    @moonmodel.UnionVariant::new("User", model),
    @moonmodel.UnionVariant::new("Post", @moonmodel.Model::new("Post", [])),
  ])
  assert_eq(@sdl.union_sdl(spec), "union SearchResult = User | Post")
}
