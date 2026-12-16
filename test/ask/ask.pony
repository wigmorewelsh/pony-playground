use "collections"
use "pony_test"
use "time"
use ask_package = "../../ask"

class iso _TestAskInlineCallbackMutatesCallerCache is UnitTest
  fun name(): String => "ask inline callback mutates caller-owned cache"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("ask callback updated caller cache")
    _AskInlineCacheClient(h).request(
      _AskSuccessServer(73, "late failure"))

class iso _TestAskMultipleTypedClientsRouteByIdentity is UnitTest
  fun name(): String => "ask routes colliding IDs to the matching typed client"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("U64 Ask client received its reply")
    h.expect_action("USize Ask client received its reply")
    _AskMultipleClient(h).request(
      _AskSuccessServer(41, "late failure"), _AskSizeSuccessServer)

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

class iso _TestAskLateReplyAfterTimeout is UnitTest
  fun name(): String => "ask ignores a server reply after timeout"

  fun apply(h: TestHelper) =>
    h.long_test(2_000_000_000)
    h.expect_action("late ask reply ignored")
    _AskLateReplyClient(h).request(_AskLateReplyServer)

class iso _TestAskRejectsUnknownOutcome is UnitTest
  fun name(): String => "ask client rejects an unknown outcome and releases its callback"

  fun apply(h: TestHelper) =>
    h.expect_action("unknown ask outcome rejected")
    _AskInvalidOutcomeClient(h).dispatch_invalid_outcome()

class iso _TestAskRejectsUnregisteredClient is UnitTest
  fun name(): String => "ask router rejects a client registered with another router"

  fun apply(h: TestHelper) =>
    h.expect_action("unregistered ask client rejected")
    _AskInvalidOutcomeClient(h).dispatch_unregistered_client()

class val _AskUnknownOutcome is ask_package.AskOutcomeValue
  new val create() => None

actor _AskInvalidOutcomeClient is ask_package.AskCaller
  let _h: TestHelper
  let _router: ask_package.AskRouter
  let _wrong_router: ask_package.AskRouter
  let _asks: ask_package.AskClient[U64, String val]

  new create(h: TestHelper) =>
    _h = h
    _router = ask_package.AskRouter(this)
    _wrong_router = ask_package.AskRouter(this)
    _asks = ask_package.AskClient[U64, String val](_wrong_router)

  fun ref _ask_router(): ask_package.AskRouter => _router

  be dispatch_invalid_outcome() =>
    let h = _h
    _asks.request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        None
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
        h.fail("unknown ask outcome invoked the typed callback")
      })
    match _asks.dispatch_outcome(0, _AskUnknownOutcome)
    | ask_package.AskOutcomeUnrecognized => None
    | let _: ask_package.AskDispatchResult =>
      h.fail("unknown ask outcome was not reported")
    end
    h.assert_eq[USize](0, _asks.pending_callbacks())
    h.complete_action("unknown ask outcome rejected")

  be dispatch_unregistered_client() =>
    let h = _h
    _asks.request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        None
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
        h.complete_action("unregistered ask client rejected")
      })
    match _router.dispatch(_asks, 0, ask_package.AskTimedOut)
    | ask_package.AskClientNotRegistered => None
    | let _: ask_package.AskDispatchResult =>
      h.fail("router accepted a client registered with another router")
    end
    h.assert_eq[USize](1, _asks.pending_callbacks())
    match _wrong_router.dispatch(_asks, 0, ask_package.AskTimedOut)
    | ask_package.AskDispatched => None
    | let _: ask_package.AskDispatchResult =>
      h.fail("registered router did not dispatch the pending ask callback")
    end
    h.assert_eq[USize](0, _asks.pending_callbacks())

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

actor _AskInlineCacheClient is ask_package.AskCaller
  let _h: TestHelper
  let _router: ask_package.AskRouter
  let _asks: ask_package.AskClient[U64, String val]
  var _cache: U64 = 0

  new create(h: TestHelper) =>
    _h = h
    _router = ask_package.AskRouter(this)
    _asks = ask_package.AskClient[U64, String val](_router)

  fun ref _ask_router(): ask_package.AskRouter => _router

  be request(server: _AskSuccessServer tag) =>
    let h = _h
    _asks.request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
        match outcome
        | let success: ask_package.AskSuccess[U64] =>
          h.assert_eq[USize](0, _asks.pending_callbacks())
          _cache = success.value
          h.assert_eq[U64](73, _cache)
          h.complete_action("ask callback updated caller cache")
        | let _: ask_package.AskFailure[String val] =>
          h.fail("ask returned failure instead of success")
        | ask_package.AskTimedOut =>
          h.fail("ask timed out instead of succeeding")
        end
      })

