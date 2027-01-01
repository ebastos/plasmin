# Plasmin

BitTorrent client written in Blood 0.0.30 with a CLI, background daemon, browser UI, and qBittorrent-compatible Web API v2.

## Commands

- Test all packages: `blood test`
- Build binary: `blood build plasmin.main -o bin/plasmin`
- Embed web UI (required after editing `webui/index.html`): `python3 tools/embed.py`
- Loopback benchmark (byte-for-byte verified): `tools/bench.sh` (multi-seeder: `N=8 tools/bench.sh`)

## Modules

- `pkg/bencode` — Pure (`caps: []`) canonical bencode codec and raw info-dict span lookup.
- `pkg/metainfo` — Pure (`caps: []`) `.torrent`/magnet parsing, size/depth limits, path validation, SHA-1, hex/base32/URL codecs.
- `pkg/wire` — Pure (`caps: []`) peer wire messages (BEP 3/6/9/10/11), `Bitfield`, and `AddrKey` (`SipHash`).
- `pkg/tracker` — HTTP(S) and UDP (BEP 15) tracker announces, compact peer decoding.
- `pkg/dht` — Mainline DHT (BEP 5): KRPC, routing table, iterative `get_peers`/`announce_peer` (depends only on `bencode` and `wire`).
- `pkg/storage` — Piece-to-file `Layout`, positional I/O via shared pinned `Files` handle cache, move/delete/recheck.
- `pkg/engine` — `Session` state, `PiecePicker`, peer/disk/maintenance/tracker/DHT workers, choking, limits, JSON persistence.
- `app/plasmin` — CLI (`main.blood`, `local.blood`, `remote.blood`, `download.blood`), Web API v2 (`web.blood`, `web_auth.blood`, `sync.blood`), and embedded UI (`webui/index.html` → `webui_asset.blood`).

## Decisions

### Session lock vs off-lock workers

| Work | → Inside `Shared.with_mutex(s, ...)` | → Off-lock worker / handler |
| --- | --- | --- |
| State updates, claiming jobs, copying `View`/`Part` | Yes | — |
| Disk I/O, SHA-1 piece hashing, file moves, rechecks | — | Yes (`disk_worker`, `maintenance_worker`) |
| Socket I/O, remote `.torrent` HTTP fetch, `sync/maindata` JSON | — | Yes (`peer_io`, `url_worker`, `sync_main`) |

### HTTP(S) client: `tracker.http_fetch` vs raw `http.Client`

| Request target | → `tracker.http_fetch` | → `http.Client` directly |
| --- | --- | --- |
| External tracker announce or remote `.torrent` URL | Yes (falls back to `curl_get` on TLS 1.2 / 30x) | — |
| Local daemon Web API from CLI (`app/plasmin/remote.blood`) | — | Yes |

### Maps: `std.SecureMap` vs `Map`

| Key source | → `std.SecureMap.with_key(st.hash_key)` | → `Map` / `std.OrderedMap` |
| --- | --- | --- |
| Untrusted network peers (`known`, `failures`, `banned`, DHT) | Yes (keyed with `wire.AddrKey`) | — |
| Trusted/local data (categories, `WebSync` snapshots) | — | Yes |

### Blood 0.0.30 gates: raw descriptors and TLS

- **Descriptor integers ↔ `std.os.Fd`** (`std.os.from_raw` / `into_raw`): `from_raw` now needs `std.os.Libc`. `pkg/storage` (shared `Files` handle cache passes descriptor numbers across workers) and `pkg/engine` (dialed/accepted sockets travel as `i32` through channels) declare `ffi: Ffi {}` in their `package.blood`; every function that converts or transitively calls one carries `needs { std.os.Libc }`. Dependents set `allow_ffi: true` on their `Dep` edge, and roots (`main` and tests) `provide { std.os.Libc }`. Keep new descriptor-number handoff in the existing helpers (`close_raw`, `close_socket`, `pin`/`unpin`) rather than spreading `from_raw`.
- **HTTP client TLS:** `http.ClientFetch` needs `tls.Tls` (and `std.sys.TlsRoots`, provided by `std.sys.Host`). `app/plasmin/main.blood` provides `tls.Disabled` (cleartext-only, no FFI); HTTPS trackers and `.torrent` URLs still work through `tracker.http_fetch`'s `curl_get` fallback. `tls` is a direct `Dep` of `app/plasmin`, so no `Grant { via: ["http", "tls"] }` exists in `workspace.blood`.

## Workflows

### Adding a Web API v2 endpoint (`/api/v2/<group>/<method>`)

