use "pony_test"
use "promises"
use channel_package = "../../channel"

class iso _TestChannelFIFO is UnitTest
  fun name(): String => "channel fifo batch delivery"

  fun apply(h: TestHelper) =>
    // Checks three writes are accepted and the reader receives them in FIFO order.
    h.long_test(2_000_000_000)
    h.expect_action("writes accepted")
    h.expect_action("batch received")
    let channel = channel_package.Channel[String val, String val](4)
    let writes = _TestChannelFIFOWritesAccepted(h, 3)
    channel.write("one", Promise[String val], writes)
    channel.write("two", Promise[String val], writes)
    channel.write("three", Promise[String val], writes)
    channel.read_batch(3, _TestChannelFIFOExpectBatch(h, ["one"; "two"; "three"], "batch received"))

class iso _TestChannelFullWrite is UnitTest
  fun name(): String => "channel rejects writes when its buffer is full"

  fun apply(h: TestHelper) =>
    // Checks full-write rejection and that the queued item remains readable.
    h.long_test(2_000_000_000)
    h.expect_action("full write rejected")
    let channel = channel_package.Channel[String val, String val](1)
    channel.write("queued", Promise[String val], _TestChannelFullWriteIgnoreWriteReply)
    channel.write("rejected", Promise[String val], _TestChannelFullWriteExpectFailure(h))
    channel.read_batch(1, _TestChannelFullWriteIgnoreBatch[String val, String val])

class iso _TestChannelInvalidCapacity is UnitTest
  fun name(): String => "channel normalizes zero capacity"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("write accepted")
    let channel = channel_package.Channel[String val, String val](0)
    channel.write(
          "accepted",
          Promise[String val],
          _TestChannelInvalidCapacityExpectAccepted(h))

class iso _TestChannelCloseDrain is UnitTest
  fun name(): String => "channel close drains queued items"

  fun apply(h: TestHelper) =>
    // Checks queued work remains readable after close.
    h.long_test(2_000_000_000)
    h.expect_action("queued item drained")
    let channel = channel_package.Channel[String val, String val](4)
    channel.write("queued", Promise[String val], _TestChannelCloseDrainIgnoreWriteReply)
    channel.close()
    channel.read_batch(1, _TestChannelCloseDrainExpectBatch(h, ["queued"], "queued item drained"))

class iso _TestChannelCloseRejectsWrites is UnitTest
  fun name(): String => "channel rejects writes after close"

  fun apply(h: TestHelper) =>
    // Checks closure rejects writes with the closed error rather than accepting them.
    h.long_test(2_000_000_000)
    h.expect_action("closed write rejected")
    let channel = channel_package.Channel[String val, String val](1)
    channel.close()
    channel.write(
          "rejected",
          Promise[String val],
          _TestChannelCloseRejectsWritesExpectFailure(h))

class iso _TestChannelInvalidBatchSize is UnitTest
  fun name(): String => "channel rejects zero batch size"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("invalid batch size rejected")
    let channel = channel_package.Channel[String val, String val](1)
    channel.read_batch(0, _TestChannelInvalidBatchSizeExpectFailure(h))

actor _TestChannelFIFOWritesAccepted is channel_package.ChannelWriteHandler
  let _h: TestHelper
  let _expected: USize
  var _received: USize = 0

  new create(h: TestHelper, expected: USize) =>
    _h = h
    _expected = expected

  be accepted() =>
    _received = _received + 1
    if _received == _expected then
      _h.complete_action("writes accepted")
    elseif _received > _expected then
      _h.fail("received too many write acknowledgements")
    end

  be write_failed(reason: channel_package.ChannelWriteError) =>
    _h.fail("unexpected write failure")

actor _TestChannelFIFOExpectBatch is channel_package.ChannelReadHandler[String val, String val]
  let _h: TestHelper
  let _expected: Array[String val] val
  let _action: String val

  new create(
    h: TestHelper,
    expected: Array[String val] val,
    action: String val)
  =>
    _h = h
    _expected = expected
    _action = action

  be batch(items: Array[channel_package.ChannelItem[String val, String val]] val) =>
    _h.assert_eq[USize](_expected.size(), items.size())
    var index: USize = 0
    for item in items.values() do
      try
        _h.assert_eq[String val](_expected(index)?, item.input)
        item.completion(item.input)
      else
        _h.fail("batch item missing from expected FIFO sequence")
      end
      index = index + 1
    end
    _h.complete_action(_action)

  be read_failed(reason: channel_package.ChannelReadError) =>
    _h.fail("unexpected read failure")

  be closed() =>
    _h.fail("unexpected close notification")

actor _TestChannelFullWriteIgnoreWriteReply is channel_package.ChannelWriteHandler
  be accepted() => None

  be write_failed(reason: channel_package.ChannelWriteError) => None

