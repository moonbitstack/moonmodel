// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn bounds(
  args : @attr.Args?,
  kind : Family,
  shown : String,
  where_ : String,
) -> Array[String] raise {
  let out = []
  let numeric = kind is Integer || kind is Real
  let sized = kind is Textual || kind is Sequence
  for key in ["least", "most", "over", "under", "step"] {
    if text_of(args, key) is Some(text) {
      if !numeric {
        fail("\{where_}: `\{key}` bounds a number, and this is \{shown}")
      }
      out.push("\{key}=\{real(text, where_)}")
    }
  }
  for key in ["shortest", "longest"] {
    if text_of(args, key) is Some(text) {
      if !sized {
        fail("\{where_}: `\{key}` bounds text or a list, and this is \{shown}")
      }
      out.push("\{key}=\{whole(text, where_)}")
    }
  }
  for key in ["pattern", "format"] {
    if text_of(args, key) is Some(text) {
      if !(kind is Textual) {
        fail("\{where_}: `\{key}` is for text, and this is \{shown}")
      }
      out.push("\{key}=\{quoted(text)}")
    }
  }
  if flag_of(args, "distinct") is Some(true) {
    if !(kind is Sequence) {
      fail("\{where_}: `distinct` is for a list, and this is \{shown}")
    }
    out.push("distinct=true")
  }
  if flag_of(args, "unique") is Some(true) {
    out.push("unique=true")
  }
  out
}

