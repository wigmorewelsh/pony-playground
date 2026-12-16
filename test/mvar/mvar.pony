use "pony_test"
use mvar_package = "../../mvar"

class iso _TestMVarPutAndTake is UnitTest
  fun name(): String => "mvar accepts a put and returns it to a taker"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("value taken")
    h.expect_action("put completed")
    let mvar = mvar_package.MVar[U64]
    mvar.put(42, _MVarExpectStored(h, "put completed"))
    mvar.take(_MVarExpectTaken(h, 42, "value taken"))

class iso _TestMVarTakeWaitsForPut is UnitTest
  fun name(): String => "mvar wakes a waiting taker when a value is put"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("waiting taker received value")
    h.expect_action("put completed after handoff")
    let mvar = mvar_package.MVar[U64]
    mvar.take(_MVarExpectTaken(h, 9, "waiting taker received value"))
    mvar.put(9, _MVarExpectStored(h, "put completed after handoff"))

class iso _TestMVarWaitingReaderAndTakerShareDirectHandoff is UnitTest
  fun name(): String => "mvar wakes a reader and hands the value to a waiting taker"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("reader observed handed-off value")
    h.expect_action("taker consumed handed-off value")
    h.expect_action("handoff put completed")
    h.expect_action("next put completed")
    h.expect_action("next value taken")
    let mvar = mvar_package.MVar[U64]
    mvar.read(_MVarExpectObserved(h, 11, "reader observed handed-off value"))
    mvar.take(_MVarExpectTaken(h, 11, "taker consumed handed-off value"))
    mvar.put(11, _MVarExpectStored(h, "handoff put completed"))
    mvar.put(12, _MVarExpectStored(h, "next put completed"))
    mvar.take(_MVarExpectTaken(h, 12, "next value taken"))

class iso _TestMVarPutWaitsForEmptySlot is UnitTest
  fun name(): String => "mvar queues a put until its current value is taken"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("first value taken")
    h.expect_action("queued value stored")
    h.expect_action("queued value taken")
    let mvar = mvar_package.MVar[U64].filled(1)
    mvar.put(2, _MVarExpectStored(h, "queued value stored"))
    mvar.take(_MVarExpectTaken(h, 1, "first value taken"))
    mvar.take(_MVarExpectTaken(h, 2, "queued value taken"))

class iso _TestMVarReadWaitsForPut is UnitTest
  fun name(): String => "mvar wakes waiting readers when a value is put"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("waiting reader observed value")
    h.expect_action("put completed after read")
    h.expect_action("observed value remains available")
    let mvar = mvar_package.MVar[U64]
    mvar.read(_MVarExpectObserved(h, 11, "waiting reader observed value"))
    mvar.put(11, _MVarExpectStored(h, "put completed after read"))
    mvar.take(_MVarExpectTaken(h, 11, "observed value remains available"))

class iso _TestMVarReadDoesNotConsume is UnitTest
  fun name(): String => "mvar read observes without consuming the value"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("value observed")
    h.expect_action("same value taken")
    let mvar = mvar_package.MVar[U64].filled(5)
    mvar.read(_MVarExpectObserved(h, 5, "value observed"))
    mvar.take(_MVarExpectTaken(h, 5, "same value taken"))

class iso _PropertyMVarPreservesPutOrder
  is Property[Array[USize] val]
  fun name(): String => "mvar/property/queued puts are taken in order"

  fun gen(): Generator[Array[USize] val] =>
    Generators.array_of[USize](Generators.usize(0, 1000)
      where from = 1, to = 32)
      .map[Array[USize] val](
        {(values: Array[USize] ref): Array[USize] val =>
          recover val values.clone() end
        })

  fun ref property(expected: Array[USize] val, ph: PropertyHelper) =>
    ph.long_test(30_000_000_000)
    ph.expect_action("mvar property complete")
    let mvar = mvar_package.MVar[USize]
    _MVarPropertyProbe(ph, mvar, expected).start()

actor _MVarExpectStored is mvar_package.MVarPutHandler
  let _h: TestHelper
  let _action: String val

  new create(h: TestHelper, action: String val) =>
    _h = h
    _action = action

  be put_completed() => _h.complete_action(_action)

actor _MVarExpectTaken is mvar_package.MVarTakeHandler[U64]
  let _h: TestHelper
  let _expected: U64
  let _action: String val

  new create(h: TestHelper, expected: U64, action: String val) =>
    _h = h
    _expected = expected
    _action = action

  be taken(actual: U64) =>
    _h.assert_eq[U64](_expected, actual)
    _h.complete_action(_action)

actor _MVarExpectObserved is mvar_package.MVarReadHandler[U64]
  let _h: TestHelper
  let _expected: U64
  let _action: String val

  new create(h: TestHelper, expected: U64, action: String val) =>
    _h = h
    _expected = expected
    _action = action

  be observed(actual: U64) =>
    _h.assert_eq[U64](_expected, actual)
    _h.complete_action(_action)

actor _MVarPropertyProbe is
  (mvar_package.MVarPutHandler & mvar_package.MVarTakeHandler[USize])
  let _ph: PropertyHelper
  let _mvar: mvar_package.MVar[USize]
  let _expected: Array[USize] val
  var _puts_completed: USize = 0
  var _taken: USize = 0

  new create(
    ph: PropertyHelper,
    mvar: mvar_package.MVar[USize],
    expected: Array[USize] val)
  =>
    _ph = ph
    _mvar = mvar
    _expected = expected

  be start() =>
    for value in _expected.values() do
      _mvar.put(value, this)
    end
    for _ in _expected.values() do
      _mvar.take(this)
    end

  be put_completed() =>
    _puts_completed = _puts_completed + 1
    _complete_if_ready()

  be taken(actual: USize) =>
    try
      _ph.assert_eq[USize](_expected(_taken)?, actual)
    else
      _ph.fail("mvar returned more values than were put")
    end
    _taken = _taken + 1
    _complete_if_ready()

  fun ref _complete_if_ready() =>
    if (_puts_completed == _expected.size()) and (_taken == _expected.size()) then
      _ph.complete_action("mvar property complete")
    end
