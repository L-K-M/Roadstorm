#!/bin/sh
# Roadstorm Racer! - M1.7 handling-comparison laboratory runner.
#
# Usage:
#   run_validation.sh [--project DIR] [--godot BIN] [--lock FILE]
#       [--timeout SECONDS] [--outer-timeout SECONDS] [--log FILE]
#       [--summary-out FILE] [--sha SHA] [--runs N] [--provisional-profile]
#       [--keep-scratch]
#
# Stages a private copy of the project and a private Godot cache/config/data
# directory into a fresh temporary directory (never the live checkout), imports
# it, then runs the handling-comparison validator and the deliberate failing
# probe under the pinned Godot 4.7.2 build. Every engine invocation is
# serialized on the coordinator godot-test lock, wrapped in an outer timeout,
# and reports the exact PID of the one Godot child it started so a stranded
# parse-error child can be stopped without touching any other process.
#
# Exit codes: 0 = every phase passed; 1 = a phase failed; 2 = unsafe input or
# an unusable engine.

set -u

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
DEFAULT_GODOT="$PROJECT/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"
GODOT_BIN=${ROADSTORM_GODOT:-$DEFAULT_GODOT}
DEFAULT_LOCK="$PROJECT/work/agents/coordinator/godot-test.lock"
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$DEFAULT_LOCK}
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-120}
OUTER_TIMEOUT_S=${ROADSTORM_OUTER_TIMEOUT:-600}
LOG_FILE=""
SUMMARY_OUT=""
SHA_ARG=""
RUNS_ARG=""
PROVISIONAL_PROFILE=0
KEEP_SCRATCH=0
CLEANUP_DONE=0

usage() {
	cat <<'EOF'
Usage: run_validation.sh [--project DIR] [--godot BIN] [--lock FILE]
       [--timeout SECONDS] [--outer-timeout SECONDS] [--log FILE]
       [--summary-out FILE] [--sha SHA] [--runs N] [--provisional-profile]
       [--keep-scratch]

Stages a private project/cache/tmp copy, imports it, then runs the M1.7
handling-comparison validator and deliberate failure probe under pinned Godot.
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
	--timeout)
		[ $# -ge 2 ] || die_usage "--timeout needs a value"
		TIMEOUT_S=$2; shift 2 ;;
	--timeout=*)
		TIMEOUT_S=${1#*=}; shift ;;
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
	--sha)
		[ $# -ge 2 ] || die_usage "--sha needs a value"
		SHA_ARG=$2; shift 2 ;;
	--sha=*)
		SHA_ARG=${1#*=}; shift ;;
	--runs)
		[ $# -ge 2 ] || die_usage "--runs needs a value"
		RUNS_ARG=$2; shift 2 ;;
	--runs=*)
		RUNS_ARG=${1#*=}; shift ;;
	--provisional-profile)
		PROVISIONAL_PROFILE=1; shift ;;
	--keep-scratch)
		KEEP_SCRATCH=1; shift ;;
	-h | --help)
		usage; exit 0 ;;
	*)
		die_usage "unknown option: $1" ;;
	esac
done

case "$TIMEOUT_S" in
'' | *[!0-9]*)
	die_usage "--timeout must be a positive integer" ;;
esac
[ "$TIMEOUT_S" -gt 0 ] || die_usage "--timeout must be a positive integer"
case "$OUTER_TIMEOUT_S" in
'' | *[!0-9]*)
	die_usage "--outer-timeout must be a positive integer" ;;
esac
[ "$OUTER_TIMEOUT_S" -gt 0 ] || die_usage "--outer-timeout must be a positive integer"
[ "$OUTER_TIMEOUT_S" -ge "$TIMEOUT_S" ] || {
	echo "run_validation: --outer-timeout must be >= --timeout" >&2
	exit 2
}

[ -f "$PROJECT/project.godot" ] || {
	echo "run_validation: not a project root: $PROJECT" >&2
	exit 2
}
for required in \
	src scenes assets \
	fixtures/handling/sweeper.json fixtures/handling/hairpin.json \
	content/cars/starter/comet.json content/cars/starter/sparrow.json \
	content/cars/starter/slidewinder.json \
	tools/calibration_path_lab/calibration_path_source.gd \
	tools/calibration_hairpin_path_lab/calibration_hairpin_path_source.gd \
	tools/handling_comparison; do
	[ -e "$PROJECT/$required" ] || {
		echo "run_validation: missing staged path: $PROJECT/$required" >&2
		exit 2
	}
done
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "run_validation: Godot binary not found: $GODOT_BIN" >&2
	exit 2
