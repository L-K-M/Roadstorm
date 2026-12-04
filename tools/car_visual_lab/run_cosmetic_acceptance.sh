#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$script_dir/../.." && pwd)}
godot_bin=${GODOT_BIN:-godot}
timeout_s=${ROADSTORM_TEST_TIMEOUT:-180}

if [ $# -gt 0 ]; then
	case "$1" in
	--godot)
		[ $# -ge 2 ] || { echo "usage: $0 [--godot <binary>]" >&2; exit 2; }
		godot_bin=$2
		shift 2
		;;
	--godot=*)
		godot_bin=${1#*=}
		shift
		;;
	-h | --help)
		echo "Usage: $0 [--godot <binary>]"
		exit 0
		;;
	*)
		echo "unknown option: $1" >&2
		exit 2
		;;
	esac
fi
[ $# -eq 0 ] || { echo "unexpected arguments: $*" >&2; exit 2; }
[ -f "$project/project.godot" ] || { echo "not a project root: $project" >&2; exit 2; }
project=$(CDPATH= cd -- "$project" && pwd)
work_root="$project/work/cosmetic_part_acceptance"
mkdir -p "$work_root"
run_dir=$(mktemp -d "$work_root/run.XXXXXX")
stage="$run_dir/stage"
cleanup() {
	rm -rf "$stage"
}
trap cleanup EXIT HUP INT TERM

run_bounded() {
	_limit=$1
	_out=$2
	shift 2
	"$@" >"$_out" 2>&1 &
	_pid=$!
	(
		sleep "$_limit"
		kill -TERM "$_pid" 2>/dev/null || true
		sleep 3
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

run_bounded 30 "$run_dir/version.log" "$godot_bin" --headless --version
grep -q '^4\.7\.2\.stable\.official\.ed1daf0bf$' "$run_dir/version.log"

run_bounded "$timeout_s" "$run_dir/python-tests.log" python3 -m unittest discover -s "$script_dir" -p 'test_*.py' -v
run_bounded "$timeout_s" "$run_dir/registry-check.log" python3 "$script_dir/register_cosmetic_assets.py" --repo-root "$project" --check
run_bounded "$timeout_s" "$run_dir/route-register.log" python3 "$project/provenance/tools/check_route_register.py" --root "$project"
run_bounded "$timeout_s" "$run_dir/generate-a.log" python3 "$script_dir/cosmetic_parts.py" --repo-root "$project" --output "$run_dir/generated-a"
run_bounded "$timeout_s" "$run_dir/generate-b.log" python3 "$script_dir/cosmetic_parts.py" --repo-root "$project" --output "$run_dir/generated-b"
diff -r "$run_dir/generated-a" "$run_dir/generated-b" >"$run_dir/determinism.diff"
diff -r "$project/assets/cars/cosmetic_prep" "$run_dir/generated-a" >"$run_dir/committed.diff"
run_bounded "$timeout_s" "$run_dir/validation.json" python3 "$script_dir/cosmetic_parts.py" --repo-root "$project" --output "$project/assets/cars/cosmetic_prep" --validate
run_bounded "$timeout_s" "$run_dir/manifest.log" python3 "$project/tools/asset_manifest/validate_manifest.py" --root "$project" "$project/assets/manifest.json" --check-hashes

mkdir -p "$stage/assets/cars" "$stage/tools/car_visual_lab"
cp "$script_dir/lab_project.godot" "$stage/project.godot"
cp -R "$run_dir/generated-a" "$stage/assets/cars/cosmetic_prep"
cp "$script_dir/validate_cosmetic_import.gd" "$script_dir/render_cosmetic_proof.gd" "$script_dir/proof_renderer.gd" "$stage/tools/car_visual_lab/"
run_bounded "$timeout_s" "$run_dir/godot-import.log" "$godot_bin" --headless --path "$stage" --import
run_bounded "$timeout_s" "$run_dir/godot-validator.log" "$godot_bin" --headless --path "$stage" --script res://tools/car_visual_lab/validate_cosmetic_import.gd
grep -q '^COSMETIC_IMPORT_CHECKS=114 FAILURES=0 MESHES=114 TRIANGLES=42500$' "$run_dir/godot-validator.log"
run_bounded "$timeout_s" "$run_dir/godot-render.log" "$godot_bin" --headless --path "$stage" --script res://tools/car_visual_lab/render_cosmetic_proof.gd
grep -q '^COSMETIC_PROOF_IMAGES=43$' "$run_dir/godot-render.log"
mkdir -p "$run_dir/proofs"
cp "$stage/evidence/proofs/"*.png "$run_dir/proofs/"
if grep -E '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error' "$run_dir/godot-import.log" "$run_dir/godot-validator.log" "$run_dir/godot-render.log" >"$run_dir/engine-errors.txt"; then
	echo "cosmetic acceptance: engine errors; see $run_dir/engine-errors.txt" >&2
	exit 1
fi
printf 'COSMETIC_ACCEPTANCE_PASS run_dir=%s\n' "$run_dir"
