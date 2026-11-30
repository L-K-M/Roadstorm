#!/bin/sh
# Roadstorm Racer! - Riviera Run graybox route laboratory runner.
#
# Usage:
#   run_validation.sh [--project DIR] [--godot BIN] [--lock FILE]
#       [--source-sha COMMIT] [--work-root DIR] [--lock-wait SECONDS]
#       [--outer-timeout SECONDS] [--log FILE] [--summary-out FILE]
#       [--evidence-out FILE] [--reference-summary-out FILE] [--keep-scratch]
#
# The runner exports a plain frozen `git archive` of the selected checkout's
# current committed HEAD by default, or of the exact commit named by
# --source-sha / ROADSTORM_RIVIERA_SOURCE_SHA for a historical candidate.
# It overlays only content/courses/riviera_run.json and
# tools/riviera_lab/** from the selected checkout, imports that private copy,
# runs the Riviera laboratory, the physical reference lap and the deliberate
# failure probe, and never
# imports or writes the live checkout's .godot cache.  Every engine call is
# bounded by `timeout -k 5` and by the runner's own outer watchdog.
#
# Exit codes: 0 = laboratory passed, the summary gates held, the deliberate
# failure probe exited its distinctive rc 3, and scratch cleanup succeeded;
# 1 = a validation/output/cleanup gate failed; 2 = unsafe input, missing
# tools, an unusable/mismatched engine, or an archive/overlay failure.

set -u

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
# The pinned editor is `godot` on PATH when present, otherwise the recorded
# coordinator toolchain binary. ROADSTORM_GODOT / --godot overrides both.
if [ -n "${ROADSTORM_GODOT:-}" ]; then
	GODOT_BIN=$ROADSTORM_GODOT
elif command -v godot >/dev/null 2>&1; then
	GODOT_BIN=godot
else
	GODOT_BIN="$PROJECT/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"
fi
DEFAULT_LOCK="$PROJECT/work/agents/coordinator/godot-test.lock"
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$DEFAULT_LOCK}
# Stage the private copy under the repository's ignored work/ tree unless the
# caller pins another directory there.
WORK_ROOT=${ROADSTORM_RIVIERA_WORK_ROOT:-$PROJECT/work/riviera_lab}
# Default the frozen source to the selected checkout's current committed HEAD,
# so a normal run never silently validates a stale route. An explicit
# --source-sha or ROADSTORM_RIVIERA_SOURCE_SHA pins a historical commit.
SOURCE_SHA_EXPLICIT=0
SOURCE_SHA=""
if [ -n "${ROADSTORM_RIVIERA_SOURCE_SHA:-}" ]; then
	SOURCE_SHA=$ROADSTORM_RIVIERA_SOURCE_SHA
	SOURCE_SHA_EXPLICIT=1
fi
LOCK_WAIT_S=${ROADSTORM_LOCK_WAIT:-300}
# Engine calls are clamped to at most 120 s so a stalled editor cannot hang
# the shared-lock sequence indefinitely.
OUTER_TIMEOUT_S=${ROADSTORM_OUTER_TIMEOUT:-120}
if [ "$OUTER_TIMEOUT_S" -gt 120 ]; then
	OUTER_TIMEOUT_S=120
fi
LOG_FILE=""
SUMMARY_OUT=""
EVIDENCE_OUT=""
REFERENCE_SUMMARY_OUT=""
KEEP_SCRATCH=0

RUN_DIR=""
CURRENT_PIDFILE=""
CLEANUP_DONE=0
CLEANUP_OK=0
STRAY_CHILD=0

