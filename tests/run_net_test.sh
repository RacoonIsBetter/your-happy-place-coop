#!/bin/sh
# Builds the helper and runs the Lua client against two of them on Linux.
set -e
cd "$(dirname "$0")/.."
t=$(mktemp -d); mkdir "$t/a" "$t/b"
(cd helper && go build -o "$t/yhpcoop" .)
YHPCOOP_PIPE_DIR=$t/a "$t/yhpcoop" host -port 27791 -name Ann >"$t/a.log" 2>&1 & A=$!
YHPCOOP_PIPE_DIR=$t/b "$t/yhpcoop" join 127.0.0.1:27791 -name "Bo B" >"$t/b.log" 2>&1 & B=$!
trap 'kill $A $B 2>/dev/null; rm -rf "$t"' EXIT
sleep 1
timeout 60 lua5.4 tests/net_test.lua mod/YHPCoop/Scripts "$t/a/yhpcoop-up" "$t/a/yhpcoop-down" "$t/b/yhpcoop-up" "$t/b/yhpcoop-down" || { cat "$t"/*.log; exit 1; }
