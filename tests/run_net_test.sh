#!/bin/sh
# Builds the helper and runs the Lua side against two of them on Linux.
# Usage: run_net_test.sh [port]. Needs Go and Lua 5.4.
set -e
cd "$(dirname "$0")/.."
t=$(mktemp -d); mkdir "$t/a" "$t/b"
trap 'kill $A $B 2>/dev/null || true; rm -rf "$t"' EXIT
(cd helper && go build -o "$t/yhpcoop" .)
port=${1:-27791}
play() { # test file, extra lua argument, extra host flag
	YHPCOOP_PIPE_DIR=$t/a "$t/yhpcoop" host -port "$port" -name Ann $3 >"$t/a.log" 2>&1 & A=$!
	YHPCOOP_PIPE_DIR=$t/b "$t/yhpcoop" join "127.0.0.1:$port" -name "Bo B" >"$t/b.log" 2>&1 & B=$!
	sleep 1
	timeout 100 lua5.4 "tests/$1" mod/YHPCoop/Scripts "$t/a/yhpcoop-up" "$t/a/yhpcoop-down" \
		"$t/b/yhpcoop-up" "$t/b/yhpcoop-down" $2 || { cat "$t"/*.log; exit 1; }
	kill $A $B; wait $A $B 2>/dev/null || true
	port=$((port + 1))
}
play net_test.lua
play coop_test.lua normal
play coop_test.lua shared -shared-death
