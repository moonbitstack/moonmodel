// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Where `Ref` points when a schema is written as a fragment of a larger
/// document (`$defs` is 2020-12's; older drafts said `definitions`).
pub let defs : String = "#/$defs/"

///|
/// A model as a JSON Schema object.
///
/// `at` is the prefix a `Ref` is resolved against, so the same model can be
/// written into a bare document or into one component of an OpenAPI file by
/// changing one argument rather than by rewriting the schema.
///
/// `draft` writes the `$schema` line. Left out there is none, which is what a
/// fragment wants; a whole document should say which dialect it is.
pub fn of(
  model : @moonmodel.Model,
  at~ : String = defs,
  draft? : String,
  title~ : Bool = true,
) -> Json {
  of_config(model, config=@moonmodel.model_config, at~, draft?, title~)
}

///|
/// Project a model to a JSON Schema 2020-12 object honouring [`@moonmodel.ModelConfig`]
/// (`naming` casing and `extra=Forbid` -> `additionalProperties: false`).
pub fn of_config(
  model : @moonmodel.Model,
  config~ : @moonmodel.ModelConfig = @moonmodel.model_config,
  at~ : String = defs,
  draft? : String,
  title~ : Bool = true,
) -> Json {
  let out : Map[String, Json] = Map([])
  if draft is Some(d) {
    out["$schema"] = Json::string(d)
  }
  out["type"] = Json::string("object")
  if title && model.name != "" {
    out["title"] = Json::string(model.name)
  }
  if model.doc != "" {
    out["description"] = Json::string(model.doc)
  }
  let properties : Map[String, Json] = Map([])
  let required : Array[Json] = []
  for field in model.fields {
    let key = @moonmodel.output_name(field, naming=config.naming)
    properties[key] = property(field, at, config)
    if field.required {
      required.push(Json::string(key))
    }
  }
  for comp in model.computed {
    let key = @moonmodel.convert_case(comp.name, config.naming)
    match property(comp.to_field(), at, config) {
      Object(map) => {
        map["readOnly"] = Json::boolean(true)
        properties[key] = Json::object(map)
      }
      other => properties[key] = other
    }
  }
  out["properties"] = Json::object(properties)
  if required.length() > 0 {
    out["required"] = Json::array(required)
  }
  if config.extra is Forbid {
    out["additionalProperties"] = Json::boolean(false)
  }
  Json::object(out)
}

///|
/// A whole document: the model, and every model it mentions, under `$defs`.
///
/// `known` is where the referenced models are looked up. One that is missing
/// is left as a dangling `$ref` rather than refused — a schema that names a
/// type defined elsewhere is ordinary, and this package cannot know whether
/// the reader has it.
pub fn document(
  model : @moonmodel.Model,
  known~ : Array[@moonmodel.Model] = [],
  draft~ : String = "https://json-schema.org/draft/2020-12/schema",
) -> Json {
  let root = of(model, draft~)
  let wanted = reachable(model, known)
  if wanted.length() == 0 {
    return root
  }
  let defined : Map[String, Json] = Map([])
  for one in wanted {
    defined[one.name] = of(one)
  }
  match root {
    Object(fields) => {
      fields["$defs"] = Json::object(defined)
      Json::object(fields)
    }
    other => other
  }
}

///|
/// Project a discriminated [`@moonmodel.UnionSpec`] to JSON Schema 2020-12
/// (`oneOf` with `discriminator` for `Internal` and `Adjacent` tagging).
pub fn union_schema(
  spec : @moonmodel.UnionSpec,
  at~ : String = defs,
  draft? : String,
) -> Json {
  let out : Map[String, Json] = Map([])
  if draft is Some(d) {
    out["$schema"] = Json::string(d)
  }
  if spec.name != "" {
    out["title"] = Json::string(spec.name)
  }
  if spec.doc != "" {
    out["description"] = Json::string(spec.doc)
  }
  let branches : Array[Json] = []
  let mapping : Map[String, Json] = Map([])
  for v in spec.variants {
    let base = of(v.model, at~, title=false)
    let tag_const : Json = { "const": Json::string(v.tag_value) }
    mapping[v.tag_value] = Json::string(at + v.name)
    match spec.mode {
      Internal(tag~) =>
        match base {
          Object(fields) => {
            let props = match fields.get("properties") {
              Some(Object(m)) => m
              _ => Map([])
            }
            props[tag] = tag_const
            fields["properties"] = Json::object(props)
            let req = match fields.get("required") {
              Some(Array(a)) => a
              _ => []
            }
            if !req.contains(Json::string(tag)) {
              req.push(Json::string(tag))
            }
            fields["required"] = Json::array(req)
            branches.push(Json::object(fields))
          }
          other => branches.push(other)
        }
      Adjacent(tag~, content~) => {
        let props : Map[String, Json] = Map([(tag, tag_const), (content, base)])
        branches.push({
          "type": "object",
          "properties": Json::object(props),
          "required": [Json::string(tag), Json::string(content)],
        })
      }
      External => {
        let props : Map[String, Json] = Map([(v.tag_value, base)])
        branches.push({
          "type": "object",
          "properties": Json::object(props),
          "required": [Json::string(v.tag_value)],
          "additionalProperties": false,
        })
      }
      Untagged => branches.push(base)
    }
  }
  out["oneOf"] = Json::array(branches)
  if spec.mode is (Internal(tag~) | Adjacent(tag~, ..)) {
    out["discriminator"] = {
      "propertyName": Json::string(tag),
      "mapping": Json::object(mapping),
    }
  }
  Json::object(out)
}

