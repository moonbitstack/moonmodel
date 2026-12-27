// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "MM02: Model index lookup, iter, semantic scalars, and JSON roundtrip" {
  let model = @moonmodel.Model::new(
    "Invoice",
    [
      @moonmodel.Field::uuid("id", unique=true),
      @moonmodel.Field::decimal("amount", doc="exact monetary amount"),
      @moonmodel.Field::date("issued_on"),
      @moonmodel.Field::span("grace_period", required=false),
      @moonmodel.Field::new(
        "count",
        Wire(
          @moonmodel.Layout::new(
            Int,
            bits=16,
            unsigned=true,
            order=@moonmodel.Order::Big,
            reference=true,
          ),
        ),
      ),
      @moonmodel.Field::new(
        "api_key",
        Text,
        sensitivity=@moonmodel.Sensitivity::Secret,
        mask=@moonmodel.RedactionMask::LastFour,
        aliases=@moonmodel.AliasSpec::new(
          read_aliases=["apiKey"],
          send_as="apiKey",
        ),
      ),
    ],
    doc="billing record",
  ).with_computed(
    @moonmodel.ComputedField::new("display_label", Text, doc="formatted"),
  )
  // #alias("_[_]") index lookup
  assert_eq(model["id"].unwrap().check.format, Some("uuid"))
  assert_eq(model["amount"].unwrap().check.format, Some("decimal"))
  assert_eq(model["issued_on"].unwrap().check.format, Some("date"))
  assert_eq(model["grace_period"].unwrap().check.format, Some("duration"))
  assert_eq(model["missing"], None)
  // iter() preserves declaration order
  let names = model.iter().map(f => f.name).collect()
  assert_eq(names, [
    "id", "amount", "issued_on", "grace_period", "count", "api_key",
  ])
  // Computed fields are never in required()
  assert_false(model.required().contains("display_label"))
  // Full ToJson / FromJson self-serialization roundtrip
  let encoded = model.to_json()
  let decoded : @moonmodel.Model = @json.from_json(encoded)
  assert_eq(decoded, model)
}

///|
test "MM12: ModelConfig three-layer merge, provenance, and clash callbacks" {
  let base = @moonmodel.ModelConfig::resolve(
    naming=@moonmodel.NamingCase::Camel,
    extra=@moonmodel.ExtraFields::Forbid,
  )
  assert_eq(base.naming, @moonmodel.NamingCase::Camel)
  assert_eq(base.extra, @moonmodel.ExtraFields::Forbid)
  assert_eq(base.coerce, @moonmodel.CoerceMode::Strict)
  // Flat override beats ModelConfig with Warn callback firing on clash
  let warnings : Array[String] = []
  let (resolved, prov) = @moonmodel.ModelConfig::resolve_traced(
    config=base,
    naming=@moonmodel.NamingCase::Snake,
    coerce=@moonmodel.CoerceMode::Lax,
    clash=@moonknob.OnClash::Warn(msg => warnings.push(msg)),
  )
  assert_eq(resolved.naming, @moonmodel.NamingCase::Snake)
  assert_eq(resolved.extra, @moonmodel.ExtraFields::Forbid)
  assert_eq(resolved.coerce, @moonmodel.CoerceMode::Lax)
  assert_eq(warnings.length(), 1)
  assert_true(warnings[0].contains("naming"))
  assert_true(prov.get("naming") is Some(_))
  assert_eq(prov.clashes().length(), 2)
  // Mergeable::merge_into via Merge::combine
  let m = @moonknob.Merge::new(@moonknob.Wins::Extra)
  let other : @moonmodel.ModelConfig = {
    ..@moonmodel.model_config,
    extra: @moonmodel.ExtraFields::Ignore,
  }
  let combined = m.combine(base, other)
  assert_eq(combined.extra, @moonmodel.ExtraFields::Ignore)
}

