use "pony_test"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestBroadcastFanOut)
    test(_TestBroadcastLateSubscriber)
    test(_TestBroadcastUnsubscribe)
    test.property(_PropertyBroadcastFanOut)
