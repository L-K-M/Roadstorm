#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$script_dir/../.." && pwd)}
godot_bin=${GODOT_BIN:-godot}
render=0
keep_scratch=0

usage() {
	printf '%s\n' 'Usage: run_validation.sh [--godot BIN] [--render] [--keep-scratch]'
}

while [ $# -gt 0 ]; do
	case "$1" in
	--godot)
		[ $# -ge 2 ] || { usage >&2; exit 2; }
		godot_bin=$2
		shift 2
		;;
	--render)
		render=1
		shift
		;;
	--keep-scratch)
		keep_scratch=1
		shift
		;;
	-h | --help)
		usage
		exit 0
		;;
	*)
		usage >&2
		exit 2
		;;
	esac
done

[ -f "$project/project.godot" ] || { printf '%s\n' 'not a project root' >&2; exit 2; }
project=$(CDPATH= cd -- "$project" && pwd)
command -v "$godot_bin" >/dev/null 2>&1 || { printf '%s\n' "Godot binary not found: $godot_bin" >&2; exit 2; }
work_root="$project/work/cosmetic_damage_visual_lab"
mkdir -p "$work_root"
run_dir=$(mktemp -d "$work_root/run.XXXXXX")
stage="$run_dir/stage"
logs="$run_dir/logs"
proofs="$run_dir/proofs"
mkdir -p "$stage/src/simulation" "$stage/src/presentation" "$stage/assets/cars/starter" "$stage/tools/cosmetic_damage_visual_lab" "$stage/tools/cosmetic_damage_lab" "$logs" "$proofs"

cleanup() {
	if [ "$keep_scratch" -eq 0 ]; then
		rm -rf "$stage"
	fi
}
trap cleanup EXIT
trap 'exit 130' HUP INT TERM

run_bounded() {
	_limit=$1
	_out=$2
	shift 2
	"$@" >"$_out" 2>&1 &
	_pid=$!
	(
		sleep "$_limit"
		kill -TERM "$_pid" 2>/dev/null || true
		sleep 2
		kill -KILL "$_pid" 2>/dev/null || true
	) >/dev/null 2>&1 &
	_watch=$!
	set +e
	wait "$_pid"
	_rc=$?
	set -e
	kill "$_watch" 2>/dev/null || true
	wait "$_watch" 2>/dev/null || true
	return "$_rc"
}

cp "$script_dir/lab_project.godot" "$stage/project.godot"
cp "$project/src/simulation/impact_event.gd" "$stage/src/simulation/impact_event.gd"
cp "$project/src/presentation/cosmetic_damage_state.gd" "$stage/src/presentation/cosmetic_damage_state.gd"
cp "$project/src/presentation/cosmetic_damage_controller.gd" "$stage/src/presentation/cosmetic_damage_controller.gd"
cp "$project/src/presentation/cosmetic_surface_sampler.gd" "$project/src/presentation/jolt_cosmetic_surface_sampler.gd" "$stage/src/presentation/"
cp "$project/src/presentation/sliding_spark_pool.gd" "$stage/src/presentation/sliding_spark_pool.gd"
cp "$project/src/presentation/car_livery.gd" "$stage/src/presentation/car_livery.gd"
cp -R "$project/assets/cars/cosmetic_prep" "$stage/assets/cars/cosmetic_prep"
for slug in comet slidewinder sparrow; do
	cp -R "$project/assets/cars/starter/$slug" "$stage/assets/cars/starter/$slug"
done
cp "$script_dir/cosmetic_damage_visual_lab_support.gd" "$script_dir/cosmetic_damage_visual_lab_checks.gd" "$script_dir/validate_cosmetic_damage_visual_lab.gd" "$script_dir/render_cosmetic_damage_proof.gd" "$stage/tools/cosmetic_damage_visual_lab/"
cp "$project/tools/cosmetic_damage_lab/cosmetic_damage_lab_checks.gd" "$project/tools/cosmetic_damage_lab/validate_cosmetic_damage_lab.gd" "$stage/tools/cosmetic_damage_lab/"

status=0
run_bounded 30 "$logs/version.log" "$godot_bin" --headless --version || status=1
if ! grep -q '^4\.7\.2\.stable\.official\.ed1daf0bf$' "$logs/version.log"; then
	printf '%s\n' 'pinned Godot version mismatch' >&2
	status=1
fi
if ! run_bounded 180 "$logs/import.log" "$godot_bin" --headless --path "$stage" --import; then
	printf '%s\n' 'headless import failed' >&2
	status=1
fi
if ! run_bounded 120 "$logs/visual-lab.log" "$godot_bin" --headless --fixed-fps 60 --path "$stage" --script res://tools/cosmetic_damage_visual_lab/validate_cosmetic_damage_visual_lab.gd -- --summary-out="$run_dir/summary.json" --work-dir="$run_dir/controls"; then
	printf '%s\n' 'visual controller lab failed' >&2
	status=1
fi
if ! run_bounded 120 "$logs/reducer-lab.log" "$godot_bin" --headless --fixed-fps 60 --path "$stage" --script res://tools/cosmetic_damage_lab/validate_cosmetic_damage_lab.gd -- --summary-out="$run_dir/reducer-summary.json"; then
	printf '%s\n' 'existing reducer regression lab failed' >&2
	status=1
fi
if [ -f "$run_dir/summary.json" ]; then
	python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["pass"] is True and d["checks_failed"] == 0 and d["cases"] >= 8 and all(v != "missing" for v in d["source_sha256"].values())' "$run_dir/summary.json" || status=1
else
	status=1
fi
if [ -f "$run_dir/reducer-summary.json" ]; then
	python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["pass"] is True and d["checks_failed"] == 0' "$run_dir/reducer-summary.json" || status=1
else
	status=1
fi
if [ "$render" -eq 1 ]; then
	if ! run_bounded 120 "$logs/render-proof.log" "$godot_bin" --path "$stage" --script res://tools/cosmetic_damage_visual_lab/render_cosmetic_damage_proof.gd -- --output-dir="$proofs"; then
		printf '%s\n' 'rendered proof failed' >&2
		status=1
	fi
	if [ -f "$proofs/cosmetic-damage-proof.json" ]; then
		python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["status"] == "pass" and d["renderer"] != "dummy" and len(d["captures"]) == 9' "$proofs/cosmetic-damage-proof.json" || status=1
	else
		status=1
	fi
fi
if [ ! -f "$logs/render-proof.log" ]; then
	: >"$logs/render-proof.log"
fi
if grep -E 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL' "$logs/import.log" "$logs/visual-lab.log" "$logs/reducer-lab.log" "$logs/render-proof.log" >"$logs/engine-errors.txt"; then
	printf '%s\n' 'engine errors found' >&2
	status=1
fi
if [ "$status" -eq 0 ]; then
	printf 'COSMETIC_VISUAL_ACCEPTANCE_PASS run_dir=%s\n' "$run_dir"
else
	printf 'COSMETIC_VISUAL_ACCEPTANCE_FAIL run_dir=%s\n' "$run_dir" >&2
fi
exit "$status"