actor _TestChannelFullWriteIgnoreBatch[A: Any #share, R: Any #share]
  is channel_package.ChannelReadHandler[A, R]
  be batch(items: Array[channel_package.ChannelItem[A, R]] val) => None

  be read_failed(reason: channel_package.ChannelReadError) => None

  be closed() => None

actor _TestChannelFullWriteExpectFailure is channel_package.ChannelWriteHandler
  let _h: TestHelper

  new create(h: TestHelper) =>
    _h = h

  be accepted() =>
    _h.fail("full write was accepted")

  be write_failed(reason: channel_package.ChannelWriteError) =>
    match reason
    | channel_package.ChannelWriteErrorFull =>
      _h.complete_action("full write rejected")
    else
      _h.fail("full write returned wrong error")
    end

actor _TestChannelInvalidCapacityExpectAccepted is channel_package.ChannelWriteHandler
  let _h: TestHelper

  new create(h: TestHelper) =>
    _h = h

  be accepted() =>
    _h.complete_action("write accepted")

  be write_failed(reason: channel_package.ChannelWriteError) =>
    _h.fail("unexpected write failure")

actor _TestChannelCloseDrainIgnoreWriteReply is channel_package.ChannelWriteHandler
  be accepted() => None

  be write_failed(reason: channel_package.ChannelWriteError) => None

actor _TestChannelCloseDrainExpectBatch is channel_package.ChannelReadHandler[String val, String val]
  let _h: TestHelper
  let _expected: Array[String val] val
  let _action: String val

  new create(
    h: TestHelper,
    expected: Array[String val] val,
    action: String val)
  =>
    _h = h
    _expected = expected
    _action = action

  be batch(items: Array[channel_package.ChannelItem[String val, String val]] val) =>
    _h.assert_eq[USize](_expected.size(), items.size())
    try
      _h.assert_eq[String val](_expected(0)?, items(0)?.input)
      items(0)?.completion(items(0)?.input)
    else
      _h.fail("queued item missing after close")
    end
    _h.complete_action(_action)

  be read_failed(reason: channel_package.ChannelReadError) =>
    _h.fail("unexpected read failure")

  be closed() =>
    _h.fail("queued item was discarded on close")

actor _TestChannelCloseRejectsWritesExpectFailure is channel_package.ChannelWriteHandler
  let _h: TestHelper

  new create(h: TestHelper) =>
    _h = h

  be accepted() =>
    _h.fail("write to closed channel was accepted")

  be write_failed(reason: channel_package.ChannelWriteError) =>
    match reason
    | channel_package.ChannelWriteErrorClosed =>
      _h.complete_action("closed write rejected")
    else
      _h.fail("closed write returned wrong error")
    end

actor _TestChannelInvalidBatchSizeExpectFailure
  is channel_package.ChannelReadHandler[String val, String val]
  let _h: TestHelper

  new create(h: TestHelper) =>
    _h = h

  be batch(items: Array[channel_package.ChannelItem[String val, String val]] val) =>
    _h.fail("invalid batch request returned items")

  be read_failed(reason: channel_package.ChannelReadError) =>
    match reason
    | channel_package.ChannelReadErrorInvalidBatchSize =>
      _h.complete_action("invalid batch size rejected")
    end

  be closed() =>
    _h.fail("invalid batch request returned closed")


class iso _TestChannelStressDeliversEachItemExactlyOnce is UnitTest
  fun name(): String => "channel distributes each item to one of several workers"

  fun apply(h: TestHelper) =>
    h.long_test(30_000_000_000)
    h.expect_action("stress items delivered")
    let channel = channel_package.Channel[U64, U64](64)
    let received = _StressReceived(h, 20_000)
    _StressPublisher(channel, 20_000, 4, received).start()

actor _StressReceived is channel_package.ChannelWriteHandler
  let _h: TestHelper
  let _seen: Array[Bool] = Array[Bool]
  var _remaining: U64

  new create(h: TestHelper, count: U64) =>
    _h = h
    _remaining = count
    var i: U64 = 0
    while i < count do
      _seen.push(false)
      i = i + 1
    end

  be accepted() => None

  be write_failed(reason: channel_package.ChannelWriteError) =>
    _h.fail("stress write failed")

  be item_done(value: U64) =>
    try
      if _seen(value.usize())? then
        _h.fail("stress item delivered more than once: " + value.string())
      else
        _seen(value.usize())? = true
        if _remaining > 0 then _remaining = _remaining - 1 end
        if _remaining == 0 then _h.complete_action("stress items delivered") end
      end
    else
      _h.fail("stress item outside input range: " + value.string())
    end

  be fail(message: String val) =>
    _h.fail(message)

actor _StressPublisher is channel_package.ChannelWriteHandler
  let _channel: channel_package.Channel[U64, U64]
  let _count: U64
  let _received: _StressReceived
  let _worker_count: USize
  var _next_write: U64 = 0

  new create(
    channel: channel_package.Channel[U64, U64],
    count: U64,
    workers: USize,
    received: _StressReceived)
  =>
    _channel = channel
    _count = count
    _received = received
    _worker_count = workers

  be start() =>
    _start_workers()
    _write_next()

  be accepted() =>
    _write_next()

  be write_failed(reason: channel_package.ChannelWriteError) =>
    match reason
    | channel_package.ChannelWriteErrorFull =>
      _write_next()
    else
      _received.fail("stress write failed")
    end

  fun ref _write_next() =>
    if _next_write < _count then
      _channel.write(_next_write, Promise[U64], this)
      _next_write = _next_write + 1
    else
      _channel.close()
    end

  fun ref _start_workers() =>
    var i: USize = 0
    while i < _worker_count do
      _StressWorker(_channel, _received).start()
      i = i + 1
    end

actor _StressWorker is channel_package.ChannelReadHandler[U64, U64]
  let _channel: channel_package.ChannelReader[U64, U64]
  let _received: _StressReceived

  new create(
    channel: channel_package.ChannelReader[U64, U64],
    received: _StressReceived)
  =>
    _channel = channel
    _received = received

  be start() =>
    _channel.read_batch(64, this)

  be batch(items: Array[channel_package.ChannelItem[U64, U64]] val) =>
    for item in items.values() do
      item.completion(item.input)
      _received.item_done(item.input)
    end
    _channel.read_batch(64, this)

  be read_failed(reason: channel_package.ChannelReadError) =>
    _received.fail("stress read failed")

  be closed() => None
