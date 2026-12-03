#!/bin/sh
# Roadstorm Racer! - bounded isolated runner for the race-minimap lab (J31).
#
# Ownership: tools/minimap_lab/**.
#
# Stages a private copy of the project (project.godot, src/, scenes/,
# content/, this tool and the engine pin), imports it headless, then runs:
#   * the headless validation pass case (exit 0, CHECKS_FAILED=0);
#   * the deliberate-failure probe (`--expect-failure`): it must exit nonzero
#     with MAIN_CHECKS_FAILED=0 and INJECTED_CHECKS_FAILED>0, and the injected
#     defect must be caught by the clipping and minimum-font rect checks;
#   * optionally (--render-dir DIR) the graphical render proof, which writes
#     four PNGs and minimap-proof.json into DIR. It needs a display.
#
# Every engine call waits at most --lock-wait seconds for the shared Godot
# lock and then runs under `timeout --timeout` seconds. Private HOME, TMPDIR
# and XDG directories live in the scratch copy, so the live checkout's .godot
# cache is never written. Logs are checked for engine error lines even when
# the exit status is zero, and for any WARNING that names a minimap file.
#
# Usage:
#   tools/minimap_lab/run_minimap_lab.sh [--project DIR] [--godot BIN]
#       [--timeout SECONDS] [--lock-wait SECONDS] [--lock FILE] [--log FILE]
#       [--render-dir DIR] [--keep-scratch]
#
# Exit codes: 0 = every case behaved as expected, 1 = a case failed,
# 2 = unsafe inputs or an unusable engine, 143 = cancelled.

set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
PROJECT_DIR=$(CDPATH='' cd -- "$SCRIPT_DIR/../.." && pwd)
GODOT_BIN=${GODOT_BIN:-godot}
TIMEOUT=${ROADSTORM_TEST_TIMEOUT:-300}
MAX_TIMEOUT=900
LOCK_WAIT=900
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-}
LOCKF_BIN=${LOCKF_BIN:-/usr/bin/lockf}
LOG_FILE=""
RENDER_DIR=""
KEEP_SCRATCH=0
STAGE=""
RUN_CACHE=""
ENGINE_PID=""
TAG="[minimap-lab]"

usage() {
	cat <<'EOF'
Usage: run_minimap_lab.sh [--project DIR] [--godot BIN] [--timeout SECONDS]
                          [--lock-wait SECONDS] [--lock FILE] [--log FILE]
                          [--render-dir DIR] [--keep-scratch]

Stages a private copy, imports it, and runs the headless race-minimap
validation plus the --expect-failure probe. --render-dir additionally runs the
graphical render proof (needs a display) and writes its PNGs and JSON report
into DIR, which must not already contain files.
EOF
}

die_usage() {
	echo "$1" >&2
	usage >&2
	exit 2
}

while [ $# -gt 0 ]; do
	case "$1" in
	--project) [ $# -ge 2 ] || die_usage "--project needs a value"; PROJECT_DIR=$2; shift 2 ;;
	--godot) [ $# -ge 2 ] || die_usage "--godot needs a value"; GODOT_BIN=$2; shift 2 ;;
	--timeout) [ $# -ge 2 ] || die_usage "--timeout needs a value"; TIMEOUT=$2; shift 2 ;;
	--lock-wait) [ $# -ge 2 ] || die_usage "--lock-wait needs a value"; LOCK_WAIT=$2; shift 2 ;;
	--lock) [ $# -ge 2 ] || die_usage "--lock needs a value"; LOCK_FILE=$2; shift 2 ;;
	--log) [ $# -ge 2 ] || die_usage "--log needs a value"; LOG_FILE=$2; shift 2 ;;
	--render-dir) [ $# -ge 2 ] || die_usage "--render-dir needs a value"; RENDER_DIR=$2; shift 2 ;;
	--keep-scratch) KEEP_SCRATCH=1; shift ;;
	-h | --help) usage; exit 0 ;;
	*) die_usage "unknown option: $1" ;;
	esac
done

for value in "$TIMEOUT" "$LOCK_WAIT"; do
	case "$value" in
	'' | *[!0-9]*) die_usage "--timeout and --lock-wait must be positive integers" ;;
	esac
	[ "$value" -gt 0 ] || die_usage "--timeout and --lock-wait must be positive integers"
