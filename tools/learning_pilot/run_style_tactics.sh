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
ACTOR_SOURCE=${ROADSTORM_STYLE_ACTOR:-$PROJECT/tools/learning_pilot/artifacts/ppo/actor.json}
CARD_SOURCE=${ROADSTORM_STYLE_CARD:-$PROJECT/tools/learning_pilot/artifacts/ppo/model_card.json}
POLICY_SOURCE=${ROADSTORM_STYLE_POLICY:-$PROJECT/src/learning/roadstormer_policy.gd}
RESULT_DIR=${ROADSTORM_STYLE_RESULTS:-}
STYLE_NAME=${ROADSTORM_STYLE_NAME:-none}
SELF_TEST=0
usage() { printf '%s\n' 'Usage: run_style_tactics.sh [--project DIR] [--godot BIN] [--stage-dir DIR] [--timeout SECONDS] [--log FILE] [--seeds 2202,3303,6606] [--self-test]'; }
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--stage-dir) STAGE_DIR=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	--seeds) SEEDS=$2; shift 2 ;;
	--self-test) SELF_TEST=1; shift ;;
	-h|--help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
[ -f "$PROJECT/src/learning/roadstormer_policy.gd" ] || { echo 'missing owned policy overlay' >&2; exit 2; }
[ -d "$SCRIPT_DIR" ] || { echo 'missing owned lab overlay' >&2; exit 2; }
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
# owned overlay below is the complete candidate delta.
source_sha=$(git -C "$PROJECT" rev-parse --verify HEAD^{commit}) || exit 2
git -C "$PROJECT" archive --format=tar "$source_sha" >"$stage/source.tar" || exit 2
tar -xf "$stage/source.tar" -C "$stage/src" || exit 2
rm -rf "$stage/src/tools/learning_eval_lab" || exit 2
cp "$POLICY_SOURCE" "$stage/src/src/learning/roadstormer_policy.gd" || exit 2
cp "$PROJECT/src/learning/roadstormer_inference.gd" "$stage/src/src/learning/roadstormer_inference.gd" || exit 2
cp "$PROJECT/src/learning/roadstormer_intent.gd" "$stage/src/src/learning/roadstormer_intent.gd" || exit 2
cp "$PROJECT/src/learning/race_training_bridge.gd" "$stage/src/src/learning/race_training_bridge.gd" || exit 2
# Overlay the current simulation explicitly so this runner can evaluate a
# pending repair without silently staging an older HEAD implementation.
cp "$PROJECT/src/race/race_simulation.gd" "$stage/src/src/race/race_simulation.gd" || exit 2
cp "$ACTOR_SOURCE" "$stage/src/tools/learning_pilot/artifacts/ppo/actor.json" || exit 2
cp "$CARD_SOURCE" "$stage/src/tools/learning_pilot/artifacts/ppo/model_card.json" || exit 2
cp "$PROJECT/tools/learning_pilot/styles.json" "$stage/src/tools/learning_pilot/styles.json" || exit 2
cp -R "$PROJECT/tools/learning_pilot/artifacts/styles" "$stage/src/tools/learning_pilot/artifacts/" || exit 2
cp "$PROJECT/tools/learning_pilot/style_tactics.gd" "$stage/src/tools/learning_pilot/style_tactics.gd" || exit 2
rm -rf "$stage/src/tools/learning_eval_lab" || exit 2
cp -R "$PROJECT/tools/learning_eval_lab" "$stage/src/tools/learning_eval_lab" || exit 2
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
simulation_sha=$(shasum -a 256 "$PROJECT/src/race/race_simulation.gd" | awk '{print $1}')
tactics_sha=$(shasum -a 256 "$PROJECT/tools/learning_pilot/style_tactics.gd" | awk '{print $1}')
echo "[style-tactics] simulation overlay sha256 $simulation_sha"
echo "[style-tactics] instrumentation sha256 $tactics_sha"
run_godot "$stage/import.log" "$GODOT_BIN" --headless --path "$stage/src" --import >>"$stage/import.log" 2>&1 || {
	echo 'import failed'; tail -n 40 "$stage/import.log" >&2; exit 1; }
if grep -nE "$error_re" "$stage/import.log"; then echo 'import errors' >&2; exit 1; fi
run_metric_checks() {
	local_rc=0
	run_godot "$stage/self-test.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
		--script res://tools/learning_pilot/style_tactics.gd -- --self-test >"$stage/self-test.log" 2>&1 || local_rc=1
	if ! grep '^STYLE_TACTICS ' "$stage/self-test.log" | tail -n 1 | grep -q '"pass":true'; then local_rc=1; fi
	if grep -nE "$error_re" "$stage/self-test.log"; then local_rc=1; fi
	cat "$stage/self-test.log"
	run_godot "$stage/failure-probe.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
		--script res://tools/learning_pilot/style_tactics.gd -- --failure-probe >"$stage/failure-probe.log" 2>&1
	probe_rc=$?
	if [ "$probe_rc" -ne 74 ] || ! grep '^STYLE_TACTICS ' "$stage/failure-probe.log" | grep -q '"pass":true'; then local_rc=1; fi
	if grep -nE "$error_re" "$stage/failure-probe.log"; then local_rc=1; fi
	cat "$stage/failure-probe.log"
	echo "[style-tactics] failure_probe_rc=$probe_rc"
	return "$local_rc"
}
run_metric_checks || exit 1
if [ "$SELF_TEST" -eq 1 ]; then echo '[learning-eval] PASS'; exit 0; fi
status=0
summary="$stage/style_tactics.json"
started_at=$(date +%s)
run_godot "$stage/tactics.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
	--script res://tools/learning_pilot/style_tactics.gd -- --seeds "${SEEDS:-}" >"$stage/tactics.log" 2>&1 || status=1
elapsed_seconds=$(($(date +%s) - started_at))
echo "[style-tactics] evaluation_wall_seconds=$elapsed_seconds"
if grep -nE "$error_re" "$stage/tactics.log"; then status=1; fi
grep '^STYLE_TACTICS ' "$stage/tactics.log" | tail -n 1 | grep -q '"ok":true' || status=1
if [ -z "$SEEDS" ]; then
	grep '^STYLE_TACTICS ' "$stage/tactics.log" | tail -n 1 | grep -q '"row_count":243' || status=1
fi
grep '^STYLE_TACTICS ' "$stage/tactics.log" | tail -n 1 | cut -d' ' -f2- >"$summary"
cat "$summary"
if [ -n "$RESULT_DIR" ]; then
	mkdir -p "$RESULT_DIR" || exit 2
	cp "$summary" "$RESULT_DIR/$STYLE_NAME-summary.json" || status=1
	cp "$stage/tactics.log" "$RESULT_DIR/$STYLE_NAME-tactics.log" || status=1
fi
if [ -n "$LOG_FILE" ]; then
	cat "$stage/version.log" "$stage/import.log" "$stage/self-test.log" \
		"$stage/failure-probe.log" "$stage/tactics.log" >"$LOG_FILE" || status=1
fi
if [ "$status" -eq 0 ]; then echo '[learning-eval] PASS'; else echo '[learning-eval] FAIL' >&2; fi
[ "${KEEP_SCRATCH:-0}" = 1 ] && echo "scratch: $stage"
exit "$status"
