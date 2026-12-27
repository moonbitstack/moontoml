// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Leading comment/whitespace prefix and trailing inline comment suffix for an
/// item in a `Doc`.
#derive(Eq, Debug)
pub(all) struct Decor {
  prefix : String
  suffix : String
}

///|
pub extend Decor with Debug::{to_repr}

///|
pub extend Decor with Eq::{not_equal, equal}

///|
/// Build a `Decor` with optional prefix and suffix text.
pub fn Decor::new(prefix~ : String = "", suffix~ : String = "") -> Decor {
  { prefix, suffix, }
}

///|
/// Find the item index for either a `Pair` or `Header` matching `path`.
fn Doc::find_item(self : Doc, path : Array[String]) -> Int32 {
  let p = self.find_pair(path)
  if p >= 0 {
    return p
  }
  self.find_header(path)
}

///|
/// Compute the start of the leading trivia block (comments/blank lines) right
/// before `items[idx]`.
fn Doc::prefix_start(self : Doc, idx : Int32) -> Int32 {
  let prev_end = if idx == 0 {
    0
  } else {
    let (_, le) = line_span(
      self.src,
      self.items[idx - 1].start,
      self.items[idx - 1].end,
    )
    le
  }
  prev_end
}

///|
/// Extract the leading comment/blank-line prefix and trailing inline comment
/// suffix for the item at `path`.
pub fn Doc::decor(self : Doc, path : Array[String]) -> Decor? {
  let idx = self.find_item(path)
  if idx < 0 {
    return None
  }
  self.flatten()
  let item = self.items[idx]
  let pstart = self.prefix_start(idx)
  let (ls, le) = line_span(self.src, item.start, item.end)
  let prefix = self.src[pstart:ls].to_owned()
  let suffix = match item.kind {
    Pair => {
      let raw = self.src[item.vend:item.end].to_owned()
      raw
    }
    Header => {
      let line_end = if le > 0 && self.src[le - 1].to_int() == 0x0a {
        le - 1
      } else {
        le
      }
      self.src[item.end:line_end].to_owned()
    }
  }
  Some({ prefix, suffix, })
}

///|
/// Update the leading prefix and trailing inline suffix of the item at `path`
/// in place using incremental local offset shifting.
pub fn Doc::set_decor(self : Doc, path : Array[String], decor : Decor) -> Bool {
  let idx = self.find_item(path)
  if idx < 0 {
    return false
  }
  self.flatten()
  let item = self.items[idx]
  let (ls, le) = line_span(self.src, item.start, item.end)
  let line_end = if le > 0 && self.src[le - 1].to_int() == 0x0a {
    le - 1
  } else {
    le
  }
  // Apply suffix first so prefix offset stays valid.
  match item.kind {
    Pair => {
      let delta = decor.suffix.length() - (item.end - item.vend)
      self.src = self.src[0:item.vend].to_owned() +
        decor.suffix +
        self.src[item.end:].to_owned()
      item.end = item.end + delta
      shift_items(self.items, idx + 1, delta)
    }
    Header => {
      let delta = decor.suffix.length() - (line_end - item.end)
      self.src = self.src[0:item.end].to_owned() +
        decor.suffix +
        self.src[line_end:].to_owned()
      shift_items(self.items, idx + 1, delta)
    }
  }
  let pstart = self.prefix_start(idx)
  let prefix = if decor.prefix.length() > 0 &&
    decor.prefix[decor.prefix.length() - 1].to_int() != 0x0a {
    decor.prefix + "\n"
  } else {
    decor.prefix
  }
  let delta = prefix.length() - (ls - pstart)
  self.src = self.src[0:pstart].to_owned() + prefix + self.src[ls:].to_owned()
  shift_items(self.items, idx, delta)
  true
}

