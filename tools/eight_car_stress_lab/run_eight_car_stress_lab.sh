#!/bin/sh
# Roadstorm Racer! - M3.4 eight-car physics stress laboratory runner.
#
# Usage:
#   run_eight_car_stress_lab.sh [--project DIR] [--godot BIN] [--lock FILE]
#                                [--stage-dir DIR] [--timeout SECONDS]
#                                [--sha COMMIT] [--log FILE] [--keep-scratch]
#
# Freezes tracked source with `git archive HEAD` (never the live checkout),
# overlays only this owned tools/eight_car_stress_lab directory, gives the
# engine private HOME/TMPDIR/XDG directories, verifies the pinned Godot
# 4.7.2 build, runs the required headless import, then runs the eight-car
# validator and the deliberate failing-check probe. Every engine invocation is
# serialized on the coordinator godot-test lock and wrapped in `timeout -k 5`.
#
# Exit codes: 0 = every phase passed; 1 = a phase failed; 2 = unsafe input or
# an unusable engine.

set -u

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
DEFAULT_LOCK="$PROJECT/work/agents/coordinator/godot-test.lock"
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$DEFAULT_LOCK}
STAGE_DIR=${ROADSTORM_STAGE_DIR:-$PROJECT/work/tmp}
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-180}
SHA_ARG=${ROADSTORM_SHA:-}
LOG_FILE=""
KEEP_SCRATCH=0

usage() {
	cat <<'EOF'
Usage: run_eight_car_stress_lab.sh [--project DIR] [--godot BIN] [--lock FILE]
                                    [--stage-dir DIR] [--timeout SECONDS]
                                    [--sha COMMIT] [--log FILE] [--keep-scratch]

Freezes tracked source with git archive, overlays this owned lab directory,
imports it, then runs the eight-car stress validator and the deliberate
failure probe under the pinned engine.
EOF
}

die_usage() {
	echo "$1" >&2
	usage >&2
	exit 2
}

while [ $# -gt 0 ]; do
	case "$1" in
	--project)
		[ $# -ge 2 ] || die_usage "--project needs a value"
		PROJECT=$2; shift 2 ;;
	--project=*)
		PROJECT=${1#*=}; shift ;;
	--godot)
		[ $# -ge 2 ] || die_usage "--godot needs a value"
		GODOT_BIN=$2; shift 2 ;;
	--godot=*)
		GODOT_BIN=${1#*=}; shift ;;
	--lock)
		[ $# -ge 2 ] || die_usage "--lock needs a value"
		LOCK_FILE=$2; shift 2 ;;
	--lock=*)
		LOCK_FILE=${1#*=}; shift ;;
	--stage-dir)
		[ $# -ge 2 ] || die_usage "--stage-dir needs a value"
		STAGE_DIR=$2; shift 2 ;;
	--stage-dir=*)
		STAGE_DIR=${1#*=}; shift ;;
	--timeout)
		[ $# -ge 2 ] || die_usage "--timeout needs a value"
		TIMEOUT_S=$2; shift 2 ;;
	--timeout=*)
		TIMEOUT_S=${1#*=}; shift ;;
	--sha)
		[ $# -ge 2 ] || die_usage "--sha needs a value"
		SHA_ARG=$2; shift 2 ;;
	--sha=*)
		SHA_ARG=${1#*=}; shift ;;
	--log)
		[ $# -ge 2 ] || die_usage "--log needs a value"
		LOG_FILE=$2; shift 2 ;;
	--log=*)
		LOG_FILE=${1#*=}; shift ;;
	--keep-scratch)
		KEEP_SCRATCH=1; shift ;;
	-h | --help)
		usage; exit 0 ;;
	*)
		die_usage "unknown option: $1" ;;
	esac
done

case "$TIMEOUT_S" in
'' | *[!0-9]*)
	die_usage "--timeout must be a positive integer" ;;
esac
[ "$TIMEOUT_S" -gt 0 ] || die_usage "--timeout must be a positive integer"

[ -f "$PROJECT/project.godot" ] || {
	echo "run_eight_car_stress_lab: not a project root: $PROJECT" >&2
	exit 2
}
for required in src scenes assets tools/eight_car_stress_lab; do
	[ -e "$PROJECT/$required" ] || {
		echo "run_eight_car_stress_lab: missing source path: $PROJECT/$required" >&2
		exit 2
	}
