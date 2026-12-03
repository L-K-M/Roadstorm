#!/usr/bin/env bash
set -euo pipefail
if [[ $# -ne 0 ]]; then
  echo "usage: run_validation.sh (run from an isolated source snapshot)" >&2
  exit 2
fi
ROOT="$(pwd)"
GODOT="${GODOT_BIN:-godot}"
if [[ "$("$GODOT" --version)" != "4.7.2.stable.official.ed1daf0bf" ]]; then
  echo "Expected the pinned Godot 4.7.2 editor" >&2
  exit 2
fi
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/j24-motion.XXXXXX")"
LOG="$STAGE/engine.log"
trap 'rm -rf "$STAGE"' EXIT
export XDG_DATA_HOME="$STAGE/data"
export XDG_CONFIG_HOME="$STAGE/config"
export XDG_CACHE_HOME="${J24_CACHE_DIR:-$STAGE/cache}"
export TMPDIR="${J24_TMP_DIR:-$STAGE/tmp}"
mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$TMPDIR"
timeout 600 "$GODOT" --headless --path "$ROOT" --editor --import --quit >"$LOG" 2>&1
timeout 120 "$GODOT" --headless --fixed-fps 60 --path "$ROOT" \
  --script res://tools/race_backend_lab/motion_lab_entry.gd >"$LOG" 2>&1 || {
  cat "$LOG"; exit 1;
}
cat "$LOG"
if grep -Eq 'SCRIPT ERROR|^ERROR:' "$LOG"; then
  echo "engine errors present" >&2; exit 1
fi
if ! grep -q '"pass":true' "$LOG"; then
  echo "missing passing summary" >&2; exit 1
fi
set +e
timeout 120 "$GODOT" --headless --path "$ROOT" --script res://tools/ci/scripts/scan_project.gd >"$STAGE/scan.log" 2>&1
status=$?
set -e
cat "$STAGE/scan.log"
exit "$status"
