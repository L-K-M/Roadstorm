#!/bin/sh
# Frozen-source pinned-Godot headless race replay lab. No live cache or Git writes.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
STAGE_ROOT=${ROADSTORM_REPLAY_STAGE:-$PROJECT/work/tmp}
TIMEOUT=600
LOG_FILE=""
KEEP_SCRATCH=0
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--lock) LOCK_FILE=$2; shift 2 ;;
	--stage-root) STAGE_ROOT=$2; shift 2 ;;
	--timeout) TIMEOUT=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	--keep-scratch) KEEP_SCRATCH=1; shift ;;
	-h | --help)
		echo "Usage: run_validation.sh [--timeout SECONDS] [--project DIR] [--godot BIN] [--lock FILE] [--stage-root DIR] [--log FILE] [--keep-scratch]"
		exit 0 ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
case "$TIMEOUT" in '' | *[!0-9]*) echo "--timeout must be a positive integer" >&2; exit 2 ;; esac
[ "$TIMEOUT" -ge 1 ] 2>/dev/null || { echo "--timeout must be a positive integer" >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo "not a project root" >&2; exit 2; }
[ -d "$(dirname -- "$LOCK_FILE")" ] || { echo "missing lock directory" >&2; exit 2; }
REPO_ROOT=$(git -C "$PROJECT" rev-parse --show-toplevel) || exit 2
SHA=$(git -C "$REPO_ROOT" rev-parse HEAD) || exit 2
mkdir -p "$STAGE_ROOT" || exit 2
STAGE_ROOT=$(CDPATH= cd -- "$STAGE_ROOT" && pwd -P) || exit 2
stage=$(mktemp -d "$STAGE_ROOT/race-replay-lab.XXXXXX") || exit 2
cleanup() {
	if [ "$KEEP_SCRATCH" -eq 0 ]; then rm -rf "$stage"; fi
}
trap cleanup EXIT HUP INT TERM
mkdir -p "$stage/home" "$stage/tmp" "$stage/xdg-cache" "$stage/xdg-config" "$stage/xdg-data" || exit 2
ARCHIVE=$stage/source.tar
git -C "$REPO_ROOT" archive --format=tar "$SHA" >"$ARCHIVE" || exit 2
tar -xf "$ARCHIVE" -C "$stage" || exit 2
rm -f "$ARCHIVE"
[ -f "$stage/project.godot" ] || {
	echo "frozen source archive is empty or not a Roadstorm project: $SHA" >&2
	exit 2
}
mkdir -p "$stage/src/race" "$stage/tools" || exit 2
cp "$PROJECT/src/race/race_replay.gd" "$stage/src/race/" || exit 2
mkdir -p "$stage/src/simulation"
cp "$PROJECT/src/simulation/arcade_motor.gd" "$stage/src/simulation/" || exit 2
rm -rf "$stage/tools/race_replay_lab"
cp -R "$SCRIPT_DIR" "$stage/tools/" || exit 2
find "$stage" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
printf '%s\n' "$SHA" >"$stage/frozen_source_sha.txt"
run_godot() {
	out=$1; shift
	env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg-cache" \
	XDG_DATA_HOME="$stage/xdg-data" XDG_CONFIG_HOME="$stage/xdg-config" \
	timeout -k 5 "$TIMEOUT" /usr/bin/lockf -k -w -t "$TIMEOUT" "$LOCK_FILE" "$@" >>"$out" 2>&1
}
version_log=$stage/version.log
run_godot "$version_log" "$GODOT_BIN" --version || { tail -n 10 "$version_log"; exit 2; }
case "$(tail -n 1 "$version_log")" in
*4.7.2.stable.official.ed1daf0bf*) ;;
*) echo "engine is not pinned 4.7.2.stable.official.ed1daf0bf" >&2; exit 2 ;;
esac
import_log=$stage/import.log
run_godot "$import_log" "$GODOT_BIN" --headless --path "$stage" --import || { tail -n 40 "$import_log"; exit 1; }
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^FATAL' "$import_log"; then
	tail -n 40 "$import_log"; exit 1
fi
validator_log=$stage/validator.log
run_godot "$validator_log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/race_replay_lab/validate_race_replay_lab.gd
validator_rc=$?
status=0
[ "$validator_rc" -eq 0 ] || status=1
grep '^CHECKS_TOTAL=' "$validator_log" | tail -n 1
grep '^RACE_REPLAY_LAB_SUMMARY ' "$validator_log" | tail -n 1
grep -q '"pass":true' "$validator_log" || status=1
grep -q 'CHECKS_FAILED=0' "$validator_log" || status=1
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^FATAL' "$validator_log"; then
	tail -n 40 "$validator_log"; status=1
fi
probe_log=$stage/failure_probe.log
if [ "$status" -eq 0 ]; then
	run_godot "$probe_log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
		--script res://tools/race_replay_lab/failure_probe.gd
	probe_rc=$?
else
	probe_rc=1
fi
[ "$probe_rc" -eq 3 ] || status=1
grep -q '"pass":false' "$probe_log" || status=1
grep -q 'CHECKS_FAILED=1' "$probe_log" || status=1
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^FATAL' "$probe_log"; then
	tail -n 40 "$probe_log"; status=1
fi
echo "failure_probe_rc=$probe_rc (expected 3)"
if [ -n "$LOG_FILE" ]; then tail -c 2097152 "$validator_log" >"$LOG_FILE"; fi
if [ "$KEEP_SCRATCH" -eq 1 ]; then echo "scratch=$stage"; fi
echo "race_replay_lab_status=$status source_sha=$SHA timeout=$TIMEOUT"
exit "$status"
