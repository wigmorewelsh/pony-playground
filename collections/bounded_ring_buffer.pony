"""
A fixed-capacity FIFO ring buffer. Push fails when the buffer is full.
"""

class ref BoundedRingBuffer[A: Any #share]
  let _storage: Array[(A | None)]
  let _capacity: USize
  var _head: USize = 0
  var _size: USize = 0

  new create(capacity': USize) =>
    _capacity = capacity'
    _storage = Array[(A | None)]
    var i: USize = 0
    while i < _capacity do
      _storage.push(None)
      i = i + 1
    end

  fun size(): USize => _size

  fun capacity(): USize => _capacity

  fun is_empty(): Bool => _size == 0

  fun is_full(): Bool => _size == _capacity

  fun ref push(value: A): Bool =>
    if is_full() then
      false
    else
      try
        _storage((_head + _size) % _capacity)? = value
        _size = _size + 1
        true
      else
        false
      end
    end

  fun ref pop(): A ? =>
    if is_empty() then error end
    let result = _storage(_head)? as A
    _storage(_head)? = None
    _head = (_head + 1) % _capacity
    _size = _size - 1
    result
