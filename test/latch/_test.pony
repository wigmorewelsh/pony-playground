use "pony_test"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestLatchReleasesWaitingCallers)
    test(_TestLatchZeroCountReleasesImmediately)
    test(_TestLatchReleasesLateAwaiters)
    test(_TestLatchIgnoresExtraCountDowns)
    test.property(_PropertyLatchReleasesAllAwaiters)