fi
[ -d "$(dirname -- "$LOCK_FILE")" ] || {
	echo "run_validation: lock directory missing: $(dirname -- "$LOCK_FILE")" >&2
	exit 2
}
touch "$LOCK_FILE" 2>/dev/null || {
	echo "run_validation: cannot create lock file: $LOCK_FILE" >&2
	exit 2
}

PINNED="4.7.2.stable.official.ed1daf0bf"
if [ -r "$PROJECT/tools/toolchain/pin/engine.txt" ]; then
	PINNED_FROM_FILE=$(sed -n 's/^version_string=//p' "$PROJECT/tools/toolchain/pin/engine.txt" | head -n 1)
	[ -n "$PINNED_FROM_FILE" ] && PINNED=$PINNED_FROM_FILE
fi

error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'

stop_exact_child() {
	_child=$(cat "$stage/godot.pid" 2>/dev/null || true)
	case "$_child" in
	'' | *[!0-9]*) return 0 ;;
	esac
	kill -0 "$_child" 2>/dev/null || return 0
	# Liveness alone is not ownership: a recycled PID can belong to another
	# agent's engine. Only signal a live process still running our Godot.
	_args=$(ps -p "$_child" -o args= 2>/dev/null || true)
	case "$_args" in
	*"$GODOT_BIN"*) ;;
	*) return 0 ;;
	esac
		kill -TERM "$_child" 2>/dev/null || true
		sleep 1
		kill -KILL "$_child" 2>/dev/null || true
		echo "[run-handling-comparison] stopped stranded exact Godot child $_child" >&2
}

stage_is_safe_scratch() {
	[ -n "${stage:-}" ] || return 1
	[ -d "$stage" ] || return 1
	[ ! -L "$stage" ] || return 1
	case "$stage" in
	*/handling-comparison-lab-stage.*) return 0 ;;
	esac
	return 1
}

make_scratch_writable() {
	stage_is_safe_scratch || return 1
	_chmod_output=$(find "$stage" \( -type d -o -type f \) -exec chmod u+rwX {} + 2>&1)
	_chmod_rc=$?
	if [ "$_chmod_rc" -ne 0 ]; then
		echo "run_validation: cannot make private scratch copy writable: $stage" >&2
		if [ -n "$_chmod_output" ]; then
			printf '%s\n' "$_chmod_output" | sed -n '1,20p' >&2
		fi
		return 1
	fi
	return 0
}

cleanup_scratch() {
	[ "$KEEP_SCRATCH" -eq 0 ] || return 0
	[ -n "${stage:-}" ] || return 0
	if [ ! -e "$stage" ] && [ ! -L "$stage" ]; then
		return 0
	fi
	if ! stage_is_safe_scratch; then
		echo "run_validation: refusing unsafe scratch cleanup path: $stage" >&2
		return 1
	fi
	make_scratch_writable
	_chmod_rc=$?
	_rm_output=$(rm -rf -- "$stage" 2>&1)
	_rm_rc=$?
	if [ "$_chmod_rc" -ne 0 ] || [ "$_rm_rc" -ne 0 ] || [ -e "$stage" ] || [ -L "$stage" ]; then
		echo "run_validation: scratch cleanup failed for $stage" >&2
		if [ -n "$_rm_output" ]; then
			printf '%s\n' "$_rm_output" | sed -n '1,20p' >&2
		fi
		return 1
	fi
	return 0
}

