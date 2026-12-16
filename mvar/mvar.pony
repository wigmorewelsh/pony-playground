primitive _MVarEmpty

class val _MVarFull[A: Any #share]
  let value: A

  new val create(value': A) =>
    value = value'

class val _PendingMVarPut[A: Any #share]
  let value: A
  let reply: MVarPutHandler

  new val create(value': A, reply': MVarPutHandler) =>
    value = value'
    reply = reply'

actor MVar[A: Any #share]
  var _value: (_MVarEmpty | _MVarFull[A]) = _MVarEmpty
  let _readers: Array[MVarReadHandler[A] tag] =
    Array[MVarReadHandler[A] tag]
  let _takers: Array[MVarTakeHandler[A] tag] =
    Array[MVarTakeHandler[A] tag]
  let _pending_puts: Array[_PendingMVarPut[A]] =
    Array[_PendingMVarPut[A]]

  new create() =>
    None

  new filled(value: A) =>
    _value = _MVarFull[A](value)

  be put(value: A, reply: MVarPutHandler) =>
    match _value
    | _MVarEmpty =>
      _publish_to_readers(value)
      try
        _takers.shift()?.taken(value)
      else
        _value = _MVarFull[A](value)
      end
      reply.put_completed()
    | let _: _MVarFull[A] =>
      _pending_puts.push(_PendingMVarPut[A](value, reply))
    end

  be take(reply: MVarTakeHandler[A] tag) =>
    match _value
    | _MVarEmpty => _takers.push(reply)
    | let full: _MVarFull[A] =>
      _value = _MVarEmpty
      reply.taken(full.value)
      _promote_pending_put()
    end

  be read(reply: MVarReadHandler[A] tag) =>
    match _value
    | _MVarEmpty => _readers.push(reply)
    | let full: _MVarFull[A] => reply.observed(full.value)
    end

  fun ref _publish_to_readers(value: A) =>
    for reader in _readers.values() do
      reader.observed(value)
    end
    _readers.clear()

  fun ref _promote_pending_put() =>
    try
      let pending = _pending_puts.shift()?
      _publish_to_readers(pending.value)
      try
        _takers.shift()?.taken(pending.value)
      else
        _value = _MVarFull[A](pending.value)
      end
      pending.reply.put_completed()
    end

interface tag MVarPutHandler
  be put_completed()

interface tag MVarTakeHandler[A: Any #share]
  be taken(value: A)

interface tag MVarReadHandler[A: Any #share]
  be observed(value: A)
