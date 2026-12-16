# Actor coordination options

This entry distinguishes Pony facilities already available from coordination patterns that could be implemented as actors, and from Orleans features that require a distributed runtime. A promise, a local actor protocol, and a durable distributed service solve different problems; similar names do not make their guarantees interchangeable.

## Pony and this project today

Pony provides actors and asynchronous behaviors as language/runtime features. Actor-owned mutable state can be updated by that actor's behaviors without a lock. The standard library also provides `Promise[A]` in `promises` and `Timer`/`Timers` in `time`. A promise is the closest existing analogue to a one-shot IVar and can be passed with a request for a reply, but it does not provide CML-style selectable synchronization. Pony timers can fire once or periodically; they do not persist across process restarts. See the [Pony standard library](https://stdlib.ponylang.io/) and [Pony tutorial](https://tutorial.ponylang.io/).

This repository has a bounded FIFO work `Channel`, a fire-and-forget `Broadcast`, and actor-based `IVar` and `MVar` coordination types. The channel rejects writes when full, supports batch reads, and drains accepted work after close. Work items may carry a `Promise` for their eventual result. The broadcast sends each publication to current subscribers; it has no replay, acknowledgement, or subscriber backpressure. Unsubscribe affects later fan-outs, not messages already queued at a subscriber. The `IVar` permits one fill and serves all waiting or later readers; later fills receive an explicit already-filled reply. The `MVar` holds at most one value, queues puts FIFO while full, and provides consuming takes and non-consuming reads. A put completes when its value is stored or handed to a waiting taker. Empty reads/takes and full puts remain pending until matched; there is no cancellation API yet. Both types expose asynchronous reply handlers. The bounded ring buffer is a storage structure, not an actor coordination protocol.

## Local coordination patterns

**Ask/reply** is a common actor pattern in CML and Erlang. `AskClient[A, E]` builds each request as a send closure followed by the caller's `.response(callback)`, keeping the request and its response handling together without requiring the caller to implement a response interface. The send closure receives a per-request `AskReplyTo[A, E]` capability and `AskId`; the server replies through that capability and echoes the ID, without receiving the caller actor. Calling `.timeout(timers, duration)` on the builder adds a timer to the same reply endpoint. The first matching reply or timeout processed wins; later, duplicate, or mismatched-ID replies are ignored. Outcomes are typed success, failure, or timeout. The callback runs on the per-request reply actor and may capture sendable values and actor tags; Pony's capability rules do not let it mutate the caller actor's fields directly. A timeout does not cancel server work. This is local request/reply tracking, not distributed request tracking. See [CML](https://www.cs.cmu.edu/~crary/819-f09/Reg98.pdf), [Hopac's query/reply operations](https://hopac.github.io/Hopac/Hopac.html), and Erlang's [`gen_server`](https://www.erlang.org/doc/apps/stdlib/gen_server.html).

A **set-once value** (IVar) is a promise fulfilled once and read by one or more consumers. Pony's promise is the closest standard facility. A **single-slot cell** (MVar) adds empty/full state and take/read behavior; it is not the same as a promise, since a slot can be emptied and reused. Pony has no direct MVar coordination type in the standard library; this repository provides one as an actor with asynchronous put/take/read replies.

**Locks, latches, semaphores, barriers, and counters** cover different needs. A latch waits for a count of operations; a semaphore limits concurrent access; a barrier releases a group after all members arrive; and a counter actor serializes updates to a count. Pony has no general standard-library coordination type for these. An actor can implement the protocol. A lock can still be useful when actors pass access to an external resource that must not be used concurrently. It is unnecessary for state mutated only by its owning actor.

The **CML blackboard** is a coordination abstraction in its own right, not merely a key-value actor. Its important behavior is how clients publish or inspect shared state and wait for relevant changes. A Pony version should retain the book's coordination semantics, including pending waiters, rather than silently reducing it to a map or broadcast.

**CML `Alt`/select** lets a caller compose communication and other events, then commit to one available alternative. Pony's ordinary behaviors and promises do not offer that transactional choice. A timeout racing a reply, for example, needs an explicit protocol and race semantics; it is not automatically equivalent to CML choice.

## Broadcast and streams

A **broadcast channel** fans each publication out to active subscribers. It does not record where a consumer is in a history. The repository's `Broadcast` is this fire-and-forget form.

A **tracked stream** keeps a consumer position, so a subscriber can resume, replay retained events, or acknowledge progress. This adds policy absent from broadcast: how long events are retained, what happens when a consumer falls behind, and whether positions survive restarts. Pony's synchronous collection iterators are not an asynchronous stream with per-consumer offsets. Orleans streaming provides a broader subscription and provider model; see [Orleans streaming](https://learn.microsoft.com/en-us/dotnet/orleans/streaming/).

## Timers, reminders, and persistent state

A local timer schedules a future notification within the running process. An Orleans reminder is a durable, distributed scheduling facility that can outlive a grain activation and be re-established after failures. These are not interchangeable. In an actor library, a timer handle is transient; surviving restart requires persisting the due time and reconstructing the timer. See [Pony time](https://stdlib.ponylang.io/) and [Orleans timers and reminders](https://learn.microsoft.com/en-us/dotnet/orleans/grains/timers-and-reminders).

Likewise, an actor's in-memory fields persist across its messages, not across process failure. Durable actor state requires storage, serialization, and recovery. Orleans supplies grain persistence and activation lifecycle facilities around its virtual actor runtime; those are not Pony standard-library primitives. See [Orleans grain persistence](https://learn.microsoft.com/en-us/dotnet/orleans/grains/grain-persistence/) and [grain lifecycle](https://learn.microsoft.com/en-us/dotnet/orleans/grains/grain-lifecycle).

## Orleans-level features

Orleans includes facilities above local coordination: virtual grain identity and placement, activation lifecycle, persistent grain state, reminders, stream providers, transactions, request context, and call filters. They depend on a cluster/runtime and should be treated separately from reusable local primitives such as promises, channels, or latches. Relevant references include [Orleans transactions](https://learn.microsoft.com/en-us/dotnet/orleans/grains/transactions) and [request context](https://learn.microsoft.com/en-us/dotnet/orleans/grains/request-context).

## Sources

- [Pony standard library](https://stdlib.ponylang.io/) and [Pony tutorial](https://tutorial.ponylang.io/).
- [Concurrent Programming in ML](https://www.cs.cmu.edu/~crary/819-f09/Reg98.pdf), John Reppy.
- [Hopac Library Reference](https://hopac.github.io/Hopac/Hopac.html).
- [Erlang `gen_server`](https://www.erlang.org/doc/apps/stdlib/gen_server.html).
- [Orleans streaming](https://learn.microsoft.com/en-us/dotnet/orleans/streaming/), [timers and reminders](https://learn.microsoft.com/en-us/dotnet/orleans/grains/timers-and-reminders), [grain persistence](https://learn.microsoft.com/en-us/dotnet/orleans/grains/grain-persistence/), [grain lifecycle](https://learn.microsoft.com/en-us/dotnet/orleans/grains/grain-lifecycle), [transactions](https://learn.microsoft.com/en-us/dotnet/orleans/grains/transactions), and [request context](https://learn.microsoft.com/en-us/dotnet/orleans/grains/request-context).
