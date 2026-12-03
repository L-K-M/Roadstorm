#!/bin/sh
# Private pinned-headless validation. Copies only required source into a fresh
# stage; never imports the shared checkout or writes its cache or profiles.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ARCHIVE_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
GODOT_BIN=${ROADSTORM_GODOT:-godot}
PINNED="4.7.2.stable.official.ed1daf0bf"
GODOT_BIN=$(command -v "$GODOT_BIN") || { echo "missing pinned Godot" >&2; exit 2; }
command -v timeout >/dev/null 2>&1 || { echo "missing timeout" >&2; exit 2; }
ACTUAL_VERSION=$("$GODOT_BIN" --version 2>/dev/null | tail -n 1)
case "$ACTUAL_VERSION" in *"$PINNED"*) ;; *) echo "wrong Godot version: $ACTUAL_VERSION" >&2; exit 2;; esac
mkdir -p "$ARCHIVE_ROOT/work/tmp" || exit 2
RUN_DIR=$(mktemp -d "$ARCHIVE_ROOT/work/tmp/time-attack-records.XXXXXX") || exit 2
STAGE="$RUN_DIR/stage"
cleanup() { rm -rf "$RUN_DIR"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$STAGE/src/modes" "$STAGE/src/save" "$STAGE/src/input" \
	"$STAGE/src/progression" "$STAGE/tools/time_attack_records_lab" "$RUN_DIR/home" "$RUN_DIR/tmp" \
	"$RUN_DIR/cache" "$RUN_DIR/config" "$RUN_DIR/data" || exit 2
cp "$SCRIPT_DIR/lab_project.godot" "$STAGE/project.godot" || exit 2
cp "$ARCHIVE_ROOT/src/modes/time_attack_session.gd" "$STAGE/src/modes/" || exit 2
cp "$ARCHIVE_ROOT/src/modes/time_attack_records.gd" "$STAGE/src/modes/" || exit 2
cp "$ARCHIVE_ROOT/src/save/profile_schema_v2.gd" "$STAGE/src/save/" || exit 2
cp "$ARCHIVE_ROOT/src/progression"/*.gd "$STAGE/src/progression/" || exit 2
mkdir -p "$STAGE/src/data" "$STAGE/src/course" "$STAGE/content" || exit 2
cp "$ARCHIVE_ROOT/src/data"/*.gd "$STAGE/src/data/" || exit 2
cp "$ARCHIVE_ROOT/src/course"/*.gd "$STAGE/src/course/" || exit 2
cp -R "$ARCHIVE_ROOT/content/progression" "$STAGE/content/" || exit 2
cp "$ARCHIVE_ROOT/src/input/binding_preset.gd" "$ARCHIVE_ROOT/src/input/player_roster.gd" "$STAGE/src/input/" || exit 2
cp "$SCRIPT_DIR"/*.gd "$STAGE/tools/time_attack_records_lab/" || exit 2
export HOME="$RUN_DIR/home" TMPDIR="$RUN_DIR/tmp" XDG_CACHE_HOME="$RUN_DIR/cache" \
	XDG_CONFIG_HOME="$RUN_DIR/config" XDG_DATA_HOME="$RUN_DIR/data" LC_ALL=C
shasum -a 256 "$STAGE/src/modes/time_attack_records.gd" "$STAGE/src/modes/time_attack_session.gd" \
	"$STAGE/src/save/profile_schema_v2.gd"
echo "godot_version=$ACTUAL_VERSION"
cd "$STAGE" || exit 2
timeout -k 5 120 "$GODOT_BIN" --headless --path "$STAGE" --import >"$RUN_DIR/import.log" 2>&1 || {
	cat "$RUN_DIR/import.log" >&2; exit 1;
}
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL' "$RUN_DIR/import.log"; then
	cat "$RUN_DIR/import.log" >&2; exit 1
fi
timeout -k 5 120 "$GODOT_BIN" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/time_attack_records_lab/validate_time_attack_records.gd >"$RUN_DIR/validator.log" 2>&1
VALIDATOR_RC=$?
cat "$RUN_DIR/validator.log"
[ "$VALIDATOR_RC" -eq 0 ] || exit 1
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL' "$RUN_DIR/validator.log"; then exit 1; fi
grep -q '^TIME_ATTACK_RECORDS_LAB_SUMMARY .*"pass":true' "$RUN_DIR/validator.log" || exit 1
grep -q '^CHECKS_TOTAL=[1-9][0-9]* CHECKS_FAILED=0$' "$RUN_DIR/validator.log" || exit 1
timeout -k 5 120 "$GODOT_BIN" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/time_attack_records_lab/failure_probe.gd >"$RUN_DIR/failure.log" 2>&1
PROBE_RC=$?
cat "$RUN_DIR/failure.log"
[ "$PROBE_RC" -eq 3 ] || { echo "failure probe rc=$PROBE_RC, expected 3" >&2; exit 1; }
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL' "$RUN_DIR/failure.log"; then exit 1; fi
grep -q '^TIME_ATTACK_RECORDS_FAILURE_PROBE .*"pass":false' "$RUN_DIR/failure.log" || exit 1
grep -q '^CHECKS_TOTAL=[1-9][0-9]* CHECKS_FAILED=[1-9][0-9]*$' "$RUN_DIR/failure.log" || exit 1
cd "$ARCHIVE_ROOT" || exit 2
cleanup
trap - EXIT HUP INT TERM
[ ! -e "$RUN_DIR" ] || { echo "private cleanup failed" >&2; exit 1; }
echo "TIME_ATTACK_RECORDS_PRIVATE_VALIDATION PASS"
