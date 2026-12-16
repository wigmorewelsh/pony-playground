use "pony_test"
use "promises"
use work_channel = "../channel"

actor \nodoc\ Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestChannelFIFO)
    test(_TestChannelPendingWrite)
    test(_TestChannelCloseDrain)
    test(_TestChannelInvalidBatchSize)
    test(_TestChannelStress)

class iso _TestChannelFIFO is UnitTest
  fun name(): String => "channel fifo batch delivery"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("finished")
    let channel = work_channel.WorkChannel[String val, String val](h.env, 4)
    let observer = _ChannelObserver(h, 3, 3, false)
    channel.write("one", Promise[String val], observer)
    channel.write("two", Promise[String val], observer)
    channel.write("three", Promise[String val], observer)
    channel.read_batch(3, observer)

class iso _TestChannelPendingWrite is UnitTest
  fun name(): String => "channel waits for buffer capacity"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("finished")
    let channel = work_channel.WorkChannel[String val, String val](h.env, 1)
    let observer = _ChannelObserver(h, 2, 2, false, "first")
    channel.write("first", Promise[String val], observer)
    channel.write("second", Promise[String val], observer)
    channel.read_batch(1, observer)
    channel.read_batch(1, observer)

class iso _TestChannelCloseDrain is UnitTest
  fun name(): String => "channel close drains queued items"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("finished")
    let channel = work_channel.WorkChannel[String val, String val](h.env, 4)
    let observer = _ChannelObserver(h, 1, 1, true, "queued")
    channel.write("queued", Promise[String val], observer)
    channel.close()
    channel.read_batch(1, observer)
    channel.read_batch(1, observer)

class iso _TestChannelInvalidBatchSize is UnitTest
  fun name(): String => "channel rejects zero batch size"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("finished")
    let channel = work_channel.WorkChannel[String val, String val](h.env, 1)
    let observer = _ChannelObserver(h, 0, 0, false)
    channel.read_batch(0, observer)

class iso _TestChannelStress is UnitTest
  fun name(): String => "channel stress with competing workers"

  fun apply(h: TestHelper) =>
    h.long_test(30_000_000_000)
    h.expect_action("stress complete")
    let channel = work_channel.WorkChannel[U64, U64](h.env, 64)
    let stress = _StressCoordinator(h, channel, 20_000, 4)
    stress.start()

actor _ChannelObserver is
  (work_channel.WorkWriter & work_channel.WorkReader[String val, String val])
  let _h: TestHelper
  let _expected_writes: USize
  let _expected_items: USize
  let _expect_close: Bool
  let _expected_first: String val
  var _accepted: USize = 0
  var _items: USize = 0
  var _closed: Bool = false
  var _finished: Bool = false

  new create(
    h: TestHelper,
    expected_writes: USize,
    expected_items: USize,
    expect_close: Bool,
    expected_first: String val = "one")
  =>
    _h = h
    _expected_writes = expected_writes
    _expected_items = expected_items
    _expect_close = expect_close
    _expected_first = expected_first

  be accepted() =>
    _accepted = _accepted + 1
    _finish_if_ready()

  be write_failed(reason: String val) =>
    _h.fail("unexpected write error: " + reason)

  be batch(items: Array[work_channel.WorkItem[String val, String val]] val) =>
    _items = _items + items.size()
    if _expected_items == 3 then
      try
        _h.assert_eq[String val]("one", items(0)?.input)
        _h.assert_eq[String val]("two", items(1)?.input)
        _h.assert_eq[String val]("three", items(2)?.input)
      else
        _h.fail("FIFO batch did not contain three values")
      end
    elseif _expected_items > 0 then
      try
        if _items == 1 then
          _h.assert_eq[String val](_expected_first, items(0)?.input)
        else
          _h.assert_eq[String val]("second", items(0)?.input)
        end
      else
        _h.fail("batch item missing")
      end
    end
    _finish_if_ready()

  be read_failed(reason: String val) =>
    if reason == "batch size must be greater than zero" then
      _finished = true
      _h.complete_action("finished")
    else
      _h.fail("unexpected read error: " + reason)
    end

  be closed() =>
    _closed = true
    _finish_if_ready()

  fun ref _finish_if_ready() =>
    if not _finished and (_accepted == _expected_writes) and
      (_items == _expected_items) and (_closed == _expect_close)
    then
      _finished = true
      _h.complete_action("finished")
    end

actor _StressCoordinator is work_channel.WorkWriter
  let _h: TestHelper
  let _channel: work_channel.WorkChannel[U64, U64]
  let _count: U64
  let _worker_count: USize
  var _writes_left: U64
  var _remaining: U64
  var _completed: U64 = 0
  var _sum: U64 = 0
  var _workers_closed: USize = 0
  var _finished: Bool = false

  new create(
    h: TestHelper,
    channel: work_channel.WorkChannel[U64, U64],
    count: U64,
    workers: USize)
  =>
    _h = h
    _channel = channel
    _count = count
    _worker_count = workers
    _writes_left = count
    _remaining = count

  be start() =>
    var i: U64 = 0
    while i < _count do
      _channel.write(i, Promise[U64], this)
      i = i + 1
    end
    var worker_index: USize = 0
    while worker_index < _worker_count do
      let worker = _StressWorker(_channel.read_capability(), this)
      worker.start()
      worker_index = worker_index + 1
    end

  be accepted() =>
    if _writes_left > 0 then
      _writes_left = _writes_left - 1
      if _writes_left == 0 then
        _channel.close()
      end
    end

  be write_failed(reason: String val) =>
    _h.fail("stress write failed: " + reason)

  be item_done(value: U64) =>
    _completed = _completed + 1
    _sum = _sum + value
    if _remaining > 0 then
      _remaining = _remaining - 1
    end
    if _remaining == 0 then
      let expected_sum = (_count * (_count - 1)) / 2
      _h.assert_eq[U64](_count, _completed)
      _h.assert_eq[U64](expected_sum, _sum)
    end
    _finish_if_ready()

  be worker_closed() =>
    _workers_closed = _workers_closed + 1
    _finish_if_ready()

  be stress_failed(message: String val) =>
    _h.fail(message)

  fun ref _finish_if_ready() =>
    if not _finished and (_remaining == 0) and
      (_workers_closed == _worker_count)
    then
      _finished = true
      _h.complete_action("stress complete")
    end

actor _StressWorker is work_channel.WorkReader[U64, U64]
  let _channel: work_channel.WorkRead[U64, U64]
  let _coordinator: _StressCoordinator
  var _done: Bool = false

  new create(
    channel: work_channel.WorkRead[U64, U64],
    coordinator: _StressCoordinator)
  =>
    _channel = channel
    _coordinator = coordinator

  be start() =>
    _channel.read_batch(64, this)

  be batch(items: Array[work_channel.WorkItem[U64, U64]] val) =>
    for item in items.values() do
      item.completion(item.input)
      _coordinator.item_done(item.input)
    end
    _channel.read_batch(64, this)

  be read_failed(reason: String val) =>
    _coordinator.stress_failed("stress read failed: " + reason)

  be closed() =>
    if not _done then
      _done = true
      _coordinator.worker_closed()
    end
