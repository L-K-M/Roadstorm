#!/bin/sh
# Roadstorm Racer! - sliding sparks bounded presentational lab runner.
#
# Builds a private scratch project with a private TMPDIR/cache, runs the
# deterministic contract validator on pinned Godot 4.7.2, runs a deliberate
# failure probe, captures logs, scans for engine errors. Never mutates Git.
# Never overrides HOME or CODEX_HOME. Guarded timeout.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$script_dir/../.." && pwd)}
godot_bin=${GODOT_BIN:-godot}
keep_scratch=0
PINNED="4.7.2.stable.official.ed1daf0bf"

usage() { printf '%s\n' 'Usage: run_validation.sh [--godot BIN] [--keep-scratch]'; }

while [ $# -gt 0 ]; do
	case "$1" in
	--godot) [ $# -ge 2 ] || { usage >&2; exit 2; }; godot_bin=$2; shift 2 ;;
	--keep-scratch) keep_scratch=1; shift ;;
	-h | --help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done

[ -f "$project/project.godot" ] || { printf '%s\n' 'not a project root' >&2; exit 2; }
project=$(CDPATH= cd -- "$project" && pwd)
command -v "$godot_bin" >/dev/null 2>&1 || { printf '%s\n' "Godot binary not found: $godot_bin" >&2; exit 2; }
command -v timeout >/dev/null 2>&1 || { printf '%s\n' "timeout is required" >&2; exit 2; }

work_root="$project/work/sliding_sparks_lab"
mkdir -p "$work_root"
run_dir=$(mktemp -d "$work_root/run.XXXXXX")
stage="$run_dir/stage"
logs="$run_dir/logs"
mkdir -p "$stage/src/simulation" "$stage/src/presentation" "$stage/assets/cars/starter" \
	"$stage/tools/sliding_sparks_lab" "$stage/tools/cosmetic_damage_visual_lab" \
	"$stage/tools/cosmetic_damage_lab" "$logs" \
	"$run_dir/tmp" "$run_dir/xdg-cache" "$run_dir/xdg-config" "$run_dir/xdg-data"

# Private TMPDIR/cache. Never override HOME or CODEX_HOME.
TMPDIR="$run_dir/tmp"
XDG_CACHE_HOME="$run_dir/xdg-cache"
XDG_CONFIG_HOME="$run_dir/xdg-config"
XDG_DATA_HOME="$run_dir/xdg-data"
export TMPDIR XDG_CACHE_HOME XDG_CONFIG_HOME XDG_DATA_HOME

cleanup() { if [ "$keep_scratch" -eq 0 ]; then rm -rf "$stage" "$run_dir/tmp" "$run_dir/xdg-cache" "$run_dir/xdg-config" "$run_dir/xdg-data"; fi; }
trap cleanup EXIT
trap 'exit 130' HUP INT TERM

run_bounded() {
	_limit=$1; _out=$2; shift 2
	timeout -k 5 "$_limit" "$@" >"$_out" 2>&1
}

cp "$script_dir/lab_project.godot" "$stage/project.godot"
cp "$project/src/simulation/impact_event.gd" "$stage/src/simulation/impact_event.gd"
cp "$project/src/presentation/cosmetic_damage_state.gd" "$stage/src/presentation/cosmetic_damage_state.gd"
cp "$project/src/presentation/cosmetic_damage_controller.gd" "$stage/src/presentation/cosmetic_damage_controller.gd"
cp "$project/src/presentation/cosmetic_surface_sampler.gd" "$project/src/presentation/jolt_cosmetic_surface_sampler.gd" "$stage/src/presentation/"
cp "$project/src/presentation/sliding_spark_pool.gd" "$stage/src/presentation/sliding_spark_pool.gd"
cp "$project/src/presentation/car_livery.gd" "$stage/src/presentation/car_livery.gd"
cp -R "$project/assets/cars/cosmetic_prep" "$stage/assets/cars/cosmetic_prep"
cp -R "$project/assets/cars/starter/comet" "$stage/assets/cars/starter/comet"
cp "$script_dir/sliding_sparks_lab_checks.gd" "$script_dir/validate_sliding_sparks_lab.gd" "$script_dir/failure_probe.gd" "$stage/tools/sliding_sparks_lab/"
cp "$project/tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_support.gd" "$stage/tools/cosmetic_damage_visual_lab/"

status=0

run_bounded 30 "$logs/version.log" "$godot_bin" --headless --version || status=1
if ! grep -q "^$PINNED\$" "$logs/version.log"; then printf '%s\n' 'pinned Godot version mismatch' >&2; status=1; fi

if ! run_bounded 180 "$logs/import.log" "$godot_bin" --headless --path "$stage" --import; then printf '%s\n' 'headless import failed' >&2; status=1; fi

# Actual process exit check (guarded timeout returns nonzero on timeout too).
set +e
run_bounded 120 "$logs/validator.log" "$godot_bin" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/sliding_sparks_lab/validate_sliding_sparks_lab.gd -- --summary-out="$run_dir/summary.json"
validator_rc=$?
set -e
printf 'validator_rc=%s\n' "$validator_rc"
if [ "$validator_rc" -ne 0 ]; then printf '%s\n' 'sliding sparks validator failed' >&2; status=1; fi
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL' "$logs/validator.log"; then
	printf '%s\n' 'validator log not clean' >&2; status=1
fi
if ! grep -q 'CHECKS_FAILED=0' "$logs/validator.log"; then printf '%s\n' 'validator did not report CHECKS_FAILED=0' >&2; status=1; fi

if [ -f "$run_dir/summary.json" ]; then
	python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["pass"] is True and d["checks_failed"]==0 and d["cases"]>=8' "$run_dir/summary.json" || status=1
else
	status=1
fi

# Deliberate failure probe (nonzero exit expected).
set +e
run_bounded 60 "$logs/failure-probe.log" "$godot_bin" --headless --fixed-fps 60 --path "$stage" --script res://tools/sliding_sparks_lab/failure_probe.gd
probe_rc=$?
set -e
[ "$probe_rc" -ne 0 ] || { printf '%s\n' 'failure probe exited 0' >&2; status=1; }

# Engine log scan.
: >"$logs/engine-errors.txt"
for log in "$logs/import.log" "$logs/validator.log" "$logs/failure-probe.log"; do
	[ -f "$log" ] || continue
	grep -E 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL|ObjectDB instances were leaked|Leaked instance:' "$log" >>"$logs/engine-errors.txt" || true
done
if [ -s "$logs/engine-errors.txt" ]; then printf '%s\n' 'engine errors found' >&2; status=1; fi

printf 'SLIDING_SPARKS_LOGS %s\n' "$logs"
if [ "$status" -eq 0 ]; then printf 'SLIDING_SPARKS_ACCEPTANCE_PASS run_dir=%s\n' "$run_dir"; else printf 'SLIDING_SPARKS_ACCEPTANCE_FAIL run_dir=%s\n' "$run_dir" >&2; fi
exit "$status"
