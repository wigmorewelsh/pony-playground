actor Barrier
  let _parties: USize
  let _waiters: Array[BarrierArriveHandler tag] =
    Array[BarrierArriveHandler tag]

  new create(parties: USize) =>
    _parties = parties

  be arrive(reply: BarrierArriveHandler tag) =>
    if _parties == 0 then
      reply.released()
      return
    end
    _waiters.push(reply)
    if _waiters.size() == _parties then
      for waiter in _waiters.values() do
        waiter.released()
      end
      _waiters.clear()
    end

interface tag BarrierArriveHandler
  be released()