usage() {
	cat <<'EOF'
Usage: run_validation.sh [--project DIR] [--godot BIN] [--lock FILE]
       [--source-sha COMMIT] [--work-root DIR] [--lock-wait SECONDS]
       [--outer-timeout SECONDS] [--log FILE] [--summary-out FILE]
       [--evidence-out FILE] [--reference-summary-out FILE] [--keep-scratch]

Runs the Riviera Run graybox route laboratory against a frozen git archive of
the selected checkout's current committed HEAD, overlaid only with
content/courses/riviera_run.json and tools/riviera_lab/** from the selected
checkout. --source-sha COMMIT pins an exact historical candidate instead. The
resolved source SHA and archive SHA-256 are recorded in the evidence. The
private stage defaults to the ignored work/riviera_lab directory; --work-root,
when supplied, must still resolve under the repository's ignored work/ tree. A
normal run removes its scratch directory and only reports PASS when that
removal succeeded; --keep-scratch preserves the frozen stage, logs and private
cache.
EOF
}

die_usage() {
	echo "$1" >&2
	usage >&2
	exit 2
}

while [ $# -gt 0 ]; do
	case "$1" in
	--project)
		[ $# -ge 2 ] || die_usage "--project needs a value"
		PROJECT=$2; shift 2 ;;
	--project=*)
		PROJECT=${1#*=}; shift ;;
	--godot)
		[ $# -ge 2 ] || die_usage "--godot needs a value"
		GODOT_BIN=$2; shift 2 ;;
	--godot=*)
		GODOT_BIN=${1#*=}; shift ;;
	--lock)
		[ $# -ge 2 ] || die_usage "--lock needs a value"
		LOCK_FILE=$2; shift 2 ;;
	--lock=*)
		LOCK_FILE=${1#*=}; shift ;;
	--source-sha)
		[ $# -ge 2 ] || die_usage "--source-sha needs a value"
		SOURCE_SHA=$2; SOURCE_SHA_EXPLICIT=1; shift 2 ;;
	--source-sha=*)
		SOURCE_SHA=${1#*=}; SOURCE_SHA_EXPLICIT=1; shift ;;
	--work-root)
		[ $# -ge 2 ] || die_usage "--work-root needs a value"
		WORK_ROOT=$2; shift 2 ;;
	--work-root=*)
		WORK_ROOT=${1#*=}; shift ;;
	--lock-wait)
		[ $# -ge 2 ] || die_usage "--lock-wait needs a value"
		LOCK_WAIT_S=$2; shift 2 ;;
	--lock-wait=*)
		LOCK_WAIT_S=${1#*=}; shift ;;
	--outer-timeout)
		[ $# -ge 2 ] || die_usage "--outer-timeout needs a value"
		OUTER_TIMEOUT_S=$2; shift 2 ;;
	--outer-timeout=*)
		OUTER_TIMEOUT_S=${1#*=}; shift ;;
	--log)
		[ $# -ge 2 ] || die_usage "--log needs a value"
		LOG_FILE=$2; shift 2 ;;
	--log=*)
		LOG_FILE=${1#*=}; shift ;;
	--summary-out)
		[ $# -ge 2 ] || die_usage "--summary-out needs a value"
		SUMMARY_OUT=$2; shift 2 ;;
	--summary-out=*)
		SUMMARY_OUT=${1#*=}; shift ;;
	--evidence-out)
		[ $# -ge 2 ] || die_usage "--evidence-out needs a value"
		EVIDENCE_OUT=$2; shift 2 ;;
	--evidence-out=*)
		EVIDENCE_OUT=${1#*=}; shift ;;
	--reference-summary-out)
		[ $# -ge 2 ] || die_usage "--reference-summary-out needs a value"
		REFERENCE_SUMMARY_OUT=$2; shift 2 ;;
	--reference-summary-out=*)
		REFERENCE_SUMMARY_OUT=${1#*=}; shift ;;
	--keep-scratch)
		KEEP_SCRATCH=1; shift ;;
	-h | --help)
		usage; exit 0 ;;
	*)
		die_usage "unknown option: $1" ;;
	esac
done

positive_integer() {
	case "$1" in
	'' | *[!0-9]*) return 1 ;;
	esac
	[ "$1" -gt 0 ]
}

positive_integer "$LOCK_WAIT_S" || die_usage "--lock-wait must be a positive integer"
positive_integer "$OUTER_TIMEOUT_S" || die_usage "--outer-timeout must be a positive integer"

for tool in git tar lockf shasum sed awk grep tail head ps cp cmp sort find dirname basename mkdir mktemp sleep kill rm timeout; do
	command -v "$tool" >/dev/null 2>&1 || {
		echo "run_validation: required tool missing from PATH: $tool" >&2
		exit 2
	}
done
[ -f "$PROJECT/project.godot" ] || {
	echo "run_validation: not a project root: $PROJECT" >&2
	exit 2
}
[ -d "$PROJECT/.git" ] || {
	echo "run_validation: project has no .git directory for read-only archive export: $PROJECT" >&2
	exit 2
}
[ -f "$PROJECT/content/courses/riviera_run.json" ] || {
	echo "run_validation: missing owned overlay content/courses/riviera_run.json" >&2
	exit 2
}
[ -d "$PROJECT/tools/riviera_lab" ] || {
	echo "run_validation: missing owned overlay tools/riviera_lab" >&2
	exit 2
}
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "run_validation: Godot binary not found: $GODOT_BIN" >&2
	exit 2
fi
[ -d "$(dirname -- "$LOCK_FILE")" ] || {
	echo "run_validation: lock directory missing: $(dirname -- "$LOCK_FILE")" >&2
	exit 2
}
touch "$LOCK_FILE" 2>/dev/null || {
	echo "run_validation: cannot create shared lock file: $LOCK_FILE" >&2
	exit 2
}

PROJECT_CANON=$(CDPATH= cd -- "$PROJECT" 2>/dev/null && pwd -P) || {
	echo "run_validation: cannot resolve project root: $PROJECT" >&2
	exit 2
}

mkdir -p "$WORK_ROOT" 2>/dev/null || {
	echo "run_validation: cannot create work root: $WORK_ROOT" >&2
	exit 2
}
WORK_CANON=$(CDPATH= cd -- "$WORK_ROOT" 2>/dev/null && pwd -P) || {
	echo "run_validation: cannot resolve work root: $WORK_ROOT" >&2
	exit 2
}
case "$WORK_CANON" in
"$PROJECT_CANON/work" | "$PROJECT_CANON/work"/*) ;;
*)
	echo "run_validation: --work-root must stay under ignored $PROJECT_CANON/work" >&2
	exit 2
;;
esac
RUN_DIR=$(mktemp -d "$WORK_CANON/riviera-lab.XXXXXX" 2>/dev/null) || {
	echo "run_validation: cannot create a fresh run directory under $WORK_CANON" >&2
	exit 2
}
RUN_DIR=$(CDPATH= cd -- "$RUN_DIR" 2>/dev/null && pwd -P) || {
	echo "run_validation: cannot resolve run directory" >&2
	exit 2
}

STAGE="$RUN_DIR/stage"
RESULTS="$RUN_DIR/results"
LOGS="$RUN_DIR/logs"
SUMMARY="$RUN_DIR/runner_summary.txt"

mkdir -p "$STAGE" "$RESULTS" "$LOGS" \
	"$RUN_DIR/home" "$RUN_DIR/tmp" "$RUN_DIR/xdg-cache" "$RUN_DIR/xdg-config" "$RUN_DIR/xdg-data" || exit 2
: >"$SUMMARY"

export HOME="$RUN_DIR/home"
export TMPDIR="$RUN_DIR/tmp"
export XDG_CACHE_HOME="$RUN_DIR/xdg-cache"
export XDG_CONFIG_HOME="$RUN_DIR/xdg-config"
export XDG_DATA_HOME="$RUN_DIR/xdg-data"
export LC_ALL=C

# Stop only the one engine child whose exact PID this runner's exec wrapper
# wrote. The command is inspected before signalling; no process-name pattern
# kill is ever used. A marker file records the stranding and forces failure.
stop_exact_child() {
	_pidfile=$1
	_child=$(cat "$_pidfile" 2>/dev/null || true)
	case "$_child" in
	'' | *[!0-9]*) return 0 ;;
	esac
	if ! kill -0 "$_child" 2>/dev/null; then
		return 0
	fi
	_cmd=$(ps -p "$_child" -o command= 2>/dev/null || true)
	case "$_cmd" in
	*"$GODOT_BIN"*)
		echo "[riviera-lab] stopping stranded exact Godot child pid=$_child command=$_cmd" >&2
		echo "pid=$_child command=$_cmd" >>"$RUN_DIR/stranded_children.txt"
		: >"$RUN_DIR/.stranded"
		STRAY_CHILD=1
		kill -TERM "$_child" 2>/dev/null || true
		sleep 1
		if kill -0 "$_child" 2>/dev/null; then
			kill -KILL "$_child" 2>/dev/null || true
		fi
		;;
	*)
		echo "[riviera-lab] exact child pid=$_child no longer matches the Godot command; not signalling it" >&2
		;;
	esac
}

stop_current_child() {
	if [ -n "$CURRENT_PIDFILE" ]; then
		stop_exact_child "$CURRENT_PIDFILE"
	fi
}

# cleanup removes the scratch run directory and verifies the removal. A PASS
# requires this to succeed unless --keep-scratch was given. It is idempotent so
# the explicit call and the EXIT trap can both reach it.
cleanup() {
	if [ "$CLEANUP_DONE" -eq 1 ]; then
		return 0
	fi
	CLEANUP_DONE=1
	stop_current_child
	if [ -z "$RUN_DIR" ] || [ ! -d "$RUN_DIR" ]; then
		CLEANUP_OK=1
		return 0
	fi
	case "$RUN_DIR" in
	*/riviera-lab.*) ;;
	*)
		echo "[riviera-lab] refusing to clean unexpected run directory: $RUN_DIR" >&2
		return 0
		;;
	esac
	if [ "$KEEP_SCRATCH" -eq 1 ]; then
		CLEANUP_OK=1
		return 0
	fi
	rm -rf "$RUN_DIR" 2>/dev/null
	if [ -e "$RUN_DIR" ]; then
		echo "[riviera-lab] scratch cleanup FAILED; run directory remains: $RUN_DIR" >&2
		return 0
	fi
	CLEANUP_OK=1
	return 0
}

