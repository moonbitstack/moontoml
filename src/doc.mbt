// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A document that remembers how it was written.
///
/// The other entry points read a TOML document into a tree and forget the page it
/// came from. This one keeps the page: the source text, the items in the order
/// they were read, each with the bytes it occupied, and the tree they denote.
/// Change one value in place and write the result back, and the rest of the
/// document is byte for byte as it was — the comments, the blank lines, the order,
/// and the spelling of every value but the one that moved.
///
/// This is the reading for a file a person edits by hand — `moon.mod`, a service
/// config, a manifest — where the diff should be the one line that changed.
#derive(Debug)
pub(all) struct Doc {
  // The document as its bytes were read (updated when `upsert`/`remove` edits lines).
  mut src : String
  // The items, in the order the document holds them.
  mut items : Array[Item]
  // The tree the items point into.
  root : Value
}

///|
pub extend Doc with Debug::{to_repr}

///|
/// Read a document into a `Doc`, which keeps it as it was written.
///
/// `flavor` names the edition, the same as the other entry points. A document the
/// edition refuses is refused the same way `decode` refuses it.
pub fn Doc::decode(
  src : StringView,
  flavor~ : Flavor = strict,
) -> Doc raise Refused {
  check_text(src)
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
///
/// A path is the segments of a key as a person writes them: `["soil", "ph"]` is
/// the key under the table a `[soil]` header opens, and `["a", "b"]` is the key
/// written `a.b`.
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
/// Change the value a path names, in place.
///
/// The path must name a value already in the document; when it names nothing — a
/// missing key, or a table where a value should stand — the answer is nothing and
/// the document is left as it was. Otherwise the value is replaced, the answer is
/// whether it actually moved, and the line that held it is the only one written
/// fresh when the document is written back.
pub fn Doc::set(self : Doc, path : Array[String], value : Value) -> Bool? {
  let key = path_key(path)
  // The item whose key is the path.
  let mut index = -1
  for i = 0; i < self.items.length(); i = i + 1 {
    let item = self.items[i]
    guard item.kind is Pair else { continue }
    if path_key(item.path) == key {
      index = i
      break
    }
  }
  if index < 0 {
    return None
  }
  // The table that holds the key, in the tree the items point into.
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
  guard here is Table(fields) else { return None }
  let name = path[path.length() - 1]
  guard fields.get(name) is Some(held) else { return None }
  let moved = held != value
  fields[name] = value
  let item = self.items[index]
  self.items[index] = { ..item, changed: true, }
  Some(moved)
}

///|
/// Format a single `key = value` line using the module's canonical serializer.
fn format_pair_line(name : String, value : Value) -> String {
  let sb = StringBuilder()
  write_key(sb, name)
  sb.write_string(" = ")
  write_value(sb, value)
  sb.write_char('\n')
  sb.to_string()
}

///|
/// Compute the inclusive line span `[line_start, line_end)` around `[start, end)`
/// so deleting a pair removes its entire line cleanly.
fn line_span(src : String, start : Int32, end : Int32) -> (Int32, Int32) {
  let n = src.length()
  let mut ls = start
  while ls > 0 && src[ls - 1].to_int() != 0x0A {
    ls = ls - 1
  }
  let mut le = end
  while le < n && src[le].to_int() != 0x0A {
    le = le + 1
  }
  if le < n && src[le].to_int() == 0x0A {
    le = le + 1
  }
  (ls, le)
}

///|
/// Update an existing key in place (like `set`), or insert a new key under an
/// existing table header (or top level when `path.length() == 1`) while keeping
/// all surrounding comments, blank lines, and key ordering intact.
///
/// Returns `true` if the document changed, `false` if the target parent table
/// does not exist or the value was already equal.
pub fn Doc::upsert(self : Doc, path : Array[String], value : Value) -> Bool {
  if path.is_empty() {
    return false
  }
  match self.set(path, value) {
    Some(moved) => return moved
    None => ()
  }
  // Locate the parent table in `self.root`
  let parent_path : Array[String] = []
  for i = 0; i < path.length() - 1; i = i + 1 {
    parent_path.push(path[i])
  }
  let mut here = self.root
  for seg in parent_path {
    match here {
      Table(fields) =>
        match fields.get(seg) {
          Some(next) => here = next
          None => return false
        }
      _ => return false
    }
  }
  guard here is Table(fields) else { return false }
  let leaf = path[path.length() - 1]
  // Find insertion offset in rendered text: after the last item belonging to
  // `parent_path` (or before the first `[table]` header for root keys).
  let current_text = self.render()
  let mut insert_at = current_text.length()
  if parent_path.is_empty() {
    // Insert right after the last top-level pair, or before the first header
    let mut found_root_end = -1
    for item in self.items {
      if item.kind is Pair && item.path.length() == 1 {
        let (_, le) = line_span(current_text, item.start, item.end)
        found_root_end = le
      } else if item.kind is Header && found_root_end < 0 {
        let (ls, _) = line_span(current_text, item.start, item.end)
        found_root_end = ls
        break
      }
    }
    if found_root_end >= 0 {
      insert_at = found_root_end
    }
  } else {
    let pkey = path_key(parent_path)
    let mut in_section = false
    let mut section_end = -1
    for item in self.items {
      if item.kind is Header {
        if path_key(item.path) == pkey {
          in_section = true
          let (_, le) = line_span(current_text, item.start, item.end)
          section_end = le
        } else if in_section {
          break
        }
      } else if in_section {
        let (_, le) = line_span(current_text, item.start, item.end)
        section_end = le
      }
    }
    if section_end < 0 {
      return false
    }
    insert_at = section_end
  }
  let prefix = current_text[0:insert_at].to_owned()
  let suffix = current_text[insert_at:].to_owned()
  let needs_nl = prefix.length() > 0 &&
    prefix[prefix.length() - 1].to_int() != 0x0A
  let line = format_pair_line(leaf, value)
  let next_src = if needs_nl {
    prefix + "\n" + line + suffix
  } else {
    prefix + line + suffix
  }
  let reparsed = Doc::decode(next_src[:]) catch { _ => return false }
  fields[leaf] = value
  self.src = next_src
  self.items = reparsed.items
  true
}

///|
/// Remove an existing key-value line named by `path` in place while preserving
/// all surrounding comments, blank lines, and key ordering.
///
/// Returns `true` when the key existed and was deleted, `false` otherwise.
pub fn Doc::remove(self : Doc, path : Array[String]) -> Bool {
  if path.is_empty() {
    return false
  }
  let current_text = self.render()
  let current = Doc::decode(current_text[:]) catch { _ => return false }
  let key = path_key(path)
  let mut idx = -1
  for i = 0; i < current.items.length(); i = i + 1 {
    let item = current.items[i]
    if item.kind is Pair && path_key(item.path) == key {
      idx = i
      break
    }
  }
  if idx < 0 {
    return false
  }
  let mut here = self.root
  for i = 0; i < path.length() - 1; i = i + 1 {
    match here {
      Table(fields) =>
        match fields.get(path[i]) {
          Some(next) => here = next
          None => return false
        }
      _ => return false
    }
  }
  guard here is Table(fields) else { return false }
  let leaf = path[path.length() - 1]
  guard fields.contains(leaf) else { return false }
  let item = current.items[idx]
  let (ls, le) = line_span(current_text, item.start, item.end)
  let next_src = current_text[0:ls].to_owned() + current_text[le:].to_owned()
  let reparsed = Doc::decode(next_src[:]) catch { _ => return false }
  fields.remove(leaf)
  self.src = next_src
  self.items = reparsed.items
  true
}

///|
/// The document as it was read, with its changed values written back.
///
/// Nothing changed and the answer is the source byte for byte. A value that moved
/// is written where it occupied, the way this module writes one; the key, the
/// separator and anything after the value on the line are the original text, and
/// so is everything between the lines — the comments, the blank lines, the order.
pub fn Doc::render(self : Doc) -> String {
  let out = StringBuilder()
  let mut prev = 0
  for item in self.items {
    out.write_string(self.src[prev:item.start].to_owned())
    prev = item.end
    if item.kind is Pair && item.changed {
      out.write_string(self.src[item.start:item.vstart].to_owned())
      let value = StringBuilder()
      let held = item.value_of(self.root)
      write_value(value, held)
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
