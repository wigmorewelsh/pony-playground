use "pony_test"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestChannelFIFO)
    test(_TestChannelFullWrite)
    test(_TestChannelInvalidCapacity)
    test(_TestChannelCloseDrain)
    test(_TestChannelCloseRejectsWrites)
    test(_TestChannelInvalidBatchSize)
    test(_TestChannelStressDeliversEachItemExactlyOnce)
    test.property(_PropertyChannelCapacityAndBatching)
