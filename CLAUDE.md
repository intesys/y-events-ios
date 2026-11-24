# CLAUDE.md

Guidance for Claude Code when working in this repository.

## Project

yEvents is an iOS library (Swift package, iOS 15+, no dependencies) with an offline-persistent
event queue that is sent when the device is online.

## Build & test

```bash
xcodebuild test -scheme yEvents -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.5'
```

Use a simulator from `xcrun simctl list devices available`. `swift test` does not work: the package is iOS only. After changes to the queue or to delivery,
also run with `-enableThreadSanitizer YES` and `-test-iterations 10`, and build with
`SWIFT_VERSION=6`.

## Architecture

- `EventsManager<T>` — entry point. `logEvent` stores the event and schedules a drain. A drain
  takes the front event, awaits `sendEventClosure`, records the delivery and removes the event.
  A failure stops it until the next trigger.
- `DrainGate` — one drain per queue directory in the whole process. A trigger that arrives during
  a drain runs afterwards. `DrainContext.isSending` stops a sender that logs events from
  triggering endless retries.
- `LogsStorage<T>` — FIFO of JSON chunks, under a process-wide lock, with atomic writes and no
  cache. Chunks that do not decode are deleted; chunks that cannot be read are kept. The
  `front.delivered` marker holds the id of the event sent but not yet removed.
- `LogsQueue<T>` — queue operations over the storage.
- `ConnectivityMonitor` — runs while it has observers. A cancelled `NWPathMonitor` cannot restart,
  so every start creates a new one.
- `HTTPEventSender` — transport for the queue. `EventsLogger` is separate: immediate, no queue.

## Rules

- Delivery is at least once. Never remove an event before its send succeeds.
- Keep publisher results on a serial queue: on a concurrent one the completion can overtake the
  value.
- `JSONSerialization` raises Objective-C exceptions: check `isValidJSONObject` first.
- A change to the on-disk format must not lose the events already stored.
- Tests use a temporary directory (`TemporaryDirectoryTestCase`) and no network.
