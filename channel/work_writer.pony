"""
A bounded work queue with separate read and write capabilities.
"""

use "collections"
use "promises"

actor WorkChannel[A: Any #share, R: Any #share]
  """
  Stores shared work items in a bounded FIFO queue and delivers them in batches.
  """
  let _capacity: USize
  let _queue: Array[WorkItem[A, R]] = Array[WorkItem[A, R]]
  let _pending_writes: Array[_PendingWrite[A, R]] = Array[_PendingWrite[A, R]]
  let _pending_reads: Array[_PendingRead[A, R]] = Array[_PendingRead[A, R]]
  var _closed: Bool = false

  new create(env: Env, capacity: USize) =>
    _capacity = capacity

  be write(item: A, completion: Promise[R], reply: WorkWriter) =>
    if _closed then
      reply.write_failed("closed")
    elseif _queue.size() < _capacity then
      _queue.push(WorkItem[A, R](item, completion))
      reply.accepted()
      _serve_reads()
    else
      _pending_writes.push(_PendingWrite[A, R](item, completion, reply))
    end

  be read_batch(max_items: USize, reply: WorkReader[A, R]) =>
    if max_items == 0 then
      reply.read_failed("batch size must be greater than zero")
    elseif _queue.size() > 0 then
      reply.batch(_take_batch(max_items))
    elseif _closed then
      reply.closed()
    else
      _pending_reads.push(_PendingRead[A, R](max_items, reply))
    end

  be close() =>
    if not _closed then
      _closed = true
      for pending in _pending_writes.values() do
        pending.reply.write_failed("closed")
      end
      _pending_writes.clear()
      _serve_reads()
    end

  fun tag write_capability(): WorkWrite[A, R] => this

  fun tag read_capability(): WorkRead[A, R] => this

  fun ref _serve_reads() =>
    while (_pending_reads.size() > 0) and (_queue.size() > 0) do
      try
        let pending = _pending_reads.shift()?
        pending.reply.batch(_take_batch(pending.max_items))
      end
    end

    if _closed and (_queue.size() == 0) then
      for pending in _pending_reads.values() do
        pending.reply.closed()
      end
      _pending_reads.clear()
    end

  fun ref _take_batch(max_items: USize): Array[WorkItem[A, R]] iso^ =>
    var result: Array[WorkItem[A, R]] iso = Array[WorkItem[A, R]]
    while (result.size() < max_items) and (_queue.size() > 0) do
      try result.push(_queue.shift()?) end
    end

    while (_pending_writes.size() > 0) and (_queue.size() < _capacity) do
      try
        let pending = _pending_writes.shift()?
        _queue.push(WorkItem[A, R](pending.item, pending.completion))
        pending.reply.accepted()
      end
    end
    consume result

class val WorkItem[A: Any #share, R: Any #share]
  """
  A shared input paired with the promise completed by its worker.
  """
  let input: A
  let completion: Promise[R]

  new val create(input': A, completion': Promise[R]) =>
    input = input'
    completion = completion'

class val _PendingWrite[A: Any #share, R: Any #share]
  """
  A write waiting for space in the channel buffer.
  """
  let item: A
  let completion: Promise[R]
  let reply: WorkWriter

  new val create(item': A, completion': Promise[R], reply': WorkWriter) =>
    item = item'
    completion = completion'
    reply = reply'

class val _PendingRead[A: Any #share, R: Any #share]
  """
  A batch read waiting for work to become available.
  """
  let max_items: USize
  let reply: WorkReader[A, R]

  new val create(max_items': USize, reply': WorkReader[A, R]) =>
    max_items = max_items'
    reply = reply'

interface tag WorkWrite[A: Any #share, R: Any #share]
  """
  The write-only capability for a work channel. Writes carry completion
  promises and wait when the buffer is full. Closing rejects queued writes
  and drains admitted items.
  """
  be write(item: A, completion: Promise[R], reply: WorkWriter)
  be close()

interface tag WorkRead[A: Any #share, R: Any #share]
  """
  The read-only capability for a work channel. A read requests up to
  `max_items` queued work items.
  """
  be read_batch(max_items: USize, reply: WorkReader[A, R])

interface tag WorkReader[A: Any #share, R: Any #share]
  """
  Receives batch results, invalid-read rejections, and drained notifications.
  """
  be batch(items: Array[WorkItem[A, R]] val)
  be read_failed(reason: String val)
  be closed()

interface tag WorkWriter
  """
  Receives responses to write requests, including acceptance and rejection.
  """
  be accepted()
  be write_failed(reason: String val)
