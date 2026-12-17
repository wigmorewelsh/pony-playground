actor Latch
  var _remaining: USize
  let _waiters: Array[LatchAwaitHandler tag] =
    Array[LatchAwaitHandler tag]

  new create(count: USize) =>
    _remaining = count

  be count_down() =>
    if _remaining > 0 then
      _remaining = _remaining - 1
      if _remaining == 0 then
        for waiter in _waiters.values() do
          waiter.released()
        end
        _waiters.clear()
      end
    end

  be await(reply: LatchAwaitHandler tag) =>
    if _remaining == 0 then
      reply.released()
    else
      _waiters.push(reply)
    end

interface tag LatchAwaitHandler
  be released()
