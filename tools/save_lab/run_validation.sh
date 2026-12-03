#!/bin/sh
# Pinned-Godot headless lab for the bounded profile save store.
# Stages only a private project/cache copy under the ignored job directory.
# Exit: 0 all checks plus deliberate failure proof pass; 1 check failure;
# 2 unsafe input, missing engine or version mismatch.

set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
JOB_DIR="$PROJECT/work/agents/aa2a0af8-4925-4be1-8339-4cb5739e260b"
GODOT=${ROADSTORM_GODOT:-"$PROJECT/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"}
# Private lock: this lab never contends with or waits for another job's engine.
LOCK=${ROADSTORM_GODOT_LOCK:-"$JOB_DIR/save-lab-godot.lock"}
TIMEOUT=${ROADSTORM_TEST_TIMEOUT:-120}
KEEP=${KEEP_SCRATCH:-0}
LOG=""

usage() {
	echo "Usage: tools/save_lab/run_validation.sh [--project DIR] [--godot BIN] [--timeout SECONDS] [--lock FILE] [--log FILE]"
}
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT=$2; shift 2 ;;
	--timeout) TIMEOUT=$2; shift 2 ;;
	--lock) LOCK=$2; shift 2 ;;
	--log) LOG=$2; shift 2 ;;
	-h|--help) usage; exit 0 ;;
	*) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
	esac
done
case "$TIMEOUT" in ''|*[!0-9]*) echo "timeout must be a positive integer" >&2; exit 2 ;; esac
[ "$TIMEOUT" -gt 0 ] || exit 2
[ -f "$PROJECT/project.godot" ] || { echo "not a project: $PROJECT" >&2; exit 2; }
for path in src/save/profile_store.gd tools/save_lab scenes assets; do
	[ -e "$PROJECT/$path" ] || { echo "missing staged path: $path" >&2; exit 2; }
done
[ -x "$GODOT" ] || { echo "Godot not executable: $GODOT" >&2; exit 2; }
[ -d "$(dirname "$LOCK")" ] || { echo "lock directory missing" >&2; exit 2; }
PINNED=4.7.2.stable.official.ed1daf0bf
if [ -r "$PROJECT/tools/toolchain/pin/engine.txt" ]; then
	pinned_file=$(sed -n 's/^version_string=//p' "$PROJECT/tools/toolchain/pin/engine.txt" | head -n 1)
	[ -n "$pinned_file" ] && PINNED=$pinned_file
fi
mkdir -p "$JOB_DIR" || exit 2
STAGE=$(mktemp -d "$JOB_DIR/save-lab-run.XXXXXX") || exit 2
STAGE=$(CDPATH= cd -- "$STAGE" && pwd -P)
PID_FILE="$STAGE/godot.pid"
stop_child() {
	pid=$(cat "$PID_FILE" 2>/dev/null || true)
	if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
		kill -TERM "$pid" 2>/dev/null || true
		sleep 1
		kill -KILL "$pid" 2>/dev/null || true
	fi
}
cleanup() {
	stop_child
	if [ "$KEEP" = 1 ]; then
		echo "[save-lab] scratch retained: $STAGE"
	else
		rm -rf "$STAGE"
	fi
}
trap cleanup EXIT HUP INT TERM
run_godot() {
	out=$1
	shift
	: >"$PID_FILE"
	lockf -k -w -t 600 "$LOCK" sh -c 'echo $$ > "$1"; shift; exec "$@"' _ "$PID_FILE" "$@" >>"$out" 2>&1 &
	wrapper=$!
	(
		sleep "$TIMEOUT"
		stop_child
		kill -TERM "$wrapper" 2>/dev/null || true
		sleep 1
		kill -KILL "$wrapper" 2>/dev/null || true
	) >/dev/null 2>&1 &
	watch=$!
	wait "$wrapper" 2>/dev/null
	rc=$?
	kill "$watch" 2>/dev/null || true
	wait "$watch" 2>/dev/null || true
	stop_child
	return "$rc"
}
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
cp "$PROJECT/project.godot" "$STAGE/" || exit 2
mkdir -p "$STAGE/tools" "$STAGE/cache" "$STAGE/config" "$STAGE/data" "$STAGE/home" "$STAGE/content" || exit 2
for path in src scenes assets content/progression; do cp -R "$PROJECT/$path" "$STAGE/$path" || exit 2; done
cp -R "$PROJECT/tools/save_lab" "$STAGE/tools/save_lab" || exit 2
export HOME="$STAGE/home" XDG_CACHE_HOME="$STAGE/cache" XDG_CONFIG_HOME="$STAGE/config" XDG_DATA_HOME="$STAGE/data"
echo "[save-lab] isolated stage: $STAGE"
: >"$STAGE/version.log"
run_godot "$STAGE/version.log" "$GODOT" --version || { tail -n 20 "$STAGE/version.log" >&2; exit 2; }
actual=$(tail -n 1 "$STAGE/version.log")
case "$actual" in *"$PINNED"*) ;; *) echo "engine is not pinned $PINNED: $actual" >&2; exit 2 ;; esac
echo "[save-lab] engine $actual"
: >"$STAGE/import.log"
run_godot "$STAGE/import.log" "$GODOT" --headless --path "$STAGE" --import || { tail -n 40 "$STAGE/import.log" >&2; exit 1; }
if grep -nE "$error_re" "$STAGE/import.log"; then exit 1; fi
status=0
: >"$STAGE/validator.log"
run_godot "$STAGE/validator.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/save_lab/validate_profile_save.gd
rc=$?
grep -E '^PROFILE_SAVE_(CASE|SUMMARY) ' "$STAGE/validator.log" || true
if [ "$rc" -ne 0 ] || grep -nE "$error_re" "$STAGE/validator.log"; then status=1; fi
if ! grep -q '^PROFILE_SAVE_SUMMARY .*"pass":true' "$STAGE/validator.log"; then status=1; fi
if [ "$status" -eq 0 ]; then
	: >"$STAGE/proof.log"
	run_godot "$STAGE/proof.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/save_lab/validate_profile_save.gd -- --intentional-failure
	proof_rc=$?
	if [ "$proof_rc" -eq 0 ] || ! grep -q '^PROFILE_SAVE_SUMMARY .*"pass":false' "$STAGE/proof.log"; then
		echo "[save-lab] deliberate failure proof failed" >&2
		status=1
	fi
	echo "[save-lab] deliberate failure rc=$proof_rc (nonzero expected)"
else
	echo "[save-lab] skipped proof after validator failure" >&2
fi
if [ -n "$LOG" ]; then
	cp "$STAGE/validator.log" "$LOG" || status=1
fi
if [ "$status" -eq 0 ]; then echo "[save-lab] PASS"; else echo "[save-lab] FAIL" >&2; fi
exit "$status"
