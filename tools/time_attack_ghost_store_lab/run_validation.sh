#!/bin/sh
# Pinned headless filesystem validation in a private source and user tree.
set -u
umask 077
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
GODOT=${ROADSTORM_GODOT:-godot}
PINNED="4.7.2.stable.official.ed1daf0bf"
TIMEOUT=${ROADSTORM_TEST_TIMEOUT:-120}
KEEP=${KEEP_SCRATCH:-0}
LOG=""
usage() { echo "Usage: tools/time_attack_ghost_store_lab/run_validation.sh [--log FILE]"; }
while [ $# -gt 0 ]; do
	case "$1" in
	--log)
		[ "$#" -ge 2 ] || { usage >&2; exit 2; }
		case "$2" in /*) LOG=$2 ;; *) LOG="$PWD/$2" ;; esac
		shift 2 ;;
	-h|--help) usage; exit 0 ;;
	*) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
	esac
done
GODOT=$(command -v "$GODOT") || { echo "missing Godot" >&2; exit 2; }
ACTUAL_VERSION=$("$GODOT" --version 2>/dev/null | tail -n 1)
case "$ACTUAL_VERSION" in *"$PINNED"*) ;; *) echo "wrong Godot version: $ACTUAL_VERSION" >&2; exit 2 ;; esac
for path in src/save/time_attack_ghost_store.gd tools/time_attack_ghost_store_lab/validate_time_attack_ghost_store.gd; do
	[ -f "$PROJECT/$path" ] || { echo "missing owned path: $path" >&2; exit 2; }
done
for path in src/modes/time_attack_ghost.gd src/modes/time_attack_ghost_playback.gd; do
	[ -f "$PROJECT/$path" ] || { echo "missing ghost code: $path" >&2; exit 2; }
done
mkdir -p "$PROJECT/work/tmp" || exit 2
RUN_DIR=$(mktemp -d "$PROJECT/work/tmp/roadstorm-j58-ghost-store.XXXXXX") || exit 2
STAGE="$RUN_DIR/stage"
cleanup() {
	if [ "$KEEP" = 1 ]; then
		echo "[ghost-store] scratch retained: $RUN_DIR"
	else
		rm -rf "$RUN_DIR"
	fi
}
trap cleanup EXIT HUP INT TERM
mkdir -p "$STAGE" "$RUN_DIR/home" "$RUN_DIR/tmp" "$RUN_DIR/cache" "$RUN_DIR/config" "$RUN_DIR/data" || exit 2
mkdir -p "$STAGE/src/save" "$STAGE/src/modes" "$STAGE/src/input" || exit 2
cp "$PROJECT/src/save/time_attack_ghost_store.gd" "$PROJECT/src/save/profile_schema_v2.gd" "$STAGE/src/save/" || exit 2
cp "$PROJECT/src/input/player_roster.gd" "$PROJECT/src/input/binding_preset.gd" "$STAGE/src/input/" || exit 2
mkdir -p "$STAGE/tools/time_attack_ghost_store_lab" || exit 2
cp "$SCRIPT_DIR"/*.gd "$SCRIPT_DIR/lab_project.godot" "$STAGE/tools/time_attack_ghost_store_lab/" || exit 2
cp "$PROJECT/src/modes/time_attack_ghost.gd" "$PROJECT/src/modes/time_attack_ghost_playback.gd" "$STAGE/src/modes/" || exit 2
cp "$SCRIPT_DIR/lab_project.godot" "$STAGE/project.godot" || exit 2
export HOME="$RUN_DIR/home" TMPDIR="$RUN_DIR/tmp" XDG_CACHE_HOME="$RUN_DIR/cache" \
	XDG_CONFIG_HOME="$RUN_DIR/config" XDG_DATA_HOME="$RUN_DIR/data" LC_ALL=C
export ROADSTORM_GHOST_STORE_LAB_HOME="$RUN_DIR"
error_re='SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL'
run_godot() {
	out=$1
	shift
	timeout -k 5 "$TIMEOUT" "$@" >>"$out" 2>&1
}
echo "ghost_store_engine=$ACTUAL_VERSION"
shasum -a 256 "$STAGE/src/save/time_attack_ghost_store.gd" \
	"$STAGE/src/modes/time_attack_ghost.gd" "$STAGE/src/modes/time_attack_ghost_playback.gd"
cd "$STAGE" || exit 2
: >"$RUN_DIR/import.log"
run_godot "$RUN_DIR/import.log" "$GODOT" --headless --path "$STAGE" --import || {
	tail -n 60 "$RUN_DIR/import.log" >&2; exit 1;
}
if grep -Eq "$error_re" "$RUN_DIR/import.log"; then
	tail -n 60 "$RUN_DIR/import.log" >&2; exit 1
fi
: >"$RUN_DIR/validator.log"
run_godot "$RUN_DIR/validator.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/time_attack_ghost_store_lab/validate_time_attack_ghost_store.gd
VALIDATOR_RC=$?
grep -E '^GHOST_STORE_(CASE|SUMMARY) ' "$RUN_DIR/validator.log" || true
STATUS=0
if [ "$VALIDATOR_RC" -ne 0 ] || grep -Eq "$error_re" "$RUN_DIR/validator.log"; then
	STATUS=1
fi
if ! grep -q '^GHOST_STORE_SUMMARY .*"pass":true' "$RUN_DIR/validator.log"; then
	STATUS=1
fi
run_godot "$RUN_DIR/failure.log" "$GODOT" --headless --path "$STAGE" \
	--script res://tools/time_attack_ghost_store_lab/validate_time_attack_ghost_store.gd -- --fail-case
PROBE_RC=$?
if [ "$PROBE_RC" -ne 3 ] || ! grep -q '^GHOST_STORE_INTENTIONAL_FAILURE$' "$RUN_DIR/failure.log" \
		|| grep -Eq "$error_re" "$RUN_DIR/failure.log"; then
	STATUS=1
fi
echo "ghost_store_failure_probe_rc=$PROBE_RC"
if [ "$STATUS" -eq 0 ]; then
	# Start both writers against the same empty private user://ghosts directory.
	rm -rf "$RUN_DIR/home"
	mkdir -p "$RUN_DIR/home"
	: >"$RUN_DIR/concurrent-1.log"
	: >"$RUN_DIR/concurrent-2.log"
	run_godot "$RUN_DIR/concurrent-1.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" \
		--script res://tools/time_attack_ghost_store_lab/validate_time_attack_ghost_store.gd -- --concurrent-save &
	PID1=$!
	run_godot "$RUN_DIR/concurrent-2.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" \
		--script res://tools/time_attack_ghost_store_lab/validate_time_attack_ghost_store.gd -- --concurrent-save &
	PID2=$!
	wait "$PID1"; RC1=$?
	wait "$PID2"; RC2=$?
	grep '^GHOST_CONCURRENT ' "$RUN_DIR/concurrent-1.log" || true
	grep '^GHOST_CONCURRENT ' "$RUN_DIR/concurrent-2.log" || true
	[ "$RC1" -eq 0 ] && [ "$RC2" -eq 0 ] || STATUS=1
	PATH1=$(grep '^GHOST_CONCURRENT ' "$RUN_DIR/concurrent-1.log" | tail -n 1)
	PATH2=$(grep '^GHOST_CONCURRENT ' "$RUN_DIR/concurrent-2.log" | tail -n 1)
	[ -n "$PATH1" ] && [ "$PATH1" = "$PATH2" ] || STATUS=1
	BLOB_COUNT=$(find "$RUN_DIR/home" -type f -name '*.ghost' | wc -l | tr -d ' ')
	TRANSIENT_COUNT=$(find "$RUN_DIR/home" -type f -name '*.stage-*' -o -type d -name '*.lock' | wc -l | tr -d ' ')
	[ "$BLOB_COUNT" = 1 ] && [ "$TRANSIENT_COUNT" = 0 ] || STATUS=1
	echo "ghost_store_concurrent blobs=$BLOB_COUNT transient=$TRANSIENT_COUNT"
else
	echo "[ghost-store] skipped concurrency after validator failure" >&2
fi
if [ -n "$LOG" ]; then
	cat "$RUN_DIR/validator.log" >"$LOG" || STATUS=1
fi
if [ "$STATUS" -eq 0 ]; then
	echo "TIME_ATTACK_GHOST_STORE_PRIVATE_VALIDATION PASS"
else
	echo "TIME_ATTACK_GHOST_STORE_PRIVATE_VALIDATION FAIL" >&2
fi
exit "$STATUS"
