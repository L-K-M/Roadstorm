#!/bin/sh
# Isolated pinned-Godot RaceWorld audio validator.
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
TIMEOUT_S=180
OVERALL_TIMEOUT_S=300
LOG_FILE=""
CASE_ID=all
PRIVATE_DIR=""

while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--private-dir) PRIVATE_DIR=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	--overall-timeout) OVERALL_TIMEOUT_S=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	--case) CASE_ID=$2; shift 2 ;;
	-h|--help)
		echo "Usage: run_validation.sh [--project DIR] [--godot BIN] [--private-dir FRESH_DIR] [--timeout SECONDS] [--overall-timeout SECONDS] [--log FILE] [--case all|integration|intentional_failure]"
		exit 0 ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done

case "$TIMEOUT_S" in ''|*[!0-9]*) echo "--timeout must be positive" >&2; exit 2;; esac
case "$OVERALL_TIMEOUT_S" in ''|*[!0-9]*) echo "--overall-timeout must be positive" >&2; exit 2;; esac
[ "$TIMEOUT_S" -gt 0 ] && [ "$TIMEOUT_S" -le 180 ] || { echo "--timeout must be in 1..180" >&2; exit 2; }
[ "$OVERALL_TIMEOUT_S" -ge "$TIMEOUT_S" ] && [ "$OVERALL_TIMEOUT_S" -le 600 ] || { echo "--overall-timeout must cover --timeout and be at most 600" >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo "not a project root" >&2; exit 2; }

mkdir -p "$PROJECT/work/tmp" "$PROJECT/work/agents/coordinator"
if [ -n "$PRIVATE_DIR" ]; then
	case "$PRIVATE_DIR" in /*) ;; *) PRIVATE_DIR="$PROJECT/$PRIVATE_DIR";; esac
	mkdir "$PRIVATE_DIR" || { echo "--private-dir must be fresh: $PRIVATE_DIR" >&2; exit 2; }
	STAGE=$PRIVATE_DIR
else
	STAGE=$(mktemp -d "$PROJECT/work/tmp/race-world-audio-stage.XXXXXX")
fi
cleanup() {
	if [ -z "$PRIVATE_DIR" ]; then
		find "$STAGE" -depth -delete 2>/dev/null || true
	fi
}
trap cleanup EXIT HUP INT TERM

if command -v rsync >/dev/null 2>&1; then
	rsync -a --exclude=.git --exclude=.godot --exclude=work --exclude=tools/ci/out \
		--exclude=__pycache__ --exclude='*.pyc' "$PROJECT"/ "$STAGE"/
else
	( cd "$PROJECT" && tar --exclude=./.git --exclude=./.godot --exclude=./work \
		--exclude=./tools/ci/out --exclude=__pycache__ --exclude='*.pyc' -cf - . ) \
		| ( cd "$STAGE" && tar -xf - )
fi
mkdir -p "$STAGE/tmp" "$STAGE/cache" "$STAGE/config" "$STAGE/data"

run_engine() {
	log=$1
	shift
	env TMPDIR="$STAGE/tmp" XDG_CACHE_HOME="$STAGE/cache" \
	XDG_CONFIG_HOME="$STAGE/config" XDG_DATA_HOME="$STAGE/data" \
	timeout -k 5 "$TIMEOUT_S" /usr/bin/lockf -k -w -t 600 "$LOCK_FILE" \
	"$@" >>"$log" 2>&1
}

PINNED=$(awk -F= '/^version_string=/{print $2; exit}' "$PROJECT/tools/toolchain/pin/engine.txt")
: >"$STAGE/version.log"
run_engine "$STAGE/version.log" "$GODOT_BIN" --version
grep -F "$PINNED" "$STAGE/version.log" >/dev/null || { echo "engine pin mismatch" >&2; exit 2; }

: >"$STAGE/import.log"
run_engine "$STAGE/import.log" "$GODOT_BIN" --headless --path "$STAGE" --import
if grep -nE '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Parse Error|^Failed to load script' "$STAGE/import.log"; then
	exit 1
fi

status=0
if [ "$CASE_ID" = all ] || [ "$CASE_ID" = integration ]; then
	: >"$STAGE/validator.log"
	run_engine "$STAGE/validator.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$STAGE" \
		--script res://tools/race_world_audio_lab/validate_race_world_audio.gd -- --case=integration || status=1
	cat "$STAGE/validator.log"
	unexpected=$(grep -nE '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Parse Error|^Failed to load script' "$STAGE/validator.log" \
		| grep -vF 'ERROR: RaceWorld setup failed: audio setup failed: profile volumes must be finite numbers in [0, 1]' || true)
	if [ -n "$unexpected" ]; then
		printf '%s\n' "$unexpected"
		status=1
	fi
	grep -q '^CHECKS_TOTAL=.*CHECKS_FAILED=0$' "$STAGE/validator.log" || status=1
fi
if [ "$CASE_ID" = all ] || [ "$CASE_ID" = intentional_failure ]; then
	: >"$STAGE/proof.log"
	if run_engine "$STAGE/proof.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$STAGE" \
		--script res://tools/race_world_audio_lab/validate_race_world_audio.gd -- --case=intentional_failure; then
		status=1
	fi
	cat "$STAGE/proof.log"
	grep '^INTENTIONAL_FAILURE_PROOF ' "$STAGE/proof.log" | grep -q '"pass":false' || status=1
fi
if [ -n "$LOG_FILE" ]; then
	mkdir -p "$(dirname -- "$LOG_FILE")"
	cat "$STAGE/validator.log" "$STAGE/proof.log" >"$LOG_FILE" 2>/dev/null || true
fi
if [ "$status" -eq 0 ]; then
	echo "[race-world-audio] PASS"
else
	echo "[race-world-audio] FAIL" >&2
fi
exit "$status"
