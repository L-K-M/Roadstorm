#!/bin/sh
# Frozen-source, private-cache runner for the isolated body-only paint slice.
#
# Usage:
#   tools/car_livery_lab/run_validation.sh [--godot <bin>] [--project <dir>]
#       [--work-root <dir-under-work>] [--timeout <seconds>] [--keep-scratch]

set -u

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$script_dir/../.." && pwd)}
godot_bin=${GODOT_BIN:-godot}
work_root=""
timeout_s=${ROADSTORM_TEST_TIMEOUT:-180}
keep_scratch=0

usage() {
	cat <<'EOF'
Usage: run_validation.sh [--godot <bin>] [--project <dir>]
                       [--work-root <dir-under-work>] [--timeout <seconds>]
                       [--keep-scratch]

Imports the real starter OBJ LOD0-2 files in a private Godot cache, checks
body-only material copies across instances, audits authored contrast,
and requires the deliberate atomic-refusal probe to exit 3.
EOF
}

die_usage() {
	echo "car-livery-lab: $1" >&2
	usage >&2
	exit 2
}

while [ $# -gt 0 ]; do
	case "$1" in
	--godot)
		[ $# -ge 2 ] || die_usage "--godot needs a value"
		godot_bin=$2
		shift 2
		;;
	--godot=*)
		godot_bin=${1#*=}
		shift
		;;
	--project)
		[ $# -ge 2 ] || die_usage "--project needs a value"
		project=$2
		shift 2
		;;
	--project=*)
		project=${1#*=}
		shift
		;;
	--work-root)
		[ $# -ge 2 ] || die_usage "--work-root needs a value"
		work_root=$2
		shift 2
		;;
	--work-root=*)
		work_root=${1#*=}
		shift
		;;
	--timeout)
		[ $# -ge 2 ] || die_usage "--timeout needs a value"
		timeout_s=$2
		shift 2
		;;
	--timeout=*)
		timeout_s=${1#*=}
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
		die_usage "unknown option: $1"
		;;
	esac
done

case "$timeout_s" in
'' | *[!0-9]*)
	die_usage "--timeout must be a positive integer"
	;;
esac
[ "$timeout_s" -gt 0 ] || die_usage "--timeout must be positive"
[ -f "$project/project.godot" ] || die_usage "not a project root: $project"
project=$(CDPATH= cd -- "$project" && pwd)
if [ ! -x "$godot_bin" ] && ! command -v "$godot_bin" >/dev/null 2>&1; then
	die_usage "Godot binary not found: $godot_bin"
fi
if [ -z "$work_root" ]; then
	work_root="$project/work/car_livery_lab"
