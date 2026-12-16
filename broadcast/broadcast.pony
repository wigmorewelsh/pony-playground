actor Broadcast[A: Any #share]
  var _subscribers: Array[BroadcastSubscriber[A] tag] =
    Array[BroadcastSubscriber[A] tag]

  new create() =>
    None

  be subscribe(subscriber: BroadcastSubscriber[A] tag) =>
    if not _contains(subscriber) then
      _subscribers.push(subscriber)
    end

  be unsubscribe(subscriber: BroadcastSubscriber[A] tag) =>
    let remaining: Array[BroadcastSubscriber[A] tag] =
      Array[BroadcastSubscriber[A] tag]
    for current in _subscribers.values() do
      if not (current is subscriber) then
        remaining.push(current)
      end
    end
    _subscribers = remaining

  be publish(message: A) =>
    for subscriber in _subscribers.values() do
      subscriber.receive(message)
    end

  fun ref _contains(subscriber: BroadcastSubscriber[A] tag): Bool =>
    for current in _subscribers.values() do
      if current is subscriber then return true end
    end
    false

interface tag BroadcastSubscriber[A: Any #share]
  be receive(message: A)
