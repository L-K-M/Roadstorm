#!/bin/sh
# Private, bounded validation for the pure Time Attack ghost format/playback.
# Creates a fresh minimal stage under this archive; never imports the shared
# checkout and never writes a shared cache or lock.

set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ARCHIVE_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
GODOT_BIN=${ROADSTORM_GODOT:-godot}
PINNED="4.7.2.stable.official.ed1daf0bf"

GODOT_BIN=$(command -v "$GODOT_BIN") || { echo "missing pinned Godot" >&2; exit 2; }
command -v timeout >/dev/null 2>&1 || { echo "missing timeout" >&2; exit 2; }
ACTUAL_VERSION=$("$GODOT_BIN" --version 2>/dev/null | tail -n 1)
case "$ACTUAL_VERSION" in
	*"$PINNED"*) ;;
	*) echo "wrong Godot version: $ACTUAL_VERSION" >&2; exit 2 ;;
esac

mkdir -p "$ARCHIVE_ROOT/work/tmp" || exit 2
RUN_DIR=$(mktemp -d "$ARCHIVE_ROOT/work/tmp/time-attack-ghost.XXXXXX") || exit 2
STAGE="$RUN_DIR/stage"
cleanup() {
	rm -rf "$RUN_DIR"
}
trap cleanup EXIT HUP INT TERM
mkdir -p "$STAGE/src/modes" "$STAGE/tools/time_attack_ghost_lab" \
	"$RUN_DIR/home" "$RUN_DIR/tmp" "$RUN_DIR/cache" "$RUN_DIR/config" "$RUN_DIR/data" || exit 2
cp "$SCRIPT_DIR/lab_project.godot" "$STAGE/project.godot" || exit 2
cp "$ARCHIVE_ROOT/src/modes/time_attack_ghost.gd" "$STAGE/src/modes/time_attack_ghost.gd" || exit 2
cp "$ARCHIVE_ROOT/src/modes/time_attack_ghost_playback.gd" "$STAGE/src/modes/time_attack_ghost_playback.gd" || exit 2
cp "$SCRIPT_DIR"/*.gd "$STAGE/tools/time_attack_ghost_lab/" || exit 2
export HOME="$RUN_DIR/home" TMPDIR="$RUN_DIR/tmp" XDG_CACHE_HOME="$RUN_DIR/cache" \
	XDG_CONFIG_HOME="$RUN_DIR/config" XDG_DATA_HOME="$RUN_DIR/data" LC_ALL=C

SOURCE_FILES="$ARCHIVE_ROOT/src/modes/time_attack_ghost.gd
$ARCHIVE_ROOT/src/modes/time_attack_ghost_playback.gd
$SCRIPT_DIR/failure_probe.gd
$SCRIPT_DIR/lab_project.godot
$SCRIPT_DIR/validate_time_attack_ghost.gd"
BEFORE=$(shasum -a 256 $SOURCE_FILES) || exit 2
printf '%s\n' "$BEFORE"
echo "godot_version=$ACTUAL_VERSION"
echo "private_stage=$STAGE"
cd "$STAGE" || exit 2
timeout -k 5 120 "$GODOT_BIN" --headless --path "$STAGE" --import >"$RUN_DIR/import.log" 2>&1 || {
	cat "$RUN_DIR/import.log" >&2; exit 1;
}
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL' "$RUN_DIR/import.log"; then
	cat "$RUN_DIR/import.log" >&2; exit 1
fi
timeout -k 5 120 "$GODOT_BIN" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/time_attack_ghost_lab/validate_time_attack_ghost.gd >"$RUN_DIR/validator.log" 2>&1
VALIDATOR_RC=$?
cat "$RUN_DIR/validator.log"
[ "$VALIDATOR_RC" -eq 0 ] || exit 1
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL' "$RUN_DIR/validator.log"; then
	exit 1
fi
grep -q '^TIME_ATTACK_GHOST_LAB_SUMMARY .*"pass":true' "$RUN_DIR/validator.log" || exit 1
grep -q '^CHECKS_TOTAL=[1-9][0-9]* CHECKS_FAILED=0$' "$RUN_DIR/validator.log" || exit 1

timeout -k 5 120 "$GODOT_BIN" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/time_attack_ghost_lab/failure_probe.gd >"$RUN_DIR/failure.log" 2>&1
PROBE_RC=$?
cat "$RUN_DIR/failure.log"
[ "$PROBE_RC" -eq 3 ] || { echo "failure probe rc=$PROBE_RC, expected 3" >&2; exit 1; }
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL' "$RUN_DIR/failure.log"; then
	exit 1
fi
grep -q '^TIME_ATTACK_GHOST_FAILURE_PROBE .*"pass":false' "$RUN_DIR/failure.log" || exit 1
grep -q '^CHECKS_TOTAL=[1-9][0-9]* CHECKS_FAILED=[1-9][0-9]*$' "$RUN_DIR/failure.log" || exit 1

AFTER=$(shasum -a 256 $SOURCE_FILES) || exit 2
[ "$BEFORE" = "$AFTER" ] || { echo "source hash changed during validation" >&2; exit 1; }
cd "$ARCHIVE_ROOT" || exit 2
cleanup
trap - EXIT HUP INT TERM
[ ! -e "$RUN_DIR" ] || { echo "private cleanup failed" >&2; exit 1; }
echo "TIME_ATTACK_GHOST_PRIVATE_VALIDATION PASS"
