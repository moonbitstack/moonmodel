// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Nested object, recursive reference, and SQLite engine probe conformance cases.

///|
/// Every instance the harness reads.
fn cases() -> Array[Case] {
  let out = []
  for
    group in [
      account_cases(),
      address_cases(),
      post_cases(),
      order_cases(),
      invoice_cases(),
      packet_cases(),
    ] {
    for one in group {
      out.push(one)
    }
  }
  out
}

///|
/// `Address`: pattern, mapping with open keys, and nested model.
fn address_cases() -> Array[Case] {
  let model = "Address"
  [
    Case::new(model, { "city": "Kyoto" }, true, "the one required field"),
    Case::new(model, { "city": "Kyoto", "zip": "12345" }, true, "five digits"),
    Case::new(
      model,
      { "city": "Kyoto", "zip": "1234" },
      false,
      "the zip is not five digits",
    ),
    Case::new(
      model,
      { "city": "Kyoto", "zip": "abcde" },
      false,
      "the zip is not digits",
    ),
    Case::new(
      model,
      { "city": "Kyoto", "labels": { "ward": "Sakyo" } },
      true,
      "a mapping whose values are text",
    ),
    Case::new(
      model,
      { "city": "Kyoto", "labels": { "ward": 7 } },
      false,
      "a mapping whose value is not text",
    ),
    Case::new(
      model,
      { "city": "Kyoto", "geo": { "lat": 35.0, "lon": 135.0 } },
      true,
      "the nested model as an object",
    ),
    Case::new(
      model,
      { "city": "Kyoto", "geo": { "lat": 91.0, "lon": 0.0 } },
      false,
      "a latitude past the pole",
    ),
    Case::new(
      model,
      { "city": "Kyoto", "geo": { "lat": 35.0 } },
      false,
      "the nested model needs both its fields",
    ),
    Case::new(model, { "city": 7 }, false, "the city is text"),
  ]
}

///|
/// `Post`: a model that points at itself, one level down.
fn post_cases() -> Array[Case] {
  let model = "Post"
  let good : Json = { "id": 1, "title": "hello" }
  [
    Case::new(model, good, true, "a post with no parent"),
    Case::new(
      model,
      replacing(good, "parent", { "id": 2, "title": "there" }),
      true,
      "a post whose parent is a post",
    ),
    Case::new(
      model,
      replacing(good, "parent", { "id": 2 }),
      false,
      "the parent is missing its title",
    ),
    Case::new(
      model,
      replacing(good, "parent", Json::null()),
      true,
      "no parent is null",
    ),
    Case::new(
      model,
      replacing(good, "title", Json::string("")),
      false,
      "an empty title",
    ),
  ]
}

///|
/// `Order`: a reference two models deep, and a bound on a real number.
fn order_cases() -> Array[Case] {
  let model = "Order"
  let buyer : Json = {
    "id": 2,
    "name": "grace",
    "role": "member",
    "home": { "city": "Kyoto" },
    "created": "2026-01-02T03:04:05Z",
  }
  let good : Json = {
    "id": 1,
    "buyer": buyer,
    "total": 9.5,
    "placed": "2026-01-02T03:04:05Z",
  }
  [
    Case::new(model, good, true, "an order and the account that placed it"),
    Case::new(
      model,
      replacing(good, "total", Json::number(0.0)),
      true,
      "a free order is still an order",
    ),
    Case::new(
      model,
      replacing(good, "total", Json::number(-1.0)),
      false,
      "a negative total",
    ),
    Case::new(
      model,
      { "id": 1, "total": 1, "placed": "2026-01-02T03:04:05Z" },
      false,
      "an order with no buyer",
    ),
    Case::new(
      model,
      replacing(good, "buyer", replacing(buyer, "role", Json::string("owner"))),
      false,
      "the account's own closed set still applies",
    ),
  ]
}

