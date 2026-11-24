# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [3.0.0] - 2026-11-24

First open-source release. To upgrade from 2.x, see [MIGRATION.md](MIGRATION.md).

### Added
- `HTTPEventSender` and `EventsManager.useHTTPSender`.
- `queueName`, to give each queue its own directory.
- Import of the events left pending by 2.x.
- `EventsLoggerError.invalidParameters`.
- Privacy manifest, SPM test target and open-source documents.

### Changed
- **Breaking:** `sendEventClosure` is `async throws`, and an event is removed only after it
  returns.
- **Breaking:** the event type must be `Sendable`; closures are `@Sendable`.
- **Breaking:** `EventsManager` is `final`; `ConnectivityMonitor` is replaced by overriding
  `start`, `stop` and `isConnected`.
- **Breaking:** `EventsLoggerProtocol` requires `urlSession` instead of `URLSessionDelegate`.
- **Breaking:** `App` is renamed to `EventKeys`, because it clashed with `SwiftUI.App`.
- **Breaking:** the minimum version is iOS 15.
- `logEvent` returns whether the event was stored.
- The queue is stored in Application Support and excluded from backups.
- The library builds in Swift 6 language mode.
- Any 2xx status counts as a success.

### Deprecated
- The `handleParameters` argument.

### Removed
- Xcode project and workspace: the package is built with SPM.

### Fixed
- Events lost when a send failed or no sender was set.
- Events lost or sent twice with concurrent access.
- A corrupt file blocked the queue and sent it into an endless loop.
- `clear` deleted files of the host app.
- `pause` was irreversible, and a second manager disconnected the first one.
- Crash of `EventsLogger` with nil or non-JSON parameters.
- `EventsLogger` could lose the outcome of a request, and leaked a session for each event.

### Security
- The documented example for authentication challenges now validates the certificate.

## [2.1.0] - Previous internal release

- Last release before the project became open source.
