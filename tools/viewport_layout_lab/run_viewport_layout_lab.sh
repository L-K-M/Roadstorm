#!/bin/sh
# Roadstorm Racer! - bounded isolated runner for the viewport-layout lab.
#
# Ownership: tools/viewport_layout_lab/**.
#
# Stages a private copy of the project (project.godot, src/, scenes/, this
# tool and the engine pin), imports it headless, then runs:
#   * the viewport-layout validation pass case (exit 0 expected);
#   * the deliberate failure proof (`--expect-failure`, nonzero exit and a
#     recorded CHECKS_FAILED greater than zero).
#
# Every invocation has a single watchdog for lock acquisition and engine
# execution, capped at 120 s. It uses a private HOME/TMPDIR/XDG cache under the
# ignored work/agents directory, and is checked for engine error lines even when
# its exit status is zero. The live checkout's .godot cache is never written.
#
# Usage:
#   tools/viewport_layout_lab/run_viewport_layout_lab.sh [--project DIR]
#       [--godot BIN] [--timeout SECONDS] [--lock FILE] [--log FILE]
#       [--keep-scratch]
#
# The engine defaults to $GODOT_BIN, then `godot` on PATH. The lock defaults to
# <project>/work/agents/coordinator/godot-test.lock when that coordinator
# directory exists (the live repository), and otherwise to a private lock
# inside this run's own scratch directory, so a plain source archive never
# locks or writes outside itself. ROADSTORM_GODOT_LOCK sets the same path from
# the environment.
#
# Exit codes: 0 = every case behaved as expected, 1 = a case failed,
# 2 = unsafe inputs or an unusable engine.
# 143 = cancelled by HUP/INT/TERM after the owned engine children were reaped.
#
# This runner owns the Godot lock for its own engine calls. Do not wrap it in an
# outer `lockf` on the same path: lockf -k would block until this run finished.

set -u

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
GODOT_BIN=${GODOT_BIN:-godot}
TIMEOUT=${ROADSTORM_TEST_TIMEOUT:-120}
MAX_TIMEOUT=120
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-}
LOCKF_BIN=${LOCKF_BIN:-/usr/bin/lockf}
LOG_FILE=""
KEEP_SCRATCH=0
STAGE=""
RUN_CACHE=""
ENGINE_PID=""

usage() {
	cat <<'EOF'
Usage: run_viewport_layout_lab.sh [--project DIR] [--godot BIN]
                               [--timeout SECONDS] [--lock FILE] [--log FILE]
                               [--keep-scratch]

Stages a private copy, imports it, and runs the headless viewport-layout lab
pass case plus the --expect-failure proof. Every Godot call is serialized on a
shared lock (default <project>/work/agents/coordinator/godot-test.lock) and
bounded by a timeout capped at 120 seconds.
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
		PROJECT_DIR=$2; shift 2 ;;
	--project=*)
		PROJECT_DIR=${1#*=}; shift ;;
	--godot)
		[ $# -ge 2 ] || die_usage "--godot needs a value"
		GODOT_BIN=$2; shift 2 ;;
	--godot=*)
		GODOT_BIN=${1#*=}; shift ;;
	--timeout)
		[ $# -ge 2 ] || die_usage "--timeout needs a value"
		TIMEOUT=$2; shift 2 ;;
	--timeout=*)
		TIMEOUT=${1#*=}; shift ;;
	--lock)
		[ $# -ge 2 ] || die_usage "--lock needs a value"
		LOCK_FILE=$2; shift 2 ;;
	--lock=*)
		LOCK_FILE=${1#*=}; shift ;;
	--log)
		[ $# -ge 2 ] || die_usage "--log needs a value"
		LOG_FILE=$2; shift 2 ;;
	--log=*)
		LOG_FILE=${1#*=}; shift ;;
	--keep-scratch)
		KEEP_SCRATCH=1; shift ;;
	-h | --help)
		usage; exit 0 ;;
	*)
		die_usage "unknown option: $1" ;;
	esac
done

case "$TIMEOUT" in
'' | *[!0-9]*) die_usage "--timeout must be a positive integer" ;;
esac
[ "$TIMEOUT" -gt 0 ] || die_usage "--timeout must be a positive integer"
# The lab is bounded work; a larger request is clamped, never honoured.
if [ "$TIMEOUT" -gt "$MAX_TIMEOUT" ]; then
	echo "[viewport-layout-lab] --timeout $TIMEOUT exceeds the $MAX_TIMEOUT s bound; using $MAX_TIMEOUT" >&2
	TIMEOUT=$MAX_TIMEOUT
fi

[ -f "$PROJECT_DIR/project.godot" ] || {
	echo "[viewport-layout-lab] not a project root: $PROJECT_DIR" >&2
	exit 2
}
# Godot treats relative private cache paths as project resources.
PROJECT_DIR=$(CDPATH= cd -- "$PROJECT_DIR" 2>/dev/null && pwd -P) || {
	echo "[viewport-layout-lab] cannot resolve project root" >&2
	exit 2
}
for required in src scenes tools/viewport_layout_lab; do
	[ -e "$PROJECT_DIR/$required" ] || {
		echo "[viewport-layout-lab] missing staged path: $PROJECT_DIR/$required" >&2
		exit 2
	}
