#!/bin/sh
# Focused M4B v2 holdout checks. No installs, network, Git mutation or real
# 9907-10869 race. The real runner is invoked only without a freeze record,
# which must refuse before opening any scenario.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
STAGE_DIR=${ROADSTORM_STAGE_DIR:-$PROJECT/work/tmp}
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-1200}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
LOG_FILE=""
usage() { printf '%s\n' 'Usage: run_validation.sh [--project DIR] [--godot BIN] [--stage-dir DIR] [--timeout SECONDS] [--log FILE]'; }
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--stage-dir) STAGE_DIR=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	-h|--help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
[ -f "$PROJECT/src/learning/roadstormer_policy.gd" ] || { echo 'missing policy overlay' >&2; exit 2; }
[ -d "$SCRIPT_DIR" ] || { echo 'missing holdout lab overlay' >&2; exit 2; }
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "Godot not found: $GODOT_BIN" >&2; exit 2
fi
[ -d "$(dirname -- "$LOCK_FILE")" ] || mkdir -p "$(dirname -- "$LOCK_FILE")" || exit 2
mkdir -p "$STAGE_DIR" || exit 2
stage=$(mktemp -d "$STAGE_DIR/holdout-lab-stage.XXXXXX") || exit 2
cleanup() { [ "${KEEP_SCRATCH:-0}" = 1 ] || rm -rf "$stage"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$stage/src" "$stage/home" "$stage/tmp" "$stage/xdg_cache" "$stage/xdg_data" "$stage/xdg_config" || exit 2
# Git is read only. The archive supplies the committed base; explicit overlays
# supply the current candidate dependencies that other workers own.
source_sha=$(git -C "$PROJECT" rev-parse --verify HEAD^{commit}) || exit 2
git -C "$PROJECT" archive --format=tar "$source_sha" >"$stage/source.tar" || exit 2
tar -xf "$stage/source.tar" -C "$stage/src" || exit 2
rm -rf "$stage/src/tools/learning_holdout_lab" || exit 2
cp "$PROJECT/src/learning/race_training_bridge.gd" "$stage/src/src/learning/race_training_bridge.gd" || exit 2
cp "$PROJECT/src/learning/roadstormer_intent.gd" "$stage/src/src/learning/roadstormer_intent.gd" || exit 2
cp "$PROJECT/src/learning/roadstormer_policy.gd" "$stage/src/src/learning/roadstormer_policy.gd" || exit 2
cp "$PROJECT/src/learning/roadstormer_inference.gd" "$stage/src/src/learning/roadstormer_inference.gd" || exit 2
cp "$PROJECT/src/race/classic_planner.gd" "$stage/src/src/race/classic_planner.gd" || exit 2
cp "$PROJECT/src/race/race_simulation.gd" "$stage/src/src/race/race_simulation.gd" || exit 2
cp "$PROJECT/tools/learning_bridge_lab/learning_bridge_fixture.gd" "$stage/src/tools/learning_bridge_lab/learning_bridge_fixture.gd" || exit 2
cp "$PROJECT/tools/learning_eval_lab/learning_eval_lab.gd" "$stage/src/tools/learning_eval_lab/learning_eval_lab.gd" || exit 2
cp "$PROJECT/tools/learning_pilot/pilot.py" "$stage/src/tools/learning_pilot/pilot.py" || exit 2
cp "$PROJECT/tools/learning_pilot/ppo_pilot.py" "$stage/src/tools/learning_pilot/ppo_pilot.py" || exit 2
cp "$PROJECT/tools/learning_pilot/curriculum.py" "$stage/src/tools/learning_pilot/curriculum.py" || exit 2
cp -R "$SCRIPT_DIR" "$stage/src/tools/learning_holdout_lab" || exit 2
find "$stage/src" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
run_godot() {
	_out=$1; shift
	if [ "$(uname -s)" = Darwin ] && [ -x /usr/bin/lockf ]; then
		env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg_cache" \
			XDG_DATA_HOME="$stage/xdg_data" XDG_CONFIG_HOME="$stage/xdg_config" \
			timeout -k 5 "$TIMEOUT_S" /usr/bin/lockf -k -w -t 600 "$LOCK_FILE" "$@"
	else
		env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg_cache" \
			XDG_DATA_HOME="$stage/xdg_data" XDG_CONFIG_HOME="$stage/xdg_config" \
			timeout -k 5 "$TIMEOUT_S" "$@"
	fi
}
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
version=$(run_godot "$stage/version.log" "$GODOT_BIN" --version 2>&1) || exit 2
printf '%s\n' "$version" | grep -q '4\.7\.2\.stable\.official\.ed1daf0bf' || {
	echo "engine is not pinned 4.7.2.stable.official.ed1daf0bf: $version" >&2; exit 2; }
printf '%s\n' "$version" >"$stage/version.log"
archive_sha=$(shasum -a 256 "$stage/source.tar" | awk '{print $1}')
echo "[holdout-lab] engine $version"
echo "[holdout-lab] frozen source $source_sha"
echo "[holdout-lab] source archive sha256 $archive_sha"
run_godot "$stage/import.log" "$GODOT_BIN" --headless --path "$stage/src" --import >>"$stage/import.log" 2>&1 || {
	echo 'import failed'; tail -n 60 "$stage/import.log" >&2; exit 1; }
if grep -nE "$error_re" "$stage/import.log"; then echo 'import errors' >&2; exit 1; fi
status=0
summary="$stage/holdout_validation_summary.json"
started_at=$(date +%s)
run_godot "$stage/validate.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
	--script res://tools/learning_holdout_lab/validate_holdout_lab.gd -- --summary-out="$summary" >>"$stage/validate.log" 2>&1 || status=1
elapsed_seconds=$(($(date +%s) - started_at))
echo "[holdout-lab] focused_wall_seconds=$elapsed_seconds real_holdout_races=0"
if grep -nE "$error_re" "$stage/validate.log"; then status=1; fi
grep '^HOLDOUT_LAB_VALIDATION_SUMMARY ' "$stage/validate.log" | grep -q '"pass":true' || status=1
[ -s "$summary" ] || status=1
checks_line=$(grep '^CHECKS_TOTAL=' "$stage/validate.log" | tail -n 1)
printf '%s\n' "$checks_line" | grep -q 'CHECKS_FAILED=0' || status=1
case_lines=$(grep -c '^HOLDOUT_LAB_CASE ' "$stage/validate.log" || true)
passing_case_lines=$(grep '^HOLDOUT_LAB_CASE ' "$stage/validate.log" | grep -c '"pass":true' || true)
[ "$case_lines" -gt 0 ] && [ "$case_lines" = "$passing_case_lines" ] || status=1
cat "$stage/validate.log"
run_godot "$stage/probe.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
	--script res://tools/learning_holdout_lab/failure_probe.gd >>"$stage/probe.log" 2>&1
probe_rc=$?
if [ "$probe_rc" -ne 74 ] || ! grep '^HOLDOUT_LAB_FAILURE_PROBE ' "$stage/probe.log" | grep -q '"pass":true'; then
	echo "failure probe did not reject controls as expected (rc=$probe_rc, expected 74)" >&2; status=1
fi
if grep -nE "$error_re" "$stage/probe.log"; then status=1; fi
cat "$stage/probe.log"
# Parse and execute the real runner's refusal path. With no actor/freeze record
# it must exit 73 before Loader.load or any scenario bridge is constructed.
run_godot "$stage/runner-refusal.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
	--script res://tools/learning_holdout_lab/holdout_lab.gd -- \
	--summary-out="$stage/forbidden-summary.json" --matrix-out="$stage/forbidden-matrix.json" \
	>>"$stage/runner-refusal.log" 2>&1
runner_rc=$?
if [ "$runner_rc" -ne 73 ] || ! grep '^HOLDOUT_LAB_REFUSAL ' "$stage/runner-refusal.log" | grep -q '"error":"actor_code_not_frozen"'; then
	echo "real runner did not refuse before freeze (rc=$runner_rc, expected 73)" >&2; status=1
fi
if [ -e "$stage/forbidden-summary.json" ] || [ -e "$stage/forbidden-matrix.json" ]; then
	echo 'real runner wrote results without a freeze record' >&2; status=1
fi
if grep -nE "$error_re" "$stage/runner-refusal.log"; then status=1; fi
cat "$stage/runner-refusal.log"
git -C "$PROJECT" diff --check -- tools/learning_holdout_lab docs/evidence/m4b-v2-holdout-20261203.md || status=1
if [ -n "$LOG_FILE" ]; then
	cat "$stage/version.log" "$stage/import.log" "$stage/validate.log" "$stage/probe.log" "$stage/runner-refusal.log" >"$LOG_FILE" || status=1
fi
echo "[holdout-lab] cases=$case_lines/$passing_case_lines checks_line=$checks_line failure_probe_rc=$probe_rc runner_refusal_rc=$runner_rc"
if [ "$status" -eq 0 ]; then echo '[holdout-lab] PASS'; else echo '[holdout-lab] FAIL' >&2; fi
[ "${KEEP_SCRATCH:-0}" = 1 ] && echo "scratch: $stage"
exit "$status"
