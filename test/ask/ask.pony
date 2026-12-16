use "collections"
use "pony_test"
use "time"
use ask_package = "../../ask"

class iso _TestAskReplySuccessWins is UnitTest
  fun name(): String => "ask client handles only the first server reply"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("server reply received by caller")
    let caller = _AskSuccessClient(h, 42, "server reply received by caller")
    caller.request(_AskSuccessServer(42, "late failure"))

class iso _TestAskReplyFailure is UnitTest
  fun name(): String => "ask client receives the server's typed failure"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("ask failure received")
    let caller = _AskFailureClient(h, "unavailable", "ask failure received")
    caller.request(_AskFailureServer("unavailable"))

class iso _TestAskReplyWinsBeforeTimeout is UnitTest
  fun name(): String => "ask server reply wins before timeout"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("reply received before timeout")
    let caller = _AskSuccessClient(h, 17, "reply received before timeout")
    caller.request_with_timeout(
      _AskSuccessServer(17, "late failure"), Timers, 1_000_000_000)

class iso _TestAskTimeout is UnitTest
  fun name(): String => "ask client receives timeout when server does not reply"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("ask timed out")
    let caller = _AskTimeoutClient(h, "ask timed out")
    caller.request(_AskSilentServer, Timers, 1_000_000)

class iso _PropertyAskRepliesMatchRequests
  is Property[Array[USize] val]
  fun name(): String => "ask/property/out-of-order replies reach the matching callbacks"

  fun gen(): Generator[Array[USize] val] =>
    Generators.array_of[USize](Generators.usize(0, 1000)
      where from = 1, to = 16)
      .map[Array[USize] val](
        {(values: Array[USize] ref): Array[USize] val =>
          recover val values.clone() end
        })

  fun ref property(expected: Array[USize] val, ph: PropertyHelper) =>
    ph.long_test(30_000_000_000)
    ph.expect_action("ask property complete")
    let caller = _AskPropertyClient(ph, expected)
    caller.request(_AskPropertyServer(expected.size()))

actor _AskSuccessServer
  let _value: U64
  let _late_failure: String val

  new create(value: U64, late_failure: String val) =>
    _value = value
    _late_failure = late_failure

  be request(
    reply_to: ask_package.AskReplyTo[U64, String val] tag,
    id: ask_package.AskId)
  =>
    reply_to.reply(id, ask_package.AskSuccess[U64](_value))
    reply_to.reply(id, ask_package.AskFailure[String val](_late_failure))
    reply_to.reply(id, ask_package.AskSuccess[U64](_value + 1))

actor _AskFailureServer
  let _reason: String val

  new create(reason: String val) =>
    _reason = reason

  be request(
    reply_to: ask_package.AskReplyTo[U64, String val] tag,
    id: ask_package.AskId)
  =>
    reply_to.reply(id, ask_package.AskFailure[String val](_reason))

actor _AskSilentServer
  new create() => None

  be request(
    reply_to: ask_package.AskReplyTo[U64, String val] tag,
    id: ask_package.AskId)
  =>
    None

