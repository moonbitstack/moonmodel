// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Reusable `@moonast/gen.Generator` implementing all `#model.*` annotations
/// (`derive`, `field`, `skip`, `data`, `builder`, `mapper`, `union`, `computed`,
/// `secret`, `validate`).
pub struct ModelGenerator {}

///|
/// Construct a [`ModelGenerator`] ready to pass to `@moonast/gen.render` or
/// `@moonast/cli.run`.
pub fn ModelGenerator::new() -> ModelGenerator {
  ModelGenerator::{ }
}

///|
pub impl @gen.Generator for ModelGenerator with fn name(_self) {
  "moonmodel"
}

///|
pub impl @gen.Generator for ModelGenerator with fn generate(_self, decls) {
  let known = { structs: Map([]), enums: Map([]), }
  for decl in decls {
    match decl {
      Struct(name~, attrs~, file~, ..) =>
        if struct_notes(attrs, file).desc is Some(note) {
          let args = derive_spec.bind(note)
          known.structs[name] = args.str("name").unwrap_or(name)
        }
      Enum(name~, constructors~, attrs~, file~, ..) => {
        let (desc, _u) = enum_notes(attrs, file)
        if desc is Some(_) {
          known.enums[name] = constructors
        }
      }
      _ => ()
    }
  }
  let out = []
  for decl in decls {
    match decl {
      Struct(name~, fields~, attrs~, public~, file~, ..) => {
        let notes = struct_notes(attrs, file)
        if !notes.any() {
          for field in fields {
            if model_attrs(field.attrs, file) is [first, ..] {
              fail(
                "\{at(first, file)}: `\{name}` has no `#model.derive`, so its fields take no `#model.*`",
              )
            }
          }
          continue
        }
        if notes.desc is Some(note) {
          out.push(
            describe(note, name, fields, notes.computed, public, known, file),
          )
        }
        if notes.data is Some(_) {
          out.push(emit_data(name, fields, public))
        }
        if notes.builder is Some(_) {
          out.push(emit_builder(name, fields, public))
        }
        for mapper in notes.mappers {
          out.push(emit_mapper(mapper, name, fields, public, file))
        }
        if !notes.validators.is_empty() {
          out.push(emit_validators(name, notes.validators, public))
        }
      }
      Enum(name~, cases~, attrs~, public~, file~, ..) => {
        let (_desc, union_attr) = enum_notes(attrs, file)
        if union_attr is Some(ua) {
          out.push(describe_union(ua, name, cases, public, known, file))
        }
      }
      Func(attrs~, file~, ..) =>
        if model_attrs(attrs, file) is [first, ..] {
          fail("\{at(first, file)}: `#model.*` goes on a struct or an enum")
        }
      _ => ()
    }
  }
  @quote.items(out.join("\n\n")).render()
}

///|
/// Render generated MoonBit source directly from `(filename, source)` pairs
/// using [`ModelGenerator`].
pub fn render_sources(sources : Array[(String, String)]) -> String raise {
  @gen.render(ModelGenerator::new(), sources)
}

///|
fn inner_option(ty : String) -> String? {
  let ty = ty.trim(chars=" ")
  if ty.has_suffix("?") {
    Some(ty.exact_view(end=ty.length() - 1).trim(chars=" ").to_owned())
  } else {
    inside(ty.to_owned(), "Option[")
  }
}

///|
fn inside(ty : String, head : String) -> String? {
  if ty.has_prefix(head) && ty.has_suffix("]") {
    Some(
      ty
      .exact_view(start=head.length(), end=ty.length() - 1)
      .trim(chars=" ")
      .to_owned(),
    )
  } else {
    None
  }
}

///|
fn map_value(args : String) -> String? {
  guard args.find(",") is Some(comma) else { return None }
  guard args.exact_view(end=comma).trim(chars=" ") == "String" else {
    return None
  }
  Some(args.exact_view(start=comma + 1).trim(chars=" ").to_owned())
}

