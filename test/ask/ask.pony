use "collections"
use "pony_test"
use ask_package = "../../ask"

class iso _TestAskInlineCallbackMutatesCallerCache is UnitTest
  fun name(): String => "ask inline callback mutates caller-owned cache"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("ask callback updated caller cache")
    _AskInlineCacheClient(h).request(
      _AskSuccessServer(73, "late failure"))

class iso _TestAskOneClientHandlesDifferentReplyTypes is UnitTest
  fun name(): String => "one ask client handles different reply types"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("U64 Ask request received its reply")
    h.expect_action("profile Ask request received its reply")
    _AskMultipleClient(h).request(
      _AskSuccessServer(41, "late failure"), _AskProfileSuccessServer)

class iso _TestAskRequestResponseRegistersOnlyOnce is UnitTest
  fun name(): String => "ask request rejects a second response registration"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("first ask response callback ran")
    _AskDuplicateResponseClient(h).request(_AskSuccessServer(29, "late failure"))

class iso _TestAskReplySuccessWins is UnitTest
  fun name(): String => "ask client handles only the first server reply"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("server reply received by caller")
    _AskSuccessClient(h, 42, "server reply received by caller")
      .request(_AskSuccessServer(42, "late failure"))

class iso _TestAskReplyFailure is UnitTest
  fun name(): String => "ask client receives the server's typed failure"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("ask failure received")
    _AskFailureClient(h, "unavailable", "ask failure received")
      .request(_AskFailureServer("unavailable"))

class iso _TestAskRejectsUnknownOutcome is UnitTest
  fun name(): String => "ask client rejects an unknown outcome and releases its callback"

  fun apply(h: TestHelper) =>
    h.expect_action("unknown ask outcome rejected")
    _AskInvalidOutcomeClient(h).dispatch_invalid_outcome()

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
    _AskPropertyClient(ph, expected).request(_AskPropertyServer(expected.size()))

class val _AskUnknownOutcome is ask_package.AskOutcomeValue
  new val create() => None

actor _AskInvalidOutcomeClient is ask_package.AskCaller
  let _h: TestHelper
  let _asks: ask_package.AskClient

  new create(h: TestHelper) =>
    _h = h
    _asks = ask_package.AskClient(this)

  fun ref _ask_client(): ask_package.AskClient => _asks

  be dispatch_invalid_outcome() =>
    _asks.request[U64, String val](
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        None
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
        _h.fail("unknown ask outcome invoked the typed callback")
      })
    match _asks.dispatch_outcome(0, _AskUnknownOutcome)
    | ask_package.AskOutcomeUnrecognized => None
    | let _: ask_package.AskDispatchResult =>
      _h.fail("unknown ask outcome was not reported")
    end
    _h.assert_eq[USize](0, _asks.pending_callbacks())
    match _asks.dispatch_outcome(0, ask_package.AskSuccess[U64](42))
    | ask_package.AskCallbackNotPending => None
    | let _: ask_package.AskDispatchResult =>
      _h.fail("completed ask remained registered")
    end
    _h.complete_action("unknown ask outcome rejected")

actor _AskInlineCacheClient is ask_package.AskCaller
  let _h: TestHelper
  let _asks: ask_package.AskClient
  var _cache: U64 = 0

  new create(h: TestHelper) =>
    _h = h
    _asks = ask_package.AskClient(this)

  fun ref _ask_client(): ask_package.AskClient => _asks

  be request(server: _AskSuccessServer tag) =>
    _asks.request[U64, String val](
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
        match outcome
        | let success: ask_package.AskSuccess[U64] =>
          _h.assert_eq[USize](0, _asks.pending_callbacks())
          _cache = success.value
          _h.assert_eq[U64](73, _cache)
          _h.complete_action("ask callback updated caller cache")
        | let _: ask_package.AskFailure[String val] =>
          _h.fail("ask returned failure instead of success")
        end
      })

actor _AskMultipleClient is ask_package.AskCaller
  let _h: TestHelper
  let _asks: ask_package.AskClient

  new create(h: TestHelper) =>
    _h = h
    _asks = ask_package.AskClient(this)

  fun ref _ask_client(): ask_package.AskClient => _asks

  be request(u64_server: _AskSuccessServer tag, profile_server: _AskProfileSuccessServer tag) =>
    _asks.request[U64, String val](
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        u64_server.request(reply_to, id)
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
        match outcome
        | let success: ask_package.AskSuccess[U64] =>
          _h.assert_eq[U64](41, success.value)
          _h.complete_action("U64 Ask request received its reply")
        | let _: ask_package.AskFailure[String val] =>
          _h.fail("U64 ask returned failure")
        end
      })
    _asks.request[_AskProfile, _AskProfileError val](
      {(reply_to: ask_package.AskReplyTo[_AskProfile, _AskProfileError val] tag,
        id: ask_package.AskId): None =>
        profile_server.request(reply_to, id)
      })
      .response({ref (outcome: ask_package.AskOutcome[_AskProfile, _AskProfileError val]): None =>
        match outcome
        | let success: ask_package.AskSuccess[_AskProfile] =>
          _h.assert_eq[USize](91, success.value.id)
          _h.complete_action("profile Ask request received its reply")
        | let _: ask_package.AskFailure[_AskProfileError val] =>
          _h.fail("profile ask returned failure")
        end
      })

