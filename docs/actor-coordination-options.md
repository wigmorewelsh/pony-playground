# Actor coordination options

This entry distinguishes Pony facilities already available from coordination patterns that could be implemented as actors, and from Orleans features that require a distributed runtime. A promise, a local actor protocol, and a durable distributed service solve different problems; similar names do not make their guarantees interchangeable.

## Pony and this project today

Pony provides actors and asynchronous behaviors as language/runtime features. Actor-owned mutable state can be updated by that actor's behaviors without a lock. The standard library also provides `Promise[A]` in `promises` and `Timer`/`Timers` in `time`. A promise is the closest existing analogue to a one-shot IVar and can be passed with a request for a reply, but it does not provide CML-style selectable synchronization. Pony timers can fire once or periodically; they do not persist across process restarts. See the [Pony standard library](https://stdlib.ponylang.io/) and [Pony tutorial](https://tutorial.ponylang.io/).

This repository has a bounded FIFO work `Channel`, a fire-and-forget `Broadcast`, and actor-based `IVar` and `MVar` coordination types. The channel rejects writes when full, supports batch reads, and drains accepted work after close. Work items may carry a `Promise` for their eventual result. The broadcast sends each publication to current subscribers; it has no replay, acknowledgement, or subscriber backpressure. Unsubscribe affects later fan-outs, not messages already queued at a subscriber. The `IVar` permits one fill and serves all waiting or later readers; later fills receive an explicit already-filled reply. The `MVar` holds at most one value, queues puts FIFO while full, and provides consuming takes and non-consuming reads. A put completes when its value is stored or handed to a waiting taker. Empty reads/takes and full puts remain pending until matched; there is no cancellation API yet. Both types expose asynchronous reply handlers. The bounded ring buffer is a storage structure, not an actor coordination protocol.

## Local coordination patterns

