// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A half-open source range `[start, end)` with 1-based line and column
/// coordinates.
#derive(Eq, Debug)
pub(all) struct Span {
  start : At
  end : At
}

///|
pub impl Show for Span with fn output(self, logger) {
  logger.write_string("\{self.start}..\{self.end}")
}

///|
pub extend Span with Debug::{to_repr}

///|
pub extend Span with Show::{to_string, output}

///|
pub extend Span with Eq::{not_equal, equal}

///|
/// A single recorded header or key-value pair with exact key and value spans.
#derive(Debug)
pub(all) struct SpannedItem {
  kind : ItemKind
  path : Array[String]
  key_span : Span
  value_span : Span
}

///|
pub extend SpannedItem with Debug::{to_repr}

///|
/// A parsed TOML document annotated with exact source spans for every item.
#derive(Debug)
pub(all) struct SpannedDoc {
  src : String
  root : Value
  items : Array[SpannedItem]
}

///|
pub extend SpannedDoc with Debug::{to_repr}

///|
/// Parse `src` and return a `SpannedDoc` carrying key and value source spans.
pub fn decode_spanned(
  src : StringView,
  flavor~ : Flavor = strict,
) -> SpannedDoc raise Refused {
  let doc = Doc::decode(src, flavor~)
  let items : Array[SpannedItem] = []
  for it in doc.items {
    let start_at = at_of_offset(doc.src, it.start)
    let end_at = at_of_offset(doc.src, it.end)
    let (key_span, value_span) = match it.kind {
      Header =>
        ({ start: start_at, end: end_at, }, { start: start_at, end: end_at, })
      Pair => {
        let vs_at = at_of_offset(doc.src, it.vstart)
        let ve_at = at_of_offset(doc.src, it.vend)
        ({ start: start_at, end: vs_at, }, { start: vs_at, end: ve_at, })
      }
    }
    items.push({ kind: it.kind, path: it.path.copy(), key_span, value_span, })
  }
  { src: doc.src, root: doc.root, items, }
}

///|
/// The semantic `Value` tree of the spanned document.
pub fn SpannedDoc::value(self : SpannedDoc) -> Value {
  self.root
}

///|
/// Look up the value `Span` for the pair at `path`.
pub fn SpannedDoc::span_of(self : SpannedDoc, path : Array[String]) -> Span? {
  let key = path_key(path)
  for it in self.items {
    if path_key(it.path) == key {
      return Some(it.value_span)
    }
  }
  None
}

///|
/// Look up the key `Span` for the pair or header at `path`.
pub fn SpannedDoc::key_span_of(
  self : SpannedDoc,
  path : Array[String],
) -> Span? {
  let key = path_key(path)
  for it in self.items {
    if path_key(it.path) == key {
      return Some(it.key_span)
    }
  }
  None
}

///|
/// Diagnostic severity emitted by a `LintRule`.
#derive(Eq, Debug)
pub(all) enum Severity {
  Info
  Warning
  Error
}

///|
pub extend Severity with Debug::{to_repr}

///|
pub extend Severity with Eq::{not_equal, equal}

///|
/// A single static-check diagnostic pointing to a source `Span`.
#derive(Eq, Debug)
pub(all) struct Diagnostic {
  rule : String
  severity : Severity
  span : Span
  message : String
}

///|
pub extend Diagnostic with Debug::{to_repr}

///|
pub extend Diagnostic with Eq::{not_equal, equal}

///|
pub impl Show for Diagnostic with fn output(self, logger) {
  let level = match self.severity {
    Info => "info"
    Warning => "warning"
    Error => "error"
  }
  logger.write_string("\{self.span} [\{level}] \{self.rule}: \{self.message}")
}

///|
pub extend Diagnostic with Show::{to_string, output}

///|
/// Open extension point for custom manifest/configuration lint rules.
pub(open) trait LintRule {
  fn check_doc(Self, SpannedDoc) -> Array[Diagnostic]
}

///|
/// Run all supplied `LintRule`s against `doc` and collect their diagnostics.
pub fn lint(
  doc : SpannedDoc,
  rules : ArrayView[&LintRule],
) -> Array[Diagnostic] {
  let out : Array[Diagnostic] = []
  for rule in rules {
    for diag in rule.check_doc(doc) {
      out.push(diag)
    }
  }
  out
}