trap cleanup EXIT
trap 'exit 130' HUP INT TERM

fatal() {
	_code=$1
	shift
	echo "run_validation: $*" >&2
	echo "runner_error=$*" >>"$SUMMARY"
	exit "$_code"
}

# run_godot <pidfile> <logfile> <command...>: one outer-bounded engine call.
# The inner shell records its PID and execs the command, so the watchdog can
# terminate exactly that process rather than matching processes by name. The
# lock fd 9 is closed in the child and in the watchdog so neither can hold the
# shared lock after this shell exits.
run_godot() {
	_pidfile=$1
	_out=$2
	shift 2
	: >"$_pidfile"
	CURRENT_PIDFILE=$_pidfile
	sh -c 'echo $$ > "$1"; shift; exec "$@"' _ "$_pidfile" timeout -k 5 "$OUTER_TIMEOUT_S" "$@" >>"$_out" 2>&1 9>&- &
	_wrapper=$!
	(
		exec 9>&-
		sleep "$OUTER_TIMEOUT_S" 2>/dev/null
		if kill -0 "$_wrapper" 2>/dev/null; then
			stop_exact_child "$_pidfile"
			kill -TERM "$_wrapper" 2>/dev/null || true
			sleep 1
			kill -KILL "$_wrapper" 2>/dev/null || true
		fi
	) >/dev/null 2>&1 &
	_watch=$!
	wait "$_wrapper" 2>/dev/null
	_rc=$?
	kill "$_watch" 2>/dev/null || true
	wait "$_watch" 2>/dev/null || true
	stop_exact_child "$_pidfile"
	CURRENT_PIDFILE=""
	return "$_rc"
}