**Ask/reply** is a common actor pattern in CML and Erlang. The API keeps a request and its response handling together: `AskClient[A, E].request(send).response(callback)`. An optional policy can be plugged in before creating the request: `AskClient.with_policy(policy).request(send).response(callback)`. The send closure receives a per-request `AskReplyTo[A, E]` capability and `AskId`; the server replies through that capability and echoes the ID. `AskTimeout` is one policy. The core outcome contract has a generic `AskPolicyOutcome` case for policy-defined terminal results; `AskTimedOut` implements it in `timeout.pony`, so the core Ask module does not refer to timeout behavior or its concrete result. The response callback is a mutable `ref` closure held by the caller, so it can update caller-owned state without a server-specific caller contract or a response behavior for every request. This is local request/reply tracking, not distributed request tracking. See [CML](https://www.cs.cmu.edu/~crary/819-f09/Reg98.pdf), [Hopac's query/reply operations](https://hopac.github.io/Hopac/Hopac.html), and Erlang's [`gen_server`](https://www.erlang.org/doc/apps/stdlib/gen_server.html).

### Ask actors and state ownership

Without a timeout policy, an attempt involves the caller, server, and one `_AskPending` actor. With `AskTimeout`, the policy adds an `_AskTimeoutReplyTo` actor and uses the `Timers` service. The caller owns its cache, one `AskRouter`, and one or more `AskClient` objects. The server owns authoritative state. `_AskPending` owns the one-shot dispatch gate. `_AskTimeoutReplyTo` owns the timer/reply race when that policy is active. The logical `AskRequest` operation owns the response callback.

`AskRouter`, `AskClient`, `AskClientWithPolicy`, and `AskRequest` are ordinary objects used from caller behaviors. The router captures the caller's `AskDispatch` tag and retains registered client references. Each `AskClient` registers with the router, captures its owner tag, allocates request IDs, and keeps a local map from IDs to pending `AskRequest` operations. `AskClientWithPolicy` applies an `AskPolicy` to the send closure before creating the request. The core Ask code knows only this generic policy interface; `AskTimeout` and its timer configuration live in `timeout.pony`. Each request holds its client, transformed send closure, ID, and mutable `ref` response callback. `.response(callback)` stores the callback on the operation and registers it before sending; the callback never crosses an actor boundary. The server receives the request-scoped reply capability selected by the policy.

The library-provided `AskCaller` trait supplies a generic `dispatch(client, id, outcome)` behavior. It uses the caller's `_ask_router()` accessor to find the client by identity; that client forwards the attempt outcome to the matching `AskRequest` operation. The operation removes itself from the client's registry and invokes its callback on the caller actor when the request is terminal. This allows different typed Ask clients to share a caller while keeping callbacks local. A temporary compile-and-run probe validated caller-field mutation with the generic `AskOutcome[A, E]` bounds; the implementation tests cover heterogeneous clients with colliding IDs.

Each caller actor opts into `AskCaller`, owns one router, and returns that router from `_ask_router()`. Every client owned by that actor must be constructed with the same router. Pony traits cannot own the router field, so this is a small shared setup requirement, not a caller-defined behavior for each request or server. Passing a client a different router is a configuration error: dispatch logs the mismatch, but the callback remains in the client registry because the caller's router cannot reach it. Router entries retain client references for the router's lifetime, so clients are intended to be long-lived actor fields.

The operation registry is safe to keep local because callbacks are `ref` closures and are invoked only by a behavior on the owning caller actor. `_AskPending` sends the client identity tag, ID, and shareable outcome to the caller; it never stores the mutable callback. The `AskRequest` removes itself from the client registry before invoking its callback. An unanswered request without a timeout retains its operation and callback. Calling `.response()` more than once returns `AskResponseAlreadyRegistered`; the first registration is preserved and no second request is sent. The prototype routes outcomes through the logical operation, but each outcome is still terminal; retries and backoff are not implemented.

`_AskTimeoutNotify` is an `iso` timer callback object, not an actor. The timer notifies `_AskTimeoutReplyTo`, which races the timeout against the server reply, cancels the timer, and forwards one outcome to `_AskPending`. Ask itself has no timer setup or cancellation.

![Ask actors, objects, and owned state](diagrams/ask-components.png)

### Ask message order

1. The caller creates one `AskRouter` with its `AskDispatch` tag and returns it from `_ask_router()`. Each `AskClient` registers with that router.
2. The caller may obtain a policy-bound client with `AskClient.with_policy(policy)` before calling `.request(send)`; without a policy it calls `AskClient.request(send)` directly.
3. `.response(callback)` stores the callback on the `AskRequest` and registers that operation with the client under its ID, then creates `_AskPending` with the owner tag and client identity.
4. The request's send closure runs through the selected policy. With `AskTimeout`, the server receives `_AskTimeoutReplyTo` as its reply capability; otherwise it receives `_AskPending`.
5. With a timeout policy, the server reply and timer notification race at `_AskTimeoutReplyTo`. It forwards the first outcome to `_AskPending`; without the policy, the server replies directly to `_AskPending`.
6. `_AskPending` accepts one outcome and sends the client identity, ID, and outcome to the caller's `AskDispatch` behavior.
7. The caller's router finds the client, which forwards the attempt outcome to the `AskRequest`. The operation removes itself from the client registry and invokes the callback on the caller actor. The callback can update the caller's cache directly. Late or duplicate replies are ignored. A timeout does not cancel server work.

![Ask request and response message order](diagrams/ask-message-flow.png)

### Caller-owned cache updates

For an Orleans-style refresh, the caller actor owns the cache and the server actor owns authoritative state. `AskClient` retains the logical `AskRequest`, including its callback, locally; `_AskPending` receives only its one-shot completion state and the caller/client routing tags. A policy may wrap the reply capability sent to the server, but it does not receive the callback. On completion, the `AskCaller` behavior routes the outcome through `AskRouter` and `AskClient` to the request operation, which invokes the local callback while the caller actor is processing a message. The callback can directly update the cache.

The current implementation uses this design. `AskResponse` is a `ref` closure stored on a pending `AskRequest` retained in the caller-local client map. The trait-provided behavior, router, and client identity keep that closure on the caller actor while delivering only a shareable outcome across actors. The direct cache-update test and the heterogeneous-client routing test cover these properties.

A Pony actor tag alone does not run arbitrary code. The working path combines an explicit trait-provided behavior on the caller actor with a callback that remains local until that behavior invokes it.

![Ask callback and caller-owned cache flow](diagrams/ask-cache-flow.png)

### Reply and timeout race

With `AskTimeout`, the server reply and timeout notification reach `_AskTimeoutReplyTo`. Whichever it processes first completes the attempt, cancels the timer, and forwards one outcome to `_AskPending`. The pending actor dispatches it to the caller; the router selects the client, which forwards it to the logical `AskRequest`. The operation removes itself and invokes the matching callback. Late or duplicate replies are ignored; server work is not canceled by a timeout.

The built-in `Promise` remains suitable for delivering a one-shot result. It is not automatically equivalent to this design: Ask also retains a mutable callback locally and invokes it in the caller actor's context. A Promise-based implementation would need to preserve that callback ownership and dispatch behavior.

![Ask reply and timeout race](diagrams/ask-timeout-race.png)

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
