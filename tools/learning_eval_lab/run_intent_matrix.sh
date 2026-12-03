#!/bin/sh
# Private plain-source intent-v2 validation matrix runner. No training or Git mutation.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
STAGE_DIR=${ROADSTORM_STAGE_DIR:-$PROJECT/work/tmp}
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-1800}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
LOG_FILE=""
INTENT_ACTOR=""
MATRIX="both"
OUTPUT=""
SELF_TEST=0
NO_LOCK=0
usage() { printf '%s\n' 'Usage: run_intent_matrix.sh [--project DIR] [--godot BIN] [--stage-dir DIR] [--timeout SECONDS] [--log FILE] [--intent-actor FILE] [--matrix both|midpoint|final] [--output FILE] [--self-test] [--no-lock]'; }
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--stage-dir) STAGE_DIR=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	--intent-actor) INTENT_ACTOR=$2; shift 2 ;;
	--matrix) MATRIX=$2; shift 2 ;;
	--output) OUTPUT=$2; shift 2 ;;
	--self-test) SELF_TEST=1; shift ;;
	--no-lock) NO_LOCK=1; shift ;;
	-h|--help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done
case "$MATRIX" in both|midpoint|final) ;; *) usage >&2; exit 2 ;; esac
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
[ -f "$PROJECT/src/learning/roadstormer_policy.gd" ] || { echo 'missing policy overlay' >&2; exit 2; }
[ -f "$PROJECT/tools/learning_pilot/m4b_validation_v2.json" ] || { echo 'missing validation manifest' >&2; exit 2; }
[ -f "$SCRIPT_DIR/validate_intent_matrix.gd" ] || { echo 'missing intent matrix validator' >&2; exit 2; }
if [ "$SELF_TEST" -eq 0 ]; then
	[ -f "$INTENT_ACTOR" ] || { echo 'missing intent actor' >&2; exit 2; }
	INTENT_ACTOR=$(CDPATH= cd -- "$(dirname -- "$INTENT_ACTOR")" && pwd)/$(basename -- "$INTENT_ACTOR")