///|
test "MM13: UnionSpec encodes and decodes all four serde TagModes" {
  let circle = @moonmodel.Model::new("Circle", [
    @moonmodel.Field::new("radius", Real),
  ])
  let rect = @moonmodel.Model::new("Rect", [
    @moonmodel.Field::new("w", Real),
    @moonmodel.Field::new("h", Real),
  ])
  let variants = [
    @moonmodel.UnionVariant::new("Circle", circle),
    @moonmodel.UnionVariant::new("Rect", rect),
  ]
  // Internal tagging: {"kind": "Circle", "radius": 5}
  let internal = @moonmodel.UnionSpec::new(
    "Shape",
    variants,
    mode=@moonmodel.TagMode::Internal(tag="kind"),
  )
  let enc_int = internal.encode_json("Circle", { "radius": 5 }).unwrap()
  assert_eq(enc_int, { "kind": "Circle", "radius": 5 })
  assert_eq(internal.decode_json(enc_int), Some(("Circle", { "radius": 5 })))
  // Adjacent tagging: {"t": "Rect", "c": {"w": 3, "h": 4}}
  let adjacent = @moonmodel.UnionSpec::new(
    "Shape",
    variants,
    mode=@moonmodel.TagMode::Adjacent(tag="t", content="c"),
  )
  let enc_adj = adjacent.encode_json("Rect", { "w": 3, "h": 4 }).unwrap()
  assert_eq(enc_adj, { "t": "Rect", "c": { "w": 3, "h": 4 } })
  assert_eq(adjacent.decode_json(enc_adj), Some(("Rect", { "w": 3, "h": 4 })))
  // External tagging: {"Circle": {"radius": 2}}
  let external = @moonmodel.UnionSpec::new(
    "Shape",
    variants,
    mode=@moonmodel.TagMode::External,
  )
  let enc_ext = external.encode_json("Circle", { "radius": 2 }).unwrap()
  assert_eq(enc_ext, { "Circle": { "radius": 2 } })
  assert_eq(external.decode_json(enc_ext), Some(("Circle", { "radius": 2 })))
  // Untagged: {"w": 1, "h": 2}
  let untagged = @moonmodel.UnionSpec::new(
    "Shape",
    variants,
    mode=@moonmodel.TagMode::Untagged,
  )
  let enc_un = untagged.encode_json("Rect", { "w": 1, "h": 2 }).unwrap()
  assert_eq(enc_un, { "w": 1, "h": 2 })
  assert_eq(untagged.decode_json(enc_un), Some(("Rect", { "w": 1, "h": 2 })))
}

///|
test "MM14: NamingCase conversion, AliasPath, AliasChoices, and asymmetric aliases" {
  assert_eq(@moonmodel.convert_case("user_first_name", Camel), "userFirstName")
  assert_eq(@moonmodel.convert_case("user_first_name", Pascal), "UserFirstName")
  assert_eq(
    @moonmodel.convert_case("user_first_name", Kebab),
    "user-first-name",
  )
  assert_eq(@moonmodel.convert_case("userFirstName", Snake), "user_first_name")
  assert_eq(@moonmodel.convert_case("HTTPServer", Snake), "http_server")
  assert_eq(@moonmodel.convert_case("user_id", Identity), "user_id")
  let path = @moonmodel.AliasPath::new(["meta", "tags", "0"])
  let nested : Json = { "meta": { "tags": ["primary", "secondary"] } }
  assert_eq(path.lookup(nested), Some(Json::string("primary")))
  let f = @moonmodel.Field::new(
    "primary_tag",
    Text,
    aliases=@moonmodel.AliasSpec::new(
      read_aliases=["tag0"],
      read_path=path,
      choices=@moonmodel.AliasChoices::from_names(["legacy_tag", "firstTag"]),
      send_as="primaryTag",
    ),
  )
  assert_eq(@moonmodel.output_name(f), "primaryTag")
  assert_eq(
    @moonmodel.resolve_read_value(nested, f),
    Some(Json::string("primary")),
  )
  assert_eq(
    @moonmodel.resolve_read_value({ "legacy_tag": "old" }, f),
    Some(Json::string("old")),
  )
  assert_eq(
    @moonmodel.resolve_read_value({ "tag0": "alt" }, f),
    Some(Json::string("alt")),
  )
}

