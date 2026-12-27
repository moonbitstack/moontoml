// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct CheckNoDraftRule {}

///|
impl LintRule for CheckNoDraftRule with fn check_doc(_self, doc) {
  let out : Array[Diagnostic] = []
  match doc.value() {
    Table(fields) =>
      match fields.get("status") {
        Some(String("draft")) =>
          match doc.span_of(["status"]) {
            Some(span) =>
              out.push({
                rule: "no-draft",
                severity: Warning,
                span,
                message: "status should not stay draft",
              })
            None => ()
          }
        _ => ()
      }
    _ => ()
  }
  out
}

///|
test "TM12 Cursor typed navigation, errors with dotted path, FromJson/decode_as" {
  let src = "[a]\n[a.b]\nc = \"hi\"\nn = 42\nf = 3.5\nflag = true\narr = [1, 2]\n"
  let val = decode(src[:])
  let cur = val.cursor()
  assert_eq(cur["a"]["b"].req_str("c"), "hi")
  assert_eq(cur["a"]["b"].req_int("n"), 42L)
  assert_eq(cur["a"]["b"].req_float("f"), 3.5)
  assert_true(cur["a"]["b"].req_bool("flag"))
  assert_eq(cur["a"]["b"].req_arr("arr").length(), 2)
  assert_eq(cur["a"]["b"].get_str_or("missing", "def"), "def")
  assert_eq(cur["a"]["b"].get_int_or("missing", 7L), 7L)
  assert_eq(cur["a"]["b"].get_bool_or("missing", false), false)
  assert_eq(cur["a"]["b"].path_string(), "a.b")
  assert_eq(cur["a"]["b"]["arr"].at_index(1).value, Some(Value::integer(2)))
  // Missing error contains exact dotted path a.b.nope
  let miss = Ok(cur["a"]["b"].req_str("nope")) catch { e => Err(e) }
  match miss {
    Err(Missing(_, path)) => assert_eq(path, "a.b.nope")
    _ => fail("expected Missing a.b.nope")
  }
  // TypeError contains exact dotted path a.b.n
  let wrong = Ok(cur["a"]["b"].req_str("n")) catch { e => Err(e) }
  match wrong {
    Err(TypeError(_, msg)) => assert_true(msg.contains("a.b.n"))
    _ => fail("expected TypeError a.b.n")
  }
  // FromJson & decode_as / encode_of
  let round : Value = @json.from_json(val.to_json())
  assert_eq(round, val)
  let decoded_map : Map[String, Int32] = decode_as("x = 1\ny = 2\n")
  assert_eq(decoded_map.get("x"), Some(1))
  let encoded = encode_of(decoded_map, sort=true)
  assert_eq(encoded, "x = 1\ny = 2\n")
}

///|
test "TM13 SpannedDoc and open LintRule" {
  let src = "title = \"demo\"\nstatus = \"draft\"\n"
  let sdoc = decode_spanned(src[:])
  let sp = sdoc.span_of(["status"]).unwrap()
  assert_eq(sp.start.line, 2)
  let ksp = sdoc.key_span_of(["status"]).unwrap()
  assert_eq(ksp.start.line, 2)
  assert_eq(ksp.start.column, 1)
  let rule = CheckNoDraftRule::{ }
  let diags = lint(sdoc, [rule])
  assert_eq(diags.length(), 1)
  assert_eq(diags[0].rule, "no-draft")
  assert_eq(diags[0].span.start.line, 2)
  assert_true(diags[0].to_string().contains("no-draft"))
}

///|
test "TM14 format_doc idempotent and comment-preserving" {
  let (style, prov) = FormatStyle::resolve(
    align_entries=true,
    array_expand_limit=16,
    trailing_comma=true,
    allowed_blank_lines=1,
  )
  assert_true(style.align_entries)
  assert_true(prov.contains("align_entries"))
  let src = "# header\nb = 2\nlong_key = [\"alpha\", \"beta\", \"gamma\"] # arr\n\n\n\n[sec]\n# inner\nz = 1\na = 2\n"
  let f1 = format_doc(src[:], style~)
  let f2 = format_doc(f1[:], style~)
  // Idempotent
  assert_eq(f1, f2)
  // Semantically equal
  assert_eq(decode(f1[:]), decode(src[:]))
  // Comments preserved
  assert_true(f1.contains("# header"))
  assert_true(f1.contains("# arr"))
  assert_true(f1.contains("# inner"))
  // Expanded array with trailing comma
  assert_true(f1.contains("[\n"))
  assert_true(f1.contains("\"gamma\","))
}

///|
test "TM15 diff_values and Doc::apply_changes" {
  let old_src = "# keep top\nname = \"old\"\nremove_me = 1\n\n[cfg]\n# keep cfg\nhost = \"localhost\"\nport = 8080\n"
  let new_src = "name = \"new\"\n\n[cfg]\nhost = \"localhost\"\nport = 9090\ntls = true\n\n[extra]\nmode = \"fast\"\n"
  let doc = Doc::decode(old_src[:])
  let target = decode(new_src[:])
  let changes = diff_values(doc.value(), target)
  assert_true(changes.length() > 0)
  let applied = doc.apply_changes(changes)
  assert_true(applied > 0)
  assert_eq(doc.value(), target)
  let out = doc.render()
  assert_true(out.contains("# keep top"))
  assert_true(out.contains("# keep cfg"))
  assert_eq(decode(out[:]), target)
}
