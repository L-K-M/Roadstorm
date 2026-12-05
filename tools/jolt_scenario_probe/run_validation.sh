#!/bin/sh
# Opt-in bounded diagnostic. Freezes the selected project; never edits source/Git.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
OUTPUT_DIR=${ROADSTORM_SCENARIO_OUTPUT:-}
STAGE_ROOT=${ROADSTORM_STAGE_ROOT:-}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-90}
PIN=4.7.2.stable.official.ed1daf0bf
CONTROL=""
usage() { printf '%s\n' 'Usage: run_validation.sh [--project DIR] [--godot BIN] [--output-dir NEW_DIR] [--stage-root PRIVATE_DIR] [--timeout SECONDS] [--control trust-logical-only]'; }
while [ $# -gt 0 ]; do
	case "$1" in
	--project) [ $# -ge 2 ] || { usage >&2; exit 2; }; PROJECT=$2; shift 2 ;;
	--godot) [ $# -ge 2 ] || { usage >&2; exit 2; }; GODOT_BIN=$2; shift 2 ;;
	--output-dir) [ $# -ge 2 ] || { usage >&2; exit 2; }; OUTPUT_DIR=$2; shift 2 ;;
	--stage-root) [ $# -ge 2 ] || { usage >&2; exit 2; }; STAGE_ROOT=$2; shift 2 ;;
	--timeout) [ $# -ge 2 ] || { usage >&2; exit 2; }; TIMEOUT_S=$2; shift 2 ;;
	--control) [ $# -ge 2 ] || { usage >&2; exit 2; }; CONTROL=$2; shift 2 ;;
	-h|--help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done
case "$TIMEOUT_S" in ''|*[!0-9]*) usage >&2; exit 2 ;; esac
[ "$TIMEOUT_S" -gt 0 ] || exit 2
[ "$CONTROL" = "" ] || [ "$CONTROL" = "trust-logical-only" ] || { usage >&2; exit 2; }
# Resolve selected project only after argument parsing. Physical paths prevent
# symlink aliases from bypassing the containment checks below.
PROJECT=$(CDPATH= cd -P -- "$PROJECT" 2>/dev/null && pwd) || { echo 'not a project root' >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
TASK_DIR=$(CDPATH= cd -P -- "$PROJECT/.." && pwd)
[ -n "$STAGE_ROOT" ] || { echo 'explicit --stage-root (private scratch parent) required' >&2; exit 2; }
[ -n "$OUTPUT_DIR" ] || OUTPUT_DIR="$TASK_DIR/evidence/jolt_scenario_probe"
[ -x "$GODOT_BIN" ] || command -v "$GODOT_BIN" >/dev/null 2>&1 || { echo "Godot not executable: $GODOT_BIN" >&2; exit 2; }
# canonicalize may leave a nonexistent final component, but resolves all parents.
canonicalize() {
	python3 - "$1" <<'PY'
import pathlib, sys
print(pathlib.Path(sys.argv[1]).expanduser().resolve())
PY
}
safe_private_path() {
	resolved=$(canonicalize "$1") || return 1
	case "$resolved" in "$TASK_DIR"/*) ;; *) echo "path must be inside selected task: $1" >&2; return 1 ;; esac
	case "$resolved" in "$PROJECT"|"$PROJECT"/*) echo "path must be outside source checkout: $1" >&2; return 1 ;; esac
	printf '%s\n' "$resolved"
}
OUTPUT_DIR=$(safe_private_path "$OUTPUT_DIR") || exit 2
STAGE_ROOT=$(safe_private_path "$STAGE_ROOT") || exit 2
# Refuse overwrite, including symlinked or previously partial evidence.
[ ! -e "$OUTPUT_DIR" ] && [ ! -L "$OUTPUT_DIR" ] || { echo "output already exists; choose a new evidence directory: $OUTPUT_DIR" >&2; exit 2; }
mkdir -p "$STAGE_ROOT" || exit 2
[ -d "$STAGE_ROOT" ] && [ -w "$STAGE_ROOT" ] || exit 2
: "${TMPDIR:?provided private TMPDIR required}"
: "${XDG_CACHE_HOME:?provided private XDG_CACHE_HOME required}"
: "${XDG_DATA_HOME:?provided private XDG_DATA_HOME required}"
: "${XDG_CONFIG_HOME:?provided private XDG_CONFIG_HOME required}"
TMPDIR=$(safe_private_path "$TMPDIR") || exit 2
XDG_CACHE_HOME=$(safe_private_path "$XDG_CACHE_HOME") || exit 2
XDG_DATA_HOME=$(safe_private_path "$XDG_DATA_HOME") || exit 2
XDG_CONFIG_HOME=$(safe_private_path "$XDG_CONFIG_HOME") || exit 2
for private_dir in "$TMPDIR" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME"; do
	mkdir -p "$private_dir" || exit 2
done
export TMPDIR XDG_CACHE_HOME XDG_DATA_HOME XDG_CONFIG_HOME
umask 077
# mkdir is atomic: a concurrent second runner cannot claim the same evidence.
mkdir "$OUTPUT_DIR" || exit 2
stage=$(mktemp -d "$STAGE_ROOT/jolt-scenario-probe.XXXXXX") || { rmdir "$OUTPUT_DIR"; exit 2; }
LOG=$OUTPUT_DIR/run.log
SUMMARY=$OUTPUT_DIR/summary.json
: >"$LOG"
active_pid=
cleanup() { rm -rf "$stage"; }
stop_on_signal() {
	trap - HUP INT TERM
	if [ -n "$active_pid" ]; then
		group=$(ps -o pgid= -p "$active_pid" 2>/dev/null | tr -d '[:space:]')
		if [ "$group" = "$active_pid" ]; then
			kill -TERM -- "-$active_pid" 2>/dev/null || :
			sleep 1
			kill -KILL -- "-$active_pid" 2>/dev/null || :
		else
			kill -TERM "$active_pid" 2>/dev/null || :
		fi
		wait "$active_pid" 2>/dev/null || :
	fi
	exit "$1"
}
trap cleanup EXIT
trap 'stop_on_signal 129' HUP
trap 'stop_on_signal 130' INT
trap 'stop_on_signal 143' TERM
fatal() { echo "$*" >>"$LOG"; echo "$*" >&2; exit 1; }
run_bounded() {
	log=$1; shift
	env TMPDIR="$TMPDIR" XDG_CACHE_HOME="$XDG_CACHE_HOME" \
	XDG_DATA_HOME="$XDG_DATA_HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" \
	timeout -k 5 "$TIMEOUT_S" "$@" >>"$log" 2>&1 &
	active_pid=$!
	result=0
	wait "$active_pid" || result=$?
	active_pid=
	return "$result"
}
# Freeze the selected project, then overlay this exact probe invocation. No Git
# identity is asserted: hashes bind the actual frozen bytes, including this tool.
# Exclude mutable, ignored, or repository-internal data from the source freeze.
# The selected project may be a shared checkout with active work under work/.
tar -C "$PROJECT" --exclude=./.git --exclude=.godot --exclude=./work \
    --exclude=./.commandcode --exclude=./commandcode \
    --exclude=./tools/ci/out --exclude=./build --exclude=./dist --exclude=./saves \
    --exclude=./captures/tmp --exclude=./.env --exclude='./.env.*' \
    --exclude=__pycache__ --exclude='*.pyc' --exclude='*.pyo' --exclude='*.pyd' \
    --exclude=.DS_Store --exclude=.idea --exclude=.vscode --exclude=local.properties \
    --exclude='*.p12' --exclude='*.p8' --exclude='*.pem' --exclude='*.keystore' \
    --exclude=./tools/learning_pilot/artifacts/style-eval/roadstormer_policy.gd \
    -cf "$stage/source.tar" . || fatal 'source freeze failed'
mkdir "$stage/src" || fatal 'stage setup failed'
tar -xf "$stage/source.tar" -C "$stage/src" || fatal 'source extraction failed'
mkdir -p "$stage/src/tools/jolt_scenario_probe" || fatal 'probe stage failed'
cp "$SCRIPT_DIR"/* "$stage/src/tools/jolt_scenario_probe/" || fatal 'probe copy failed'
find "$stage/src" -type d -name .godot -prune -exec rm -rf {} +
# No hard-coded commit or candidate hashes: record every frozen production and
# probe input actually used. JoltTrainingHost is NOT loaded by this probe.
(
	cd "$stage/src" || exit 2
	shasum -a 256 project.godot src/race/race_jolt_backend.gd src/race/race_simulation.gd \
	src/learning/race_training_bridge.gd src/race/race_route_motion.gd \
	src/course/road_source.gd src/course/road_arc_sampler.gd src/course/road_transport_frame.gd \
	src/course/course_progress.gd src/course/course_scene_baker.gd src/course/course_scene_instance.gd \
	content/courses/riviera_run.json content/cars/starter/sparrow.json content/cars/starter/comet.json \
	content/cars/starter/slidewinder.json tools/learning_eval_lab/learning_eval_lab.gd \
	tools/learning_pilot/bridge_transport.gd tools/learning_bridge_lab/learning_bridge_fixture.gd \
	tools/jolt_scenario_probe/*
) >"$OUTPUT_DIR/source-sha256.txt" || fatal 'source hashing failed'
{
	echo "selected_project=$PROJECT"
	echo "source_archive_sha256=$(shasum -a 256 "$stage/source.tar" | awk '{print $1}')"
	echo "engine_pin=$PIN"
	echo "output_dir=$OUTPUT_DIR"
	echo "stage_root=$STAGE_ROOT"
	echo "tmpdir=$TMPDIR"
	echo "xdg_cache_home=$XDG_CACHE_HOME"
	echo "xdg_data_home=$XDG_DATA_HOME"
	echo "xdg_config_home=$XDG_CONFIG_HOME"
	echo "timeout_seconds=$TIMEOUT_S"
	echo "control=${CONTROL:-positive}"
	echo "source_identity=frozen content hashes only; no runtime commit claim"
	echo "jolt_training_host_used=false"
} >"$OUTPUT_DIR/environment.txt"
: >"$stage/version.log"
run_bounded "$stage/version.log" "$GODOT_BIN" --version || fatal 'engine version command failed/timed out'
# Exact equality, including whitespace and the single trailing newline emitted
# by Godot. Command substitution removes newlines, so compare bytes to a fixture.
printf '%s\n' "$PIN" >"$stage/expected-version.txt"
cmp -s "$stage/version.log" "$stage/expected-version.txt" || fatal 'engine pin mismatch (exact version output required)'
echo "[jolt-scenario-probe] pinned engine $PIN"
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Parse Error|^Failed to load script'
: >"$stage/import.log"
run_bounded "$stage/import.log" "$GODOT_BIN" --headless --path "$stage/src" --import || fatal 'import failed/timed out'
if grep -nE "$error_re" "$stage/import.log" >>"$LOG"; then fatal 'typed/script/engine errors during import'; fi
status=0
set --
[ -z "$CONTROL" ] || set -- "--control=$CONTROL"
: >"$stage/validate.log"
run_bounded "$stage/validate.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
	--script res://tools/jolt_scenario_probe/validate_jolt_scenario_probe.gd -- "$@"
rc=$?
# Only the positive mode maps validator failure to overall failure here. The
# deliberate control has the opposite contract, checked in detail below.
if [ -z "$CONTROL" ] && [ "$rc" -ne 0 ]; then status=1; fi
if grep -nE "$error_re" "$stage/validate.log" >>"$LOG"; then status=1; fi
count=$(grep -c '^JOLT_SCENARIO_SUMMARY ' "$stage/validate.log" || true)
[ "$count" -eq 1 ] || { echo 'missing or duplicate validator summary' >>"$LOG"; status=1; }
summary=$(grep '^JOLT_SCENARIO_SUMMARY ' "$stage/validate.log" | tail -n 1)
printf '%s\n' "${summary#JOLT_SCENARIO_SUMMARY }" >"$SUMMARY"
if ! python3 - "$SUMMARY" "$CONTROL" "$rc" >>"$LOG" 2>&1 <<'PY'
import json, sys
p, control, rc = sys.argv[1:]
with open(p) as f: s = json.load(f)
assert len(s.get("cases", [])) == 4, "expected four real eight-car cases"
assert all(len(c.get("motion", {}).get("movement_m", {})) == 8 for c in s["cases"]), "missing per-body motion"
if not control:
    assert int(rc) == 0, "positive validator exit must be 0"
    assert s.get("pass") is True and s.get("failed") == 0, "positive summary must pass"
else:
    assert int(rc) == 1, "negative control exit must be exactly 1 (not malfunction/timeout)"
    assert s.get("pass") is False, "negative control summary must fail"
    expected = {f"{n}: actual production body pose does not match requested corridor-edge pose"
                for n in ("off_line_after_body_setup", "off_line_repeat")}
    expected |= {f"{n}: observed body is at the clamped road hull-center bound"
                 for n in ("off_line_after_body_setup", "off_line_repeat")}
    assert set(s.get("failures", [])) == expected and len(s["failures"]) == 4, "wrong control failures"
PY
then status=1; fi
cat "$stage/version.log" "$stage/import.log" "$stage/validate.log" >>"$LOG"
printf '%s\n' "$summary"
if [ "$status" -eq 0 ]; then
	if [ -z "$CONTROL" ]; then
		echo '[jolt-scenario-probe] PASS (diagnostic assertions only; no production fix/training)'
	else
		echo '[jolt-scenario-probe] EXPECTED CONTROL FAILURE (validator exit 1; intended assertions only)'
	fi
else
	echo '[jolt-scenario-probe] FAIL (runner/validation error)' >&2
fi
exit "$status"