///|
test "MM15: Strict vs Lax coercion refuses truncation, NaN, overflow, and forbidden extras" {
  let model = @moonmodel.Model::new("Metric", [
    @moonmodel.Field::new("count", Int),
    @moonmodel.Field::new(
      "small",
      Wire(@moonmodel.Layout::new(Int, bits=8, unsigned=true)),
      required=false,
    ),
    @moonmodel.Field::new("ratio", Real, required=false),
    @moonmodel.Field::new("enabled", Bool, required=false),
    @moonmodel.Field::new(
      "user_name",
      Text,
      required=false,
      aliases=@moonmodel.AliasSpec::new(
        read_aliases=["uname"],
        send_as="userName",
      ),
    ),
  ])
  // Strict rejects "42", Lax accepts "42" -> 42
  let mut strict_rejected = false
  ignore(@moonmodel.coerce_json(model, { "count": "42" }, mode=Strict)) catch {
    @moonmodel.Refused::TypeMismatch(..) => strict_rejected = true
    _ => ()
  }
  assert_true(strict_rejected)
  let lax_ok = @moonmodel.coerce_json(
    model,
    { "count": "42", "enabled": "true", "ratio": "2.5", "uname": "ada" },
    mode=Lax,
  )
  assert_eq(lax_ok, {
    "count": Json::number(42.0),
    "enabled": true,
    "ratio": Json::number(2.5),
    "user_name": "ada",
  })
  // Fractional string "3.14" -> Int rejected in BOTH Strict and Lax!
  for m in [@moonmodel.CoerceMode::Strict, @moonmodel.CoerceMode::Lax] {
    let mut refused = false
    ignore(@moonmodel.coerce_json(model, { "count": "3.14" }, mode=m)) catch {
      @moonmodel.Refused::PrecisionLoss(..)
      | @moonmodel.Refused::TypeMismatch(..) => refused = true
      _ => ()
    }
    assert_true(refused)
  }
  // NaN / Infinity string rejected in Lax
  for bad in ["NaN", "Infinity", "-Infinity"] {
    let mut refused = false
    ignore(
      @moonmodel.coerce_json(
        model,
        { "count": 1, "ratio": Json::string(bad) },
        mode=Lax,
      ),
    ) catch {
      @moonmodel.Refused::PrecisionLoss(..) => refused = true
      _ => ()
    }
    assert_true(refused)
  }
  // uint8 overflow rejected in BOTH modes
  let mut overflowed = false
  ignore(
    @moonmodel.coerce_json(model, { "count": 1, "small": "256" }, mode=Lax),
  ) catch {
    @moonmodel.Refused::Overflow(..) => overflowed = true
    _ => ()
  }
  assert_true(overflowed)
  // ExtraFields::Ignore strips unknown keys; ExtraFields::Forbid raises ForbiddenField
  let cfg_ignore = @moonmodel.ModelConfig::resolve(extra=Ignore)
  assert_eq(
    @moonmodel.coerce_json(
      model,
      { "count": 1, "junk": "x" },
      config=cfg_ignore,
    ),
    { "count": 1 },
  )
  let cfg_forbid = @moonmodel.ModelConfig::resolve(extra=Forbid)
  let mut forbidden = false
  ignore(
    @moonmodel.coerce_json(
      model,
      { "count": 1, "junk": "x" },
      config=cfg_forbid,
    ),
  ) catch {
    @moonmodel.Refused::ForbiddenField(field~, ..) =>
      forbidden = field == "junk"
    _ => ()
  }
  assert_true(forbidden)
}

///|
test "MM18: Sensitivity redaction leaves zero plaintext leakage" {
  let creds = @moonmodel.Model::new("Credentials", [
    @moonmodel.Field::new("user", Text),
    @moonmodel.Field::new("password", Text, sensitivity=Secret),
    @moonmodel.Field::new("card", Text, sensitivity=Confidential, mask=LastFour),
    @moonmodel.Field::new(
      "token",
      Text,
      sensitivity=Secret,
      mask=Custom("[REDACTED]"),
    ),
  ])
  assert_true(creds.has_secrets())
  let raw : Json = {
    "user": "ada",
    "password": "super-secret-password",
    "card": "4111-2222-3333-9876",
    "token": "tok_live_abc123",
  }
  let masked = @moonmodel.redact_json(creds, raw)
  let rendered = masked.stringify()
  assert_false(rendered.contains("super-secret-password"))
  assert_false(rendered.contains("4111-2222"))
  assert_false(rendered.contains("tok_live_abc123"))
  assert_eq(masked, {
    "user": "ada",
    "password": "***",
    "card": "***9876",
    "token": "[REDACTED]",
  })
  // Short strings never leak even under LastFour
  assert_eq(@moonmodel.redact_string("1234", mask=LastFour), "***")
}

