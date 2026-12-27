// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Scalar, width, and SQL constraint conformance cases.

///|
/// One instance and the verdict the description calls for.
struct Case {
  model : String
  data : Json
  valid : Bool
  why : String
}

///|
fn Case::new(model : String, data : Json, valid : Bool, why : String) -> Case {
  { model, data, valid, why, }
}

///|
/// `base` with one key replaced or added.
fn replacing(base : Json, key : String, value : Json) -> Json {
  match base {
    Object(map) => {
      let out : Map[String, Json] = Map([])
      for name, one in map {
        out[name] = one
      }
      out[key] = value
      Json::object(out)
    }
    other => other
  }
}

///|
/// `n` copies of one character, for a bound stated as a count.
fn filler(c : Char, n : Int32) -> String {
  let out = StringBuilder()
  for _ in 0..<n {
    out.write_char(c)
  }
  out.to_string()
}

///|
/// `Account`: required fields, nullability, closed set, open bounds, list bounds.
fn account_cases() -> Array[Case] {
  let model = "Account"
  let good : Json = {
    "id": 1,
    "name": "ada",
    "role": "admin",
    "home": { "city": "Kyoto" },
    "created": "2026-01-02T03:04:05Z",
  }
  [
    Case::new(model, good, true, "an instance that meets every bound"),
    Case::new(
      model,
      {
        "name": "ada",
        "role": "admin",
        "home": { "city": "Kyoto" },
        "created": "2026-01-02T03:04:05Z",
      },
      false,
      "id is required",
    ),
    Case::new(
      model,
      replacing(good, "id", Json::number(1.5)),
      false,
      "id is an integer",
    ),
    Case::new(
      model,
      replacing(good, "name", Json::string(filler('a', 65))),
      false,
      "name is longer than 64",
    ),
    Case::new(
      model,
      replacing(good, "name", Json::string("")),
      false,
      "name is shorter than 1",
    ),
    Case::new(
      model,
      replacing(good, "name", Json::string(filler('a', 64))),
      true,
      "64 characters is the longest name",
    ),
    Case::new(
      model,
      replacing(good, "age", Json::number(150.0)),
      true,
      "150 is the most",
    ),
    Case::new(
      model,
      replacing(good, "age", Json::number(151.0)),
      false,
      "151 is past the most",
    ),
    Case::new(
      model,
      replacing(good, "age", Json::number(-1.0)),
      false,
      "a negative age is below the least",
    ),
    Case::new(
      model,
      replacing(good, "age", Json::null()),
      true,
      "age may be null",
    ),
    Case::new(
      model,
      replacing(good, "email", Json::null()),
      true,
      "email may be null",
    ),
    Case::new(
      model,
      replacing(good, "email", Json::string("ada@example.com")),
      true,
      "email may be present",
    ),
    Case::new(
      model,
      replacing(good, "role", Json::string("member")),
      true,
      "member is in the closed set",
    ),
    Case::new(
      model,
      replacing(good, "role", Json::string("guest")),
      false,
      "guest is not in the closed set",
    ),
    Case::new(
      model,
      replacing(good, "role", Json::number(1.0)),
      false,
      "the closed set is of strings",
    ),
    Case::new(
      model,
      replacing(good, "weight", Json::number(0.5)),
      true,
      "half a unit is inside both bounds",
    ),
    Case::new(
      model,
      replacing(good, "weight", Json::number(0.0)),
      false,
      "zero is not over zero",
    ),
    Case::new(
      model,
      replacing(good, "weight", Json::number(10.0)),
      false,
      "ten is not under ten",
    ),
    Case::new(
      model,
      replacing(
        good,
        "tags",
        Json::array([Json::string("a"), Json::string("b")]),
      ),
      true,
      "two distinct tags",
    ),
    Case::new(
      model,
      replacing(good, "tags", Json::array([])),
      false,
      "the list is shorter than 1",
    ),
    Case::new(
      model,
      replacing(
        good,
        "tags",
        Json::array(["a", "b", "c", "d", "e", "f"].map(Json::string)),
      ),
      false,
      "the list is longer than 5",
    ),
    Case::new(
      model,
      replacing(
        good,
        "tags",
        Json::array([Json::string("a"), Json::string("a")]),
      ),
      false,
      "the items do not differ",
    ),
    Case::new(
      model,
      replacing(
        good,
        "tags",
        Json::array([Json::string("a"), Json::number(1.0)]),
      ),
      false,
      "the items are text",
    ),
    Case::new(
      model,
      replacing(good, "home", Json::object(Map([]))),
      false,
      "city is required",
    ),
    Case::new(
      model,
      replacing(good, "home", Json::string("Kyoto")),
      false,
      "home is an object",
    ),
    Case::new(
      model,
      replacing(good, "active", Json::string("yes")),
      false,
      "active is a boolean",
    ),
    Case::new(
      model,
      replacing(good, "created", Json::number(1.0)),
      false,
      "created is a string",
    ),
    Case::new(
      model,
      replacing(good, "nickname", Json::string("ada")),
      true,
      "an unknown key is allowed",
    ),
  ]
}

///|
/// `Invoice`: field names that are reserved words in SQL.
fn invoice_cases() -> Array[Case] {
  let model = "Invoice"
  let good : Json = {
    "number": "A-1",
    "order": "PO-1",
    "group": "g",
    "total": 1.5,
  }
  [
    Case::new(model, good, true, "three text fields and a total"),
    Case::new(
      model,
      replacing(good, "number", Json::string(filler('A', 33))),
      false,
      "the number is longer than 32",
    ),
    Case::new(
      model,
      replacing(good, "number", Json::string(filler('A', 32))),
      true,
      "32 characters is the longest number",
    ),
    Case::new(
      model,
      { "number": "A-1", "order": "PO-1", "total": 1.5 },
      false,
      "the group is required",
    ),
    Case::new(
      model,
      replacing(good, "total", Json::string("1.5")),
      false,
      "the total is a number",
    ),
  ]
}

///|
/// `Packet`: wire widths and Raw/Any escape hatches.
fn packet_cases() -> Array[Case] {
  let model = "Packet"
  [
    Case::new(model, { "counter": 1 }, true, "the width is not a bound"),
    Case::new(
      model,
      { "counter": 70000 },
      true,
      "a number past 16 bits is still a number",
    ),
    Case::new(model, { "counter": "1" }, false, "the counter is a number"),
    Case::new(
      model,
      {
        "counter": 1,
        "ratio": 0.25,
        "payload": "AA==",
        "note": { "anything": [1, 2] },
        "flags": "AB",
      },
      true,
      "every field at once",
    ),
    Case::new(
      model,
      { "counter": 1, "flags": "ab" },
      false,
      "the hand-written pattern",
    ),
    Case::new(
      model,
      { "counter": 1, "payload": 5 },
      false,
      "bytes are a string",
    ),
    Case::new(
      model,
      { "counter": 1, "ratio": "0.25" },
      false,
      "the ratio is a number",
    ),
  ]
}
