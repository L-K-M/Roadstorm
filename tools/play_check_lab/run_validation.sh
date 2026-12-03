#!/usr/bin/env bash
# Each race uses actual input sampling, fixed updates and scene transitions.
set -euo pipefail

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
godot=${ROADSTORM_GODOT:-godot}
source_ref=HEAD
display_args=(--headless)
course_limit=6
output=""
while [ "$#" -gt 0 ]; do
	case "$1" in
		--source) source_ref=$2; shift 2 ;;
		--output) output=$2; shift 2 ;;
		--course-limit) course_limit=$2; shift 2 ;;
		--windowed) display_args=(--disable-vsync --resolution 1280x720); shift ;;
		--help|-h)
			echo 'Usage: run_validation.sh --output DIR [--windowed] [--source REF] [--course-limit 1..6]'
			exit 0 ;;
		*) echo "Unknown argument $1" >&2; exit 2 ;;
	esac
done
case "$course_limit" in [1-6]) ;; *) echo "Course limit must be in 1..6" >&2; exit 2 ;; esac
if [ -z "$output" ]; then
	echo 'An artifact directory is required' >&2
	exit 2
fi
mkdir -p "$output"
output=$(CDPATH= cd -- "$output" && pwd -P)
source_sha=$(git -C "$root" rev-parse --verify "$source_ref^{commit}")
stage=$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-play-check.XXXXXX")
stage=$(CDPATH= cd -- "$stage" && pwd -P)
trap 'rm -rf "$stage"' EXIT
trap 'exit 143' HUP INT TERM
mkdir -p "$stage/project" "$stage/home" "$stage/cache" "$stage/config" "$stage/data" "$stage/tmp"
git -C "$root" archive "$source_sha" | tar -xf - -C "$stage/project"
mkdir -p "$stage/project/tools/play_check_lab"
cp "$root/tools/play_check_lab/validate_play_check.gd" "$stage/project/tools/play_check_lab/"
printf '%s\n' "$source_sha" >"$output/source_sha.txt"
cd "$stage/project"
export HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/cache"
export XDG_CONFIG_HOME="$stage/config" XDG_DATA_HOME="$stage/data"

timeout -k 5 10 "$godot" --version | grep -Fx '4.7.2.stable.official.ed1daf0bf'
timeout -k 5 150 "$godot" --headless --path "$stage/project" --import >"$output/import.log" 2>&1
rc=0
timeout -k 5 540 "$godot" "${display_args[@]}" --fixed-fps 60 --path "$stage/project" \
	--script res://tools/play_check_lab/validate_play_check.gd -- \
	--output-dir="$output" --course-limit="$course_limit" >"$output/race.log" 2>&1 || rc=$?
grep -E '^PLAY_CHECK_(RACE|FAIL)' "$output/race.log" || true
grep -q '^PLAY_CHECK_SUMMARY ' "$output/race.log" || exit 1
if grep -Ei 'SCRIPT ERROR|Parse Error|^ERROR:|^FATAL| leaked at exit' "$output/import.log" "$output/race.log"; then
	exit 1
fi
exit "$rc"
