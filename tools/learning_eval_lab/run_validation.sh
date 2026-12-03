#!/bin/sh
# Private plain-source M4B.7 evaluation lab. No installs, network or Git mutation.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
STAGE_DIR=${ROADSTORM_STAGE_DIR:-$PROJECT/work/tmp}
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-1200}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
LOG_FILE=""
SEEDS=""
REGRESSIONS_ONLY=0
INTENT_ACTOR=""
DECODE_REFERENCE=""
INTENT_MATRIX=""
MATRIX_OUTPUT=""
MATRIX_FORWARD=""
usage() { printf '%s\n' 'Usage: run_validation.sh [--project DIR] [--godot BIN] [--stage-dir DIR] [--timeout SECONDS] [--log FILE] [--seeds 2202,3303,6606] [--regressions-only] [--intent-actor FILE] [--decode-reference FILE] [--intent-matrix both|midpoint|final] [--matrix-output FILE] [--source-commit SHA] [--classic-out FILE | --classic-reference FILE --classic-reference-sha256 HEX]'; }
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--stage-dir) STAGE_DIR=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	--seeds) SEEDS=$2; shift 2 ;;
	--regressions-only) REGRESSIONS_ONLY=1; shift ;;
	--intent-actor) INTENT_ACTOR=$2; shift 2 ;;
	--decode-reference) DECODE_REFERENCE=$2; shift 2 ;;
	--intent-matrix) INTENT_MATRIX=$2; shift 2 ;;
	--matrix-output) MATRIX_OUTPUT=$2; shift 2 ;;
	--source-commit|--classic-out|--classic-reference|--classic-reference-sha256)
		[ $# -ge 2 ] || { usage >&2; exit 2; }
		MATRIX_FORWARD="$MATRIX_FORWARD $1 $2"; shift 2 ;;
	-h|--help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done
if [ -n "$INTENT_MATRIX" ]; then
	# The matrix runner owns its isolated stage and lock; exec avoids nested stages.
	# Forwarded values are commit SHAs, hashes and paths without whitespace.
	# shellcheck disable=SC2086
	if [ -n "$MATRIX_OUTPUT" ]; then
		exec "$SCRIPT_DIR/run_intent_matrix.sh" --project "$PROJECT" --godot "$GODOT_BIN" \
			--stage-dir "$STAGE_DIR" --timeout "$TIMEOUT_S" --log "$LOG_FILE" \
			--intent-actor "$INTENT_ACTOR" --matrix "$INTENT_MATRIX" --output "$MATRIX_OUTPUT" $MATRIX_FORWARD
	fi
	# shellcheck disable=SC2086
	exec "$SCRIPT_DIR/run_intent_matrix.sh" --project "$PROJECT" --godot "$GODOT_BIN" \
		--stage-dir "$STAGE_DIR" --timeout "$TIMEOUT_S" --log "$LOG_FILE" \
		--intent-actor "$INTENT_ACTOR" --matrix "$INTENT_MATRIX" $MATRIX_FORWARD
fi
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
[ -f "$PROJECT/src/learning/roadstormer_policy.gd" ] || { echo 'missing owned policy overlay' >&2; exit 2; }
[ -f "$PROJECT/src/learning/roadstormer_inference.gd" ] || { echo 'missing owned inference overlay' >&2; exit 2; }
[ -d "$SCRIPT_DIR" ] || { echo 'missing owned lab overlay' >&2; exit 2; }
[ -z "$INTENT_ACTOR" ] || [ -f "$INTENT_ACTOR" ] || { echo 'missing intent actor' >&2; exit 2; }
[ -z "$DECODE_REFERENCE" ] || [ -f "$DECODE_REFERENCE" ] || { echo 'missing decode reference' >&2; exit 2; }
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "Godot not found: $GODOT_BIN" >&2; exit 2
fi
[ -d "$(dirname -- "$LOCK_FILE")" ] || mkdir -p "$(dirname -- "$LOCK_FILE")" || exit 2
mkdir -p "$STAGE_DIR" || exit 2
stage=$(mktemp -d "$STAGE_DIR/learning-eval-lab-stage.XXXXXX") || exit 2
cleanup() { [ "${KEEP_SCRATCH:-0}" = 1 ] || rm -rf "$stage"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$stage/src" "$stage/home" "$stage/tmp" "$stage/xdg_cache" "$stage/xdg_data" "$stage/xdg_config" || exit 2
# Git is read only here. The archive excludes uncommitted work; the allowlisted
# owned policy, simulation and lab overlays are the complete candidate delta.
source_sha=$(git -C "$PROJECT" rev-parse --verify HEAD^{commit}) || exit 2
git -C "$PROJECT" archive --format=tar "$source_sha" >"$stage/source.tar" || exit 2
tar -xf "$stage/source.tar" -C "$stage/src" || exit 2
rm -rf "$stage/src/tools/learning_eval_lab" || exit 2
cp "$PROJECT/src/learning/roadstormer_policy.gd" "$stage/src/src/learning/roadstormer_policy.gd" || exit 2
cp "$PROJECT/src/learning/roadstormer_inference.gd" "$stage/src/src/learning/roadstormer_inference.gd" || exit 2
cp "$PROJECT/src/learning/roadstormer_intent.gd" "$stage/src/src/learning/roadstormer_intent.gd" || exit 2
cp "$PROJECT/src/race/classic_planner.gd" "$stage/src/src/race/classic_planner.gd" || exit 2
cp "$PROJECT/src/race/race_simulation.gd" "$stage/src/src/race/race_simulation.gd" || exit 2
cp "$PROJECT/src/learning/race_training_bridge.gd" "$stage/src/src/learning/race_training_bridge.gd" || exit 2
cp -R "$SCRIPT_DIR" "$stage/src/tools/learning_eval_lab" || exit 2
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
echo "[learning-eval] engine $version"
echo "[learning-eval] frozen source $source_sha"
echo "[learning-eval] source archive sha256 $archive_sha"
run_godot "$stage/import.log" "$GODOT_BIN" --headless --path "$stage/src" --import >>"$stage/import.log" 2>&1 || {
	echo 'import failed'; tail -n 40 "$stage/import.log" >&2; exit 1; }
if grep -nE "$error_re" "$stage/import.log"; then echo 'import errors' >&2; exit 1; fi
status=0
summary="$stage/learning_eval_summary.json"
seed_arg=""
[ -z "$SEEDS" ] || seed_arg="--seeds=$SEEDS"
[ "$REGRESSIONS_ONLY" -eq 0 ] || seed_arg="$seed_arg --regressions-only"
v2_args=""
[ -z "$INTENT_ACTOR" ] || v2_args="$v2_args --intent-actor=$INTENT_ACTOR"
probe_args=$v2_args
[ -z "$DECODE_REFERENCE" ] || probe_args="$probe_args --decode-reference=$DECODE_REFERENCE"
started_at=$(date +%s)
run_godot "$stage/validate.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
	--script res://tools/learning_eval_lab/validate_learning_eval_lab.gd -- --summary-out="$summary" $seed_arg $v2_args >>"$stage/validate.log" 2>&1 || status=1
elapsed_seconds=$(($(date +%s) - started_at))
echo "[learning-eval] evaluation_wall_seconds=$elapsed_seconds requested_seeds=${SEEDS:-all}"
if grep -nE "$error_re" "$stage/validate.log"; then status=1; fi
summary_line=$(grep '^LEARNING_EVAL_LAB_SUMMARY ' "$stage/validate.log" | tail -n 1)
printf '%s\n' "$summary_line" | grep -q '"pass":true' || status=1
[ -s "$summary" ] || status=1
checks_line=$(grep '^CHECKS_TOTAL=' "$stage/validate.log" | tail -n 1)
printf '%s\n' "$checks_line" | grep -q 'CHECKS_FAILED=0' || status=1
case_lines=$(grep -c '^LEARNING_EVAL_LAB_CASE ' "$stage/validate.log" || true)
passing_case_lines=$(grep '^LEARNING_EVAL_LAB_CASE ' "$stage/validate.log" | grep -c '"pass":true' || true)
[ "$case_lines" -gt 0 ] && [ "$case_lines" = "$passing_case_lines" ] || status=1
cat "$stage/validate.log"
echo "[learning-eval] v2_probe_args=$probe_args"
run_godot "$stage/probe.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
	--script res://tools/learning_eval_lab/failure_probe.gd -- $probe_args >>"$stage/probe.log" 2>&1
probe_rc=$?
if [ "$probe_rc" -ne 74 ] || ! grep '^LEARNING_EVAL_FAILURE_PROBE ' "$stage/probe.log" | grep -q '"pass":true'; then
	echo "failure probe did not refuse as expected (rc=$probe_rc, expected 74)" >&2; status=1
fi
if [ -n "$INTENT_ACTOR" ]; then
	for field in v2_checksum_refused v2_normalization_refused v2_observation_refused v2_prediction_accepted; do
		if ! grep '^LEARNING_EVAL_FAILURE_PROBE ' "$stage/probe.log" | grep -q "\"$field\":true"; then
			echo "v2 failure probe missing successful control: $field" >&2
			status=1
		fi
	done
fi
if grep -nE "$error_re" "$stage/probe.log"; then status=1; fi
cat "$stage/probe.log"
if [ -n "$LOG_FILE" ]; then
	cat "$stage/version.log" "$stage/import.log" "$stage/validate.log" "$stage/probe.log" >"$LOG_FILE" || status=1
fi
echo "[learning-eval] cases=$case_lines/$passing_case_lines checks_line=$checks_line failure_probe_rc=$probe_rc"
if [ "$status" -eq 0 ]; then echo '[learning-eval] PASS'; else echo '[learning-eval] FAIL' >&2; fi
[ "${KEEP_SCRATCH:-0}" = 1 ] && echo "scratch: $stage"
exit "$status"