engine_log_clean() {
	_log=$1
	if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL' "$_log"; then
		return 1
	fi
	return 0
}

cap_log() {
	_log=${1:-}
	_limit=8388608
	if [ -n "$_log" ] && [ -f "$_log" ] && [ "$(wc -c <"$_log")" -gt "$_limit" ]; then
		tail -c "$_limit" "$_log" >"$_log.capped" 2>/dev/null && mv "$_log.capped" "$_log"
	fi
}

# json_int_field <json> <key>: first integer value for a flat key. Used only
# for top-level summary fields that occur once in the compact summary line.
json_int_field() {
	_json=$1
	_key=$2
	printf '%s' "$_json" | sed -n "s/.*\"$_key\":\([0-9][0-9]*\).*/\1/p" | head -n 1
}

echo "[riviera-lab] run directory: $RUN_DIR"
echo "run_dir=$RUN_DIR" >>"$SUMMARY"

# Freeze the committed input with the required plain archive. Git is used
# only for read-only object resolution and source export; no branch, worktree,
# index or repository state is changed. Without an explicit pin the frozen
# input is the checkout's current committed HEAD, never a stale hard-coded SHA.
PROJECT_HEAD_SHA=$(git -C "$PROJECT" rev-parse --verify HEAD^{commit} 2>"$LOGS/git-head-revparse.log") || \
	fatal 2 "git rev-parse HEAD failed; see $LOGS/git-head-revparse.log"
echo "project_head_sha=$PROJECT_HEAD_SHA" >>"$SUMMARY"
if [ "$SOURCE_SHA_EXPLICIT" -eq 1 ]; then
	SOURCE_BASE_SHA=$(git -C "$PROJECT" rev-parse --verify "$SOURCE_SHA^{commit}" 2>"$LOGS/git-revparse.log") || \
		fatal 2 "git rev-parse for source commit $SOURCE_SHA failed; see $LOGS/git-revparse.log"
	echo "source_sha_source=explicit" >>"$SUMMARY"
else
	SOURCE_SHA=$PROJECT_HEAD_SHA
	SOURCE_BASE_SHA=$PROJECT_HEAD_SHA
	echo "source_sha_source=project_head" >>"$SUMMARY"
fi
echo "requested_source_sha=$SOURCE_SHA" >>"$SUMMARY"
echo "source_base_sha=$SOURCE_BASE_SHA" >>"$SUMMARY"

ARCHIVE="$RUN_DIR/source.tar"
git -C "$PROJECT" archive --format=tar "$SOURCE_BASE_SHA" >"$ARCHIVE" 2>"$LOGS/git-archive.log" || \
	fatal 2 "git archive $SOURCE_BASE_SHA failed; see $LOGS/git-archive.log"
SOURCE_ARCHIVE_SHA=$(shasum -a 256 "$ARCHIVE" | awk '{print $1}')
echo "source_archive_sha256=$SOURCE_ARCHIVE_SHA" >>"$SUMMARY"

tar -xf "$ARCHIVE" -C "$STAGE" 2>"$LOGS/tar-extract.log" || \
	fatal 2 "archive extraction failed; see $LOGS/tar-extract.log"
[ -f "$STAGE/project.godot" ] || fatal 2 "frozen archive did not contain project.godot"
[ ! -e "$STAGE/.git" ] || fatal 2 "frozen archive unexpectedly contains .git"
[ ! -e "$STAGE/.godot" ] || fatal 2 "frozen archive unexpectedly contains .godot"

