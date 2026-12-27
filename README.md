# Plasmin

A BitTorrent client written in [Blood](https://hol.org/blood-lang), with a command line, a background daemon, a browser UI, and a qBittorrent-compatible Web API.

Status: early. It downloads and seeds real torrents and magnet links today, but it is not yet a full replacement for qBittorrent. See [Feature parity](#feature-parity).

## Build

Needs Blood 0.0.25 and Clang 16+ (macOS 15+ arm64, Linux x86-64-v3 or arm64; Windows is experimental upstream).

```sh
blood test                                  # unit tests for every package
python3 tools/embed.py                      # after editing webui/index.html
blood build plasmin.main -o bin/plasmin
```

## Use

```sh
# one-shot download (exits when done; --seed keeps seeding)
plasmin download "magnet:?xt=urn:btih:..." -o ~/Downloads
plasmin download ubuntu.torrent --sequential

# daemon with web UI on http://127.0.0.1:8080
plasmin daemon --state ~/.config/plasmin -o ~/Downloads --port 6881 --web-port 8080

# remote control (same Web API the browser uses)
plasmin add "magnet:?xt=urn:btih:..." --category linux --tags iso
plasmin list --filter downloading
plasmin files e75a1a6b
plasmin prio e75a1a6b --files 0,2 --prio 0
plasmin pause all
plasmin set-pref max_active_downloads=5 dl_limit=2000000

# local tools
plasmin info file.torrent
plasmin magnet file.torrent
plasmin create ./folder -o folder.torrent -t udp://tracker.opentrackr.org:1337/announce
```

Run `plasmin help` for every command. Set `PLASMIN_URL` to point remote commands at another daemon. Set a web password with `--password` or the `web_ui_password` preference; when it is empty, no login is required, so keep the web UI on `127.0.0.1` in that case.

## Layout

Each package is independent and has its own tests.

| Package | Purpose |
|---|---|
| `pkg/bencode` | Bencode decode/encode (canonical), raw span lookup for info-hashes |
| `pkg/metainfo` | `.torrent` parsing, info-hash, magnet links (hex and base32), hex/base32/URL codecs |
| `pkg/wire` | Peer wire protocol: handshake, all BEP 3/6/10 messages, bitfields, ut_metadata, ut_pex |
| `pkg/tracker` | HTTP(S) and UDP (BEP 15) announces, compact peer lists |
| `pkg/dht` | Mainline DHT (BEP 5): KRPC, routing table, iterative get_peers, announce_peer, answering queries |
| `pkg/storage` | Maps pieces onto files, positional reads/writes, hash checking, move and delete |
| `pkg/engine` | Session state, piece picker, peer/tracker/DHT/checker workers, choking, queueing, limits, resume data, status views |
| `app/plasmin` | CLI, daemon, Web API (`/api/v2/...`), embedded web UI |

Concurrency: one shared session behind a mutex, served by fixed pools of worker tasks (outgoing peers, incoming peers, trackers, DHT, file checker, manager) plus the HTTP server.

## Feature parity

Compared with qBittorrent 5.

Done:

- Magnet links: `xt` (hex and base32), `dn`, `tr`, `ws`, `x.pe`, `xl`, `so` (BEP 53); metadata download from peers (BEP 9)
- DHT (BEP 5), peer exchange (BEP 11), fast extension (BEP 6), extension protocol (BEP 10)
- HTTP, HTTPS and UDP trackers; multi-tracker lists (BEP 12); tracker add, edit, remove
- Rarest-first picking, endgame, snubbed-peer handling, sequential download, first/last piece priority
- File priorities (skip, normal, high, maximum), padding files (BEP 47), private torrents (BEP 27)
- Tit-for-tat choking with an optimistic unchoke slot
- Global, per-torrent and alternative speed limits
- Queueing (max active downloads, uploads, torrents), force start, queue positions
- Share limits by ratio and seeding time, with pause/remove/remove-with-files actions
- Incomplete download folder (`temp_path_enabled`, `temp_path`), moved to the save path on completion
- Adding .torrent files by http(s) URL through the Web API
- Categories with save paths, tags, rename, set location (moves files), recheck, reannounce
- Banned IP list, manual peer adding
- Fast resume across restarts
- Torrent creator, `.torrent` export, magnet copy
- qBittorrent Web API v2: auth, app, log, transfer, sync/maindata, torrents (info, properties, files, trackers, peers, pieceStates, add with multipart upload, and all common actions), so tools that speak the qBittorrent API can drive it
- Browser UI: list with sorting and filters, status/category/tag sidebar, detail tabs (general with piece map, trackers, peers, content with priorities, log), add dialog with file upload and drag and drop, context menu, settings, alt-speed toggle, dark mode

Not done yet:

- Protocol encryption (MSE/PE) and uTP (BEP 29); TCP only
- IPv6 peers and trackers; Local Service Discovery (BEP 14); UPnP / NAT-PMP port mapping
- Downloading from web seeds (BEP 19 URLs are parsed and kept, not used)
- BitTorrent v2 and hybrid torrents (BEP 52)
- RSS feeds and auto-download rules, search plugins, watched folders
- IP filter files, proxies, super seeding, scrape, HTTPS for the web UI
- Incoming peers are accepted, but their address is not recorded yet

Known limits:

- Blood's TLS library only speaks TLS 1.3. For HTTPS trackers on TLS 1.2 (Ubuntu's, for example) Plasmin falls back to the system `curl`.
- Blood is pre-alpha and its crypto and TLS are unaudited.
