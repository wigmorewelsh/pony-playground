use "pony_test"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestBlackboardPostAndRead)
    test(_TestBlackboardWakesWaitingKeyReaders)
    test(_TestBlackboardOverwritesExistingKey)
    test(_TestBlackboardTryReadMissingAndRemoved)
    test(_TestBlackboardWaitWhere)
    test(_TestBlackboardWatchCurrentAndUpdates)
    test(_TestBlackboardWatchAbsentKey)
    test(_TestBlackboardUnwatchStopsUpdates)
    test(_TestBlackboardSnapshotReturnsCurrentEntries)
    test.property(_PropertyBlackboardKeyWaitersReceivePostedValue)
