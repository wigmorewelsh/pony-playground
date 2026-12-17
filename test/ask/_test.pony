use "pony_test"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestAskInlineCallbackMutatesCallerCache)
    test(_TestAskOneClientHandlesDifferentReplyTypes)
    test(_TestAskRequestResponseRegistersOnlyOnce)
    test(_TestAskReplySuccessWins)
    test(_TestAskReplyFailure)
    test(_TestAskRejectsUnknownOutcome)

    test.property(_PropertyAskRepliesMatchRequests)
