#!/bin/sh
# Synthetic local-seat adapter lab. Imports only a private scratch copy.
set -eu
PROJECT_DIR=$(pwd)
GODOT_BIN=${ROADSTORM_GODOT:-godot}
LOCK_FILE=${ROADSTORM_LOCAL_RACE_CONTROLS_LOCK:-}
EXPECT_FAILURE=0
while [ $# -gt 0 ]; do
	case "$1" in
		--project) PROJECT_DIR=$2; shift 2 ;;
		--godot) GODOT_BIN=$2; shift 2 ;;
		--lock) LOCK_FILE=$2; shift 2 ;;
		--expect-failure) EXPECT_FAILURE=1; shift ;;
		-h|--help) echo "Usage: run_validation.sh [--project DIR] [--godot BIN] [--lock FILE] [--expect-failure]"; exit 0 ;;
		*) echo "Unknown argument: $1" >&2; exit 2 ;;
	esac
done
[ -f "$PROJECT_DIR/project.godot" ] || { echo "Not a project: $PROJECT_DIR" >&2; exit 2; }
command -v "$GODOT_BIN" >/dev/null 2>&1 || { echo "Godot not found: $GODOT_BIN" >&2; exit 2; }
GODOT_BIN=$(command -v "$GODOT_BIN")
if [ "$("$GODOT_BIN" --version)" != 4.7.2.stable.official.ed1daf0bf ]; then
	echo "Godot 4.7.2.stable.official.ed1daf0bf is required" >&2; exit 2
fi
RUN_DIR=$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-local-race-controls.XXXXXX")
cleanup() { rm -rf "$RUN_DIR"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$RUN_DIR/project/.godot" "$RUN_DIR/home" "$RUN_DIR/data"
cp "$PROJECT_DIR/project.godot" "$RUN_DIR/project/"
cp -R "$PROJECT_DIR/src" "$RUN_DIR/project/"
mkdir -p "$RUN_DIR/project/tools"
cp -R "$PROJECT_DIR/tools/local_race_controls_lab" "$RUN_DIR/project/tools/"
run_godot() {
	if [ -n "$LOCK_FILE" ]; then
		mkdir -p "$(dirname "$LOCK_FILE")"
		HOME="$RUN_DIR/home" XDG_DATA_HOME="$RUN_DIR/data" timeout 120 \
			/usr/bin/lockf -k "$LOCK_FILE" "$GODOT_BIN" --headless --path "$RUN_DIR/project" "$@"
	else
		HOME="$RUN_DIR/home" XDG_DATA_HOME="$RUN_DIR/data" timeout 120 \
			"$GODOT_BIN" --headless --path "$RUN_DIR/project" "$@"
	fi
}
run_godot --editor --import --quit >"$RUN_DIR/import.log" 2>&1 || { cat "$RUN_DIR/import.log" >&2; exit 2; }
if grep -E 'SCRIPT ERROR|Parse Error' "$RUN_DIR/import.log" >/dev/null; then
	cat "$RUN_DIR/import.log" >&2
	exit 2
fi
if [ "$EXPECT_FAILURE" -eq 1 ]; then
	LOG="$RUN_DIR/probe.log"
	set +e
	run_godot --script tools/local_race_controls_lab/failure_probe.gd >"$LOG" 2>&1
	STATUS=$?
	set -e
	cat "$LOG"
	if [ "$STATUS" -eq 1 ] && grep -q '^LOCAL_RACE_CONTROLS_INTENTIONAL_FAILURE ' "$LOG" && ! grep -Eq 'SCRIPT ERROR|Parse Error|^ERROR:' "$LOG"; then
		echo "LOCAL_RACE_CONTROLS_FAILURE_PROBE expected_nonzero=1 actual=$STATUS"
		exit 0
	fi
	echo "Failure probe missed its expected result (exit $STATUS)" >&2
	exit 1
fi
LOG="$RUN_DIR/test.log"
set +e
run_godot --script tools/local_race_controls_lab/validate_local_race_controls.gd >"$LOG" 2>&1
STATUS=$?
set -e
cat "$LOG"
if grep -E 'SCRIPT ERROR|Parse Error|^ERROR:' "$LOG" >/dev/null; then exit 2; fi
exit "$STATUS"
