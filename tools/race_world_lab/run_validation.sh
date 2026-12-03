#!/bin/sh
# Frozen-source kinematic RaceWorld lab and real Compatibility render smoke.
# Git is read only; scratch lives under the ignored work/ tree.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
STAGE_ROOT=${ROADSTORM_RACE_WORLD_STAGE:-$PROJECT/work/tmp}
ARTIFACT_ROOT=${ROADSTORM_RACE_WORLD_ARTIFACTS:-$PROJECT/work/race_world_lab}
TIMEOUT_S=${ROADSTORM_RACE_WORLD_TIMEOUT:-900}
CHECK_TIMEOUT_S=${ROADSTORM_RACE_WORLD_CHECK_TIMEOUT:-15}
IMPORT_TIMEOUT_S=${ROADSTORM_RACE_WORLD_IMPORT_TIMEOUT:-120}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
CHECK_ONLY=0
KEEP_SCRATCH=0
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--stage-root) STAGE_ROOT=$2; shift 2 ;;
	--artifact-root) ARTIFACT_ROOT=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	--check-timeout) CHECK_TIMEOUT_S=$2; shift 2 ;;
	--import-timeout) IMPORT_TIMEOUT_S=$2; shift 2 ;;
	--lock) LOCK_FILE=$2; shift 2 ;;
	--check-only) CHECK_ONLY=1; shift ;;
	--keep-scratch) KEEP_SCRATCH=1; shift ;;
	-h|--help) echo "Usage: $0 [--project DIR] [--godot BIN] [--stage-root DIR] [--artifact-root DIR] [--timeout SECONDS] [--check-timeout SECONDS] [--import-timeout SECONDS] [--lock FILE] [--check-only] [--keep-scratch]"; exit 0 ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
[ -x "$GODOT_BIN" ] || command -v "$GODOT_BIN" >/dev/null 2>&1 || { echo 'Godot not found' >&2; exit 2; }
[ -d "$(dirname -- "$LOCK_FILE")" ] || { echo 'missing lock directory' >&2; exit 2; }
for value in "$TIMEOUT_S" "$CHECK_TIMEOUT_S" "$IMPORT_TIMEOUT_S"; do
	case "$value" in
		''|*[!0-9]*) echo "timeout must be a positive integer: $value" >&2; exit 2 ;;
	esac
	[ "$value" -gt 0 ] || { echo "timeout must be a positive integer: $value" >&2; exit 2; }
