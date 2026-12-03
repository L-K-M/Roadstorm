#!/bin/sh
# Frozen plain-source, private-cache, shared-lock validation runner.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
if [ -n "${ROADSTORM_GODOT:-}" ]; then
	GODOT_BIN=$ROADSTORM_GODOT
elif command -v godot >/dev/null 2>&1; then
	GODOT_BIN=godot
else
	GODOT_BIN="$PROJECT/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"
fi
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
WORK_ROOT=${ROADSTORM_COURSE_SCENE_INSTANCE_WORK_ROOT:-$PROJECT/work/course_scene_instance_lab}
SOURCE_SHA=""
LOG_FILE=""; SUMMARY_OUT=""; EVIDENCE_OUT=""; KEEP=0; WAIT=300; LIMIT=120
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--lock) LOCK_FILE=$2; shift 2 ;;
	--work-root) WORK_ROOT=$2; shift 2 ;;
	--source-sha) SOURCE_SHA=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	--summary-out) SUMMARY_OUT=$2; shift 2 ;;
	--evidence-out) EVIDENCE_OUT=$2; shift 2 ;;
	--lock-wait) WAIT=$2; shift 2 ;;
	--outer-timeout) LIMIT=$2; shift 2 ;;
	--keep-scratch) KEEP=1; shift ;;
	-h|--help) echo "Usage: run_validation.sh [--project DIR] [--godot BIN] [--lock FILE] [--source-sha COMMIT] [--work-root DIR] [--lock-wait N] [--outer-timeout N] [--log FILE] [--summary-out FILE] [--evidence-out FILE] [--keep-scratch]"; exit 0 ;;
	*) echo "unknown argument: $1" >&2; exit 2 ;;
	esac
done
case "$WAIT:$LIMIT" in *[!0-9:]*|:*|*:) echo "timeouts must be positive integers" >&2; exit 2 ;; esac
[ "$WAIT" -gt 0 ] && [ "$LIMIT" -gt 0 ] && [ "$LIMIT" -le 120 ] || exit 2
for tool in git tar shasum awk grep tail head ps cp mkdir mktemp sleep kill rm timeout dirname basename; do
	command -v "$tool" >/dev/null 2>&1 || { echo "missing tool: $tool" >&2; exit 2; }
done
[ -f "$PROJECT/project.godot" ] && [ -d "$PROJECT/.git" ] || exit 2
[ -f "$PROJECT/src/course/course_scene_instance.gd" ] && [ -f "$PROJECT/src/course/course_look.gd" ] \
	&& [ -d "$PROJECT/content/courses/palettes" ] && [ -d "$PROJECT/tools/course_scene_instance_lab" ] || exit 2
