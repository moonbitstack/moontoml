// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// What created a path, deciding whether touching it again is legal.
priv enum Kind {
  Taken
  Header
  Inline
  Tables
}

///|
/// The kind of thing an item of a document is.
#derive(Debug)
pub(all) enum ItemKind {
  Header
  Pair
}

///|
pub extend ItemKind with Debug::{to_repr}

///|
/// One thing a document holds, in the order it was read: a table header or a
/// key-value pair.
#derive(Debug)
pub(all) struct Item {
  kind : ItemKind
  path : Array[String]
  mut start : Int32
  mut vstart : Int32
  mut vend : Int32
  mut end : Int32
  mut changed : Bool
}

///|
pub extend Item with Debug::{to_repr}

///|
fn Item::header(path : Array[String], start : Int32, end : Int32) -> Item {
  { kind: Header, path, start, vstart: 0, vend: 0, end, changed: false, }
}

///|
fn Item::pair(
  path : Array[String],
  start : Int32,
  vstart : Int32,
  vend : Int32,
  end : Int32,
) -> Item {
  { kind: Pair, path, start, vstart, vend, end, changed: false, }
}

///|
/// The whole document: a run of key-value pairs and table headers.
fn Reader::document(self : Reader) -> Value raise Refused {
  for ;; {
    self.skip()
    if self.eof() {
      break
    }
    if self.cur() == 0x5b {
      self.header()
      continue
    }
    self.pair()
  }
  Value::Table(self.root)
}

///|
/// One `key = value` line, where the key may be dotted.
fn Reader::pair(self : Reader) -> Unit raise Refused {
  let at = self.at()
  self.count_key(at)
  let start = self.pos
  let path = self.path()
  self.gap()
  if self.cur() != 0x3d {
    raise Unexpected(self.at(), self.printable())
  }
  self.bump()
  self.gap()
  let vstart = self.pos
  let value = self.value(0)
  let vend = self.pos
  self.end_of_line()
  let end = self.pos
  if self.recording {
    self.rec_items.push(
      Item::pair(self.full_path(path), start, vstart, vend, end),
    )
  }
  let mut table = self.here
  let walked : Array[String] = []
  for name in self.prefix {
    walked.push(name)
  }
  for i = 0; i < path.length() - 1; i = i + 1 {
    let name = path[i]
    walked.push(name)
    match table.get(name) {
      Some(Table(inner)) => {
        match self.seen.get(path_key(walked)) {
          Some(Inline) | Some(Header) => raise Redefined(at, join(walked))
          _ => ()
        }
        table = inner
      }
      Some(_) => raise Redefined(at, join(walked))
      None => {
        let fresh : Map[String, Value] = Map([])
        table[name] = Value::Table(fresh)
        self.seen[path_key(walked)] = Taken
        table = fresh
      }
    }
  }
  let name = path[path.length() - 1]
  walked.push(name)
  if table.get(name) is Some(_) {
    raise Redefined(at, join(walked))
  }
  table[name] = value
  self.seen[path_key(walked)] = if value is Table(_) { Inline } else { Taken }
}

///|
/// A key, bare or quoted, possibly dotted.
fn Reader::path(self : Reader) -> Array[String] raise Refused {
  let out : Array[String] = []
  for ;; {
    self.gap()
    out.push(self.key())
    self.gap()
    if self.cur() == 0x2e {
      if !self.caps.dotted {
        raise Unexpected(self.at(), self.printable())
      }
      self.bump()
      continue
    }
    break
  }
  out
}

///|
/// One key segment.
fn Reader::key(self : Reader) -> String raise Refused {
  match self.cur() {
    0x22 => self.basic()
    0x27 => self.literal()
    _ => {
      let start = self.pos
      while !self.eof() {
        let c = self.cur()
        let bare = (c >= 0x41 && c <= 0x5a) ||
          (c >= 0x61 && c <= 0x7a) ||
          (c >= 0x30 && c <= 0x39) ||
          c == 0x5f ||
          c == 0x2d
        if !bare {
          break
        }
        self.bump()
      }
      if self.pos == start {
        raise Unexpected(self.at(), self.printable())
      }
      self.src[start:self.pos].to_owned()
    }
  }
}

