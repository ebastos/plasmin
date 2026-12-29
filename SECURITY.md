# Security Policy

## Supported versions

Security fixes go to the latest released version and the latest commit on `main`.

## Reporting a vulnerability

Please do not open a public issue for security problems.

Report vulnerabilities privately through GitHub's
[private vulnerability reporting](https://github.com/ebastos/plasmin/security/advisories/new).
Include:

- A description of the issue and its impact
- Steps to reproduce, or a proof-of-concept (for example a crafted `.torrent`, magnet link, peer message, or Web API request)
- The affected commit or version

You should get an acknowledgement within 7 days. Once a fix is ready, the
advisory will be published with credit to the reporter unless you prefer
to stay anonymous.

## Scope

In scope: the `plasmin` binary, its daemon, the Web API, the embedded browser
UI, and parsing of untrusted input (bencode, metainfo, peer wire, tracker, DHT).
