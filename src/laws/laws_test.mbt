///|
test "moontoml formal laws" {
  assert_eq(@laws.clamp_table_depth(-1), 0)
  assert_eq(@laws.clamp_table_depth(999), 256)
  assert_eq(@laws.clamp_table_depth(16), 16)
  assert_eq(@laws.remaining_doc_bytes(8, 128), 120)
  assert_true(@laws.valid_month_num(12))
}