# Overlay only the owned Riviera paths. The explicit allowlist guard means no
# other untracked or locally modified path can enter the frozen build.
OVERLAY_LIST="$RUN_DIR/overlay-files.txt"
{
	printf '%s\n' "content/courses/riviera_run.json"
	( cd "$PROJECT" && find tools/riviera_lab -type f -print | sort )
} >"$OVERLAY_LIST"
[ -s "$OVERLAY_LIST" ] || fatal 2 "owned overlay file list is empty"
while IFS= read -r _rel; do
	case "$_rel" in
	content/courses/riviera_run.json | tools/riviera_lab/*) ;;
	*)
		fatal 2 "refusing non-owned overlay path: $_rel"
		;;
	esac
	[ -f "$PROJECT/$_rel" ] || fatal 2 "missing overlay file: $_rel"
	mkdir -p "$STAGE/$(dirname -- "$_rel")" || fatal 2 "cannot create overlay directory for $_rel"
	cp "$PROJECT/$_rel" "$STAGE/$_rel" || fatal 2 "could not overlay $_rel"
done <"$OVERLAY_LIST"

OVERLAY_HASHES="$RUN_DIR/overlay.sha256"
(
	cd "$PROJECT" || exit 1
	while IFS= read -r _rel; do
		shasum -a 256 -- "$_rel"
	done <"$OVERLAY_LIST"
) >"$OVERLAY_HASHES" 2>"$LOGS/shasum-overlay.log" || \
	fatal 2 "could not hash overlay files; see $LOGS/shasum-overlay.log"
STAGED_HASHES="$RUN_DIR/staged-overlay.sha256"
(
	cd "$STAGE" || exit 1
	while IFS= read -r _rel; do
		shasum -a 256 -- "$_rel"
	done <"$OVERLAY_LIST"
) >"$STAGED_HASHES" 2>"$LOGS/shasum-staged.log" || \
	fatal 2 "could not hash staged overlay files; see $LOGS/shasum-staged.log"
cmp -s "$OVERLAY_HASHES" "$STAGED_HASHES" || \
	fatal 1 "staged overlay hashes differ from the owned source overlay"
OVERLAY_MANIFEST_SHA=$(shasum -a 256 "$OVERLAY_HASHES" | awk '{print $1}')
OVERLAY_COUNT=$(awk 'END {print NR}' "$OVERLAY_LIST")
echo "overlay_file_count=$OVERLAY_COUNT" >>"$SUMMARY"
echo "overlay_manifest_sha256=$OVERLAY_MANIFEST_SHA" >>"$SUMMARY"
cat "$OVERLAY_HASHES" >>"$SUMMARY"

# Serialize the whole bounded engine sequence on the coordinator lock. The lock
# is held by this shell and is released by the kernel if the shell exits.
exec 9<>"$LOCK_FILE" 2>"$LOGS/lock-open.log" || \
	fatal 2 "cannot open shared lock file: $LOCK_FILE"
if ! /usr/bin/lockf -k -t "$LOCK_WAIT_S" 9 2>"$LOGS/lock-acquire.log"; then
	fatal 2 "timed out after ${LOCK_WAIT_S}s waiting for shared lock: $LOCK_FILE"
fi
echo "shared_lock_acquired=$LOCK_FILE" >>"$SUMMARY"
echo "[riviera-lab] shared lock acquired: $LOCK_FILE"

PINNED="4.7.2.stable.official.ed1daf0bf"
if [ -r "$STAGE/tools/toolchain/pin/engine.txt" ]; then
	PINNED_FROM_FILE=$(sed -n 's/^version_string=//p' "$STAGE/tools/toolchain/pin/engine.txt" | head -n 1)
	[ -n "$PINNED_FROM_FILE" ] && PINNED=$PINNED_FROM_FILE
fi

echo "[riviera-lab] checking pinned engine: $GODOT_BIN"
VERSION_LOG="$LOGS/godot-version.log"
: >"$VERSION_LOG"
run_godot "$RUN_DIR/version.pid" "$VERSION_LOG" "$GODOT_BIN" --version || \
	fatal 2 "engine --version failed or timed out; see $VERSION_LOG"
ACTUAL_VERSION=$(tail -n 1 "$VERSION_LOG")
case "$ACTUAL_VERSION" in
*"$PINNED"*) ;;
*)
	fatal 2 "engine is not pinned $PINNED (got: $ACTUAL_VERSION)"
	;;
esac
echo "godot_version=$ACTUAL_VERSION" >>"$SUMMARY"

echo "[riviera-lab] importing frozen private project"
IMPORT_LOG="$LOGS/godot-import.log"
: >"$IMPORT_LOG"
run_godot "$RUN_DIR/import.pid" "$IMPORT_LOG" "$GODOT_BIN" --headless --path "$STAGE" --import
IMPORT_RC=$?
echo "import_rc=$IMPORT_RC" >>"$SUMMARY"
if [ "$IMPORT_RC" -ne 0 ]; then
	fatal 1 "headless import exited $IMPORT_RC or timed out; see $IMPORT_LOG"
fi
if ! engine_log_clean "$IMPORT_LOG"; then
	fatal 1 "headless import reported engine errors; see $IMPORT_LOG"
fi

status=0
probe_allowed=1

VALIDATOR_LOG="$LOGS/riviera-lab-validator.log"
SUMMARY_JSON="$STAGE/riviera_lab_summary.json"
: >"$VALIDATOR_LOG"
echo "[riviera-lab] running Riviera laboratory"
run_godot "$RUN_DIR/validator.pid" "$VALIDATOR_LOG" \
	"$GODOT_BIN" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/riviera_lab/validate_riviera_lab.gd \
	-- --summary-out="$SUMMARY_JSON"
VALIDATOR_RC=$?
echo "validator_rc=$VALIDATOR_RC" >>"$SUMMARY"
if [ "$VALIDATOR_RC" -ne 0 ]; then
	echo "run_validation: validator exited $VALIDATOR_RC" >&2
	status=1
	probe_allowed=0
fi
if ! engine_log_clean "$VALIDATOR_LOG"; then
	echo "run_validation: validator log reported engine errors" >&2
	status=1
	probe_allowed=0
fi
VALIDATOR_SUMMARY=$(grep '^RIVIERA_LAB_SUMMARY ' "$VALIDATOR_LOG" | tail -n 1)
if [ -z "$VALIDATOR_SUMMARY" ]; then
	echo "run_validation: validator produced no RIVIERA_LAB_SUMMARY" >&2
	status=1
	probe_allowed=0
fi
SUMMARY_JSON_TEXT=${VALIDATOR_SUMMARY#RIVIERA_LAB_SUMMARY }
printf '%s' "$SUMMARY_JSON_TEXT" >"$RUN_DIR/validator_summary.json"
case "$SUMMARY_JSON_TEXT" in
*'"schema":"roadstorm.riviera_lab.summary.v1"'* | *'"schema": "roadstorm.riviera_lab.summary.v1"'*) ;;
*)
	echo "run_validation: validator summary has the wrong schema" >&2
	status=1
	probe_allowed=0
	;;
esac

CASE_LINES=$(grep '^RIVIERA_LAB_CASE ' "$VALIDATOR_LOG")
CASE_COUNT=$(printf '%s\n' "$CASE_LINES" | grep -c '^RIVIERA_LAB_CASE ' || true)
CASE_PASS_COUNT=$(printf '%s\n' "$CASE_LINES" | grep -c '"pass":true' || true)
SUMMARY_CASES=$(json_int_field "$SUMMARY_JSON_TEXT" "cases")
SUMMARY_CASES_PASSED=$(json_int_field "$SUMMARY_JSON_TEXT" "cases_passed")
echo "validator_cases=$SUMMARY_CASES" >>"$SUMMARY"
echo "validator_case_lines=$CASE_COUNT" >>"$SUMMARY"
echo "validator_case_lines_passing=$CASE_PASS_COUNT" >>"$SUMMARY"
echo "validator_cases_passed=$SUMMARY_CASES_PASSED" >>"$SUMMARY"

CHECKS_LINE=$(grep '^CHECKS_TOTAL=' "$VALIDATOR_LOG" | tail -n 1)
VALIDATOR_TOTAL=${CHECKS_LINE%% *}
VALIDATOR_TOTAL=${VALIDATOR_TOTAL#CHECKS_TOTAL=}
VALIDATOR_FAILED=${CHECKS_LINE##*CHECKS_FAILED=}
echo "validator_checks_total=$VALIDATOR_TOTAL" >>"$SUMMARY"
echo "validator_checks_failed=$VALIDATOR_FAILED" >>"$SUMMARY"

positive_integer "$SUMMARY_CASES" || {
	echo "run_validation: validator summary reported no positive case count" >&2
	status=1
	probe_allowed=0
}
if [ "$SUMMARY_CASES_PASSED" != "$SUMMARY_CASES" ]; then
	echo "run_validation: validator cases_passed ($SUMMARY_CASES_PASSED) != cases ($SUMMARY_CASES)" >&2
	status=1
	probe_allowed=0
fi
if [ "$CASE_COUNT" != "$SUMMARY_CASES" ] || [ "$CASE_PASS_COUNT" != "$CASE_COUNT" ]; then
	echo "run_validation: case lines ($CASE_COUNT, passing $CASE_PASS_COUNT) disagree with summary cases ($SUMMARY_CASES)" >&2
	status=1
	probe_allowed=0
fi
positive_integer "$VALIDATOR_TOTAL" || {
	echo "run_validation: validator produced no positive CHECKS_TOTAL" >&2
	status=1
	probe_allowed=0
}
if [ "$VALIDATOR_FAILED" != "0" ]; then
	echo "run_validation: validator reported CHECKS_FAILED=$VALIDATOR_FAILED" >&2
	status=1
	probe_allowed=0
fi
echo "[riviera-lab] validator rc=$VALIDATOR_RC cases=$SUMMARY_CASES/$SUMMARY_CASES_PASSED checks_total=$VALIDATOR_TOTAL checks_failed=$VALIDATOR_FAILED"
tail -n 40 "$VALIDATOR_LOG"

# Extended physical reference lap.  This stage is part of the Riviera
# laboratory: it builds the committed route, maps the committed
# balanced-starter recipe, and drives one full flying lap through the ordinary
# DriveLab motor/gearbox/MotorBodyAdapter path.  Its cohort/band/limiting lines
# are the runner's machine-readable gate; the full summary JSON is retained in
# the evidence and optionally copied to --reference-summary-out.
REFERENCE_LOG="$LOGS/riviera-reference-lap.log"
: >"$REFERENCE_LOG"
echo "[riviera-lab] running Riviera physical reference lap"
run_godot "$RUN_DIR/reference-lap.pid" "$REFERENCE_LOG" \
	"$GODOT_BIN" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/riviera_lab/validate_riviera_reference_lap.gd \
	-- --summary-out="$RUN_DIR/reference_lap_summary.json"
REFERENCE_RC=$?
echo "reference_lap_rc=$REFERENCE_RC" >>"$SUMMARY"
if [ "$REFERENCE_RC" -ne 0 ]; then
	echo "run_validation: reference lap exited $REFERENCE_RC" >&2
	status=1
fi
if ! engine_log_clean "$REFERENCE_LOG"; then
	echo "run_validation: reference lap log reported engine errors" >&2
	status=1
fi
REFERENCE_SUMMARY=$(grep '^RIVIERA_REFERENCE_LAP_SUMMARY ' "$REFERENCE_LOG" | tail -n 1)
if [ -z "$REFERENCE_SUMMARY" ]; then
	echo "run_validation: reference lap produced no RIVIERA_REFERENCE_LAP_SUMMARY" >&2
	status=1
fi
REFERENCE_JSON_TEXT=${REFERENCE_SUMMARY#RIVIERA_REFERENCE_LAP_SUMMARY }
printf '%s\n' "$REFERENCE_JSON_TEXT" >>"$SUMMARY"
case "$REFERENCE_JSON_TEXT" in
*'"schema":"roadstorm.riviera_reference_lap.summary.v1"'* | *'"schema": "roadstorm.riviera_reference_lap.summary.v1"'*) ;;
*)
	echo "run_validation: reference lap summary has the wrong schema" >&2
	status=1
	;;
esac
REFERENCE_COHORT=$(grep '^RIVIERA_REFERENCE_LAP_COHORT ' "$REFERENCE_LOG" | tail -n 1)
REFERENCE_CASES=$(printf '%s\n' "$REFERENCE_COHORT" | sed -n 's/.*cases=\([0-9][0-9]*\).*/\1/p' | head -n 1)
REFERENCE_CASES_PASSED=$(printf '%s\n' "$REFERENCE_COHORT" | sed -n 's/.*cases_passed=\([0-9][0-9]*\).*/\1/p' | head -n 1)
REFERENCE_CHECKS=$(printf '%s\n' "$REFERENCE_COHORT" | sed -n 's/.*checks=\([0-9][0-9]*\).*/\1/p' | head -n 1)
REFERENCE_CHECKS_FAILED=$(printf '%s\n' "$REFERENCE_COHORT" | sed -n 's/.*checks_failed=\([0-9][0-9]*\).*/\1/p' | head -n 1)
REFERENCE_BAND=$(grep '^RIVIERA_REFERENCE_LAP_BAND ' "$REFERENCE_LOG" | tail -n 1)
REFERENCE_LIMITING=$(grep '^RIVIERA_REFERENCE_LAP_LIMITING ' "$REFERENCE_LOG" | tail -n 1)
echo "reference_lap_cases=$REFERENCE_CASES" >>"$SUMMARY"
echo "reference_lap_cases_passed=$REFERENCE_CASES_PASSED" >>"$SUMMARY"
echo "reference_lap_checks=$REFERENCE_CHECKS" >>"$SUMMARY"
echo "reference_lap_checks_failed=$REFERENCE_CHECKS_FAILED" >>"$SUMMARY"
echo "reference_lap_band=$REFERENCE_BAND" >>"$SUMMARY"
echo "reference_lap_limiting=$REFERENCE_LIMITING" >>"$SUMMARY"
positive_integer "$REFERENCE_CASES" || {
	echo "run_validation: reference lap reported no positive case count" >&2
	status=1
}
if [ "$REFERENCE_CASES_PASSED" != "$REFERENCE_CASES" ]; then
	echo "run_validation: reference lap cases_passed ($REFERENCE_CASES_PASSED) != cases ($REFERENCE_CASES)" >&2
	status=1
