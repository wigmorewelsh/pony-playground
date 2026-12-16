use "pony_test"
use channel_tests = "test/channel"
use collection_tests = "test/collections"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    channel_tests.Main.make().tests(test)
    collection_tests.Main.make().tests(test)
