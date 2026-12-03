#!/bin/sh
# Run J25 in a private copy so shared .godot caches and locks are never touched.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-j25.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir "$work/project" "$work/out" "$work/tmp" "$work/data" "$work/config" "$work/cache"
(cd "$root" && tar --exclude=.git --exclude=.godot --exclude=work -cf - .) | (cd "$work/project" && tar -xf -)
export TMPDIR="$work/tmp" XDG_DATA_HOME="$work/data" XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache"
godot_bin=${GODOT_BIN:-godot}
timeout_s=${ROADSTORM_TEST_TIMEOUT:-180}
run_bounded() {
	limit=$1; log=$2; shift 2
	timeout -k 5 "$limit" "$@" >"$log" 2>&1
}
run_bounded "$timeout_s" "$work/out/import.log" "$godot_bin" --headless --path "$work/project" --editor --import --quit
if grep -nE '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error' "$work/out/import.log"; then
	exit 1
fi
run_bounded "$timeout_s" "$work/out/lab.log" "$godot_bin" --headless --path "$work/project" --script res://tools/starter_grip_lab/starter_grip_lab.gd
if grep -nE '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error' "$work/out/lab.log"; then
	exit 1
fi
grep '^J25_SUMMARY ' "$work/out/lab.log"
if [ -n "${ROADSTORM_J25_RESULT:-}" ]; then
	cp "$work/project/tools/starter_grip_lab/result.json" "$ROADSTORM_J25_RESULT"
fi
