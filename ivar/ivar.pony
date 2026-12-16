primitive _IVarEmpty

class val _IVarFull[A: Any #share]
  let value: A

  new val create(value': A) =>
    value = value'

actor IVar[A: Any #share]
  var _value: (_IVarEmpty | _IVarFull[A]) = _IVarEmpty
  let _readers: Array[IVarReadHandler[A] tag] =
    Array[IVarReadHandler[A] tag]

  new create() =>
    None

  new filled(value: A) =>
    _value = _IVarFull[A](value)

  be fill(value: A, reply: IVarFillHandler) =>
    match _value
    | _IVarEmpty =>
      _value = _IVarFull[A](value)
      reply.filled()
      for reader in _readers.values() do
        reader.value(value)
      end
      _readers.clear()
    | let _: _IVarFull[A] =>
      reply.already_filled()
    end

  be read(reply: IVarReadHandler[A] tag) =>
    match _value
    | _IVarEmpty => _readers.push(reply)
    | let full: _IVarFull[A] => reply.value(full.value)
    end

interface tag IVarReadHandler[A: Any #share]
  be value(actual: A)

interface tag IVarFillHandler
  be filled()
  be already_filled()