///|
fn field_call(
  field : @gen.Field,
  known : Known,
  fallback : String,
  file : String,
) -> String? raise {
  let mut note : @attribute.Attribute? = None
  let mut raw_field : Map[String, String]? = None
  let mut skip : @attribute.Attribute? = None
  let mut secret : @attribute.Attribute? = None
  for attr in model_attrs(field.attrs, file) {
    match @attr.name_of(attr) {
      Some("model.field") if note is None && raw_field is None =>
        note = Some(attr)
      Some("model.skip") if skip is None => skip = Some(attr)
      Some("model.secret") if secret is None => secret = Some(attr)
      Some("model.validate") => ignore(parse_validator_attr(attr, file))
      Some("model.field" | "model.skip" | "model.secret" as name) =>
        fail("\{at(attr, file)}: `#\{name}` is written twice")
      Some(name) =>
        fail(
          "\{at(attr, file)}: `#\{name}` is not a moonmodel field annotation",
        )
      None =>
        if parse_raw_kv(attr.raw, "model.field") is Some(kv) {
          if note is Some(_) || raw_field is Some(_) {
            fail("\{at(attr, file)}: `#model.field` is written twice")
          }
          note = Some(attr)
          raw_field = Some(kv)
        } else if parse_raw_kv(attr.raw, "model.validate") is Some(_) {
          ignore(parse_validator_attr(attr, file))
        } else {
          fail("\{at(attr, file)}: unnamed")
        }
    }
  }
  if skip is Some(s) {
    ignore(skip_spec.bind(s))
    if note is Some(n) {
      fail("\{at(n, file)}: a skipped field takes no `#model.field`")
    }
    return None
  }
  let where_ = match note {
    Some(n) => at(n, file)
    None => fallback
  }
  let what = "\{where_}: field `\{field.name}`"
  let args = match (note, raw_field) {
    (Some(n), None) => Some(field_spec.bind(n))
    _ => None
  }
  let get_str = fn(k : String) -> String? {
    match raw_field {
      Some(kv) => kv.get(k)
      None => text_of(args, k)
    }
  }
  let get_bool = fn(k : String) -> Bool? {
    match raw_field {
      Some(kv) =>
        match kv.get(k) {
          Some("true") => Some(true)
          Some("false") => Some(false)
          _ => None
        }
      None => flag_of(args, k)
    }
  }
  let (base, optional) = match inner_option(field.ty) {
    Some(inner) => (inner, true)
    None => (field.ty, false)
  }
  if get_str("kind") is Some(_) && get_str("model") is Some(_) {
    fail("\{what}: give `kind` or `model`, not both")
  }
  let kind = match (get_str("kind"), get_str("model")) {
    (Some(name), _) =>
      match @moonmodel.Type::of_word(name) {
        Some(kind) => kind
        None =>
          fail(
            "\{what}: `kind=\{quoted(name)}` is not a type; a width is written as `uint16`, a byte order as a `-be` after it, a reference as `-ref`",
          )
      }
    (_, Some(name)) => @moonmodel.Ref(name)
    _ =>
      match kind_of(base, known) {
        Some(kind) => kind
        None =>
          fail(
            "\{what}: `\{field.ty}` has no type of its own; annotate it, or give `#model.field(kind=...)` or `model=`",
          )
      }
  }
  let parts = [quoted(get_str("name").unwrap_or(field.name)), code_of(kind)]
  let default = get_str("default")
  let required = get_bool("required").unwrap_or(!optional && default is None)
  if !required {
    parts.push("required=false")
  }
  if get_bool("nullable").unwrap_or(optional) {
    parts.push("nullable=true")
  }
  if get_str("doc") is Some(doc) {
    parts.push("doc=\{quoted(doc)}")
  }
  if default is Some(text) {
    parts.push("default=\{value(text, family(kind), where_)}")
  }
  let check = bounds(args, family(kind), field.ty, what)
  let options = args.map(a => a.strs("option")).unwrap_or([])
  let options = if options.is_empty() {
    known.enums.get(base.trim(chars=" ").to_owned()).unwrap_or([])
  } else {
    options
  }
  if !options.is_empty() {
    let values = options.map(v => value(v, family(kind), where_))
    check.push("options=[\{values.join(", ")}]")
  }
  if !check.is_empty() {
    parts.push("check=@moonmodel.Check::new(\{check.join(", ")})")
  }
  let read_aliases = match raw_field {
    Some(kv) =>
      match kv.get("alias") {
        Some(a) => [a]
        None =>
          match kv.get("read") {
            Some(r) => [r]
            None => []
          }
      }
    None => args.map(a => a.strs("read")).unwrap_or([])
  }
  if alias_expr(read_aliases, get_str("read_path"), get_str("send_as"))
    is Some(al) {
    parts.push("aliases=\{al}")
  }
  if secret is Some(sa) {
    let (level, mask) = secret_args(sa, file)
    parts.push("sensitivity=\{level}")
    if mask is Some(m) {
      parts.push("mask=\{m}")
    }
  }
  Some("@moonmodel.Field::new(\{parts.join(", ")})")
}

///|
fn wire_name(field : @gen.Field, file : String) -> String raise {
  for attr in model_attrs(field.attrs, file) {
    match @attr.name_of(attr) {
      Some("model.field") =>
        return field_spec.bind(attr).str("name").unwrap_or(field.name)
      None =>
        if parse_raw_kv(attr.raw, "model.field") is Some(kv) {
          return kv.get("name").unwrap_or(field.name)
        }
      _ => ()
    }
  }
  field.name
}

