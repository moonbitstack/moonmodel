// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn flat(code : String) -> String {
  let out = StringBuilder()
  for c in code {
    if c != ' ' && c != '\n' {
      out.write_char(c)
    }
  }
  out.to_string().replace_all(old=",)", new=")").replace_all(old=",]", new="]")
}

///|
test "MM10: ModelGenerator implements @moonast/gen.Generator for union, computed, secret, alias, validate" {
  let src =
    #|#model.union(tag="kind", mode="internal", doc="geometric shape")
    #|pub enum Shape {
    #|  Circle(radius~ : Double)
    #|  Rect(w~ : Double, h~ : Double)
    #|}
    #|
    #|#model.derive(doc="user account")
    #|#model.computed(name="display_name", kind="text", doc="formatted label")
    #|#model.validate(fn="check_account_dates")
    #|pub struct Account {
    #|  #model.field(alias="legacy_id", send_as="accountId")
    #|  id : Int64
    #|  #model.secret(level="secret", mask="last4")
    #|  api_key : String
    #|}
  let raw = @gen.render(@codegen.ModelGenerator::new(), [("models.mbt", src)])
  let code = flat(raw)
  assert_true(
    code.contains(flat("pub fn Shape::union_spec() -> @moonmodel.UnionSpec")),
  )
  assert_true(code.contains(flat("@moonmodel.TagMode::Internal(tag=\"kind\")")))
  assert_true(
    code.contains(
      flat(
        "@moonmodel.ComputedField::new(\"display_name\", Text, doc=\"formatted label\")",
      ),
    ),
  )
  assert_true(
    code.contains(
      flat(
        "aliases=@moonmodel.AliasSpec::new(read_aliases=[\"legacy_id\"], send_as=\"accountId\")",
      ),
    ),
  )
  assert_true(
    code.contains(
      flat(
        "sensitivity=@moonmodel.Sensitivity::Secret, mask=@moonmodel.RedactionMask::LastFour",
      ),
    ),
  )
  assert_true(
    code.contains(
      flat(
        "pub fn Account::validate_hooks(instance : Json) -> Array[(String, String)]",
      ),
    ),
  )
  assert_true(code.contains(flat("check_account_dates(instance)")))
}

///|
test "MM10: render_sources supports adjacent and untagged unions" {
  let src =
    #|#model.union(tag="t", content="c")
    #|pub enum Msg {
    #|  Ping
    #|  Text(body~ : String)
    #|}
  let code = flat(@codegen.render_sources([("msg.mbt", src)]))
  assert_true(
    code.contains(
      flat("@moonmodel.TagMode::Adjacent(tag=\"t\", content=\"c\")"),
    ),
  )
  assert_true(
    code.contains(flat("pub fn Msg::union_spec() -> @moonmodel.UnionSpec")),
  )
}
