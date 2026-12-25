// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "frame projection covers scalar, temporal, wire, nested, and skipped fields" {
  let addr = @moonmodel.Model::new("Address", [
    @moonmodel.Field::new("city", @moonmodel.Text),
    @moonmodel.Field::new("zip", @moonmodel.Int, required=false),
  ])
  let user = @moonmodel.Model::new("User", [
    @moonmodel.Field::new("active", @moonmodel.Bool),
    @moonmodel.Field::new("age", @moonmodel.Int),
    @moonmodel.Field::new("id", @moonmodel.Big),
    @moonmodel.Field::new("ratio", @moonmodel.Real),
    @moonmodel.Field::new(
      "ratio32",
      @moonmodel.Wire(@moonmodel.Layout::new(@moonmodel.Real, bits=32)),
    ),
    @moonmodel.Field::new(
      "wide",
      @moonmodel.Wire(@moonmodel.Layout::new(@moonmodel.Big, bits=64)),
    ),
    @moonmodel.Field::new("name", @moonmodel.Text),
    @moonmodel.Field::new(
      "birthday",
      @moonmodel.Text,
      check=@moonmodel.Check::new(format="date"),
    ),
    @moonmodel.Field::new(
      "elapsed",
      @moonmodel.Text,
      check=@moonmodel.Check::new(format="duration"),
    ),
    @moonmodel.Field::new("avatar", @moonmodel.Bytes, nullable=true),
    @moonmodel.Field::new("created", @moonmodel.Stamp),
    @moonmodel.Field::new("tags", @moonmodel.List(@moonmodel.Text)),
    @moonmodel.Field::new("home", @moonmodel.Ref("Address")),
    @moonmodel.Field::new("meta", @moonmodel.Dict(@moonmodel.Text)),
    @moonmodel.Field::new("extra", @moonmodel.Any),
    @moonmodel.Field::new("ghost", @moonmodel.Ref("Missing")),
  ])
  let (cols, skipped) = @frame.of(user, defs={ "Address": addr })
  assert_eq(cols.length(), 13)
  assert_eq(cols[0], @frame.Column::new("active", @frame.Dtype::Bool))
  assert_eq(cols[1], @frame.Column::new("age", @frame.Dtype::Int32))
  assert_eq(cols[2], @frame.Column::new("id", @frame.Dtype::Int64))
  assert_eq(cols[3], @frame.Column::new("ratio", @frame.Dtype::Float64))
  assert_eq(cols[4], @frame.Column::new("ratio32", @frame.Dtype::Float32))
  assert_eq(cols[5], @frame.Column::new("wide", @frame.Dtype::Int64))
  assert_eq(cols[6], @frame.Column::new("name", @frame.Dtype::Utf8))
  assert_eq(cols[7], @frame.Column::new("birthday", @frame.Dtype::Date))
  assert_eq(cols[8], @frame.Column::new("elapsed", @frame.Dtype::Duration))
  assert_eq(
    cols[9],
    @frame.Column::new("avatar", @frame.Dtype::Binary, nullable=true),
  )
  assert_eq(cols[10], @frame.Column::new("created", @frame.Dtype::Timestamp))
  assert_eq(
    cols[11],
    @frame.Column::new("tags", @frame.Dtype::List(@frame.Dtype::Utf8)),
  )
  assert_eq(
    cols[12],
    @frame.Column::new(
      "home",
      @frame.Dtype::Struct([
        @frame.Column::new("city", @frame.Dtype::Utf8),
        @frame.Column::new("zip", @frame.Dtype::Int32, nullable=true),
      ]),
    ),
  )
  assert_eq(skipped.length(), 3)
  assert_eq(skipped[0].field, "meta")
  assert_eq(skipped[1].field, "extra")
  assert_eq(skipped[2].field, "ghost")
}