actor _AskDuplicateResponseClient is ask_package.AskCaller
  let _h: TestHelper
  let _asks: ask_package.AskClient

  new create(h: TestHelper) =>
    _h = h
    _asks = ask_package.AskClient(this)

  fun ref _ask_client(): ask_package.AskClient => _asks

  be request(server: _AskSuccessServer tag) =>
    let request_builder = _asks.request[U64, String val](
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
    match request_builder.response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
      match outcome
      | let success: ask_package.AskSuccess[U64] =>
        _h.assert_eq[U64](29, success.value)
        _h.assert_eq[USize](0, _asks.pending_callbacks())
        _h.complete_action("first ask response callback ran")
      | let _: ask_package.AskFailure[String val] =>
        _h.fail("first ask callback received failure")
      end
    })
    | ask_package.AskResponseRegistered => None
    | ask_package.AskResponseAlreadyRegistered =>
      _h.fail("first ask response registration was rejected")
    end
    match request_builder.response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
      _h.fail("duplicate ask response callback ran")
    })
    | ask_package.AskResponseRegistered =>
      _h.fail("duplicate ask response registration was accepted")
    | ask_package.AskResponseAlreadyRegistered => None
    end

class val _AskProfile
  let id: USize

  new val create(id': USize) =>
    id = id'

class val _AskProfileError
  let message: String val

  new val create(message': String val) =>
    message = message'

actor _AskProfileSuccessServer
  be request(
    reply_to: ask_package.AskReplyTo[_AskProfile, _AskProfileError val] tag,
    id: ask_package.AskId)
  =>
    reply_to.reply(id, ask_package.AskSuccess[_AskProfile](_AskProfile(91)))
    reply_to.reply(
      id,
      ask_package.AskFailure[_AskProfileError val](_AskProfileError("late")))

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

actor _AskSuccessClient is ask_package.AskCaller
  let _h: TestHelper
  let _expected: U64
  let _action: String val
  let _asks: ask_package.AskClient

  new create(h: TestHelper, expected: U64, action: String val) =>
    _h = h
    _expected = expected
    _action = action
    _asks = ask_package.AskClient(this)

  fun ref _ask_client(): ask_package.AskClient => _asks

  be request(server: _AskSuccessServer tag) =>
    _asks.request[U64, String val](
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
        match outcome
        | let success: ask_package.AskSuccess[U64] =>
          _h.assert_eq[U64](_expected, success.value)
          _h.complete_action(_action)
        | let _: ask_package.AskFailure[String val] =>
          _h.fail("ask returned failure instead of success")
        end
      })

actor _AskFailureClient is ask_package.AskCaller
  let _h: TestHelper
  let _expected: String val
  let _action: String val
  let _asks: ask_package.AskClient

  new create(h: TestHelper, expected: String val, action: String val) =>
    _h = h
    _expected = expected
    _action = action
    _asks = ask_package.AskClient(this)

  fun ref _ask_client(): ask_package.AskClient => _asks

  be request(server: _AskFailureServer tag) =>
    _asks.request[U64, String val](
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
        match outcome
        | let failure: ask_package.AskFailure[String val] =>
          _h.assert_eq[USize](0, _asks.pending_callbacks())
          _h.assert_eq[String val](_expected, failure.reason)
          _h.complete_action(_action)
        | let _: ask_package.AskSuccess[U64] =>
          _h.fail("ask returned success instead of failure")
        end
      })

actor _AskPropertyClient is ask_package.AskCaller
  let _ph: PropertyHelper
  let _expected: Array[USize] val
  let _asks: ask_package.AskClient

  new create(ph: PropertyHelper, expected: Array[USize] val) =>
    _ph = ph
    _expected = expected
    _asks = ask_package.AskClient(this)

  fun ref _ask_client(): ask_package.AskClient => _asks

  be request(server: _AskPropertyServer tag) =>
    for expected in _expected.values() do
      _asks.request[USize, String val](
        {(reply_to: ask_package.AskReplyTo[USize, String val] tag,
          id: ask_package.AskId): None =>
          server.request(reply_to, id, expected)
        })
        .response({ref (outcome: ask_package.AskOutcome[USize, String val]): None =>
          match outcome
          | let success: ask_package.AskSuccess[USize] =>
            _ph.assert_eq[USize](expected, success.value)
            if _asks.pending_callbacks() == 0 then
              _ph.complete_action("ask property complete")
            end
          | let _: ask_package.AskFailure[String val] =>
            _ph.fail("ask property received a late failure")
          end
        })
    end