fi
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "Godot not found: $GODOT_BIN" >&2; exit 2
fi
[ -d "$(dirname -- "$LOCK_FILE")" ] || mkdir -p "$(dirname -- "$LOCK_FILE")" || exit 2
mkdir -p "$STAGE_DIR" || exit 2
stage=$(mktemp -d "$STAGE_DIR/intent-matrix-stage.XXXXXX") || exit 2
cleanup() { [ "${KEEP_SCRATCH:-0}" = 1 ] || rm -rf "$stage"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$stage/src" "$stage/home" "$stage/tmp" "$stage/xdg_cache" "$stage/xdg_data" "$stage/xdg_config" || exit 2
source_sha=$(git -C "$PROJECT" rev-parse --verify HEAD^{commit}) || exit 2
git -C "$PROJECT" archive --format=tar "$source_sha" >"$stage/source.tar" || exit 2
tar -xf "$stage/source.tar" -C "$stage/src" || exit 2
rm -rf "$stage/src/tools/learning_eval_lab" || exit 2
cp -R "$SCRIPT_DIR" "$stage/src/tools/learning_eval_lab" || exit 2
for path in \
	src/learning/roadstormer_policy.gd \
	src/learning/roadstormer_inference.gd \
	src/learning/roadstormer_intent.gd \
	src/race/classic_planner.gd \
	src/race/race_simulation.gd \
	src/learning/race_training_bridge.gd \
	tools/learning_pilot/m4b_validation_v2.json; do
	cp "$PROJECT/$path" "$stage/src/$path" || exit 2
done
# The shared evaluator owns episode execution. This private staged overlay only
# exposes bridge-owned evidence that its historical return schema did not carry.
python3 - "$stage/src/tools/learning_eval_lab/learning_eval_lab.gd" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
text = path.read_text()
replacements = [
    ('\tvar initial_distance := float(bridge.simulation.cars[bridge.training_id].distance_m)\n',
     '\tvar initial_distance := float(bridge.simulation.cars[bridge.training_id].distance_m)\n\tvar initial_lateral_m := float(bridge.simulation.cars[bridge.training_id].lateral_m)\n'),
    ('\tvar top_speed := float(bridge.tuning_by_id[bridge.training_id].acceleration_curve.back().speed_m_s)\n',
     '\tbridge.simulation.personality = ["cautious", "balanced", "assertive"].find(scenario.personality)\n\tvar top_speed := float(bridge.tuning_by_id[bridge.training_id].acceleration_curve.back().speed_m_s)\n'),
    ('\tvar proposal_count := 0\n',
     '\tvar proposal_count := 0\n\tvar material_proposals := 0\n\tvar material_corrections := 0\n\tvar emergency_replacements := 0\n\tvar intervention_events: Array[Dictionary] = []\n\tvar clean_pass_reward_total := 0.0\n'),
    ('\t\tvar corrections: Array = safety.get("corrections", [])\n',
     '\t\tvar corrections: Array = safety.get("corrections", [])\n\t\tif intent_v2:\n\t\t\tmaterial_proposals += 1\n\t\t\tif bool(telemetry.get("material", false)):\n\t\t\t\tmaterial_corrections += 1\n\t\t\tif bool(safety.get("emergency", {}).get("substituted", false)) or bool(safety.get("emergency_substituted", false)):\n\t\t\t\temergency_replacements += 1\n'),
    ('\t\tif policy_name == "classic":\n\t\t\tlast_proposal = {"kind": "classic_intent", "intent": classic_plan.intent.duplicate(true),\n',
     '\t\tvar intervention := not corrections.is_empty() or bool(safety.get("emergency", {}).get("substituted", false)) or bool(safety.get("emergency_substituted", false))\n\t\tif policy_name == "classic" and str(classic_plan.refusal_label) != "none":\n\t\t\tintervention = true\n\t\tintervention_events.append({"decision": decisions + 1, "tick": decision_tick,\n\t\t\t"proposed": last_proposal.duplicate(true), "corrected": last_corrected.duplicate(true),\n\t\t\t"final_command": [command.steer, command.throttle, command.brake, command.handbrake],\n\t\t\t"category": str(telemetry.get("category", "none")), "magnitude": float(telemetry.get("magnitude", 0.0)),\n\t\t\t"intervention": intervention})\n\t\tif policy_name == "classic":\n\t\t\tlast_proposal = {"kind": "classic_intent", "intent": classic_plan.intent.duplicate(true),\n'),
    ('\t\tdecisions += 1\n\t\tconsumed_ticks += int(result.get("consumed_ticks", 0))\n',
     '\t\tdecisions += 1\n\t\tclean_pass_reward_total += float(bridge._last_reward.get("components", {}).get("clean_pass", 0.0))\n\t\tconsumed_ticks += int(result.get("consumed_ticks", 0))\n'),
    ('\t\t"recovery_count": runtime.recovery_count, "refusals": refusal_count,\n',
     '\t\t"recovery_count": runtime.recovery_count, "refusals": refusal_count,\n\t\t"personality_realized": bridge.simulation.personality, "initial_lateral_m": initial_lateral_m,\n\t\t"style_inputs": ([] if not intent_v2 else ([1, 0] if requested_style == "surge" else [0, 1])),\n\t\t"recovery_events": bridge._recovery_events.duplicate(true) if intent_v2 else [],\n\t\t"material_proposals": material_proposals, "material_corrections": material_corrections,\n\t\t"emergency_replacements": emergency_replacements,\n\t\t"intervention_event_count": intervention_events.size(), "intervention_events": intervention_events,\n\t\t"clean_pass_reward_total": clean_pass_reward_total,\n'),
]
for old, new in replacements:
    if text.count(old) != 1:
        raise SystemExit(f"learning eval overlay anchor count {text.count(old)} for {old[:60]!r}")
    text = text.replace(old, new)
path.write_text(text)
PY
[ $? -eq 0 ] || exit 2
find "$stage/src" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
run_godot() {
	_out=$1; shift
	if [ "$NO_LOCK" -eq 1 ]; then
		env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg_cache" \
			XDG_DATA_HOME="$stage/xdg_data" XDG_CONFIG_HOME="$stage/xdg_config" \
			timeout -k 5 "$TIMEOUT_S" "$@"
	elif [ "$(uname -s)" = Darwin ] && [ -x /usr/bin/lockf ]; then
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
echo "[intent-matrix] engine $version"
echo "[intent-matrix] frozen source $source_sha"
echo "[intent-matrix] source archive sha256 $archive_sha"
run_godot "$stage/import.log" "$GODOT_BIN" --headless --path "$stage/src" --import >>"$stage/import.log" 2>&1 || {
	echo 'import failed'; tail -n 40 "$stage/import.log" >&2; exit 1; }
if grep -nE "$error_re" "$stage/import.log"; then echo 'import errors' >&2; exit 1; fi
status=0
actor_arg=""
[ "$SELF_TEST" -eq 1 ] || actor_arg="--intent-actor=$INTENT_ACTOR"
if [ "$SELF_TEST" -eq 1 ]; then
	run_godot "$stage/self-test.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
		--script res://tools/learning_eval_lab/validate_intent_matrix.gd -- --self-test >>"$stage/self-test.log" 2>&1
	rc=$?
	cat "$stage/self-test.log"
	[ "$rc" -eq 0 ] || status=1
	grep '^INTENT_MATRIX_SUMMARY ' "$stage/self-test.log" | grep -q '"pass":true' || status=1
	grep '^CHECKS_TOTAL=' "$stage/self-test.log" | grep -q 'CHECKS_FAILED=0' || status=1
	if grep -nE "$error_re" "$stage/self-test.log"; then status=1; fi
	if [ -n "$LOG_FILE" ]; then cat "$stage/version.log" "$stage/import.log" "$stage/self-test.log" >"$LOG_FILE" || status=1; fi
	[ "$status" -eq 0 ] && echo '[intent-matrix] PASS' || echo '[intent-matrix] FAIL' >&2
	[ "${KEEP_SCRATCH:-0}" = 1 ] && echo "scratch: $stage"
	exit "$status"
fi
[ -n "$OUTPUT" ] || OUTPUT=$PROJECT/work/intent-matrix-$MATRIX.json
mkdir -p "$(dirname -- "$OUTPUT")" || exit 2
OUTPUT=$(CDPATH= cd -- "$(dirname -- "$OUTPUT")" && pwd)/$(basename -- "$OUTPUT")
run_one() {
	name=$1
	result=$2
	run_godot "$stage/$name.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
		--script res://tools/learning_eval_lab/validate_intent_matrix.gd -- \
		--summary-out="$result" --matrix="$name" $actor_arg >>"$stage/$name.log" 2>&1
	rc=$?
	cat "$stage/$name.log"
	[ "$rc" -eq 0 ] || status=1
	grep '^INTENT_MATRIX_SUMMARY ' "$stage/$name.log" | grep -q '"pass":true' || status=1
	[ -s "$result" ] || status=1
	if grep -nE "$error_re" "$stage/$name.log"; then status=1; fi
}
if [ "$MATRIX" = both ]; then
	run_one midpoint "$stage/midpoint.json"
	run_one final "$stage/final.json"
	python3 - "$stage/midpoint.json" "$stage/final.json" "$OUTPUT" <<'PY'
import json, sys
from pathlib import Path
midpoint = json.loads(Path(sys.argv[1]).read_text())
final = json.loads(Path(sys.argv[2]).read_text())
combined = {"schema": "roadstorm.learning_intent_matrix_pair.v1",
            "pass": bool(midpoint.get("pass")) and bool(final.get("pass")),
            "midpoint": midpoint, "final": final,
            "m4b_acceptance_claim": False}
Path(sys.argv[3]).write_text(json.dumps(combined, sort_keys=True, separators=(",", ":"), allow_nan=False))
PY
	[ $? -eq 0 ] || status=1
else
	run_one "$MATRIX" "$OUTPUT"
fi
if [ -n "$LOG_FILE" ]; then
	: >"$LOG_FILE" || status=1
	for log in "$stage/version.log" "$stage/import.log" "$stage/midpoint.log" "$stage/final.log"; do
		[ ! -f "$log" ] || cat "$log" >>"$LOG_FILE" || status=1
	done
fi
echo "[intent-matrix] matrix=$MATRIX output=$OUTPUT actor_sha256=$(shasum -a 256 "$INTENT_ACTOR" | awk '{print $1}')"
[ "$status" -eq 0 ] && echo '[intent-matrix] PASS' || echo '[intent-matrix] FAIL' >&2
[ "${KEEP_SCRATCH:-0}" = 1 ] && echo "scratch: $stage"
exit "$status"