///|
/// A statement the engine must refuse or accept, and why.
struct Probe {
  model : String
  sql : String
  valid : Bool
  why : String
}

///|
fn Probe::new(
  model : String,
  sql : String,
  valid : Bool,
  why : String,
) -> Probe {
  { model, sql, valid, why, }
}

///|
/// Statements run against the tables the SQLite dialect declares.
fn probes() -> Array[Probe] {
  let at = "2026-01-02T03:04:05Z"
  let long = filler('a', 65)
  [
    Probe::new(
      "Account",
      "INSERT INTO Account (id, name, role, created) VALUES (1, 'ada', 'admin', '\{at}')",
      true,
      "the columns that are required",
    ),
    Probe::new(
      "Account",
      "INSERT INTO Account (id, name, role, created) VALUES (2, '\{long}', 'admin', '\{at}')",
      false,
      "the length bound is a CHECK",
    ),
    Probe::new(
      "Account",
      "INSERT INTO Account (id, name, role, created, age) VALUES (3, 'ada', 'admin', '\{at}', 151)",
      false,
      "the upper bound is a CHECK",
    ),
    Probe::new(
      "Account",
      "INSERT INTO Account (id, name, role, created, age) VALUES (4, 'ada', 'admin', '\{at}', 150)",
      true,
      "the bound is closed",
    ),
    Probe::new(
      "Account",
      "INSERT INTO Account (id, name, role, created) VALUES (5, 'ada', 'guest', '\{at}')",
      false,
      "the closed set is an IN list",
    ),
    Probe::new(
      "Account",
      "INSERT INTO Account (id, name, role, created, weight) VALUES (6, 'ada', 'admin', '\{at}', 0.5)",
      true,
      "inside the open bounds",
    ),
    Probe::new(
      "Account",
      "INSERT INTO Account (id, name, role, created, weight) VALUES (7, 'ada', 'admin', '\{at}', 0)",
      false,
      "an open bound excludes its own value",
    ),
    Probe::new(
      "Account",
      "INSERT INTO Account (id, name, role, created) VALUES (1, 'ada', 'admin', '\{at}')",
      false,
      "the id is UNIQUE",
    ),
    Probe::new(
      "Account",
      "INSERT INTO Account (id, name, role, created) VALUES (8, NULL, 'admin', '\{at}')",
      false,
      "a required field is NOT NULL",
    ),
    Probe::new(
      "Address", "INSERT INTO Address (city, zip) VALUES ('Kyoto', '12345')", true,
      "a table with no bound at all",
    ),
    Probe::new(
      "Address", "INSERT INTO Address (zip) VALUES ('12345')", false, "the city is NOT NULL",
    ),
    Probe::new(
      "Post", "INSERT INTO Post (id, title) VALUES (1, 'hello')", true, "a title of one character",
    ),
    Probe::new(
      "Post", "INSERT INTO Post (id, title) VALUES (2, '')", false, "an empty title",
    ),
    Probe::new(
      "Order",
      "INSERT INTO \"Order\" (id, total, placed) VALUES (1, 9.5, '\{at}')",
      true,
      "the table is quoted",
    ),
    Probe::new(
      "Order",
      "INSERT INTO \"Order\" (id, total, placed) VALUES (2, -1, '\{at}')",
      false,
      "the total is not negative",
    ),
    Probe::new(
      "Invoice", "INSERT INTO Invoice (number, \"order\", \"group\", total) VALUES ('A-1', 'PO-1', 'g', 1.5)",
      true, "quoted column names",
    ),
    Probe::new(
      "Invoice",
      "INSERT INTO Invoice (number, \"order\", \"group\") VALUES ('\{filler('A', 33)}', 'PO-1', 'g')",
      false,
      "the number is too long",
    ),
    Probe::new(
      "Packet", "INSERT INTO Packet (counter, ratio, payload) VALUES (1, 0.5, x'00')",
      true, "a counter, a ratio and a blob",
    ),
  ]
}
