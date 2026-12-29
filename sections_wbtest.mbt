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
