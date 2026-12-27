// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A single structural change between two TOML trees.
#derive(Eq, Debug)
pub(all) enum TomlChange {
  Set(Array[String], Value)
  Remove(Array[String])
  EnsureTable(Array[String])
}

///|
pub extend TomlChange with Debug::{to_repr}

///|
pub extend TomlChange with Eq::{not_equal, equal}

///|
fn diff_tables(
  old_map : Map[String, Value],
  new_map : Map[String, Value],
  prefix : Array[String],
  out : Array[TomlChange],
) -> Unit {
  // Removals first
  for key, _ in old_map {
    if !new_map.contains(key) {
      let path = prefix.copy()
      path.push(key)
      out.push(Remove(path))
    }
  }
  // Additions and updates
  for key, new_val in new_map {
    let path = prefix.copy()
    path.push(key)
    match old_map.get(key) {
      None =>
        match new_val {
          Table(sub) => {
            out.push(EnsureTable(path))
            diff_tables(Map([]), sub, path, out)
          }
          _ => out.push(Set(path, new_val))
        }
      Some(old_val) =>
        match (old_val, new_val) {
          (Table(old_sub), Table(new_sub)) =>
            diff_tables(old_sub, new_sub, path, out)
          _ => if old_val != new_val { out.push(Set(path, new_val)) }
        }
    }
  }
}

///|
/// Compute the minimal structural change list transforming `old` into `new`.
pub fn diff_values(old : Value, new : Value) -> Array[TomlChange] {
  let out : Array[TomlChange] = []
  match (old, new) {
    (Table(a), Table(b)) => diff_tables(a, b, [], out)
    _ => if old != new { out.push(Set([], new)) }
  }
  out
}

///|
/// Apply a sequence of `TomlChange`s to `self` in place while preserving
/// untouched comments and formatting.
///
/// Returns the number of changes that mutated the document.
pub fn Doc::apply_changes(self : Doc, changes : ArrayView[TomlChange]) -> Int32 {
  let mut applied = 0
  for change in changes {
    match change {
      EnsureTable(path) => if self.ensure_table(path) { applied = applied + 1 }
      Remove(path) =>
        if self.remove(path) {
          applied = applied + 1
        } else if path.length() >= 2 {
          // If the removed key lived inside a table section that may have been
          // written as an inline table, try inline removal too.
          let parent = path[0:path.length() - 1].to_owned()
          let leaf = path[path.length() - 1]
          if self.remove_inline_key(parent, leaf) {
            applied = applied + 1
          }
        }
      Set(path, value) =>
        if self.upsert(path, value) {
          applied = applied + 1
        } else if path.length() >= 2 {
          let parent = path[0:path.length() - 1].to_owned()
          let leaf = path[path.length() - 1]
          if self.set_inline_key(parent, leaf, value) {
            applied = applied + 1
          }
        }
    }
  }
  applied
}
