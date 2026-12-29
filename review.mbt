///|
#derive(ToJson)
priv struct Finding {
  key : String
  status : String
  reason : String
  keep_hint : Bool
  js : Array[Evidence]
  native : Array[Evidence]
}

///|
#derive(ToJson)
priv struct Review {
  errors : Array[String]
  skipped : Array[String]
  rows : Array[Finding]
}

///|
fn classify(a : Evidence, b : Evidence) -> String {
  match (a.total > a.tests, b.total > b.tests) {
    (true, true) => "both"
    (true, false) => "js-only"
    (false, true) => "native-only"
    (false, false) =>
      if a.tests > 0 || b.tests > 0 {
        "tests-only"
      } else {
        "no-internal-use"
      }
  }
}

///|
// A consumer can change usage counts even if it has no public functions.
// Compare package headers, not the packages inferred from function keys.
fn missing_packages(
  expected : Report,
  actual : Report,
  target : String,
  errors : Array[String],
) -> Unit {
  let missing = expected.packages
    .keys()
    .filter(fn(pkg) { !actual.packages.contains(pkg) })
    .collect()
  missing.sort()
  for pkg in missing {
    errors.push(
      "\{target}: missing package \{pkg}. Compare full reports for the same module.",
    )
  }
}

///|
fn compare_reports(js : Report, native : Report) -> Review {
  let errors = js.errors + native.errors
  let skipped = js.skipped + native.skipped
  let rows : Array[Finding] = []
  if errors.is_empty() {
    missing_packages(js, native, "native", errors)
    missing_packages(native, js, "js", errors)
  }
  if !errors.is_empty() {
    return { errors, skipped, rows, }
  }
  let keys = js.items.keys().collect()
  for key in native.items.keys() {
    if !js.items.contains(key) {
      keys.push(key)
    }
  }
  keys.sort()
  for key in keys {
    let a = js.items.get(key).unwrap_or([])
    let b = native.items.get(key).unwrap_or([])
    let reasons : Array[String] = []
    for report in [js, native] {
      if report.problems.get(key) is Some(reason) {
        reasons.push(reason)
      }
    }
    if !js.items.contains(key) {
      reasons.push("absent from JS")
    }
    if !native.items.contains(key) {
      reasons.push("absent from Native")
    }
    if a.length() == 1 && b.length() == 1 && a[0].signature != b[0].signature {
      reasons.push("different signatures")
    }
    let status = if reasons.is_empty() && a.length() == 1 && b.length() == 1 {
      classify(a[0], b[0])
    } else {
      "unknown"
    }
    let keep_hint = a.any(fn(e) { e.exported }) || b.any(fn(e) { e.exported })
    rows.push({
      key,
      status,
      reason: reasons.iter().join("; "),
      keep_hint,
      js: a,
      native: b,
    })
  }
  { errors, skipped, rows, }
}

///|
// This low-level entry point expects reports from identical source trees.
// The CLI runs both analyses in an isolated copy and records provenance.
#export_name("review")
pub fn review(js : String, native : String) -> String {
  let output = compare_reports(
    parse_report(js, "js"),
    parse_report(native, "native"),
  )
  @json.ToJson::to_json(output).stringify()
}