fi
if [ "$REFERENCE_CHECKS_FAILED" != "0" ]; then
	echo "run_validation: reference lap reported CHECKS_FAILED=$REFERENCE_CHECKS_FAILED" >&2
	status=1
fi
if [ -n "$REFERENCE_SUMMARY_OUT" ]; then
	if [ -r "$RUN_DIR/reference_lap_summary.json" ]; then
		tail -c 8388608 "$RUN_DIR/reference_lap_summary.json" >"$REFERENCE_SUMMARY_OUT" || status=1
		echo "[riviera-lab] reference lap summary written to $REFERENCE_SUMMARY_OUT"
	else
		echo "run_validation: reference lap wrote no structured summary" >&2
		status=1
	fi
fi
echo "[riviera-lab] reference lap rc=$REFERENCE_RC cases=$REFERENCE_CASES/$REFERENCE_CASES_PASSED checks=$REFERENCE_CHECKS checks_failed=$REFERENCE_CHECKS_FAILED"
tail -n 8 "$REFERENCE_LOG"

if [ "$probe_allowed" -eq 1 ]; then
	PROBE_LOG="$LOGS/riviera-lab-failure-probe.log"
	: >"$PROBE_LOG"
	echo "[riviera-lab] running deliberate failure probe (rc 3 expected)"
	run_godot "$RUN_DIR/failure-probe.pid" "$PROBE_LOG" \
		"$GODOT_BIN" --headless --fixed-fps 60 --path "$STAGE" \
		--script res://tools/riviera_lab/failure_probe.gd
	PROBE_RC=$?
	echo "failure_probe_rc=$PROBE_RC" >>"$SUMMARY"
	if [ "$PROBE_RC" -ne 3 ]; then
		echo "run_validation: failure probe exited $PROBE_RC, expected the distinctive rc 3" >&2
		status=1
	fi
	if ! engine_log_clean "$PROBE_LOG"; then
		echo "run_validation: failure probe log reported engine errors" >&2
		status=1
	fi
	PROBE_RESULT=$(grep '^RIVIERA_FAILURE_PROBE ' "$PROBE_LOG" | tail -n 1)
	case "$PROBE_RESULT" in
	*'"pass":false'* | *'"pass": false'*) ;;
	*)
		echo "run_validation: failure probe did not report pass=false" >&2
		status=1
		;;
	esac
	PROBE_CHECKS_LINE=$(grep '^CHECKS_TOTAL=' "$PROBE_LOG" | tail -n 1)
	echo "failure_probe_checks_line=$PROBE_CHECKS_LINE" >>"$SUMMARY"
	case "$PROBE_CHECKS_LINE" in
	*CHECKS_FAILED=[1-9]*) ;;
	*)
		echo "run_validation: failure probe did not report a failing check" >&2
		status=1
		;;
	esac
	echo "[riviera-lab] failure probe rc=$PROBE_RC"
	tail -n 20 "$PROBE_LOG"
