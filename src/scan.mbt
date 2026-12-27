// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The grammar an edition admits, as the gates the reader checks against.
priv struct Caps {
  dotted : Bool
  prefixed : Bool
  inf_nan : Bool
  local_dt : Bool
  mixed : Bool
  multi_inline : Bool
  x_esc : Bool
  e_esc : Bool
  opt_secs : Bool
}

///|
fn caps_of(edition : Edition) -> Caps {
  match edition {
    V04 =>
      {
        dotted: false,
        prefixed: false,
        inf_nan: false,
        local_dt: false,
        mixed: false,
        multi_inline: false,
        x_esc: false,
        e_esc: false,
        opt_secs: false,
      }
    V05 =>
      {
        dotted: true,
        prefixed: true,
        inf_nan: true,
        local_dt: true,
        mixed: false,
        multi_inline: false,
        x_esc: false,
        e_esc: false,
        opt_secs: false,
      }
    V100 =>
      {
        dotted: true,
        prefixed: true,
        inf_nan: true,
        local_dt: true,
        mixed: true,
        multi_inline: false,
        x_esc: false,
        e_esc: false,
        opt_secs: false,
      }
    V110 =>
      {
        dotted: true,
        prefixed: true,
        inf_nan: true,
        local_dt: true,
        mixed: true,
        multi_inline: true,
        x_esc: true,
        e_esc: true,
        opt_secs: true,
      }
  }
}

///|
/// Where the reader is and what it has built.
priv struct Reader {
  src : StringView
  mut pos : Int32
  mut line : Int32
  mut bol : Int32
  flavor : Flavor
  caps : Caps
  root : Map[String, Value]
  mut here : Map[String, Value]
  mut prefix : Array[String]
  seen : Map[String, Kind]
  mut keys : Int32
  mut recording : Bool
  rec_items : Array[Item]
}

///|
fn Reader::new(src : StringView, flavor : Flavor) -> Reader {
  let root : Map[String, Value] = Map([])
  {
    src,
    pos: 0,
    line: 1,
    bol: 0,
    flavor,
    caps: caps_of(flavor.edition),
    root,
    here: root,
    prefix: [],
    seen: Map([]),
    keys: 0,
    recording: false,
    rec_items: [],
  }
}

///|
fn Reader::count_key(self : Reader, at : At) -> Unit raise Refused {
  self.keys = self.keys + 1
  if self.keys > self.flavor.max_keys {
    raise Exceeded(at, "keys")
  }
}

///|
fn Reader::at(self : Reader) -> At {
  { at: self.pos, line: self.line, column: self.pos - self.bol + 1, }
}

///|
fn Reader::eof(self : Reader) -> Bool {
  self.pos >= self.src.length()
}

///|
fn Reader::cur(self : Reader) -> Int32 {
  if self.pos < self.src.length() {
    self.src[self.pos].to_int()
  } else {
    -1
  }
}

///|
fn Reader::ahead(self : Reader, k : Int32) -> Int32 {
  if self.pos + k < self.src.length() {
    self.src[self.pos + k].to_int()
  } else {
    -1
  }
}

///|
fn Reader::bump(self : Reader) -> Unit {
  if self.pos >= self.src.length() {
    return
  }
  let c = self.src[self.pos].to_int()
  self.pos = self.pos + 1
  if c == 0x0a {
    self.line = self.line + 1
    self.bol = self.pos
  }
}

///|
/// Skip spaces and tabs, which TOML allows anywhere between tokens.
fn Reader::gap(self : Reader) -> Unit {
  while self.cur() == 0x20 || self.cur() == 0x09 {
    self.bump()
  }
}

///|
/// Skip whitespace, comments and line breaks, up to the next token.
fn Reader::skip(self : Reader) -> Unit {
  for ;; {
    self.gap()
    if self.cur() == 0x23 {
      while !self.eof() && self.cur() != 0x0a {
        self.bump()
      }
      continue
    }
    if self.cur() == 0x0a || self.cur() == 0x0d {
      self.bump()
      continue
    }
    return
  }
}

///|
/// Everything to the end of the line must be a comment or nothing.
fn Reader::end_of_line(self : Reader) -> Unit raise Refused {
  self.gap()
  if self.cur() == 0x23 {
    while !self.eof() && self.cur() != 0x0a {
      self.bump()
    }
    return
  }
  if self.eof() || self.cur() == 0x0a || self.cur() == 0x0d {
    return
  }
  raise Trailing(self.at())
}