done
[ -x "$LOCKF_BIN" ] || {
	echo "[viewport-layout-lab] lockf not usable: $LOCKF_BIN" >&2
	exit 2
}
command -v timeout >/dev/null 2>&1 || {
	echo "[viewport-layout-lab] timeout is required for bounded engine calls and cancellation" >&2
	exit 2
}
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "[viewport-layout-lab] Godot binary not found: $GODOT_BIN" >&2
	exit 2
fi

PINNED_VERSION_STRING="4.7.2.stable.official.ed1daf0bf"
if [ -r "$PROJECT_DIR/tools/toolchain/pin/engine.txt" ]; then
	recorded=$(sed -n 's/^version_string=//p' "$PROJECT_DIR/tools/toolchain/pin/engine.txt" | head -n 1)
	[ -n "$recorded" ] && PINNED_VERSION_STRING="$recorded"
fi

ERROR_RE='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'

cleanup() {
	[ "$KEEP_SCRATCH" -eq 1 ] && [ -n "$STAGE" ] && [ -d "$STAGE" ] && {
		echo "[viewport-layout-lab] scratch kept at $STAGE"
		return
	}
	[ -n "$RUN_CACHE" ] && rm -rf "$RUN_CACHE"
	[ -n "$STAGE" ] && rm -rf "$STAGE"
}

cancel() {
	trap - HUP INT TERM
	if [ -n "$ENGINE_PID" ]; then
		# Descendants may be reparented while stopping, but retain this group.
		if ! kill -TERM -- "-$ENGINE_PID" 2>/dev/null; then
			_parent=$(ps -o ppid= -p "$ENGINE_PID" 2>/dev/null | tr -d ' ')
			[ "$_parent" = "$$" ] && kill -TERM "$ENGINE_PID" 2>/dev/null
		fi
		sleep 1
		kill -KILL -- "-$ENGINE_PID" 2>/dev/null || true
		wait "$ENGINE_PID" 2>/dev/null
	fi
	[ -n "$LOG_FILE" ] && echo "[viewport-layout-lab] cancelled after reaping engine children" >>"$LOG_FILE" 2>/dev/null
	echo "[viewport-layout-lab] cancelled after reaping engine children" >&2
	exit 143
}
trap cleanup EXIT
trap cancel HUP INT TERM

SCRATCH_PARENT="$PROJECT_DIR/work/agents"
mkdir -p "$SCRATCH_PARENT" || exit 2
STAGE=$(mktemp -d "$SCRATCH_PARENT/viewport-layout-stage.XXXXXX" 2>/dev/null) || {
	echo "[viewport-layout-lab] cannot create staging directory" >&2
	exit 2
}
RUN_CACHE=$(mktemp -d "$SCRATCH_PARENT/viewport-layout-cache.XXXXXX" 2>/dev/null) || {
	echo "[viewport-layout-lab] cannot create private cache directory" >&2
	exit 2
}

# The shared Godot test lock serializes this run's engine calls against every
# other agent's engine call on this machine. A plain source archive has no
# coordinator directory, so it takes a private lock inside its own scratch
# rather than writing to a shared path.
if [ -z "$LOCK_FILE" ]; then
	if [ -d "$PROJECT_DIR/work/agents/coordinator" ]; then
		LOCK_FILE="$PROJECT_DIR/work/agents/coordinator/godot-test.lock"
	else
		LOCK_FILE="$RUN_CACHE/godot-test.lock"
	fi
fi
echo "[viewport-layout-lab] engine lock $LOCK_FILE"

echo "[viewport-layout-lab] staging isolated project copy in $STAGE"
cp "$PROJECT_DIR/project.godot" "$STAGE/" || exit 2
cp -R "$PROJECT_DIR/src" "$STAGE/src" || exit 2
cp -R "$PROJECT_DIR/scenes" "$STAGE/scenes" || exit 2
mkdir -p "$STAGE/tools" || exit 2
cp -R "$PROJECT_DIR/tools/viewport_layout_lab" "$STAGE/tools/viewport_layout_lab" || exit 2
if [ -f "$PROJECT_DIR/tools/toolchain/pin/engine.txt" ]; then
	mkdir -p "$STAGE/tools/toolchain/pin" || exit 2
	cp "$PROJECT_DIR/tools/toolchain/pin/engine.txt" "$STAGE/tools/toolchain/pin/" || exit 2
fi
find "$STAGE" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null

