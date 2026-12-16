use "time"

primitive AskTimedOut is AskPolicyOutcome

class val AskTimeout is AskPolicy
  let _timers: Timers
  let _timeout_ns: U64

  new val create(timers: Timers, timeout_ns: U64) =>
    _timers = timers
    _timeout_ns = timeout_ns

  fun apply[A: Any #share, E: Any #share](
    send: AskSend[A, E]): AskSend[A, E]
  =>
    let timers = _timers
    let timeout_ns = _timeout_ns
    {(reply_to: AskReplyTo[A, E] tag, id: AskId): None =>
      let timeout_reply_to =
        _AskTimeoutReplyTo[A, E](timers, timeout_ns, reply_to, id)
      send(timeout_reply_to, id)
    }

actor _AskTimeoutReplyTo[A: Any #share, E: Any #share]
  is AskReplyTo[A, E]
  let _timers: Timers
  let _reply_to: AskReplyTo[A, E] tag
  let _id: AskId
  var _timer: (Timer tag | None) = None

  new create(
    timers: Timers,
    timeout_ns: U64,
    reply_to: AskReplyTo[A, E] tag,
    id: AskId)
  =>
    _timers = timers
    _reply_to = reply_to
    _id = id
    let timer = Timer(_AskTimeoutNotify[A, E](this, id), timeout_ns)
    _timer = timer
    _timers(consume timer)

  be reply(id: AskId, outcome: AskOutcome[A, E]) =>
    if id == _id then
      match _timer
      | let timer: Timer tag =>
        _timer = None
        _timers.cancel(timer)
        _reply_to.reply(_id, outcome)
      | None => None
      end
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
