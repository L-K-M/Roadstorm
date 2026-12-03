#!/bin/sh
# Roadstorm Racer! - race start laboratory runner (wave-1 J01).
#
# Usage:
#   run_validation.sh [--project DIR] [--godot BIN] [--lock FILE]
#       [--stage-root DIR] [--timeout SECONDS] [--log FILE] [--baseline]
#       [--keep-scratch]
#
# Exports a plain `git archive` of the selected checkout's committed HEAD into
# a private stage, overlays the owned paths from the checkout
# (src/race/race_simulation.gd, src/race/classic_planner.gd and
# tools/race_start_lab/**), imports privately, runs the validator and then the
# deliberate failure probe. --baseline overlays only tools/race_start_lab/**,
# so the lab runs against the committed simulation and planner; on a source
# with the J01 defects that run is expected to FAIL.
#
# No live .godot cache, Git state or other path is touched. Every engine call
# runs under `timeout -k 5` and the shared engine lock, with private HOME,
# TMPDIR and XDG directories inside the stage.
#
# Exit codes: 0 = validator passed and the probe exited 3 with every check
# failing; 1 = a validation, probe or log gate failed; 2 = unusable input,
# missing tool or unpinned engine.

set -u

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
STAGE_ROOT=${ROADSTORM_RACE_START_STAGE:-$PROJECT/work/tmp}
TIMEOUT_S=900
LOG_FILE=""
BASELINE=0
KEEP_SCRATCH=0
PINNED="4.7.2.stable.official.ed1daf0bf"

usage() {
	sed -n '4,7p' "$0" | sed 's/^# *//'
}

while [ $# -gt 0 ]; do
	case "$1" in
	--project) [ $# -ge 2 ] || { usage >&2; exit 2; }; PROJECT=$2; shift 2 ;;
	--godot) [ $# -ge 2 ] || { usage >&2; exit 2; }; GODOT_BIN=$2; shift 2 ;;
	--lock) [ $# -ge 2 ] || { usage >&2; exit 2; }; LOCK_FILE=$2; shift 2 ;;
	--stage-root) [ $# -ge 2 ] || { usage >&2; exit 2; }; STAGE_ROOT=$2; shift 2 ;;
	--timeout) [ $# -ge 2 ] || { usage >&2; exit 2; }; TIMEOUT_S=$2; shift 2 ;;
	--log) [ $# -ge 2 ] || { usage >&2; exit 2; }; LOG_FILE=$2; shift 2 ;;
	--baseline) BASELINE=1; shift ;;
	--keep-scratch) KEEP_SCRATCH=1; shift ;;
	-h | --help) usage; exit 0 ;;
	*) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
	esac
done

case "$TIMEOUT_S" in '' | *[!0-9]*) echo "--timeout must be a positive integer" >&2; exit 2 ;; esac
[ "$TIMEOUT_S" -gt 0 ] || { echo "--timeout must be a positive integer" >&2; exit 2; }
for tool in git tar timeout shasum grep sed tail mktemp; do
	command -v "$tool" >/dev/null 2>&1 || { echo "missing required tool: $tool" >&2; exit 2; }
done
[ -x /usr/bin/lockf ] || { echo "missing /usr/bin/lockf for the shared engine lock" >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo "not a project root: $PROJECT" >&2; exit 2; }
[ -d "$(dirname -- "$LOCK_FILE")" ] || { echo "missing lock directory: $(dirname -- "$LOCK_FILE")" >&2; exit 2; }
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "Godot not found: $GODOT_BIN" >&2; exit 2
fi
for owned in src/race/race_simulation.gd src/race/classic_planner.gd tools/race_start_lab/validate_race_start_lab.gd; do
	[ -f "$PROJECT/$owned" ] || { echo "missing owned overlay: $owned" >&2; exit 2; }
done

SHA=$(git -C "$PROJECT" rev-parse --verify HEAD^{commit}) || exit 2
mkdir -p "$STAGE_ROOT" || exit 2
STAGE_ROOT=$(CDPATH= cd -- "$STAGE_ROOT" && pwd -P) || exit 2
run_dir=$(mktemp -d "$STAGE_ROOT/race-start-lab.XXXXXX") || exit 2
stage=$run_dir/stage
cleanup() {
	if [ "$KEEP_SCRATCH" -eq 0 ]; then rm -rf "$run_dir"; fi
}
trap cleanup EXIT HUP INT TERM
mkdir -p "$stage" "$run_dir/home" "$run_dir/tmp" "$run_dir/xdg-cache" "$run_dir/xdg-config" "$run_dir/xdg-data" || exit 2

