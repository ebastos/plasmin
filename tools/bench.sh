#!/usr/bin/env bash
# Loopback throughput benchmark: N Plasmin seeders -> one Plasmin leecher.
#
#   tools/bench.sh                          one seeder, 1 GiB of random data, 3 runs
#   N=8 tools/bench.sh                      eight seeders
#   SIZE_MB=256 PIECE=262144 RUNS=5 tools/bench.sh
#
# Speed is read from the leecher's own "done:" line, which runs from the first block received
# to the last piece written. Process startup, peer discovery and shutdown are not counted.
# The source file is read once before each run so the seeders serve it from memory.
# CPU time is for the whole leecher process. Every run compares the result with the source
# byte for byte, and the script exits non-zero if any run fails.
#
# Variables: B (binary), D (work dir), N (seeders), SIZE_MB, PIECE (bytes, default automatic),
# RUNS, T (seconds allowed per run), BASE (first TCP port; the leecher uses BASE, seeders BASE+1..).
# KEEP_LOGS=1 keeps each run's leecher output as $D/leech-runN.log.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
B=${B:-$ROOT/bin/plasmin}
D=${D:-/tmp/plasmin-bench}
N=${N:-1}
SIZE_MB=${SIZE_MB:-1024}
PIECE=${PIECE:-}
RUNS=${RUNS:-3}
T=${T:-120}
BASE=${BASE:-52100}

[ -x "$B" ] || { echo "bench: no binary at $B (build it, or set B=)" >&2; exit 2; }

DATA=$D/seed/bench-$SIZE_MB.bin
TOR=$D/bench-$SIZE_MB-${PIECE:-auto}.torrent
pids=""

cleanup() {
  for p in $pids; do
    pkill -P "$p" 2>/dev/null
    kill "$p" 2>/dev/null
  done
}
trap cleanup EXIT
trap 'exit 130' INT TERM

mkdir -p "$D/seed" "$D/state"

# test data and its torrent, made once and reused
want=$((SIZE_MB * 1048576))
have=$({ wc -c < "$DATA"; } 2>/dev/null | tr -d ' ')
if [ "${have:-0}" != "$want" ]; then
  echo "bench: writing $SIZE_MB MiB of random data to $DATA"
  dd if=/dev/urandom of="$DATA" bs=1048576 count="$SIZE_MB" 2>/dev/null || { echo "bench: cannot write $DATA" >&2; exit 2; }
  rm -f "$TOR"
fi
if [ ! -f "$TOR" ] || [ "$DATA" -nt "$TOR" ]; then
  if [ -n "$PIECE" ]; then
    "$B" create "$DATA" -o "$TOR" --piece-size "$PIECE" > /dev/null || { echo "bench: cannot create $TOR" >&2; exit 2; }
  else
    "$B" create "$DATA" -o "$TOR" > /dev/null || { echo "bench: cannot create $TOR" >&2; exit 2; }
  fi
fi
IH=$("$B" magnet "$TOR" | sed -n 's/.*btih:\([0-9a-fA-F]\{40\}\).*/\1/p' | head -1)
[ -n "$IH" ] || { echo "bench: cannot read the info hash of $TOR" >&2; exit 2; }

# seeders
magnet="magnet:?xt=urn:btih:$IH"
i=1
while [ "$i" -le "$N" ]; do
  port=$((BASE + i))
  rm -rf "$D/state/seed$i"
  "$B" download "$TOR" -o "$D/seed" --seed --skip-check --no-dht --port "$port" --state "$D/state/seed$i" > "$D/seed$i.log" 2>&1 &
  pids="$pids $!"
  magnet="$magnet&x.pe=127.0.0.1:$port"
  i=$((i + 1))
done
i=1
while [ "$i" -le "$N" ]; do
  tries=0
  until grep -q "stalledUP\|uploading" "$D/seed$i.log" 2>/dev/null; do
    tries=$((tries + 1))
    if [ "$tries" -gt 300 ]; then
      echo "bench: seeder $i did not start; last lines of $D/seed$i.log:" >&2
      tr '\r' '\n' < "$D/seed$i.log" | tail -3 >&2
      exit 1
    fi
    sleep 0.2
  done
  i=$((i + 1))
done

echo "bench: $SIZE_MB MiB, $N seeder(s), $RUNS run(s), $("$B" info "$TOR" 2>/dev/null | grep -i 'piece' | head -1 | sed 's/^ *//')"

field() { printf '%s\n' "$1" | sed -n "s/$2/\\1/p"; }

rates=""
failed=0
run=1
while [ "$run" -le "$RUNS" ]; do
  rm -rf "$D/leech" "$D/state/leech"
  mkdir -p "$D/leech"
  # let the previous run's writes and its delete reach the disk, or they slow this run down
  sync
  sleep 1
  # have the source in memory, so every run measures the client and not how fast the disk
  # hands the seeders a file the system has dropped from its cache
  cat "$DATA" > /dev/null
  TIMEFORMAT='%U %S'
  ( { time "$B" download "$magnet" -o "$D/leech" --no-dht --port "$BASE" --state "$D/state/leech" > "$D/leech.log" 2>&1; } 2> "$D/time.txt" ) &
  lp=$!
  pids="$pids $lp"
  waited=0
  while kill -0 "$lp" 2>/dev/null; do
    if [ "$waited" -ge $((T * 5)) ]; then
      pkill -P "$lp" 2>/dev/null
      kill "$lp" 2>/dev/null
      break
    fi
    sleep 0.2
    waited=$((waited + 1))
  done
  wait "$lp" 2>/dev/null

  [ -n "${KEEP_LOGS:-}" ] && cp "$D/leech.log" "$D/leech-run$run.log"
  line=$(tr '\r' '\n' < "$D/leech.log" | grep '^done: ' | tail -1)
  rate=$(field "$line" '.* s, \([0-9.]*\) MiB\/s;.*')
  secs=$(field "$line" '.* bytes in \([0-9.]*\) s, .*')
  first=$(field "$line" '.*first data after \([0-9.]*\) s.*')
  wasted=$(field "$line" '.*wasted \([0-9]*\) bytes.*')
  mem=$(field "$line" '.*peak memory \([0-9]*\) MiB.*')
  cpu=$(awk '{ printf "%.2f", $1 + $2 }' "$D/time.txt" 2>/dev/null)
  per_gib=$(awk -v c="${cpu:-0}" -v m="$SIZE_MB" 'BEGIN { printf "%.2f", c * 1024 / m }')
  if [ -z "$rate" ]; then
    echo "run $run: FAILED, no completion within $T s; last lines of $D/leech.log:"
    tr '\r' '\n' < "$D/leech.log" | tail -3 | cut -c1-200
    failed=1
  elif ! cmp -s "$DATA" "$D/leech/$(basename "$DATA")"; then
    echo "run $run: FAILED, the downloaded file differs from the source"
    failed=1
  else
    echo "run $run: $rate MiB/s  ($secs s, first data after $first s, cpu $cpu s = $per_gib s/GiB, peak memory $mem MiB, wasted $wasted bytes)  verified"
    rates="$rates $rate"
  fi
  run=$((run + 1))
done

if [ "$failed" -ne 0 ]; then exit 1; fi
count=$(printf '%s\n' $rates | wc -l | tr -d ' ')
median=$(printf '%s\n' $rates | sort -n | sed -n "$(((count + 1) / 2))p")
echo "median: $median MiB/s"
