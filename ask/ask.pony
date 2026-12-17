use "collections"
use "debug"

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

type AskOutcome[A: Any #share, E: Any #share] is
  (AskSuccess[A] | AskFailure[E])

type AskId is U64

interface tag AskReplyTo[A: Any #share, E: Any #share]
  be reply(id: AskId, outcome: AskOutcome[A, E])

primitive AskDispatched
primitive AskCallbackNotPending
primitive AskOutcomeUnrecognized

type AskDispatchResult is
  (AskDispatched | AskCallbackNotPending | AskOutcomeUnrecognized)

interface AskDispatch
  be dispatch(id: AskId, outcome: AskOutcomeValue)

interface AskPendingOperation
  fun ref attempt_outcome(outcome: AskOutcomeValue): AskDispatchResult

type AskSend[A: Any #share, E: Any #share] is
  {(AskReplyTo[A, E] tag, AskId): None} val

type AskResponse[A: Any #share, E: Any #share] is
  {ref (AskOutcome[A, E]): None} ref

primitive AskResponseRegistered
primitive AskResponseAlreadyRegistered

type AskResponseResult is
  (AskResponseRegistered | AskResponseAlreadyRegistered)

class ref AskClient
  let _owner: AskDispatch tag
  var _next_id: AskId = 0
  let _requests: Map[AskId, AskPendingOperation ref] =
    Map[AskId, AskPendingOperation ref]

  new create(owner: AskDispatch tag) =>
    _owner = owner

  fun ref request[A: Any #share, E: Any #share](
    send: AskSend[A, E]): AskRequest[A, E]
  =>
    let id = _next_id
    _next_id = _next_id + 1
    AskRequest[A, E](this, send, id)

  fun pending_callbacks(): USize => _requests.size()

  fun ref _register[A: Any #share, E: Any #share](
    id: AskId,
    operation: AskRequest[A, E]): AskReplyTo[A, E] tag
  =>
    _requests(id) = operation
    _AskPending[A, E](id, _owner)

  fun ref dispatch_outcome(
    id: AskId,
    outcome: AskOutcomeValue): AskDispatchResult
  =>
    try
      let operation = _requests(id)?
      operation.attempt_outcome(outcome)
    else
      AskCallbackNotPending
    end

  fun ref _remove(id: AskId) =>
    try
      _requests.remove(id)?
      None
    else
      None
    end

class ref AskRequest[A: Any #share, E: Any #share]
  is AskPendingOperation
  let _client: AskClient
  var _send: (AskSend[A, E] | None)
  let _id: AskId
  var _on_response: (AskResponse[A, E] | None) = None

  new create(client: AskClient, send: AskSend[A, E], id: AskId) =>
    _client = client
    _send = send
    _id = id

  fun ref response(on_response: AskResponse[A, E]): AskResponseResult =>
    match _send
    | let send: AskSend[A, E] =>
      _on_response = on_response
      let reply_to = _client._register(_id, this)
      _send = None
      send(reply_to, _id)
      AskResponseRegistered
    | None => AskResponseAlreadyRegistered
    end

  fun ref attempt_outcome(outcome: AskOutcomeValue): AskDispatchResult =>
    match outcome
    | let success: AskSuccess[A] => _complete(success)
    | let failure: AskFailure[E] => _complete(failure)
    | let _: AskOutcomeValue =>
      _on_response = None
      _client._remove(_id)
      AskOutcomeUnrecognized
    end

  fun ref _complete(outcome: AskOutcome[A, E]): AskDispatchResult =>
    _client._remove(_id)
    match _on_response
    | let on_response: AskResponse[A, E] =>
      _on_response = None
      on_response(outcome)
      AskDispatched
    | None => AskCallbackNotPending
    end

trait AskCaller is AskDispatch
  fun ref _ask_client(): AskClient

  be dispatch(id: AskId, outcome: AskOutcomeValue) =>
    match _ask_client().dispatch_outcome(id, outcome)
    | AskDispatched => None
    | AskCallbackNotPending => None
    | AskOutcomeUnrecognized =>
      Debug.out("Ask dispatch rejected: outcome is not valid for this request")
    end

actor _AskPending[A: Any #share, E: Any #share]
  is AskReplyTo[A, E]
  let _id: AskId
  let _owner: AskDispatch tag
  var _completed: Bool = false

  new create(id: AskId, owner: AskDispatch tag) =>
    _id = id
    _owner = owner

  be reply(id: AskId, outcome: AskOutcome[A, E]) =>
    if (id == _id) and not _completed then
      _completed = true
      _owner.dispatch(_id, outcome)
    end
