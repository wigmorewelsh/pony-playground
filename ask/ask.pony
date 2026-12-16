use "time"

class val AskSuccess[A: Any #share]
  let value: A

  new val create(value': A) =>
    value = value'

class val AskFailure[E: Any #share]
  let reason: E

  new val create(reason': E) =>
    reason = reason'

primitive AskTimedOut

type AskOutcome[A: Any #share, E: Any #share] is
  (AskSuccess[A] | AskFailure[E] | AskTimedOut)

type AskId is U64

interface tag AskReplyTo[A: Any #share, E: Any #share]
  be reply(id: AskId, outcome: AskOutcome[A, E])

type AskSend[A: Any #share, E: Any #share] is
  {(AskReplyTo[A, E] tag, AskId): None} val

type AskResponse[A: Any #share, E: Any #share] is
  {(AskOutcome[A, E]): None} val

class ref AskClient[A: Any #share, E: Any #share]
  var _next_id: AskId = 0

  new create() => None

  fun ref request(send: AskSend[A, E]): AskRequest[A, E] =>
    let id = _next_id
    _next_id = _next_id + 1
    AskRequest[A, E](send, id)

class ref AskRequest[A: Any #share, E: Any #share]
  let _send: AskSend[A, E]
  let _id: AskId
  var _timers: (Timers | None) = None
  var _timeout_ns: U64 = 0

  new create(send: AskSend[A, E], id: AskId) =>
    _send = send
    _id = id

  fun ref timeout(timers: Timers, timeout_ns: U64): AskRequest[A, E] =>
    _timers = timers
    _timeout_ns = timeout_ns
    this

  fun ref response(on_response: AskResponse[A, E]) =>
    let reply_to = _AskPending[A, E](
      _id, on_response, _timers, _timeout_ns)
    _send(reply_to, _id)

actor _AskPending[A: Any #share, E: Any #share]
  is AskReplyTo[A, E]
  let _id: AskId
  let _on_response: AskResponse[A, E]
  let _timers: (Timers | None)
  var _timer: (Timer tag | None) = None
  var _completed: Bool = false

  new create(
    id: AskId,
    on_response: AskResponse[A, E],
    timers: (Timers | None),
    timeout_ns: U64)
  =>
    _id = id
    _on_response = on_response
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
      _on_response(outcome)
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
