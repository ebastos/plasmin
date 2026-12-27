#!/bin/bash
# Loopback throughput benchmark: one seeder, one leecher, a 1 GiB file.
set -u
B=${B:-/Users/main/src/plasmin/bin/plasmin}
D=/tmp/bench
pkill -f "plasmin-bench" 2>/dev/null; sleep 1
rm -rf $D/leech $D/state; mkdir -p $D/leech $D/state
(set -m; exec -a plasmin-bench-seed $B download $D/${TOR:-big.torrent} -o $D/seed --seed --port 52001 --state $D/state/s1 --skip-check > $D/seed.log 2>&1 &)
# wait for the seeder's hash check
for i in $(seq 1 120); do grep -q "stalledUP\|uploading" $D/seed.log && break; sleep 0.5; done
start=$(date +%s.%N 2>/dev/null || python3 -c 'import time;print(time.time())')
start=$(python3 -c 'import time;print(time.time())')
timeout_s=${T:-120}
( exec -a plasmin-bench-leech $B download "magnet:?xt=urn:btih:${IH:-226768fa3533d4e76c1be82c3a0a28065de81bec}&x.pe=127.0.0.1:52001" -o $D/leech --port 52002 --state $D/state/s2 > $D/leech.log 2>&1 ) &
lp=$!
for i in $(seq 1 $((timeout_s*2))); do kill -0 $lp 2>/dev/null || break; sleep 0.5; done
end=$(python3 -c 'import time;print(time.time())')
kill $lp 2>/dev/null
pkill -f plasmin-bench-seed
size=$(stat -f %z $D/leech/big.bin 2>/dev/null || echo 0)
python3 - "$start" "$end" <<PY
import sys,re
s,e=float(sys.argv[1]),float(sys.argv[2])
log=open("$D/leech.log").read()
m=re.findall(r'(\d+\.\d)% ',log)
pct=float(m[-1]) if m else 0
mib=1024*pct/100
print(f"done {pct}% in {e-s:.1f}s -> {mib/(e-s):.1f} MiB/s")
PY
