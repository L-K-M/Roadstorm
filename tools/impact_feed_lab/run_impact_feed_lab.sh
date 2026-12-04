#!/usr/bin/env bash
set -euo pipefail

ROOT="${ROADSTORM_SOURCE:-$(pwd)}"
GODOT="${GODOT_BIN:?GODOT_BIN must name the pinned Godot binary}"
PINNED="4.7.2.stable.official.ed1daf0bf"
PRIVATE_PARENT="${IMPACT_FEED_PRIVATE_DIR:-${TMPDIR:-/tmp}}"
ROOT="$(cd -- "$ROOT" && pwd -P)" || { echo "cannot resolve source snapshot: $ROOT" >&2; exit 2; }

for tool in "$GODOT" timeout lockf python3 tar mktemp grep; do
  command -v "$tool" >/dev/null 2>&1 || { echo "missing required executable: $tool" >&2; exit 2; }
done
PRIVATE_PARENT="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$PRIVATE_PARENT")"
if [[ "$PRIVATE_PARENT" == "$ROOT" || "$PRIVATE_PARENT" == "$ROOT/"* ]]; then
  echo "IMPACT_FEED_PRIVATE_DIR must be outside ROADSTORM_SOURCE: $PRIVATE_PARENT" >&2
  exit 2
fi
[ -f "$ROOT/project.godot" ] || { echo "not a project source snapshot: $ROOT" >&2; exit 2; }
[ ! -e "$ROOT/.git" ] || { echo "ROADSTORM_SOURCE must be an isolated source snapshot, not a Git checkout" >&2; exit 2; }
for script in \
  tools/impact_feed_lab/impact_feed_lab_entry.gd \
  tools/impact_feed_lab/race_simulation_impact_lab.gd \
  tools/race_motion_tick_lab/race_motion_tick_lab_entry.gd \
  tools/race_motion_tick_lab/heading_reuse_lab_entry.gd \
  tools/ci/scripts/scan_project.gd; do
  [ -f "$ROOT/$script" ] || { echo "missing snapshot entry point: $script" >&2; exit 2; }
done

actual="$("$GODOT" --version)"
if [[ "$actual" != "$PINNED" ]]; then
  echo "Expected Godot $PINNED, got $actual" >&2
  exit 2
fi

mkdir -p "$PRIVATE_PARENT"
PRIVATE="$(mktemp -d "$PRIVATE_PARENT/roadstorm-impact-feed.XXXXXX")"
echo "IMPACT_FEED_LOG_DIR=$PRIVATE"
cleanup() {
  rm -rf -- "$PRIVATE/source" "$PRIVATE/tmp" "$PRIVATE/data" "$PRIVATE/config" "$PRIVATE/cache"
  rm -f -- "$PRIVATE/godot-test.lock"
}
trap cleanup EXIT
trap 'exit 143' HUP INT TERM
mkdir -p "$PRIVATE"/{tmp,data,config,cache,source}
tar -C "$ROOT" \
  --exclude='./work' --exclude='./work/*' \
  --exclude='./build' --exclude='./dist' --exclude='./captures/tmp' --exclude='./saves' \
  --exclude='.godot' --exclude='__pycache__' --exclude='*.py[cod]' \
  --exclude='.DS_Store' --exclude='.idea' --exclude='.vscode' \
  --exclude='.env' --exclude='.env.*' \
  -cf - . | tar -C "$PRIVATE/source" -xf -
export TMPDIR="$PRIVATE/tmp"
export XDG_DATA_HOME="$PRIVATE/data" XDG_CONFIG_HOME="$PRIVATE/config"
export XDG_CACHE_HOME="$PRIVATE/cache"
LOCK="$PRIVATE/godot-test.lock"
touch "$LOCK"

run_godot() {
  local log="$1"
  shift
  timeout -k 5 600 /usr/bin/lockf -k -w -t 600 "$LOCK" "$@" >"$log" 2>&1
}

check_engine_log() {
  local log="$1"
  if grep -Eq '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|Parse Error|Failed to load script' "$log"; then
    cat "$log" >&2
    return 1
  fi
}

run_godot "$PRIVATE/import.log" "$GODOT" --headless --path "$PRIVATE/source" --import
check_engine_log "$PRIVATE/import.log"

