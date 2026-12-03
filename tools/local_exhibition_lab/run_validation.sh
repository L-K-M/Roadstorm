#!/usr/bin/env bash
# Validate normal lobby-to-race transitions from a frozen development source.
set -euo pipefail

repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)
godot=${ROADSTORM_GODOT:-godot}
source_ref=HEAD
output=""
display_args=(--headless)
while (($#)); do
  case "$1" in
    --source) source_ref=$2; shift 2 ;;
    --output) output=$2; shift 2 ;;
    --windowed) display_args=(--disable-vsync --resolution 1280x720); shift ;;
    --help|-h)
      echo "Usage: run_validation.sh --output DIR [--source REF] [--windowed]"
      exit 0 ;;
    *) echo "Unknown argument $1" >&2; exit 2 ;;
  esac
done
if [[ -z "$output" ]]; then
  echo "An artifact directory is required" >&2
  exit 2
fi
mkdir -p "$output"
output=$(CDPATH= cd -- "$output" && pwd -P)
sha=$(git -C "$repo" rev-parse --verify "$source_ref^{commit}")
mkdir -p "$repo/work/tmp"
stage=$(mktemp -d "$repo/work/tmp/roadstorm-exhibition.XXXXXX")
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
timeout -k 5 220 "$godot" "${display_args[@]}" --fixed-fps 60 \
  --script res://tools/local_exhibition_lab/validate_local_exhibition.gd -- \
  --capture-dir="$output" > "$output/race.log" 2>&1
if grep -E 'SCRIPT ERROR|^ERROR:|Parse Error|leaked at exit' "$output"/{import,race}.log; then
  exit 1
fi
grep -E '^LOCAL_EXHIBITION_RESULT .*"failures":\[\]' "$output/race.log"
