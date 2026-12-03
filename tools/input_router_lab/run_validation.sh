#!/bin/sh
# Run the synthetic input router lab in a private copy. Never imports the
# supplied checkout's .godot cache. The caller's project remains read-only.
set -eu

PROJECT_DIR=$(pwd)
GODOT_BIN=${ROADSTORM_GODOT:-godot}
LOCK_FILE=${ROADSTORM_INPUT_ROUTER_LOCK:-}
TIMEOUT_SECONDS=120

usage() {
	echo "Usage: run_validation.sh [--project DIR] [--godot BIN] [--lock FILE] [--expect-failure]"
}
EXPECT_FAILURE=0
while [ $# -gt 0 ]; do
	case "$1" in
		--project) PROJECT_DIR=$2; shift 2 ;;
		--godot) GODOT_BIN=$2; shift 2 ;;
		--lock) LOCK_FILE=$2; shift 2 ;;
		--expect-failure) EXPECT_FAILURE=1; shift ;;
		-h|--help) usage; exit 0 ;;
		*) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
	esac
done
[ -f "$PROJECT_DIR/project.godot" ] || { echo "Not a project: $PROJECT_DIR" >&2; exit 2; }
command -v "$GODOT_BIN" >/dev/null 2>&1 || { echo "Godot not found: $GODOT_BIN" >&2; exit 2; }
GODOT_BIN=$(command -v "$GODOT_BIN")
RUN_DIR=$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-input-router.XXXXXX")
cleanup() { rm -rf "$RUN_DIR"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$RUN_DIR/project/.godot" "$RUN_DIR/home" "$RUN_DIR/data"
cp "$PROJECT_DIR/project.godot" "$RUN_DIR/project/"
cp -R "$PROJECT_DIR/src" "$RUN_DIR/project/"
if [ -d "$PROJECT_DIR/tools/input_router_lab" ]; then
	mkdir -p "$RUN_DIR/project/tools"
	cp -R "$PROJECT_DIR/tools/input_router_lab" "$RUN_DIR/project/tools/"
fi

run_godot() {
	if [ -n "$LOCK_FILE" ]; then
		mkdir -p "$(dirname "$LOCK_FILE")"
		HOME="$RUN_DIR/home" XDG_DATA_HOME="$RUN_DIR/data" timeout "$TIMEOUT_SECONDS" \
			/usr/bin/lockf -k "$LOCK_FILE" "$GODOT_BIN" --headless --path "$RUN_DIR/project" "$@"
	else
		HOME="$RUN_DIR/home" XDG_DATA_HOME="$RUN_DIR/data" timeout "$TIMEOUT_SECONDS" \
			"$GODOT_BIN" --headless --path "$RUN_DIR/project" "$@"
	fi
}

run_godot --editor --import --quit >"$RUN_DIR/import.log" 2>&1 || {
	cat "$RUN_DIR/import.log" >&2
	exit 2
}
if grep -E 'SCRIPT ERROR|Parse Error' "$RUN_DIR/import.log" >/dev/null; then
	cat "$RUN_DIR/import.log" >&2
	exit 2
fi
for source in input_router binding_preset; do
	run_godot --script "src/input/$source.gd" --check-only >"$RUN_DIR/$source.log" 2>&1 || true
	if grep -E 'SCRIPT ERROR|Parse Error' "$RUN_DIR/$source.log" >/dev/null; then
		cat "$RUN_DIR/$source.log" >&2
		exit 2
	fi
done
set +e
if [ "$EXPECT_FAILURE" -eq 1 ]; then
	run_godot --script tools/input_router_lab/failure_probe.gd >"$RUN_DIR/probe.log" 2>&1
else
	run_godot --script tools/input_router_lab/validate_input_router.gd >"$RUN_DIR/test.log" 2>&1
fi
STATUS=$?
set -e
LOG="$RUN_DIR/test.log"
[ "$EXPECT_FAILURE" -eq 0 ] || LOG="$RUN_DIR/probe.log"
cat "$LOG"
if [ "$EXPECT_FAILURE" -eq 0 ] && grep -E 'SCRIPT ERROR|Parse Error' "$LOG" >/dev/null; then
	exit 2
fi
if [ "$EXPECT_FAILURE" -eq 1 ]; then
	if [ "$STATUS" -ne 0 ]; then
		echo "INPUT_ROUTER_FAILURE_PROBE expected_nonzero=1 actual=$STATUS"
		exit 0
	fi
	echo "Failure probe unexpectedly passed" >&2
	exit 1
fi
exit "$STATUS"
