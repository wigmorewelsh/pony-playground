use "pony_test"
use "promises"
use channel_package = "../../channel"

class iso _PropertyChannelCapacityAndBatching
  is Property[(USize, USize, Array[USize] val)]
  fun name(): String => "channel/property/capacity and batch sizes preserve FIFO delivery"

  fun gen(): Generator[(USize, USize, Array[USize] val)] =>
    Generators.usize(1, 16).flat_map[(USize, USize, Array[USize] val)](
      {(capacity: USize): Generator[(USize, USize, Array[USize] val)] =>
        Generators.usize(1, 64).flat_map[(USize, USize, Array[USize] val)](
          {(item_count: USize): Generator[(USize, USize, Array[USize] val)] =>
            let selected_capacity = capacity
            let selected_count = item_count
            Generators.array_of[USize](Generators.usize(1, 24)
              where from = 1, to = item_count)
              .map[(USize, USize, Array[USize] val)](
                {(batch_sizes: Array[USize] ref):
                  (USize, USize, Array[USize] val) =>
                  (selected_capacity, selected_count, recover val batch_sizes.clone() end)
                })
          })
      })

  fun ref property(
    arg1: (USize, USize, Array[USize] val),
    ph: PropertyHelper)
  =>
    (let capacity, let item_count, let batch_sizes) = arg1
    let channel = channel_package.Channel[USize, USize](capacity)
    let expected = recover val
      let values = Array[USize]
      var i: USize = 0
      while i < item_count do
        values.push(i)
        i = i + 1
      end
      values
    end
    ph.long_test(30_000_000_000)
    ph.expect_action("channel property complete")
    _ChannelPropertyProbe(ph, channel, expected, batch_sizes, capacity).start()

actor _ChannelPropertyProbe is
  (channel_package.ChannelWriteHandler & channel_package.ChannelReadHandler[USize, USize])
  let _ph: PropertyHelper
  let _channel: channel_package.Channel[USize, USize]
  let _expected: Array[USize] val
  let _batch_sizes: Array[USize] val
  let _capacity: USize
  var _accepted: USize = 0
  var _next_write: USize = 0
  var _read: USize = 0
  var _batch_number: USize = 0

  new create(
    ph: PropertyHelper,
    channel: channel_package.Channel[USize, USize],
    expected: Array[USize] val,
    batch_sizes: Array[USize] val,
    capacity: USize)
  =>
    _ph = ph
    _channel = channel
    _expected = expected
    _batch_sizes = batch_sizes
    _capacity = capacity

  be start() =>
    _write_next()
    _read_next()

  be accepted() =>
    _accepted = _accepted + 1
    _write_next()
    _close_if_all_writes_accepted()

  be write_failed(reason: channel_package.ChannelWriteError) =>
    match reason
    | channel_package.ChannelWriteErrorFull => None
    else
      _ph.fail("channel unexpectedly rejected a write")
    end

  be batch(items: Array[channel_package.ChannelItem[USize, USize]] val) =>
    for item in items.values() do
      try
        _ph.assert_eq[USize](_expected(_read)?, item.input)
      else
        _ph.fail("channel returned more items than were written")
      end
      _read = _read + 1
      item.completion(item.input)
    end
    if _read == _expected.size() then
      _channel.read_batch(1, this)
    else
      _write_next()
      _read_next()
    end

  be read_failed(reason: channel_package.ChannelReadError) =>
    match reason
    | channel_package.ChannelReadErrorInvalidBatchSize => _ph.fail("property generated an invalid batch size")
    end

  be closed() =>
    _ph.assert_eq[USize](_expected.size(), _accepted)
    _ph.assert_eq[USize](_expected.size(), _read)
    _ph.complete_action("channel property complete")

  fun ref _write_next() =>
    if (_next_write < _expected.size()) and
      ((_next_write - _read) < _capacity)
    then
      _channel.write(_next_write, Promise[USize], this)
      _next_write = _next_write + 1
    end

  fun ref _close_if_all_writes_accepted() =>
    if _accepted == _expected.size() then _channel.close() end

  be _read_next() =>
    let batch_size = try
      _batch_sizes(_batch_number % _batch_sizes.size())?
    else
      1
    end
    _batch_number = _batch_number + 1
    _channel.read_batch(batch_size, this)