///|
test "MM19: check_compat detects breaking changes and MigrationChain roundtrips v1->v2->v3" {
  let v1 = @moonmodel.Model::new("Order", [
    @moonmodel.Field::new("id", Int),
    @moonmodel.Field::new(
      "customer_name",
      Text,
      check=@moonmodel.Check::new(longest=64),
    ),
    @moonmodel.Field::new("note", Text, required=false, nullable=true),
  ])
  // Reflexivity across all modes
  assert_eq(@moonmodel.check_compat(v1, v1, mode=Backward), [])
  assert_eq(@moonmodel.check_compat(v1, v1, mode=Forward), [])
  assert_eq(@moonmodel.check_compat(v1, v1, mode=Full), [])
  // Safe additive optional field with default
  let v1_safe = @moonmodel.Model::new("Order", [
    @moonmodel.Field::new("id", Int),
    @moonmodel.Field::new(
      "customer_name",
      Text,
      check=@moonmodel.Check::new(longest=64),
    ),
    @moonmodel.Field::new("note", Text, required=false, nullable=true),
    @moonmodel.Field::new(
      "currency",
      Text,
      required=false,
      default=Json::string("USD"),
    ),
  ])
  assert_eq(@moonmodel.check_compat(v1, v1_safe, mode=Full), [])
  // Breaking: removed required field, narrowed longest, tightened nullable, added required field
  let v2_bad = @moonmodel.Model::new("Order", [
    @moonmodel.Field::new("id", Big),
    @moonmodel.Field::new("note", Text, required=false, nullable=false),
    @moonmodel.Field::new("region", Text),
  ])
  let back = @moonmodel.check_compat(v1, v2_bad, mode=Backward)
  assert_true(
    back
    .iter()
    .any(i => i.kind == RemovedRequiredField && i.field == "customer_name"),
  )
  assert_true(
    back.iter().any(i => i.kind == AddedRequiredField && i.field == "region"),
  )
  assert_true(
    back.iter().any(i => i.kind == TightenedNullability && i.field == "note"),
  )
  let fwd = @moonmodel.check_compat(v1, v2_bad, mode=Forward)
  assert_true(
    fwd.iter().any(i => i.kind == IncompatibleTypeChange && i.field == "id"),
  )
  let full = @moonmodel.check_compat(v1, v2_bad, mode=Full)
  assert_eq(full.is_empty(), back.is_empty() && fwd.is_empty())
  // Narrowing bound detected
  let v2_narrow = @moonmodel.Model::new("Order", [
    @moonmodel.Field::new("id", Int),
    @moonmodel.Field::new(
      "customer_name",
      Text,
      check=@moonmodel.Check::new(longest=32),
    ),
    @moonmodel.Field::new("note", Text, required=false, nullable=true),
  ])
  assert_true(
    @moonmodel.check_compat(v1, v2_narrow, mode=Backward)
    .iter()
    .any(i => i.kind == NarrowedBound),
  )
  // MigrationChain v1 -> v2 -> v3 and exact inverse
  let v1_to_v2 = @moonmodel.MigrationChain::new()
    .then(Rename(from="customer_name", to="buyer"))
    .then(AddDefault(field="currency", value=Json::string("USD")))
  let v2_to_v3 = @moonmodel.MigrationChain::new().then(
    Transform(
      field="amount_cents",
      forward=j => {
        match j {
          Number(n, ..) => Json::number(n * 100.0)
          other => other
        }
      },
      backward=Some(j => {
        match j {
          Number(n, ..) => Json::number(n / 100.0)
          other => other
        }
      }),
    ),
  )
  let chain = v1_to_v2.compose(v2_to_v3)
  assert_true(chain.is_invertible())
  let p1 : Json = { "customer_name": "ada", "amount_cents": 12.0 }
  let p3 = chain.apply(p1)
  assert_eq(p3, { "buyer": "ada", "currency": "USD", "amount_cents": 1200.0 })
  let rev = chain.reverse().unwrap()
  assert_eq(rev.apply(p3), p1)
  // Non-invertible Drop
  let lossy = @moonmodel.MigrationChain::new().then(Drop(field="temp"))
  assert_false(lossy.is_invertible())
  assert_eq(lossy.reverse() is None, true)
}

///|
priv struct ProtoProjector {}

///|
impl @moonmodel.Projector for ProtoProjector with fn name(_self) {
  "protobuf3"
}

///|
impl @moonmodel.Projector for ProtoProjector with fn project(
  _self,
  model,
  config,
) {
  let out = StringBuilder()
  let notes : Array[@moonmodel.ProjectionNote] = []
  out.write_string("message \{model.name} {\n")
  let mut idx = 1
  for f in model.fields {
    let fname = @moonmodel.output_name(f, naming=config.naming)
    let pty = match f.kind {
      Bool => Some("bool")
      Int => Some("int32")
      Big => Some("int64")
      Real => Some("double")
      Text => Some("string")
      Bytes => Some("bytes")
      _ => None
    }
    match pty {
      Some(t) => {
        out.write_string("  \{t} \{fname} = \{idx};\n")
        idx = idx + 1
      }
      None =>
        notes.push(
          @moonmodel.ProjectionNote::new(fname, "no direct proto3 scalar"),
        )
    }
  }
  out.write_string("}")
  (out.to_string(), notes)
}

///|
priv struct AccountWitness {}

///|
impl @moonmodel.Describe for AccountWitness with fn describe(_self) {
  @moonmodel.Model::new("Account", [
    @moonmodel.Field::new("user_id", Big),
    @moonmodel.Field::new("extra", Any),
  ])
}

///|
test "MM20: external custom Protobuf Projector and Describe work without modifying moonmodel" {
  let model = @moonmodel.describe_of(AccountWitness::{ })
  let cfg = @moonmodel.ModelConfig::resolve(naming=Snake)
  let (proto, notes) = @moonmodel.project_with(
    ProtoProjector::{ },
    model,
    config=cfg,
  )
  assert_true(proto.contains("message Account"))
  assert_true(proto.contains("int64 user_id = 1;"))
  assert_eq(notes.length(), 1)
  assert_eq(notes[0].field, "extra")
}
