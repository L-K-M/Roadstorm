#!/bin/sh
# Roadstorm Racer! - pinned-Godot headless game-flow laboratory.
#
# Stages only project.godot, src/presentation/game_flow.gd and this lab into a
# private scratch project under the owning agent's ignored work directory. It
# never imports the live .godot cache, mutates Git, or reads/writes saves.
# Exit: 0 validator and deliberate-failure proof pass; 1 validation failure;
# 2 unsafe inputs, missing engine, or engine version mismatch.

set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
JOB_ID=7846578c-754b-4a94-89eb-5f57f06ee06c
JOB_DIR="$PROJECT/work/agents/$JOB_ID/game-flow-lab"
GODOT=${ROADSTORM_GODOT:-"$PROJECT/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"}
LOCK=${ROADSTORM_GODOT_LOCK:-"$JOB_DIR/godot.lock"}
TIMEOUT=${ROADSTORM_TEST_TIMEOUT:-120}
KEEP=${KEEP_SCRATCH:-0}
LOG=""
STAGE=""

usage() {
	echo "Usage: tools/game_flow_lab/run_validation.sh [--project DIR] [--godot BIN]"
	echo "       [--timeout SECONDS] [--lock FILE] [--log FILE] [--keep-scratch]"
}

while [ $# -gt 0 ]; do
	case "$1" in
	--project) [ $# -ge 2 ] || { echo "--project needs a value" >&2; exit 2; }; PROJECT=$2; shift 2 ;;
	--godot) [ $# -ge 2 ] || { echo "--godot needs a value" >&2; exit 2; }; GODOT=$2; shift 2 ;;
	--timeout) [ $# -ge 2 ] || { echo "--timeout needs a value" >&2; exit 2; }; TIMEOUT=$2; shift 2 ;;
	--lock) [ $# -ge 2 ] || { echo "--lock needs a value" >&2; exit 2; }; LOCK=$2; shift 2 ;;
	--log) [ $# -ge 2 ] || { echo "--log needs a value" >&2; exit 2; }; LOG=$2; shift 2 ;;
	--keep-scratch) KEEP=1; shift ;;
	-h | --help) usage; exit 0 ;;
	*) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
	esac
done
case "$TIMEOUT" in '' | *[!0-9]*) echo "timeout must be a positive integer" >&2; exit 2 ;; esac
[ "$TIMEOUT" -gt 0 ] && [ "$TIMEOUT" -le 120 ] || {
	echo "timeout must be in 1..120 seconds" >&2; exit 2;
}
[ -f "$PROJECT/project.godot" ] || { echo "not a project: $PROJECT" >&2; exit 2; }
[ -f "$PROJECT/src/presentation/game_flow.gd" ] || { echo "missing game-flow component" >&2; exit 2; }
[ -f "$PROJECT/tools/game_flow_lab/game_flow_checks.gd" ] || { echo "missing game-flow checks" >&2; exit 2; }
[ -x "$GODOT" ] || { echo "Godot not executable: $GODOT" >&2; exit 2; }
command -v timeout >/dev/null 2>&1 || { echo "timeout is required" >&2; exit 2; }
command -v lockf >/dev/null 2>&1 || { echo "lockf is required" >&2; exit 2; }
PINNED=4.7.2.stable.official.ed1daf0bf
if [ -r "$PROJECT/tools/toolchain/pin/engine.txt" ]; then
	recorded=$(sed -n 's/^version_string=//p' "$PROJECT/tools/toolchain/pin/engine.txt" | head -n 1)
	[ -n "$recorded" ] && PINNED=$recorded
fi
mkdir -p "$JOB_DIR" || exit 2
mkdir -p "$(dirname "$LOCK")" || exit 2
STAGE=$(mktemp -d "$JOB_DIR/run.XXXXXX") || exit 2
cleanup() {
	if [ "$KEEP" = 1 ]; then
		echo "[game-flow-lab] scratch retained: $STAGE"
	else
		rm -rf "$STAGE"
	fi
}
trap cleanup EXIT
trap 'exit 143' HUP INT TERM
ERROR_RE='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
run_godot() {
	out=$1
	shift
	: >"$out"
	timeout -k 5 "$TIMEOUT" lockf -k -t "$TIMEOUT" "$LOCK" "$@" >>"$out" 2>&1
}
mkdir -p "$STAGE/src/presentation" "$STAGE/tools" "$STAGE/home" "$STAGE/cache" "$STAGE/config" "$STAGE/data" "$STAGE/tmp" || exit 2
cp "$PROJECT/src/presentation/game_flow.gd" "$STAGE/src/presentation/game_flow.gd" || exit 2
cp -R "$PROJECT/tools/game_flow_lab" "$STAGE/tools/game_flow_lab" || exit 2
# A descriptor with no main scene avoids importing unrelated project content.
printf '%s\n' 'config_version=5' '' '[application]' 'config/name="Roadstorm Game Flow Lab"' >"$STAGE/project.godot"
export HOME="$STAGE/home" TMPDIR="$STAGE/tmp" XDG_CACHE_HOME="$STAGE/cache" XDG_CONFIG_HOME="$STAGE/config" XDG_DATA_HOME="$STAGE/data"
echo "[game-flow-lab] isolated stage: $STAGE"
echo "[game-flow-lab] engine lock: $LOCK"
run_godot "$STAGE/version.log" "$GODOT" --version || { tail -n 20 "$STAGE/version.log" >&2; exit 2; }
actual=$(tail -n 1 "$STAGE/version.log")
case "$actual" in *"$PINNED"*) ;; *) echo "engine is not pinned $PINNED: $actual" >&2; exit 2 ;; esac
echo "[game-flow-lab] engine $actual"
run_godot "$STAGE/import.log" "$GODOT" --headless --path "$STAGE" --import || {
	tail -n 40 "$STAGE/import.log" >&2; exit 1;
}
if grep -nE "$ERROR_RE" "$STAGE/import.log"; then exit 1; fi
status=0
run_godot "$STAGE/validator.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/game_flow_lab/validate_game_flow_lab.gd
rc=$?
grep -E '^GAME_FLOW_(ENGINE|LAB_CASE|LAB_SUMMARY) |^CHECKS_TOTAL=' "$STAGE/validator.log" || true
if [ "$rc" -ne 0 ] || grep -nE "$ERROR_RE" "$STAGE/validator.log"; then status=1; fi
if ! grep -q '^GAME_FLOW_LAB_SUMMARY .*"pass":true' "$STAGE/validator.log"; then status=1; fi
if [ "$status" -eq 0 ]; then
	run_godot "$STAGE/failure.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/game_flow_lab/validate_game_flow_lab.gd -- --expect-failure
	proof_rc=$?
	grep -E '^GAME_FLOW_FAILURE_PROBE |^CHECKS_TOTAL=' "$STAGE/failure.log" || true
	if [ "$proof_rc" -eq 0 ] || ! grep -q '^GAME_FLOW_LAB_SUMMARY .*"pass":false' "$STAGE/failure.log"; then
		echo "[game-flow-lab] deliberate failure proof failed" >&2
		status=1
	fi
	echo "[game-flow-lab] deliberate failure rc=$proof_rc (nonzero expected)"
else
	echo "[game-flow-lab] skipped failure proof after validator failure" >&2
fi
if [ -n "$LOG" ]; then
	cp "$STAGE/validator.log" "$LOG" || status=1
	cp "$STAGE/failure.log" "$LOG.failure" 2>/dev/null || true
fi
if [ "$status" -eq 0 ]; then
	echo "[game-flow-lab] PASS"
else
	echo "[game-flow-lab] FAIL" >&2
fi
exit "$status"
