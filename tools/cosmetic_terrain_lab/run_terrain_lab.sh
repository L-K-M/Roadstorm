#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$script_dir/../.." && pwd)}
godot_bin=${GODOT_BIN:?Set GODOT_BIN to the pinned editor}
work_root=${ROADSTORM_TERRAIN_WORK:?Set ROADSTORM_TERRAIN_WORK inside the job directory}
pin_file="$project/tools/toolchain/pin/engine.txt"
if [ ! -f "$pin_file" ]; then
	printf '%s\n' 'missing engine pin' >&2
	exit 2
fi
expected_version=$(awk -F= '/^version_string=/{print $2; exit}' "$pin_file")
if [ -z "$expected_version" ] || ! actual_version=$(timeout -k 5 20 "$godot_bin" --version); then
	printf '%s\n' 'could not verify engine version' >&2
	exit 2
fi
if [ "$actual_version" != "$expected_version" ]; then
	printf 'engine version mismatch: expected %s, got %s\n' "$expected_version" "$actual_version" >&2
	exit 2
fi
mkdir -p "$work_root"
run_dir=$(mktemp -d "$work_root/run.XXXXXX")
stage="$run_dir/stage"
logs="$run_dir/logs"
mkdir -p "$stage/src/presentation" "$stage/src/simulation" "$stage/assets/cars/starter" \
	"$stage/tools/cosmetic_damage_visual_lab" "$stage/tools/cosmetic_terrain_lab" \
	"$stage/scratch-tmp" "$stage/xdg-cache" "$stage/xdg-data" "$stage/xdg-config" "$stage/xdg-state" "$logs"
cp "$script_dir/project.godot.template" "$stage/project.godot"
for file in cosmetic_damage_controller.gd cosmetic_damage_state.gd cosmetic_surface_sampler.gd jolt_cosmetic_surface_sampler.gd sliding_spark_pool.gd car_livery.gd; do
	cp "$project/src/presentation/$file" "$stage/src/presentation/"
done
cp "$project/src/simulation/impact_event.gd" "$stage/src/simulation/"
cp -R "$project/assets/cars/cosmetic_prep" "$stage/assets/cars/cosmetic_prep"
for slug in comet slidewinder sparrow; do
	cp -R "$project/assets/cars/starter/$slug" "$stage/assets/cars/starter/$slug"
done
cp "$project/tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_support.gd" "$stage/tools/cosmetic_damage_visual_lab/"
cp "$script_dir/cosmetic_terrain_lab_checks.gd" "$script_dir/validate_cosmetic_terrain_lab.gd" "$stage/tools/cosmetic_terrain_lab/"

run_engine() {
	label=$1
	shift
	env TMPDIR="$stage/scratch-tmp" XDG_CACHE_HOME="$stage/xdg-cache" \
		XDG_DATA_HOME="$stage/xdg-data" XDG_CONFIG_HOME="$stage/xdg-config" \
		XDG_STATE_HOME="$stage/xdg-state" \
		timeout -k 5 180 "$godot_bin" "$@" >"$logs/$label.log" 2>&1
}

run_engine import --headless --path "$stage" --import
run_engine terrain --headless --fixed-fps 60 --path "$stage" --script res://tools/cosmetic_terrain_lab/validate_cosmetic_terrain_lab.gd
grep -q '^COSMETIC_TERRAIN_SUMMARY .*"pass":true' "$logs/terrain.log"
if grep -E 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL' "$logs/import.log" "$logs/terrain.log" >"$logs/engine-errors.txt"; then
	printf '%s\n' 'engine errors found' >&2
	exit 1
fi
printf 'COSMETIC_TERRAIN_ACCEPTANCE_PASS run_dir=%s\n' "$run_dir"
