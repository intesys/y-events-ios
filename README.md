# yEvents

[![License](https://img.shields.io/badge/license-Apache%202.0-blue.svg)](LICENSE)
![Platform](https://img.shields.io/badge/platform-iOS%2015%2B-green.svg)
![SPM](https://img.shields.io/badge/SPM-compatible-orange.svg)

A lightweight iOS library for **collecting, queuing and delivering analytics-style events**.
Events are kept in a persistent on-device queue and sent when the device is online, so they
survive offline periods, failed requests and app restarts.

It has no third-party dependencies, and the transport is pluggable.

## Features

- **Persistent queue** — events are stored on disk before they are sent.
- **At-least-once delivery** — an event leaves the queue only after its send succeeds.
- **Connectivity-aware** — the queue is sent again when the device comes back online.
- **Your own event types** — any `Codable & Sendable` type.
- **Pluggable transport** — your own closure, or the built-in `HTTPEventSender`.

## Requirements

- iOS 15+
- Swift tools 5.9+ (the library also builds in Swift 6 language mode)

## Installation

Add the package to your `Package.swift`, or in Xcode with **File > Add Package Dependencies**:

```swift
dependencies: [
    .package(url: "https://github.com/intesys/y-events-ios.git", from: "3.0.0")
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "yEvents", package: "y-events-ios")
    ])
]
```

## Quick start

```swift
import Foundation
import yEvents

struct AppEvent: Codable, Sendable {
    let name: String
    let properties: [String: String]
}

// Keep the manager alive, for example in your app delegate.
let manager = EventsManager<AppEvent>(queueName: "analytics")

// The built-in transport: a JSON POST for each event.
manager.useHTTPSender(url: URL(string: "https://your-backend.example/events")!)

// Stored at once, and sent when the device is online.
manager.logEvent(event: AppEvent(name: "screen_view", properties: ["screen": "home"]))
```

### Custom transport

```swift
manager.sendEventClosure = { event in
    // Return only once the event is delivered; throw to keep it queued.
    try await myBackend.deliver(event)
}
```

The closure must wait for the outcome. One that starts a request and returns immediately
tells the queue that the event was delivered. It should also have its own timeout, because
the queue waits for it.

### Observing the queue

```swift
manager.eventsQueueChangedClosure = { size in
    Task { @MainActor in /* update the UI */ }
}
manager.connectionStatusChangedClosure = { isConnected in
    Task { @MainActor in /* update the UI */ }
}
```

Both may be called off the main thread.

### Lifecycle

`pause()` stops reacting to connectivity changes and `resume()` starts again. While paused,
`logEvent` and `checkConnection` still send the queue.

## How delivery works

- Events are sent one at a time, in order.
- If a send throws, the event stays queued and sending stops. It is tried again on the next
  `logEvent`, `checkConnection` or connectivity change. There is no timed retry.
- An event that always fails holds back the ones after it. To discard it, return from the
  closure instead of throwing.
- An event can be sent twice if the app dies right after a send: the backend should tolerate it.
- The queue keeps about 1000 events. Past that, the oldest ones are dropped.
- `logEvent` returns `false` if the event could not be stored.

### Storage

Each queue has a directory inside Application Support, excluded from backups. Its name is
`queueName` or, by default, the name of the event type. Pass a stable `queueName` if you
could rename the type. If a stored event no longer decodes, its chunk of up to 10 events is
discarded.

## Demo

[`Examples/Demo`](Examples/Demo) is a SwiftUI app that simulates offline periods and server
failures, without a backend. Open `Demo.xcodeproj` and run it.

## Sending without a queue

`EventsLogger` sends each event immediately and reports the outcome, without keeping the
events that fail. Use `EventsManager` when delivery matters.

## Privacy

The package includes a privacy manifest. The library sends only the events you log, where you
choose. `UserID.userID` is an optional random installation identifier: if you add it to your
events, declare it in your app's privacy manifest.

## Upgrading from 2.x

See [MIGRATION.md](MIGRATION.md).

## Contributing

Contributions are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md) and our
[Code of Conduct](CODE_OF_CONDUCT.md).

## Security

To report a vulnerability, see [SECURITY.md](SECURITY.md).

## License

Licensed under the [Apache License 2.0](LICENSE). Copyright © 2026 Intesys s.r.l.