1. Add the mutation in `pkg/engine/api.blood` or view in `pkg/engine/views.blood`. Set `st.dirty = true` for session/settings/category/tag changes, `t.dirty = true` for per-torrent changes, and `st.limits_dirty = true` if limits changed.
2. If the endpoint is read-only, add `"<group>/<method>"` to `read_only()` in `app/plasmin/web_auth.blood` — everything else requires `POST`, calls `engine.apply_limits`, and invalidates `WebSync`.
3. Wire the route handler in `app/plasmin/web.blood` (`api_app`, `api_transfer`, `api_torrents_collection`, `api_torrent_action`, or `api_torrent_detail`).
4. If exposing on the CLI, add dispatch in `app/plasmin/remote.blood` and register any new value-taking flag in `takes_value()` in `app/plasmin/main.blood`.
5. Add tests in `app/plasmin/web_tests.blood` (and `app/plasmin/cli_tests.blood` if CLI changed) and run `blood test`.

### Editing the browser UI

1. Edit `webui/index.html` (never include the two-character sequence `"#` — it terminates the Blood raw string literal).
2. Run `python3 tools/embed.py` to regenerate `app/plasmin/webui_asset.blood`.
3. Run `blood build plasmin.main -o bin/plasmin` and `blood test`.

## Code templates

### Mutating `Ready` vs `Pending` torrent state (`pkg/engine/api.blood`)

```blood
if st.torrents[i].with_ready({ t, mut rt =>
    rt.picker.set_file_prios(rt.layout, parsed, prio, t.first_last_first)
}).is_none() {
    let _ = st.torrents[i].with_pending { _, mut mf =>
        for f in parsed { if f < mf.file_prio.len() { mf.file_prio[f] = prio } }
    }
}
st.torrents[i].dirty = true
```

Use `with_ready` / `with_pending` (and `st.with_torrent_id`) instead of manual `std.mem.replace` on `t.body`.

### Claim-lock / work-off-lock / finish-lock (`pkg/engine/run.blood`)

```blood
let mv = std.sync.Shared.with_mutex(s, { mut st => claim_move(mut st) })
if mv is .Some(m) {
    let nl = m.1.clone()
    let_go(files, nl.file_paths())
    let r = try nl.move_to(m.2)
    let why = if r is .Err(e) { "${e.kind.message()} ${e.path}" } else { "" }
    std.sync.Shared.with_mutex(s, { mut st => finish_move(mut st, m.0, move nl, why) })
}
```

## Do / don't

- **Do not** edit `app/plasmin/webui_asset.blood` directly.
  **Do** edit `webui/index.html` and run `python3 tools/embed.py`.
- **Do not** call `std.sys.Clock.sleep` in engine worker loops (blocks shutdown).
  **Do** call `engine.sleep_ms(ms)`, which uses a cancellable `WaitFlag`.
- **Do not** move or delete torrent files while handles remain cached in `storage.Files`.
  **Do** call `let_go(files, layout.file_paths())` (`storage.release_paths`) first so workers unpin and close descriptors.
- **Do not** add capabilities to `pkg/bencode`, `pkg/metainfo`, or `pkg/wire`.
  **Do** keep those packages `caps: []` and place I/O in `pkg/storage`, `pkg/tracker`, `pkg/dht`, or `pkg/engine`.
- **Do not** subtract unsigned monotonic timestamps without ordering (`now - last_ns` faults on underflow in Blood).
  **Do** guard with `if now >= last_ns` (see `Bucket.take` and `WebSync.fresh`).
- **Do not** nest `Session` (`s`) and `WebSync` (`w`) mutex locks.
  **Do** acquire and release one mutex before locking the other (see `sync_main` and `PlasminWeb.handle` in `app/plasmin/web.blood`).

## Gotchas

- **Dirty flags gate persistence (`pkg/engine/persist.blood`):** `collect_saves` skips `session.json` unless `st.dirty` is set and skips `<hash>.json` unless `t.dirty` is set; forgetting either silently drops state across restarts.
- **BEP 47 padding files:** files with `f.pad == true` are forced to priority `0`, omitted from `Layout.parts()` and `Layout.file_paths()`, never written to disk, and read back as zeros.
- **CLI option parsing (`app/plasmin/main.blood`):** any `-`/`--` argument without `=` is treated as a boolean flag unless its name is listed in `takes_value()`.
- **Torrent limits and symlinks:** `pkg/metainfo` enforces `MAX_TORRENT_BYTES` (64 MiB), `MAX_PIECES`, `MAX_FILES`, `MAX_PIECE_LENGTH`, and `segment_ok`; `pkg/storage` refuses to write through symlinks. Keep all path/metadata validation there.
