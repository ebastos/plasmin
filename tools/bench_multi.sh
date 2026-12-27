#!/bin/bash
# N seeders -> 1 leecher over loopback.
set -u
B=${B:-/Users/main/src/plasmin/bin/plasmin}
D=/tmp/bench
N=${N:-8}
TOR=${TOR:-big256.torrent}
IH=${IH:-9be031130416d721cc40a102bd2c36fad994339b}
pkill -f "plasmin-bench" 2>/dev/null; sleep 1
rm -rf $D/leech $D/state; mkdir -p $D/leech $D/state
pe=""
for i in $(seq 1 $N); do
  port=$((52100+i))
  (set -m; exec -a plasmin-bench-seed $B download $D/$TOR -o $D/seed --seed --port $port --state $D/state/s$i --skip-check > $D/seed$i.log 2>&1 &)
  pe="$pe&x.pe=127.0.0.1:$port"
done
for i in $(seq 1 $N); do for k in $(seq 1 240); do grep -q "stalledUP\|uploading" $D/seed$i.log && break; sleep 0.5; done; done
start=$(python3 -c 'import time;print(time.time())')
( exec -a plasmin-bench-leech $B download "magnet:?xt=urn:btih:$IH$pe" -o $D/leech --port 52002 --state $D/state/sl > $D/leech.log 2>&1 ) &
lp=$!
for i in $(seq 1 $((${T:-120}*4))); do kill -0 $lp 2>/dev/null || break; sleep 0.25; done
end=$(python3 -c 'import time;print(time.time())')
kill $lp 2>/dev/null; pkill -f plasmin-bench-seed
python3 - "$start" "$end" <<PY
import sys,re
s,e=float(sys.argv[1]),float(sys.argv[2])
m=re.findall(r'(\d+\.\d)% ',open("$D/leech.log").read())
pct=float(m[-1]) if m else 0
print(f"N=$N done {pct}% in {e-s:.1f}s -> {1024*pct/100/(e-s):.1f} MiB/s")
PY