fi
case "$work_root" in
/*) ;;
*) work_root="$project/$work_root" ;;
esac
mkdir -p "$work_root" || die_usage "cannot create work root: $work_root"
work_root=$(CDPATH= cd -- "$work_root" && pwd)
case "$work_root" in
"$project/work" | "$project/work"/*) ;;
*) die_usage "--work-root must resolve under $project/work" ;;
esac

run_dir=$(mktemp -d "$work_root/run.XXXXXX") || die_usage "cannot create run directory"
stage="$run_dir/stage"
mkdir -p "$stage/assets/cars" "$stage/content/courses" "$stage/tools" || die_usage "cannot create stage"

cleanup() {
	if [ "$keep_scratch" -eq 0 ] && [ -d "$stage" ]; then
		rm -rf "$stage"
	fi
}
trap cleanup EXIT HUP INT TERM

run_bounded() {
	_limit=$1
	_out=$2
	shift 2
	"$@" >>"$_out" 2>&1 &
	_pid=$!
	(
		sleep "$_limit" 2>/dev/null
		kill -TERM "$_pid" 2>/dev/null
		sleep 3 2>/dev/null
		kill -KILL "$_pid" 2>/dev/null
	) >/dev/null 2>&1 &
	_watch=$!
	wait "$_pid" 2>/dev/null
	_rc=$?
	kill "$_watch" 2>/dev/null
	wait "$_watch" 2>/dev/null
	return "$_rc"
}

PINNED="4.7.2.stable.official.ed1daf0bf"
version_log="$run_dir/version.log"
run_bounded 30 "$version_log" "$godot_bin" --version || {
	echo "car-livery-lab: cannot execute Godot" >&2
	exit 2
}
observed_version=$(head -n 1 "$version_log")
if [ "$observed_version" != "$PINNED" ]; then
	echo "car-livery-lab: expected Godot v$PINNED, got: $observed_version" >&2
	exit 2
fi
echo "[car-livery-lab] engine $observed_version"

cp "$script_dir/lab_project.godot" "$stage/project.godot" || exit 1
cp -R "$project/src" "$stage/src" || exit 1
cp -R "$project/assets/cars/starter" "$stage/assets/cars/starter" || exit 1
cp -R "$project/content/courses/palettes" "$stage/content/courses/palettes" || exit 1
cp -R "$script_dir" "$stage/tools/car_livery_lab" || exit 1
find "$stage" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
find "$stage" -type d -name __pycache__ -prune -exec rm -rf {} + 2>/dev/null

import_log="$run_dir/import.log"
main_log="$run_dir/validator.log"
probe_log="$run_dir/failure-probe.log"
run_bounded "$timeout_s" "$import_log" "$godot_bin" --headless --path "$stage" --import || {
	echo "car-livery-lab: Godot import failed; see $import_log" >&2
	exit 1
}
run_bounded "$timeout_s" "$main_log" "$godot_bin" --headless --path "$stage" --script res://tools/car_livery_lab/validate_car_livery.gd -- --summary-out "$run_dir/summary.json" || {
	echo "car-livery-lab: validator failed; see $main_log" >&2
	exit 1
}

set +e
run_bounded 30 "$probe_log" "$godot_bin" --headless --path "$stage" --script res://tools/car_livery_lab/failure_probe.gd
probe_rc=$?
set -e
if [ "$probe_rc" -ne 3 ]; then
	echo "car-livery-lab: failure probe exited $probe_rc instead of 3; see $probe_log" >&2
	exit 1
fi

error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
if grep -E "$error_re" "$import_log" "$main_log" "$probe_log" >"$run_dir/engine-errors.txt"; then
	echo "car-livery-lab: engine errors found; see $run_dir/engine-errors.txt" >&2
	exit 1
fi
if ! grep -q '^CHECKS_TOTAL=[0-9][0-9]* CHECKS_FAILED=0$' "$main_log"; then
	echo "car-livery-lab: validator did not report zero failed checks" >&2
	exit 1
fi
if ! grep -q '^FAILURE_PROBE_PASS expected_refusals=6 atomic=true$' "$probe_log"; then
	echo "car-livery-lab: failure probe did not report expected refusals" >&2
	exit 1
fi
python3 - "$run_dir/summary.json" <<'PY'
import json
import pathlib
import sys
summary = json.loads(pathlib.Path(sys.argv[1]).read_text())
assert summary["implementation_pass"] is True
assert summary["checks_failed"] == 0
assert summary["checks"] > 0
gate = summary["contrast_gate"]
assert gate["requested_contrast"] == 3.0
assert gate["pass"] is True
assert gate["status"] == "pass"
assert gate["observed_minimum_contrast"] >= 3.0
print(
    "[car-livery-lab] summary checks={checks} failed={checks_failed} "
    "contrast_gate={status} minimum={minimum:.6f}".format(
        checks=summary["checks"],
        checks_failed=summary["checks_failed"],
        status=gate["status"],
        minimum=gate["observed_minimum_contrast"],
    )
)
PY

echo "CAR_LIVERY_LAB_PASS run_dir=$run_dir"
if [ "$keep_scratch" -eq 0 ]; then
	cleanup
	trap - EXIT HUP INT TERM
	if [ -d "$stage" ]; then
		echo "car-livery-lab: scratch cleanup failed" >&2
		exit 1
	fi
fi
exit 0