else
	echo "[riviera-lab] skipping deliberate failure probe: validator did not pass" >&2
fi

if [ -n "$LOG_FILE" ]; then
	tail -c 2097152 "$VALIDATOR_LOG" >"$LOG_FILE" || status=1
	echo "[riviera-lab] validator log copied to $LOG_FILE (bounded to 2 MiB)"
fi

if [ -n "$SUMMARY_OUT" ]; then
	if [ -r "$SUMMARY_JSON" ]; then
		tail -c 4194304 "$SUMMARY_JSON" >"$SUMMARY_OUT" || status=1
		echo "[riviera-lab] structured summary written to $SUMMARY_OUT"
	else
		echo "run_validation: validator wrote no structured summary" >&2
		status=1
	fi
fi

if [ "$STRAY_CHILD" -eq 1 ]; then
	echo "run_validation: an engine child had to be stopped at the timeout; failing" >&2
	status=1
fi

if [ "$KEEP_SCRATCH" -eq 1 ]; then
	cap_log "$IMPORT_LOG"
	cap_log "$VALIDATOR_LOG"
	cap_log "$PROBE_LOG"
	echo "[riviera-lab] frozen stage and logs kept in $RUN_DIR"
fi

echo "runner_status=$status" >>"$SUMMARY"
if [ -n "$EVIDENCE_OUT" ]; then
	cp "$SUMMARY" "$EVIDENCE_OUT" || status=1
	echo "[riviera-lab] runner evidence written to $EVIDENCE_OUT"
fi

# Remove and verify the scratch directory before declaring PASS, unless the
# caller explicitly kept it.
cleanup
if [ "$status" -eq 0 ] && [ "$CLEANUP_OK" -ne 1 ]; then
	echo "run_validation: scratch cleanup did not succeed; refusing PASS" >&2
	status=1
fi

if [ "$status" -eq 0 ]; then
	echo "[riviera-lab] PASS (frozen archive source: $SOURCE_BASE_SHA; cases=$SUMMARY_CASES checks=$VALIDATOR_TOTAL; reference_lap_cases=$REFERENCE_CASES reference_lap_checks=$REFERENCE_CHECKS)"
else
	echo "[riviera-lab] FAIL (frozen archive source: $SOURCE_BASE_SHA)" >&2
fi
exit "$status"
