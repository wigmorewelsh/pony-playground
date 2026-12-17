use "collections"
use "pony_test"
use blackboard_package = "../../blackboard"

class iso _TestBlackboardPostAndRead is UnitTest
  fun name(): String => "blackboard serves posted entries to later readers and try_read"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("read observed value")
    h.expect_action("try_read observed value")
    let bb = blackboard_package.Blackboard[String, U64]
    bb.post("alpha", 42)
    bb.read("alpha", _BlackboardExpectObserved(h, 42, "read observed value"))
    bb.try_read("alpha", _BlackboardExpectTryObserved(h, 42, "try_read observed value"))

class iso _TestBlackboardWakesWaitingKeyReaders is UnitTest
  fun name(): String => "blackboard wakes waiting key readers when matching key is posted"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("first waiter observed")
    h.expect_action("second waiter observed")
    let bb = blackboard_package.Blackboard[String, U64]
    bb.read("job", _BlackboardExpectObserved(h, 7, "first waiter observed"))
    bb.read("job", _BlackboardExpectObserved(h, 7, "second waiter observed"))
    bb.post("other", 99)
    bb.post("job", 7)

class iso _TestBlackboardOverwritesExistingKey is UnitTest
  fun name(): String => "blackboard overwrites existing key and serves updated value to later readers"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("updated value observed")
    let bb = blackboard_package.Blackboard[String, U64]
    bb.post("version", 1)
    bb.post("version", 2)
    bb.read("version", _BlackboardExpectObserved(h, 2, "updated value observed"))

class iso _TestBlackboardTryReadMissingAndRemoved is UnitTest
  fun name(): String => "blackboard try_read reports missing for absent or removed keys"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("absent key missing")
    h.expect_action("removed key missing")
    let bb = blackboard_package.Blackboard[String, U64]
    bb.try_read("missing", _BlackboardExpectMissing(h, "absent key missing"))
    bb.post("temp", 10)
    bb.remove("temp")
    bb.try_read("temp", _BlackboardExpectMissing(h, "removed key missing"))

class iso _TestBlackboardWaitWhere is UnitTest
  fun name(): String => "blackboard wait_where matches existing entry or waits for matching post"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("matched existing entry")
    h.expect_action("matched future entry")
    let bb = blackboard_package.Blackboard[String, U64]
    bb.post("ready", 10)
    bb.wait_where(
      {(k: String, v: U64): Bool => (k == "ready") and (v >= 10) },
      _BlackboardExpectMatched(h, "ready", 10, "matched existing entry"))
    bb.wait_where(
      {(k: String, v: U64): Bool => v > 50 },
      _BlackboardExpectMatched(h, "high", 75, "matched future entry"))
    bb.post("low", 20)
    bb.post("high", 75)

class iso _TestBlackboardWatchCurrentAndUpdates is UnitTest
  fun name(): String => "blackboard watch receives current value and subsequent updates"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("watch received initial and updates")
    let bb = blackboard_package.Blackboard[String, U64]
    let expected: Array[U64] val = recover val [1; 2; 3] end
    let watcher = _BlackboardSequenceWatcher(
      h,
      expected,
      "watch received initial and updates")
    bb.post("config", 1)
    bb.watch("config", watcher)
    bb.post("config", 2)
    bb.post("config", 3)

class iso _TestBlackboardWatchAbsentKey is UnitTest
  fun name(): String => "blackboard watch receives future posts when key starts absent"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("watch received future posts")
    let bb = blackboard_package.Blackboard[String, U64]
    let expected: Array[U64] val = recover val [10; 20] end
    let watcher = _BlackboardSequenceWatcher(
      h,
      expected,
      "watch received future posts")
    bb.watch("flag", watcher)
    bb.post("other", 99)
    bb.post("flag", 10)
    bb.post("flag", 20)

class iso _TestBlackboardUnwatchStopsUpdates is UnitTest
  fun name(): String => "blackboard unwatch stops delivering further updates"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("watcher stopped after unwatch")
    let bb = blackboard_package.Blackboard[String, U64]
    let watcher = _BlackboardUnwatchProbe(h, bb)
    bb.post("rate", 1)
    bb.watch("rate", watcher)
    bb.post("rate", 2)
    bb.unwatch("rate", watcher)
    bb.post("rate", 3)
    bb.read("done", _BlackboardExpectObserved(h, 1, "watcher stopped after unwatch"))
    bb.post("done", 1)

class iso _TestBlackboardSnapshotReturnsCurrentEntries is UnitTest
  fun name(): String => "blackboard snapshot returns current entries as an immutable map"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("empty snapshot received")
    h.expect_action("populated snapshot received")
    let bb = blackboard_package.Blackboard[String, U64]
    bb.snapshot(_BlackboardExpectEmptySnapshot(h, "empty snapshot received"))
    bb.post("a", 1)
    bb.post("b", 2)
    bb.post("a", 10)
    bb.remove("b")
    bb.post("c", 3)
    bb.snapshot(_BlackboardExpectPopulatedSnapshot(h, "populated snapshot received"))
    bb.post("d", 4)