done
PROJECT=$(CDPATH= cd -- "$PROJECT" && pwd) || exit 2
mkdir -p "$STAGE_ROOT" "$ARTIFACT_ROOT" || exit 2
STAGE_ROOT=$(CDPATH= cd -- "$STAGE_ROOT" && pwd) || exit 2
ARTIFACT_ROOT=$(CDPATH= cd -- "$ARTIFACT_ROOT" && pwd) || exit 2
lock_dir=$(CDPATH= cd -- "$(dirname -- "$LOCK_FILE")" && pwd) || exit 2
LOCK_FILE="$lock_dir/$(basename -- "$LOCK_FILE")"
stage=$(mktemp -d "$STAGE_ROOT/race-world-lab.XXXXXX") || exit 2
cleanup() { [ "$KEEP_SCRATCH" -eq 1 ] || rm -rf "$stage"; }
trap cleanup EXIT HUP INT TERM
source_sha=$(git -C "$PROJECT" rev-parse --verify HEAD^{commit}) || exit 2
git -C "$PROJECT" archive --format=tar "$source_sha" | tar -x -C "$stage" || exit 2
mkdir -p "$stage/src/presentation" "$stage/src/input" "$stage/src/modes" "$stage/src/race" "$stage/scenes" || exit 2
# RaceWorld's result contract and controller mapping are candidate inputs too.
cp "$PROJECT/src/presentation/race_world.gd" "$stage/src/presentation/" || exit 2
cp "$PROJECT/src/modes/event_config.gd" "$stage/src/modes/" || exit 2
cp "$PROJECT/src/race/race_simulation.gd" "$stage/src/race/" || exit 2
cp "$PROJECT/src/presentation/game_flow.gd" "$stage/src/presentation/" || exit 2
cp "$PROJECT/src/input/controller_map.gd" "$stage/src/input/" || exit 2
cp "$PROJECT/scenes/race.tscn" "$stage/scenes/" || exit 2
rm -rf "$stage/tools/race_world_lab" || exit 2
cp -R "$SCRIPT_DIR" "$stage/tools/race_world_lab" || exit 2
find "$stage" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
printf '%s\n' "$source_sha" > "$stage/source_sha.txt"
(
	cd "$stage" || exit 2
	shasum -a 256 src/presentation/race_world.gd src/modes/event_config.gd src/race/race_simulation.gd \
		src/presentation/game_flow.gd src/input/controller_map.gd scenes/race.tscn \
		tools/race_world_lab/run_validation.sh tools/race_world_lab/validate_race_world_lab.gd \
		tools/race_world_lab/negative_controls.gd tools/race_world_lab/render_smoke.gd
) > "$stage/input_hashes.txt" || exit 2
export RACEWORLD_SOURCE_SHA="$source_sha"
run_godot() {
	stage_timeout=$1; shift
	if [ "$(uname -s)" = Darwin ] && [ -x /usr/bin/lockf ]; then
		env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/cache" \
		XDG_DATA_HOME="$stage/data" XDG_CONFIG_HOME="$stage/config" \
		/usr/bin/lockf -k -w -t 600 "$LOCK_FILE" timeout -k 5 "$stage_timeout" "$@"
	else
		env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/cache" \
		XDG_DATA_HOME="$stage/data" XDG_CONFIG_HOME="$stage/config" \
		timeout -k 5 "$stage_timeout" "$@"
	fi
}
copy_artifacts() {
	cp "$stage"/*.log "$ARTIFACT_ROOT/" 2>/dev/null || true
	[ ! -f "$stage/headless-summary.json" ] || cp "$stage/headless-summary.json" "$ARTIFACT_ROOT/headless-summary.json"
	[ ! -f "$stage/source_sha.txt" ] || cp "$stage/source_sha.txt" "$ARTIFACT_ROOT/source_sha.txt"
	[ ! -f "$stage/input_hashes.txt" ] || cp "$stage/input_hashes.txt" "$ARTIFACT_ROOT/input_hashes.txt"
}
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
version=$(run_godot 30 "$GODOT_BIN" --version 2>&1) || exit 2
printf '%s\n' "$version" | grep -q '4\.7\.2\.stable\.official\.ed1daf0bf' || { echo "not pinned engine: $version" >&2; exit 2; }
mkdir -p "$stage/home" "$stage/tmp" "$stage/cache" "$stage/data" "$stage/config" || exit 2
status=0
run_godot "$IMPORT_TIMEOUT_S" "$GODOT_BIN" --headless --path "$stage" --import >>"$stage/import.log" 2>&1 || status=1
if grep -nE "$error_re" "$stage/import.log"; then status=1; fi
if [ "$status" -eq 0 ]; then
	# Parse every executable lab entry point before any scene can idle waiting
	# for a script that failed to load. This stage has its own short bound.
	for script in res://src/presentation/race_world.gd \
			res://tools/race_world_lab/validate_race_world_lab.gd \
			res://tools/race_world_lab/negative_controls.gd \
			res://tools/race_world_lab/render_smoke.gd; do
		name=$(basename "$script")
		log="$stage/check-$name.log"
		run_godot "$CHECK_TIMEOUT_S" "$GODOT_BIN" --headless --path "$stage" --script "$script" --check-only >>"$log" 2>&1 || status=1
		if grep -nE "$error_re" "$log"; then status=1; fi
		if [ "$status" -ne 0 ]; then
			break
		fi
	done
fi
if [ "$status" -eq 0 ] && [ "$CHECK_ONLY" -eq 1 ]; then
	copy_artifacts
	printf 'race_world_check_only_status=%s source_sha=%s artifacts=%s scratch=%s\n' "$status" "$source_sha" "$ARTIFACT_ROOT" "$stage"
	exit "$status"
fi
if [ "$status" -eq 0 ]; then
	run_godot "$TIMEOUT_S" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
		--script res://tools/race_world_lab/validate_race_world_lab.gd -- --summary-out="$stage/headless-summary.json" >>"$stage/headless.log" 2>&1 || status=1
	if grep -nE "$error_re" "$stage/headless.log"; then status=1; fi
fi
if [ "$status" -eq 0 ]; then
	run_godot "$TIMEOUT_S" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
		--script res://tools/race_world_lab/negative_controls.gd >>"$stage/negative.log" 2>&1 || status=1
	grep '^RACE_WORLD_NEGATIVE_CONTROLS ' "$stage/negative.log" | grep -q '"pass":true' || status=1
	if grep -nE "$error_re" "$stage/negative.log"; then status=1; fi
fi
if [ "$status" -eq 0 ]; then
	run_godot "$TIMEOUT_S" "$GODOT_BIN" --path "$stage" --rendering-method gl_compatibility \
		--script res://tools/race_world_lab/render_smoke.gd -- --output-dir="$ARTIFACT_ROOT" >>"$stage/render.log" 2>&1 || status=1
	grep '^RACE_WORLD_RENDER_SMOKE ' "$stage/render.log" | grep -q '"pass":true' || status=1
	if grep -nE "$error_re" "$stage/render.log"; then status=1; fi
fi
copy_artifacts
printf 'race_world_status=%s source_sha=%s artifacts=%s scratch=%s\n' "$status" "$source_sha" "$ARTIFACT_ROOT" "$stage"
[ "$KEEP_SCRATCH" -eq 1 ] || true
exit "$status"
