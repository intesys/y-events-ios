# Migrating from 2.x to 3.0

## Requirements

iOS 15 and Swift tools 5.9. The package is distributed with Swift Package Manager only.

The repository is now `https://github.com/intesys/y-events-ios.git`, so the package is referenced as
`y-events-ios`, for example `.product(name: "yEvents", package: "y-events-ios")`. The module is
still `yEvents`.

## EventsManager

- The event type must be `Codable & Sendable`.
- `EventsManager` is `final`.
- `sendEventClosure` is `@Sendable (T) async throws -> Void`. Existing closures may still
  compile, but **must now wait for the outcome**: an event is removed as soon as the closure
  returns, and kept if it throws.
- Without a sender, events stay queued. In 2.x they were discarded.
- Sending is asynchronous and off the main thread: `logEvent` does not wait for it.
- The other closures are `@Sendable` and may run off the main thread.
- `logEvent` returns a `Bool`, which can be ignored.
- `pause()` affects only its own manager, and `resume()` now works.

```swift
// 2.x
manager.sendEventClosure = { event in
    logger.log(withName: event.name, parameters: event.parameters, handleParameters: false)
}

// 3.0
manager.useHTTPSender(url: url, headers: ["Authorization": key])
```

## Pending events

The queue moved from `Documents/logs` to Application Support. Events left by 2.x are imported
when a manager is created, if they decode as its event type. With several managers,
the first one whose type decodes a file takes it. Other files in `Documents/logs` are not
touched.

## ConnectivityMonitor

To replace it, override `start`, `stop` and `isConnected`, and call
`connectionStateChanged(_:)` on every change. `checkConnection` can no longer be overridden.

## EventsLogger

- The `handleParameters` argument has no effect and is deprecated.
- Parameters that are not valid JSON are reported as `EventsLoggerError.invalidParameters`.
- A type that conforms to `EventsLoggerProtocol` must provide `urlSession`, and no longer
  needs to be a `URLSessionDelegate`.
- A challenge is handled only by `urlSessionChallengeClosure`.
- `eventsLoggerConfiguration` is set on init and cannot change.

## Other

- `App` is renamed to `EventKeys`: the old name clashed with `SwiftUI.App`.
- `UserID` is an enum, and `userID` is public.