done
if [ "$TIMEOUT" -gt "$MAX_TIMEOUT" ]; then
	echo "$TAG --timeout $TIMEOUT exceeds the $MAX_TIMEOUT s bound; using $MAX_TIMEOUT" >&2
	TIMEOUT=$MAX_TIMEOUT
fi

[ -f "$PROJECT_DIR/project.godot" ] || { echo "$TAG not a project root: $PROJECT_DIR" >&2; exit 2; }
PROJECT_DIR=$(CDPATH='' cd -- "$PROJECT_DIR" 2>/dev/null && pwd -P) || { echo "$TAG cannot resolve project root" >&2; exit 2; }
for required in src scenes content tools/minimap_lab src/presentation/race_minimap.gd scenes/ui/race_minimap.tscn; do
	[ -e "$PROJECT_DIR/$required" ] || { echo "$TAG missing staged path: $PROJECT_DIR/$required" >&2; exit 2; }
done
[ -x "$LOCKF_BIN" ] || { echo "$TAG lockf not usable: $LOCKF_BIN" >&2; exit 2; }
command -v timeout >/dev/null 2>&1 || { echo "$TAG timeout is required for bounded engine calls" >&2; exit 2; }
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "$TAG Godot binary not found: $GODOT_BIN" >&2
	exit 2
fi
if [ -n "$RENDER_DIR" ]; then
	if [ -e "$RENDER_DIR" ] && [ -n "$(ls -A "$RENDER_DIR" 2>/dev/null)" ]; then
		echo "$TAG --render-dir already contains files; refusing to mix proofs: $RENDER_DIR" >&2
		exit 2
	fi
	mkdir -p "$RENDER_DIR" || { echo "$TAG cannot create --render-dir $RENDER_DIR" >&2; exit 2; }
	RENDER_DIR=$(CDPATH='' cd -- "$RENDER_DIR" && pwd -P) || exit 2
fi

PINNED_VERSION_STRING="4.7.2.stable.official.ed1daf0bf"
if [ -r "$PROJECT_DIR/tools/toolchain/pin/engine.txt" ]; then
	recorded=$(sed -n 's/^version_string=//p' "$PROJECT_DIR/tools/toolchain/pin/engine.txt" | head -n 1)
	[ -n "$recorded" ] && PINNED_VERSION_STRING="$recorded"
fi

ERROR_RE='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
OWN_WARNING_RE='WARNING.*(race_minimap|minimap_lab)'

cleanup() {
	if [ "$KEEP_SCRATCH" -eq 1 ] && [ -n "$STAGE" ] && [ -d "$STAGE" ]; then
		echo "$TAG scratch kept at $STAGE (cache $RUN_CACHE)"
		return
	fi
	[ -n "$RUN_CACHE" ] && rm -rf "$RUN_CACHE"
	[ -n "$STAGE" ] && rm -rf "$STAGE"
}

cancel() {
	trap - HUP INT TERM
	if [ -n "$ENGINE_PID" ]; then
		kill -TERM "$ENGINE_PID" 2>/dev/null
		sleep 1
		kill -KILL "$ENGINE_PID" 2>/dev/null
		wait "$ENGINE_PID" 2>/dev/null
	fi
	echo "$TAG cancelled" >&2
	exit 143
}
trap cleanup EXIT
trap cancel HUP INT TERM

SCRATCH_PARENT="$PROJECT_DIR/work/agents"
mkdir -p "$SCRATCH_PARENT" || exit 2
STAGE=$(mktemp -d "$SCRATCH_PARENT/minimap-lab-stage.XXXXXX" 2>/dev/null) || { echo "$TAG cannot create staging directory" >&2; exit 2; }
RUN_CACHE=$(mktemp -d "$SCRATCH_PARENT/minimap-lab-cache.XXXXXX" 2>/dev/null) || { echo "$TAG cannot create private cache directory" >&2; exit 2; }
mkdir -p "$RUN_CACHE/home" "$RUN_CACHE/tmp" "$RUN_CACHE/cache" "$RUN_CACHE/config" "$RUN_CACHE/data" || exit 2

