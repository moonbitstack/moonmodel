// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "MM17/MM20: SqlProjector projects naming and excludes computed fields from table columns" {
  let model = @moonmodel.Model::new("User", [
    @moonmodel.Field::new("first_name", Text),
    @moonmodel.Field::new("meta", Dict(Text)),
  ]).with_computed(@moonmodel.ComputedField::new("full_name", Text))
  let (cols, skipped) = @sql.of(model, dialect=Postgres)
  assert_eq(cols.length(), 1)
  assert_eq(cols[0].name, "first_name")
  assert_eq(skipped.length(), 1)
  let (ddl, notes) = @moonmodel.project_with(
    @sql.SqlProjector::new(dialect=Postgres),
    model,
    config=@moonmodel.ModelConfig::resolve(naming=Snake),
  )
  assert_true(ddl.contains("first_name TEXT NOT NULL"))
  assert_false(ddl.contains("full_name"))
  assert_eq(notes.length(), 1)
}
