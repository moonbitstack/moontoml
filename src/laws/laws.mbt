///|
/// Clamp a TOML nested table depth to `[0, 256]`.
pub fn clamp_table_depth(
  depth : Int32,
) -> Int32 where {
  proof_ensure: r => valid_table_depth(r),
} {
  if depth < 0 {
    0
  } else if depth > 256 {
    256
  } else {
    depth
  }
}

///|
/// Compute the remaining document bytes from `pos` to `len`.
pub fn remaining_doc_bytes(
  pos : Int32,
  len : Int32,
) -> Int32 where {
  proof_require: pos >= 0 && len >= 0 && pos <= len,
  proof_ensure: r => r >= 0 && pos + r == len,
} {
  len - pos
}

///|
/// Verify that an RFC 3339 calendar month lies in `[1, 12]`.
pub fn valid_month_num(
  month : Int32,
) -> Bool where {
  proof_require: month >= 1 && month <= 12,
  proof_ensure: r => r,
} {
  month >= 1 && month <= 12
}

///|
/// Verify the CST `Item` four-endpoint ordered non-overlapping invariant.
pub fn valid_item_span(
  start : Int32,
  vstart : Int32,
  vend : Int32,
  stop : Int32,
  len : Int32,
) -> Bool where {
  proof_ensure: r => r == ordered_item_span(start, vstart, vend, stop, len),
} {
  start >= 0 && start <= vstart && vstart <= vend && vend <= stop && stop <= len
}

///|
/// Compute the spliced document length and prove zero-change identity when
/// `old_span == new_span`.
pub fn render_splice_len(
  prefix : Int32,
  old_span : Int32,
  new_span : Int32,
  suffix : Int32,
) -> Int32 where {
  proof_require: prefix >= 0 &&
  old_span >= 0 &&
  new_span >= 0 &&
  suffix >= 0 &&
  prefix + old_span + suffix <= 1073741824 &&
  prefix + new_span + suffix <= 1073741824,
  proof_ensure: r => {
    r == prefix + new_span + suffix &&
    (old_span != new_span || r == prefix + old_span + suffix)
  },
} {
  prefix + new_span + suffix
}

///|
/// RFC 3339 calendar month day count with Gregorian leap-year February bound.
pub fn days_in_month(
  year : Int32,
  month : Int32,
) -> Int32 where {
  proof_require: year >= 1 && year <= 9999 && month >= 1 && month <= 12,
  proof_ensure: r => {
    r >= 28 &&
    r <= 31 &&
    (
      month != 2 ||
      (is_leap_year(year) && r == 29) ||
      (!is_leap_year(year) && r == 28)
    )
  },
} {
  if month == 2 {
    if (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 {
      29
    } else {
      28
    }
  } else if month == 4 || month == 6 || month == 9 || month == 11 {
    30
  } else {
    31
  }
}
