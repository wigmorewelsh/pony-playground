use "pony_test"
use channel_tests = "test/channel"
use collection_tests = "test/collections"
use broadcast_tests = "test/broadcast"
use ivar_tests = "test/ivar"
use mvar_tests = "test/mvar"
use ask_tests = "test/ask"
use latch_tests = "test/latch"
use semaphore_tests = "test/semaphore"
use barrier_tests = "test/barrier"
use blackboard_tests = "test/blackboard"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    channel_tests.Main.make().tests(test)
    collection_tests.Main.make().tests(test)
    broadcast_tests.Main.make().tests(test)
    ivar_tests.Main.make().tests(test)
    mvar_tests.Main.make().tests(test)
    ask_tests.Main.make().tests(test)
    latch_tests.Main.make().tests(test)
    semaphore_tests.Main.make().tests(test)
    barrier_tests.Main.make().tests(test)
    blackboard_tests.Main.make().tests(test)