done
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "run_eight_car_stress_lab: Godot binary not found: $GODOT_BIN" >&2
	exit 2
fi
[ -d "$(dirname -- "$LOCK_FILE")" ] || {
	echo "run_eight_car_stress_lab: lock directory missing: $(dirname -- "$LOCK_FILE")" >&2
	exit 2
}
touch "$LOCK_FILE" 2>/dev/null || {
	echo "run_eight_car_stress_lab: cannot create lock file: $LOCK_FILE" >&2
	exit 2
}

if [ -n "$SHA_ARG" ]; then
	SHA=$SHA_ARG
else
	SHA=$(git -C "$PROJECT" rev-parse HEAD 2>/dev/null) || {
		echo "run_eight_car_stress_lab: cannot resolve HEAD of $PROJECT" >&2
		exit 2
	}
fi
git -C "$PROJECT" cat-file -e "$SHA^{commit}" 2>/dev/null || {
	echo "run_eight_car_stress_lab: not a commit: $SHA" >&2
	exit 2
}

PINNED="4.7.2.stable.official.ed1daf0bf"
if [ -r "$PROJECT/tools/toolchain/pin/engine.txt" ]; then
	PINNED_FROM_FILE=$(sed -n 's/^version_string=//p' "$PROJECT/tools/toolchain/pin/engine.txt" | head -n 1)
	[ -n "$PINNED_FROM_FILE" ] && PINNED=$PINNED_FROM_FILE
fi

error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'

# run_godot <logfile> <command...>: one serialized, outer-bounded engine call.
run_godot() {
	_out=$1
	shift
	env HOME="$stage/home" TMPDIR="$stage/tmp" \
		XDG_CACHE_HOME="$stage/xdg_cache" \
		XDG_DATA_HOME="$stage/xdg_data" \
		XDG_CONFIG_HOME="$stage/xdg_config" \
		timeout -k 5 "$TIMEOUT_S" /usr/bin/lockf -k -w -t 600 "$LOCK_FILE" "$@" >>"$_out" 2>&1
	return $?
}

mkdir -p "$STAGE_DIR" || {
	echo "run_eight_car_stress_lab: cannot create stage base: $STAGE_DIR" >&2
	exit 2
}
stage=$(mktemp -d "$STAGE_DIR/eight-car-stress-lab-stage.XXXXXX" 2>/dev/null) || {
	echo "run_eight_car_stress_lab: cannot create staging directory" >&2
	exit 2
}
mkdir -p "$stage/home" "$stage/tmp" "$stage/xdg_cache" "$stage/xdg_data" "$stage/xdg_config" || {
	echo "run_eight_car_stress_lab: cannot create private engine directories" >&2
	exit 2
}
cleanup() {
	if [ "$KEEP_SCRATCH" -eq 0 ] && [ -n "$stage" ] && [ -d "$stage" ]; then
		rm -rf "$stage"
	fi
}
trap cleanup EXIT HUP INT TERM

echo "[run-eight-car-stress] frozen source SHA $SHA"
echo "[run-eight-car-stress] source checkout $PROJECT"
echo "[run-eight-car-stress] host load: $(uptime | sed 's/.*load average[s]*: //')"

echo "[run-eight-car-stress] extracting plain source archive in $stage"
git -C "$PROJECT" archive --format=tar "$SHA" | tar -x -C "$stage" || {
	echo "run_eight_car_stress_lab: git archive extraction failed" >&2
	exit 2
}
rm -rf "$stage/tools/eight_car_stress_lab"
mkdir -p "$stage/tools" || exit 2
cp -R "$SCRIPT_DIR" "$stage/tools/" || {
	echo "run_eight_car_stress_lab: cannot overlay owned lab directory" >&2
	exit 2
}
find "$stage" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
printf '%s\n' "$SHA" >"$stage/frozen_source_sha.txt"
(cd "$SCRIPT_DIR" && find . -type f | sort | while IFS= read -r _f; do shasum -a 256 "$_f"; done) \
	>"$stage/overlay_sha256.txt" || {
	echo "run_eight_car_stress_lab: cannot hash overlay files" >&2
	exit 2
}