run_godot "$PRIVATE/combined.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/impact_feed_lab/impact_feed_lab_entry.gd
check_engine_log "$PRIVATE/combined.log"
grep '^IMPACT_FEED_SUMMARY ' "$PRIVATE/combined.log" | tail -n 1 | tee "$PRIVATE/combined-summary.log" | grep -q '"pass":true'
grep -q '^CHECKS_TOTAL=.*CHECKS_FAILED=0$' "$PRIVATE/combined.log"
cat "$PRIVATE/combined-summary.log"

run_godot "$PRIVATE/motion-tick.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/race_motion_tick_lab/race_motion_tick_lab_entry.gd
check_engine_log "$PRIVATE/motion-tick.log"
grep '^RACE_MOTION_TICK_SUMMARY ' "$PRIVATE/motion-tick.log" | tail -n 1 | tee "$PRIVATE/motion-summary.log" | grep -q '"pass":true'
cat "$PRIVATE/motion-summary.log"

run_godot "$PRIVATE/heading-reuse.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/race_motion_tick_lab/heading_reuse_lab_entry.gd
check_engine_log "$PRIVATE/heading-reuse.log"
grep '^HEADING_REUSE_SUMMARY ' "$PRIVATE/heading-reuse.log" | tail -n 1 | tee "$PRIVATE/heading-summary.log" | grep -q '"pass":true'
cat "$PRIVATE/heading-summary.log"

run_godot "$PRIVATE/race-enabled.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/impact_feed_lab/race_simulation_impact_lab.gd -- --output="$PRIVATE/race-enabled.json"
check_engine_log "$PRIVATE/race-enabled.log"
run_godot "$PRIVATE/race-disabled.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/impact_feed_lab/race_simulation_impact_lab.gd -- --disable-feed=1 --output="$PRIVATE/race-disabled.json"
check_engine_log "$PRIVATE/race-disabled.log"
grep '^RACE_SIMULATION_IMPACT_SUMMARY ' "$PRIVATE/race-enabled.log" | tail -n 1
grep '^RACE_SIMULATION_IMPACT_SUMMARY ' "$PRIVATE/race-disabled.log" | tail -n 1
python3 - "$PRIVATE/race-enabled.json" "$PRIVATE/race-disabled.json" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as handle:
    enabled = json.load(handle)
with open(sys.argv[2], encoding="utf-8") as handle:
    disabled = json.load(handle)
assert enabled["pass"] and disabled["pass"]
assert enabled["trace"] == disabled["trace"]
assert enabled["feed_published_before_lifecycle"] > 0
assert disabled["feed_published_before_lifecycle"] == 0
print("RaceSimulation trace identical with feed enabled and disabled")
PY

set +e
run_godot "$PRIVATE/impact-failure-control.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/impact_feed_lab/impact_feed_lab_entry.gd -- --case=paired_events --fail-case=paired_events
impact_failure_rc=$?
run_godot "$PRIVATE/motion-failure-control.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/race_motion_tick_lab/race_motion_tick_lab_entry.gd -- --fail-case=simultaneous_two_car
motion_failure_rc=$?
set -e
check_engine_log "$PRIVATE/impact-failure-control.log"
check_engine_log "$PRIVATE/motion-failure-control.log"
if [[ "$impact_failure_rc" -ne 1 ]] || ! grep -q 'IMPACT_FEED_SUMMARY .*"pass":false' "$PRIVATE/impact-failure-control.log"; then
  echo "impact failure control did not return 1 with pass:false" >&2
  exit 1
fi
if [[ "$motion_failure_rc" -ne 1 ]] || ! grep -q 'RACE_MOTION_TICK_SUMMARY .*"pass":false' "$PRIVATE/motion-failure-control.log"; then
  echo "motion failure control did not return 1 with pass:false" >&2
  exit 1
fi
echo "IMPACT_FEED_FAILURE_CONTROL rc=$impact_failure_rc (expected nonzero)"
echo "RACE_MOTION_TICK_FAILURE_CONTROL rc=$motion_failure_rc (expected nonzero)"

run_godot "$PRIVATE/scan.log" "$GODOT" --headless --path "$PRIVATE/source" \
  --script res://tools/ci/scripts/scan_project.gd
check_engine_log "$PRIVATE/scan.log"
echo "IMPACT_FEED_VALIDATION_PASS private=$PRIVATE"
