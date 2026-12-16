use "pony_test"
use ivar_package = "../../ivar"

class iso _TestIVarReadersReceiveFilledValue is UnitTest
  fun name(): String => "ivar wakes all waiting readers with the filled value"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("first reader received value")
    h.expect_action("second reader received value")
    h.expect_action("ivar filled")
    let ivar = ivar_package.IVar[U64]
    ivar.read(_IVarExpectValue(h, 42, "first reader received value"))
    ivar.read(_IVarExpectValue(h, 42, "second reader received value"))
    ivar.fill(42, _IVarExpectFilled(h, "ivar filled"))

class iso _TestIVarFilledConstructor is UnitTest
  fun name(): String => "ivar filled constructor serves later readers"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("prefilled value received")
    let ivar = ivar_package.IVar[U64].filled(7)
    ivar.read(_IVarExpectValue(h, 7, "prefilled value received"))

class iso _TestIVarRejectsSecondFill is UnitTest
  fun name(): String => "ivar rejects a second fill and preserves its first value"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("first fill accepted")
    h.expect_action("second fill rejected")
    h.expect_action("first value preserved")
    let ivar = ivar_package.IVar[U64]
    let fill_reply = _IVarDuplicateFillReply(h)
    ivar.fill(10, fill_reply)
    ivar.fill(20, fill_reply)
    ivar.read(_IVarExpectValue(h, 10, "first value preserved"))

class iso _PropertyIVarReadersReceiveSameValue
  is Property[(USize, USize)]
  fun name(): String => "ivar/property/all readers receive the single filled value"

  fun gen(): Generator[(USize, USize)] =>
    Generators.usize(1, 8).flat_map[(USize, USize)](
      {(reader_count: USize): Generator[(USize, USize)] =>
        let selected_reader_count = reader_count
        Generators.usize(0, 1000).map[(USize, USize)](
          {(value: USize): (USize, USize) =>
            (selected_reader_count, value)
          })
      })

  fun ref property(arg1: (USize, USize), ph: PropertyHelper) =>
    (let reader_count, let value) = arg1
    ph.long_test(30_000_000_000)
    ph.expect_action("ivar property complete")
    let ivar = ivar_package.IVar[USize]
    let completion = _IVarPropertyCompletion(ph, value, reader_count)
    var i: USize = 0
    while i < reader_count do
      ivar.read(_IVarPropertyReader(completion))
      i = i + 1
    end
    ivar.fill(value, completion)

actor _IVarExpectValue is ivar_package.IVarReadHandler[U64]
  let _h: TestHelper
  let _expected: U64
  let _action: String val

  new create(h: TestHelper, expected: U64, action: String val) =>
    _h = h
    _expected = expected
    _action = action

  be value(actual: U64) =>
    _h.assert_eq[U64](_expected, actual)
    _h.complete_action(_action)

actor _IVarExpectFilled is ivar_package.IVarFillHandler
  let _h: TestHelper
  let _action: String val

  new create(h: TestHelper, action: String val) =>
    _h = h
    _action = action

  be filled() => _h.complete_action(_action)

  be already_filled() => _h.fail("unexpected duplicate fill")

actor _IVarDuplicateFillReply is ivar_package.IVarFillHandler
  let _h: TestHelper
  var _accepted: Bool = false

  new create(h: TestHelper) =>
    _h = h

  be filled() =>
    if _accepted then
      _h.fail("ivar accepted more than one fill")
    else
      _accepted = true
      _h.complete_action("first fill accepted")
    end

  be already_filled() =>
    if _accepted then
      _h.complete_action("second fill rejected")
    else
      _h.fail("ivar rejected its first fill")
    end

actor _IVarPropertyCompletion is ivar_package.IVarFillHandler
  let _ph: PropertyHelper
  let _expected: USize
  let _reader_count: USize
  var _readers: USize = 0
  var _filled: Bool = false

  new create(ph: PropertyHelper, expected: USize, reader_count: USize) =>
    _ph = ph
    _expected = expected
    _reader_count = reader_count

  be value(actual: USize) =>
    _ph.assert_eq[USize](_expected, actual)
    _readers = _readers + 1
    _complete_if_ready()

  be filled() =>
    _filled = true
    _complete_if_ready()

  be already_filled() => _ph.fail("property ivar rejected its first fill")

  fun ref _complete_if_ready() =>
    if _filled and (_readers == _reader_count) then
      _ph.complete_action("ivar property complete")
    end

actor _IVarPropertyReader is ivar_package.IVarReadHandler[USize]
  let _completion: _IVarPropertyCompletion tag

  new create(completion: _IVarPropertyCompletion tag) =>
    _completion = completion

  be value(actual: USize) => _completion.value(actual)