version_log="$stage/version.log"
: >"$version_log"
echo "[run-eight-car-stress] checking engine version"
run_godot "$version_log" "$GODOT_BIN" --version || {
	echo "run_eight_car_stress_lab: engine --version failed or timed out" >&2
	tail -n 20 "$version_log" >&2
	exit 2
}
actual_version=$(tail -n 1 "$version_log")
case "$actual_version" in
*"$PINNED"*) ;;
*)
	echo "run_eight_car_stress_lab: engine is not the pinned $PINNED (got: $actual_version)" >&2
	exit 2
;;
esac
echo "[run-eight-car-stress] engine $actual_version"

import_log="$stage/import.log"
: >"$import_log"
echo "[run-eight-car-stress] importing staged project"
run_godot "$import_log" "$GODOT_BIN" --headless --path "$stage" --import || {
	echo "run_eight_car_stress_lab: headless import failed" >&2
	tail -n 40 "$import_log" >&2
	exit 1
}
if grep -nE "$error_re" "$import_log"; then
	echo "run_eight_car_stress_lab: import log reported engine errors" >&2
	exit 1
fi

status=0

validator_log="$stage/validator.log"
: >"$validator_log"
echo "[run-eight-car-stress] running eight-car stress validator"
run_godot "$validator_log" "$GODOT_BIN" --headless --fixed-fps 60 \
	--path "$stage" --script res://tools/eight_car_stress_lab/validate_eight_car_stress_lab.gd
validator_rc=$?
[ "$validator_rc" -eq 0 ] || status=1
if grep -nE "$error_re" "$validator_log"; then
	echo "run_eight_car_stress_lab: validator log reported engine errors" >&2
	status=1
fi
validator_summary=$(grep '^EIGHT_CAR_STRESS_SUMMARY ' "$validator_log" | tail -n 1)
if [ -z "$validator_summary" ]; then
	echo "run_eight_car_stress_lab: validator produced no EIGHT_CAR_STRESS_SUMMARY" >&2
	status=1
fi
case "$validator_summary" in
*'"pass":true'*) ;;
*)
	echo "run_eight_car_stress_lab: validator did not report pass=true" >&2
	status=1
;;
esac
validator_failed=$(sed -n 's/.*CHECKS_FAILED=//p' "$validator_log" | tail -n 1)
if [ "$validator_failed" != "0" ]; then
	echo "run_eight_car_stress_lab: validator reported CHECKS_FAILED=$validator_failed" >&2
	status=1
fi
echo "[run-eight-car-stress] validator rc=$validator_rc"
tail -n 120 "$validator_log"

probe_log="$stage/failure_probe.log"
: >"$probe_log"
echo "[run-eight-car-stress] running deliberate failure probe (nonzero exit expected)"
run_godot "$probe_log" "$GODOT_BIN" --headless --fixed-fps 60 \
	--path "$stage" --script res://tools/eight_car_stress_lab/failure_probe.gd
probe_rc=$?
if [ "$probe_rc" -eq 0 ]; then
	echo "run_eight_car_stress_lab: failure probe exited 0; failing checks are not detectable" >&2
	status=1
fi
probe_result=$(grep '^EIGHT_CAR_STRESS_PROBE_RESULT ' "$probe_log" | tail -n 1)
case "$probe_result" in
*'"pass":false'*) ;;
*)
	echo "run_eight_car_stress_lab: failure probe did not report pass=false" >&2
	status=1
;;
esac
echo "[run-eight-car-stress] failure probe rc=$probe_rc"
tail -n 20 "$probe_log"

if [ -n "$LOG_FILE" ]; then
	tail -c 2097152 "$validator_log" >"$LOG_FILE" || status=1
	echo "[run-eight-car-stress] validator log copied to $LOG_FILE (bounded to 2 MiB)"
fi

if [ "$KEEP_SCRATCH" -eq 1 ]; then
	echo "[run-eight-car-stress] logs kept in $stage"
fi

if [ "$status" -eq 0 ]; then
	echo "[run-eight-car-stress] PASS (isolated project: $stage)"
else
	echo "[run-eight-car-stress] FAIL (isolated project: $stage)" >&2
fi
exit "$status"