class iso _PropertyBlackboardKeyWaitersReceivePostedValue
  is Property[(USize, USize, USize)]
  fun name(): String => "blackboard/property/all waiting readers receive the posted value for their key"

  fun gen(): Generator[(USize, USize, USize)] =>
    Generators.usize(0, 10).flat_map[(USize, USize, USize)](
      {(key: USize): Generator[(USize, USize, USize)] =>
        let selected_key = key
        Generators.usize(1, 8).flat_map[(USize, USize, USize)](
          {(waiter_count: USize): Generator[(USize, USize, USize)] =>
            let selected_key' = selected_key
            let selected_waiters = waiter_count
            Generators.usize(0, 1000).map[(USize, USize, USize)](
              {(value: USize): (USize, USize, USize) =>
                (selected_key', selected_waiters, value)
              })
          })
      })

  fun ref property(arg1: (USize, USize, USize), ph: PropertyHelper) =>
    (let key, let waiter_count, let value) = arg1
    ph.long_test(30_000_000_000)
    ph.expect_action("blackboard property complete")
    let bb = blackboard_package.Blackboard[USize, USize]
    let completion = _BlackboardPropertyCompletion(ph, value, waiter_count)
    var i: USize = 0
    while i < waiter_count do
      bb.read(key, completion)
      i = i + 1
    end
    bb.post(key + 1, value + 1)
    bb.post(key, value)

actor _BlackboardExpectObserved is blackboard_package.BlackboardReadHandler[U64]
  let _h: TestHelper
  let _expected: U64
  let _action: String val

  new create(h: TestHelper, expected: U64, action: String val) =>
    _h = h
    _expected = expected
    _action = action

  be observed(value: U64) =>
    _h.assert_eq[U64](_expected, value)
    _h.complete_action(_action)

actor _BlackboardExpectTryObserved is blackboard_package.BlackboardTryReadHandler[U64]
  let _h: TestHelper
  let _expected: U64
  let _action: String val

  new create(h: TestHelper, expected: U64, action: String val) =>
    _h = h
    _expected = expected
    _action = action

  be observed(value: U64) =>
    _h.assert_eq[U64](_expected, value)
    _h.complete_action(_action)

  be missing() =>
    _h.fail("expected value to be present")

actor _BlackboardExpectMissing is blackboard_package.BlackboardTryReadHandler[U64]
  let _h: TestHelper
  let _action: String val

  new create(h: TestHelper, action: String val) =>
    _h = h
    _action = action

  be observed(value: U64) =>
    _h.fail("expected key to be missing")

  be missing() =>
    _h.complete_action(_action)

actor _BlackboardExpectMatched is blackboard_package.BlackboardMatchHandler[String, U64]
  let _h: TestHelper
  let _expected_key: String
  let _expected_value: U64
  let _action: String val

  new create(
    h: TestHelper,
    expected_key: String,
    expected_value: U64,
    action: String val)
  =>
    _h = h
    _expected_key = expected_key
    _expected_value = expected_value
    _action = action

  be matched(key: String, value: U64) =>
    _h.assert_eq[String](_expected_key, key)
    _h.assert_eq[U64](_expected_value, value)
    _h.complete_action(_action)

actor _BlackboardPropertyCompletion is blackboard_package.BlackboardReadHandler[USize]
  let _ph: PropertyHelper
  let _expected: USize
  let _waiter_count: USize
  var _observed: USize = 0

  new create(ph: PropertyHelper, expected: USize, waiter_count: USize) =>
    _ph = ph
    _expected = expected
    _waiter_count = waiter_count

  be observed(value: USize) =>
    _ph.assert_eq[USize](_expected, value)
    _observed = _observed + 1
    if _observed == _waiter_count then
      _ph.complete_action("blackboard property complete")
    elseif _observed > _waiter_count then
      _ph.fail("blackboard notified more waiters than expected")
    end

actor _BlackboardSequenceWatcher is blackboard_package.BlackboardReadHandler[U64]
  let _h: TestHelper
  let _expected: Array[U64] val
  let _action: String val
  var _index: USize = 0

  new create(h: TestHelper, expected: Array[U64] val, action: String val) =>
    _h = h
    _expected = expected
    _action = action

  be observed(value: U64) =>
    try
      _h.assert_eq[U64](_expected(_index)?, value)
      _index = _index + 1
      if _index == _expected.size() then
        _h.complete_action(_action)
      end
    else
      _h.fail("watcher received more updates than expected")
    end

actor _BlackboardUnwatchProbe is blackboard_package.BlackboardReadHandler[U64]
  let _h: TestHelper
  let _bb: blackboard_package.Blackboard[String, U64]
  var _count: USize = 0

  new create(h: TestHelper, bb: blackboard_package.Blackboard[String, U64]) =>
    _h = h
    _bb = bb

  be observed(value: U64) =>
    _count = _count + 1
    if _count > 2 then
      _h.fail("watcher received update after unwatch")
    end

actor _BlackboardExpectEmptySnapshot
  is blackboard_package.BlackboardSnapshotHandler[String, U64]
  let _h: TestHelper
  let _action: String val

  new create(h: TestHelper, action: String val) =>
    _h = h
    _action = action

  be snapshot(entries: Map[String, U64] val) =>
    _h.assert_eq[USize](0, entries.size())
    _h.complete_action(_action)

actor _BlackboardExpectPopulatedSnapshot
  is blackboard_package.BlackboardSnapshotHandler[String, U64]
  let _h: TestHelper
  let _action: String val

  new create(h: TestHelper, action: String val) =>
    _h = h
    _action = action

  be snapshot(entries: Map[String, U64] val) =>
    _h.assert_eq[USize](2, entries.size())
    try
      _h.assert_eq[U64](10, entries("a")?)
      _h.assert_eq[U64](3, entries("c")?)
    else
      _h.fail("snapshot missing expected entries")
    end
    _h.assert_false(entries.contains("b"))
    _h.assert_false(entries.contains("d"))
    _h.complete_action(_action)
