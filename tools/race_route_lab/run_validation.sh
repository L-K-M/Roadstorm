#!/usr/bin/env bash
# Run from an isolated frozen source snapshot containing this overlay.
set -euo pipefail
if [[ $# -ne 0 ]]; then
  echo "usage: run_validation.sh (run from an isolated source snapshot)" >&2
  exit 2
fi
ROOT="$(pwd)"
GODOT="${GODOT_BIN:-godot}"
EXPECTED_VERSION="4.7.2.stable.official.ed1daf0bf"
EXPECTED_SHA="c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf"
GODOT="$(command -v "$GODOT")"
[[ "$("$GODOT" --version)" == "$EXPECTED_VERSION" ]] || { echo "wrong Godot version" >&2; exit 2; }
if [[ "$(uname -s)" = Darwin ]]; then
  ACTUAL_SHA="$(shasum -a 256 "$GODOT" | awk '{print $1}')"
  [[ "$ACTUAL_SHA" == "$EXPECTED_SHA" ]] || { echo "wrong macOS Godot digest" >&2; exit 2; }
fi
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/j24-route.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
export XDG_DATA_HOME="$STAGE/data"
export XDG_CONFIG_HOME="$STAGE/config"
export XDG_CACHE_HOME="${J24_CACHE_DIR:-$STAGE/cache}"
export TMPDIR="${J24_TMP_DIR:-$STAGE/tmp}"
mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$TMPDIR"
LOG="$STAGE/engine.log"
timeout 600 "$GODOT" --headless --path "$ROOT" --editor --import --quit >"$LOG" 2>&1 || { cat "$LOG"; exit 1; }
timeout 120 "$GODOT" --headless --fixed-fps 60 --path "$ROOT" \
  --script res://tools/race_route_lab/route_lab_entry.gd >"$LOG" 2>&1 || { cat "$LOG"; exit 1; }
cat "$LOG"
if grep -Eq 'SCRIPT ERROR|^ERROR:' "$LOG"; then
  echo "engine errors present" >&2; exit 1
fi
if ! grep -q '"pass":true' "$LOG"; then
  echo "missing passing summary" >&2; exit 1
fi
timeout 120 "$GODOT" --headless --path "$ROOT" --script res://tools/ci/scripts/scan_project.gd >"$STAGE/scan.log" 2>&1 || { cat "$STAGE/scan.log"; exit 1; }
cat "$STAGE/scan.log"
if grep -Eq 'SCRIPT ERROR|^ERROR:' "$STAGE/scan.log"; then
  echo "scan engine errors present" >&2; exit 1
fi
if ! grep -q 'RESULT: PASS' "$STAGE/scan.log"; then
  echo "project scan did not pass" >&2; exit 1
fi