run_godot() {
	_out=$1
	shift
	: >"$stage/godot.pid"
	timeout -k 5 "$TIMEOUT_S" /usr/bin/lockf -k -w -t 600 "$LOCK_FILE" \
		sh -c 'echo $$ > "$1"; shift; exec "$@"' _ "$stage/godot.pid" "$@" >>"$_out" 2>&1 &
	_wrapper=$!
	(
		sleep "$OUTER_TIMEOUT_S" 2>/dev/null
		if kill -0 "$_wrapper" 2>/dev/null; then
			stop_exact_child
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
	stop_exact_child
	return "$_rc"
}

stage=$(mktemp -d "${TMPDIR:-/tmp}/handling-comparison-lab-stage.XXXXXX" 2>/dev/null) || {
	echo "run_validation: cannot create staging directory" >&2
	exit 2
}
stage=$(CDPATH= cd -- "$stage" 2>/dev/null && pwd) || {
	echo "run_validation: cannot resolve staging directory" >&2
	exit 2
}
cleanup() {
	stop_exact_child
	if [ "$CLEANUP_DONE" -eq 0 ]; then
		CLEANUP_DONE=1
		cleanup_scratch || true
	fi
}
trap cleanup EXIT HUP INT TERM

echo "[run-handling-comparison] staging isolated project/cache in $stage"
resolved_sha=""
if [ -d "$PROJECT/.git" ] && command -v git >/dev/null 2>&1; then
	archive_sha=${SHA_ARG:-HEAD}
	if ! git -C "$PROJECT" archive --format=tar "$archive_sha" >"$stage/source.tar" 2>"$stage/archive.err"; then
		echo "run_validation: git archive $archive_sha failed" >&2
		sed -n '1,20p' "$stage/archive.err" >&2
		rm -f "$stage/source.tar"
		exit 2
	fi
	resolved_sha=$(git -C "$PROJECT" rev-parse "$archive_sha" 2>/dev/null || echo "$archive_sha")
	tar -x -C "$stage" -f "$stage/source.tar" || {
		echo "run_validation: cannot extract source archive" >&2
		exit 2
	}
	rm -f "$stage/source.tar" "$stage/archive.err"
	echo "[run-handling-comparison] froze plain source archive $resolved_sha"
else
	# Plain-copy fallback for a project directory without Git metadata.
	cp "$PROJECT/project.godot" "$stage/" || exit 2
	for path in src scenes assets; do
		cp -R "$PROJECT/$path" "$stage/$path" || exit 2
	done
	mkdir -p "$stage/fixtures/handling" || exit 2
	cp "$PROJECT/fixtures/handling/sweeper.json" "$stage/fixtures/handling/sweeper.json" || exit 2
	cp "$PROJECT/fixtures/handling/hairpin.json" "$stage/fixtures/handling/hairpin.json" || exit 2
	mkdir -p "$stage/content/cars/starter" || exit 2
	cp "$PROJECT/content/cars/starter/comet.json" "$stage/content/cars/starter/comet.json" || exit 2
	cp "$PROJECT/content/cars/starter/sparrow.json" "$stage/content/cars/starter/sparrow.json" || exit 2
	cp "$PROJECT/content/cars/starter/slidewinder.json" "$stage/content/cars/starter/slidewinder.json" || exit 2
	mkdir -p "$stage/tools" || exit 2
	cp -R "$PROJECT/tools/calibration_path_lab" "$stage/tools/calibration_path_lab" || exit 2
	cp -R "$PROJECT/tools/calibration_hairpin_path_lab" "$stage/tools/calibration_hairpin_path_lab" || exit 2
fi
# The owned lab directory is overlaid from the inspected live tree; it is not
# part of the frozen archive because it is the worker's new path. Replace the
# archived copy instead of nesting another directory inside it.
mkdir -p "$stage/tools" || exit 2
rm -rf "$stage/tools/handling_comparison"
cp -R "$PROJECT/tools/handling_comparison" "$stage/tools/handling_comparison" || exit 2
find "$stage" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
if ! make_scratch_writable; then
	echo "run_validation: unsafe or unwritable private scratch copy" >&2
	exit 2
fi
mkdir -p "$stage/cache" "$stage/config" "$stage/data" "$stage/home" "$stage/tmp" || exit 2
export TMPDIR="$stage/tmp"
export HOME="$stage/home"
export XDG_CACHE_HOME="$stage/cache"
export XDG_CONFIG_HOME="$stage/config"
export XDG_DATA_HOME="$stage/data"

version_log="$stage/version.log"
: >"$version_log"
echo "[run-handling-comparison] checking engine version"
run_godot "$version_log" "$GODOT_BIN" --version || {
	echo "run_validation: engine --version failed or timed out" >&2
	tail -n 20 "$version_log" >&2
	exit 2
}
actual_version=$(tail -n 1 "$version_log")
case "$actual_version" in
*"$PINNED"*) ;;
*)
	echo "run_validation: engine is not the pinned $PINNED (got: $actual_version)" >&2
	exit 2
;;
esac
echo "[run-handling-comparison] engine $actual_version"

import_log="$stage/import.log"
: >"$import_log"
echo "[run-handling-comparison] importing staged project"
run_godot "$import_log" "$GODOT_BIN" --headless --path "$stage" --import || {
	echo "run_validation: headless import failed" >&2
	tail -n 40 "$import_log" >&2
	exit 1
}
if grep -nE "$error_re" "$import_log"; then
	echo "run_validation: import log reported engine errors" >&2
	exit 1
fi

status=0

