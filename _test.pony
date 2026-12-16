use "pony_test"
use test_package = "test"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test_package.Main.make().tests(test)