[ -x "$GODOT_BIN" ] || command -v "$GODOT_BIN" >/dev/null 2>&1 || { echo "Godot not found: $GODOT_BIN" >&2; exit 2; }
[ -d "$(dirname -- "$LOCK_FILE")" ] || exit 2
PROJECT_CANON=$(CDPATH= cd -- "$PROJECT" && pwd -P)
mkdir -p "$WORK_ROOT" || exit 2
WORK_CANON=$(CDPATH= cd -- "$WORK_ROOT" && pwd -P)
case "$WORK_CANON" in "$PROJECT_CANON/work"|"$PROJECT_CANON/work"/*) ;; *) echo "work root must be under ignored work/" >&2; exit 2 ;; esac
RUN_DIR=$(mktemp -d "$WORK_CANON/course-scene-instance.XXXXXX") || exit 2
RUN_DIR=$(CDPATH= cd -- "$RUN_DIR" && pwd -P)
STAGE=$RUN_DIR/stage; LOGS=$RUN_DIR/logs; SUMMARY=$RUN_DIR/runner_summary.txt
mkdir -p "$STAGE" "$LOGS" "$RUN_DIR/home" "$RUN_DIR/tmp" "$RUN_DIR/cache" "$RUN_DIR/config" "$RUN_DIR/data" || exit 2
export HOME=$RUN_DIR/home TMPDIR=$RUN_DIR/tmp XDG_CACHE_HOME=$RUN_DIR/cache XDG_CONFIG_HOME=$RUN_DIR/config XDG_DATA_HOME=$RUN_DIR/data LC_ALL=C
CURRENT_PIDFILE=""; CLEANED=0; STRAY=0
stop_child() {
	[ -n "$CURRENT_PIDFILE" ] && [ -f "$CURRENT_PIDFILE" ] || return 0
	pid=$(cat "$CURRENT_PIDFILE")
	case "$pid" in ''|*[!0-9]*) return 0 ;; esac
	kill -0 "$pid" 2>/dev/null || return 0
	cmd=$(ps -p "$pid" -o command=)
	case "$cmd" in *"$GODOT_BIN"*) STRAY=1; echo "stranded_child=$pid" >>"$SUMMARY"; kill -TERM "$pid" 2>/dev/null; sleep 1; kill -KILL "$pid" 2>/dev/null ;; esac
}
cleanup() {
	[ "$CLEANED" = 1 ] && return
	CLEANED=1; stop_child
	[ "$KEEP" = 1 ] && return
	case "$RUN_DIR" in */course-scene-instance.*) rm -rf "$RUN_DIR" ;; *) return ;; esac
	[ ! -e "$RUN_DIR" ] || echo "cleanup failed: $RUN_DIR" >&2
}
trap cleanup EXIT
trap 'exit 130' HUP INT TERM
fatal() { code=$1; shift; echo "$*" >&2; echo "runner_error=$*" >>"$SUMMARY"; exit "$code"; }
run_godot() {
	CURRENT_PIDFILE=$1; out=$2; shift 2; : >"$CURRENT_PIDFILE"; : >"$out"
	sh -c 'echo $$ > "$1"; shift; exec "$@"' _ "$CURRENT_PIDFILE" timeout -k 5 "$LIMIT" "$@" >>"$out" 2>&1 9>&- &
	wrapper=$!
	( exec 9>&-; sleep "$LIMIT"; kill -0 "$wrapper" 2>/dev/null && { stop_child; kill -TERM "$wrapper" 2>/dev/null; sleep 1; kill -KILL "$wrapper" 2>/dev/null; } ) >/dev/null 2>&1 &
	watch=$!
	wait "$wrapper"; rc=$?
	kill "$watch" 2>/dev/null; wait "$watch" 2>/dev/null
	stop_child; CURRENT_PIDFILE=""
	return "$rc"
}
clean_log() { ! grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL' "$1"; }
[ -n "$SOURCE_SHA" ] || SOURCE_SHA=$(git -C "$PROJECT" rev-parse --verify 'HEAD^{commit}') || fatal 2 "HEAD resolution failed"
SOURCE_SHA=$(git -C "$PROJECT" rev-parse --verify "$SOURCE_SHA^{commit}") || fatal 2 "source resolution failed"
git -C "$PROJECT" archive --format=tar "$SOURCE_SHA" >"$RUN_DIR/source.tar" || fatal 2 "archive failed"
ARCHIVE_SHA=$(shasum -a 256 "$RUN_DIR/source.tar" | awk '{print $1}')
tar -xf "$RUN_DIR/source.tar" -C "$STAGE" || fatal 2 "extract failed"
[ -f "$STAGE/project.godot" ] && [ ! -e "$STAGE/.git" ] && [ ! -e "$STAGE/.godot" ] || fatal 2 "invalid plain stage"
{
	find "$PROJECT/src/course/course_scene_instance.gd" -type f -print
	find "$PROJECT/src/course/course_look.gd" -type f -print
	find "$PROJECT/content/courses/palettes" -type f -name '*.json' -print
	find "$PROJECT/tools/course_scene_instance_lab" -type f ! -path '*/__pycache__/*' -print
} >"$RUN_DIR/overlay_paths"
: >"$RUN_DIR/overlay.sha256"
while IFS= read -r source; do
	rel=${source#"$PROJECT/"}
	case "$rel" in src/course/course_scene_instance.gd|src/course/course_look.gd|content/courses/palettes/*.json|tools/course_scene_instance_lab/*) ;; *) fatal 2 "non-owned overlay: $rel" ;; esac
	mkdir -p "$STAGE/$(dirname -- "$rel")" && cp "$source" "$STAGE/$rel" || fatal 2 "overlay failed: $rel"
	( cd "$PROJECT" && shasum -a 256 "$rel" ) >>"$RUN_DIR/overlay.sha256"
done <"$RUN_DIR/overlay_paths"
( cd "$STAGE" && shasum -a 256 -c "$RUN_DIR/overlay.sha256" ) >"$LOGS/overlay-check.log" 2>&1 || fatal 2 "staged overlay hashes differ"
{
	echo "source_sha=$SOURCE_SHA"; echo "source_archive_sha256=$ARCHIVE_SHA"
	echo "overlay_manifest_sha256=$(shasum -a 256 "$RUN_DIR/overlay.sha256" | awk '{print $1}')"
	cat "$RUN_DIR/overlay.sha256"
} >"$SUMMARY"
touch "$LOCK_FILE" || fatal 2 "lock unavailable"
exec 9<>"$LOCK_FILE" || fatal 2 "lock open failed"
/usr/bin/lockf -k -t "$WAIT" 9 || fatal 2 "lock timeout"
PINNED=4.7.2.stable.official.ed1daf0bf
[ ! -r "$STAGE/tools/toolchain/pin/engine.txt" ] || PINNED=$(awk -F= '/^version_string=/{print $2; exit}' "$STAGE/tools/toolchain/pin/engine.txt")
run_godot "$RUN_DIR/version.pid" "$LOGS/version.log" "$GODOT_BIN" --version || fatal 2 "engine version failed"
VERSION=$(tail -n 1 "$LOGS/version.log")
case "$VERSION" in *"$PINNED"*) ;; *) fatal 2 "engine mismatch: $VERSION" ;; esac
echo "godot_version=$VERSION" >>"$SUMMARY"
run_godot "$RUN_DIR/import.pid" "$LOGS/import.log" "$GODOT_BIN" --headless --path "$STAGE" --import || fatal 1 "import failed"
clean_log "$LOGS/import.log" || fatal 1 "import errors"
status=0; probe_allowed=1
SUMMARY_JSON=$STAGE/course_scene_instance_lab_summary.json
run_godot "$RUN_DIR/validator.pid" "$LOGS/validator.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/course_scene_instance_lab/validate_course_scene_instance_lab.gd -- --summary-out="$SUMMARY_JSON"
rc=$?; echo "validator_rc=$rc" >>"$SUMMARY"
[ "$rc" -eq 0 ] && clean_log "$LOGS/validator.log" || { status=1; probe_allowed=0; }
line=$(grep '^COURSE_SCENE_INSTANCE_LAB_SUMMARY ' "$LOGS/validator.log" | tail -n 1)
case "$line" in *'"schema": "roadstorm.course_scene_instance_lab.summary.v1"'*|*'"schema":"roadstorm.course_scene_instance_lab.summary.v1"'*) ;; *) status=1; probe_allowed=0 ;; esac
cases=$(grep -c '^COURSE_SCENE_INSTANCE_LAB_CASE ' "$LOGS/validator.log" || true)
passing=$(grep '^COURSE_SCENE_INSTANCE_LAB_CASE ' "$LOGS/validator.log" | grep -c '"pass":true' || true)
checks=$(grep '^CHECKS_TOTAL=' "$LOGS/validator.log" | tail -n 1 | awk '{print $1}' | cut -d= -f2)
failed=$(grep '^CHECKS_TOTAL=' "$LOGS/validator.log" | tail -n 1 | awk '{print $2}' | cut -d= -f2)
echo "validator_cases=$cases cases_passing=$passing checks_total=$checks checks_failed=$failed" >>"$SUMMARY"
case "$cases:$passing:$failed" in "$cases:$cases:0") ;; *) status=1; probe_allowed=0 ;; esac
[ "$cases" -gt 0 ] && [ "$checks" -gt 0 ] || { status=1; probe_allowed=0; }
if [ "$probe_allowed" = 1 ]; then
	run_godot "$RUN_DIR/probe.pid" "$LOGS/probe.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/course_scene_instance_lab/failure_probe.gd
	rc=$?; echo "failure_probe_rc=$rc" >>"$SUMMARY"
	[ "$rc" -eq 3 ] && clean_log "$LOGS/probe.log" || status=1
	grep '^COURSE_SCENE_INSTANCE_FAILURE_PROBE ' "$LOGS/probe.log" | grep -Eq '"pass": ?false' || status=1
	grep '^CHECKS_TOTAL=' "$LOGS/probe.log" | grep -Eq 'CHECKS_FAILED=[1-9]' || status=1
	tail -n 2 "$LOGS/probe.log"
else
	echo "probe skipped after validator failure" >&2
fi
tail -n 4 "$LOGS/validator.log"
[ -n "$LOG_FILE" ] && tail -c 2097152 "$LOGS/validator.log" >"$LOG_FILE"
[ -n "$SUMMARY_OUT" ] && [ -f "$SUMMARY_JSON" ] && cp "$SUMMARY_JSON" "$SUMMARY_OUT"
[ -z "$EVIDENCE_OUT" ] || cp "$SUMMARY" "$EVIDENCE_OUT"
echo "runner_status=$status" >>"$SUMMARY"
[ "$STRAY" = 0 ] || status=1
cleanup
[ "$KEEP" = 1 ] || [ ! -e "$RUN_DIR" ] || status=1
if [ "$status" = 0 ]; then echo "PASS cases=$cases checks=$checks source=$SOURCE_SHA"; else echo "FAIL source=$SOURCE_SHA" >&2; fi
exit "$status"
