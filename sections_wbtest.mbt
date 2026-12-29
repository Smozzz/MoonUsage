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