validator_log="$stage/validator.log"
: >"$validator_log"
user_args=""
[ -n "$RUNS_ARG" ] && user_args="--runs=$RUNS_ARG"
[ "$PROVISIONAL_PROFILE" -eq 1 ] && user_args="$user_args --provisional-profile"
echo "[run-handling-comparison] running handling-comparison validator (user args: ${user_args:-none})"
if [ -n "$SUMMARY_OUT" ]; then
	run_godot "$validator_log" "$GODOT_BIN" --headless --fixed-fps 60 \
		--path "$stage" --script res://tools/handling_comparison/validate_handling_comparison.gd \
		-- --summary-out="$stage/summary.json" $user_args
else
	run_godot "$validator_log" "$GODOT_BIN" --headless --fixed-fps 60 \
		--path "$stage" --script res://tools/handling_comparison/validate_handling_comparison.gd \
		-- $user_args
fi
validator_rc=$?
probe_allowed=1
[ "$validator_rc" -eq 0 ] || {
	status=1
	probe_allowed=0
}
if grep -nE "$error_re" "$validator_log"; then
	echo "run_validation: validator log reported engine errors" >&2
	status=1
	probe_allowed=0
fi
validator_summary=$(grep '^HANDLING_COMPARISON_SUMMARY ' "$validator_log" | tail -n 1)
if [ -z "$validator_summary" ]; then
	echo "run_validation: validator produced no HANDLING_COMPARISON_SUMMARY" >&2
	status=1
	probe_allowed=0
fi
case "$validator_summary" in
*'"pass":true'*) ;;
*)
	echo "run_validation: validator did not report pass=true" >&2
	status=1
	probe_allowed=0
	;;
esac
validator_failed=$(sed -n 's/.*CHECKS_FAILED=//p' "$validator_log" | tail -n 1)
if [ "$validator_failed" != "0" ]; then
	echo "run_validation: validator reported CHECKS_FAILED=$validator_failed" >&2
	status=1
	probe_allowed=0
fi
validator_total=$(sed -n 's/.*CHECKS_TOTAL=//p' "$validator_log" | tail -n 1)
echo "[run-handling-comparison] validator rc=$validator_rc checks_total=${validator_total:-?} checks_failed=${validator_failed:-?}"
grep -v '^HANDLING_COMPARISON_SUMMARY ' "$validator_log" | tail -n 60

if [ "$probe_allowed" -eq 1 ]; then
	probe_log="$stage/failure_probe.log"
	: >"$probe_log"
	echo "[run-handling-comparison] running deliberate failure probe (nonzero exit expected)"
	run_godot "$probe_log" "$GODOT_BIN" --headless --fixed-fps 60 \
		--path "$stage" --script res://tools/handling_comparison/failure_probe.gd
	probe_rc=$?
	if [ "$probe_rc" -eq 0 ]; then
		echo "run_validation: failure probe exited 0; failing checks are not detectable" >&2
		status=1
	fi
	probe_result=$(grep '^HANDLING_COMPARISON_FAILURE_PROBE ' "$probe_log" | tail -n 1)
	case "$probe_result" in
	*'"pass":false'*) ;;
	*)
		echo "run_validation: failure probe did not report pass=false" >&2
		status=1
		;;
	esac
	echo "[run-handling-comparison] failure probe rc=$probe_rc"
	tail -n 20 "$probe_log"
else
	echo "[run-handling-comparison] skipping deliberate failure probe: validator did not pass" >&2
fi

if [ -n "$LOG_FILE" ]; then
	tail -c 2097152 "$validator_log" >"$LOG_FILE" || status=1
	echo "[run-handling-comparison] validator log copied to $LOG_FILE (bounded to 2 MiB)"
fi

if [ -n "$SUMMARY_OUT" ]; then
	if [ -r "$stage/summary.json" ]; then
		tail -c 4194304 "$stage/summary.json" >"$SUMMARY_OUT" || status=1
		echo "[run-handling-comparison] structured summary written to $SUMMARY_OUT"
	else
		echo "run_validation: validator wrote no structured summary" >&2
		status=1
	fi
fi

if [ "$KEEP_SCRATCH" -eq 1 ]; then
	echo "[run-handling-comparison] logs kept in $stage"
fi

if [ "$CLEANUP_DONE" -eq 0 ]; then
	CLEANUP_DONE=1
	stop_exact_child
	cleanup_scratch || status=1
fi

if [ "$status" -eq 0 ]; then
	echo "[run-handling-comparison] PASS (isolated project: $stage)"
else
	echo "[run-handling-comparison] FAIL (isolated project: $stage)" >&2
fi
exit "$status"
