use "pony_test"
use semaphore_package = "../../semaphore"

class iso _TestSemaphoreGrantsInitialPermits is UnitTest
  fun name(): String => "semaphore grants permits up to initial count and queues excess acquirers"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("first permit acquired")
    h.expect_action("second permit acquired")
    h.expect_action("third permit acquired after release")
    let sem = semaphore_package.Semaphore(2)
    let first = _SemaphoreReleaseAfterAcquire(h, sem, "first permit acquired")
    let second = _SemaphoreExpectAcquired(h, "second permit acquired")
    let third = _SemaphoreExpectAcquired(h, "third permit acquired after release")
    sem.acquire(first)
    sem.acquire(second)
    sem.acquire(third)

class iso _TestSemaphoreWakesWaitersInFIFOOrder is UnitTest
  fun name(): String => "semaphore wakes waiting acquirers in FIFO order on release"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("all waiters acquired in order")
    let sem = semaphore_package.Semaphore(0)
    let recorder = _SemaphoreOrderRecorder(h, 3)
    sem.acquire(_SemaphoreIndexedAcquirer(recorder, 0))
    sem.acquire(_SemaphoreIndexedAcquirer(recorder, 1))
    sem.acquire(_SemaphoreIndexedAcquirer(recorder, 2))
    sem.release()
    sem.release()
    sem.release()

class iso _TestSemaphoreZeroPermitsBlocksUntilRelease is UnitTest
  fun name(): String => "semaphore created with zero permits blocks acquire until release"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("acquired after release")
    let sem = semaphore_package.Semaphore(0)
    sem.acquire(_SemaphoreExpectAcquired(h, "acquired after release"))
    sem.release()

class iso _TestSemaphoreTryAcquire is UnitTest
  fun name(): String => "semaphore try_acquire succeeds when permits available and reports unavailable when empty"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("first try_acquire succeeded")
    h.expect_action("second try_acquire unavailable")
    h.expect_action("third try_acquire succeeded after release")
    let sem = semaphore_package.Semaphore(1)
    let probe = _SemaphoreTryAcquireProbe(h, sem)
    probe.start()

class iso _PropertySemaphoreRespectsPermitLimit
  is Property[(USize, USize)]
  fun name(): String => "semaphore/property/never exceeds permit limit and wakes all queued acquirers"

  fun gen(): Generator[(USize, USize)] =>
    Generators.usize(1, 6).flat_map[(USize, USize)](
      {(permits: USize): Generator[(USize, USize)] =>
        let selected_permits = permits
        Generators.usize(1, 24).map[(USize, USize)](
          {(acquirers: USize): (USize, USize) =>
            (selected_permits, acquirers)
          })
      })

  fun ref property(arg1: (USize, USize), ph: PropertyHelper) =>
    (let permits, let acquirers) = arg1
    ph.long_test(30_000_000_000)
    ph.expect_action("semaphore property complete")
    let sem = semaphore_package.Semaphore(permits)
    _SemaphorePropertyProbe(ph, sem, permits, acquirers).start()

actor _SemaphoreExpectAcquired is semaphore_package.SemaphoreAcquireHandler
  let _h: TestHelper
  let _action: String val

  new create(h: TestHelper, action: String val) =>
    _h = h
    _action = action

  be acquired() => _h.complete_action(_action)

actor _SemaphoreReleaseAfterAcquire is semaphore_package.SemaphoreAcquireHandler
  let _h: TestHelper
  let _sem: semaphore_package.Semaphore
  let _action: String val

  new create(h: TestHelper, sem: semaphore_package.Semaphore, action: String val) =>
    _h = h
    _sem = sem
    _action = action

  be acquired() =>
    _h.complete_action(_action)
    _sem.release()

actor _SemaphoreOrderRecorder
  let _h: TestHelper
  let _expected_count: USize
  let _observed: Array[USize] = Array[USize]

  new create(h: TestHelper, expected_count: USize) =>
    _h = h
    _expected_count = expected_count

  be record(index: USize) =>
    _observed.push(index)
    if _observed.size() == _expected_count then
      var i: USize = 0
      while i < _expected_count do
        try
          _h.assert_eq[USize](i, _observed(i)?)
        else
          _h.fail("missing recorded index")
        end
        i = i + 1
      end
      _h.complete_action("all waiters acquired in order")
    end

actor _SemaphoreIndexedAcquirer is semaphore_package.SemaphoreAcquireHandler
  let _recorder: _SemaphoreOrderRecorder
  let _index: USize

  new create(recorder: _SemaphoreOrderRecorder, index: USize) =>
    _recorder = recorder
    _index = index

  be acquired() => _recorder.record(_index)

actor _SemaphoreTryAcquireProbe is semaphore_package.SemaphoreTryAcquireHandler
  let _h: TestHelper
  let _sem: semaphore_package.Semaphore
  var _step: USize = 0

  new create(h: TestHelper, sem: semaphore_package.Semaphore) =>
    _h = h
    _sem = sem

  be start() =>
    _sem.try_acquire(this)

  be acquired() =>
    match _step
    | 0 =>
      _step = 1
      _h.complete_action("first try_acquire succeeded")
      _sem.try_acquire(this)
    | 2 =>
      _h.complete_action("third try_acquire succeeded after release")
    else
      _h.fail("unexpected acquired in try_acquire probe")
    end

  be unavailable() =>
    if _step == 1 then
      _step = 2
      _h.complete_action("second try_acquire unavailable")
      _sem.release()
      _sem.try_acquire(this)
    else
      _h.fail("unexpected unavailable in try_acquire probe")
    end

actor _SemaphorePropertyProbe is semaphore_package.SemaphoreAcquireHandler
  let _ph: PropertyHelper
  let _sem: semaphore_package.Semaphore
  let _max_permits: USize
  let _total_acquirers: USize
  var _in_flight: USize = 0
  var _completed: USize = 0

  new create(
    ph: PropertyHelper,
    sem: semaphore_package.Semaphore,
    max_permits: USize,
    total_acquirers: USize)
  =>
    _ph = ph
    _sem = sem
    _max_permits = max_permits
    _total_acquirers = total_acquirers

  be start() =>
    var i: USize = 0
    while i < _total_acquirers do
      _sem.acquire(this)
      i = i + 1
    end

  be acquired() =>
    _in_flight = _in_flight + 1
    if _in_flight > _max_permits then
      _ph.fail("semaphore exceeded max permits")
      return
    end
    _in_flight = _in_flight - 1
    _sem.release()
    _completed = _completed + 1
    if _completed == _total_acquirers then
      _ph.complete_action("semaphore property complete")
    end