git -C "$PROJECT" archive --format=tar "$SHA" >"$run_dir/source.tar" || exit 2
tar -xf "$run_dir/source.tar" -C "$stage" || exit 2
rm -f "$run_dir/source.tar"
[ -f "$stage/project.godot" ] || { echo "frozen archive is not a Roadstorm project: $SHA" >&2; exit 2; }

if [ "$BASELINE" -eq 0 ]; then
	cp "$PROJECT/src/race/race_simulation.gd" "$stage/src/race/race_simulation.gd" || exit 2
	cp "$PROJECT/src/race/classic_planner.gd" "$stage/src/race/classic_planner.gd" || exit 2
fi
rm -rf "$stage/tools/race_start_lab"
cp -R "$PROJECT/tools/race_start_lab" "$stage/tools/race_start_lab" || exit 2
find "$stage" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
(
	cd "$stage" || exit 1
	shasum -a 256 src/race/race_simulation.gd src/race/classic_planner.gd tools/race_start_lab/*
) >"$run_dir/input_hashes.txt" || exit 2

run_godot() {
	_out=$1
	shift
	env HOME="$run_dir/home" TMPDIR="$run_dir/tmp" XDG_CACHE_HOME="$run_dir/xdg-cache" \
		XDG_CONFIG_HOME="$run_dir/xdg-config" XDG_DATA_HOME="$run_dir/xdg-data" LC_ALL=C \
		timeout -k 5 "$TIMEOUT_S" /usr/bin/lockf -k -w -t "$TIMEOUT_S" "$LOCK_FILE" "$@" >>"$_out" 2>&1
}
engine_errors() {
	grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL' "$1"
}

echo "[race-start] source_sha=$SHA baseline=$BASELINE stage=$stage"
cat "$run_dir/input_hashes.txt"
version_log=$run_dir/version.log
run_godot "$version_log" "$GODOT_BIN" --version || { tail -n 10 "$version_log" >&2; exit 2; }
case "$(tail -n 1 "$version_log")" in
*"$PINNED"*) ;;
*) echo "engine is not pinned $PINNED: $(tail -n 1 "$version_log")" >&2; exit 2 ;;
esac
import_log=$run_dir/import.log
run_godot "$import_log" "$GODOT_BIN" --headless --path "$stage" --import || { tail -n 40 "$import_log" >&2; exit 1; }
if engine_errors "$import_log"; then tail -n 40 "$import_log" >&2; exit 1; fi

status=0
validator_log=$run_dir/validator.log
run_godot "$validator_log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/race_start_lab/validate_race_start_lab.gd
validator_rc=$?
[ "$validator_rc" -eq 0 ] || status=1
if engine_errors "$validator_log"; then status=1; fi
grep '^RACE_START_LAB_CASE ' "$validator_log"
grep '^RACE_START_LAB_SUMMARY ' "$validator_log" | tail -n 1 | grep -q '"pass":true' || status=1
grep -q '^CHECKS_TOTAL=[1-9][0-9]* CHECKS_FAILED=0$' "$validator_log" || status=1
grep '^FAIL: ' "$validator_log" | head -n 60
grep '^CHECKS_TOTAL=' "$validator_log" | tail -n 1
echo "validator_rc=$validator_rc"

probe_log=$run_dir/failure_probe.log
if [ "$status" -eq 0 ]; then
	run_godot "$probe_log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
		--script res://tools/race_start_lab/failure_probe.gd
	probe_rc=$?
	[ "$probe_rc" -eq 3 ] || status=1
	if engine_errors "$probe_log"; then status=1; fi
	grep '^RACE_START_FAILURE_PROBE ' "$probe_log" | tail -n 1 | grep -q '"pass":false' || status=1
	probe_checks=$(sed -n 's/^CHECKS_TOTAL=\([0-9][0-9]*\) CHECKS_FAILED=\([0-9][0-9]*\)$/\1 \2/p' "$probe_log" | tail -n 1)
	set -- $probe_checks
	if [ $# -ne 2 ] || [ "$1" -lt 1 ] || [ "$1" != "$2" ]; then
		echo "failure probe did not fail every check: '$probe_checks'" >&2
		status=1
	fi
	grep '^CHECKS_TOTAL=' "$probe_log" | tail -n 1
	echo "failure_probe_rc=$probe_rc (expected 3)"
else
	echo "[race-start] skipping deliberate failure probe: validator did not pass" >&2
fi

if [ -n "$LOG_FILE" ]; then
	tail -c 4194304 "$validator_log" >"$LOG_FILE" || status=1
fi
if [ "$KEEP_SCRATCH" -eq 1 ]; then echo "scratch=$run_dir"; fi
echo "race_start_lab_status=$status source_sha=$SHA baseline=$BASELINE"
exit "$status"
