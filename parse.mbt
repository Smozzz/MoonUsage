///|
// One evidence entry per declaration. Test references are included in total.
#derive(ToJson)
priv struct Evidence {
  line : Int32
  signature : String
  total : Int32
  tests : Int32
  exported : Bool
}

///|
priv struct Report {
  packages : Map[String, Bool]
  items : Map[String, Array[Evidence]]
  problems : Map[String, String]
  errors : Array[String]
  skipped : Array[String]
}

///|
fn count(s : StringView) -> Int32? {
  if s.is_empty() || s.length() > 10 {
    return None
  }
  let mut value = 0
  for c in s {
    if !c.is_ascii_digit() {
      return None
    }
    let digit = c.to_int() - 48
    if value > (2147483647 - digit) / 10 {
      return None
    }
    value = value * 10 + digit
  }
  Some(value)
}

///|
fn evidence(
  line : Int32,
  signature : String,
  comment : StringView,
) -> Evidence? {
  let export_tag = ", in exports.mbt"
  let exported = comment.has_suffix(export_tag)
  let text = comment.strip_suffix(export_tag).unwrap_or(comment)
  guard text.strip_suffix(" in test)") is Some(body) else { return None }
  guard body.split_once(" (") is Some((n, t)) else { return None }
  guard count(n) is Some(total) else { return None }
  guard count(t) is Some(tests) else { return None }
  if tests > total {
    return None
  }
  Some({ line, signature, total, tests, exported, })
}

///|
fn valid_name(name : StringView) -> Bool {
  if name.is_empty() {
    return false
  }
  for i, ch in name.iter2() {
    if !(ch.is_ascii_alphabetic() || ch == '_' || (i > 0 && ch.is_ascii_digit())) {
      return false
    }
  }
  true
}

///|
// Do not silently discard a second declaration if spacing in the report
// drifts. A generic "pub fn[T]" is handled separately as unsupported.
fn resembles_pub_fn(s : StringView) -> Bool {
  guard s.strip_prefix("pub") is Some(tail) else { return false }
  let keyword = tail.trim_start()
  guard keyword.length() < tail.length() else { return false }
  guard keyword.strip_prefix("fn") is Some(rest) else { return false }
  rest.is_empty() ||
  rest.has_prefix("(") ||
  rest.trim_start().length() < rest.length()
}

///|
// The compiler emits each package with a Values and a final Traits section.
// Missing sections indicate a truncated or unsupported report. Do not infer zero.
fn parse_report(input : String, target : String) -> Report {
  let r : Report = {
    packages: {},
    items: {},
    problems: {},
    errors: [],
    skipped: [],
  }
  let mut pkg = ""
  let mut values = false
  let mut in_values = false
  let mut closed = false
  let mut pending_alias = false
  let mut line = 0
  for raw in input.split("\n") {
    line += 1
    let s = raw.trim()
    if s.is_empty() {
      continue
    }
    if in_values && s.has_prefix("pub fn ") && !raw.has_prefix("pub fn ") {
      r.errors.push("\{target}:\{line}: indented public function")
      continue
    }
    if s.has_prefix("package ") {
      if pkg != "" && (!closed || !values) {
        r.errors.push("\{target}: incomplete package \{pkg}")
      }
      guard s.strip_prefix("package \"") is Some(rest) else {
        r.errors.push("\{target}:\{line}: bad package")
        continue
      }
      guard rest.strip_suffix("\"") is Some(path) else {
        r.errors.push("\{target}:\{line}: bad package")
        continue
      }
      pkg = path.to_owned()
      // An aliased import can refer to a directory such as "lib space".
      if path.trim().is_empty() ||
        path.contains_any(chars="\"\t\r|") ||
        r.packages.contains(pkg) {
        r.errors.push("\{target}:\{line}: duplicate or invalid package")
      }
      r.packages[pkg] = true
      closed = false
      values = false
      in_values = false
      pending_alias = false
      continue
    }
    if pkg == "" {
      r.errors.push("\{target}:\{line}: expected package header")
      continue
    }
    if s == "// Values" {
      if values || closed {
        r.errors.push("\{target}:\{line}: unexpected Values")
      }
      in_values = true
      values = true
      continue
    }
    if s == "// Traits" {
      if !values || closed {
        r.errors.push("\{target}:\{line}: unexpected Traits")
      }
      in_values = false
      closed = true
      continue
    }
    if s.has_prefix("#alias") || s.has_prefix("#as_free_fn") {
      pending_alias = true
      continue
    }
    if s.has_prefix("#") {
      continue
    }
    if s.has_prefix("// ") {
      in_values = false
    }
    let annotated = pending_alias
    pending_alias = false
    guard s.strip_prefix("pub fn ") is Some(rest) else {
      if resembles_pub_fn(s) {
        r.errors.push("\{target}:\{line}: malformed public function prefix")
        continue
      }
      if s.has_prefix("pub fn[") ||
        s.has_prefix("pub async fn") ||
        s.has_prefix("pub suberror") ||
        s.has_prefix("pub using") {
        r.skipped.push("\{target}:\{line}: outside top-level function subset")
      }
      continue
    }
    if !in_values && !rest.contains("::") {
      r.errors.push("\{target}:\{line}: function outside Values")
      continue
    }
    guard rest.split_once("(") is Some((name, _)) else {
      r.errors.push("\{target}:\{line}: truncated declaration")
      continue
    }
    if name.is_empty() {
      r.errors.push("\{target}:\{line}: missing public function name")
      continue
    }
    if name.trim().length() != name.length() {
      r.errors.push("\{target}:\{line}: unexpected space around function name")
      continue
    }
    if !valid_name(name) {
      r.skipped.push("\{target}:\{line}: unsupported name or method")
      continue
    }
    let key = pkg + "::" + name.to_owned()
    let entries = r.items.get_or_init(key, fn() { [] })
    guard s.split_once("// usage: ") is Some((decl, usage)) else {
      r.problems[key] = "\{target}:\{line}: missing usage"
      continue
    }
    let signature = decl.trim_end().to_owned()
    if !signature.contains(") -> ") {
      r.problems[key] = "\{target}:\{line}: unsupported signature"
      continue
    }
    guard evidence(line, signature, usage) is Some(e) else {
      r.problems[key] = "\{target}:\{line}: invalid counts or unknown annotation"
      continue
    }
    entries.push(e)
    if annotated {
      r.problems[key] = "\{target}:\{line}: alias"
    }
    if entries.length() > 1 {
      r.problems[key] = "\{target}:\{line}: duplicate declaration"
    }
  }
  if pkg == "" || !closed || !values {
    r.errors.push("\{target}: missing or incomplete report")
  }
  r
}
