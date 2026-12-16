"""
A bounded work queue with separate read and write capabilities.
"""

use "collections"
use "promises"
use bounded_ring_buffer = "../collections"

actor Channel[A: Any #share, R: Any #share]
  """
  Stores shared work items in a bounded FIFO queue and delivers them in batches.
  """
  let _queue: bounded_ring_buffer.BoundedRingBuffer[ChannelItem[A, R]]
  let _pending_reads: Array[_PendingRead[A, R]] =
    Array[_PendingRead[A, R]]
  var _closed: Bool = false

  new create(capacity: USize) =>
    _queue = bounded_ring_buffer.BoundedRingBuffer[ChannelItem[A, R]](capacity.max(1))

  be write(item: A, completion: Promise[R], reply: ChannelWriteHandler) =>
    if _closed then
      reply.write_failed(ChannelWriteErrorClosed)
    else
      if _queue.push(ChannelItem[A, R](item, completion)) then
        reply.accepted()
        _serve_reads()
      else
        reply.write_failed(ChannelWriteErrorFull)
      end
    end

  be read_batch(max_items: USize, reply: ChannelReadHandler[A, R]) =>
    if max_items == 0 then
      reply.read_failed(ChannelReadErrorInvalidBatchSize)
    elseif not _queue.is_empty() then
      reply.batch(_take_batch(max_items))
    elseif _closed then
      reply.closed()
    else
      _pending_reads.push(_PendingRead[A, R](max_items, reply))
    end

  be close() =>
    if not _closed then
      _closed = true
      _serve_reads()
    end

  fun tag write_capability(): ChannelWriter[A, R] => this

  fun tag read_capability(): ChannelReader[A, R] => this

  fun ref _serve_reads() =>
    while (_pending_reads.size() > 0) and (not _queue.is_empty())
    do
      try
        let pending = _pending_reads.shift()?
        pending.reply.batch(_take_batch(pending.max_items))
      end
    end

    if _closed and _queue.is_empty() then
      while _pending_reads.size() > 0 do
        try _pending_reads.shift()?.reply.closed() end
      end
    end

  fun ref _take_batch(max_items: USize): Array[ChannelItem[A, R]] iso^ =>
    var result: Array[ChannelItem[A, R]] iso = Array[ChannelItem[A, R]]
    while (result.size() < max_items) and (not _queue.is_empty()) do
      try result.push(_queue.pop()?) end
    end
    _serve_reads()
    consume result

class val ChannelItem[A: Any #share, R: Any #share]
  """
  A shared input paired with the promise completed by its worker.
  """
  let input: A
  let completion: Promise[R]

  new val create(input': A, completion': Promise[R]) =>
    input = input'
    completion = completion'


class val _PendingRead[A: Any #share, R: Any #share]
  let max_items: USize
  let reply: ChannelReadHandler[A, R]

  new val create(max_items': USize, reply': ChannelReadHandler[A, R]) =>
    max_items = max_items'
    reply = reply'

interface tag ChannelWriter[A: Any #share, R: Any #share]
  """
  The write-only capability for a channel. Writes are rejected with
  "full" when its bounded buffer is at capacity. Closing rejects later writes
  and allows accepted items to drain.
  """
  be write(item: A, completion: Promise[R], reply: ChannelWriteHandler)
  be close()

interface tag ChannelReader[A: Any #share, R: Any #share]
  """
  The read-only capability for a channel.
  """
  be read_batch(max_items: USize, reply: ChannelReadHandler[A, R])

primitive ChannelReadErrorInvalidBatchSize

primitive ChannelWriteErrorFull

primitive ChannelWriteErrorClosed

type ChannelReadError is ChannelReadErrorInvalidBatchSize

type ChannelWriteError is (ChannelWriteErrorFull | ChannelWriteErrorClosed)

interface tag ChannelReadHandler[A: Any #share, R: Any #share]
  """
  Receives batch results, invalid-read rejections, and drained notifications.
  """
  be batch(items: Array[ChannelItem[A, R]] val)
  be read_failed(reason: ChannelReadError)
  be closed()

interface tag ChannelWriteHandler
  """
  Receives responses to write requests, including acceptance and rejection.
  """
  be accepted()
  be write_failed(reason: ChannelWriteError)
