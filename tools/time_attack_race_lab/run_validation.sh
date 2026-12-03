#!/usr/bin/env bash
# Validate actual menu, race timing and profile persistence in a fresh snapshot.
set -euo pipefail

repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)
godot=${ROADSTORM_GODOT:-godot}
if [[ $# -lt 1 || $# -gt 2 || ( $# -eq 2 && $2 != --windowed ) ]]; then
  echo "Usage: run_validation.sh OUTPUT_DIR [--windowed]" >&2
  exit 2
fi
display_args=(--headless)
if [[ ${2:-} == --windowed ]]; then
  display_args=(--disable-vsync --resolution 1280x720)
fi
mkdir -p "$1" "$repo/work/tmp"
output=$(CDPATH= cd -- "$1" && pwd -P)
sha=$(git -C "$repo" rev-parse HEAD)
stage=$(mktemp -d "$repo/work/tmp/roadstorm-time-attack-race.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 143' HUP INT TERM
mkdir -p "$stage"/{source,home,data,config,cache,tmp}
git -C "$repo" archive "$sha" | tar -xf - -C "$stage/source"
printf '%s\n' "$sha" > "$output/source-sha.txt"
export HOME="$stage/home" TMPDIR="$stage/tmp" XDG_DATA_HOME="$stage/data"
export XDG_CONFIG_HOME="$stage/config" XDG_CACHE_HOME="$stage/cache"
cd "$stage/source"
timeout -k 5 10 "$godot" --version | grep -Fx '4.7.2.stable.official.ed1daf0bf'
timeout -k 5 150 "$godot" --headless --import > "$output/import.log" 2>&1
timeout -k 5 180 "$godot" "${display_args[@]}" --fixed-fps 60 \
  --script res://tools/time_attack_race_lab/validate_time_attack_race.gd -- \
  --capture-dir="$output" > "$output/race.log" 2>&1
if grep -E 'SCRIPT ERROR|^ERROR:|Parse Error|leaked at exit' "$output"/{import,race}.log; then
  exit 1
fi
grep -E '^TIME_ATTACK_RACE_(DATA|RESULT) ' "$output/race.log"
grep -qE '^TIME_ATTACK_RACE_RESULT .*"failures":\[\]' "$output/race.log"
