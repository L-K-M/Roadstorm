#!/usr/bin/env bash
# Real pinned-Godot/Jolt preparation validator. Never changes HOME or Git.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
OUTPUT_DIR=${ROADSTORM_PREPARATION_OUTPUT:-}
STAGE_ROOT=${ROADSTORM_STAGE_ROOT:-}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-120}
PIN=4.7.2.stable.official.ed1daf0bf
usage() { printf '%s\n' 'Usage: run_validation.sh [--project DIR] [--godot BIN] [--output-dir NEW_DIR] [--stage-root PRIVATE_DIR] [--timeout SECONDS]'; }
while [ $# -gt 0 ]; do
	case "$1" in
	--project) [ $# -ge 2 ] || { usage >&2; exit 2; }; PROJECT=$2; shift 2 ;;
	--godot) [ $# -ge 2 ] || { usage >&2; exit 2; }; GODOT_BIN=$2; shift 2 ;;
	--output-dir) [ $# -ge 2 ] || { usage >&2; exit 2; }; OUTPUT_DIR=$2; shift 2 ;;
	--stage-root) [ $# -ge 2 ] || { usage >&2; exit 2; }; STAGE_ROOT=$2; shift 2 ;;
	--timeout) [ $# -ge 2 ] || { usage >&2; exit 2; }; TIMEOUT_S=$2; shift 2 ;;
	-h|--help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done
case "$TIMEOUT_S" in ''|*[!0-9]*) usage >&2; exit 2 ;; esac
[ "$TIMEOUT_S" -gt 0 ] || exit 2
PROJECT=$(CDPATH= cd -P -- "$PROJECT" 2>/dev/null && pwd) || { echo 'not a project root' >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
TASK_DIR=$(CDPATH= cd -P -- "$PROJECT/.." && pwd)
[ -n "$OUTPUT_DIR" ] || { echo 'explicit --output-dir required' >&2; exit 2; }
[ -n "$STAGE_ROOT" ] || { echo 'explicit --stage-root required' >&2; exit 2; }
[ -x "$GODOT_BIN" ] || command -v "$GODOT_BIN" >/dev/null 2>&1 || { echo "Godot not executable: $GODOT_BIN" >&2; exit 2; }
canonicalize() { python3 - "$1" <<'PY'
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
[ ! -e "$OUTPUT_DIR" ] && [ ! -L "$OUTPUT_DIR" ] || { echo "output already exists: $OUTPUT_DIR" >&2; exit 2; }
: "${TMPDIR:?provided private TMPDIR required}"
: "${XDG_CACHE_HOME:?provided private XDG_CACHE_HOME required}"
: "${XDG_DATA_HOME:?provided private XDG_DATA_HOME required}"
: "${XDG_CONFIG_HOME:?provided private XDG_CONFIG_HOME required}"
TMPDIR=$(safe_private_path "$TMPDIR") || exit 2
XDG_CACHE_HOME=$(safe_private_path "$XDG_CACHE_HOME") || exit 2
XDG_DATA_HOME=$(safe_private_path "$XDG_DATA_HOME") || exit 2
XDG_CONFIG_HOME=$(safe_private_path "$XDG_CONFIG_HOME") || exit 2
export TMPDIR XDG_CACHE_HOME XDG_DATA_HOME XDG_CONFIG_HOME
umask 077
mkdir -p "$STAGE_ROOT" || exit 2
mkdir "$OUTPUT_DIR" || exit 2
stage=$(mktemp -d "$STAGE_ROOT/jolt-host-preparation.XXXXXX") || { rmdir "$OUTPUT_DIR"; exit 2; }
LOG=$OUTPUT_DIR/run.log
: >"$LOG"
control_fifo=$stage/control
supervisor_pid=
launch_critical=0
pending_signal=
pending_exit=0
cleanup() {
	exec 3>&-
	rm -f -- "$control_fifo"
	rm -rf "$stage"
}
on_signal() {
	trap '' HUP INT TERM
	case "$1" in
	HUP) printf 'H' >&3 || : ;;
	INT) printf 'I' >&3 || : ;;
	TERM) printf 'T' >&3 || : ;;
	esac
	if [ -n "$supervisor_pid" ]; then
		wait "$supervisor_pid" 2>/dev/null || :
		supervisor_pid=
	fi
	exit "$2"
}
defer_signal() {
	if [ "$launch_critical" -eq 1 ]; then
		# The async command exists but $! is not stored yet. Defer rather
		# than guessing a PID; replay immediately after saving the handle.
		if [ -z "$pending_signal" ]; then
			pending_signal=$1; pending_exit=$2
		fi
		return 0
	fi
	on_signal "$1" "$2"
}
finish_pending_signal() {
	if [ -n "$pending_signal" ]; then
		on_signal "$pending_signal" "$pending_exit"
	fi
}
trap cleanup EXIT
trap 'defer_signal HUP 129' HUP
trap 'defer_signal INT 130' INT
trap 'defer_signal TERM 143' TERM
fatal() { echo "$*" >>"$LOG"; echo "$*" >&2; exit 1; }
run_bounded() {
	name=$1; output=$2; shift 2
	env_root="$stage/env/$name"
	mkdir -p "$env_root/tmp" "$env_root/cache" "$env_root/data" "$env_root/config" || return 2
	rm -f -- "$control_fifo"
	mkfifo "$control_fifo" || return 2
	exec 3<>"$control_fifo" || return 2
	launch_critical=1
	env TMPDIR="$env_root/tmp" XDG_CACHE_HOME="$env_root/cache" \
	XDG_DATA_HOME="$env_root/data" XDG_CONFIG_HOME="$env_root/config" \
	python3 "$SCRIPT_DIR/supervised_run.py" --timeout "$TIMEOUT_S" \
	--control-fd 3 "$@" >"$output" 2>&1 &
	supervisor_pid=$!
	launch_critical=0
	finish_pending_signal
	result=0
	wait "$supervisor_pid" || result=$?
	supervisor_pid=
	exec 3>&-
	rm -f -- "$control_fifo"
	return "$result"
}
append_log() { cat "$1" >>"$LOG"; }
# Freeze actual selected bytes; no commit identity is asserted.
tar -C "$PROJECT" --exclude=./.git --exclude=.godot --exclude=./work \
	--exclude=./.commandcode --exclude=./commandcode --exclude=./build --exclude=./dist \
	--exclude=./tools/ci/out --exclude=./saves --exclude=./captures/tmp --exclude=./.env \
	--exclude='./.env.*' --exclude=__pycache__ --exclude='*.pyc' --exclude='*.pyo' \
	--exclude=.DS_Store --exclude=.idea --exclude=.vscode -cf "$stage/source.tar" . || fatal 'source freeze failed'
