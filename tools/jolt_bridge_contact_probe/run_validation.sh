#!/bin/sh
# Optional private contact lab. No HOME override, network, training, or source edits.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
PROBE_DIR=${ROADSTORM_PROBE_DIR:-}
STAGE_ROOT=${ROADSTORM_STAGE_ROOT:-}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-120}
LOG_FILE=${ROADSTORM_LOG:-}
usage() { printf '%s\n' 'Usage: run_validation.sh [--project DIR] [--godot BIN] [--stage-root DIR] [--lock FILE] [--timeout SECONDS] [--log FILE]'; }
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
[ -n "$PROBE_DIR" ] || PROBE_DIR="$PROJECT/work/jolt_bridge_contact_probe"
[ -n "$STAGE_ROOT" ] || STAGE_ROOT="$PROBE_DIR/tmp"
[ -n "$LOCK_FILE" ] || LOCK_FILE="$PROBE_DIR/godot-test.lock"
case "$TIMEOUT_S" in ''|*[!0-9]*) usage >&2; exit 2 ;; esac
[ "$TIMEOUT_S" -gt 0 ] || exit 2
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
[ -x "$GODOT_BIN" ] || { echo "Godot not executable: $GODOT_BIN" >&2; exit 2; }
mkdir -p "$STAGE_ROOT" "$(dirname -- "$LOCK_FILE")"
stage=$(mktemp -d "$STAGE_ROOT/jolt-contact-probe.XXXXXX") || exit 2
active_pid=
cleanup() { rm -rf "$stage"; }
stop_on_signal() {
	trap - HUP INT TERM
	if [ -n "$active_pid" ]; then
		group=$(ps -o pgid= -p "$active_pid" 2>/dev/null | tr -d '[:space:]')
		if [ "$group" = "$active_pid" ]; then
			kill -TERM -- "-$active_pid" 2>/dev/null || :; sleep 1; kill -KILL -- "-$active_pid" 2>/dev/null || :
		else
			kill -TERM "$active_pid" 2>/dev/null || :
		fi
		wait "$active_pid" 2>/dev/null || :; active_pid=
	fi
	exit "$1"
}
trap cleanup EXIT
trap 'stop_on_signal 129' HUP
trap 'stop_on_signal 130' INT
trap 'stop_on_signal 143' TERM
mkdir -p "$stage/tmp" "$stage/cache" "$stage/data" "$stage/config" "$stage/state" "$stage/tools/learning_bridge_lab" "$stage/tools/cosmetic_terrain_lab"
for path in project.godot src scenes assets content tools/jolt_bridge_probe tools/jolt_bridge_contact_probe tools/learning_bridge_lab/learning_bridge_fixture.gd tools/cosmetic_terrain_lab/validate_organic_terrain.gd; do
	cp -R "$PROJECT/$path" "$stage/$path" || exit 2
done
find "$stage" -type d -name .godot -prune -exec rm -rf {} +
PINNED=4.7.2.stable.official.ed1daf0bf
run_godot() {
	log=$1; shift
	env TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/cache" XDG_DATA_HOME="$stage/data" XDG_CONFIG_HOME="$stage/config" XDG_STATE_HOME="$stage/state" \
	timeout -k 5 "$TIMEOUT_S" /usr/bin/lockf -k -w -t 60 "$LOCK_FILE" "$@" >>"$log" 2>&1 &
	active_pid=$!; result=0; wait "$active_pid" || result=$?; active_pid=
	return "$result"
}
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Parse Error|^Failed to load script'
: >"$stage/version.log"
run_godot "$stage/version.log" "$GODOT_BIN" --version || { cat "$stage/version.log" >&2; exit 2; }
[ "$(cat "$stage/version.log")" = "$PINNED" ] || { cat "$stage/version.log" >&2; exit 2; }
echo "[jolt-contact-probe] $(tail -n 1 "$stage/version.log")"
: >"$stage/import.log"
run_godot "$stage/import.log" "$GODOT_BIN" --headless --path "$stage" --import || { tail -n 40 "$stage/import.log" >&2; exit 1; }
if grep -nE "$error_re" "$stage/import.log"; then echo 'import errors' >&2; exit 1; fi
status=0
for mode in wall no-wall decision; do
	: >"$stage/$mode.log"
	script=validate_contact_probe.gd
	if [ "$mode" = decision ]; then script=validate_decision_probe.gd; fi
	run_godot "$stage/$mode.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
		--script "res://tools/jolt_bridge_contact_probe/$script" -- "--control=$mode"
	rc=$?
	if grep -nE "$error_re" "$stage/$mode.log"; then status=1; fi
	if [ "$mode" = decision ]; then
		[ "$rc" -eq 0 ] || status=1
		grep '^DECISION_IMPACT_SUMMARY ' "$stage/$mode.log" | grep -q '"pass":true' || status=1
	elif [ "$mode" = wall ]; then
		[ "$rc" -eq 0 ] || status=1
		grep '^JOLT_CONTACT_SUMMARY ' "$stage/$mode.log" | grep -q '"pass":true' || status=1
	else
		[ "$rc" -eq 0 ] || status=1
		grep '^JOLT_CONTACT_SUMMARY ' "$stage/$mode.log" | grep -q '"negative_control_passed":true' || status=1
		grep '^JOLT_CONTACT_SUMMARY ' "$stage/$mode.log" | grep -q '"pass":true' || status=1
		if ! grep '^JOLT_CONTACT_FAIL ' "$stage/$mode.log" | grep -Fxq 'JOLT_CONTACT_FAIL decision contains a committed attributable wall event'; then status=1; fi
		if ! grep '^JOLT_CONTACT_FAIL ' "$stage/$mode.log" | grep -Fxq 'JOLT_CONTACT_FAIL decision boundary last_impact_report omits an earlier same-decision wall event'; then status=1; fi
	fi
	if [ "$mode" = decision ]; then
		grep '^DECISION_IMPACT_SUMMARY ' "$stage/$mode.log"
	else
		grep '^JOLT_CONTACT_SUMMARY ' "$stage/$mode.log"
	fi
done
if [ "$status" -ne 0 ]; then
	tail -n 80 "$stage/wall.log"
	tail -n 80 "$stage/no-wall.log"
	tail -n 80 "$stage/decision.log"
fi
if [ -n "$LOG_FILE" ]; then
	mkdir -p "$(dirname -- "$LOG_FILE")"
	cat "$stage/version.log" "$stage/import.log" "$stage/wall.log" "$stage/no-wall.log" "$stage/decision.log" >"$LOG_FILE" || status=1
	if [ "$status" -eq 0 ]; then
		printf '%s\n' '[jolt-contact-probe] PASS' >>"$LOG_FILE" || status=1
	fi
fi
if [ "$status" -eq 0 ]; then echo '[jolt-contact-probe] PASS'; else echo '[jolt-contact-probe] FAIL' >&2; fi
exit "$status"
