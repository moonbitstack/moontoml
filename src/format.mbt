// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Formatting options for `format_doc` (`taplo`-style comment-preserving
/// formatting).
#derive(Eq, Debug)
pub(all) struct FormatStyle {
  align_entries : Bool
  array_auto_expand : Bool
  array_expand_limit : Int32
  trailing_comma : Bool
  indent_tables : Bool
  reorder_keys : Bool
  allowed_blank_lines : Int32
}

///|
pub extend FormatStyle with Debug::{to_repr}

///|
pub extend FormatStyle with Eq::{not_equal, equal}

///|
/// Default formatting style matching standard readable TOML conventions.
pub let default_style : FormatStyle = {
  align_entries: false,
  array_auto_expand: true,
  array_expand_limit: 80,
  trailing_comma: true,
  indent_tables: false,
  reorder_keys: false,
  allowed_blank_lines: 1,
}

///|
/// Construct a `FormatStyle` with default values for omitted fields.
pub fn FormatStyle::new(
  align_entries~ : Bool = false,
  array_auto_expand~ : Bool = true,
  array_expand_limit~ : Int32 = 80,
  trailing_comma~ : Bool = true,
  indent_tables~ : Bool = false,
  reorder_keys~ : Bool = false,
  allowed_blank_lines~ : Int32 = 1,
) -> FormatStyle {
  {
    align_entries,
    array_auto_expand,
    array_expand_limit,
    trailing_comma,
    indent_tables,
    reorder_keys,
    allowed_blank_lines,
  }
}

///|
fn merge_style(
  cur : FormatStyle,
  merge : @moonknob.Merge,
  prov : @moonknob.Provenance,
  bo : @moonknob.Origin,
  src : @moonknob.Origin,
  align_entries : Bool?,
  array_auto_expand : Bool?,
  array_expand_limit : Int32?,
  trailing_comma : Bool?,
  indent_tables : Bool?,
  reorder_keys : Bool?,
  allowed_blank_lines : Int32?,
) -> FormatStyle {
  {
    align_entries: merge.pick_traced(
      prov,
      "align_entries",
      cur.align_entries,
      bo,
      align_entries,
      src,
    ),
    array_auto_expand: merge.pick_traced(
      prov,
      "array_auto_expand",
      cur.array_auto_expand,
      bo,
      array_auto_expand,
      src,
    ),
    array_expand_limit: merge.pick_traced(
      prov,
      "array_expand_limit",
      cur.array_expand_limit,
      bo,
      array_expand_limit,
      src,
    ),
    trailing_comma: merge.pick_traced(
      prov,
      "trailing_comma",
      cur.trailing_comma,
      bo,
      trailing_comma,
      src,
    ),
    indent_tables: merge.pick_traced(
      prov,
      "indent_tables",
      cur.indent_tables,
      bo,
      indent_tables,
      src,
    ),
    reorder_keys: merge.pick_traced(
      prov,
      "reorder_keys",
      cur.reorder_keys,
      bo,
      reorder_keys,
      src,
    ),
    allowed_blank_lines: merge.pick_traced(
      prov,
      "allowed_blank_lines",
      cur.allowed_blank_lines,
      bo,
      allowed_blank_lines,
      src,
    ),
  }
}

///|
/// Resolve a `FormatStyle` from three layers (`Preset < Config < Flat`) with
/// `@moonknob` provenance tracking.
#callsite(autofill(loc))
pub fn FormatStyle::resolve(
  preset? : FormatStyle,
  config? : FormatStyle,
  align_entries? : Bool,
  array_auto_expand? : Bool,
  array_expand_limit? : Int32,
  trailing_comma? : Bool,
  indent_tables? : Bool,
  reorder_keys? : Bool,
  allowed_blank_lines? : Int32,
  loc~ : SourceLoc,
) -> (FormatStyle, @moonknob.Provenance) {
  let base = preset.unwrap_or(default_style)
  let mut chain = @moonknob.Chain::of(base, origin=@moonknob.Origin::Preset)
  match config {
    Some(cfg) =>
      chain = chain.layer(@moonknob.Origin::Record("config"), fn(
        cur,
        merge,
        prov,
      ) {
        merge_style(
          cur,
          merge,
          prov,
          Preset,
          Record("config"),
          Some(cfg.align_entries),
          Some(cfg.array_auto_expand),
          Some(cfg.array_expand_limit),
          Some(cfg.trailing_comma),
          Some(cfg.indent_tables),
          Some(cfg.reorder_keys),
          Some(cfg.allowed_blank_lines),
        )
      })
    None => ()
  }
  let flat_origin = @moonknob.Origin::here_flat("format_style", loc~)
  let bo = match config {
    Some(_) => @moonknob.Origin::Record("config")
    None => @moonknob.Origin::Preset
  }
  chain = chain.layer(flat_origin, fn(cur, merge, prov) {
    merge_style(
      cur, merge, prov, bo, flat_origin, align_entries, array_auto_expand, array_expand_limit,
      trailing_comma, indent_tables, reorder_keys, allowed_blank_lines,
    )
  })
  chain.settle(loc~)
}

///|
priv struct FmtEntry {
  key_text : String
  key_sort : String
  val_text : String
  comments_before : Array[String]
  trailing : String
}

///|
fn indent_str(level : Int32) -> String {
  if level <= 0 {
    return ""
  }
  let sb = StringBuilder()
  for _i = 0; _i < level * 2; _i = _i + 1 {
    sb.write_char(' ')
  }
  sb.to_string()
}

