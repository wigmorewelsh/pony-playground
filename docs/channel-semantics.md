# Channel semantics and API

This document records reference semantics from Concurrent ML (CML), Rust's standard `mpsc` channels, and .NET's `System.Threading.Channels`, then proposes a high-level API for an actor-backed Pony work channel. The proposal is asynchronous and buffered; it is not CML rendezvous semantics.

## Shared channel model

A channel transfers typed messages from writers to readers. Multiple writers and readers may be supported, depending on the channel implementation. Channels are commonly used to distribute work: each message is consumed by one reader. This differs from pub-sub broadcast, where each subscriber receives a copy.

The main variation is what happens when a writer sends and no reader is ready, or when the channel has reached its capacity. A channel may rendezvous directly, buffer messages without a fixed bound, wait for buffer space, reject a write, or drop messages according to a configured policy.

## Concurrent ML: rendezvous and event choice

CML channels provide synchronous rendezvous. A send completes only when a matching receive participates, and a receive completes only when a matching send participates. The value is transferred as part of that synchronization; a successful send is not merely an enqueue operation.

CML separates describing communication from synchronizing on it. Send and receive operations produce events; events can be composed into a choice. Synchronization waits until an alternative can communicate, commits to one selected event, and leaves the others unselected. This supports waiting on several channels or combining communication with events such as timeouts without polling each endpoint.

CML's basic rendezvous description does not establish a universal fairness or ordering rule when multiple operations are simultaneously eligible. Such guarantees depend on the specific implementation.

## Rust standard channels

Rust's `std::sync::mpsc` provides multi-producer, single-consumer FIFO channels. Its unbounded `channel` permits sends without waiting for receiver capacity. `sync_channel` uses a fixed-size buffer: a send waits for space when full, and a capacity of zero gives rendezvous behavior. The receiver can block, wait with a timeout, or attempt a non-blocking read. Sender or receiver disconnection is reported as an error.

The standard `mpsc` receiver is single-consumer; cloned senders allow multiple producers. This API does not provide CML-style composable choice over send/receive events.

## .NET Channels

.NET's `System.Threading.Channels` supports asynchronous producer/consumer communication, including bounded and unbounded channels. Channels can be configured for multiple readers and writers or for single-reader/single-writer use. Readers can consume items individually or asynchronously enumerate available items.

A bounded channel has a configured capacity. Its full mode can wait for room or drop writes/items according to the selected policy. Writers can use asynchronous write/wait operations or attempt a non-blocking write. Completion allows a writer to signal that no more items will be written; readers can drain remaining items and then observe completion.

## Batching

Batching is a consumer-side reading strategy rather than a guarantee shared by these APIs. Rust's receiver offers iteration and non-blocking iteration over available messages. .NET's reader supports asynchronous enumeration, which can be grouped into application-defined batches. CML's rendezvous semantics transfer one communication value at a time; batching would be layered above those events.

A channel actor can expose an explicit batch receive operation, or allow the consumer to drain currently queued items up to a size limit. Those choices affect when work becomes visible and need separate semantics from capacity and backpressure.

## Pub-sub distinction

These channels describe work or message transfer where each item is taken by a reader. They do not inherently broadcast each item to every reader. Pub-sub needs separate subscription and fan-out behavior, including what happens when an individual subscriber is slow or disconnected.

## Work items with completion promises

A common work-queue pattern sends each item together with a future/promise representing that item's eventual result. The publisher can enqueue one or more items, retain their promises, and wait for whichever set of results it needs. One or more workers take batches, perform work for the items, and complete each item's promise with its result or failure. Batch ownership does not combine the per-item completion signals: each promise is completed for its own work item.

