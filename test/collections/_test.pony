use "pony_test"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestBoundedRingBufferCapacity)
    test(_TestBoundedRingBufferFIFO)
    test(_TestBoundedRingBufferWraparound)
    test.property(_PropertyBoundedRingBufferMatchesQueue)