///|
fn format_array_value(
  items : Array[Value],
  indent : String,
  style : FormatStyle,
) -> String {
  let sb = StringBuilder()
  sb.write_char('[')
  for i = 0; i < items.length(); i = i + 1 {
    if i > 0 {
      sb.write_string(", ")
    }
    write_value(sb, items[i])
  }
  sb.write_char(']')
  let inline = sb.to_string()
  if !style.array_auto_expand ||
    items.length() <= 1 ||
    inline.length() <= style.array_expand_limit {
    return inline
  }
  let out = StringBuilder()
  out.write_string("[\n")
  let inner = indent + "  "
  for i = 0; i < items.length(); i = i + 1 {
    out.write_string(inner)
    write_value(out, items[i])
    if style.trailing_comma || i + 1 < items.length() {
      out.write_char(',')
    }
    out.write_char('\n')
  }
  out.write_string(indent)
  out.write_char(']')
  out.to_string()
}

///|
fn collect_comments(src : String, from : Int32, to : Int32) -> Array[String] {
  let out : Array[String] = []
  let mut i = from
  while i < to {
    let mut le = i
    while le < to && src[le].to_int() != 0x0a {
      le = le + 1
    }
    let line = trim(src[i:le].to_owned())
    if line.length() > 0 && line[0].to_int() == 0x23 {
      out.push(line)
    }
    i = le + 1
  }
  out
}

///|
fn format_section_entries(
  out : StringBuilder,
  entries : Array[FmtEntry],
  indent : String,
  style : FormatStyle,
) -> Unit {
  if entries.is_empty() {
    return
  }
  let ordered = entries.copy()
  if style.reorder_keys {
    ordered.sort_by(fn(a, b) { a.key_sort.compare(b.key_sort) })
  }
  let mut max_key = 0
  if style.align_entries {
    for e in ordered {
      if e.key_text.length() > max_key {
        max_key = e.key_text.length()
      }
    }
  }
  for e in ordered {
    for c in e.comments_before {
      out.write_string("\{indent}\{c}\n")
    }
    out.write_string("\{indent}\{e.key_text}")
    if style.align_entries {
      for _i = e.key_text.length(); _i < max_key; _i = _i + 1 {
        out.write_char(' ')
      }
    }
    let tail = if e.trailing.length() > 0 { " \{e.trailing}" } else { "" }
    out.write_string(" = \{e.val_text}\{tail}\n")
  }
}

///|
/// Format a TOML document deterministically while preserving all comments and
/// semantic equivalence (`decode(format_doc(s)) == decode(s)` and
/// `format_doc(format_doc(s)) == format_doc(s)`).
pub fn format_doc(
  src : StringView,
  style~ : FormatStyle = default_style,
  flavor~ : Flavor = strict,
) -> String raise Refused {
  let doc = Doc::decode(src, flavor~)
  let out = StringBuilder()
  let mut cur_entries : Array[FmtEntry] = []
  let mut cur_indent = ""
  let mut wrote_any = false
  let mut prev_end = 0
  let max_blanks = if style.allowed_blank_lines < 0 {
    0
  } else {
    style.allowed_blank_lines
  }
  let blank_sep = if max_blanks > 0 { "\n" } else { "" }
  for item in doc.items {
    let comments = collect_comments(doc.src, prev_end, item.start)
    match item.kind {
      Header => {
        format_section_entries(out, cur_entries, cur_indent, style)
        cur_entries = []
        if out.to_string().length() > 0 && wrote_any {
          out.write_string(blank_sep)
        }
        let depth_level = if style.indent_tables && item.path.length() > 1 {
          item.path.length() - 1
        } else {
          0
        }
        cur_indent = indent_str(depth_level)
        for c in comments {
          out.write_string(cur_indent)
          out.write_string(c)
          out.write_char('\n')
        }
        let raw_hdr = trim(doc.src[item.start:item.end].to_owned())
        let (_, le) = line_span(doc.src, item.start, item.end)
        let line_end = if le > 0 && doc.src[le - 1].to_int() == 0x0a {
          le - 1
        } else {
          le
        }
        let h_trail = trim(doc.src[item.end:line_end].to_owned())
        out.write_string(cur_indent)
        out.write_string(raw_hdr)
        if h_trail.length() > 0 {
          out.write_string(" ")
          out.write_string(h_trail)
        }
        out.write_char('\n')
        wrote_any = true
        prev_end = le
      }
      Pair => {
        let raw_lhs = doc.src[item.start:item.vstart].to_owned()
        let eq_pos = index_of(raw_lhs, 0x3d)
        let key_text = if eq_pos >= 0 {
          trim(raw_lhs[0:eq_pos].to_owned())
        } else {
          trim(raw_lhs)
        }
        let val = item.value_of(doc.root)
        let val_text = match val {
          Array(items) => format_array_value(items, cur_indent, style)
          _ => trim(doc.src[item.vstart:item.vend].to_owned())
        }
        let trailing = trim(doc.src[item.vend:item.end].to_owned())
        cur_entries.push({
          key_text,
          key_sort: join(item.path),
          val_text,
          comments_before: comments,
          trailing,
        })
        wrote_any = true
        let (_, le) = line_span(doc.src, item.start, item.end)
        prev_end = le
      }
    }
  }
  format_section_entries(out, cur_entries, cur_indent, style)
  let tail_comments = collect_comments(doc.src, prev_end, doc.src.length())
  for c in tail_comments {
    out.write_string(c)
    out.write_char('\n')
  }
  out.to_string()
}