actor _AskMultipleClient is ask_package.AskCaller
  let _h: TestHelper
  let _router: ask_package.AskRouter
  let _u64_asks: ask_package.AskClient[U64, String val]
  let _usize_asks: ask_package.AskClient[USize, String val]

  new create(h: TestHelper) =>
    _h = h
    _router = ask_package.AskRouter(this)
    _u64_asks = ask_package.AskClient[U64, String val](_router)
    _usize_asks = ask_package.AskClient[USize, String val](_router)

  fun ref _ask_router(): ask_package.AskRouter => _router

  be request(u64_server: _AskSuccessServer tag, usize_server: _AskSizeSuccessServer tag) =>
    let h = _h
    _u64_asks.request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        u64_server.request(reply_to, id)
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
        match outcome
        | let success: ask_package.AskSuccess[U64] =>
          h.assert_eq[U64](41, success.value)
          h.complete_action("U64 Ask client received its reply")
        | let _: ask_package.AskFailure[String val] =>
          h.fail("U64 ask returned failure")
        | ask_package.AskTimedOut =>
          h.fail("U64 ask timed out")
        end
      })
    _usize_asks.request(
      {(reply_to: ask_package.AskReplyTo[USize, String val] tag,
        id: ask_package.AskId): None =>
        usize_server.request(reply_to, id)
      })
      .response({ref (outcome: ask_package.AskOutcome[USize, String val]): None =>
        match outcome
        | let success: ask_package.AskSuccess[USize] =>
          h.assert_eq[USize](91, success.value)
          h.complete_action("USize Ask client received its reply")
        | let _: ask_package.AskFailure[String val] =>
          h.fail("USize ask returned failure")
        | ask_package.AskTimedOut =>
          h.fail("USize ask timed out")
        end
      })

actor _AskDuplicateResponseClient is ask_package.AskCaller
  let _h: TestHelper
  let _router: ask_package.AskRouter
  let _asks: ask_package.AskClient[U64, String val]

  new create(h: TestHelper) =>
    _h = h
    _router = ask_package.AskRouter(this)
    _asks = ask_package.AskClient[U64, String val](_router)

  fun ref _ask_router(): ask_package.AskRouter => _router

  be request(server: _AskSuccessServer tag) =>
    let h = _h
    let request_builder = _asks.request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
    match request_builder.response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
      match outcome
      | let success: ask_package.AskSuccess[U64] =>
        h.assert_eq[U64](29, success.value)
        h.assert_eq[USize](0, _asks.pending_callbacks())
        h.complete_action("first ask response callback ran")
      | let _: ask_package.AskFailure[String val] =>
        h.fail("first ask callback received failure")
      | ask_package.AskTimedOut =>
        h.fail("first ask callback timed out")
      end
    })
    | ask_package.AskResponseRegistered => None
    | ask_package.AskResponseAlreadyRegistered =>
      h.fail("first ask response registration was rejected")
    end
    match request_builder.response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
      h.fail("duplicate ask response callback ran")
    })
    | ask_package.AskResponseRegistered =>
      h.fail("duplicate ask response registration was accepted")
    | ask_package.AskResponseAlreadyRegistered => None
    end

actor _AskSizeSuccessServer
  be request(reply_to: ask_package.AskReplyTo[USize, String val] tag, id: ask_package.AskId) =>
    reply_to.reply(id, ask_package.AskSuccess[USize](91))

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

actor _AskLateReplyServer
  var _reply_to: (ask_package.AskReplyTo[U64, String val] tag | None) = None
  var _id: ask_package.AskId = 0
  var _caller: (_AskLateReplyClient tag | None) = None

  be request(
    reply_to: ask_package.AskReplyTo[U64, String val] tag,
    id: ask_package.AskId,
    caller: _AskLateReplyClient tag)
  =>
    _reply_to = reply_to
    _id = id
    _caller = caller

  be reply_late() =>
    match _reply_to
    | let reply_to: ask_package.AskReplyTo[U64, String val] tag =>
      reply_to.reply(_id, ask_package.AskSuccess[U64](42))
      reply_to.reply(
        _id, ask_package.AskFailure[String val]("duplicate late reply"))
      match _caller
      | let caller: _AskLateReplyClient tag => caller.late_reply_sent()
      | None => None
      end
    | None => None
    end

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
  let _router: ask_package.AskRouter
  let _asks: ask_package.AskClient[U64, String val]

  new create(h: TestHelper, expected: U64, action: String val) =>
    _h = h
    _expected = expected
    _action = action
    _router = ask_package.AskRouter(this)
    _asks = ask_package.AskClient[U64, String val](_router)

  fun ref _ask_router(): ask_package.AskRouter => _router

  be request(server: _AskSuccessServer tag) =>
    let h = _h
    let expected = _expected
    let action = _action
    _asks.request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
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
    _asks.with_policy(
      ask_package.AskTimeout(timers, timeout_ns)).request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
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

