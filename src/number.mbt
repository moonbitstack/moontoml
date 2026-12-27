// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A number in any of the four bases TOML writes, or a float.
///
/// An integer is kept as 64 bits; a float is the nearest double and keeps its
/// source spelling when JSON shares that spelling. Prefixed integers and
/// `inf`/`nan` exist only from 0.5.
fn number(text : String, at : At, caps : Caps) -> Value raise Refused {
  let mut at_sign = 0
  let mut negative = false
  if text.length() > 0 {
    let c = text[0].to_int()
    if c == 0x2d || c == 0x2b {
      negative = c == 0x2d
      at_sign = 1
    }
  }
  let body = text[at_sign:].to_owned()
  if body.length() == 0 {
    raise BadNumber(at)
  }
  if caps.prefixed && body.length() >= 2 && body[0].to_int() == 0x30 {
    let radix = match body[1].to_int() {
      0x78 => 16
      0x6f => 8
      0x62 => 2
      _ => 0
    }
    if radix != 0 {
      if at_sign == 1 {
        raise BadNumber(at)
      }
      let digits = strip_underscores(body[2:].to_owned(), at, radix)
      if digits.length() == 0 {
        raise BadNumber(at)
      }
      for i = 0; i < digits.length(); i = i + 1 {
        guard nibble(digits[i].to_int()) is Some(d) && d < radix else {
          raise BadNumber(at)
        }
      }
      let whole = @string.parse_int64(digits[:], radix~) catch {
        _ => raise BadNumber(at)
      }
      return Value::Integer(whole)
    }
  }
  if caps.inf_nan {
    match body {
      "inf" =>
        return Value::Float(
          Real::new(if negative { -@double.infinity } else { @double.infinity }),
        )
      "nan" => return Value::Float(Real::new(@double.not_a_number))
      _ => ()
    }
  }
  let digits = strip_underscores(body, at, 10)
  if digits.length() == 0 {
    raise BadNumber(at)
  }
  if is_float_text(digits) {
    if !float_ok(digits) {
      raise BadNumber(at)
    }
    let value = @string.parse_double(digits[:]) catch { _ => @double.infinity }
    let signed = if negative { -value } else { value }
    return Value::Float({
      value: signed,
      repr: if json_number(text) {
        Some(text)
      } else {
        None
      },
    })
  }
  // A leading zero is only legal on its own (§Integer).
  if digits.length() > 1 && digits[0].to_int() == 0x30 {
    raise BadNumber(at)
  }
  for i = 0; i < digits.length(); i = i + 1 {
    let c = digits[i].to_int()
    if c < 0x30 || c > 0x39 {
      raise BadNumber(at)
    }
  }
  let spelled = if negative { "-" + digits } else { digits }
  let whole = @string.parse_int64(spelled[:]) catch { _ => raise BadNumber(at) }
  Value::Integer(whole)
}

///|
/// Whether a run of digits, sign aside, is written as a float.
fn is_float_text(s : String) -> Bool {
  for i = 0; i < s.length(); i = i + 1 {
    let c = s[i].to_int()
    if c == 0x2e || c == 0x65 || c == 0x45 {
      return true
    }
  }
  false
}

///|
/// Whether a float is spelled the way TOML spells one.
fn float_ok(s : String) -> Bool {
  let n = s.length()
  let digit = fn(i : Int32) -> Bool {
    if i >= n {
      return false
    }
    let c = s[i].to_int()
    c >= 0x30 && c <= 0x39
  }
  let mut i = 0
  while digit(i) {
    i = i + 1
  }
  if i == 0 {
    return false
  }
  if i > 1 && s[0].to_int() == 0x30 {
    return false
  }
  if i < n && s[i].to_int() == 0x2e {
    i = i + 1
    let from = i
    while digit(i) {
      i = i + 1
    }
    if i == from {
      return false
    }
  }
  if i < n && (s[i].to_int() == 0x65 || s[i].to_int() == 0x45) {
    i = i + 1
    if i < n && (s[i].to_int() == 0x2b || s[i].to_int() == 0x2d) {
      i = i + 1
    }
    let from = i
    while digit(i) {
      i = i + 1
    }
    if i == from {
      return false
    }
  }
  i == n
}

///|
/// The text with its digit-grouping underscores removed.
fn strip_underscores(
  s : String,
  at : At,
  radix : Int32,
) -> String raise Refused {
  if index_of(s, 0x5f) < 0 {
    return s
  }
  let out = StringBuilder()
  for i = 0; i < s.length(); i = i + 1 {
    if s[i].to_int() != 0x5f {
      out.write_char(s[i].unsafe_to_char())
      continue
    }
    if i == 0 || i + 1 >= s.length() {
      raise BadNumber(at)
    }
    guard nibble(s[i - 1].to_int()) is Some(before) && before < radix else {
      raise BadNumber(at)
    }
    guard nibble(s[i + 1].to_int()) is Some(after) && after < radix else {
      raise BadNumber(at)
    }
  }
  out.to_string()
}

///|
/// Whether `s` is spelled the way JSON spells a number (RFC 8259 §6).
fn json_number(s : String) -> Bool {
  let mut i = 0
  if i < s.length() && s[i].to_int() == 0x2d {
    i = i + 1
  }
  let start = i
  while i < s.length() && s[i].to_int() >= 0x30 && s[i].to_int() <= 0x39 {
    i = i + 1
  }
  if i == start {
    return false
  }
  if i - start > 1 && s[start].to_int() == 0x30 {
    return false
  }
  if i < s.length() && s[i].to_int() == 0x2e {
    i = i + 1
    let frac = i
    while i < s.length() && s[i].to_int() >= 0x30 && s[i].to_int() <= 0x39 {
      i = i + 1
    }
    if i == frac {
      return false
    }
  }
  if i < s.length() && (s[i].to_int() == 0x65 || s[i].to_int() == 0x45) {
    i = i + 1
    if i < s.length() && (s[i].to_int() == 0x2b || s[i].to_int() == 0x2d) {
      i = i + 1
    }
    let exp = i
    while i < s.length() && s[i].to_int() >= 0x30 && s[i].to_int() <= 0x39 {
      i = i + 1
    }
    if i == exp {
      return false
    }
  }
  i == s.length()
}
