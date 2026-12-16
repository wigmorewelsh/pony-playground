use "pony_test"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestAskReplySuccessWins)
    test(_TestAskReplyFailure)
    test(_TestAskReplyWinsBeforeTimeout)
    test(_TestAskTimeout)

    test.property(_PropertyAskRepliesMatchRequests)
