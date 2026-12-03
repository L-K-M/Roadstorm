#!/usr/bin/env bash
# Measure a committed source archive or an explicitly prepared private source.
set -euo pipefail

repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)
private_source=false
if [[ ${1:-} == --private-source ]]; then
  private_source=true
  shift
fi
if [[ $# != 1 ]]; then
  echo "Usage: tools/reference_lap_lab/run.sh [--private-source] OUTPUT_DIR" >&2
  exit 2
fi
mkdir -p "$1" "$repo/work/tmp"
output=$(CDPATH= cd -- "$1" && pwd -P)
stage=$(mktemp -d "$repo/work/tmp/roadstorm-reference-lap.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 143' HUP INT TERM
mkdir -p "$stage"/{source,home,data,config,cache,tmp}
if [[ "$private_source" == true ]]; then
  if [[ "$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null || true)" == "$repo" ]]; then
    echo "--private-source requires a plain archive, outside the live checkout root." >&2
    exit 2
  fi
  revision=private-overlay
  tar -cf "$stage/source.tar" -C "$repo"     --exclude=./.godot --exclude=./.git --exclude=./work --exclude=./build .
else
  if [[ "$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null || true)" != "$repo" ]]; then
    echo "Run from the checkout root or specify --private-source." >&2
    exit 2
  fi
  revision=$(git -C "$repo" rev-parse --verify 'HEAD^{commit}')
  git -C "$repo" archive --format=tar "$revision" > "$stage/source.tar"
fi
tar -xf "$stage/source.tar" -C "$stage/source"
shasum -a 256 "$stage/source.tar" | awk '{print $1}' > "$stage/source-sha.txt"
printf '%s\n' "$revision" > "$output/source-revision.txt"
cp "$stage/source-sha.txt" "$output/source-sha.txt"

export HOME="$stage/home" TMPDIR="$stage/tmp" XDG_DATA_HOME="$stage/data"
export XDG_CONFIG_HOME="$stage/config" XDG_CACHE_HOME="$stage/cache"
godot=${ROADSTORM_GODOT:-godot}
timeout -k 5 10 "$godot" --version | grep -Fx '4.7.2.stable.official.ed1daf0bf'
cd "$stage/source"
timeout -k 5 180 "$godot" --headless --import > "$output/import.log" 2>&1
timeout -k 5 240 "$godot" --headless --fixed-fps 60   --script res://tools/reference_lap_lab/measure_reference_laps.gd -- "$output" > "$output/measurements.log" 2>&1
if grep -E 'SCRIPT ERROR|^ERROR:|Parse Error|leaked at exit' "$output"/{import,measurements}.log; then
  exit 1
fi
python3 "$stage/source/tools/reference_lap_lab/validate_results.py" "$output/measurements.json"
grep -qE '^REFERENCE_LAP_RESULT .*"failures":\[\]' "$output/measurements.log"
