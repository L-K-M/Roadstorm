#!/usr/bin/env bash
set -euo pipefail

ROOT="${ROADSTORM_SOURCE:-$(pwd)}"
GODOT="${GODOT_BIN:?GODOT_BIN must name the pinned Godot binary}"
PRIVATE_PARENT="${OPEN_GRID_PRIVATE_DIR:-${TMPDIR:-/tmp}}"
ROOT="$(cd -- "$ROOT" && pwd -P)"
PRIVATE_PARENT="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$PRIVATE_PARENT")"
if [[ "$PRIVATE_PARENT" == "$ROOT" || "$PRIVATE_PARENT" == "$ROOT/"* ]]; then
  echo "OPEN_GRID_PRIVATE_DIR must be outside ROADSTORM_SOURCE" >&2
  exit 2
fi
[[ -f "$ROOT/project.godot" && ! -e "$ROOT/.git" ]] || {
  echo "ROADSTORM_SOURCE must be an isolated source snapshot" >&2; exit 2;
}
[[ "$("$GODOT" --version)" == '4.7.2.stable.official.ed1daf0bf' ]] || {
  echo "Godot version does not match the project pin" >&2; exit 2;
}
[[ "$(shasum -a 256 "$GODOT" | cut -d ' ' -f 1)" == 'c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf' ]] || {
  echo "Godot executable digest does not match the verified local pin" >&2; exit 2;
}
mkdir -p "$PRIVATE_PARENT"
PRIVATE="$(mktemp -d "$PRIVATE_PARENT/roadstorm-open-grid.XXXXXX")"
echo "OPEN_GRID_LOG_DIR=$PRIVATE"
cleanup() {
  rm -rf -- "$PRIVATE/source" "$PRIVATE/tmp" "$PRIVATE/data" "$PRIVATE/config" "$PRIVATE/cache"
}
trap cleanup EXIT
trap 'exit 143' HUP INT TERM
mkdir -p "$PRIVATE"/{source,tmp,data,config,cache}
tar -C "$ROOT" --exclude='./work' --exclude='./build' --exclude='./dist' \
  --exclude='.godot' --exclude='__pycache__' --exclude='*.py[cod]' \
  --exclude='.DS_Store' --exclude='.env' --exclude='.env.*' -cf - . | tar -C "$PRIVATE/source" -xf -
export TMPDIR="$PRIVATE/tmp" XDG_DATA_HOME="$PRIVATE/data" XDG_CONFIG_HOME="$PRIVATE/config" XDG_CACHE_HOME="$PRIVATE/cache"

run_godot() {
  local name="$1"
  shift
  if ! timeout -k 5 600 "$GODOT" --headless --path "$PRIVATE/source" "$@" >"$PRIVATE/$name.log" 2>&1; then
    cat "$PRIVATE/$name.log" >&2
    return 1
  fi
  if grep -Eq '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|Parse Error|Failed to load script' "$PRIVATE/$name.log"; then
    cat "$PRIVATE/$name.log" >&2
    return 1
  fi
}
check_summary() {
  python3 - "$PRIVATE/$1.log" "$2" <<'PY'
import json
import sys
from pathlib import Path
path, prefix = Path(sys.argv[1]), sys.argv[2] + ' '
lines = [line for line in path.read_text().splitlines() if line.startswith(prefix)]
if len(lines) != 1:
    raise SystemExit(f'{path}: expected exactly one {prefix.strip()}')
summary = json.loads(lines[0][len(prefix):])
if summary.get('pass') is not True or summary.get('checks', 0) < 1:
    raise SystemExit(f'{path}: unsuccessful summary: {summary}')
print(lines[0])
PY
}
run_godot import --editor --import --quit
run_godot route --script res://tools/open_grid_route_lab/open_grid_route_lab.gd
check_summary route OPEN_GRID_ROUTE_SUMMARY
run_godot geometry --script res://tools/open_grid_geometry_lab/validate_open_grid_geometry_lab.gd
check_summary geometry OPEN_GRID_GEOMETRY_LAB_SUMMARY
run_godot flat --script res://tools/open_grid_lab/open_jolt_validate.gd
check_summary flat OPEN_JOLT_SUMMARY
run_godot banked --script res://tools/open_grid_lab/open_jolt_validate.gd -- --banked
check_summary banked OPEN_JOLT_SUMMARY
run_godot scan --script res://tools/ci/scripts/scan_project.gd
echo "OPEN_GRID_VALIDATION_PASS logs=$PRIVATE"
