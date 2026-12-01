#!/bin/sh
# Private plain-source Riviera clearance lab. No Git state is mutated.
# Usage: run_validation.sh [--project DIR] [--godot BIN] [--work-root DIR]
#                          [--log FILE] [--summary-out FILE] [--keep-scratch]
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
[ -f "$LOCK_FILE" ] || touch "$LOCK_FILE" || exit 2
command -v "$GODOT_BIN" >/dev/null 2>&1 || GODOT_BIN="$PROJECT/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"
WORK_ROOT=${ROADSTORM_CLEARANCE_WORK_ROOT:-$PROJECT/work/course_clearance_lab}
LOG_FILE=""
SUMMARY_OUT=""
KEEP_SCRATCH=0
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--work-root) WORK_ROOT=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	--summary-out) SUMMARY_OUT=$2; shift 2 ;;
	--keep-scratch) KEEP_SCRATCH=1; shift ;;
	-h|--help) echo "Usage: $0 [--project DIR] [--godot BIN] [--work-root DIR] [--log FILE] [--summary-out FILE] [--keep-scratch]"; exit 0 ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
[ -f "$PROJECT/project.godot" ] || exit 2
[ -x "$GODOT_BIN" ] || command -v "$GODOT_BIN" >/dev/null 2>&1 || exit 2
mkdir -p "$WORK_ROOT" || exit 2
RUN_DIR=$(mktemp -d "$WORK_ROOT/clearance-run.XXXXXX") || exit 2
STAGE="$RUN_DIR/stage"
cleanup() {
	if [ "$KEEP_SCRATCH" -eq 0 ] && [ -d "$RUN_DIR" ]; then rm -rf "$RUN_DIR"; fi
}
trap cleanup EXIT HUP INT TERM
mkdir -p "$STAGE/home" "$STAGE/tmp" "$STAGE/cache" "$STAGE/config" "$STAGE/data" || exit 2
# Export committed plain source, then overlay exactly the two owned paths.
git -C "$PROJECT" archive --format=tar HEAD >"$RUN_DIR/source.tar" || exit 2
tar -xf "$RUN_DIR/source.tar" -C "$STAGE" || exit 2
[ ! -e "$STAGE/.git" ] && [ ! -e "$STAGE/.godot" ] || exit 2
cp "$PROJECT/src/course/course_clearance.gd" "$STAGE/src/course/course_clearance.gd" || exit 2
mkdir -p "$STAGE/tools/course_clearance_lab" || exit 2
cp -R "$PROJECT/tools/course_clearance_lab/." "$STAGE/tools/course_clearance_lab/" || exit 2
find "$STAGE" -type d -name .godot -prune -exec rm -rf {} + || exit 2
export HOME="$STAGE/home" TMPDIR="$STAGE/tmp" XDG_CACHE_HOME="$STAGE/cache" XDG_CONFIG_HOME="$STAGE/config" XDG_DATA_HOME="$STAGE/data" LC_ALL=C
PINNED="4.7.2.stable.official.ed1daf0bf"
run_godot() {
	log=$1; shift
	timeout -k 5 120 /usr/bin/lockf -k -w -t 600 "$LOCK_FILE" "$GODOT_BIN" "$@" >>"$RUN_DIR/$log" 2>&1
}
VERSION_LOG="$RUN_DIR/version.log"
run_godot version.log --version || { tail -20 "$VERSION_LOG"; exit 2; }
case "$(tail -n 1 "$VERSION_LOG")" in *"$PINNED"*) ;; *) echo "engine version mismatch" >&2; exit 2 ;; esac
run_godot import.log --headless --path "$STAGE" --import || { tail -40 "$RUN_DIR/import.log"; exit 1; }
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^FATAL' "$RUN_DIR/import.log"; then tail -40 "$RUN_DIR/import.log"; exit 1; fi
run_godot validator.log --headless --fixed-fps 60 --path "$STAGE" --script res://tools/course_clearance_lab/validate_course_clearance_lab.gd -- --summary-out="$RUN_DIR/summary.json"
VALIDATOR_RC=$?
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^FATAL' "$RUN_DIR/validator.log"; then VALIDATOR_RC=1; fi
grep '^COURSE_CLEARANCE_LAB_SUMMARY ' "$RUN_DIR/validator.log" || VALIDATOR_RC=1
grep '^CHECKS_TOTAL=' "$RUN_DIR/validator.log" || VALIDATOR_RC=1
grep '^COURSE_CLEARANCE_LAB_CASE ' "$RUN_DIR/validator.log" || true
grep '^CHECKS_TOTAL=' "$RUN_DIR/validator.log" || true
run_godot probe.log --headless --fixed-fps 60 --path "$STAGE" --script res://tools/course_clearance_lab/failure_probe.gd
PROBE_RC=$?
grep '^COURSE_CLEARANCE_FAILURE_PROBE ' "$RUN_DIR/probe.log" || PROBE_RC=1
grep '^CHECKS_TOTAL=' "$RUN_DIR/probe.log" || true
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^FATAL' "$RUN_DIR/probe.log"; then PROBE_RC=1; fi
[ "$VALIDATOR_RC" -eq 0 ] && [ "$PROBE_RC" -eq 3 ] || exit 1
[ -s "$RUN_DIR/summary.json" ] || exit 1
if [ -n "$LOG_FILE" ]; then cp "$RUN_DIR/validator.log" "$LOG_FILE" || exit 1; fi
if [ -n "$SUMMARY_OUT" ]; then cp "$RUN_DIR/summary.json" "$SUMMARY_OUT" || exit 1; fi
echo "[course-clearance] PASS engine=$(tail -n 1 "$VERSION_LOG") validator_rc=$VALIDATOR_RC probe_rc=$PROBE_RC"
if [ "$KEEP_SCRATCH" -eq 1 ]; then echo "[course-clearance] scratch=$RUN_DIR"; fi
