///|
test "moontoml formal laws" {
  assert_eq(@laws.clamp_table_depth(-1), 0)
  assert_eq(@laws.clamp_table_depth(999), 256)
  assert_eq(@laws.clamp_table_depth(16), 16)
  assert_eq(@laws.remaining_doc_bytes(8, 128), 120)
  assert_true(@laws.valid_month_num(12))
  assert_true(@laws.valid_item_span(0, 4, 8, 12, 20))
  assert_false(@laws.valid_item_span(0, 9, 8, 12, 20))
  assert_eq(@laws.render_splice_len(10, 5, 5, 7), 22)
  assert_eq(@laws.render_splice_len(10, 5, 9, 7), 26)
  assert_eq(@laws.days_in_month(2024, 2), 29)
  assert_eq(@laws.days_in_month(2025, 2), 28)
  assert_eq(@laws.days_in_month(2000, 2), 29)
  assert_eq(@laws.days_in_month(1900, 2), 28)
  assert_eq(@laws.days_in_month(2026, 4), 30)
  assert_eq(@laws.days_in_month(2026, 12), 31)
}