class val _AskPropertyRequest
  let reply_to: ask_package.AskReplyTo[USize, String val] tag
  let id: ask_package.AskId
  let value: USize

  new val create(
    reply_to': ask_package.AskReplyTo[USize, String val] tag,
    id': ask_package.AskId,
    value': USize)
  =>
    reply_to = reply_to'
    id = id'
    value = value'

actor _AskPropertyServer
  let _expected_requests: USize
  var _requests: Array[_AskPropertyRequest val] = Array[_AskPropertyRequest val]

  new create(expected_requests: USize) =>
    _expected_requests = expected_requests

  be request(
    reply_to: ask_package.AskReplyTo[USize, String val] tag,
    id: ask_package.AskId,
    value: USize)
  =>
    _requests.push(_AskPropertyRequest(reply_to, id, value))
    if _requests.size() == _expected_requests then
      var i = _requests.size()
      while i > 0 do
        i = i - 1
        try
          let pending_request = _requests(i)?
          pending_request.reply_to.reply(
            pending_request.id,
            ask_package.AskSuccess[USize](pending_request.value))
          pending_request.reply_to.reply(
            pending_request.id,
            ask_package.AskFailure[String val]("late failure"))
        else
          None
        end
      end
    end

actor _AskSuccessClient
  let _h: TestHelper
  let _expected: U64
  let _action: String val
  let _asks: ask_package.AskClient[U64, String val]

  new create(h: TestHelper, expected: U64, action: String val) =>
    _h = h
    _expected = expected
    _action = action
    _asks = ask_package.AskClient[U64, String val]

  be request(server: _AskSuccessServer tag) =>
    let h = _h
    let expected = _expected
    let action = _action
    _asks.request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
      .response({(outcome: ask_package.AskOutcome[U64, String val]): None =>
        match outcome
        | let success: ask_package.AskSuccess[U64] =>
          h.assert_eq[U64](expected, success.value)
          h.complete_action(action)
        | let _: ask_package.AskFailure[String val] =>
          h.fail("ask returned failure instead of success")
        | ask_package.AskTimedOut =>
          h.fail("ask timed out instead of succeeding")
        end
      })

  be request_with_timeout(
    server: _AskSuccessServer tag,
    timers: Timers,
    timeout_ns: U64)
  =>
    let h = _h
    let expected = _expected
    let action = _action
    _asks.request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
      .timeout(timers, timeout_ns)
      .response({(outcome: ask_package.AskOutcome[U64, String val]): None =>
        match outcome
        | let success: ask_package.AskSuccess[U64] =>
          h.assert_eq[U64](expected, success.value)
          h.complete_action(action)
        | let _: ask_package.AskFailure[String val] =>
          h.fail("ask returned failure instead of success")
        | ask_package.AskTimedOut =>
          h.fail("ask timed out instead of succeeding")
        end
      })

actor _AskFailureClient
  let _h: TestHelper
  let _expected: String val
  let _action: String val
  let _asks: ask_package.AskClient[U64, String val]

  new create(h: TestHelper, expected: String val, action: String val) =>
    _h = h
    _expected = expected
    _action = action
    _asks = ask_package.AskClient[U64, String val]

  be request(server: _AskFailureServer tag) =>
    let h = _h
    let expected = _expected
    let action = _action
    _asks.request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
      .response({(outcome: ask_package.AskOutcome[U64, String val]): None =>
        match outcome
        | let failure: ask_package.AskFailure[String val] =>
          h.assert_eq[String val](expected, failure.reason)
          h.complete_action(action)
        | let _: ask_package.AskSuccess[U64] =>
          h.fail("ask returned success instead of failure")
        | ask_package.AskTimedOut =>
          h.fail("ask timed out instead of failing")
        end
      })

actor _AskTimeoutClient
  let _h: TestHelper
  let _action: String val
  let _asks: ask_package.AskClient[U64, String val]

  new create(h: TestHelper, action: String val) =>
    _h = h
    _action = action
    _asks = ask_package.AskClient[U64, String val]

  be request(server: _AskSilentServer tag, timers: Timers, timeout_ns: U64) =>
    let h = _h
    let action = _action
    _asks.request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
      .timeout(timers, timeout_ns)
      .response({(outcome: ask_package.AskOutcome[U64, String val]): None =>
        match outcome
        | ask_package.AskTimedOut => h.complete_action(action)
        | let _: ask_package.AskSuccess[U64] =>
          h.fail("ask succeeded instead of timing out")
        | let _: ask_package.AskFailure[String val] =>
          h.fail("ask failed instead of timing out")
        end
      })

actor _AskPropertyClient
  let _ph: PropertyHelper
  let _expected: Array[USize] val
  let _asks: ask_package.AskClient[USize, String val]
  var _remaining: USize

  new create(ph: PropertyHelper, expected: Array[USize] val) =>
    _ph = ph
    _expected = expected
    _asks = ask_package.AskClient[USize, String val]
    _remaining = expected.size()

  be request(server: _AskPropertyServer tag) =>
    let ph = _ph
    let owner: _AskPropertyClient tag = this
    for expected in _expected.values() do
      _asks.request(
        {(reply_to: ask_package.AskReplyTo[USize, String val] tag,
          id: ask_package.AskId): None =>
          server.request(reply_to, id, expected)
        })
        .response({(outcome: ask_package.AskOutcome[USize, String val]): None =>
          match outcome
          | let success: ask_package.AskSuccess[USize] =>
            ph.assert_eq[USize](expected, success.value)
            owner.received()
          | let _: ask_package.AskFailure[String val] =>
            ph.fail("ask property received a late failure")
          | ask_package.AskTimedOut =>
            ph.fail("ask property timed out")
          end
        })
    end

  be received() =>
    _remaining = _remaining - 1
    if _remaining == 0 then
      _ph.complete_action("ask property complete")
    end
