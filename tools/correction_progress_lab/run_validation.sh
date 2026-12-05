#!/usr/bin/env bash
# Run the correction and stuck regressions from an isolated source snapshot.
set -euo pipefail
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)"
PROJECT="$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd -P)"
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != --private-source ) ]]; then
  echo "usage: run_validation.sh [--private-source]" >&2
  exit 2
fi
GODOT="${GODOT_BIN:-godot}"
GODOT="$(command -v "$GODOT")"
if [[ "$("$GODOT" --version)" != "4.7.2.stable.official.ed1daf0bf" ]]; then
  echo "expected the pinned Godot 4.7.2 editor" >&2
  exit 2
fi
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-correction-progress.XXXXXX")"
trap 'rm -rf -- "$STAGE"' EXIT
if [[ $# -eq 1 ]]; then
  git_root="$(git -C "$PROJECT" rev-parse --show-toplevel 2>/dev/null || true)"
  if [[ "$git_root" == "$PROJECT" ]]; then
    echo "--private-source requires an extracted source snapshot" >&2
    exit 2
  fi
  ROOT="$PROJECT"
else
  ROOT="$STAGE/source"
  mkdir -p "$ROOT"
  git -C "$PROJECT" archive HEAD | tar -xf - -C "$ROOT"
fi
mkdir -p "$STAGE"/{tmp,cache,data,config}
export TMPDIR="$STAGE/tmp" XDG_CACHE_HOME="$STAGE/cache" XDG_DATA_HOME="$STAGE/data" XDG_CONFIG_HOME="$STAGE/config"
run_engine() {
  local log="$1"
  shift
  if ! timeout -k 5 180 "$GODOT" "$@" >"$log" 2>&1; then
    cat "$log" >&2
    return 1
  fi
  if grep -Eq '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|Parse Error|Failed to load script' "$log"; then
    cat "$log" >&2
    return 1
  fi
}
run_engine "$STAGE/import.log" --headless --path "$ROOT" --import
for name in route_travel_delta_lab/route_travel_delta_lab correction_progress_lab/backend_probe \
  correction_progress_lab/cancel_probe correction_progress_lab/placement_probe correction_progress_lab/stall_probe; do
  log="$STAGE/${name##*/}.log"
  run_engine "$log" --headless --fixed-fps 60 --path "$ROOT" --script "res://tools/$name.gd"
  if ! grep -Eq '(ROUTE_TRAVEL_DELTA_SUMMARY|J24_RUNTIME_SUMMARY).*"pass":true' "$log"; then
    cat "$log" >&2
    echo "missing passing summary for $name" >&2
    exit 1
  fi
  grep -E 'ROUTE_TRAVEL_DELTA_SUMMARY|J24_RUNTIME_SUMMARY' "$log"
done
echo 'CORRECTION_PROGRESS_VALIDATION_PASS'
