use "pony_test"
use barrier_package = "../../barrier"

class iso _TestBarrierReleasesAllParties is UnitTest
  fun name(): String => "barrier releases all waiting parties once the required count arrives"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("first party released")
    h.expect_action("second party released")
    h.expect_action("third party released")
    let barrier = barrier_package.Barrier(3)
    barrier.arrive(_BarrierExpectReleased(h, "first party released"))
    barrier.arrive(_BarrierExpectReleased(h, "second party released"))
    barrier.arrive(_BarrierExpectReleased(h, "third party released"))

class iso _TestBarrierResetsAcrossPhases is UnitTest
  fun name(): String => "barrier resets and supports multiple cyclic phases"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("phase 1 complete")
    h.expect_action("phase 2 complete")
    let barrier = barrier_package.Barrier(2)
    _BarrierPhaseProbe(h, barrier).start()

class iso _TestBarrierOnePartyReleasesImmediately is UnitTest
  fun name(): String => "barrier with one party releases each arrival immediately"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("first arrival released")
    h.expect_action("second arrival released")
    let barrier = barrier_package.Barrier(1)
    barrier.arrive(_BarrierExpectReleased(h, "first arrival released"))
    barrier.arrive(_BarrierExpectReleased(h, "second arrival released"))

class iso _TestBarrierZeroPartiesReleasesImmediately is UnitTest
  fun name(): String => "barrier with zero parties releases arrivals immediately"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("zero party arrival released")
    let barrier = barrier_package.Barrier(0)
    barrier.arrive(_BarrierExpectReleased(h, "zero party arrival released"))

class iso _PropertyBarrierMultipleGenerations
  is Property[(USize, USize)]
  fun name(): String => "barrier/property/releases all parties across multiple generations"

  fun gen(): Generator[(USize, USize)] =>
    Generators.usize(1, 8).flat_map[(USize, USize)](
      {(parties: USize): Generator[(USize, USize)] =>
        let selected_parties = parties
        Generators.usize(1, 5).map[(USize, USize)](
          {(generations: USize): (USize, USize) =>
            (selected_parties, generations)
          })
      })

  fun ref property(arg1: (USize, USize), ph: PropertyHelper) =>
    (let parties, let generations) = arg1
    ph.long_test(30_000_000_000)
    ph.expect_action("barrier property complete")
    let barrier = barrier_package.Barrier(parties)
    let total = parties * generations
    let completion = _BarrierPropertyCompletion(ph, total)
    var i: USize = 0
    while i < total do
      barrier.arrive(completion)
      i = i + 1
    end

actor _BarrierExpectReleased is barrier_package.BarrierArriveHandler
  let _h: TestHelper
  let _action: String val

  new create(h: TestHelper, action: String val) =>
    _h = h
    _action = action

  be released() => _h.complete_action(_action)

actor _BarrierPhaseProbe is barrier_package.BarrierArriveHandler
  let _h: TestHelper
  let _barrier: barrier_package.Barrier
  var _phase: USize = 1
  var _arrived_in_phase: USize = 0

  new create(h: TestHelper, barrier: barrier_package.Barrier) =>
    _h = h
    _barrier = barrier

  be start() =>
    _barrier.arrive(this)
    _barrier.arrive(this)

  be released() =>
    _arrived_in_phase = _arrived_in_phase + 1
    if _arrived_in_phase == 2 then
      if _phase == 1 then
        _h.complete_action("phase 1 complete")
        _phase = 2
        _arrived_in_phase = 0
        _barrier.arrive(this)
        _barrier.arrive(this)
      elseif _phase == 2 then
        _h.complete_action("phase 2 complete")
      else
        _h.fail("unexpected phase")
      end
    end

actor _BarrierPropertyCompletion is barrier_package.BarrierArriveHandler
  let _ph: PropertyHelper
  let _expected: USize
  var _released: USize = 0

  new create(ph: PropertyHelper, expected: USize) =>
    _ph = ph
    _expected = expected

  be released() =>
    _released = _released + 1
    if _released == _expected then
      _ph.complete_action("barrier property complete")
    elseif _released > _expected then
      _ph.fail("barrier released more times than expected")
    end