# The shared lock serializes engine calls against other agents on this host.
# A plain source archive has no coordinator directory and uses a private lock.
if [ -z "$LOCK_FILE" ]; then
	if [ -d "$PROJECT_DIR/work/agents/coordinator" ]; then
		LOCK_FILE="$PROJECT_DIR/work/agents/coordinator/godot-test.lock"
	else
		LOCK_FILE="$RUN_CACHE/godot-test.lock"
	fi
fi
echo "$TAG engine lock $LOCK_FILE (wait <= ${LOCK_WAIT}s, run <= ${TIMEOUT}s)"

echo "$TAG staging isolated project copy in $STAGE"
cp "$PROJECT_DIR/project.godot" "$STAGE/" || exit 2
for dir in src scenes content; do
	cp -R "$PROJECT_DIR/$dir" "$STAGE/$dir" || exit 2
done
mkdir -p "$STAGE/tools" || exit 2
cp -R "$PROJECT_DIR/tools/minimap_lab" "$STAGE/tools/minimap_lab" || exit 2
if [ -f "$PROJECT_DIR/tools/toolchain/pin/engine.txt" ]; then
	mkdir -p "$STAGE/tools/toolchain/pin" || exit 2
	cp "$PROJECT_DIR/tools/toolchain/pin/engine.txt" "$STAGE/tools/toolchain/pin/" || exit 2
fi
find "$STAGE" -type d \( -name .godot -o -name __pycache__ \) -prune -exec rm -rf {} + 2>/dev/null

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
		"$LOCKF_BIN" -k -t "$LOCK_WAIT" "$LOCK_FILE" \
		timeout -k 5 "$TIMEOUT" "$GODOT_BIN" "$@" >>"$_log" 2>&1 &
	ENGINE_PID=$!
	wait "$ENGINE_PID"
	_status=$?
	ENGINE_PID=""
	return "$_status"
}

log_is_clean() {
	# log_is_clean <label> <log-file>
	_clean=0
	if grep -nE "$ERROR_RE" "$2"; then
		echo "$TAG $1 log reported engine errors" >&2
		_clean=1
	fi
	if grep -nE "$OWN_WARNING_RE" "$2"; then
		echo "$TAG $1 log reported a warning in minimap code" >&2
		_clean=1
	fi
	return "$_clean"
}

VERSION_LOG="$RUN_CACHE/version.log"
: >"$VERSION_LOG"
run_engine "$VERSION_LOG" --version
version_status=$?
actual_version=$(tail -n 1 "$VERSION_LOG")
if [ "$version_status" -ne 0 ] || [ -z "$actual_version" ]; then
	echo "$TAG engine --version failed or timed out (status $version_status)" >&2
	tail -n 20 "$VERSION_LOG" >&2
	exit 2
fi
case "$actual_version" in
*"$PINNED_VERSION_STRING"*) ;;
*) echo "$TAG engine is not the pinned $PINNED_VERSION_STRING (got: $actual_version)" >&2; exit 2 ;;
esac
echo "$TAG engine $actual_version"

IMPORT_LOG="$RUN_CACHE/import.log"
: >"$IMPORT_LOG"
echo "$TAG importing staged project"
run_engine "$IMPORT_LOG" --headless --path "$STAGE" --import
import_status=$?
if [ "$import_status" -ne 0 ]; then
	echo "$TAG headless import failed (status $import_status)" >&2
	tail -n 40 "$IMPORT_LOG" >&2
	exit 1
fi
log_is_clean import "$IMPORT_LOG" || exit 1

status=0
PASS_LOG="$RUN_CACHE/pass.log"
FAIL_LOG="$RUN_CACHE/failure.log"
RENDER_LOG="$RUN_CACHE/render.log"

echo "$TAG running headless validation (pass case)"
: >"$PASS_LOG"
run_engine "$PASS_LOG" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/minimap_lab/validate_minimap_lab.gd
pass_status=$?
grep -v '^MINIMAP_RESULT ' "$PASS_LOG"
log_is_clean pass "$PASS_LOG" || status=1
if [ "$pass_status" -ne 0 ]; then
	echo "$TAG pass case exited $pass_status" >&2
	status=1
