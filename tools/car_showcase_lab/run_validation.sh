#!/bin/sh
# Frozen-source, private-cache validation and graphical proof for the showcase.
set -u
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$script_dir/../.." && pwd)}
godot_bin=${GODOT_BIN:-godot}
work_root=""
timeout_s=${ROADSTORM_TEST_TIMEOUT:-180}
keep_scratch=0
usage() {
	printf '%s\n' 'Usage: run_validation.sh [--godot <bin>] [--project <dir>] [--work-root <dir-under-work>] [--timeout <seconds>] [--keep-scratch]'
}
die() { echo "car-showcase-lab: $1" >&2; exit 2; }
while [ $# -gt 0 ]; do
	case "$1" in
	--godot) [ $# -ge 2 ] || die "--godot needs a value"; godot_bin=$2; shift 2 ;;
	--godot=*) godot_bin=${1#*=}; shift ;;
	--project) [ $# -ge 2 ] || die "--project needs a value"; project=$2; shift 2 ;;
	--project=*) project=${1#*=}; shift ;;
	--work-root) [ $# -ge 2 ] || die "--work-root needs a value"; work_root=$2; shift 2 ;;
	--work-root=*) work_root=${1#*=}; shift ;;
	--timeout) [ $# -ge 2 ] || die "--timeout needs a value"; timeout_s=$2; shift 2 ;;
	--timeout=*) timeout_s=${1#*=}; shift ;;
	--keep-scratch) keep_scratch=1; shift ;;
	-h | --help) usage; exit 0 ;;
	*) die "unknown option: $1" ;;
	esac
done
case "$timeout_s" in '' | *[!0-9]*) die "--timeout must be positive" ;; esac
[ "$timeout_s" -gt 0 ] || die "--timeout must be positive"
[ -f "$project/project.godot" ] || die "not a project root: $project"
project=$(CDPATH= cd -- "$project" && pwd)
[ -z "$work_root" ] && work_root="$project/work/car_showcase_lab"
case "$work_root" in /*) ;; *) work_root="$project/$work_root" ;; esac
mkdir -p "$work_root" || die "cannot create work root"
work_root=$(CDPATH= cd -- "$work_root" && pwd)
case "$work_root" in "$project/work" | "$project/work"/*) ;; *) die "work root must be under $project/work" ;; esac
run_dir=$(mktemp -d "$work_root/run.XXXXXX") || die "cannot create run directory"
stage="$run_dir/stage"
cleanup() { if [ "$keep_scratch" -eq 0 ]; then rm -rf "$stage"; fi; }
trap cleanup EXIT HUP INT TERM
run_bounded() {
	_limit=$1; _out=$2; shift 2
	"$@" >>"$_out" 2>&1 &
	_pid=$!
	(sleep "$_limit"; kill -TERM "$_pid" 2>/dev/null; sleep 3; kill -KILL "$_pid" 2>/dev/null) >/dev/null 2>&1 &
	_watch=$!
	wait "$_pid" 2>/dev/null; _rc=$?
	kill "$_watch" 2>/dev/null; wait "$_watch" 2>/dev/null
	return "$_rc"
}
PINNED=4.7.2.stable.official.ed1daf0bf
run_bounded 30 "$run_dir/version.log" "$godot_bin" --version || die "cannot execute Godot"
version=$(head -n 1 "$run_dir/version.log")
[ "$version" = "$PINNED" ] || die "expected Godot $PINNED, got $version"
echo "[car-showcase-lab] engine $version"
mkdir -p "$stage/assets/cars" "$stage/scenes" "$stage/src/presentation" "$stage/tools"
cp "$script_dir/lab_project.godot" "$stage/project.godot" || exit 1
cp -R "$project/assets/cars/starter" "$stage/assets/cars/" || exit 1
cp "$project/scenes/car_showcase.tscn" "$stage/scenes/" || exit 1
cp "$project/src/presentation/car_showcase.gd" "$stage/src/presentation/" || exit 1
cp -R "$script_dir" "$stage/tools/car_showcase_lab" || exit 1
find "$stage" -type d \( -name .godot -o -name __pycache__ \) -prune -exec rm -rf {} +
run_bounded "$timeout_s" "$run_dir/import.log" "$godot_bin" --headless --editor --path "$stage" --import || {
	echo "car-showcase-lab: import failed; see $run_dir/import.log" >&2; exit 1; }
run_bounded "$timeout_s" "$run_dir/validator.log" "$godot_bin" --headless --path "$stage" --script res://tools/car_showcase_lab/validate_showcase.gd -- --summary-out=res://summary.json || {
	echo "car-showcase-lab: validation failed; see $run_dir/validator.log" >&2; exit 1; }
cp "$stage/summary.json" "$run_dir/summary.json" || exit 1
set +e
run_bounded 30 "$run_dir/failure-probe.log" "$godot_bin" --headless --path "$stage" --script res://tools/car_showcase_lab/failure_probe.gd
probe_rc=$?
set -e
[ "$probe_rc" -eq 3 ] || { echo "car-showcase-lab: failure probe rc=$probe_rc, expected 3" >&2; exit 1; }
run_bounded "$timeout_s" "$run_dir/proof.log" "$godot_bin" --path "$stage" --script res://tools/car_showcase_lab/render_proof.gd -- --output="$run_dir/proof.png" --layout-out="$run_dir/proof-layout.json" || {
	echo "car-showcase-lab: graphical proof failed; see $run_dir/proof.log" >&2; exit 1; }
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
if grep -E "$error_re" "$run_dir/import.log" "$run_dir/validator.log" "$run_dir/proof.log" >"$run_dir/engine-errors.txt"; then
	echo "car-showcase-lab: engine errors; see $run_dir/engine-errors.txt" >&2; exit 1
fi
if grep -q '^WARNING:' "$run_dir/import.log" "$run_dir/validator.log" "$run_dir/proof.log"; then
	echo "car-showcase-lab: warnings require review; see $run_dir" >&2; exit 1
fi
grep -q '^CHECKS_TOTAL=[0-9][0-9]* CHECKS_FAILED=0$' "$run_dir/validator.log" || die "missing zero-failure summary"
python3 - "$run_dir" <<'PY'
import hashlib
import json
import pathlib
import struct
import sys
run = pathlib.Path(sys.argv[1])
summary = json.loads((run / "summary.json").read_text())
assert summary["pass"] is True and summary["failed"] == 0 and summary["checks"] > 0
assert len(summary["lods"]) == 9
proof = run / "proof.png"
data = proof.read_bytes()
assert data[:8] == b"\x89PNG\r\n\x1a\n"
assert struct.unpack(">II", data[16:24]) == (1600, 900)
assert len(data) > 10000
layout = json.loads((run / "proof-layout.json").read_text())
assert layout["pass"] is True
assert len(layout["labels"]) == 4
assert layout["intersections"] == 0
assert layout["minimum_vertical_gap"] >= 8.0
proof_hash = hashlib.sha256(data).hexdigest()
(run / "result.json").write_text(json.dumps({"pass": True, "engine": "4.7.2.stable.official.ed1daf0bf", "checks": summary["checks"], "failed": 0, "failure_probe_exit": 3, "proof": "proof.png", "proof_size": [1600, 900], "proof_bytes": len(data), "proof_sha256": proof_hash, "telemetry_layout": layout}, indent=2) + "\n")
PY
cp "$run_dir/proof.png" "$work_root/proof.png" || die "cannot copy coordinator proof"
echo "CAR_SHOWCASE_LAB_PASS run_dir=$run_dir"
if [ "$keep_scratch" -eq 0 ]; then cleanup; trap - EXIT HUP INT TERM; fi
