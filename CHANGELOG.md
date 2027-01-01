# Changelog

All notable changes to Plasmin are documented in this file.
Versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [v0.1.1] - 2027-01-01

### Changed

- Upgraded to Blood 0.0.30 (was 0.0.26): workspace toolchain pin, `http`/`tls`/`schedule`
  dependency refresh, `std.os.Libc` wiring for raw-descriptor handoff in `pkg/storage` and
  `pkg/engine`, and a `tls.Disabled` provider for the `http.ClientFetch` TLS gate
  (HTTPS still goes through the `curl_get` fallback). No behavior change; all 157 tests
  and the byte-for-byte loopback benchmark pass.

## [v0.1.0] - 2026-12-29

### Added

- Initial public version: CLI, daemon, browser UI, qBittorrent-compatible Web API,
  BitTorrent download/seed engine, DHT, trackers, and torrent creation.
