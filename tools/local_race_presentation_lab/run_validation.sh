#!/bin/sh
# Bounded private headless validation for the J47 local presentation host.
# No GUI, renderer capture, GPU timing or shared .godot cache is used.
set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
PROJECT_DIR=$(CDPATH='' cd -- "$SCRIPT_DIR/../.." && pwd)
GODOT_BIN=${GODOT_BIN:-godot}
TIMEOUT=${ROADSTORM_TEST_TIMEOUT:-300}
LOCK_WAIT=900
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-}
LOG_FILE=""
KEEP_SCRATCH=0
STAGE=""
RUN_CACHE=""
ENGINE_PID=""
TAG="[local-presentation-lab]"

usage() {
	cat <<'EOF'
Usage: run_validation.sh [--project DIR] [--godot BIN] [--timeout SECONDS]
                          [--lock-wait SECONDS] [--lock FILE] [--log FILE]
                          [--keep-scratch]

Stages a private source copy, imports it with an isolated .godot cache, runs
the headless contract validator, then runs its injected-defect negative proof.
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
if [ "$TIMEOUT" -gt 900 ]; then
	TIMEOUT=900
fi

[ -f "$PROJECT_DIR/project.godot" ] || { echo "$TAG not a project root" >&2; exit 2; }
PROJECT_DIR=$(CDPATH='' cd -- "$PROJECT_DIR" 2>/dev/null && pwd -P) || exit 2
for required in src scenes content assets/fonts tools/local_race_presentation_lab src/presentation/local_race_presentation.gd; do
	[ -e "$PROJECT_DIR/$required" ] || { echo "$TAG missing $PROJECT_DIR/$required" >&2; exit 2; }
done
command -v timeout >/dev/null 2>&1 || { echo "$TAG timeout is required" >&2; exit 2; }
[ -x /usr/bin/lockf ] || { echo "$TAG /usr/bin/lockf is required" >&2; exit 2; }
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "$TAG Godot binary not found: $GODOT_BIN" >&2
	exit 2
fi
if [ -n "$LOG_FILE" ]; then
	mkdir -p "$(dirname -- "$LOG_FILE")" || exit 2
	: >"$LOG_FILE" || exit 2
fi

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
STAGE=$(mktemp -d "$SCRATCH_PARENT/local-presentation-stage.XXXXXX") || exit 2
RUN_CACHE=$(mktemp -d "$SCRATCH_PARENT/local-presentation-cache.XXXXXX") || exit 2
mkdir -p "$RUN_CACHE/home" "$RUN_CACHE/tmp" "$RUN_CACHE/cache" "$RUN_CACHE/config" "$RUN_CACHE/data" || exit 2
if [ -z "$LOCK_FILE" ]; then
	LOCK_FILE="$RUN_CACHE/godot-test.lock"
fi
mkdir -p "$(dirname -- "$LOCK_FILE")" || exit 2

cp "$PROJECT_DIR/project.godot" "$STAGE/" || exit 2
for dir in src scenes content; do
	cp -R "$PROJECT_DIR/$dir" "$STAGE/$dir" || exit 2
done
mkdir -p "$STAGE/assets" || exit 2
cp -R "$PROJECT_DIR/assets/fonts" "$STAGE/assets/fonts" || exit 2
mkdir -p "$STAGE/tools" || exit 2
cp -R "$PROJECT_DIR/tools/local_race_presentation_lab" "$STAGE/tools/local_race_presentation_lab" || exit 2
if [ -f "$PROJECT_DIR/tools/toolchain/pin/engine.txt" ]; then
	mkdir -p "$STAGE/tools/toolchain/pin" || exit 2
	cp "$PROJECT_DIR/tools/toolchain/pin/engine.txt" "$STAGE/tools/toolchain/pin/" || exit 2
fi
find "$STAGE" -type d \( -name .godot -o -name __pycache__ \) -prune -exec rm -rf {} + 2>/dev/null

ERROR_RE='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
OWN_WARNING_RE='WARNING.*(local_race_presentation|local_race_presentation_lab)'
PINNED_VERSION_STRING="4.7.2.stable.official.ed1daf0bf"
if [ -r "$STAGE/tools/toolchain/pin/engine.txt" ]; then
	recorded=$(sed -n 's/^version_string=//p' "$STAGE/tools/toolchain/pin/engine.txt" | head -n 1)
	[ -n "$recorded" ] && PINNED_VERSION_STRING=$recorded
fi

run_engine() {
	log=$1
	shift
	env HOME="$RUN_CACHE/home" TMPDIR="$RUN_CACHE/tmp" \
		XDG_CACHE_HOME="$RUN_CACHE/cache" XDG_CONFIG_HOME="$RUN_CACHE/config" \
		XDG_DATA_HOME="$RUN_CACHE/data" \
		/usr/bin/lockf -k -t "$LOCK_WAIT" "$LOCK_FILE" \
		timeout -k 5 "$TIMEOUT" "$GODOT_BIN" "$@" >>"$log" 2>&1 &
	ENGINE_PID=$!
	wait "$ENGINE_PID"
	status=$?
	ENGINE_PID=""
	return "$status"
}

log_is_clean() {
	label=$1
	log=$2
	clean=0
	if grep -nE "$ERROR_RE" "$log"; then
		echo "$TAG $label log reported engine errors" >&2
		clean=1
	fi
	if grep -nE "$OWN_WARNING_RE" "$log"; then
		echo "$TAG $label log reported a warning in owned code" >&2
		clean=1
	fi
	return "$clean"
}

VERSION_LOG="$RUN_CACHE/version.log"
: >"$VERSION_LOG"
if ! run_engine "$VERSION_LOG" --version; then
	echo "$TAG engine --version failed" >&2
	exit 2
fi
actual_version=$(tail -n 1 "$VERSION_LOG")
case "$actual_version" in
*"$PINNED_VERSION_STRING"*) ;;
*) echo "$TAG engine is not pinned $PINNED_VERSION_STRING (got: $actual_version)" >&2; exit 2 ;;
esac

