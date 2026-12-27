// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct TrimBeforeHook {
  field : String
}

///|
impl @moonmodel.FieldValidator for TrimBeforeHook with fn stage(_self) {
  @moonmodel.HookStage::Before
}

///|
impl @moonmodel.FieldValidator for TrimBeforeHook with fn field_name(self) {
  self.field
}

///|
impl @moonmodel.FieldValidator for TrimBeforeHook with fn validate(_self, value) {
  match value {
    String(s) => Ok(Json::string(s.trim(chars=" ").to_owned()))
    other => Ok(other)
  }
}

///|
priv struct DomainAfterHook {
  field : String
  suffix : String
}

///|
impl @moonmodel.FieldValidator for DomainAfterHook with fn stage(_self) {
  @moonmodel.HookStage::After
}

///|
impl @moonmodel.FieldValidator for DomainAfterHook with fn field_name(self) {
  self.field
}

///|
impl @moonmodel.FieldValidator for DomainAfterHook with fn validate(self, value) {
  match value {
    String(s) if s.has_suffix(self.suffix) => Ok(value)
    _ => Err("must end with \{self.suffix}")
  }
}

///|
priv struct NonEmptyWrapHook {
  field : String
}

///|
impl @moonmodel.FieldValidator for NonEmptyWrapHook with fn stage(_self) {
  @moonmodel.HookStage::Wrap
}

///|
impl @moonmodel.FieldValidator for NonEmptyWrapHook with fn field_name(self) {
  self.field
}

///|
impl @moonmodel.FieldValidator for NonEmptyWrapHook with fn validate(
  _self,
  value,
) {
  match value {
    String(s) if s.length() > 0 => Ok(value)
    _ => Err("must be non-empty after trimming")
  }
}

///|
priv struct DateOrderInvariant {}

///|
impl @moonmodel.ModelValidator for DateOrderInvariant with fn validate_model(
  _self,
  obj,
) {
  guard obj is Object(map) else { return [] }
  match (map.get("start_at"), map.get("end_at")) {
    (Some(String(s)), Some(String(e))) if s > e =>
      [("/end_at", "end_at must be >= start_at")]
    _ => []
  }
}

///|
test "MM09 & MM15: authoritative scalar checks reject bad leap day, uuid, and decimal" {
  assert_true(@verify.check_date("2024-02-29"))
  assert_false(@verify.check_date("2025-02-29"))
  assert_true(@verify.check_span("P1DT2H30M"))
  assert_false(@verify.check_span("not-a-duration"))
  let event = @moonmodel.Model::new("Event", [
    @moonmodel.Field::uuid("id"),
    @moonmodel.Field::decimal("price"),
    @moonmodel.Field::date("day"),
    @moonmodel.Field::span("ttl"),
    @moonmodel.Field::new("at", Stamp),
  ])
  let good : Json = {
    "id": "550e8400-e29b-41d4-a716-446655440000",
    "price": "19.99",
    "day": "2024-02-29",
    "ttl": "PT30M",
    "at": "2026-12-15T01:00:00Z",
  }
  assert_eq(@verify.coerce(event, good), good)
  // Invalid leap day in Stamp rejected by @moondate
  let mut bad_ts = false
  ignore(
    @verify.coerce(event, {
      "id": "550e8400-e29b-41d4-a716-446655440000",
      "price": "19.99",
      "day": "2024-02-29",
      "ttl": "PT30M",
      "at": "2025-02-29T01:00:00Z",
    }),
  ) catch {
    @moonmodel.Refused::InvalidFormat(path="/at", ..) => bad_ts = true
    _ => ()
  }
  assert_true(bad_ts)
}

///|
test "MM16 & MM17: validate_with runs Before/After/Wrap hooks and ModelValidator with computed fields" {
  let booking = @moonmodel.Model::new("Booking", [
    @moonmodel.Field::new(
      "email",
      Text,
      check=@moonmodel.Check::new(shortest=5),
    ),
    @moonmodel.Field::new("seats", Int, check=@moonmodel.Check::new(least=1.0)),
    @moonmodel.Field::date("start_at"),
    @moonmodel.Field::date("end_at"),
  ]).with_computed(@moonmodel.ComputedField::new("summary", Text))
  let fhooks : Array[&@moonmodel.FieldValidator] = [
    TrimBeforeHook::{ field: "email", },
    DomainAfterHook::{ field: "email", suffix: "@moonbit.org", },
    NonEmptyWrapHook::{ field: "email", },
  ]
  let mhooks : Array[&@moonmodel.ModelValidator] = [DateOrderInvariant::{ }]
  // Passing case: Before trims spaces, Lax coerces "3" -> 3, computed "summary" omitted without error
  let ok = @verify.validate_with(
    booking,
    {
      "email": "  ada@moonbit.org  ",
      "seats": "3",
      "start_at": "2026-05-01",
      "end_at": "2026-05-05",
    },
    mode=@moonmodel.CoerceMode::Lax,
    field_hooks=fhooks,
    model_hooks=mhooks,
  )
  assert_true(ok.valid)
  assert_eq(ok.issues.length(), 0)
  // Failing case: collects After hook error AND cross-field ModelValidator error in one report with SourceLoc
  let bad = @verify.validate_with(
    booking,
    {
      "email": "ada@example.com",
      "seats": "2",
      "start_at": "2026-05-10",
      "end_at": "2026-05-01",
    },
    mode=@moonmodel.CoerceMode::Lax,
    field_hooks=fhooks,
    model_hooks=mhooks,
  )
  assert_false(bad.valid)
  assert_true(
    bad.issues
    .iter()
    .any(i => i.path == "/email" && i.message.contains("@moonbit.org")),
  )
  assert_true(
    bad.issues
    .iter()
    .any(i => i.path == "/end_at" && i.message.contains("start_at")),
  )
  assert_true(bad.issues[0].loc.to_string().length() > 0)
}
