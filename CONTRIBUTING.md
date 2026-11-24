# Contributing to yEvents

Thanks for your interest in improving yEvents!

## Code of Conduct

This project adheres to a [Code of Conduct](CODE_OF_CONDUCT.md). By participating you
are expected to uphold it.

## Getting started

1. Fork and clone the repository.
2. Open `Package.swift` in Xcode, or build from the command line.

The package has no external dependencies.

### Build & test

The library uses iOS only, so tests run on a simulator. Replace its name
and OS with one listed by `xcrun simctl list devices available`:

```bash
xcodebuild test -scheme yEvents -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.5'
```

Changes to the queue or to delivery should also pass with Thread Sanitizer and repetitions:

```bash
xcodebuild test -scheme yEvents -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.5' -enableThreadSanitizer YES -test-iterations 10
```

The demo in `Examples/Demo` must still build, and CI runs all of these on every pull request.
The library must also build in Swift 6 mode (`SWIFT_VERSION=6`).

## Making changes

- Keep changes focused; one logical change per pull request.
- Match the existing Swift style.
- Add or update tests for behavioral changes. Tests must not use the network.
- Update [CHANGELOG.md](CHANGELOG.md) under the `Unreleased` section.
- Do not commit secrets, API keys, certificates or provisioning profiles.

## Pull request process

1. Create a topic branch from `main`.
2. Ensure the build and tests pass locally.
3. Open a pull request describing **what** changed and **why**.
4. Link any related issue.

## Reporting bugs / requesting features

Use the GitHub issue templates. Include reproduction steps, expected vs actual
behavior, and environment details (iOS version, device).
