#!/usr/bin/env bash
set -euo pipefail

ROOT="${ROADSTORM_SOURCE:-$(pwd)}"
GODOT="${GODOT_BIN:?GODOT_BIN must name the pinned Godot binary}"
PINNED="4.7.2.stable.official.ed1daf0bf"
PRIVATE_PARENT="${ATTRIBUTED_IMPACT_PRIVATE_DIR:-${TMPDIR:-/tmp}}"
ROOT="$(cd -- "$ROOT" && pwd -P)" || { echo "cannot resolve source snapshot: $ROOT" >&2; exit 2; }

for tool in "$GODOT" timeout lockf python3 tar mktemp grep cmp; do
  command -v "$tool" >/dev/null 2>&1 || { echo "missing required executable: $tool" >&2; exit 2; }
done
PRIVATE_PARENT="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$PRIVATE_PARENT")"
if [[ "$PRIVATE_PARENT" == "$ROOT" || "$PRIVATE_PARENT" == "$ROOT/"* ]]; then
  echo "ATTRIBUTED_IMPACT_PRIVATE_DIR must be outside ROADSTORM_SOURCE: $PRIVATE_PARENT" >&2
  exit 2
fi
[ -f "$ROOT/project.godot" ] || { echo "not a project source snapshot: $ROOT" >&2; exit 2; }
[ ! -e "$ROOT/.git" ] || { echo "ROADSTORM_SOURCE must be an isolated source snapshot, not a Git checkout" >&2; exit 2; }
for script in \
  tools/attributed_impact_lab/attributed_impact_lab_entry.gd \
  tools/attributed_impact_lab/validate_attributed_impact_lab.gd \
  tools/impact_feed_lab/impact_feed_lab_entry.gd \
  tools/contact_witness_lab/response_operation_probe_entry.gd \
  tools/contact_witness_lab/trace_parity_probe_entry.gd \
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
PRIVATE="$(mktemp -d "$PRIVATE_PARENT/roadstorm-attributed-impact.XXXXXX")"
echo "ATTRIBUTED_IMPACT_LOG_DIR=$PRIVATE"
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

run_godot "$PRIVATE/attributed.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/attributed_impact_lab/attributed_impact_lab_entry.gd
check_engine_log "$PRIVATE/attributed.log"
grep '^ATTRIBUTED_IMPACT_SUMMARY ' "$PRIVATE/attributed.log" | tail -n 1 | tee "$PRIVATE/attributed-summary.log" | grep -q '"pass":true'
grep -q '^CHECKS_TOTAL=.*CHECKS_FAILED=0$' "$PRIVATE/attributed.log"
cat "$PRIVATE/attributed-summary.log"

run_godot "$PRIVATE/impact-feed.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/impact_feed_lab/impact_feed_lab_entry.gd
check_engine_log "$PRIVATE/impact-feed.log"
grep '^IMPACT_FEED_SUMMARY ' "$PRIVATE/impact-feed.log" | tail -n 1 | tee "$PRIVATE/impact-feed-summary.log" | grep -q '"pass":true'
grep -q '^CHECKS_TOTAL=.*CHECKS_FAILED=0$' "$PRIVATE/impact-feed.log"
cat "$PRIVATE/impact-feed-summary.log"

run_godot "$PRIVATE/witness.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/contact_witness_lab/response_operation_probe_entry.gd
check_engine_log "$PRIVATE/witness.log"
grep '^RESPONSE_OPERATION_SUMMARY ' "$PRIVATE/witness.log" | tail -n 1 | tee "$PRIVATE/witness-summary.log" | grep -q '"pass":true'
cat "$PRIVATE/witness-summary.log"

run_godot "$PRIVATE/parity-disabled.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/contact_witness_lab/trace_parity_probe_entry.gd
check_engine_log "$PRIVATE/parity-disabled.log"
run_godot "$PRIVATE/parity-enabled.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/contact_witness_lab/trace_parity_probe_entry.gd -- --capture=1
check_engine_log "$PRIVATE/parity-enabled.log"
grep '^TRACE_PARITY ' "$PRIVATE/parity-disabled.log" > "$PRIVATE/parity-disabled-record.log"
grep '^TRACE_PARITY ' "$PRIVATE/parity-enabled.log" > "$PRIVATE/parity-enabled-record.log"
cmp "$PRIVATE/parity-disabled-record.log" "$PRIVATE/parity-enabled-record.log"
echo "ORDERED_WITNESS_PHYSICS_PARITY_MATCH"

run_godot "$PRIVATE/motion-tick.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/race_motion_tick_lab/race_motion_tick_lab_entry.gd
check_engine_log "$PRIVATE/motion-tick.log"
grep '^RACE_MOTION_TICK_SUMMARY ' "$PRIVATE/motion-tick.log" | tail -n 1 | tee "$PRIVATE/motion-tick-summary.log" | grep -q '"pass":true'
cat "$PRIVATE/motion-tick-summary.log"

run_godot "$PRIVATE/heading-reuse.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/race_motion_tick_lab/heading_reuse_lab_entry.gd
check_engine_log "$PRIVATE/heading-reuse.log"
grep '^HEADING_REUSE_SUMMARY ' "$PRIVATE/heading-reuse.log" | tail -n 1 | tee "$PRIVATE/heading-reuse-summary.log" | grep -q '"pass":true'
cat "$PRIVATE/heading-reuse-summary.log"

set +e
run_godot "$PRIVATE/failure-control.log" "$GODOT" --headless --fixed-fps 60 --path "$PRIVATE/source" \
  --script res://tools/attributed_impact_lab/attributed_impact_lab_entry.gd -- --case=multi_pair --fail-case=multi_pair
failure_rc=$?
set -e
check_engine_log "$PRIVATE/failure-control.log"
if [[ "$failure_rc" -ne 1 ]] || ! grep -q 'ATTRIBUTED_IMPACT_SUMMARY .*"pass":false' "$PRIVATE/failure-control.log"; then
  echo "attributed impact failure control did not return 1 with pass:false" >&2
  exit 1
fi
echo "ATTRIBUTED_IMPACT_FAILURE_CONTROL rc=$failure_rc (expected nonzero)"

run_godot "$PRIVATE/scan.log" "$GODOT" --headless --path "$PRIVATE/source" \
  --script res://tools/ci/scripts/scan_project.gd
check_engine_log "$PRIVATE/scan.log"
echo "ATTRIBUTED_IMPACT_VALIDATION_PASS private=$PRIVATE"