![Sequence diagram: publisher enqueues work with completion promises; workers consume batches and complete each item's promise](images/channel-workflow.png)

The enqueue acknowledgement and work completion are separate events. Enqueue acceptance confirms that the channel accepted the item and its completion handle; the promise signals that processing finished. If enqueue fails, the publisher must not wait on a promise for work that was never accepted. Each accepted item's promise should reach one terminal outcome, success or failure, so publishers can finish waiting without hanging on failed work.

## Proposed high-level API

The channel coordinator owns the FIFO queue and delivery policy. Publisher and worker actors should receive only the contracts they need: a write contract for publishers and a read contract for workers. In Pony, interfaces and traits express those contracts; they are capabilities on the same channel actor, not separate forwarding actors.

Conceptually:

```pony
let (sender, receiver) = Channel[Job].bounded(env, capacity = 256)

sender.write(job, reply_to)
receiver.read(reply_to)
receiver.read_batch(max_items = 32, reply_to)
sender.close(reply_to)
```

This notation describes the public shape, not finalized Pony syntax. Operations use reply capabilities/actors because channel calls are asynchronous. A successful write reply means the channel accepted responsibility for the item; it does not mean a consumer has processed it. A read reply returns one item or an explicit terminal/empty result. A batch read returns up to the requested maximum, preserving FIFO order.

The initial channel is multi-producer, multi-consumer, FIFO work distribution: every accepted item is delivered to at most one consumer. Multiple consumers compete for queued items; this is not broadcast. The channel should support bounded capacity first. An unbounded mode can be added if its memory-growth implications are acceptable.

### Writes and backpressure

When capacity is available, a write is accepted and queued. When full, the default policy is to retain the pending write request and accept it when a read frees capacity. The producer receives its acceptance reply only when the item enters the bounded queue. This makes backpressure observable without blocking an actor's thread.

A non-blocking `try_write` variant should return an immediate result: accepted or full/closed. Drop policies are not part of the initial API; callers should not lose work silently. The channel must define a maximum number of pending write requests, or another way to bound memory while writers are waiting. If pending writers are bounded, writes beyond that limit must receive an explicit `full`/rejected result rather than being silently dropped.

### Reads and batching

A read request waits when the queue is empty and the channel remains open. On enqueue, the channel satisfies waiting reads before retaining the item in the queue. With multiple waiting readers, one eligible reader receives each item. The initial spec does not promise fairness among concurrent readers or writers unless tests and implementation establish a particular ordering guarantee.

`read_batch(max_items)` waits for at least one item, then returns up to `max_items` currently available items in FIFO order. It may return fewer than the maximum; it does not wait to fill a batch. This keeps batching latency bounded by availability rather than a batch-fill timeout. A future timed batch operation could provide a separate maximum-wait option.

A consumer can issue another batch read after processing the returned batch. The channel does not batch by broadcasting one batch to every consumer; batches are competing work assignments.

### Completion and closure

The sender handle can request closure once. Closure rejects later writes, wakes pending readers when no more items can arrive, and allows already accepted queued items to drain. Readers observe the terminal result only after the queue is empty. Pending writes that have not been accepted when closure takes effect receive a closed result.

Because sender handles may be copied, dropping one handle cannot safely mean global closure unless the API tracks handle lifetime. The first version uses explicit `close`; it does not infer closure from a single sender disappearing. Closing is idempotent and subsequent close requests report that the channel is already closed or succeed as no-ops; the exact reply can be chosen during implementation.

### Errors and results

Operations distinguish at least these outcomes:

- Write accepted, full/rejected, or closed.
- Read delivered an item/batch, or channel closed and drained.
- Invalid batch size, such as zero, rejected explicitly.

Actor termination and lost reply recipients are lifecycle concerns; they must not be reported as successful delivery. The channel cannot guarantee processing completion from a write acknowledgement. Applications needing that guarantee should include a job identifier and have consumers acknowledge completion separately.

### Implementation and tests

The channel implementation is in [`channel/work_writer.pony`](../channel/work_writer.pony), and the current PonyTest suite is in [`test/channel.pony`](../test/channel.pony). It covers FIFO batch delivery, writes waiting for capacity, close-and-drain behavior, invalid batch sizes, and a 20,000-item run with four workers. The channel actor exposes separate read and write capabilities; publishers receive `WorkWrite`, while workers receive `WorkRead`.

The suite can be compiled and run directly from the repository root with:

```text
ponyc -o build/channel-tests -b channel-tests test
build/channel-tests/channel-tests --sequential
```

### Non-goals for this API

The initial API is a work queue, not CML's composable event system, not a synchronous rendezvous channel, and not pub-sub. It does not promise select/choice across channels, broadcast, work stealing, priority ordering, timed reads, retries, or exactly-once processing. These can be separate abstractions or later extensions with their own semantics.

## Sources

- [Concurrent ML overview](https://www.cs.cmu.edu/~crary/819-f09/Reg98.pdf), John Reppy, *Concurrent Programming in ML*.
- [CML library interface](https://smlfamily.github.io/Basis/concurrent.html), Standard ML Basis Library, Concurrent ML interface.
- [Rust `std::sync::mpsc`](https://doc.rust-lang.org/std/sync/mpsc/index.html).
- [Rust `sync_channel`](https://doc.rust-lang.org/std/sync/mpsc/fn.sync_channel.html).
- [Rust `Receiver`](https://doc.rust-lang.org/std/sync/mpsc/struct.Receiver.html).
- [.NET Channels](https://learn.microsoft.com/en-us/dotnet/core/extensions/channels).
- [.NET bounded-channel full modes](https://learn.microsoft.com/en-us/dotnet/api/system.threading.channels.boundedchannelfullmode).