///|
/// Built-in [`@moonmodel.Projector`] emitting JSON Schema 2020-12 text.
#derive(Eq, Debug)
pub(all) struct JsonProjector {
  /// Reference prefix used for `Ref` schemas.
  at : String
  /// Optional `$schema` draft URI.
  draft : String?
  /// Whether to include `"title"`.
  title : Bool
}

///|
pub extend JsonProjector with Eq::{equal, not_equal}

///|
pub extend JsonProjector with Debug::{to_repr}

///|
/// Construct a [`JsonProjector`] for JSON Schema 2020-12 projection.
pub fn JsonProjector::new(
  at~ : String = defs,
  draft? : String,
  title~ : Bool = true,
) -> JsonProjector {
  { at, draft, title, }
}

///|
pub impl @moonmodel.Projector for JsonProjector with fn name(_self) {
  "json-schema"
}

///|
pub impl @moonmodel.Projector for JsonProjector with fn project(
  self,
  model,
  config,
) {
  let notes : Array[@moonmodel.ProjectionNote] = []
  for field in model.fields {
    if field.check.unique {
      let why = "collection-level `unique` has no JSON Schema keyword"
      notes.push(@moonmodel.ProjectionNote::new(field.name, why))
    }
  }
  let doc = of_config(
    model,
    config~,
    at=self.at,
    draft?=self.draft,
    title=self.title,
  )
  (doc.stringify(indent=2), notes)
}

///|
fn reachable(
  model : @moonmodel.Model,
  known : Array[@moonmodel.Model],
) -> Array[@moonmodel.Model] {
  let out = []
  let seen = [model.name]
  let pending = model.mentions()
  while pending.length() > 0 {
    let name = pending.remove(0)
    if seen.contains(name) {
      if name == model.name && !out.contains(model) {
        out.push(model)
      }
      continue
    }
    seen.push(name)
    for one in known {
      if one.name == name {
        out.push(one)
        for next in one.mentions() {
          pending.push(next)
        }
        break
      }
    }
  }
  out
}

///|
fn property(
  field : @moonmodel.Field,
  at : String,
  config : @moonmodel.ModelConfig,
) -> Json {
  let out = shape(field.kind, at, config)
  match out {
    Object(fields) => {
      if field.doc != "" {
        fields["description"] = Json::string(field.doc)
      }
      if field.default is Some(value) {
        fields["default"] = value
      }
      if field.sensitivity.is_sensitive() {
        fields["writeOnly"] = Json::boolean(true)
      }
      bounds(field.check, fields)
      if !field.nullable {
        return Json::object(fields)
      }
      match fields.get("type") {
        Some(String(one)) => {
          fields["type"] = [Json::string(one), "null"]
          Json::object(fields)
        }
        Some(_) => Json::object(fields)
        None =>
          if fields.is_empty() {
            Json::object(fields)
          } else {
            let outer : Map[String, Json] = Map([])
            let inner : Map[String, Json] = Map([])
            for key, value in fields {
              if key == "description" || key == "default" || key == "writeOnly" {
                outer[key] = value
              } else {
                inner[key] = value
              }
            }
            outer["anyOf"] = [Json::object(inner), { "type": "null" }]
            Json::object(outer)
          }
      }
    }
    other => other
  }
}

///|
fn shape(
  kind : @moonmodel.Type,
  at : String,
  config : @moonmodel.ModelConfig,
) -> Json {
  match kind {
    Bool => { "type": "boolean" }
    Int => { "type": "integer", "format": "int32" }
    Big => { "type": "integer", "format": "int64" }
    Real => { "type": "number" }
    Text => { "type": "string" }
    Bytes => { "type": "string", "format": "byte" }
    Stamp => { "type": "string", "format": "date-time" }
    List(inner) => { "type": "array", "items": shape(inner, at, config) }
    Dict(inner) =>
      { "type": "object", "additionalProperties": shape(inner, at, config) }
    Ref(name) => { "$ref": Json::string(at + name) }
    Wire(layout) => {
      let out = shape(layout.kind, at, config)
      match (layout.format(), out) {
        (Some(format), Object(fields)) => {
          fields["format"] = Json::string(format)
          Json::object(fields)
        }
        _ => out
      }
    }
    Nest(model) => of_config(model, config~, at~)
    Any => {}
    Raw(written) => written
  }
}

///|
fn bounds(check : @moonmodel.Check, out : Map[String, Json]) -> Unit {
  if check.is_empty() {
    return
  }
  number(check.least, "minimum", out)
  number(check.most, "maximum", out)
  number(check.over, "exclusiveMinimum", out)
  number(check.under, "exclusiveMaximum", out)
  number(check.step, "multipleOf", out)
  let array = out.get("type") is Some(String("array"))
  count(check.shortest, if array { "minItems" } else { "minLength" }, out)
  count(check.longest, if array { "maxItems" } else { "maxLength" }, out)
  if check.pattern is Some(pattern) {
    out["pattern"] = Json::string(pattern)
  }
  if check.format is Some(format) && out.get("format") is None {
    out["format"] = Json::string(format)
  }
  if check.options.length() > 0 {
    out["enum"] = Json::array(check.options)
  }
  if check.distinct {
    out["uniqueItems"] = Json::boolean(true)
  }
}

///|
fn number(value : Double?, name : String, out : Map[String, Json]) -> Unit {
  if value is Some(v) {
    out[name] = Json::number(v)
  }
}

///|
fn count(value : Int32?, name : String, out : Map[String, Json]) -> Unit {
  if value is Some(v) {
    out[name] = Json::number(v.to_double())
  }
}
