// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Which SQL is being written. The three disagree about nearly every type
/// name, so the dialect is a parameter rather than a default anyone could
/// guess at.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) enum Dialect {
  Sqlite
  Postgres
  Mysql
}

///|
pub extend Dialect with Eq::{equal, not_equal}

///|
pub extend Dialect with Debug::{to_repr}

///|
/// A field that has no column, and why.
///
/// Reported rather than dropped: a table silently missing a field is a bug
/// that shows up as missing data much later.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) struct Skipped {
  field : String
  why : String
}

///|
pub extend Skipped with Eq::{equal, not_equal}

///|
pub extend Skipped with Debug::{to_repr}

///|
/// One column.
#derive(Eq, Compare, Hash, Debug, ToJson, FromJson)
pub(all) struct Column {
  name : String
  /// The type as this dialect spells it.
  kind : String
  /// Whether the column takes NULL. A field that is optional or nullable
  /// does; a required, non-nullable one does not.
  null : Bool
  /// A default, already written as SQL text, or absent.
  default : String?
  /// Whether no two rows may carry the same value, from `Check::unique`.
  unique : Bool
  /// The CHECK clause the bounds amount to, or empty when they amount to
  /// nothing.
  check : String
}

///|
pub extend Column with Eq::{equal, not_equal}

///|
pub extend Column with Debug::{to_repr}

///|
/// A model as columns, and the fields that could not become one.
///
/// Both halves are returned because a caller needs to decide what to do about
/// the second: store it as JSON, put it in another table, or refuse.
pub fn of(
  model : @moonmodel.Model,
  dialect~ : Dialect = Sqlite,
) -> (Array[Column], Array[Skipped]) {
  of_config(model, dialect~, naming=Identity)
}

///|
/// Project a model to SQL columns using `naming` casing for wire column names;
/// read-only computed fields are excluded from write/INSERT columns.
pub fn of_config(
  model : @moonmodel.Model,
  dialect~ : Dialect = Sqlite,
  naming~ : @moonmodel.NamingCase = Identity,
) -> (Array[Column], Array[Skipped]) {
  let columns = []
  let skipped = []
  for field in model.fields {
    let col_name = @moonmodel.output_name(field, naming~)
    match kind_of(field.kind, dialect) {
      Some(kind) =>
        columns.push({
          name: col_name,
          kind,
          null: !field.required || field.nullable,
          default: literal(field.default),
          unique: field.check.unique,
          check: clause(identifier(dialect, col_name), field.check),
        })
      None => skipped.push({ field: col_name, why: unstorable(field.kind), })
    }
  }
  (columns, skipped)
}

///|
/// `CREATE TABLE`, with the fields that have no column left out — the caller
/// reads the second half of `of` to learn which.
pub fn table(
  model : @moonmodel.Model,
  dialect~ : Dialect = Sqlite,
  name~ : String = "",
) -> String {
  table_with(model, dialect~, name~, naming=Identity)
}

///|
fn table_with(
  model : @moonmodel.Model,
  dialect~ : Dialect,
  name~ : String,
  naming~ : @moonmodel.NamingCase,
) -> String {
  let (columns, _skipped) = of_config(model, dialect~, naming~)
  let tbl = if name == "" { model.name } else { name }
  let out = StringBuilder()
  out.write_string("CREATE TABLE \{identifier(dialect, tbl)} (\n")
  for i = 0; i < columns.length(); i = i + 1 {
    let one = columns[i]
    out.write_string("  \{identifier(dialect, one.name)} \{one.kind}")
    if !one.null {
      out.write_string(" NOT NULL")
    }
    if one.unique {
      out.write_string(" UNIQUE")
    }
    if one.default is Some(value) {
      out.write_string(" DEFAULT \{value}")
    }
    if one.check != "" {
      out.write_string(" CHECK (\{one.check})")
    }
    if i + 1 < columns.length() {
      out.write_string(",")
    }
    out.write_string("\n")
  }
  out.write_string(")")
  out.to_string()
}

///|
/// Built-in [`@moonmodel.Projector`] emitting SQL `CREATE TABLE` DDL.
#derive(Eq, Debug)
pub(all) struct SqlProjector {
  /// Target SQL dialect (`Sqlite`, `Postgres`, or `Mysql`).
  dialect : Dialect
  /// Optional table name override (defaults to `model.name`).
  name : String
}

///|
pub extend SqlProjector with Eq::{equal, not_equal}

///|
pub extend SqlProjector with Debug::{to_repr}

///|
/// Construct a [`SqlProjector`] for the chosen SQL [`Dialect`].
pub fn SqlProjector::new(
  dialect~ : Dialect = Sqlite,
  name~ : String = "",
) -> SqlProjector {
  { dialect, name, }
}

///|
pub impl @moonmodel.Projector for SqlProjector with fn name(self) {
  match self.dialect {
    Sqlite => "sql-sqlite"
    Postgres => "sql-postgres"
    Mysql => "sql-mysql"
  }
}

///|
pub impl @moonmodel.Projector for SqlProjector with fn project(
  self,
  model,
  config,
) {
  let (_, skipped) = of_config(
    model,
    dialect=self.dialect,
    naming=config.naming,
  )
  let notes = skipped.map(s => @moonmodel.ProjectionNote::new(s.field, s.why))
  (
    table_with(
      model,
      dialect=self.dialect,
      name=self.name,
      naming=config.naming,
    ),
    notes,
  )
}

