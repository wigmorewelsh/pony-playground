use "collections"
use "debug"

interface val AskOutcomeValue

trait val AskPolicyOutcome

type AskDispatchOutcome is (AskOutcomeValue | AskPolicyOutcome)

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
  (AskSuccess[A] | AskFailure[E] | AskPolicyOutcome)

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
    outcome: AskDispatchOutcome): AskDispatchResult

interface tag AskDispatch
  be dispatch(
    client: AskCallbackRegistry tag,
    id: AskId,
    outcome: AskDispatchOutcome)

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
    outcome: AskDispatchOutcome): AskDispatchResult
  =>
    for current in _clients.values() do
      if current is client then
        return current.dispatch_outcome(id, outcome)
      end
    end
    AskClientNotRegistered

type AskSend[A: Any #share, E: Any #share] is
  {(AskReplyTo[A, E] tag, AskId): None} val

interface val AskPolicy
  fun apply[A: Any #share, E: Any #share](
    send: AskSend[A, E]): AskSend[A, E]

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
  let _requests: Map[AskId, AskRequest[A, E]] =
    Map[AskId, AskRequest[A, E]]

  new create(router: AskRouter) =>
    _owner = router.owner_tag()
    router._register(this)

  fun ref request(send: AskSend[A, E]): AskRequest[A, E] =>
    let id = _next_id
    _next_id = _next_id + 1
    AskRequest[A, E](this, send, id)

  fun ref with_policy(policy: AskPolicy): AskClientWithPolicy[A, E] =>
    AskClientWithPolicy[A, E](this, policy)

  fun pending_callbacks(): USize => _requests.size()

  fun ref _register(
    id: AskId,
    operation: AskRequest[A, E])
    : AskReplyTo[A, E] tag
  =>
    _requests(id) = operation
    _AskPending[A, E](id, _owner, this)

  fun ref dispatch_outcome(
    id: AskId,
    outcome: AskDispatchOutcome): AskDispatchResult
  =>
    try
      let operation = _requests(id)?
      operation._attempt_outcome(outcome)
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

class ref AskClientWithPolicy[A: Any #share, E: Any #share]
  let _client: AskClient[A, E]
  let _policy: AskPolicy

  new create(client: AskClient[A, E], policy: AskPolicy) =>
    _client = client
    _policy = policy

  fun ref request(send: AskSend[A, E]): AskRequest[A, E] =>
    _client.request(_policy.apply[A, E](send))

class ref AskRequest[A: Any #share, E: Any #share]
  let _client: AskClient[A, E]
  var _send: (AskSend[A, E] | None)
  let _id: AskId
  var _on_response: (AskResponse[A, E] | None) = None

  new create(client: AskClient[A, E], send: AskSend[A, E], id: AskId) =>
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

  fun ref _attempt_outcome(outcome: AskDispatchOutcome): AskDispatchResult =>
    match outcome
    | let success: AskSuccess[A] => _complete(success)
    | let failure: AskFailure[E] => _complete(failure)
    | let policy_outcome: AskPolicyOutcome => _complete(policy_outcome)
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
  fun ref _ask_router(): AskRouter

  be dispatch(
    client: AskCallbackRegistry tag,
    id: AskId,
    outcome: AskDispatchOutcome)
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
  var _completed: Bool = false

  new create(
    id: AskId,
    owner: AskDispatch tag,
    client: AskCallbackRegistry tag)
  =>
    _id = id
    _owner = owner
    _client = client

  be reply(id: AskId, outcome: AskOutcome[A, E]) =>
    if (id == _id) and not _completed then
      _completed = true
      _owner.dispatch(_client, _id, outcome)
    end
