use "pony_test"

actor Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestIVarReadersReceiveFilledValue)
    test(_TestIVarFilledConstructor)
    test(_TestIVarRejectsSecondFill)
    test.property(_PropertyIVarReadersReceiveSameValue)