mkdir "$stage/src" || fatal 'stage setup failed'
tar -xf "$stage/source.tar" -C "$stage/src" || fatal 'source extraction failed'
find "$stage/src" -type d -name .godot -prune -exec rm -rf {} + || fatal 'cache cleanup failed'
(
	cd "$stage/src" || exit 2
	shasum -a 256 project.godot src/learning/jolt_training_host.gd src/learning/race_training_bridge.gd \
	src/race/race_jolt_backend.gd src/race/race_simulation.gd src/race/race_route_motion.gd \
	src/course/road_source.gd src/course/road_arc_sampler.gd src/course/road_transport_frame.gd \
	src/course/course_progress.gd src/course/course_scene_baker.gd src/course/course_scene_instance.gd \
	content/courses/riviera_run.json content/cars/starter/sparrow.json content/cars/starter/comet.json \
	content/cars/starter/slidewinder.json tools/learning_eval_lab/learning_eval_lab.gd \
	tools/learning_pilot/bridge_transport.gd tools/jolt_training_host_lab/validate_jolt_training_host.gd \
	tools/jolt_host_preparation_lab/*
) >"$OUTPUT_DIR/source-sha256.txt" || fatal 'source hashing failed'
{
	echo "selected_project=$PROJECT"
	echo "source_archive_sha256=$(shasum -a 256 "$stage/source.tar" | awk '{print $1}')"
	echo "engine_pin=$PIN"
	echo "output_dir=$OUTPUT_DIR"
	echo "stage_root=$STAGE_ROOT"
	echo "inherited_tmpdir=$TMPDIR"
	echo "inherited_xdg_cache_home=$XDG_CACHE_HOME"
	echo "inherited_xdg_data_home=$XDG_DATA_HOME"
	echo "inherited_xdg_config_home=$XDG_CONFIG_HOME"
	echo "subprocess_env=private TMPDIR/XDG directories under stage/env; HOME unchanged and not used as identity"
	echo "timeout_seconds=$TIMEOUT_S"
	echo "source_identity=frozen content hashes only; no runtime commit claim"
} >"$OUTPUT_DIR/environment.txt"
run_bounded version "$stage/version.log" "$GODOT_BIN" --version || fatal 'engine version failed/timed out'
append_log "$stage/version.log"
printf '%s\n' "$PIN" >"$stage/expected-version.txt"
cmp -s "$stage/version.log" "$stage/expected-version.txt" || fatal 'engine pin mismatch'
echo "[jolt-host-preparation] pinned engine $PIN"
run_bounded import "$stage/import.log" "$GODOT_BIN" --headless --path "$stage/src" --import || fatal 'import failed/timed out'
append_log "$stage/import.log"
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Parse Error|^Failed to load script'
if grep -nE "$error_re" "$stage/import.log" >>"$LOG"; then fatal 'engine/script errors during import'; fi
status=0
run_mode() {
	mode=$1; control=$2; summary=$3
	set --
	[ -z "$control" ] || set -- "--control=$control"
	run_bounded "$mode" "$stage/$mode.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
		--script res://tools/jolt_host_preparation_lab/validate_jolt_host_preparation.gd -- "$@"
	rc=$?
	append_log "$stage/$mode.log"
	if grep -nE "$error_re" "$stage/$mode.log" >>"$LOG"; then status=1; fi
	[ "$(grep -c '^JOLT_PREPARATION_SUMMARY ' "$stage/$mode.log")" -eq 1 ] || status=1
	if ! python3 - "$stage/$mode.log" "$summary" "$mode" "$rc" "$control" <<'PY'
import json, sys
log_path, summary_path, mode, rc, control = sys.argv[1:]
lines = [line for line in open(log_path, errors="replace") if line.startswith("JOLT_PREPARATION_SUMMARY ")]
assert len(lines) == 1, "expected exactly one summary"
s = json.loads(lines[0].split(" ", 1)[1])
with open(summary_path, "w") as f:
    json.dump(s, f, indent=2, sort_keys=True)
    f.write("\n")
assert s.get("control") == control, "summary control does not match requested mode"
assert s.get("deliberate_violation") is bool(control), "summary control marker is incorrect"
if not control or control == "pending-actual-body":
    # This control perturbs a real pending body and succeeds only when the
    # host refuses the resulting mismatch; its assertions should all pass.
    assert int(rc) == 0 and s.get("pass") is True and s.get("failed") == 0, "positive mode failed"
else:
    expected = ("all eight actual planar anchors match requested logical poses within 0.01 m planar tolerance"
                if control == "changed-actual-body" else
                "negative control: off-line preparation was not refused")
    assert int(rc) == 1 and s.get("pass") is False, "negative control must exit 1 and fail"
    assert s.get("failures") == [expected], "wrong negative-control failures: %r" % (s.get("failures"),)
PY
	then status=1; fi
	printf '%s\n' "--- $mode ---"
	grep '^JOLT_PREPARATION_SUMMARY ' "$stage/$mode.log" || true
}
run_mode positive "" "$OUTPUT_DIR/positive-summary.json"
run_mode changed-actual-body changed-actual-body "$OUTPUT_DIR/changed-actual-body-summary.json"
run_mode accept-off-line accept-off-line "$OUTPUT_DIR/accept-off-line-summary.json"
run_mode pending-actual-body pending-actual-body "$OUTPUT_DIR/pending-actual-body-summary.json"
if [ "$status" -ne 0 ]; then
	for mode in positive changed-actual-body accept-off-line pending-actual-body; do
		echo "--- $mode tail ---" >&2
		tail -n 100 "$stage/$mode.log" >&2
	done
fi
if [ "$status" -eq 0 ]; then
	echo '[jolt-host-preparation] PASS (positive, two expected failures, displaced-body refusal)'
else
	echo '[jolt-host-preparation] FAIL' >&2
fi
exit "$status"
