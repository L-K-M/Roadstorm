#!/usr/bin/env bash
# Bounded, pinned, private-cache validation for the J24 pair-tick slice.
set -euo pipefail
if [[ $# -ne 0 ]]; then
  echo "usage: run_validation.sh (run from an isolated source snapshot)" >&2
  exit 2
fi
ROOT="$(pwd)"
GODOT="${GODOT_BIN:?GODOT_BIN must name the pinned Godot binary}"
PRIVATE="${J24_PRIVATE_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-motion.XXXXXX")}"
mkdir -p "$PRIVATE"/{tmp,data,config,cache}
export TMPDIR="$PRIVATE/tmp"
export XDG_DATA_HOME="$PRIVATE/data" XDG_CONFIG_HOME="$PRIVATE/config"
export XDG_CACHE_HOME="$PRIVATE/cache"
LOCK="$PRIVATE/godot-test.lock"
touch "$LOCK"
actual="$("$GODOT" --version)"
if [[ "$actual" != "4.7.2.stable.official.ed1daf0bf" ]]; then
  echo "Expected Godot 4.7.2.stable.official.ed1daf0bf, got $actual" >&2
  exit 2
fi
run_godot() {
  local log="$1"
  shift
  timeout -k 5 600 /usr/bin/lockf -k -w -t 600 "$LOCK" "$@" >"$log" 2>&1
}
run_godot "$PRIVATE/import.log" "$GODOT" --headless --path "$ROOT" --editor --import --quit
if grep -Eq '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|Parse Error|Failed to load script' "$PRIVATE/import.log"; then
  cat "$PRIVATE/import.log"; exit 1
fi
run_godot "$PRIVATE/lab.log" "$GODOT" --headless --fixed-fps 60 --path "$ROOT" \
  --script res://tools/race_motion_tick_lab/race_motion_tick_lab_entry.gd
cat "$PRIVATE/lab.log"
if grep -Eq '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|Parse Error|Failed to load script' "$PRIVATE/lab.log"; then
  exit 1
fi
if ! grep -q 'RACE_MOTION_TICK_SUMMARY .*"pass":true' "$PRIVATE/lab.log"; then
  echo "missing passing pair-tick summary" >&2; exit 1
fi
set +e
run_godot "$PRIVATE/failure-control.log" "$GODOT" --headless --fixed-fps 60 --path "$ROOT" \
  --script res://tools/race_motion_tick_lab/race_motion_tick_lab_entry.gd -- \
  --fail-case=simultaneous_two_car
failure_rc=$?
set -e
if [[ "$failure_rc" -ne 1 ]]; then
  echo "failure control did not return 1" >&2; exit 1
fi
if ! grep -q 'RACE_MOTION_TICK_SUMMARY .*"pass":false' "$PRIVATE/failure-control.log"; then
  cat "$PRIVATE/failure-control.log"; echo "failure control did not report failure" >&2; exit 1
fi
echo "RACE_MOTION_TICK_FAILURE_CONTROL rc=$failure_rc (expected nonzero)"
run_godot "$PRIVATE/scan.log" "$GODOT" --headless --path "$ROOT" \
  --script res://tools/ci/scripts/scan_project.gd
cat "$PRIVATE/scan.log"
echo "RACE_MOTION_TICK_VALIDATION_PASS private=$PRIVATE"