IMPORT_LOG="$STAGE/import.log"
: >"$IMPORT_LOG"
status=0
run_engine "$IMPORT_LOG" --headless --path "$STAGE" --import || status=1
log_is_clean import "$IMPORT_LOG" || status=1

CHECK_LOG="$STAGE/check.log"
: >"$CHECK_LOG"
if [ "$status" -eq 0 ]; then
	run_engine "$CHECK_LOG" --headless --path "$STAGE" --script \
		res://tools/local_race_presentation_lab/validate_local_race_presentation.gd --check-only || status=1
	log_is_clean check "$CHECK_LOG" || status=1
fi

MAIN_LOG="$STAGE/headless.log"
MAIN_SUMMARY="$STAGE/headless-summary.json"
: >"$MAIN_LOG"
if [ "$status" -eq 0 ]; then
	run_engine "$MAIN_LOG" --headless --fixed-fps 60 --path "$STAGE" --script \
		res://tools/local_race_presentation_lab/validate_local_race_presentation.gd -- \
		--summary-out="$MAIN_SUMMARY" || status=1
	log_is_clean headless "$MAIN_LOG" || status=1
	grep '^MAIN_CHECKS_FAILED=0$' "$MAIN_LOG" >/dev/null || status=1
fi

NEGATIVE_LOG="$STAGE/negative.log"
NEGATIVE_SUMMARY="$STAGE/negative-summary.json"
: >"$NEGATIVE_LOG"
if [ "$status" -eq 0 ]; then
	run_engine "$NEGATIVE_LOG" --headless --fixed-fps 60 --path "$STAGE" --script \
		res://tools/local_race_presentation_lab/validate_local_race_presentation.gd -- \
		--expect-failure --summary-out="$NEGATIVE_SUMMARY" || status=1
	log_is_clean negative "$NEGATIVE_LOG" || status=1
	grep '^MAIN_CHECKS_FAILED=0$' "$NEGATIVE_LOG" >/dev/null || status=1
	grep -E '^INJECTED_CHECKS_FAILED=[1-9][0-9]*$' "$NEGATIVE_LOG" >/dev/null || status=1
fi

if [ -n "$LOG_FILE" ]; then
	{
		printf 'engine=%s\n' "$actual_version"
		printf 'project=%s\n' "$PROJECT_DIR"
		printf 'status=%s\n' "$status"
		for log in "$VERSION_LOG" "$IMPORT_LOG" "$CHECK_LOG" "$MAIN_LOG" "$NEGATIVE_LOG"; do
			printf '\n--- %s ---\n' "$(basename -- "$log")"
			[ ! -f "$log" ] || cat "$log"
		done
		[ ! -f "$MAIN_SUMMARY" ] || { printf '\n--- headless-summary.json ---\n'; cat "$MAIN_SUMMARY"; }
		[ ! -f "$NEGATIVE_SUMMARY" ] || { printf '\n--- negative-summary.json ---\n'; cat "$NEGATIVE_SUMMARY"; }
	} >>"$LOG_FILE"
fi
printf '%s status=%s stage=%s log=%s\n' "$TAG" "$status" "$STAGE" "$LOG_FILE"
exit "$status"