///|
fn describe(
  note : @attribute.Attribute,
  name : String,
  fields : Array[@gen.Field],
  computed_attrs : Array[@attribute.Attribute],
  public : Bool,
  known : Known,
  file : String,
) -> String raise {
  let where_ = at(note, file)
  let args = derive_spec.bind(note)
  let model_name = args.str("name").unwrap_or(name)
  let calls = []
  let names : Map[String, Unit] = Map([])
  for field in fields {
    if field_call(field, known, where_, file) is Some(call) {
      calls.push(call)
      let key = wire_name(field, file)
      if names.contains(key) {
        fail("\{where_}: `\{name}` declares field `\{key}` twice")
      }
      names.set(key, ())
    }
  }
  if calls.is_empty() {
    fail("\{where_}: `\{name}` declares no field")
  }
  let comp_calls : Array[String] = []
  for ca in computed_attrs {
    let cargs = computed_spec.bind(ca)
    let cname = cargs.str("name").unwrap_or("")
    let ckind_word = cargs.str("kind").unwrap_or("")
    let ckind = match @moonmodel.Type::of_word(ckind_word) {
      Some(k) => k
      None =>
        fail("\{at(ca, file)}: `#model.computed` unknown kind `\{ckind_word}`")
    }
    let cparts = [quoted(cname), code_of(ckind)]
    if cargs.str("doc") is Some(cdoc) {
      cparts.push("doc=\{quoted(cdoc)}")
    }
    comp_calls.push("@moonmodel.ComputedField::new(\{cparts.join(", ")})")
  }
  let doc_arg = match args.str("doc") {
    Some(doc) => "\n  doc=\{quoted(doc)},"
    None => ""
  }
  let comp_arg = if comp_calls.is_empty() {
    ""
  } else {
    "\n  computed=[\{comp_calls.join(", ")}],"
  }
  let vis = if public { "pub " } else { "" }
  let holder = snake(name) + "_description"
  (
    $|let \{holder} : @moonmodel.Model = @moonmodel.Model::new(
    $|  \{quoted(model_name)},
    $|  [\{calls.join(", ")}],\{doc_arg}\{comp_arg}
    $|)
    $|
    $|\{vis}fn \{name}::describe() -> @moonmodel.Model {
    $|  \{holder}
    $|}
  )
}

///|
fn describe_union(
  note : @attribute.Attribute,
  name : String,
  cases : Array[@gen.Case],
  public : Bool,
  known : Known,
  file : String,
) -> String raise {
  let args = union_spec.bind(note)
  let union_name = args.str("name").unwrap_or(name)
  let mode_expr = match args.str("mode").map(s => s.to_lower()) {
    Some("internal") =>
      "@moonmodel.TagMode::Internal(tag=\{quoted(args.str("tag").unwrap_or("type"))})"
    Some("adjacent") =>
      "@moonmodel.TagMode::Adjacent(tag=\{quoted(args.str("tag").unwrap_or("type"))}, content=\{quoted(args.str("content").unwrap_or("content"))})"
    Some("external") => "@moonmodel.TagMode::External"
    Some("untagged") => "@moonmodel.TagMode::Untagged"
    None =>
      match (args.str("tag"), args.str("content")) {
        (Some(t), Some(c)) =>
          "@moonmodel.TagMode::Adjacent(tag=\{quoted(t)}, content=\{quoted(c)})"
        (Some(t), None) => "@moonmodel.TagMode::Internal(tag=\{quoted(t)})"
        _ => "@moonmodel.TagMode::External"
      }
    Some(other) =>
      fail("\{at(note, file)}: unknown `#model.union` mode `\{other}`")
  }
  let variants : Array[String] = []
  for c in cases {
    let vfields : Array[String] = []
    match c.payload {
      Record(fields~) =>
        for f in fields {
          if field_call(f, known, at(note, file), file) is Some(call) {
            vfields.push(call)
          }
        }
      _ => ()
    }
    let vmodel = "@moonmodel.Model::new(\{quoted(c.name)}, [\{vfields.join(", ")}])"
    variants.push("@moonmodel.UnionVariant::new(\{quoted(c.name)}, \{vmodel})")
  }
  let doc_arg = match args.str("doc") {
    Some(d) => ", doc=\{quoted(d)}"
    None => ""
  }
  let vis = if public { "pub " } else { "" }
  let holder = snake(name) + "_union"
  (
    $|let \{holder} : @moonmodel.UnionSpec = @moonmodel.UnionSpec::new(
    $|  \{quoted(union_name)},
    $|  [\{variants.join(", ")}],
    $|  mode=\{mode_expr}\{doc_arg},
    $|)
    $|
    $|\{vis}fn \{name}::union_spec() -> @moonmodel.UnionSpec {
    $|  \{holder}
    $|}
  )
}
