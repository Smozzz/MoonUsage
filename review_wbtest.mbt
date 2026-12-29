///|
fn fixture(body : String, pkg~ : String = "test/lib") -> String {
  "package \"\{pkg}\"\n\n// Values\n" + body + "\n// Traits\n"
}

///|
fn entry(usage : String, name~ : String = "f", ty~ : String = "Int") -> String {
  "pub fn \{name}() -> \{ty}  // usage: \{usage}"
}

///|
fn audit(a : String, b : String) -> Review {
  compare_reports(parse_report(a, "js"), parse_report(b, "native"))
}

///|
fn one(a : String, b : String) -> Finding {
  audit(fixture(a), fixture(b)).rows[0]
}

///|
test "non-test evidence takes precedence over test-only references" {
  let zero = entry("0 (0 in test)")
  let mixed = entry("2 (1 in test)")
  let tests = entry("2 (2 in test)")
  assert_true(one(mixed, zero).status == "js-only")
  assert_true(one(tests, mixed).status == "native-only")
  assert_true(one(mixed, tests).status == "js-only")
  assert_true(one(tests, zero).status == "tests-only")
  assert_true(one(tests, tests).status == "tests-only")
  assert_true(one(zero, zero).status == "no-internal-use")
  let both = one(mixed, mixed)
  assert_true(both.status == "both")
  assert_true(both.js[0].total == 2 && both.native[0].tests == 1)
}

///|
test "retain exports hint on either side, even at zero" {
  let zero = entry("0 (0 in test)")
  let retained = zero + ", in exports.mbt"
  assert_true(one(zero, retained).keep_hint)
  assert_true(one(retained, zero).keep_hint)
  assert_false(one(zero, zero).keep_hint)
  assert_true(one(retained, retained).status == "no-internal-use")
}

///|
test "missing is not zero, preserve evidence and line numbers" {
  let e = entry("3 (1 in test)")
  let x = one(e, "")
  assert_true(x.status == "unknown" && x.native.is_empty())
  assert_true(x.js[0].line == 4 && x.js[0].total == 3)
  assert_true(one("", e).status == "unknown")
}

///|
test "match complete signatures and refuse duplicates" {
  let a = entry("0 (0 in test)")
  let b = entry("1 (0 in test)", ty="String")
  assert_true(one(a, b).status == "unknown")
  let dupe = one(a + "\n" + a, a)
  assert_true(dupe.status == "unknown" && dupe.js.length() == 2)
}

///|
test "same names in two packages cannot collide" {
  let a = entry("1 (0 in test)")
  let b = entry("0 (0 in test)")
  let js = fixture(a, pkg="x/left") + fixture(b, pkg="x/right")
  let native = fixture(a, pkg="x/right") + fixture(b, pkg="x/left")
  let rows = audit(js, native).rows
  assert_true(rows.length() == 2)
  for row in rows {
    if row.key == "x/left::f" {
      assert_true(row.status == "js-only")
    } else {
      assert_true(row.key == "x/right::f" && row.status == "native-only")
    }
  }
}

///|
test "refuse negative, oversized, inconsistent or unrecognised counts" {
  let valid = entry("0 (0 in test)")
  for
    bad in [
      "1 (2 in test)", "-1 (0 in test)", "1 (0 in test), ???", "2147483648 (0 in test)",
      "9 (x in test)", "2", "0 ( in test)", "",
    ] {
    assert_true(one(entry(bad), valid).status == "unknown")
  }
  assert_true(one("pub fn f() -> Int", valid).status == "unknown")
  assert_true(count("2147483647") == Some(2147483647))
}

///|
test "do not merge annotations or method counts into a top-level row" {
  let a = entry("2 (1 in test)")
  let body = "#alias(other) // usage: 2 (1 in test)\n" +
    a +
    "\n" +
    entry("7 (1 in test)", name="Record::f") +
    "\n  fn f() -> Int // usage: 8 (0 in test)"
  let r = audit(fixture(body), fixture(a))
  assert_true(r.rows.length() == 1 && r.rows[0].status == "unknown")
  assert_true(r.rows[0].js[0].total == 2)
  assert_false(r.skipped.is_empty())
}

///|
test "reject missing package headers, repeated packages and incomplete reports" {
  let good = fixture(entry("1 (0 in test)"))
  for
    broken in [
      "",
      "not a report",
      "package \"x/y\"\n// Values\n",
      good + good,
      "unexpected\n" + good,
    ] {
    let r = audit(good, broken)
    assert_true(!r.errors.is_empty() && r.rows.is_empty())
  }
}

///|
test "read Windows line endings and aligned fields" {
  let windows = "package \"test/lib\"\r\n// Values\r\npub fn f() -> Int       // usage: 1 (0 in test)\r\n// Traits\r\n"
  let r = audit(windows, fixture(entry("1 (0 in test)")))
  assert_true(r.rows[0].status == "both")
  assert_true(r.rows[0].js[0].line == 3)
}