///|
/// Ensure a `[a.b]` table header exists in the document.
///
/// If the table header already exists, returns `false`. If the path exists in
/// `self.root` as a non-table value, returns `false`. Otherwise creates any
/// missing intermediate tables in `self.root`, appends `[a.b]\n` to the end of
/// the document, records its `Header` item, and returns `true`.
pub fn Doc::ensure_table(self : Doc, path : Array[String]) -> Bool {
  if path.is_empty() {
    return false
  }
  if self.find_header(path) >= 0 {
    return false
  }
  // Ensure path exists as a Table in self.root
  let mut here = self.root
  for seg in path {
    match here {
      Table(fields) =>
        match fields.get(seg) {
          Some(Table(_) as next) => here = next
          Some(_) => return false
          None => {
            let fresh : Map[String, Value] = Map([])
            let next = Value::Table(fresh)
            fields[seg] = next
            here = next
          }
        }
      _ => return false
    }
  }
  self.flatten()
  let sb = StringBuilder()
  sb.write_char('[')
  write_path(sb, path)
  sb.write_char(']')
  let hdr = sb.to_string()
  let n = self.src.length()
  let pad = if n == 0 {
    ""
  } else if self.src[n - 1].to_int() != 0x0a {
    "\n\n"
  } else if n >= 2 && self.src[n - 2].to_int() == 0x0a {
    ""
  } else {
    "\n"
  }
  let inserted = pad + hdr + "\n"
  let start = n + pad.length()
  let end = start + hdr.length()
  self.src = self.src + inserted
  self.items.push(Item::header(path.copy(), start, end))
  true
}

///|
/// Append a `[[path]]` array-of-tables section containing `table`'s entries to
/// the document while preserving all existing text and comments.
pub fn Doc::push_table_array(
  self : Doc,
  path : Array[String],
  table : Map[String, Value],
) -> Bool {
  if path.is_empty() {
    return false
  }
  // Walk to parent table
  let mut here = self.root
  for i = 0; i < path.length() - 1; i = i + 1 {
    match here {
      Table(fields) =>
        match fields.get(path[i]) {
          Some(Table(_) as next) => here = next
          Some(_) => return false
          None => {
            let fresh : Map[String, Value] = Map([])
            let next = Value::Table(fresh)
            fields[path[i]] = next
            here = next
          }
        }
      _ => return false
    }
  }
  guard here is Table(parent) else { return false }
  let leaf = path[path.length() - 1]
  match parent.get(leaf) {
    Some(Array(items)) => items.push(Value::Table(table))
    Some(_) => return false
    None => parent[leaf] = Value::array([Value::Table(table)])
  }
  self.flatten()
  let hb = StringBuilder()
  hb.write_string("[[")
  write_path(hb, path)
  hb.write_string("]]")
  let hdr = hb.to_string()
  let n = self.src.length()
  let pad = if n == 0 {
    ""
  } else if self.src[n - 1].to_int() != 0x0a {
    "\n\n"
  } else if n >= 2 && self.src[n - 2].to_int() == 0x0a {
    ""
  } else {
    "\n"
  }
  let start = n + pad.length()
  let end = start + hdr.length()
  let mut chunk = pad + hdr + "\n"
  let mut cursor = n + chunk.length()
  self.items.push(Item::header(path.copy(), start, end))
  let names = table.keys().collect()
  for name in names {
    let val = table.get(name).unwrap()
    let (line, vs_rel, ve_rel, end_rel) = format_pair_parts(name, val)
    let full = path.copy()
    full.push(name)
    self.items.push(
      Item::pair(
        full,
        cursor,
        cursor + vs_rel,
        cursor + ve_rel,
        cursor + end_rel,
      ),
    )
    chunk = chunk + line
    cursor = cursor + line.length()
  }
  self.src = self.src + chunk
  true
}

///|
/// Set or insert a key inside an existing inline table value at `table_path`.
///
/// Updates the table in place inside `self.root` and marks the owning pair
/// item changed so only that value slice is re-rendered.
pub fn Doc::set_inline_key(
  self : Doc,
  table_path : Array[String],
  key : String,
  value : Value,
) -> Bool {
  let idx = self.find_pair(table_path)
  if idx < 0 {
    return false
  }
  guard self.get(table_path) is Some(Table(fields)) else { return false }
  fields[key] = value
  self.items[idx].changed = true
  true
}

///|
/// Remove a key from an existing inline table value at `table_path`.
pub fn Doc::remove_inline_key(
  self : Doc,
  table_path : Array[String],
  key : String,
) -> Bool {
  let idx = self.find_pair(table_path)
  if idx < 0 {
    return false
  }
  guard self.get(table_path) is Some(Table(fields)) else { return false }
  if !fields.contains(key) {
    return false
  }
  fields.remove(key)
  self.items[idx].changed = true
  true
}
