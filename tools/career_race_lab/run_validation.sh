#!/usr/bin/env bash
# Validate the real solo Career flow (menu -> RaceWorld -> CareerCup/ProfileSession)
# in a fresh source snapshot with private HOME/XDG paths. Git is read only.
set -euo pipefail

repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)
godot=${ROADSTORM_GODOT:-godot}
private_source=false
if [[ ${1:-} == --private-source ]]; then
  private_source=true
  shift
fi
if [[ $# != 1 ]]; then
  echo "Usage: run_validation.sh [--private-source] OUTPUT_DIR" >&2
  exit 2
fi
mkdir -p -- "$1" "$repo/work/tmp"
output=$(CDPATH= cd -- "$1" && pwd -P)
stage=$(mktemp -d "$repo/work/tmp/roadstorm-career-race.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 143' HUP INT TERM
mkdir -p "$stage"/{source,home,data,config,cache,tmp}
git_root=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null || true)
if [[ "$private_source" == true ]]; then
  if [[ "$git_root" == "$repo" ]]; then
    echo "--private-source requires a plain source snapshot." >&2
    exit 2
  fi
  revision=private-overlay
  for path in project.godot src scenes assets content; do
    cp -R "$repo/$path" "$stage/source/$path"
  done
  mkdir -p "$stage/source/tools"
  cp -R "$repo/tools/career_race_lab" "$stage/source/tools/"
else
  if [[ "$git_root" != "$repo" ]]; then
    echo "Run from the checkout or specify --private-source." >&2
    exit 2
  fi
  revision=$(git -C "$repo" rev-parse HEAD)
  COPYFILE_DISABLE=1 git -C "$repo" archive "$revision" | COPYFILE_DISABLE=1 tar -xf - -C "$stage/source"
fi
printf '%s\n' "$revision" > "$output/source-sha.txt"
export HOME="$stage/home" TMPDIR="$stage/tmp" XDG_DATA_HOME="$stage/data"
export XDG_CONFIG_HOME="$stage/config" XDG_CACHE_HOME="$stage/cache"
cd "$stage/source"
timeout -k 5 10 "$godot" --version | grep -Fx '4.7.2.stable.official.ed1daf0bf'
timeout -k 5 150 "$godot" --headless --import > "$output/import.log" 2>&1
status=0
audio_driver=Dummy
if [[ "$(uname -s)" == Darwin ]]; then audio_driver=CoreAudio; fi
timeout -k 5 600 "$godot" --headless --audio-driver "$audio_driver" --fixed-fps 60 \
  --script res://tools/career_race_lab/validate_career_race.gd > "$output/race.log" 2>&1 || status=1
if grep -E 'SCRIPT ERROR|^ERROR:|Parse Error|leaked at exit' "$output"/{import,race}.log; then
  status=1
fi
grep -E '^CAREER_RACE_RESULT |CAREER_RACE_FAIL ' "$output/race.log" || true
if ! grep -qE '^CAREER_RACE_RESULT .*"failures":\[\]' "$output/race.log"; then
  status=1
fi
if [[ $status -eq 0 ]]; then echo "[career-race-lab] PASS"; else echo "[career-race-lab] FAIL" >&2; fi
exit $status
