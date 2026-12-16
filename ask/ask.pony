use "collections"
use "debug"
use "time"

interface val AskOutcomeValue

class val AskSuccess[A: Any #share]
  is AskOutcomeValue
  let value: A

  new val create(value': A) =>
    value = value'

class val AskFailure[E: Any #share]
  is AskOutcomeValue
  let reason: E

  new val create(reason': E) =>
    reason = reason'

primitive AskTimedOut
  is AskOutcomeValue

type AskOutcome[A: Any #share, E: Any #share] is
  (AskSuccess[A] | AskFailure[E] | AskTimedOut)

type AskId is U64

interface tag AskReplyTo[A: Any #share, E: Any #share]
  be reply(id: AskId, outcome: AskOutcome[A, E])

primitive AskDispatched
primitive AskClientNotRegistered
primitive AskCallbackNotPending
primitive AskOutcomeUnrecognized

type AskDispatchResult is
  (AskDispatched | AskClientNotRegistered | AskCallbackNotPending |
    AskOutcomeUnrecognized)

interface AskCallbackRegistry
  fun ref dispatch_outcome(
    id: AskId,
    outcome: AskOutcomeValue): AskDispatchResult

interface tag AskDispatch
  be dispatch(
    client: AskCallbackRegistry tag,
    id: AskId,
    outcome: AskOutcomeValue)

class ref AskRouter
  let _owner: AskDispatch tag
  var _clients: Array[AskCallbackRegistry ref] =
    Array[AskCallbackRegistry ref]

  new create(owner: AskDispatch tag) =>
    _owner = owner

  fun owner_tag(): AskDispatch tag => _owner

  fun ref _register(client: AskCallbackRegistry ref) =>
    _clients.push(client)

  fun ref dispatch(
    client: AskCallbackRegistry tag,
    id: AskId,
    outcome: AskOutcomeValue): AskDispatchResult
  =>
    var found = false
    var result: AskDispatchResult = AskClientNotRegistered
    for current in _clients.values() do
      if not found and (current is client) then
        found = true
        result = current.dispatch_outcome(id, outcome)
      end
    end
    result

type AskSend[A: Any #share, E: Any #share] is
  {(AskReplyTo[A, E] tag, AskId): None} val

type AskResponse[A: Any #share, E: Any #share] is
  {ref (AskOutcome[A, E]): None} ref

primitive AskResponseRegistered
primitive AskResponseAlreadyRegistered

type AskResponseResult is
  (AskResponseRegistered | AskResponseAlreadyRegistered)

class ref AskClient[A: Any #share, E: Any #share]
  is AskCallbackRegistry
  let _owner: AskDispatch tag
  var _next_id: AskId = 0
  let _responses: Map[AskId, AskResponse[A, E]] =
    Map[AskId, AskResponse[A, E]]

  new create(router: AskRouter) =>
    _owner = router.owner_tag()
    router._register(this)

  fun ref request(send: AskSend[A, E]): AskRequest[A, E] =>
    let id = _next_id
    _next_id = _next_id + 1
    AskRequest[A, E](this, send, id)

  fun pending_callbacks(): USize => _responses.size()

  fun ref _register(
    id: AskId,
    on_response: AskResponse[A, E],
    timers: (Timers | None),
    timeout_ns: U64)
    : AskReplyTo[A, E] tag
  =>
    _responses(id) = on_response
    _AskPending[A, E](id, _owner, this, timers, timeout_ns)

  fun ref dispatch_outcome(
    id: AskId,
    outcome: AskOutcomeValue): AskDispatchResult
  =>
    match outcome
    | let success: AskSuccess[A] =>
      _dispatch_typed(id, success)
    | let failure: AskFailure[E] =>
      _dispatch_typed(id, failure)
    | AskTimedOut =>
      _dispatch_typed(id, AskTimedOut)
    | let _: AskOutcomeValue =>
      try
        _responses.remove(id)?
      else
        None
      end
      AskOutcomeUnrecognized
    end

  fun ref _dispatch_typed(
    id: AskId,
    outcome: AskOutcome[A, E]): AskDispatchResult
  =>
    try
      let on_response = _responses(id)?
      _responses.remove(id)?
      on_response(outcome)
      AskDispatched
    else
      AskCallbackNotPending
    end

class ref AskRequest[A: Any #share, E: Any #share]
  let _client: AskClient[A, E]
  let _send: AskSend[A, E]
  let _id: AskId
  var _timers: (Timers | None) = None
  var _timeout_ns: U64 = 0
  var _response_registered: Bool = false

  new create(client: AskClient[A, E], send: AskSend[A, E], id: AskId) =>
    _client = client
    _send = send
    _id = id

  fun ref timeout(timers: Timers, timeout_ns: U64): AskRequest[A, E] =>
    _timers = timers
    _timeout_ns = timeout_ns
    this

  fun ref response(on_response: AskResponse[A, E]): AskResponseResult =>
    if _response_registered then
      AskResponseAlreadyRegistered
    else
      _response_registered = true
      let reply_to = _client._register(
        _id, on_response, _timers, _timeout_ns)
      _send(reply_to, _id)
      AskResponseRegistered
    end

trait AskCaller is AskDispatch
  fun ref _ask_router(): AskRouter

  be dispatch(
    client: AskCallbackRegistry tag,
    id: AskId,
    outcome: AskOutcomeValue)
  =>
    match _ask_router().dispatch(client, id, outcome)
    | AskDispatched => None
    | AskCallbackNotPending => None
    | AskClientNotRegistered =>
      Debug.out("Ask dispatch rejected: client is not registered with this router")
    | AskOutcomeUnrecognized =>
      Debug.out("Ask dispatch rejected: outcome is not valid for this client")
    end

actor _AskPending[A: Any #share, E: Any #share]
  is AskReplyTo[A, E]
  let _id: AskId
  let _owner: AskDispatch tag
  let _client: AskCallbackRegistry tag
  let _timers: (Timers | None)
  var _timer: (Timer tag | None) = None
  var _completed: Bool = false

  new create(
    id: AskId,
    owner: AskDispatch tag,
    client: AskCallbackRegistry tag,
    timers: (Timers | None),
    timeout_ns: U64)
  =>
    _id = id
    _owner = owner
    _client = client
    _timers = timers

    match timers
    | let timer_service: Timers =>
      let timer = Timer(_AskTimeoutNotify[A, E](this, id), timeout_ns)
      _timer = timer
      timer_service(consume timer)
    | None => None
    end

  be reply(id: AskId, outcome: AskOutcome[A, E]) =>
    if (id == _id) and not _completed then
      _completed = true
      _cancel_timer()
      _owner.dispatch(_client, _id, outcome)
    end

  fun ref _cancel_timer() =>
    match _timer
    | let timer: Timer tag =>
      match _timers
      | let timers: Timers => timers.cancel(timer)
      | None => None
      end
      _timer = None
    | None => None
    end

class iso _AskTimeoutNotify[A: Any #share, E: Any #share]
  is TimerNotify
  let _reply_to: AskReplyTo[A, E] tag
  let _id: AskId

  new iso create(reply_to: AskReplyTo[A, E] tag, id: AskId) =>
    _reply_to = reply_to
    _id = id

  fun ref apply(timer: Timer, count: U64): Bool =>
    _reply_to.reply(_id, AskTimedOut)
    false
