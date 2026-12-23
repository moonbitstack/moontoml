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
