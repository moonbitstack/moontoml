// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Whether text is spelled as one of the date-time forms the edition allows.
///
/// The calendar is the date library's business, while the shape changes with the
/// edition: 0.4 knows only the offset date-time, 0.5 adds the three local kinds
/// and always asks for seconds, and 1.1 lets a time drop its seconds.
fn moment_ok(s : String, caps : Caps) -> Bool {
  let n = s.length()
  let digits = fn(from : Int32, count : Int32) -> Bool {
    if from + count > n {
      return false
    }
    for i = from; i < from + count; i = i + 1 {
      let c = s[i].to_int()
      if c < 0x30 || c > 0x39 {
        return false
      }
    }
    true
  }
  let dash = fn(i : Int32) -> Bool { i < n && s[i].to_int() == 0x2d }
  let colon = fn(i : Int32) -> Bool { i < n && s[i].to_int() == 0x3a }
  // A time on its own, which exists only from 0.5.
  if colon(2) {
    if !caps.local_dt {
      return false
    }
    let end = time_len(s, 0, caps.opt_secs)
    if end < 0 {
      return false
    }
    if end == n {
      return true
    }
    return s[end].to_int() == 0x2e &&
      fraction_ok(s, end) &&
      fraction_end(s, end) == n
  }
  if !(digits(0, 4) && dash(4) && digits(5, 2) && dash(7) && digits(8, 2)) {
    return false
  }
  if n == 10 {
    return caps.local_dt
  }
  if n < 11 {
    return false
  }
  let sep = s[10].to_int()
  if sep != 0x54 && sep != 0x74 && sep != 0x20 {
    return false
  }
  let end0 = time_len(s, 11, caps.opt_secs)
  if end0 < 0 {
    return false
  }
  let mut end = end0
  if end < n && s[end].to_int() == 0x2e {
    if !fraction_ok(s, end) {
      return false
    }
    end = fraction_end(s, end)
  }
  if end == n {
    return caps.local_dt
  }
  let offset = s[end].to_int()
  if offset == 0x5a || offset == 0x7a {
    return end + 1 == n
  }
  if offset != 0x2b && offset != 0x2d {
    return false
  }
  digits(end + 1, 2) && colon(end + 3) && digits(end + 4, 2) && end + 6 == n
}

///|
/// Where a time at `from` ends — past `HH:MM:SS`, or past `HH:MM` when seconds
/// are optional — or -1 when the text is not a time.
fn time_len(s : String, from : Int32, opt_secs : Bool) -> Int32 {
  let n = s.length()
  let digit = fn(i : Int32) -> Bool {
    if i >= n {
      return false
    }
    let c = s[i].to_int()
    c >= 0x30 && c <= 0x39
  }
  if !(from + 5 <= n &&
    digit(from) &&
    digit(from + 1) &&
    s[from + 2].to_int() == 0x3a &&
    digit(from + 3) &&
    digit(from + 4)) {
    return -1
  }
  let e = from + 5
  if e < n && s[e].to_int() == 0x3a {
    if e + 3 > n || !digit(e + 1) || !digit(e + 2) {
      return -1
    }
    e + 3
  } else if opt_secs {
    e
  } else {
    -1
  }
}

///|
/// Whether a fractional second starts at `from`.
fn fraction_ok(s : String, from : Int32) -> Bool {
  let n = s.length()
  if from >= n || s[from].to_int() != 0x2e {
    return false
  }
  let mut i = from + 1
  while i < n {
    let c = s[i].to_int()
    if c < 0x30 || c > 0x39 {
      break
    }
    i = i + 1
  }
  i > from + 1
}

///|
/// Where the fractional second at `from` ends.
fn fraction_end(s : String, from : Int32) -> Int32 {
  let n = s.length()
  let mut i = from + 1
  while i < n {
    let c = s[i].to_int()
    if c < 0x30 || c > 0x39 {
      break
    }
    i = i + 1
  }
  i
}

///|
/// Whether text looks like one of TOML's four date-time forms rather than a number.
fn dateish(s : String) -> Bool {
  if s.length() >= 5 && s[2].to_int() == 0x3a {
    return true
  }
  s.length() >= 10 && s[4].to_int() == 0x2d && s[7].to_int() == 0x2d
}
