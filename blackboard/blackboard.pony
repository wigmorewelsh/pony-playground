use "collections"

class val _PendingBlackboardPredicate[K: (Hashable val & Equatable[K] val), V: Any #share]
  let pred: {(K, V): Bool} val
  let reply: BlackboardMatchHandler[K, V] tag

  new val create(
    pred': {(K, V): Bool} val,
    reply': BlackboardMatchHandler[K, V] tag)
  =>
    pred = pred'
    reply = reply'

actor Blackboard[K: (Hashable val & Equatable[K] val), V: Any #share]
  let _entries: Map[K, V] = Map[K, V]
  let _key_waiters: Map[K, Array[BlackboardReadHandler[V] tag]] =
    Map[K, Array[BlackboardReadHandler[V] tag]]
  let _watchers: Map[K, Array[BlackboardReadHandler[V] tag]] =
    Map[K, Array[BlackboardReadHandler[V] tag]]
  var _pred_waiters: Array[_PendingBlackboardPredicate[K, V]] =
    Array[_PendingBlackboardPredicate[K, V]]

  new create() =>
    None

  be post(key: K, value: V) =>
    _entries(key) = value
    try
      (_, let waiters) = _key_waiters.remove(key)?
      for waiter in waiters.values() do
        waiter.observed(value)
      end
    end
    try
      for watcher in _watchers(key)?.values() do
        watcher.observed(value)
      end
    end
    if _pred_waiters.size() > 0 then
      let remaining = Array[_PendingBlackboardPredicate[K, V]]
      for pending in _pred_waiters.values() do
        if pending.pred(key, value) then
          pending.reply.matched(key, value)
        else
          remaining.push(pending)
        end
      end
      _pred_waiters = remaining
    end

  be read(key: K, reply: BlackboardReadHandler[V] tag) =>
    try
      reply.observed(_entries(key)?)
    else
      try
        _key_waiters(key)?.push(reply)
      else
        let waiters = Array[BlackboardReadHandler[V] tag]
        waiters.push(reply)
        _key_waiters(key) = waiters
      end
    end

  be try_read(key: K, reply: BlackboardTryReadHandler[V] tag) =>
    try
      reply.observed(_entries(key)?)
    else
      reply.missing()
    end

  be wait_where(
    pred: {(K, V): Bool} val,
    reply: BlackboardMatchHandler[K, V] tag)
  =>
    for (k, v) in _entries.pairs() do
      if pred(k, v) then
        reply.matched(k, v)
        return
      end
    end
    _pred_waiters.push(_PendingBlackboardPredicate[K, V](pred, reply))

  be remove(key: K) =>
    try
      _entries.remove(key)?
    end

  be watch(key: K, subscriber: BlackboardReadHandler[V] tag) =>
    try
      let watchers = _watchers(key)?
      var already_watching = false
      for existing in watchers.values() do
        if existing is subscriber then
          already_watching = true
          break
        end
      end
      if not already_watching then
        watchers.push(subscriber)
      end
    else
      let watchers = Array[BlackboardReadHandler[V] tag]
      watchers.push(subscriber)
      _watchers(key) = watchers
    end
    try
      subscriber.observed(_entries(key)?)
    end

  be unwatch(key: K, subscriber: BlackboardReadHandler[V] tag) =>
    try
      let watchers = _watchers(key)?
      let remaining = Array[BlackboardReadHandler[V] tag]
      for existing in watchers.values() do
        if not (existing is subscriber) then
          remaining.push(existing)
        end
      end
      if remaining.size() == 0 then
        try
          _watchers.remove(key)?
        end
      else
        _watchers(key) = remaining
      end
    end

  be snapshot(reply: BlackboardSnapshotHandler[K, V] tag) =>
    let size = _entries.size()
    let copy: Map[K, V] trn = recover trn Map[K, V](size) end
    for (k, v) in _entries.pairs() do
      copy(k) = v
    end
    reply.snapshot(consume copy)

interface tag BlackboardReadHandler[V: Any #share]
  be observed(value: V)

interface tag BlackboardTryReadHandler[V: Any #share]
  be observed(value: V)
  be missing()

interface tag BlackboardMatchHandler[K: (Hashable val & Equatable[K] val), V: Any #share]
  be matched(key: K, value: V)

interface tag BlackboardSnapshotHandler[K: (Hashable val & Equatable[K] val), V: Any #share]
  be snapshot(entries: Map[K, V] val)
