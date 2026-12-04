#!/bin/sh
# Run both style witnesses in an isolated copy of the project.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
GODOT=${ROADSTORM_GODOT:-godot}
PINNED=4.7.2.stable.official.ed1daf0bf
actual=$("$GODOT" --version)
if [ "$actual" != "$PINNED" ]; then
	printf 'riviera_style: expected Godot %s, got %s\n' "$PINNED" "$actual" >&2
	exit 2
fi
STAGE=$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-riviera-style.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT
trap 'exit 2' HUP INT TERM
mkdir -p "$STAGE/cache" "$STAGE/data" "$STAGE/config" "$STAGE/tmp" "$STAGE/project/tools"
cp -R "$ROOT/src" "$ROOT/content" "$ROOT/scenes" "$ROOT/assets" "$ROOT/project.godot" "$STAGE/project/"
cp -R "$ROOT/tools/riviera_style_lab" "$STAGE/project/tools/"

run_godot() {
	env XDG_CACHE_HOME="$STAGE/cache" XDG_DATA_HOME="$STAGE/data" \
		XDG_CONFIG_HOME="$STAGE/config" TMPDIR="$STAGE/tmp" \
		timeout -k 5 120 "$GODOT" --headless --path "$STAGE/project" "$@"
}

run_godot --log-file "$STAGE/editor.log" --import >"$STAGE/import.log" 2>&1 || {
	tail -80 "$STAGE/import.log" >&2
	exit 1
}
if grep -En 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:' "$STAGE/import.log"; then
	exit 1
fi
run_godot --fixed-fps 60 --log-file "$STAGE/drive.log" \
	--script res://tools/riviera_style_lab/validate.gd
run_godot --fixed-fps 60 --log-file "$STAGE/world.log" \
	--script res://tools/riviera_style_lab/validate_race_world_style.gd
if grep -En 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:' "$STAGE/drive.log" "$STAGE/world.log"; then
	exit 1
fi
