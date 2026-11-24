# Security Policy

## Reporting a vulnerability

If you discover a security vulnerability in yEvents, please report it privately.

- **Do not** open a public GitHub issue for security problems.
- Email the maintainers at **security@intesys.it** with:
  - a description of the issue,
  - steps to reproduce,
  - the affected version,
  - any potential impact you have identified.

You will receive an acknowledgement, and we will keep you informed as the issue is
investigated and resolved. Please allow reasonable time for a fix before any public
disclosure.

## Supported versions

Security fixes are provided for the latest released version. Older versions are
addressed on a best-effort basis.

## Scope note

This repository is a client-side iOS library. Do not commit secrets (API keys, tokens,
signing certificates or provisioning profiles).

Anything an app ships can be read by whoever inspects it: do not put privileged
credentials in the headers of `HTTPEventSender` or in the `apiKey` of `EventsLogger`.
