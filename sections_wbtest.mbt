///|
test "reject misplaced sections and truncated functions" {
  let line = entry("0 (0 in test)")
  let head = "package \"x/y\"\n"
  for
    body in [
      "// Values\n// Traits\n" + line,
      line + "\n// Values\n// Traits",
      "// Traits\n// Values\n" + line,
      "// Values\n// Values\n" + line + "\n// Traits",
      "// Values\n" + line + "\npub fn f\n// Traits",
      "// Values\n" + line + "\n  " + line + ", in exports.mbt\n// Traits",
      "// Values\n" + line + "\n\t" + line + "\n// Traits",
    ] {
    let r = audit(head + body, fixture(line, pkg="x/y"))
    assert_true(!r.errors.is_empty() && r.rows.is_empty())
  }
}

///|
test "alias survives intervening compiler attributes" {
  let line = entry("0 (0 in test)")
  let item = one(
    "#alias(other) // usage: 3 (1 in test)\n#deprecated\n" + line,
    line,
  )
  assert_true(item.status == "unknown" && item.reason.contains("alias"))
}

///|
test "partial report can hide a consumer without public functions" {
  let lib = fixture(entry("0 (0 in test)"), pkg="x/lib")
  let empty = fixture("", pkg="x/app")
  let complete = lib + empty
  let reordered = audit(complete, empty + lib)
  assert_true(reordered.errors.is_empty())
  assert_true(reordered.rows.length() == 1)
  let partial = audit(lib, complete)
  assert_true(partial.rows.is_empty())
  assert_true(partial.errors.length() == 1)
  assert_true(partial.errors[0].contains("js: missing package x/app"))
  let other = audit(complete, lib)
  assert_true(other.rows.is_empty())
  assert_true(other.errors[0].contains("native: missing package x/app"))
}

///|
test "same number of different packages is a scope mismatch" {
  let a = fixture(entry("1 (0 in test)"), pkg="x/lib")
  let b = fixture(entry("1 (0 in test)"), pkg="x/library")
  let r = audit(a, b)
  assert_true(r.rows.is_empty())
  assert_true(r.errors.length() == 2)
  assert_true(r.errors[0].contains("native: missing package x/lib."))
  assert_true(r.errors[1].contains("js: missing package x/library."))
}

///|
test "irregular function spacing cannot hide a second declaration" {
  let clean = entry("0 (0 in test)")
  for
    prefix in [
      "pub  fn f", "pub\tfn f", "pub fn  f", "pub fn\tf", "pub fn f ", "pub fn f\t",
      "pub \tfn\tf", "  pub  fn f",
    ] {
    let extra = prefix + "() -> Int  // usage: 4 (0 in test), in exports.mbt"
    for body in [clean + "\n" + extra, extra + "\n" + clean] {
      let bad = fixture(body)
      let good = fixture(clean)
      let left = audit(bad, good)
      let right = audit(good, bad)
      assert_true(left.rows.is_empty() && right.rows.is_empty())
      assert_true(left.errors.length() == 1 && right.errors.length() == 1)
      assert_true(left.errors[0].has_prefix("js:"))
      assert_true(right.errors[0].has_prefix("native:"))
    }
  }
}

///|
test "an unnamed public function invalidates the evidence" {
  let valid = entry("0 (0 in test)")
  for prefix in ["pub fn()", "pub fn ()", "pub fn (Int)"] {
    let malformed = prefix + " -> Int  // usage: 4 (0 in test)"
    let good = fixture(valid)
    let bad = fixture(valid + "\n" + malformed)
    for r in [audit(good, bad), audit(bad, good)] {
      assert_true(r.rows.is_empty() && r.errors.length() == 1)
      assert_true(r.errors[0].contains(":5:"))
    }
  }
}

///|
test "padded usage columns and generic skips remain supported" {
  let generic = "pub fn[T] id(T) -> T  // usage: 2 (0 in test)"
  let line = "pub fn plain() -> Int\t    // usage: 1 (0 in test)"
  let report = fixture(generic + "\n" + line)
  let r = audit(report, report)
  assert_true(r.errors.is_empty() && r.skipped.length() == 2)
  assert_true(r.rows.length() == 1 && r.rows[0].status == "both")
}

///|
test "preserve spaces within a package path and reject empty headers" {
  let used = entry("1 (0 in test)")
  let good = fixture(used, pkg="app/lib space")
  let combined = good + fixture(entry("0 (0 in test)"), pkg="app/libspace")
  let report = audit(combined, combined)
  assert_true(report.errors.is_empty() && report.rows.length() == 2)
  for row in report.rows {
    if row.key == "app/lib space::f" {
      assert_true(row.status == "both")
    } else {
      assert_true(
        row.key == "app/libspace::f" && row.status == "no-internal-use",
      )
    }
  }
  for invalid in ["", "   ", "app/\tlib", "app/\"lib"] {
    let bad = audit(fixture(used, pkg=invalid), good)
    assert_true(!bad.errors.is_empty() && bad.rows.is_empty())
  }
}
