// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Which OpenAPI a document is written for.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) enum Dialect {
  /// Swagger 2.0, whose Schema Object is a draft-4 subset.
  Swagger20
  /// OpenAPI 3.0.3, still draft-4 shaped but with a `nullable` flag.
  OpenApi30
  /// OpenAPI 3.1.0, which is JSON Schema 2020-12 exactly.
  OpenApi31
}

///|
pub extend Dialect with Eq::{equal, not_equal}

///|
pub extend Dialect with Compare::{compare, lt, le, ge, gt}

///|
pub extend Dialect with Hash::{hash, hash_combine}

///|
pub extend Dialect with Debug::{to_repr}

///|
pub extend Dialect with ToJson::{to_json}

///|
pub extend Dialect with FromJson::{from_json}

///|
/// Where a named schema lives, which is the one thing 2.0 moved.
pub fn Dialect::at(self : Dialect) -> String {
  match self {
    Swagger20 => "#/definitions/"
    _ => "#/components/schemas/"
  }
}

///|
/// The key a document stores its named schemas under.
pub fn Dialect::holder(self : Dialect) -> String {
  match self {
    Swagger20 => "definitions"
    _ => "components"
  }
}

///|
/// A model as an OpenAPI Schema Object.
///
/// 3.1 is 2020-12, so it is `json`'s output with the reference prefix moved.
/// The two older dialects are that output walked once more, undoing the three
/// things they cannot say.
pub fn of(
  model : @moonmodel.Model,
  dialect~ : Dialect = OpenApi31,
  title~ : Bool = true,
) -> Json {
  of_config(model, config=@moonmodel.model_config, dialect~, title~)
}

///|
/// Project a model to an OpenAPI Schema Object honouring [`@moonmodel.ModelConfig`].
pub fn of_config(
  model : @moonmodel.Model,
  config~ : @moonmodel.ModelConfig = @moonmodel.model_config,
  dialect~ : Dialect = OpenApi31,
  title~ : Bool = true,
) -> Json {
  let schema = @json.of_config(model, config~, at=dialect.at(), title~)
  match dialect {
    OpenApi31 => schema
    _ => older(schema, model, dialect, config.naming)
  }
}

///|
/// Project a discriminated [`@moonmodel.UnionSpec`] to an OpenAPI Schema Object.
pub fn union_schema(
  spec : @moonmodel.UnionSpec,
  dialect~ : Dialect = OpenApi31,
) -> Json {
  @json.union_schema(spec, at=dialect.at())
}

///|
/// Everything the model reaches, under the key the dialect keeps them in.
///
/// The envelope differs: 2.0 puts them at the top level under `definitions`,
/// 3.x one level down under `components.schemas`.
pub fn schemas(
  models : ArrayView[@moonmodel.Model],
  dialect~ : Dialect = OpenApi31,
) -> Json {
  let named : Map[String, Json] = Map([])
  for model in models {
    // The key already names it, so no title is written here.
    named[model.name] = of(model, dialect~, title=false)
  }
  match dialect {
    Swagger20 => Json::object(Map([("definitions", Json::object(named))]))
    _ =>
      Json::object(
        Map([
          ("components", Json::object(Map([("schemas", Json::object(named))]))),
        ]),
      )
  }
}

///|
/// Built-in [`@moonmodel.Projector`] emitting OpenAPI Schema Objects.
#derive(Eq, Debug)
pub(all) struct OpenProjector {
  /// Target OpenAPI dialect (`Swagger20`, `OpenApi30`, or `OpenApi31`).
  dialect : Dialect
  /// Whether to include `"title"`.
  title : Bool
}

///|
pub extend OpenProjector with Eq::{equal, not_equal}

///|
pub extend OpenProjector with Debug::{to_repr}

///|
/// Construct an [`OpenProjector`] for the given OpenAPI [`Dialect`].
pub fn OpenProjector::new(
  dialect~ : Dialect = OpenApi31,
  title~ : Bool = true,
) -> OpenProjector {
  { dialect, title, }
}

///|
pub impl @moonmodel.Projector for OpenProjector with fn name(self) {
  match self.dialect {
    Swagger20 => "swagger-2.0"
    OpenApi30 => "openapi-3.0"
    OpenApi31 => "openapi-3.1"
  }
}

///|
pub impl @moonmodel.Projector for OpenProjector with fn project(
  self,
  model,
  config,
) {
  let notes : Array[@moonmodel.ProjectionNote] = []
  for field in model.fields {
    if field.check.unique {
      notes.push(
        @moonmodel.ProjectionNote::new(
          field.name,
          "collection-level `unique` has no OpenAPI keyword",
        ),
      )
    }
  }
  (
    of_config(model, config~, dialect=self.dialect, title=self.title).stringify(
      indent=2,
    ),
    notes,
  )
}

///|
fn older(
  schema : Json,
  model : @moonmodel.Model,
  dialect : Dialect,
  naming : @moonmodel.NamingCase,
) -> Json {
  guard schema is Object(fields) else { return schema }
  guard fields.get("properties") is Some(Object(properties)) else {
    return schema
  }
  for field in model.fields {
    let key = @moonmodel.output_name(field, naming~)
    guard properties.get(key) is Some(Object(one)) else { continue }
    exclusive(one)
    if field.nullable {
      match one.get("type") {
        Some(Array(both)) => if both.length() > 0 { one["type"] = both[0] }
        _ => ()
      }
      match one.get("anyOf") {
        Some(Array(parts)) => {
          let kept = []
          for part in parts {
            if !is_null(part) {
              kept.push(part)
            }
          }
          if kept.length() == 1 {
            one.remove("anyOf")
            one["allOf"] = Json::array(kept)
          }
        }
        _ => ()
      }
      match dialect {
        Swagger20 => one["x-nullable"] = Json::boolean(true)
        _ => one["nullable"] = Json::boolean(true)
      }
    }
    properties[key] = Json::object(one)
  }
  fields["properties"] = Json::object(properties)
  Json::object(fields)
}

///|
fn is_null(schema : Json) -> Bool {
  schema is Object(one) && one.get("type") is Some(String("null"))
}

///|
fn exclusive(one : Map[String, Json]) -> Unit {
  match one.get("exclusiveMinimum") {
    Some(Number(value, ..)) => {
      one.remove("exclusiveMinimum")
      one["minimum"] = Json::number(value)
      one["exclusiveMinimum"] = Json::boolean(true)
    }
    _ => ()
  }
  match one.get("exclusiveMaximum") {
    Some(Number(value, ..)) => {
      one.remove("exclusiveMaximum")
      one["maximum"] = Json::number(value)
      one["exclusiveMaximum"] = Json::boolean(true)
    }
    _ => ()
  }
}
