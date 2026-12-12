#!/usr/bin/env bash
# Roadstorm checks, the same locally and in CI: import the project, compile
# every script, then run the headless suites (handling, driving through the
# input actions, AI races on every circuit, Coast Run on autopilot).
#
#   tools/ci/run_checks.sh [--godot BIN] [--quick]
#
# --quick runs one circuit and one Coast Run route. Logs go to
# tools/ci/out/ (git-ignored). Exits non-zero if any step fails or prints a
# script error.
set -euo pipefail
cd "$(dirname "$0")/../.."

godot="${GODOT_BIN:-godot}"
quick=0
while [ $# -gt 0 ]; do
  case "$1" in
    --godot) godot="$2"; shift 2 ;;
    --quick) quick=1; shift ;;
    -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

log_dir="tools/ci/out"
mkdir -p "$log_dir"
failed=()

step() {
  local name="$1"; shift
  local log="$log_dir/$name.log"
  echo "== $name"
  local code=0
  timeout 1200 "$godot" --headless --path . "$@" >"$log" 2>&1 || code=$?
  if [ "$code" -ne 0 ]; then
    echo "FAIL: $name exited with $code (log: $log)"
    tail -n 40 "$log"
    failed+=("$name")
    return
  fi
  if grep -qE 'SCRIPT ERROR|Parse Error|Failed to load script' "$log"; then
    echo "FAIL: $name printed script errors (log: $log)"
    grep -nE 'SCRIPT ERROR|Parse Error|Failed to load script' "$log" | head -n 20
    failed+=("$name")
    return
  fi
  grep -vE '^Godot Engine|^$|leaked at exit|still in use at exit|^ +at: ' "$log" | tail -n 60 || true
}

"$godot" --version
step import --import
step compile_all -- --test=compile_all
step handling -- --test=handling
step afterburn -- --test=afterburn
step cups -- --test=cups
step karting -- --test=karting
step weather -- --test=weather
step input_drive -- --test=input_drive
step stage_joins -- --test=stage_joins
step race_rules -- --test=race_rules
step menu_flow -- --test=menu_flow
step drivers -- --test=drivers
step coast_edges -- --test=coast_edges
step fork_ground -- --test=fork_ground
if [ "$quick" -eq 1 ]; then
  step race_palm_bay -- --test=race_sim palm_bay 1
  step kart_apogee -- --test=race_sim apogee 1 --karting
  step coast_run -- --test=coast_sim LRRL
else
  for track in palm_bay red_rock alpine_ring neon_city \
      sakura_pass tidekeep lantern_vale redwood_rush \
      solar_salt moon_reef frostfjord cinder_gate \
      ares_port cirrus sporelight apogee; do
    step "race_$track" -- --test=race_sim "$track" 2
    step "kart_$track" -- --test=race_sim "$track" 1 --karting
  done
  step coast_run -- --test=coast_sim LLLL,RRRR,LRRL
fi

if [ "${#failed[@]}" -gt 0 ]; then
  echo "Failed steps: ${failed[*]}"
  exit 1
fi
echo "All checks passed."
