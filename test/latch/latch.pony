use "pony_test"
use latch_package = "../../latch"

class iso _TestLatchReleasesWaitingCallers is UnitTest
  fun name(): String => "latch releases all waiting callers when count reaches zero"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("first waiter released")
    h.expect_action("second waiter released")
    let latch = latch_package.Latch(2)
    latch.await(_LatchExpectReleased(h, "first waiter released"))
    latch.await(_LatchExpectReleased(h, "second waiter released"))
    latch.count_down()
    latch.count_down()

class iso _TestLatchZeroCountReleasesImmediately is UnitTest
  fun name(): String => "latch created with zero count immediately releases awaiters"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("zero count waiter released")
    let latch = latch_package.Latch(0)
    latch.await(_LatchExpectReleased(h, "zero count waiter released"))

class iso _TestLatchReleasesLateAwaiters is UnitTest
  fun name(): String => "latch releases late awaiters after already opened"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("first waiter released")
    h.expect_action("late waiter released")
    let latch = latch_package.Latch(1)
    let first = _LatchTriggerLateAwait(h, latch)
    latch.await(first)
    latch.count_down()

class iso _TestLatchIgnoresExtraCountDowns is UnitTest
  fun name(): String => "latch ignores extra count_down calls after reaching zero"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("waiter released after extra count_downs")
    let latch = latch_package.Latch(1)
    latch.count_down()
    latch.count_down()
    latch.count_down()
    latch.await(_LatchExpectReleased(h, "waiter released after extra count_downs"))

class iso _PropertyLatchReleasesAllAwaiters
  is Property[(USize, USize)]
  fun name(): String => "latch/property/all awaiters release after count_down calls"

  fun gen(): Generator[(USize, USize)] =>
    Generators.usize(0, 16).flat_map[(USize, USize)](
      {(count: USize): Generator[(USize, USize)] =>
        let selected_count = count
        Generators.usize(1, 16).map[(USize, USize)](
          {(waiter_count: USize): (USize, USize) =>
            (selected_count, waiter_count)
          })
      })

  fun ref property(arg1: (USize, USize), ph: PropertyHelper) =>
    (let count, let waiter_count) = arg1
    ph.long_test(30_000_000_000)
    ph.expect_action("latch property complete")
    let latch = latch_package.Latch(count)
    let completion = _LatchPropertyCompletion(ph, waiter_count)
    var i: USize = 0
    while i < waiter_count do
      latch.await(completion)
      i = i + 1
    end
    var j: USize = 0
    while j < count do
      latch.count_down()
      j = j + 1
    end

actor _LatchExpectReleased is latch_package.LatchAwaitHandler
  let _h: TestHelper
  let _action: String val

  new create(h: TestHelper, action: String val) =>
    _h = h
    _action = action

  be released() => _h.complete_action(_action)

actor _LatchTriggerLateAwait is latch_package.LatchAwaitHandler
  let _h: TestHelper
  let _latch: latch_package.Latch

  new create(h: TestHelper, latch: latch_package.Latch) =>
    _h = h
    _latch = latch

  be released() =>
    _h.complete_action("first waiter released")
    _latch.await(_LatchExpectReleased(_h, "late waiter released"))

actor _LatchPropertyCompletion is latch_package.LatchAwaitHandler
  let _ph: PropertyHelper
  let _waiter_count: USize
  var _released: USize = 0

  new create(ph: PropertyHelper, waiter_count: USize) =>
    _ph = ph
    _waiter_count = waiter_count

  be released() =>
    _released = _released + 1
    if _released == _waiter_count then
      _ph.complete_action("latch property complete")
    elseif _released > _waiter_count then
      _ph.fail("latch released more times than expected")
    end
