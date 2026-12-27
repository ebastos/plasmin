#!/usr/bin/env bash
# N seeders -> 1 leecher over loopback. Same as `N=8 tools/bench.sh`; see that script for options.
N=${N:-8} exec "$(dirname "$0")/bench.sh" "$@"