///|
fn kind_of(ty : String, known : Known) -> @moonmodel.Type? {
  let ty = ty.trim(chars=" ").to_owned()
  match ty {
    "Bool" => return Some(@moonmodel.Bool)
    "Int" | "Int32" | "Int16" | "UInt16" | "Byte" => return Some(@moonmodel.Int)
    "Int64" | "UInt" | "UInt32" | "UInt64" => return Some(@moonmodel.Big)
    "Double" | "Float" => return Some(@moonmodel.Real)
    "String"
    | "@moondate.Date"
    | "@moondate.Time"
    | "@moondate.Span"
    | "@moonuuid.Uuid" => return Some(@moonmodel.Text)
    "@moondate.Moment" | "@moondate.DateTime" | "@moondate.Instant" =>
      return Some(@moonmodel.Stamp)
    "@moonnum.Fixed"
    | "@moonnum.Fraction"
    | "@dec.Dec"
    | "@fp.F16"
    | "@fp.Bf16" => return Some(@moonmodel.Real)
    "Bytes" => return Some(@moonmodel.Bytes)
    "Json" => return Some(@moonmodel.Any)
    _ => ()
  }
  for head in ["Array[", "FixedArray[", "ArrayView["] {
    if inside(ty, head) is Some(item) {
      return kind_of(item, known).map(k => @moonmodel.List(k))
    }
  }
  if inside(ty, "Map[") is Some(args) {
    return map_value(args)
      .bind(v => kind_of(v, known))
      .map(k => @moonmodel.Dict(k))
  }
  if known.enums.contains(ty) {
    return Some(@moonmodel.Text)
  }
  if known.structs.get(ty) is Some(name) {
    return Some(@moonmodel.Ref(name))
  }
  if ty.has_prefix("@") {
    if ty.rev_find(".") is Some(at_dot) {
      let name = ty.exact_view(start=at_dot + 1).to_owned()
      return Some(@moonmodel.Ref(name))
    }
  }
  None
}

///|
priv enum Family {
  Flag
  Integer
  Real
  Textual
  Sequence
  Mapping
  Opaque
}

///|
fn family(kind : @moonmodel.Type) -> Family {
  match kind {
    Bool => Flag
    Int | Big => Integer
    Real => Real
    Wire(layout) => family(layout.kind)
    Text => Textual
    List(_) => Sequence
    Dict(_) => Mapping
    _ => Opaque
  }
}

///|
fn code_of(kind : @moonmodel.Type) -> String raise {
  match kind {
    Bool => "Bool"
    Int => "Int"
    Big => "Big"
    Real => "Real"
    Text => "Text"
    Bytes => "Bytes"
    Stamp => "Stamp"
    Any => "Any"
    List(inner) => "List(\{code_of(inner)})"
    Dict(inner) => "Dict(\{code_of(inner)})"
    Ref(name) => "Ref(\{quoted(name)})"
    Wire(layout) => {
      let parts = ["@moonmodel.Layout::new(\{code_of(layout.kind)}"]
      if layout.bits is Some(bits) {
        parts.push("bits=\{bits}")
      }
      if layout.unsigned {
        parts.push("unsigned=true")
      }
      if layout.order == @moonmodel.Order::Big {
        parts.push("order=@moonmodel.Order::Big")
      }
      if layout.reference {
        parts.push("reference=true")
      }
      "Wire(\{parts.join(", ")}))"
    }
    Nest(_) => fail("moonmodel: an annotation cannot state a nested model")
    Raw(_) => fail("moonmodel: an annotation cannot state a schema by hand")
  }
}

///|
fn real(text : String, where_ : String) -> String raise {
  let number = @string.parse_double(text) catch {
    _ => fail("\{where_}: `\{text}` is not a number")
  }
  let shown = number.to_string()
  if shown.contains(".") || shown.contains("e") {
    shown
  } else {
    shown + ".0"
  }
}

///|
fn whole(text : String, where_ : String) -> String raise {
  let number : Int32 = @string.parse_int(text) catch {
    _ => fail("\{where_}: `\{text}` is not a whole number")
  }
  number.to_string()
}

///|
fn value(text : String, kind : Family, where_ : String) -> String raise {
  match kind {
    Textual => quoted(text)
    Integer => whole(text, where_)
    Real => real(text, where_)
    Flag => {
      guard text is ("true" | "false") else {
        fail("\{where_}: `\{text}` is not true or false")
      }
      text
    }
    Sequence | Mapping | Opaque => {
      let parsed = @moonjson.loads(text, flavor=@moonjson.strict) catch {
        _ => fail("\{where_}: `\{text}` is not JSON")
      }
      literal(parsed)
    }
  }
}

///|
fn literal(json : Json) -> String {
  match json {
    Null => "null"
    True => "true"
    False => "false"
    Number(n, ..) => n.to_string()
    String(s) => quoted(s)
    Array(items) => "[\{items.map(literal).join(", ")}]"
    Object(map) if map.is_empty() => "Json::object(Map([]))"
    Object(map) => {
      let pairs = map.iter().map(p => "\{quoted(p.0)}: \{literal(p.1)}")
      "{ \{pairs.collect().join(", ")} }"
    }
  }
}

///|
fn snake(name : String) -> String {
  let out = StringBuilder()
  for i, c in name.to_array() {
    if c >= 'A' && c <= 'Z' {
      if i > 0 {
        out.write_char('_')
      }
      out.write_char((c.to_int() + 32).unsafe_to_char())
    } else {
      out.write_char(c)
    }
  }
  out.to_string()
}