///|
fn identifier(dialect : Dialect, name : String) -> String {
  if plain(name) && !reserved.contains(name.to_lower()) {
    return name
  }
  match dialect {
    Mysql => "`" + name.replace(old="`", new="``") + "`"
    _ => "\"" + name.replace(old="\"", new="\"\"") + "\""
  }
}

///|
fn plain(name : String) -> Bool {
  let letters = name.to_array()
  if letters.length() == 0 {
    return false
  }
  for i, c in letters {
    let letter = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
    let digit = c >= '0' && c <= '9'
    let ok = if i == 0 {
      letter || c == '_'
    } else {
      letter || digit || c == '_'
    }
    if !ok {
      return false
    }
  }
  true
}

///|
fn kind_of(kind : @moonmodel.Type, dialect : Dialect) -> String? {
  match (kind, dialect) {
    (Bool, Sqlite) => Some("INTEGER")
    (Bool, Postgres) => Some("BOOLEAN")
    (Bool, Mysql) => Some("TINYINT(1)")
    (Int, Sqlite) | (Int, Postgres) | (Big, Sqlite) => Some("INTEGER")
    (Int, Mysql) => Some("INT")
    (Big, Postgres) | (Big, Mysql) => Some("BIGINT")
    (Real, Sqlite) => Some("REAL")
    (Real, Postgres) => Some("DOUBLE PRECISION")
    (Real, Mysql) => Some("DOUBLE")
    (Text, _) | (Stamp, Sqlite) => Some("TEXT")
    (Bytes, Sqlite) | (Bytes, Mysql) => Some("BLOB")
    (Bytes, Postgres) => Some("BYTEA")
    (Stamp, Postgres) => Some("TIMESTAMPTZ")
    (Stamp, Mysql) => Some("DATETIME")
    (List(inner), Postgres) => kind_of(inner, Postgres).map(t => t + "[]")
    (Wire(layout), _) => column_of(layout, dialect)
    _ => None
  }
}

///|
fn column_of(layout : @moonmodel.Layout, dialect : Dialect) -> String? {
  match layout.kind {
    Int | Big =>
      match layout.bits {
        None => kind_of(layout.kind, dialect)
        Some(bits) =>
          match dialect {
            Sqlite => Some("INTEGER")
            Postgres =>
              if layout.unsigned {
                if bits > 32 {
                  Some("NUMERIC(20)")
                } else if bits > 16 {
                  Some("BIGINT")
                } else {
                  Some("SMALLINT")
                }
              } else if bits > 32 {
                Some("BIGINT")
              } else if bits > 16 {
                Some("INTEGER")
              } else {
                Some("SMALLINT")
              }
            Mysql => {
              let base = if bits > 32 {
                "BIGINT"
              } else if bits > 16 {
                "INT"
              } else if bits > 8 {
                "SMALLINT"
              } else {
                "TINYINT"
              }
              Some(if layout.unsigned { base + " UNSIGNED" } else { base })
            }
          }
      }
    Real =>
      if layout.bits is Some(32) {
        match dialect {
          Sqlite | Postgres => Some("REAL")
          Mysql => Some("FLOAT")
        }
      } else {
        kind_of(Real, dialect)
      }
    other => kind_of(other, dialect)
  }
}

///|
fn unstorable(kind : @moonmodel.Type) -> String {
  match kind {
    List(_) =>
      "a list needs its own table, or an array type the dialect does not have"
    Dict(_) => "a mapping with open keys needs its own table"
    Ref(name) =>
      "a reference to \{name} is a foreign key, which needs that table's key"
    Nest(_) => "a nested model needs its own table"
    Wire(layout) => unstorable(layout.kind)
    Any => "anything at all has no column type"
    Raw(_) => "a schema written out by hand has no column type"
    _ => "no column type"
  }
}

///|
fn literal(value : Json?) -> String? {
  match value {
    None => None
    Some(Null) => Some("NULL")
    Some(True) => Some("TRUE")
    Some(False) => Some("FALSE")
    Some(Number(value, ..)) => Some(value.to_string())
    Some(String(text)) => Some("'" + text.replace(old="'", new="''") + "'")
    _ => None
  }
}

///|
fn clause(name : String, check : @moonmodel.Check) -> String {
  let parts = []
  bound(parts, name, ">=", check.least)
  bound(parts, name, "<=", check.most)
  bound(parts, name, ">", check.over)
  bound(parts, name, "<", check.under)
  if check.options.length() > 0 {
    let written = []
    for one in check.options {
      match literal(Some(one)) {
        Some(text) => written.push(text)
        None => {
          written.clear()
          break
        }
      }
    }
    if written.length() > 0 {
      parts.push(name + " IN (" + written.join(", ") + ")")
    }
  }
  if check.longest is Some(longest) {
    parts.push("length(\{name}) <= \{longest}")
  }
  if check.shortest is Some(shortest) {
    parts.push("length(\{name}) >= \{shortest}")
  }
  parts.join(" AND ")
}

///|
fn bound(
  parts : Array[String],
  name : String,
  op : String,
  value : Double?,
) -> Unit {
  if value is Some(v) {
    parts.push("\{name} \{op} \{v}")
  }
}
