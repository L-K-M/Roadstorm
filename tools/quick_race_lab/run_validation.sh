#!/bin/sh
# Frozen-source numeric EventConfig lab. Git is read only.
set -eu
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
STAGE_ROOT=${ROADSTORM_QUICK_RACE_STAGE:-$PROJECT/work/tmp}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--stage-root) STAGE_ROOT=$2; shift 2 ;;
	--lock) LOCK_FILE=$2; shift 2 ;;
	-h|--help) echo "Usage: $0 [--project DIR] [--godot BIN] [--stage-root DIR] [--lock FILE]"; exit 0 ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
mkdir -p "$STAGE_ROOT" "$(dirname -- "$LOCK_FILE")"
PROJECT=$(CDPATH= cd -- "$PROJECT" && pwd)
STAGE_ROOT=$(CDPATH= cd -- "$STAGE_ROOT" && pwd)
stage=$(mktemp -d "$STAGE_ROOT/quick-race-lab.XXXXXX")
trap 'rm -rf "$stage"' EXIT HUP INT TERM
source_sha=$(git -C "$PROJECT" rev-parse --verify HEAD^{commit})
git -C "$PROJECT" archive --format=tar "$source_sha" | tar -x -C "$stage"
mkdir -p "$stage/src/modes" "$stage/src/race" "$stage/src/presentation" "$stage/tools/quick_race_lab"
cp "$PROJECT/src/modes/event_config.gd" "$stage/src/modes/"
cp "$PROJECT/src/race/race_simulation.gd" "$stage/src/race/"
cp "$PROJECT/src/presentation/race_world.gd" "$stage/src/presentation/"
rm -rf "$stage/tools/quick_race_lab"
cp -R "$SCRIPT_DIR" "$stage/tools/quick_race_lab"
find "$stage" -type d -name .godot -prune -exec rm -rf {} +
mkdir -p "$stage/home" "$stage/tmp" "$stage/cache" "$stage/data" "$stage/config"
run_godot() {
	if [ "$(uname -s)" = Darwin ] && [ -x /usr/bin/lockf ]; then
		env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/cache" \
		XDG_DATA_HOME="$stage/data" XDG_CONFIG_HOME="$stage/config" \
		/usr/bin/lockf -k -w -t 600 "$LOCK_FILE" timeout -k 5 900 "$@"
	else
		env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/cache" \
		XDG_DATA_HOME="$stage/data" XDG_CONFIG_HOME="$stage/config" timeout -k 5 900 "$@"
	fi
}
run_godot "$GODOT_BIN" --headless --path "$stage" --import >"$stage/import.log" 2>&1
if grep -nE '^(ERROR|SCRIPT ERROR|FATAL|Parse Error):' "$stage/import.log"; then
	exit 1
fi
run_godot "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/quick_race_lab/quick_race_lab.gd
