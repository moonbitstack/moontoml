// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A path-tracking cursor over a `Value` tree for typed lookups and precise
/// error messages carrying the full dotted path (`a.b.c`).
#derive(Debug)
pub(all) struct Cursor {
  value : Value?
  path : Array[String]
}

///|
pub extend Cursor with Debug::{to_repr}

///|
/// Create a `Cursor` rooted at `self`.
pub fn Value::cursor(self : Value) -> Cursor {
  { value: Some(self), path: [], }
}

///|
/// Create a `Cursor` rooted at the document's value tree.
pub fn Doc::cursor(self : Doc) -> Cursor {
  self.root.cursor()
}

///|
/// Navigate into a child table field by `key`.
#alias("_[_]")
pub fn Cursor::at(self : Cursor, key : String) -> Cursor {
  let next_path = self.path.copy()
  next_path.push(key)
  let next_val = match self.value {
    Some(Table(fields)) => fields.get(key)
    _ => None
  }
  { value: next_val, path: next_path, }
}

///|
/// Navigate into an array element by zero-based `index`.
pub fn Cursor::at_index(self : Cursor, index : Int32) -> Cursor {
  let next_path = self.path.copy()
  next_path.push("[\{index}]")
  let next_val = match self.value {
    Some(Array(items)) =>
      if index >= 0 && index < items.length() {
        Some(items[index])
      } else {
        None
      }
    _ => None
  }
  { value: next_val, path: next_path, }
}

///|
/// Return the dotted path accumulated by this cursor.
pub fn Cursor::path_string(self : Cursor) -> String {
  join(self.path)
}

///|
/// Whether the cursor currently points to a present value.
pub fn Cursor::exists(self : Cursor) -> Bool {
  self.value is Some(_)
}

///|
/// Look up a direct child value by `key`.
pub fn Cursor::get(self : Cursor, key : String) -> Value? {
  self.at(key).value
}

///|
fn Cursor::child_path(self : Cursor, key : String) -> String {
  let p = self.path.copy()
  p.push(key)
  join(p)
}

///|
fn zero_at() -> At {
  { at: 0, line: 1, column: 1, }
}

///|
fn Cursor::require_val(self : Cursor, key : String) -> Value raise Refused {
  match self.get(key) {
    Some(v) => v
    None => raise Missing(zero_at(), self.child_path(key))
  }
}

///|
fn Cursor::bad_type(self : Cursor, key : String, expected : String) -> Refused {
  TypeError(zero_at(), "\{self.child_path(key)}: expected \{expected}")
}

///|
pub fn Cursor::req_str(self : Cursor, key : String) -> String raise Refused {
  match self.require_val(key) {
    String(s) => s
    _ => raise self.bad_type(key, "string")
  }
}

///|
pub fn Cursor::req_int(self : Cursor, key : String) -> Int64 raise Refused {
  match self.require_val(key) {
    Integer(n) => n
    _ => raise self.bad_type(key, "integer")
  }
}

///|
pub fn Cursor::req_float(self : Cursor, key : String) -> Double raise Refused {
  match self.require_val(key) {
    Float(r) => r.value
    Integer(n) => n.to_double()
    _ => raise self.bad_type(key, "float")
  }
}

///|
pub fn Cursor::req_bool(self : Cursor, key : String) -> Bool raise Refused {
  match self.require_val(key) {
    Boolean(b) => b
    _ => raise self.bad_type(key, "boolean")
  }
}

///|
pub fn Cursor::req_moment(
  self : Cursor,
  key : String,
) -> @moondate.Moment raise Refused {
  match self.require_val(key) {
    Datetime(m) => m
    _ => raise self.bad_type(key, "datetime")
  }
}

///|
pub fn Cursor::req_arr(
  self : Cursor,
  key : String,
) -> Array[Value] raise Refused {
  match self.require_val(key) {
    Array(items) => items
    _ => raise self.bad_type(key, "array")
  }
}

///|
pub fn Cursor::req_table(
  self : Cursor,
  key : String,
) -> Map[String, Value] raise Refused {
  match self.require_val(key) {
    Table(fields) => fields
    _ => raise self.bad_type(key, "table")
  }
}

///|
pub fn Cursor::get_str_or(
  self : Cursor,
  key : String,
  fallback : String,
) -> String {
  match self.get(key) {
    Some(String(s)) => s
    _ => fallback
  }
}

///|
pub fn Cursor::get_int_or(
  self : Cursor,
  key : String,
  fallback : Int64,
) -> Int64 {
  match self.get(key) {
    Some(Integer(n)) => n
    _ => fallback
  }
}

///|
pub fn Cursor::get_float_or(
  self : Cursor,
  key : String,
  fallback : Double,
) -> Double {
  match self.get(key) {
    Some(Float(r)) => r.value
    Some(Integer(n)) => n.to_double()
    _ => fallback
  }
}

///|
pub fn Cursor::get_bool_or(
  self : Cursor,
  key : String,
  fallback : Bool,
) -> Bool {
  match self.get(key) {
    Some(Boolean(b)) => b
    _ => fallback
  }
}

///|
pub fn Cursor::get_moment_or(
  self : Cursor,
  key : String,
  fallback : @moondate.Moment,
) -> @moondate.Moment {
  match self.get(key) {
    Some(Datetime(m)) => m
    _ => fallback
  }
}

///|
pub fn Cursor::get_arr_or(
  self : Cursor,
  key : String,
  fallback : Array[Value],
) -> Array[Value] {
  match self.get(key) {
    Some(Array(items)) => items
    _ => fallback
  }
}

///|
pub fn Cursor::get_table_or(
  self : Cursor,
  key : String,
  fallback : Map[String, Value],
) -> Map[String, Value] {
  match self.get(key) {
    Some(Table(fields)) => fields
    _ => fallback
  }
}

///|
/// Convert a `Json` value into a TOML `Value`.
pub impl @json.FromJson for Value with fn from_json(json, _path) {
  value_of_json(json)
}

///|
pub extend Value with @json.FromJson::{from_json}

///|
/// Decode a TOML document directly into any `@json.FromJson` target type.
pub fn[T : @json.FromJson] decode_as(
  src : StringView,
  flavor~ : Flavor = strict,
) -> T raise {
  let json = decode(src, flavor~).to_json()
  @json.from_json(json)
}

///|
/// Encode any `@json.ToJson` value as a TOML document string.
pub fn[T : @json.ToJson] encode_of(value : T, sort~ : Bool = false) -> String {
  encode(value_of_json(value.to_json()), sort~)
}
