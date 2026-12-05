#!/bin/sh
# Opt-in isolated Jolt bridge proof. Never changes HOME or CODEX_HOME.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
PROBE_DIR=${ROADSTORM_PROBE_DIR:-}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
STAGE_ROOT=${ROADSTORM_STAGE_ROOT:-}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-}
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-600}
LOG_FILE=${ROADSTORM_LOG:-}
usage() {
	printf '%s\n' 'Usage: run_validation.sh [--project DIR] [--godot BIN] [--stage-root DIR] [--lock FILE] [--timeout SECONDS] [--log FILE]'
}
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--stage-root) STAGE_ROOT=$2; shift 2 ;;
	--lock) LOCK_FILE=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	-h|--help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done
[ -n "$PROBE_DIR" ] || PROBE_DIR="$PROJECT/work/jolt_bridge_probe"
[ -n "$STAGE_ROOT" ] || STAGE_ROOT="$PROBE_DIR/tmp"
[ -n "$LOCK_FILE" ] || LOCK_FILE="$PROBE_DIR/godot-test.lock"
case "$TIMEOUT_S" in ''|*[!0-9]*) usage >&2; exit 2 ;; esac
[ "$TIMEOUT_S" -gt 0 ] || { usage >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
[ -x "$GODOT_BIN" ] || { echo "Godot not executable: $GODOT_BIN" >&2; exit 2; }
mkdir -p "$STAGE_ROOT" "$(dirname -- "$LOCK_FILE")"
stage=$(mktemp -d "$STAGE_ROOT/jolt-bridge-probe.XXXXXX") || exit 2
active_pid=
cleanup() { rm -rf "$stage"; }
stop_on_signal() {
	trap - HUP INT TERM
	if [ -n "$active_pid" ]; then
		# GNU timeout normally owns a separate process group. Signal the
		# whole group, then force any unresponsive descendants to exit.
		group=$(ps -o pgid= -p "$active_pid" 2>/dev/null | tr -d '[:space:]')
		if [ "$group" = "$active_pid" ]; then
			kill -TERM -- "-$active_pid" 2>/dev/null || :
			sleep 1
			kill -KILL -- "-$active_pid" 2>/dev/null || :
		else
			kill -TERM "$active_pid" 2>/dev/null || :
		fi
		wait "$active_pid" 2>/dev/null || :
		active_pid=
	fi
	exit "$1"
}
trap cleanup EXIT
trap 'stop_on_signal 129' HUP
trap 'stop_on_signal 130' INT
trap 'stop_on_signal 143' TERM
mkdir -p "$stage/tmp" "$stage/cache" "$stage/data" "$stage/config" "$stage/tools" "$stage/tools/learning_bridge_lab"
for path in project.godot src scenes assets content tools/jolt_bridge_probe tools/learning_bridge_lab/learning_bridge_fixture.gd; do
	cp -R "$PROJECT/$path" "$stage/$path" || exit 2
done
find "$stage" -type d -name .godot -prune -exec rm -rf {} +
PINNED=4.7.2.stable.official.ed1daf0bf
run_godot() {
	log=$1; shift
	env TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/cache" \
	XDG_DATA_HOME="$stage/data" XDG_CONFIG_HOME="$stage/config" \
	timeout -k 5 "$TIMEOUT_S" /usr/bin/lockf -k -w -t 60 "$LOCK_FILE" \
	"$@" >>"$log" 2>&1 &
	active_pid=$!
	result=0
	wait "$active_pid" || result=$?
	active_pid=
	return "$result"
}
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Parse Error|^Failed to load script'
: >"$stage/version.log"
run_godot "$stage/version.log" "$GODOT_BIN" --version || { cat "$stage/version.log" >&2; exit 2; }
[ "$(cat "$stage/version.log")" = "$PINNED" ] || { cat "$stage/version.log" >&2; exit 2; }
echo "[jolt-bridge-probe] $(tail -n 1 "$stage/version.log")"
: >"$stage/import.log"
run_godot "$stage/import.log" "$GODOT_BIN" --headless --path "$stage" --import || { tail -n 40 "$stage/import.log" >&2; exit 1; }
if grep -nE "$error_re" "$stage/import.log"; then echo 'import errors' >&2; exit 1; fi
status=0
: >"$stage/validator.log"
run_godot "$stage/validator.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/jolt_bridge_probe/validate_jolt_bridge_probe.gd
rc=$?
[ "$rc" -eq 0 ] || status=1
if grep -nE "$error_re" "$stage/validator.log"; then status=1; fi
grep '^JOLT_BRIDGE_SUMMARY ' "$stage/validator.log" | grep -q '"pass":true' || status=1
grep '^JOLT_BRIDGE_SUMMARY ' "$stage/validator.log"
: >"$stage/attached-reset.log"
run_godot "$stage/attached-reset.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/jolt_bridge_probe/reset_attached_check.gd
rc=$?
[ "$rc" -eq 0 ] || status=1
if grep -nE "$error_re" "$stage/attached-reset.log"; then status=1; fi
grep '^ATTACHED_RESET_SUMMARY ' "$stage/attached-reset.log" | grep -q '"pass":true' || status=1
grep '^ATTACHED_RESET_SUMMARY ' "$stage/attached-reset.log"
for mode in decision-extra-tick idle-extra-tick; do
	: >"$stage/$mode.log"
	run_godot "$stage/$mode.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
		--script res://tools/jolt_bridge_probe/validate_jolt_bridge_probe.gd -- "--control=$mode"
	probe_rc=$?
	if [ "$probe_rc" -ne 1 ]; then
		echo "negative control $mode did not fail the validator (rc=$probe_rc, expected 1)" >&2
		status=1
	fi
	if grep -nE "$error_re" "$stage/$mode.log"; then status=1; fi
	case "$mode" in
	decision-extra-tick) assertion='observed logical clock delta is exactly 12' ;;
	idle-extra-tick) assertion='post-decision idle physics frames do not advance logical state' ;;
	esac
	if ! grep '^JOLT_BRIDGE_SUMMARY ' "$stage/$mode.log" | grep -q '"pass":false'; then
		echo "negative control $mode did not emit a failing summary" >&2
		status=1
	fi
	if ! grep '^JOLT_BRIDGE_SUMMARY ' "$stage/$mode.log" | grep -Fq "$assertion"; then
		echo "negative control $mode did not fail intended assertion: $assertion" >&2
		status=1
	fi
	grep '^JOLT_BRIDGE_SUMMARY ' "$stage/$mode.log"
done
if [ "$status" -ne 0 ]; then
	tail -n 60 "$stage/validator.log"
	tail -n 60 "$stage/attached-reset.log"
	for mode in decision-extra-tick idle-extra-tick; do
		if ! grep '^JOLT_BRIDGE_SUMMARY ' "$stage/$mode.log" | grep -q '"pass":false'; then
			tail -n 30 "$stage/$mode.log"
		fi
	done
fi
if [ -n "$LOG_FILE" ]; then
	mkdir -p "$(dirname -- "$LOG_FILE")"
	cat "$stage/version.log" "$stage/import.log" "$stage/validator.log" "$stage/attached-reset.log" \
		"$stage/decision-extra-tick.log" "$stage/idle-extra-tick.log" >"$LOG_FILE" || status=1
fi
if [ "$status" -eq 0 ]; then echo '[jolt-bridge-probe] PASS'; else echo '[jolt-bridge-probe] FAIL' >&2; fi
exit "$status"
