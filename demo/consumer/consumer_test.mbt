///|
test "checks remain test references" {
  assert_true(@render.verify())
  assert_true(@render.shared())
}
