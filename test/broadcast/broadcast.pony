use "pony_test"
use broadcast_package = "../../broadcast"

class iso _TestBroadcastFanOut is UnitTest
  fun name(): String => "broadcast sends each message to every subscriber"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("first subscriber received message")
    h.expect_action("second subscriber received message")
    let broadcast = broadcast_package.Broadcast[U64]
    broadcast.subscribe(_BroadcastExpectValue(h, 42, "first subscriber received message"))
    broadcast.subscribe(_BroadcastExpectValue(h, 42, "second subscriber received message"))
    broadcast.publish(42)

class iso _TestBroadcastLateSubscriber is UnitTest
  fun name(): String => "broadcast does not replay messages to late subscribers"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("late subscriber received only future message")
    let broadcast = broadcast_package.Broadcast[U64]
    broadcast.publish(1)
    broadcast.subscribe(
      _BroadcastExpectValue(h, 2, "late subscriber received only future message"))
    broadcast.publish(2)

class iso _TestBroadcastUnsubscribe is UnitTest
  fun name(): String => "broadcast stops sending messages after unsubscribe"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("subscriber received message before unsubscribe")
    let broadcast = broadcast_package.Broadcast[U64]
    let subscriber = _BroadcastExpectValue(
      h, 1, "subscriber received message before unsubscribe")
    broadcast.subscribe(subscriber)
    broadcast.publish(1)
    broadcast.unsubscribe(subscriber)
    broadcast.publish(2)

class iso _PropertyBroadcastFanOut
  is Property[(USize, Array[USize] val)]
  fun name(): String => "broadcast/property/all subscribers receive each message in order"

  fun gen(): Generator[(USize, Array[USize] val)] =>
    Generators.usize(1, 8).flat_map[(USize, Array[USize] val)](
      {(subscriber_count: USize): Generator[(USize, Array[USize] val)] =>
        let selected_subscriber_count = subscriber_count
        Generators.array_of[USize](Generators.usize(0, 100)
          where from = 1, to = 32)
          .map[(USize, Array[USize] val)](
            {(messages: Array[USize] ref): (USize, Array[USize] val) =>
              (selected_subscriber_count, recover val messages.clone() end)
            })
      })

  fun ref property(arg1: (USize, Array[USize] val), ph: PropertyHelper) =>
    (let subscriber_count, let messages) = arg1
    ph.long_test(30_000_000_000)
    ph.expect_action("broadcast property complete")
    let broadcast = broadcast_package.Broadcast[USize]
    let completion = _BroadcastPropertyCompletion(ph, subscriber_count)
    var subscriber_index: USize = 0
    while subscriber_index < subscriber_count do
      broadcast.subscribe(
        _BroadcastPropertySubscriber(ph, completion, messages))
      subscriber_index = subscriber_index + 1
    end
    for message in messages.values() do
      broadcast.publish(message)
    end
    broadcast.publish(101)

actor _BroadcastPropertyCompletion
  let _ph: PropertyHelper
  var _remaining: USize

  new create(ph: PropertyHelper, subscriber_count: USize) =>
    _ph = ph
    _remaining = subscriber_count

  be subscriber_complete() =>
    _remaining = _remaining - 1
    if _remaining == 0 then
      _ph.complete_action("broadcast property complete")
    end

actor _BroadcastPropertySubscriber
  is broadcast_package.BroadcastSubscriber[USize]
  let _ph: PropertyHelper
  let _completion: _BroadcastPropertyCompletion tag
  let _expected: Array[USize] val
  var _next: USize = 0
  var _finished: Bool = false

  new create(
    ph: PropertyHelper,
    completion: _BroadcastPropertyCompletion tag,
    expected: Array[USize] val)
  =>
    _ph = ph
    _completion = completion
    _expected = expected

  be receive(value: USize) =>
    if _finished then
      _ph.fail("subscriber received a message after the end marker")
    elseif value == 101 then
      _finished = true
      _ph.assert_eq[USize](_expected.size(), _next)
      _completion.subscriber_complete()
    elseif _next >= _expected.size() then
      _ph.fail("subscriber received more messages than published")
    else
      try
        _ph.assert_eq[USize](_expected(_next)?, value)
      else
        _ph.fail("expected broadcast message is missing")
      end
      _next = _next + 1
    end

actor _BroadcastExpectValue is broadcast_package.BroadcastSubscriber[U64]
  let _h: TestHelper
  let _expected: U64
  let _action: String val

  new create(h: TestHelper, expected: U64, action: String val) =>
    _h = h
    _expected = expected
    _action = action

  be receive(value: U64) =>
    _h.assert_eq[U64](_expected, value)
    _h.complete_action(_action)