actor _AskFailureClient is ask_package.AskCaller
  let _h: TestHelper
  let _expected: String val
  let _action: String val
  let _router: ask_package.AskRouter
  let _asks: ask_package.AskClient[U64, String val]

  new create(h: TestHelper, expected: String val, action: String val) =>
    _h = h
    _expected = expected
    _action = action
    _router = ask_package.AskRouter(this)
    _asks = ask_package.AskClient[U64, String val](_router)

  fun ref _ask_router(): ask_package.AskRouter => _router

  be request(server: _AskFailureServer tag) =>
    let h = _h
    let expected = _expected
    let action = _action
    _asks.request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
        match outcome
        | let failure: ask_package.AskFailure[String val] =>
          h.assert_eq[USize](0, _asks.pending_callbacks())
          h.assert_eq[String val](expected, failure.reason)
          h.complete_action(action)
        | let _: ask_package.AskSuccess[U64] =>
          h.fail("ask returned success instead of failure")
        | ask_package.AskTimedOut =>
          h.fail("ask timed out instead of failing")
        end
      })

actor _AskTimeoutClient is ask_package.AskCaller
  let _h: TestHelper
  let _action: String val
  let _router: ask_package.AskRouter
  let _asks: ask_package.AskClient[U64, String val]

  new create(h: TestHelper, action: String val) =>
    _h = h
    _action = action
    _router = ask_package.AskRouter(this)
    _asks = ask_package.AskClient[U64, String val](_router)

  fun ref _ask_router(): ask_package.AskRouter => _router

  be request(server: _AskSilentServer tag, timers: Timers, timeout_ns: U64) =>
    let h = _h
    let action = _action
    _asks.with_policy(ask_package.AskTimeout(timers, timeout_ns))
      .request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id)
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
        match outcome
        | ask_package.AskTimedOut =>
          h.assert_eq[USize](0, _asks.pending_callbacks())
          h.complete_action(action)
        | let _: ask_package.AskSuccess[U64] =>
          h.fail("ask succeeded instead of timing out")
        | let _: ask_package.AskFailure[String val] =>
          h.fail("ask failed instead of timing out")
        end
      })

actor _AskLateReplyClient is ask_package.AskCaller
  let _h: TestHelper
  let _router: ask_package.AskRouter
  let _asks: ask_package.AskClient[U64, String val]
  var _callback_count: USize = 0

  new create(h: TestHelper) =>
    _h = h
    _router = ask_package.AskRouter(this)
    _asks = ask_package.AskClient[U64, String val](_router)

  fun ref _ask_router(): ask_package.AskRouter => _router


  be request(server: _AskLateReplyServer tag) =>
    let h = _h
    let caller: _AskLateReplyClient tag = this
    let server_tag: _AskLateReplyServer tag = server
    _asks.with_policy(ask_package.AskTimeout(Timers, 1_000_000))
      .request(
      {(reply_to: ask_package.AskReplyTo[U64, String val] tag,
        id: ask_package.AskId): None =>
        server.request(reply_to, id, caller)
      })
      .response({ref (outcome: ask_package.AskOutcome[U64, String val]): None =>
        _callback_count = _callback_count + 1
        h.assert_eq[USize](1, _callback_count)
        h.assert_eq[USize](0, _asks.pending_callbacks())
        match outcome
        | ask_package.AskTimedOut => server_tag.reply_late()
        | let _: ask_package.AskSuccess[U64] =>
          h.fail("ask received a success instead of timing out")
        | let _: ask_package.AskFailure[String val] =>
          h.fail("ask received a failure instead of timing out")
        end
      })

  be late_reply_sent() =>
    _h.assert_eq[USize](0, _asks.pending_callbacks())
    _h.complete_action("late ask reply ignored")

actor _AskPropertyClient is ask_package.AskCaller
  let _ph: PropertyHelper
  let _expected: Array[USize] val
  let _router: ask_package.AskRouter
  let _asks: ask_package.AskClient[USize, String val]

  new create(ph: PropertyHelper, expected: Array[USize] val) =>
    _ph = ph
    _expected = expected
    _router = ask_package.AskRouter(this)
    _asks = ask_package.AskClient[USize, String val](_router)

  fun ref _ask_router(): ask_package.AskRouter => _router

  be request(server: _AskPropertyServer tag) =>
    let ph = _ph
    for expected in _expected.values() do
      _asks.request(
        {(reply_to: ask_package.AskReplyTo[USize, String val] tag,
          id: ask_package.AskId): None =>
          server.request(reply_to, id, expected)
        })
        .response({ref (outcome: ask_package.AskOutcome[USize, String val]): None =>
          match outcome
          | let success: ask_package.AskSuccess[USize] =>
            ph.assert_eq[USize](expected, success.value)
            if _asks.pending_callbacks() == 0 then
              ph.complete_action("ask property complete")
            end
          | let _: ask_package.AskFailure[String val] =>
            ph.fail("ask property received a late failure")
          | ask_package.AskTimedOut =>
            ph.fail("ask property timed out")
          end
        })
    end
