use "pony_test"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestMVarPutAndTake)
    test(_TestMVarTakeWaitsForPut)
    test(_TestMVarWaitingReaderAndTakerShareDirectHandoff)
    test(_TestMVarPutWaitsForEmptySlot)
    test(_TestMVarReadDoesNotConsume)
    test(_TestMVarReadWaitsForPut)
    test.property(_PropertyMVarPreservesPutOrder)
