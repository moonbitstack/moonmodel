// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
let derive_spec : @attr.Spec = @attr.Spec::new("model.derive")
  .optional("name", Str)
  .optional("doc", Str)

///|
let data_spec : @attr.Spec = @attr.Spec::new("model.data")

///|
let builder_spec : @attr.Spec = @attr.Spec::new("model.builder")

///|
let mapper_spec : @attr.Spec = @attr.Spec::new("model.mapper").required(
  "to",
  Str,
)

///|
let union_spec : @attr.Spec = @attr.Spec::new("model.union")
  .optional("name", Str)
  .optional("doc", Str)
  .optional("mode", Str)
  .optional("tag", Str)
  .optional("content", Str)

///|
let computed_spec : @attr.Spec = @attr.Spec::new("model.computed")
  .required("name", Str)
  .required("kind", Str)
  .optional("doc", Str)

///|
let secret_spec : @attr.Spec = @attr.Spec::new("model.secret")
  .optional("level", Str)
  .optional("mask", Str)

///|
let validate_spec : @attr.Spec = @attr.Spec::new("model.validate")
  .optional("check", Str)
  .optional("handler", Str)
  .optional("stage", Str)
  .optional("field", Str)

///|
let field_spec : @attr.Spec = @attr.Spec::new("model.field")
  .optional("name", Str)
  .optional("kind", Str)
  .optional("model", Str)
  .optional("doc", Str)
  .optional("required", Bool)
  .optional("nullable", Bool)
  .optional("default", Str)
  .optional("least", Str)
  .optional("most", Str)
  .optional("over", Str)
  .optional("under", Str)
  .optional("step", Str)
  .optional("shortest", Str)
  .optional("longest", Str)
  .optional("pattern", Str)
  .optional("format", Str)
  .many("option", Str)
  .optional("distinct", Bool)
  .optional("unique", Bool)
  .many("read", Str)
  .optional("send_as", Str)
  .optional("read_path", Str)

///|
let skip_spec : @attr.Spec = @attr.Spec::new("model.skip")

///|
/// The annotated types discovered in a compilation unit.
priv struct Known {
  structs : Map[String, String]
  enums : Map[String, Array[String]]
}

///|
/// Parsed struct-level `#model.*` annotations.
priv struct StructNotes {
  desc : @attribute.Attribute?
  data : @attribute.Attribute?
  builder : @attribute.Attribute?
  mappers : Array[@attribute.Attribute]
  computed : Array[@attribute.Attribute]
  validators : Array[(String, String, String)]
}

///|
fn StructNotes::any(self : StructNotes) -> Bool {
  self.desc is Some(_) ||
  self.data is Some(_) ||
  self.builder is Some(_) ||
  !self.mappers.is_empty() ||
  !self.computed.is_empty() ||
  !self.validators.is_empty()
}

///|
fn at(attr : @attribute.Attribute, file : String) -> String {
  "\{file}:\{attr.loc.start.lnum}:\{attr.loc.start.column()}"
}

///|
fn parse_raw_kv(raw : String, prefix : String) -> Map[String, String]? {
  let trimmed = raw.trim(chars=" ").to_owned()
  let head = "#\{prefix}("
  if !trimmed.has_prefix(head) || !trimmed.has_suffix(")") {
    return None
  }
  let body = trimmed
    .exact_view(start=head.length(), end=trimmed.length() - 1)
    .to_owned()
  let out : Map[String, String] = Map([])
  for part in body.split(",") {
    let seg = part.trim(chars=" ").to_owned()
    if seg == "" {
      continue
    }
    guard seg.find("=") is Some(eq) else { return None }
    let key = seg.exact_view(end=eq).trim(chars=" ").to_owned()
    let mut val = seg.exact_view(start=eq + 1).trim(chars=" ").to_owned()
    if val.has_prefix("\"") && val.has_suffix("\"") && val.length() >= 2 {
      val = val.exact_view(start=1, end=val.length() - 1).to_owned()
    }
    out[key] = val
  }
  Some(out)
}

///|
/// Collect parsed `#model.*` attributes, refusing malformed ones while allowing
/// keyword-keyed `#model.validate(fn=...)` and `#model.field(alias=...)`.
fn model_attrs(
  attrs : @list.List[@attribute.Attribute],
  file : String,
) -> Array[@attribute.Attribute] raise {
  let out : Array[@attribute.Attribute] = []
  for attr in attrs {
    if @attr.name_of(attr) is None && attr.raw.has_prefix("#model.") {
      if parse_raw_kv(attr.raw, "model.validate") is Some(_) ||
        parse_raw_kv(attr.raw, "model.field") is Some(_) {
        out.push(attr)
        continue
      }
      fail("\{at(attr, file)}: `\{attr.raw}` does not parse as an annotation")
    }
    if @attr.name_of(attr) is Some(name) && name.has_prefix("model.") {
      out.push(attr)
    }
  }
  out
}

