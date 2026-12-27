// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A `[table]` or `[[array of tables]]` header (§Table, §Array of Tables).
fn Reader::header(self : Reader) -> Unit raise Refused {
  let at = self.at()
  let start = self.pos
  self.bump()
  let array = self.cur() == 0x5b
  if array {
    self.bump()
  }
  let path = self.path()
  self.gap()
  if self.cur() != 0x5d {
    raise Unexpected(self.at(), self.printable())
  }
  self.bump()
  if array {
    if self.cur() != 0x5d {
      raise Unexpected(self.at(), self.printable())
    }
    self.bump()
  }
  let end = self.pos
  self.end_of_line()
  if self.recording {
    self.rec_items.push(Item::header(self.full_path(path), start, end))
  }
  self.here = if array {
    self.open_tables(path, at)
  } else {
    self.open_table(path, at)
  }
  self.prefix = path
}

///|
/// Walk to the table `path` names, creating what is missing, and mark it opened.
fn Reader::open_table(
  self : Reader,
  path : Array[String],
  at : At,
) -> Map[String, Value] raise Refused {
  let full = join(path)
  match self.seen.get(path_key(path)) {
    Some(_) => raise Redefined(at, full)
    None => ()
  }
  let table = self.walk(path, at)
  self.seen[path_key(path)] = Header
  table
}

///|
/// The same for `[[…]]`, which appends a table to an array.
fn Reader::open_tables(
  self : Reader,
  path : Array[String],
  at : At,
) -> Map[String, Value] raise Refused {
  let parent = self.walk(path[0:path.length() - 1].to_owned(), at)
  let name = path[path.length() - 1]
  let full = join(path)
  match self.seen.get(path_key(path)) {
    Some(Tables) | None => ()
    Some(_) => raise Redefined(at, full)
  }
  self.seen[path_key(path)] = Tables
  let under = path_key(path)
  let defined : Array[String] = []
  for key, _ in self.seen {
    if key.length() > under.length() &&
      key.exact_view(start=0, end=under.length()) == under[:] {
      defined.push(key)
    }
  }
  for key in defined {
    self.seen.remove(key)
  }
  let fresh : Map[String, Value] = Map([])
  match parent.get(name) {
    Some(Array(items)) => {
      items.push(Value::Table(fresh))
      ()
    }
    Some(_) => raise Redefined(at, full)
    None => parent[name] = Value::array([Value::Table(fresh)])
  }
  fresh
}

///|
/// Walk `path` from the root, creating implicit tables as needed.
fn Reader::walk(
  self : Reader,
  path : Array[String],
  at : At,
) -> Map[String, Value] raise Refused {
  let mut table = self.root
  for i = 0; i < path.length(); i = i + 1 {
    let name = path[i]
    let so_far = path[0:i + 1].to_owned()
    match table.get(name) {
      Some(Table(inner)) => {
        if self.seen.get(path_key(so_far)) is Some(Inline) {
          raise Redefined(at, join(so_far))
        }
        table = inner
      }
      Some(Array(items)) =>
        if self.seen.get(path_key(so_far)) is Some(Tables) && items.length() > 0 {
          match items[items.length() - 1] {
            Table(inner) => table = inner
            _ => raise Redefined(at, join(so_far))
          }
        } else {
          raise Redefined(at, join(so_far))
        }
      Some(_) => raise Redefined(at, join(so_far))
      None => {
        let fresh : Map[String, Value] = Map([])
        table[name] = Value::Table(fresh)
        table = fresh
      }
    }
  }
  table
}