///|
fn Reader::printable(self : Reader) -> Char {
  if self.eof() {
    ' '
  } else {
    self.src[self.pos].unsafe_to_char()
  }
}

///|
/// The key's full path from the root, which is what a pair lands in.
fn Reader::full_path(self : Reader, path : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for name in self.prefix {
    out.push(name)
  }
  for name in path {
    out.push(name)
  }
  out
}

///|
/// Whether the run at `from` begins `HH:MM`, which is the only thing that may
/// follow the space inside a date-time.
fn Reader::looks_like_time(self : Reader, from : Int32) -> Bool {
  if from + 5 > self.src.length() {
    return false
  }
  let d = fn(i : Int32) -> Bool {
    let c = self.src[i].to_int()
    c >= 0x30 && c <= 0x39
  }
  d(from) && d(from + 1) && self.src[from + 2].to_int() == 0x3a
}

///|
/// A path as one string for the `seen` table, where each segment carries its
/// length so `[a.b]` and `[a."b.c"]` never collide.
fn path_key(path : Array[String]) -> String {
  let out = StringBuilder()
  for name in path {
    out.write_string(name.length().to_string())
    out.write_char(':')
    out.write_string(name)
  }
  out.to_string()
}

///|
/// The dotted form of a path, as a person writes it and as a message shows it.
fn join(path : Array[String]) -> String {
  let out = StringBuilder()
  for i = 0; i < path.length(); i = i + 1 {
    if i > 0 {
      out.write_char('.')
    }
    out.write_string(path[i])
  }
  out.to_string()
}

///|
/// The kind a value is, as a number the pre-1.0 homogeneous array gate checks.
fn kind_of(value : Value) -> Int32 {
  match value {
    String(_) => 0
    Integer(_) => 1
    Float(_) => 2
    Boolean(_) => 3
    Datetime(_) => 4
    Array(_) => 5
    Table(_) => 6
  }
}

///|
fn nibble(c : Int32) -> Int32? {
  if c >= 0x30 && c <= 0x39 {
    Some(c - 0x30)
  } else if c >= 0x61 && c <= 0x66 {
    Some(c - 0x61 + 10)
  } else if c >= 0x41 && c <= 0x46 {
    Some(c - 0x41 + 10)
  } else {
    None
  }
}

///|
fn index_of(s : String, u : Int32) -> Int32 {
  for i = 0; i < s.length(); i = i + 1 {
    if s[i].to_int() == u {
      return i
    }
  }
  -1
}

///|
fn trim(s : String) -> String {
  let mut a = 0
  let mut b = s.length()
  while a < b && (s[a].to_int() == 0x20 || s[a].to_int() == 0x09) {
    a = a + 1
  }
  while b > a && (s[b - 1].to_int() == 0x20 || s[b - 1].to_int() == 0x09) {
    b = b - 1
  }
  s[a:b].to_owned()
}

///|
/// Compute a 1-based `At` coordinate for a byte/code-unit offset in `src`.
fn at_of_offset(src : String, offset : Int32) -> At {
  let limit = if offset < 0 {
    0
  } else if offset > src.length() {
    src.length()
  } else {
    offset
  }
  let mut line = 1
  let mut bol = 0
  for i = 0; i < limit; i = i + 1 {
    if src[i].to_int() == 0x0a {
      line = line + 1
      bol = i + 1
    }
  }
  { at: limit, line, column: limit - bol + 1, }
}

///|
/// Refuse disallowed control characters and enforce `max_bytes` before parsing.
fn check_text(src : StringView, flavor : Flavor) -> Unit raise Refused {
  if src.length() > flavor.max_bytes {
    raise Exceeded({ at: 0, line: 1, column: 1, }, "bytes")
  }
  let mut line = 1
  let mut bol = 0
  for i = 0; i < src.length(); i = i + 1 {
    let c = src[i].to_int()
    if c == 0x0a {
      line = line + 1
      bol = i + 1
      continue
    }
    if c == 0x09 || c == 0x0d {
      if c == 0x0d && (i + 1 >= src.length() || src[i + 1].to_int() != 0x0a) {
        raise Unexpected({ at: i, line, column: i - bol + 1, }, '\r')
      }
      continue
    }
    if c < 0x20 || c == 0x7f {
      raise Unexpected(
        { at: i, line, column: i - bol + 1, },
        c.unsafe_to_char(),
      )
    }
  }
}