///|
fn parse_validator_attr(
  attr : @attribute.Attribute,
  file : String,
) -> (String, String, String) raise {
  match @attr.name_of(attr) {
    Some("model.validate") => {
      let args = validate_spec.bind(attr)
      let fn_name = match (args.str("check"), args.str("handler")) {
        (Some(f), _) => f
        (None, Some(f)) => f
        _ =>
          fail(
            "\{at(attr, file)}: `#model.validate` requires `fn=`, `check=`, or `handler=`",
          )
      }
      let stage = args.str("stage").unwrap_or("after")
      let field = args.str("field").unwrap_or("")
      (fn_name, stage, field)
    }
    _ =>
      match parse_raw_kv(attr.raw, "model.validate") {
        Some(kv) => {
          let fn_name = kv
            .get("fn")
            .unwrap_or(
              kv.get("check").unwrap_or(kv.get("handler").unwrap_or("")),
            )
          if fn_name == "" {
            fail(
              "\{at(attr, file)}: `#model.validate` requires `fn=`, `check=`, or `handler=`",
            )
          }
          (
            fn_name,
            kv.get("stage").unwrap_or("after"),
            kv.get("field").unwrap_or(""),
          )
        }
        None => fail("\{at(attr, file)}: invalid `#model.validate`")
      }
  }
}

///|
fn struct_notes(
  attrs : @list.List[@attribute.Attribute],
  file : String,
) -> StructNotes raise {
  let mut desc = None
  let mut data = None
  let mut builder = None
  let mappers = []
  let computed = []
  let validators = []
  for attr in model_attrs(attrs, file) {
    match @attr.name_of(attr) {
      Some("model.derive") =>
        if desc is None {
          desc = Some(attr)
        } else {
          fail("\{at(attr, file)}: `#model.derive` is written twice")
        }
      Some("model.data") =>
        if data is None {
          ignore(data_spec.bind(attr))
          data = Some(attr)
        } else {
          fail("\{at(attr, file)}: `#model.data` is written twice")
        }
      Some("model.builder") =>
        if builder is None {
          ignore(builder_spec.bind(attr))
          builder = Some(attr)
        } else {
          fail("\{at(attr, file)}: `#model.builder` is written twice")
        }
      Some("model.mapper") => mappers.push(attr)
      Some("model.computed") => computed.push(attr)
      Some("model.validate") =>
        validators.push(parse_validator_attr(attr, file))
      Some(name) =>
        fail("\{at(attr, file)}: `#\{name}` goes on a field, not a declaration")
      None =>
        if parse_raw_kv(attr.raw, "model.validate") is Some(_) {
          validators.push(parse_validator_attr(attr, file))
        } else {
          fail(
            "\{at(attr, file)}: `#model.field` goes on a field, not a declaration",
          )
        }
    }
  }
  { desc, data, builder, mappers, computed, validators, }
}

///|
fn enum_notes(
  attrs : @list.List[@attribute.Attribute],
  file : String,
) -> (@attribute.Attribute?, @attribute.Attribute?) raise {
  let mut desc = None
  let mut union_attr = None
  for attr in model_attrs(attrs, file) {
    match @attr.name_of(attr) {
      Some("model.derive") =>
        if desc is None {
          desc = Some(attr)
        } else {
          fail("\{at(attr, file)}: `#model.derive` is written twice")
        }
      Some("model.union") =>
        if union_attr is None {
          union_attr = Some(attr)
        } else {
          fail("\{at(attr, file)}: `#model.union` is written twice")
        }
      Some(name) =>
        fail("\{at(attr, file)}: `#\{name}` is not a moonmodel enum annotation")
      None =>
        fail("\{at(attr, file)}: `\{attr.raw}` does not parse as an annotation")
    }
  }
  (desc, union_attr)
}

///|
fn quoted(text : String) -> String {
  @quote.string(text).to_string()
}

///|
fn text_of(args : @attr.Args?, key : String) -> String? {
  args.bind(a => a.str(key))
}

///|
fn flag_of(args : @attr.Args?, key : String) -> Bool? {
  args.bind(a => a.bool(key))
}

///|
fn secret_args(
  attr : @attribute.Attribute,
  file : String,
) -> (String, String?) raise {
  let args = secret_spec.bind(attr)
  let level = match args.str("level").unwrap_or("secret").to_lower() {
    "public" => "@moonmodel.Sensitivity::Public"
    "internal" => "@moonmodel.Sensitivity::Internal"
    "confidential" => "@moonmodel.Sensitivity::Confidential"
    "secret" => "@moonmodel.Sensitivity::Secret"
    other => fail("\{at(attr, file)}: unknown sensitivity level `\{other}`")
  }
  let mask = match args.str("mask") {
    None => None
    Some(m) =>
      match m.to_lower() {
        "full" => Some("@moonmodel.RedactionMask::Full")
        "last4" | "last_four" => Some("@moonmodel.RedactionMask::LastFour")
        _ =>
          if m.has_prefix("custom:") {
            let label = m.exact_view(start=7).to_owned()
            Some("@moonmodel.RedactionMask::Custom(\{quoted(label)})")
          } else {
            Some("@moonmodel.RedactionMask::Custom(\{quoted(m)})")
          }
      }
  }
  (level, mask)
}

///|
fn alias_expr(
  read_aliases : Array[String],
  read_path : String?,
  send_as : String?,
) -> String? {
  if read_aliases.is_empty() && read_path is None && send_as is None {
    return None
  }
  let parts : Array[String] = []
  if !read_aliases.is_empty() {
    parts.push("read_aliases=[\{read_aliases.map(quoted).join(", ")}]")
  }
  if read_path is Some(rp) {
    let segs = rp.split(".").map(s => quoted(s.to_owned())).collect().join(", ")
    parts.push("read_path=@moonmodel.AliasPath::new([\{segs}])")
  }
  if send_as is Some(sa) {
    parts.push("send_as=\{quoted(sa)}")
  }
  Some("@moonmodel.AliasSpec::new(\{parts.join(", ")})")
}
