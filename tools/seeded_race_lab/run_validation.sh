#!/bin/sh
# Frozen-source headless seeded race lab. No live .godot cache or Git writes.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
STAGE_ROOT=${ROADSTORM_SEEDED_RACE_STAGE:-$PROJECT/work/tmp}
SEEDS=10
TIMEOUT=600
LOG_FILE=""
KEEP_SCRATCH=0
# Full closed-loop M4.5 mode uses the same private-archive/isolation contract;
# the original slice validator below remains the default CI fixture.
full_route=0
previous=""
for argument in "$@"; do
	if [ "$previous" = "--route" ] && [ "$argument" = "full" ]; then
		full_route=1
		break
	fi
	previous=$argument
done
if [ "$full_route" -eq 1 ]; then
	exec "$SCRIPT_DIR/run_full_loop.sh" "$@"
fi
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--lock) LOCK_FILE=$2; shift 2 ;;
	--stage-root) STAGE_ROOT=$2; shift 2 ;;
	--seeds) SEEDS=$2; shift 2 ;;
	--timeout) TIMEOUT=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	--keep-scratch) KEEP_SCRATCH=1; shift ;;
	--route)
		[ "$2" = "slice" ] || { echo "--route must be slice or full" >&2; exit 2; }
		shift 2 ;;
	-h | --help)
		echo "Usage: run_validation.sh [--seeds N] [--timeout SECONDS] [--project DIR] [--godot BIN] [--lock FILE] [--stage-root DIR] [--log FILE] [--keep-scratch]"
		echo "Full closed-loop command: $0 --route full --source-sha SHA --simulation FILE --seeds 100 --seed-start 1000 --mode both --timeout 7200"
		exit 0 ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
case "$SEEDS" in '' | *[!0-9]*) echo "--seeds must be an integer" >&2; exit 2 ;; esac
[ "$SEEDS" -ge 10 ] || { echo "at least ten seeds required" >&2; exit 2; }
case "$TIMEOUT" in '' | *[!0-9]*) echo "--timeout must be a positive integer" >&2; exit 2 ;; esac
[ "$TIMEOUT" -ge 1 ] 2>/dev/null || { echo "--timeout must be a positive integer" >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo "not a project root" >&2; exit 2; }
[ -d "$(dirname -- "$LOCK_FILE")" ] || { echo "missing lock directory" >&2; exit 2; }
REPO_ROOT=$(git -C "$PROJECT" rev-parse --show-toplevel) || exit 2
SHA=$(git -C "$REPO_ROOT" rev-parse HEAD) || exit 2
mkdir -p "$STAGE_ROOT" || exit 2
STAGE_ROOT=$(CDPATH= cd -- "$STAGE_ROOT" && pwd -P) || exit 2
stage=$(mktemp -d "$STAGE_ROOT/seeded-race-lab.XXXXXX") || exit 2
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
cp "$PROJECT/src/race/race_simulation.gd" "$stage/src/race/" || exit 2
rm -rf "$stage/tools/seeded_race_lab"
cp -R "$SCRIPT_DIR" "$stage/tools/" || exit 2
find "$stage" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
printf '%s\n' "$SHA" >"$stage/frozen_source_sha.txt"
run_godot() {
	out=$1; shift
	env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg-cache" \
	XDG_DATA_HOME="$stage/xdg-data" XDG_CONFIG_HOME="$stage/xdg-config" \
	# The same bound covers waiting for the lock and the engine itself. Each
	# stage releases the lock; the five-second kill grace is unchanged.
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
	--script res://tools/seeded_race_lab/validate_seeded_race_lab.gd -- --seeds="$SEEDS"
validator_rc=$?
status=0
[ "$validator_rc" -eq 0 ] || status=1
grep '^CHECKS_TOTAL=' "$validator_log" | tail -n 1
grep '^SEEDED_RACE_LAB_SUMMARY ' "$validator_log" | tail -n 1
grep -q '"pass":true' "$validator_log" || status=1
grep -q 'CHECKS_FAILED=0' "$validator_log" || status=1
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^FATAL' "$validator_log"; then
	tail -n 40 "$validator_log"; status=1
fi
probe_log=$stage/failure_probe.log
if [ "$status" -eq 0 ]; then
run_godot "$probe_log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/seeded_race_lab/failure_probe.gd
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
echo "seeded_race_lab_status=$status source_sha=$SHA seeds=$SEEDS timeout=$TIMEOUT"
exit "$status"
