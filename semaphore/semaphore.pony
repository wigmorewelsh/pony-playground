actor Semaphore
  var _permits: USize
  let _waiters: Array[SemaphoreAcquireHandler tag] =
    Array[SemaphoreAcquireHandler tag]

  new create(permits: USize) =>
    _permits = permits

  be acquire(reply: SemaphoreAcquireHandler tag) =>
    if _permits > 0 then
      _permits = _permits - 1
      reply.acquired()
    else
      _waiters.push(reply)
    end

  be try_acquire(reply: SemaphoreTryAcquireHandler tag) =>
    if _permits > 0 then
      _permits = _permits - 1
      reply.acquired()
    else
      reply.unavailable()
    end

  be release() =>
    try
      _waiters.shift()?.acquired()
    else
      _permits = _permits + 1
    end

interface tag SemaphoreAcquireHandler
  be acquired()

interface tag SemaphoreTryAcquireHandler
  be acquired()
  be unavailable()
