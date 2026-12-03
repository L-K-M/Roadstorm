#!/bin/sh
# Isolated plain-source, private-cache, pinned-Jolt full-Riviera validator.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
STAGE_DIR=${ROADSTORM_STAGE_DIR:-$PROJECT/work/tmp}
TIMEOUT_S=1200
CAPTURE=""
while [ $# -gt 0 ]; do
	case "$1" in
	--capture) CAPTURE=$2; shift 2 ;;
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--lock) LOCK_FILE=$2; shift 2 ;;
	--stage-dir) STAGE_DIR=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	-h|--help) echo "Usage: run_validation.sh [--capture FILE] [--project DIR] [--godot BIN] [--lock FILE] [--stage-dir DIR] [--timeout SECONDS]"; exit 0 ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
case "$TIMEOUT_S" in ''|*[!0-9]*) echo "--timeout must be positive" >&2; exit 2;; esac
[ "$TIMEOUT_S" -gt 0 ] && [ "$TIMEOUT_S" -le 1800 ] || { echo "--timeout must be in 1..1800" >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo "not a project root" >&2; exit 2; }
mkdir -p "$STAGE_DIR"
stage=$(mktemp -d "$STAGE_DIR/jolt-full-stage.XXXXXX") || exit 2
cleanup() { rm -rf "$stage"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$stage/tmp" "$stage/cache" "$stage/data" "$stage/config" "$stage/tools"
for path in project.godot src scenes assets content tools/jolt_full_race_lab; do
	cp -R "$PROJECT/$path" "$stage/$path" || exit 2
done
find "$stage" -type d -name .godot -prune -exec rm -rf {} +
PINNED=$(awk -F= '/^version_string=/{print $2; exit}' "$PROJECT/tools/toolchain/pin/engine.txt")
run_godot() {
	log=$1; shift
	env TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/cache" \
	XDG_DATA_HOME="$stage/data" XDG_CONFIG_HOME="$stage/config" \
	timeout -k 5 "$TIMEOUT_S" /usr/bin/lockf -k -w -t 60 "$LOCK_FILE" \
	"$@" >>"$log" 2>&1
}
: >"$stage/version.log"
run_godot "$stage/version.log" "$GODOT_BIN" --version || exit 2
case "$(tail -n 1 "$stage/version.log")" in *"$PINNED"*) ;; *) echo "engine pin mismatch" >&2; exit 2;; esac
: >"$stage/import.log"
run_godot "$stage/import.log" "$GODOT_BIN" --headless --path "$stage" --import || { tail -n 40 "$stage/import.log"; exit 1; }
if grep -nE '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Parse Error' "$stage/import.log"; then exit 1; fi
: >"$stage/validator.log"
if [ -n "$CAPTURE" ]; then
	case "$CAPTURE" in /*) ;; *) mkdir -p "$(dirname -- "$CAPTURE")"; CAPTURE="$(CDPATH= cd -- "$(dirname -- "$CAPTURE")" && pwd)/$(basename -- "$CAPTURE")";; esac
	run_godot "$stage/validator.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/jolt_full_race_lab/validate_jolt_full_race_lab.gd -- "$CAPTURE"
else
	run_godot "$stage/validator.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/jolt_full_race_lab/validate_jolt_full_race_lab.gd
fi
rc=$?
if grep -nE '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Parse Error' "$stage/validator.log"; then rc=1; fi
grep '^JOLT_FULL_SUMMARY ' "$stage/validator.log" | tail -n 1 | grep -q '"pass":true' || rc=1
grep -q '^CHECKS_TOTAL=.*CHECKS_FAILED=0$' "$stage/validator.log" || rc=1
if [ -n "$CAPTURE" ] && [ -f "$CAPTURE" ]; then
	bytes=$(wc -c <"$CAPTURE" | tr -d ' ')
	[ "$bytes" -le 524288 ] || rc=1
fi
grep '^JOLT_FULL_SUMMARY ' "$stage/validator.log" | tail -n 1
grep '^JOLT_FULL_RESULT ' "$stage/validator.log"
grep '^JOLT_FULL_FAILURES ' "$stage/validator.log" | tail -n 1
grep '^CHECKS_TOTAL=' "$stage/validator.log" | tail -n 1
: >"$stage/probe.log"
run_godot "$stage/probe.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
--script res://tools/jolt_full_race_lab/failure_probe.gd
probe_rc=$?
if [ "$probe_rc" -ne 0 ] || ! grep '^JOLT_FULL_FAILURE_PROBE ' "$stage/probe.log" | grep -q '"pass":true'; then rc=1; fi
grep '^JOLT_FULL_FAILURE_PROBE ' "$stage/probe.log" | tail -n 1
if [ "$rc" -ne 0 ]; then
	tail -n 40 "$stage/validator.log"
	if [ "$rc" -ne 0 ] && [ "$probe_rc" -ne 0 ]; then tail -n 40 "$stage/probe.log"; fi
fi
if [ "$rc" -eq 0 ]; then echo "[jolt-full-race] PASS"; else echo "[jolt-full-race] FAIL" >&2; fi
exit "$rc"