///|
/// A value of any kind.
fn Reader::value(self : Reader, depth : Int32) -> Value raise Refused {
  if depth > self.flavor.depth {
    raise TooDeep(self.at())
  }
  match self.cur() {
    0x22 =>
      if self.ahead(1) == 0x22 && self.ahead(2) == 0x22 {
        Value::string(self.multiline_basic())
      } else {
        Value::string(self.basic())
      }
    0x27 =>
      if self.ahead(1) == 0x27 && self.ahead(2) == 0x27 {
        Value::string(self.multiline_literal())
      } else {
        Value::string(self.literal())
      }
    0x5b => self.array(depth)
    0x7b => self.inline(depth)
    _ => self.scalar()
  }
}

///|
/// An array, which may span lines and end with a comma (§Array).
fn Reader::array(self : Reader, depth : Int32) -> Value raise Refused {
  let at = self.at()
  self.bump()
  let out : Array[Value] = []
  let mut first : Int32? = None
  for ;; {
    self.skip()
    if self.eof() {
      raise Truncated(at)
    }
    if self.cur() == 0x5d {
      self.bump()
      break
    }
    let held = self.value(depth + 1)
    match first {
      None => first = Some(kind_of(held))
      Some(kind) =>
        if !self.caps.mixed && kind_of(held) != kind {
          raise MixedArray(self.at())
        }
    }
    out.push(held)
    self.skip()
    if self.cur() == 0x2c {
      self.bump()
    } else if self.cur() != 0x5d {
      raise Unexpected(self.at(), self.printable())
    }
  }
  Value::array(out)
}

///|
/// An inline table (§Inline Table).
fn Reader::inline(self : Reader, depth : Int32) -> Value raise Refused {
  let at = self.at()
  let ml = self.caps.multi_inline
  self.bump()
  let fields : Map[String, Value] = Map([])
  if ml {
    self.skip()
  } else {
    self.gap()
  }
  if self.cur() == 0x7d {
    self.bump()
    return Value::Table(fields)
  }
  let made : Map[String, Bool] = Map([])
  for ;; {
    if ml {
      self.skip()
    } else {
      self.gap()
    }
    let kat = self.at()
    self.count_key(kat)
    let path = self.path()
    self.gap()
    if self.cur() != 0x3d {
      raise Unexpected(self.at(), self.printable())
    }
    self.bump()
    self.gap()
    let value = self.value(depth + 1)
    let mut table = fields
    for i = 0; i < path.length() - 1; i = i + 1 {
      let name = path[i]
      let here = path[0:i + 1].to_owned()
      match table.get(name) {
        Some(Table(inner)) =>
          if made.get(path_key(here)) is Some(true) {
            table = inner
          } else {
            raise Redefined(kat, join(here))
          }
        Some(_) => raise Redefined(kat, join(here))
        None => {
          let fresh : Map[String, Value] = Map([])
          table[name] = Value::Table(fresh)
          made[path_key(here)] = true
          table = fresh
        }
      }
    }
    let name = path[path.length() - 1]
    if table.get(name) is Some(_) {
      raise Redefined(kat, name)
    }
    table[name] = value
    if ml {
      self.skip()
    } else {
      self.gap()
    }
    if self.cur() == 0x2c {
      self.bump()
      if ml {
        self.skip()
        if self.cur() == 0x7d {
          self.bump()
          break
        }
        continue
      } else {
        self.gap()
        if self.cur() == 0x7d {
          raise Unexpected(self.at(), '}')
        }
        continue
      }
    }
    if self.cur() == 0x7d {
      self.bump()
      break
    }
    if self.eof() {
      raise Truncated(at)
    }
    raise Unexpected(self.at(), self.printable())
  }
  Value::Table(fields)
}

///|
/// A bare value: a boolean, a date-time, or a number.
fn Reader::scalar(self : Reader) -> Value raise Refused {
  let at = self.at()
  let start = self.pos
  while !self.eof() {
    let c = self.cur()
    if c == 0x0a ||
      c == 0x0d ||
      c == 0x2c ||
      c == 0x5d ||
      c == 0x7d ||
      c == 0x23 {
      break
    }
    if c == 0x20 || c == 0x09 {
      if !self.looks_like_time(self.pos + 1) {
        break
      }
    }
    self.bump()
  }
  let text = trim(self.src[start:self.pos].to_owned())
  if text.length() == 0 {
    raise Unexpected(at, self.printable())
  }
  match text {
    "true" => return Value::boolean(true)
    "false" => return Value::boolean(false)
    _ => ()
  }
  if dateish(text) {
    if !moment_ok(text, self.caps) {
      raise BadDate(at)
    }
    let m = @moondate.parse(text[:]) catch { _ => raise BadDate(at) }
    return Value::Datetime(m)
  }
  number(text, at, self.caps)
}
