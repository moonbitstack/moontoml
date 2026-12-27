// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "TM01 Flavor::resolve 3-layer provenance and limits" {
  let cfg = Flavor::new(depth=64, max_bytes=4096, max_keys=50)
  let (resolved, prov) = Flavor::resolve(config=cfg, max_keys=10)
  assert_eq(resolved.depth, 64)
  assert_eq(resolved.max_bytes, 4096)
  assert_eq(resolved.max_keys, 10)
  assert_true(prov.contains("max_keys"))
  assert_true(prov.contains("depth"))
  // max_bytes live guard
  let tiny = Flavor::new(max_bytes=4)
  let res_bytes = Ok(decode("hello = 1\n", flavor=tiny)) catch { e => Err(e) }
  match res_bytes {
    Err(Exceeded(_, "bytes")) => ()
    _ => fail("expected Exceeded bytes")
  }
  // max_keys live guard
  let few_keys = Flavor::new(max_keys=2)
  let res_keys = Ok(decode("a = 1\nb = 2\nc = 3\n", flavor=few_keys)) catch {
    e => Err(e)
  }
  match res_keys {
    Err(Exceeded(_, "keys")) => ()
    _ => fail("expected Exceeded keys")
  }
  // max_keys inside inline table
  let res_inline = Ok(decode("t = { a = 1, b = 2 }\n", flavor=few_keys)) catch {
    e => Err(e)
  }
  match res_inline {
    Err(Exceeded(_, "keys")) => ()
    _ => fail("expected Exceeded keys inside inline table")
  }
}

///|
test "TM10 Doc subscript alias and incremental offset shifting" {
  let src = "# top comment\nname = \"demo\"\nversion = \"0.1.0\"\n\n[deps]\n# keep me\nfoo = \"1.0\"\nbar = \"2.0\"\n"
  let doc = Doc::decode(src[:])
  assert_eq(doc[["name"]], Some(Value::string("demo")))
  assert_eq(doc[["deps", "foo"]], Some(Value::string("1.0")))
  assert_eq(doc[["deps", "missing"]], None)
  // Multiple sequential upsert & remove without re-parse
  assert_true(doc.upsert(["version"], Value::string("0.2.0")))
  assert_true(doc.upsert(["deps", "baz"], Value::string("3.0")))
  assert_true(doc.remove(["deps", "bar"]))
  assert_true(doc.upsert(["deps", "foo"], Value::string("1.5")))
  let rendered = doc.render()
  assert_true(rendered.contains("# top comment"))
  assert_true(rendered.contains("# keep me"))
  assert_true(rendered.contains("version = \"0.2.0\""))
  assert_true(rendered.contains("foo = \"1.5\""))
  assert_true(rendered.contains("baz = \"3.0\""))
  assert_false(rendered.contains("bar ="))
  assert_eq(decode(rendered[:]), doc.value())
}

///|
test "TM11 edit: ensure_table, push_table_array, inline edit, decor" {
  let src = "# manifest\nname = \"app\"\n\n[meta]\n# author note\nowner = \"leo\" # inline note\nopts = { a = 1, b = 2 }\n"
  let doc = Doc::decode(src[:])
  // Decor read
  let d = doc.decor(["meta", "owner"]).unwrap()
  assert_true(d.prefix.contains("# author note"))
  assert_true(d.suffix.contains("# inline note"))
  // Decor update
  assert_true(
    doc.set_decor(
      ["meta", "owner"],
      Decor::new(prefix="# updated note\n", suffix=" # new tail"),
    ),
  )
  // ensure_table creates missing [import.sub]
  assert_true(doc.ensure_table(["import", "sub"]))
  assert_false(doc.ensure_table(["import", "sub"]))
  assert_true(doc.upsert(["import", "sub", "pkg"], Value::string("1.0.0")))
  // push_table_array appends [[items]]
  let item1 : Map[String, Value] = { "id": Value::integer(1) }
  let item2 : Map[String, Value] = { "id": Value::integer(2) }
  assert_true(doc.push_table_array(["items"], item1))
  assert_true(doc.push_table_array(["items"], item2))
  // inline table edit & remove
  assert_true(doc.set_inline_key(["meta", "opts"], "c", Value::integer(3)))
  assert_true(doc.remove_inline_key(["meta", "opts"], "a"))
  let out = doc.render()
  assert_true(out.contains("# manifest"))
  assert_true(out.contains("# updated note"))
  assert_true(out.contains("# new tail"))
  assert_true(out.contains("[import.sub]"))
  assert_true(out.contains("[[items]]"))
  let reparsed = decode(out[:])
  assert_eq(reparsed, doc.value())
}
