// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A document that remembers how it was written.
///
/// Change one value in place and write the result back, and the rest of the
/// document is byte for byte as it was — comments, blank lines, order, and the
/// spelling of every value except the one that moved.
#derive(Debug)
pub(all) struct Doc {
  mut src : String
  mut items : Array[Item]
  root : Value
}

///|
pub extend Doc with Debug::{to_repr}

///|
/// Read a document into a `Doc`, which keeps it as it was written.
pub fn Doc::decode(
  src : StringView,
  flavor~ : Flavor = strict,
) -> Doc raise Refused {
  check_text(src, flavor)
  let reader = Reader::new(src, flavor)
  reader.recording = true
  let root = reader.document()
  guard root is Table(_) else { abort("a document is a table") }
  { src: src.to_owned(), items: reader.rec_items, root, }
}

///|
/// The tree the document denotes — what `decode` answers for the same bytes.
pub fn Doc::value(self : Doc) -> Value {
  self.root
}

///|
/// The value a path names, or nothing when the path does not name a value.
pub fn Doc::get(self : Doc, path : Array[String]) -> Value? {
  let mut here = self.root
  for i = 0; i < path.length(); i = i + 1 {
    match here {
      Table(fields) =>
        match fields.get(path[i]) {
          Some(held) => here = held
          None => return None
        }
      _ => return None
    }
  }
  Some(here)
}

///|
/// Subscript alias for `Doc::get`.
#alias("_[_]")
pub fn Doc::at(self : Doc, path : Array[String]) -> Value? {
  self.get(path)
}

///|
/// Shift offsets of all items at or after `from_idx` by `delta`.
fn shift_items(items : Array[Item], from_idx : Int32, delta : Int32) -> Unit {
  if delta == 0 {
    return
  }
  for i = from_idx; i < items.length(); i = i + 1 {
    let it = items[i]
    it.start = it.start + delta
    it.end = it.end + delta
    if it.kind is Pair {
      it.vstart = it.vstart + delta
      it.vend = it.vend + delta
    }
  }
}

///|
/// Splice `replacement` over `[start, end)` in `self.src` and shift offsets of
/// items starting at `shift_from` by `replacement.length() - (end - start)`.
fn Doc::splice(
  self : Doc,
  start : Int32,
  end : Int32,
  replacement : String,
  shift_from : Int32,
) -> Unit {
  let delta = replacement.length() - (end - start)
  self.src = self.src[0:start].to_owned() +
    replacement +
    self.src[end:].to_owned()
  shift_items(self.items, shift_from, delta)
}

///|
/// Materialize any pending `changed` pair values into `self.src` with local
/// incremental offset shifting (no re-parse).
fn Doc::flatten(self : Doc) -> Unit {
  for i = 0; i < self.items.length(); i = i + 1 {
    let it = self.items[i]
    if it.kind is Pair && it.changed {
      let sb = StringBuilder()
      write_value(sb, it.value_of(self.root))
      let rendered = sb.to_string()
      let delta = rendered.length() - (it.vend - it.vstart)
      self.src = self.src[0:it.vstart].to_owned() +
        rendered +
        self.src[it.vend:].to_owned()
      it.vend = it.vend + delta
      it.end = it.end + delta
      it.changed = false
      shift_items(self.items, i + 1, delta)
    }
  }
}

///|
/// Find the item index for a `Pair` matching `path`, or `-1`.
fn Doc::find_pair(self : Doc, path : Array[String]) -> Int32 {
  let key = path_key(path)
  for i = 0; i < self.items.length(); i = i + 1 {
    let item = self.items[i]
    if item.kind is Pair && path_key(item.path) == key {
      return i
    }
  }
  -1
}

///|
/// Find the item index for a `Header` matching `path`, or `-1`.
fn Doc::find_header(self : Doc, path : Array[String]) -> Int32 {
  let key = path_key(path)
  for i = 0; i < self.items.length(); i = i + 1 {
    let item = self.items[i]
    if item.kind is Header && path_key(item.path) == key {
      return i
    }
  }
  -1
}

///|
/// Locate the parent `Table` map for `path` (all segments except the last).
fn Doc::parent_table(self : Doc, path : Array[String]) -> Map[String, Value]? {
  let mut here = self.root
  for i = 0; i < path.length() - 1; i = i + 1 {
    match here {
      Table(fields) =>
        match fields.get(path[i]) {
          Some(held) => here = held
          None => return None
        }
      _ => return None
    }
  }
  match here {
    Table(fields) => Some(fields)
    _ => None
  }
}

///|
/// Change the value a path names, in place.
pub fn Doc::set(self : Doc, path : Array[String], value : Value) -> Bool? {
  let index = self.find_pair(path)
  if index < 0 {
    return None
  }
  guard self.parent_table(path) is Some(fields) else { return None }
  let name = path[path.length() - 1]
  guard fields.get(name) is Some(held) else { return None }
  let moved = held != value
  fields[name] = value
  self.items[index].changed = true
  Some(moved)
}

