#!/bin/sh
# Run against an already imported private source snapshot.
set -eu

project=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)
godot=${ROADSTORM_GODOT:-godot}
version=$(timeout -k 5 10 "$godot" --version)
if [ "$version" != 4.7.2.stable.official.ed1daf0bf ]; then
	echo "Unexpected Godot version: $version" >&2
	exit 2
fi
scratch=$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-course-practice.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
trap 'exit 143' HUP INT TERM
mkdir -p "$scratch/home" "$scratch/data" "$scratch/cache" "$scratch/config"

HOME="$scratch/home" XDG_DATA_HOME="$scratch/data" XDG_CONFIG_HOME="$scratch/config" \
	XDG_CACHE_HOME="$scratch/cache" PRACTICE_TMP="$scratch" \
	timeout -k 5 600 "$godot" --headless --path "$project" \
	--script res://tools/course_practice_lab/course_practice_smoke.gd