run_engine() {
	# run_engine <log-file> <args...>
	_log=$1
	shift
	env \
		PATH="$PATH" \
		HOME="$RUN_CACHE/home" \
		TMPDIR="$RUN_CACHE/tmp" \
		XDG_CACHE_HOME="$RUN_CACHE/cache" \
		XDG_CONFIG_HOME="$RUN_CACHE/config" \
		XDG_DATA_HOME="$RUN_CACHE/data" \
		timeout -k 5 "$TIMEOUT" sh -c '
			"$1" 9 || exit "$?"
			shift
			exec "$@"
		' sh "$LOCKF_BIN" "$GODOT_BIN" "$@" 9>>"$LOCK_FILE" >>"$_log" 2>&1 &
	ENGINE_PID=$!
	wait "$ENGINE_PID" 2>/dev/null
	_status=$?
	ENGINE_PID=""
	return "$_status"
}

mkdir -p "$RUN_CACHE/home" "$RUN_CACHE/tmp" "$RUN_CACHE/cache" \
	"$RUN_CACHE/config" "$RUN_CACHE/data"

VERSION_LOG="$RUN_CACHE/version.log"
: >"$VERSION_LOG"
run_engine "$VERSION_LOG" --version
version_status=$?
actual_version=$(tail -n 1 "$VERSION_LOG")
if [ "$version_status" -ne 0 ] || [ -z "$actual_version" ]; then
	echo "[viewport-layout-lab] engine --version failed or timed out" >&2
	tail -n 20 "$VERSION_LOG" >&2
	exit 2
fi
case "$actual_version" in
*"$PINNED_VERSION_STRING"*) ;;
*)
	echo "[viewport-layout-lab] engine is not the pinned $PINNED_VERSION_STRING (got: $actual_version)" >&2
	exit 2
;;
esac
echo "[viewport-layout-lab] engine $actual_version"

IMPORT_LOG="$RUN_CACHE/import.log"
: >"$IMPORT_LOG"
echo "[viewport-layout-lab] importing staged project"
run_engine "$IMPORT_LOG" --headless --path "$STAGE" --import
import_status=$?
if [ "$import_status" -ne 0 ]; then
	echo "[viewport-layout-lab] headless import failed (status $import_status)" >&2
	tail -n 40 "$IMPORT_LOG" >&2
	exit 1
fi
if grep -nE "$ERROR_RE" "$IMPORT_LOG"; then
	echo "[viewport-layout-lab] import log reported engine errors" >&2
	exit 1
fi

status=0
PASS_LOG="$RUN_CACHE/pass.log"
FAIL_LOG="$RUN_CACHE/failure.log"

echo "[viewport-layout-lab] running viewport-layout validation (pass case)"
: >"$PASS_LOG"
run_engine "$PASS_LOG" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/viewport_layout_lab/validate_viewport_layout.gd
pass_status=$?
cat "$PASS_LOG"
if grep -nE "$ERROR_RE" "$PASS_LOG"; then
	echo "[viewport-layout-lab] pass log reported engine errors" >&2
	status=1
fi
if [ "$pass_status" -ne 0 ]; then
	echo "[viewport-layout-lab] pass case exited $pass_status" >&2
	status=1
fi
if ! grep -q '^VIEWPORT_LAYOUT_RESULT ' "$PASS_LOG"; then
	echo "[viewport-layout-lab] pass case produced no VIEWPORT_LAYOUT_RESULT" >&2
	status=1
fi
pass_failed=$(sed -n 's/.*CHECKS_FAILED=//p' "$PASS_LOG" | tail -n 1)
if [ "$pass_failed" != "0" ]; then
	echo "[viewport-layout-lab] pass case CHECKS_FAILED=$pass_failed" >&2
	status=1
fi

echo "[viewport-layout-lab] running deliberate failure proof (--expect-failure)"
: >"$FAIL_LOG"
run_engine "$FAIL_LOG" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/viewport_layout_lab/validate_viewport_layout.gd -- --expect-failure
failure_status=$?
cat "$FAIL_LOG"
if [ "$failure_status" -eq 0 ]; then
	echo "[viewport-layout-lab] --expect-failure exited 0; failing checks are not detectable" >&2
	status=1
fi
failure_failed=$(sed -n 's/.*CHECKS_FAILED=//p' "$FAIL_LOG" | tail -n 1)
case "$failure_failed" in
'' | 0 | *[!0-9]*)
	echo "[viewport-layout-lab] --expect-failure CHECKS_FAILED is not greater than zero" >&2
	status=1
	;;
esac
if grep -nE "$ERROR_RE" "$FAIL_LOG"; then
	echo "[viewport-layout-lab] failure-proof log reported unexpected engine errors" >&2
	status=1
fi

if [ -n "$LOG_FILE" ]; then
	cat "$PASS_LOG" "$FAIL_LOG" >"$LOG_FILE" 2>/dev/null || status=1
	echo "[viewport-layout-lab] combined log copied to $LOG_FILE"
fi

if [ "$status" -eq 0 ]; then
	echo "[viewport-layout-lab] PASS (isolated project: $STAGE)"
else
	echo "[viewport-layout-lab] FAIL" >&2
fi
exit "$status"