///|
/// Format a single `key = value` pair and return `(line, vstart_rel, vend_rel, end_rel)`.
fn format_pair_parts(
  name : String,
  value : Value,
) -> (String, Int32, Int32, Int32) {
  let kb = StringBuilder()
  write_key(kb, name)
  kb.write_string(" = ")
  let head = kb.to_string()
  let vb = StringBuilder()
  write_value(vb, value)
  let val = vb.to_string()
  let line = head + val + "\n"
  (
    line,
    head.length(),
    head.length() + val.length(),
    head.length() + val.length(),
  )
}

///|
/// Compute the line span `[line_start, line_end)` around `[start, end)`.
fn line_span(src : String, start : Int32, end : Int32) -> (Int32, Int32) {
  let n = src.length()
  let mut ls = start
  while ls > 0 && src[ls - 1].to_int() != 0x0a {
    ls = ls - 1
  }
  let mut le = end
  while le < n && src[le].to_int() != 0x0a {
    le = le + 1
  }
  if le < n && src[le].to_int() == 0x0a {
    le = le + 1
  }
  (ls, le)
}

///|
/// Update an existing key in place (like `set`), or insert a new key under an
/// existing table header (or top level when `path.length() == 1`) using
/// incremental local offset shifting without re-parsing the document.
pub fn Doc::upsert(self : Doc, path : Array[String], value : Value) -> Bool {
  if path.is_empty() {
    return false
  }
  match self.set(path, value) {
    Some(moved) => return moved
    None => ()
  }
  guard self.parent_table(path) is Some(fields) else { return false }
  let leaf = path[path.length() - 1]
  self.flatten()
  let parent_path : Array[String] = []
  for i = 0; i < path.length() - 1; i = i + 1 {
    parent_path.push(path[i])
  }
  let mut insert_at = self.src.length()
  let mut insert_idx = self.items.length()
  if parent_path.is_empty() {
    let mut found_root = false
    for i = 0; i < self.items.length(); i = i + 1 {
      let item = self.items[i]
      if item.kind is Pair && item.path.length() == 1 {
        let (_, le) = line_span(self.src, item.start, item.end)
        insert_at = le
        insert_idx = i + 1
        found_root = true
      } else if item.kind is Header && !found_root {
        let (ls, _) = line_span(self.src, item.start, item.end)
        insert_at = ls
        insert_idx = i
        found_root = true
        break
      }
    }
  } else {
    let pkey = path_key(parent_path)
    let mut in_section = false
    let mut found = false
    for i = 0; i < self.items.length(); i = i + 1 {
      let item = self.items[i]
      if item.kind is Header {
        if path_key(item.path) == pkey {
          in_section = true
          found = true
          let (_, le) = line_span(self.src, item.start, item.end)
          insert_at = le
          insert_idx = i + 1
        } else if in_section {
          break
        }
      } else if in_section {
        let (_, le) = line_span(self.src, item.start, item.end)
        insert_at = le
        insert_idx = i + 1
      }
    }
    if !found {
      return false
    }
  }
  let needs_nl = insert_at > 0 && self.src[insert_at - 1].to_int() != 0x0a
  let (raw_line, vs_rel, ve_rel, end_rel) = format_pair_parts(leaf, value)
  let inserted = if needs_nl { "\n" + raw_line } else { raw_line }
  let pad = if needs_nl { 1 } else { 0 }
  let pair_item = Item::pair(
    path.copy(),
    insert_at + pad,
    insert_at + pad + vs_rel,
    insert_at + pad + ve_rel,
    insert_at + pad + end_rel,
  )
  self.splice(insert_at, insert_at, inserted, insert_idx)
  self.items.insert(insert_idx, pair_item)
  fields[leaf] = value
  true
}

///|
/// Remove an existing key-value line named by `path` in place using incremental
/// local offset shifting without re-parsing the document.
pub fn Doc::remove(self : Doc, path : Array[String]) -> Bool {
  if path.is_empty() {
    return false
  }
  let idx = self.find_pair(path)
  if idx < 0 {
    return false
  }
  guard self.parent_table(path) is Some(fields) else { return false }
  let leaf = path[path.length() - 1]
  guard fields.contains(leaf) else { return false }
  self.flatten()
  let item = self.items[idx]
  let (ls, le) = line_span(self.src, item.start, item.end)
  self.splice(ls, le, "", idx + 1)
  ignore(self.items.remove(idx))
  fields.remove(leaf)
  true
}

///|
/// The document as it was read, with its changed values written back.
pub fn Doc::render(self : Doc) -> String {
  let out = StringBuilder()
  let mut prev = 0
  for item in self.items {
    out.write_string(self.src[prev:item.start].to_owned())
    prev = item.end
    if item.kind is Pair && item.changed {
      out.write_string(self.src[item.start:item.vstart].to_owned())
      let value = StringBuilder()
      write_value(value, item.value_of(self.root))
      out.write_string(value.to_string())
      out.write_string(self.src[item.vend:item.end].to_owned())
    } else {
      out.write_string(self.src[item.start:prev].to_owned())
    }
  }
  out.write_string(self.src[prev:].to_owned())
  out.to_string()
}

///|
/// The value an item of a document holds, walking the tree to its path.
pub fn Item::value_of(self : Item, root : Value) -> Value {
  let mut here = root
  for name in self.path {
    match here {
      Table(fields) =>
        match fields.get(name) {
          Some(held) => here = held
          None => return Value::string("")
        }
      _ => return Value::string("")
    }
  }
  here
}
