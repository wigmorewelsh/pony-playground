use "pony_test"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestSemaphoreGrantsInitialPermits)
    test(_TestSemaphoreWakesWaitersInFIFOOrder)
    test(_TestSemaphoreZeroPermitsBlocksUntilRelease)
    test(_TestSemaphoreTryAcquire)
    test.property(_PropertySemaphoreRespectsPermitLimit)
