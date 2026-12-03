#!/bin/sh
# Private pinned-engine runner. The supplied checkout and .godot stay read-only.
set -eu
PROJECT_DIR=$(pwd)
GODOT_BIN=${ROADSTORM_GODOT:-godot}
LOCK_FILE=${ROADSTORM_LOCAL_LOBBY_LOCK:-}
TIMEOUT_SECONDS=120
CAPTURE_DIR=
usage() { echo "Usage: run_validation.sh [--project DIR] [--godot BIN] [--lock FILE] [--capture-dir DIR] [--expect-failure]"; }
while [ $# -gt 0 ]; do
	case "$1" in
		--project) PROJECT_DIR=$2; shift 2 ;;
		--godot) GODOT_BIN=$2; shift 2 ;;
		--lock) LOCK_FILE=$2; shift 2 ;;
		--capture-dir) CAPTURE_DIR=$2; shift 2 ;;
		--expect-failure) EXPECT_FAILURE=1; shift ;;
		-h|--help) usage; exit 0 ;;
		*) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
	esac
done
[ -f "$PROJECT_DIR/project.godot" ] || { echo "Not a project: $PROJECT_DIR" >&2; exit 2; }
GODOT_BIN=$(command -v "$GODOT_BIN")
[ "$("$GODOT_BIN" --version)" = "4.7.2.stable.official.ed1daf0bf" ] || {
	echo "Expected the pinned Godot 4.7.2 editor" >&2; exit 2
}
RUN_DIR=$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-local-lobby.XXXXXX")
cleanup() { rm -rf "$RUN_DIR"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$RUN_DIR/project/.godot" "$RUN_DIR/project/tools" "$RUN_DIR/tmp"
export XDG_CACHE_HOME="$RUN_DIR/cache" XDG_CONFIG_HOME="$RUN_DIR/config" XDG_DATA_HOME="$RUN_DIR/data" TMPDIR="$RUN_DIR/tmp"
mkdir -p "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME/godot/app_userdata/Roadstorm Racer!"
cp "$PROJECT_DIR/project.godot" "$RUN_DIR/project/"
mkdir -p "$RUN_DIR/project/assets"
cp -R "$PROJECT_DIR/assets/fonts" "$RUN_DIR/project/assets/"
for path in src scenes content; do
	[ ! -d "$PROJECT_DIR/$path" ] || cp -R "$PROJECT_DIR/$path" "$RUN_DIR/project/"
done
cp -R "$PROJECT_DIR/tools/local_lobby_lab" "$RUN_DIR/project/tools/"
run_godot() {
	if [ -n "$LOCK_FILE" ]; then
		mkdir -p "$(dirname "$LOCK_FILE")"
		timeout "$TIMEOUT_SECONDS" \
			/usr/bin/lockf -k "$LOCK_FILE" "$GODOT_BIN" --headless --path "$RUN_DIR/project" "$@"
	else
		timeout "$TIMEOUT_SECONDS" \
			"$GODOT_BIN" --headless --path "$RUN_DIR/project" "$@"
	fi
}
run_godot --editor --import --quit >"$RUN_DIR/import.log" 2>&1 || { tail -80 "$RUN_DIR/import.log" >&2; exit 2; }
if grep -E 'SCRIPT ERROR|Parse Error' "$RUN_DIR/import.log" >/dev/null; then
	grep -E 'SCRIPT ERROR|Parse Error' "$RUN_DIR/import.log" >&2; exit 2
fi
set +e
if [ "${EXPECT_FAILURE:-0}" -eq 1 ]; then
	run_godot --script tools/local_lobby_lab/failure_probe.gd >"$RUN_DIR/test.log" 2>&1
	STATUS=$?
else
	if [ -n "$CAPTURE_DIR" ]; then
		mkdir -p "$CAPTURE_DIR"
		timeout "$TIMEOUT_SECONDS" \
			/usr/bin/lockf -k "${LOCK_FILE:-$RUN_DIR/capture.lock}" "$GODOT_BIN" --path "$RUN_DIR/project" --script tools/local_lobby_lab/validate_local_lobby.gd -- "--capture-dir=$CAPTURE_DIR" >"$RUN_DIR/test.log" 2>&1
	else
		run_godot --script tools/local_lobby_lab/validate_local_lobby.gd >"$RUN_DIR/test.log" 2>&1
	fi
	STATUS=$?
fi
set -e
cat "$RUN_DIR/test.log"
if [ "${EXPECT_FAILURE:-0}" -eq 1 ]; then
	if [ "$STATUS" -ne 3 ] || ! grep -q 'INTENTIONAL FAILURE: expected guest course acceptance' "$RUN_DIR/test.log"; then
		echo "Failure probe did not report the expected guest-course refusal" >&2
		exit 1
	fi
	echo "LOCAL_LOBBY_FAILURE_PROBE expected_nonzero=1 actual=$STATUS"
	exit 0
fi
if grep -E 'SCRIPT ERROR|Parse Error|^ERROR:' "$RUN_DIR/test.log" >/dev/null; then exit 2; fi
exit "$STATUS"
