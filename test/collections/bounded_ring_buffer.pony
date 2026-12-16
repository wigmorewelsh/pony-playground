use "pony_test"
use bounded_ring_buffer = "../../collections"

class iso _TestBoundedRingBufferCapacity is UnitTest
  fun name(): String => "bounded ring buffer rejects pushes while full"

  fun apply(h: TestHelper) =>
    // Checks successful pushes, the full state, rejection of an extra push, and unchanged size.
    let buffer = bounded_ring_buffer.BoundedRingBuffer[U64](2)
    h.assert_eq[Bool](true, buffer.push(1))
    h.assert_eq[Bool](true, buffer.push(2))
    h.assert_eq[Bool](true, buffer.is_full())
    h.assert_eq[Bool](false, buffer.push(3))
    h.assert_eq[USize](2, buffer.size())
    h.complete(true)

class iso _TestBoundedRingBufferFIFO is UnitTest
  fun name(): String => "bounded ring buffer preserves FIFO order"

  fun apply(h: TestHelper) =>
    // Checks FIFO values and the empty state after draining.
    let buffer = bounded_ring_buffer.BoundedRingBuffer[U64](3)
    buffer.push(10)
    buffer.push(20)
    buffer.push(30)
    try
      h.assert_eq[U64](10, buffer.pop()?)
      h.assert_eq[U64](20, buffer.pop()?)
      h.assert_eq[U64](30, buffer.pop()?)
    else
      h.fail("expected buffered values")
    end
    h.assert_eq[Bool](true, buffer.is_empty())
    h.complete(true)

class iso _TestBoundedRingBufferWraparound is UnitTest
  fun name(): String => "bounded ring buffer wraps without losing FIFO order"

  fun apply(h: TestHelper) =>
    // Checks FIFO order before and after the head wraps around the backing storage.
    let buffer = bounded_ring_buffer.BoundedRingBuffer[U64](3)
    buffer.push(1)
    buffer.push(2)
    buffer.push(3)
    try
      h.assert_eq[U64](1, buffer.pop()?)
      h.assert_eq[U64](2, buffer.pop()?)
    else
      h.fail("expected initial values")
    end
    buffer.push(4)
    buffer.push(5)
    try
      h.assert_eq[U64](3, buffer.pop()?)
      h.assert_eq[U64](4, buffer.pop()?)
      h.assert_eq[U64](5, buffer.pop()?)
    else
      h.fail("expected values in FIFO order after wraparound")
    end
    h.complete(true)

class iso _PropertyBoundedRingBufferMatchesQueue
  is Property[(USize, Array[(Bool, USize)] val)]
  fun name(): String => "bounded-ring-buffer/matches FIFO model"

  fun gen(): Generator[(USize, Array[(Bool, USize)] val)] =>
    Generators.usize(1, 16).flat_map[(USize, Array[(Bool, USize)] val)](
      {(capacity: USize): Generator[(USize, Array[(Bool, USize)] val)] =>
        Generators.array_of[(Bool, USize)](
          Generators.zip2[Bool, USize](
            Generators.bool(), Generators.usize())
          where from = 0, to = 200)
          .map[(USize, Array[(Bool, USize)] val)](
            {(operations: Array[(Bool, USize)] ref):
              (USize, Array[(Bool, USize)] val) =>
              (capacity, recover val operations.clone() end)
            })
      })

  fun ref property(
    arg1: (USize, Array[(Bool, USize)] val),
    ph: PropertyHelper)
  =>
    // Checks push results, popped FIFO values, size after each operation, and the final drained state.
    (let capacity, let operations) = arg1
    if capacity == 0 then
      ph.assert_true(true, "zero capacity is outside the valid input domain")
      return
    end
    let buffer = bounded_ring_buffer.BoundedRingBuffer[U64](capacity)
    let model: Array[U64] = Array[U64]

    for operation in operations.values() do
      (let push, let value) = operation
      if push then
        let expected = model.size() < capacity
        ph.assert_eq[Bool](expected, buffer.push(value.u64()))
        if expected then model.push(value.u64()) end
      elseif model.size() == 0 then
        ph.assert_true(buffer.is_empty(), "empty model means empty buffer")
      else
        try
          ph.assert_eq[U64](model.shift()?, buffer.pop()?)
        else
          ph.fail("model and buffer should both contain an item")
        end
      end
      ph.assert_eq[USize](model.size(), buffer.size())
    end

    while model.size() > 0 do
      try
        ph.assert_eq[U64](model.shift()?, buffer.pop()?)
      else
        ph.fail("model and buffer should drain in the same order")
      end
    end
    ph.assert_true(buffer.is_empty(), "buffer is empty after draining")
