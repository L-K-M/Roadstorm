#!/bin/sh
# Stage and validate one real wall-impact-to-road-debris fixture.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$script_dir/../.." && pwd)}
godot=${GODOT_BIN:?Set GODOT_BIN to the pinned editor}
parent=${ROADSTORM_ORGANIC_WORK:?Set ROADSTORM_ORGANIC_WORK to an existing private directory}
if [ ! -d "$parent" ] || [ -L "$parent" ]; then
	printf '%s\n' 'organic work parent must be an existing non-symlink directory' >&2
	exit 2
fi
pin="$project/tools/toolchain/pin/engine.txt"
if [ ! -f "$pin" ]; then
	printf '%s\n' 'missing engine pin' >&2
	exit 2
fi
expected=$(awk -F= '/^version_string=/{print $2; exit}' "$pin")
if [ -z "$expected" ] || ! actual=$(timeout -k 5 20 "$godot" --version); then
	printf '%s\n' 'could not verify engine version' >&2
	exit 2
fi
if [ "$actual" != "$expected" ]; then
	printf 'engine version mismatch: expected %s, got %s\n' "$expected" "$actual" >&2
	exit 2
fi
run=$(mktemp -d "$parent/organic-terrain.XXXXXX")
stage="$run/project"
logs="$run/logs"
mkdir -p "$stage/tools/cosmetic_terrain_lab" "$logs" \
	"$run/tmp" "$run/cache" "$run/data" "$run/config" "$run/state"
for path in project.godot src scenes assets content; do
	cp -R "$project/$path" "$stage/$path"
done
cp "$script_dir/validate_organic_terrain.gd" "$stage/tools/cosmetic_terrain_lab/"

run_engine() {
	label=$1
	shift
	env TMPDIR="$run/tmp" XDG_CACHE_HOME="$run/cache" XDG_DATA_HOME="$run/data" \
		XDG_CONFIG_HOME="$run/config" XDG_STATE_HOME="$run/state" \
		timeout -k 5 240 "$godot" "$@" >"$logs/$label.log" 2>&1
}

printf 'ORGANIC_TERRAIN_EVIDENCE %s\n' "$run"
run_engine import --headless --path "$stage" --editor --import --quit
if grep -Eq 'SCRIPT ERROR:|^ERROR:|Parse Error|Failed to load script' "$logs/import.log"; then
	printf '%s\n' 'organic terrain import reported an error' >&2
	exit 1
fi
if grep -q 'Unicode parsing error' "$logs/import.log"; then
	printf '%s\n' 'organic terrain import emitted Unicode parsing notices; see import.log' >&2
fi
run_engine positive --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/cosmetic_terrain_lab/validate_organic_terrain.gd
if grep -Eq 'SCRIPT ERROR:|^ERROR:|Parse Error|Failed to load script' "$logs/positive.log" \
	|| ! grep -q '^ORGANIC_TERRAIN_SUMMARY .*"checks_failed":0.*"pass":true' "$logs/positive.log"; then
	printf '%s\n' 'organic terrain positive check failed' >&2
	exit 1
fi
set +e
run_engine no-wall --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/cosmetic_terrain_lab/validate_organic_terrain.gd -- --no-wall
rc=$?
set -e
if [ "$rc" -ne 1 ] \
	|| grep -Eq 'SCRIPT ERROR:|Parse Error|Failed to load script' "$logs/no-wall.log" \
	|| ! grep -q 'ORGANIC_TERRAIN_CHECK_FAIL: real Jolt wall contact publishes a front impact' "$logs/no-wall.log" \
	|| ! grep -q '^ORGANIC_TERRAIN_SUMMARY .*"pass":false' "$logs/no-wall.log"; then
	printf 'organic terrain no-wall control failed (exit %s)\n' "$rc" >&2
	exit 1
fi
set +e
run_engine missing-id --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/cosmetic_terrain_lab/validate_organic_terrain.gd -- --drop-event-id
rc=$?
set -e
if [ "$rc" -ne 1 ] \
	|| grep -Eq 'SCRIPT ERROR:|Parse Error|Failed to load script' "$logs/missing-id.log" \
	|| ! grep -q 'ORGANIC_TERRAIN_CHECK_FAIL: same published impact tick produces debris' "$logs/missing-id.log" \
	|| ! grep -q '^ORGANIC_TERRAIN_SUMMARY .*"pass":false' "$logs/missing-id.log"; then
	printf 'organic terrain missing-event-id control failed (exit %s)\n' "$rc" >&2
	exit 1
fi
printf 'ORGANIC_TERRAIN_VALIDATION_PASS %s\n' "$run"