fi
grep -q '^MINIMAP_RESULT ' "$PASS_LOG" || { echo "$TAG pass case produced no MINIMAP_RESULT" >&2; status=1; }
pass_total=$(sed -n 's/^CHECKS_TOTAL=\([0-9]*\) .*/\1/p' "$PASS_LOG" | tail -n 1)
pass_failed=$(sed -n 's/^CHECKS_TOTAL=[0-9]* CHECKS_FAILED=\([0-9]*\)$/\1/p' "$PASS_LOG" | tail -n 1)
if [ -z "$pass_total" ] || [ "$pass_total" -eq 0 ] || [ "$pass_failed" != "0" ]; then
	echo "$TAG pass case CHECKS_TOTAL=${pass_total:-missing} CHECKS_FAILED=${pass_failed:-missing}" >&2
	status=1
fi

echo "$TAG running deliberate-failure probe (--expect-failure)"
: >"$FAIL_LOG"
run_engine "$FAIL_LOG" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/minimap_lab/validate_minimap_lab.gd -- --expect-failure
failure_status=$?
grep -v '^MINIMAP_RESULT ' "$FAIL_LOG"
log_is_clean failure-probe "$FAIL_LOG" || status=1
if [ "$failure_status" -eq 0 ]; then
	echo "$TAG --expect-failure exited 0; failing checks are not detectable" >&2
	status=1
fi
main_failed=$(sed -n 's/^MAIN_CHECKS_TOTAL=[0-9]* MAIN_CHECKS_FAILED=\([0-9]*\)$/\1/p' "$FAIL_LOG" | tail -n 1)
injected_failed=$(sed -n 's/^INJECTED_CHECKS_TOTAL=[0-9]* INJECTED_CHECKS_FAILED=\([0-9]*\)$/\1/p' "$FAIL_LOG" | tail -n 1)
if [ "$main_failed" != "0" ]; then
	echo "$TAG --expect-failure main checks failed (${main_failed:-missing}); the probe must fail only on the injected defect" >&2
	status=1
fi
case "$injected_failed" in
'' | 0 | *[!0-9]*) echo "$TAG --expect-failure INJECTED_CHECKS_FAILED is not greater than zero" >&2; status=1 ;;
esac
for detector in label_within_widget label_font_size_min; do
	if ! grep -q "^CHECK_FAIL injected\.$detector:" "$FAIL_LOG"; then
		echo "$TAG --expect-failure did not trip the $detector detector" >&2
		status=1
	fi
done

if [ -n "$RENDER_DIR" ]; then
	echo "$TAG running graphical render proof into $RENDER_DIR"
	: >"$RENDER_LOG"
	run_engine "$RENDER_LOG" --path "$STAGE" \
		--script res://tools/minimap_lab/render_minimap_proof.gd -- "--output-dir=$RENDER_DIR"
	render_status=$?
	cat "$RENDER_LOG"
	log_is_clean render "$RENDER_LOG" || status=1
	if [ "$render_status" -ne 0 ] || ! grep -q '^MINIMAP_PROOF PASS captures=4 ' "$RENDER_LOG"; then
		echo "$TAG render proof failed (status $render_status)" >&2
		status=1
	fi
	for case_name in panel-100 panel-150 spare-100 spare-150; do
		[ -s "$RENDER_DIR/minimap-$case_name.png" ] || { echo "$TAG missing PNG minimap-$case_name.png" >&2; status=1; }
	done
	[ -s "$RENDER_DIR/minimap-proof.json" ] || { echo "$TAG missing minimap-proof.json" >&2; status=1; }
fi

if [ -n "$LOG_FILE" ]; then
	cat "$VERSION_LOG" "$IMPORT_LOG" "$PASS_LOG" "$FAIL_LOG" >"$LOG_FILE" 2>/dev/null || status=1
	[ -n "$RENDER_DIR" ] && { cat "$RENDER_LOG" >>"$LOG_FILE" 2>/dev/null || status=1; }
	echo "$TAG combined log copied to $LOG_FILE"
fi

if [ "$status" -eq 0 ]; then
	echo "$TAG PASS (pass checks=$pass_total, probe exit=$failure_status injected_failed=$injected_failed)"
else
	echo "$TAG FAIL" >&2
fi
exit "$status"
