use "pony_test"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestBarrierReleasesAllParties)
    test(_TestBarrierResetsAcrossPhases)
    test(_TestBarrierOnePartyReleasesImmediately)
    test(_TestBarrierZeroPartiesReleasesImmediately)
    test.property(_PropertyBarrierMultipleGenerations)
