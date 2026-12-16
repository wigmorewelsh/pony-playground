use "pony_test"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestAskInlineCallbackMutatesCallerCache)
    test(_TestAskMultipleTypedClientsRouteByIdentity)
    test(_TestAskRequestResponseRegistersOnlyOnce)
    test(_TestAskReplySuccessWins)
    test(_TestAskReplyFailure)
    test(_TestAskReplyWinsBeforeTimeout)
    test(_TestAskTimeout)
    test(_TestAskLateReplyAfterTimeout)
    test(_TestAskRejectsUnknownOutcome)
    test(_TestAskRejectsUnregisteredClient)

    test.property(_PropertyAskRepliesMatchRequests)
