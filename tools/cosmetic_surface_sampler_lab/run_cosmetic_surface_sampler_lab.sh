#!/bin/sh
set -u
set -C

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-}
STAGE_DIR=${ROADSTORM_STAGE_DIR:-$PROJECT/work/cosmetic-surface-sampler-stage}
EVIDENCE_PARENT=${ROADSTORM_EVIDENCE_DIR:-$PROJECT/work/cosmetic-surface-sampler-evidence}
TIMEOUT_S=${ROADSTORM_TIMEOUT:-60}

while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--stage-dir) STAGE_DIR=$2; shift 2 ;;
	--evidence-dir) EVIDENCE_PARENT=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	-h | --help)
		printf '%s\n' "Usage: run_cosmetic_surface_sampler_lab.sh [--project DIR] [--godot BIN] [--stage-dir DIR] [--evidence-dir PARENT] [--timeout SECONDS]"
		exit 0
		;;
	*) printf 'unknown option: %s\n' "$1" >&2; exit 2 ;;
	esac
done

case "$TIMEOUT_S" in
	'' | *[!0-9]*) printf '%s\n' "--timeout must be a positive integer" >&2; exit 2 ;;
esac
[ "$TIMEOUT_S" -gt 0 ] || exit 2
[ -f "$PROJECT/project.godot" ] || { printf '%s\n' "not a project root: $PROJECT" >&2; exit 2; }
[ -f "$PROJECT/tools/toolchain/pin/engine.txt" ] || { printf '%s\n' "missing engine pin" >&2; exit 2; }

if [ -z "$GODOT_BIN" ]; then
	for candidate in \
		"$(command -v godot 2>/dev/null)" \
		"$(command -v godot4 2>/dev/null)" \
		"$(command -v Godot 2>/dev/null)" \
		"/Applications/Godot.app/Contents/MacOS/Godot" \
		"/opt/homebrew/bin/godot" \
		"/usr/local/bin/godot" \
		"/usr/bin/godot"
	do
		if [ -n "$candidate" ] && [ -x "$candidate" ]; then
			GODOT_BIN=$candidate
			break
		fi
	done
fi
[ -n "$GODOT_BIN" ] && [ -x "$GODOT_BIN" ] || { printf '%s\n' "no executable Godot engine found" >&2; exit 2; }

if command -v timeout >/dev/null 2>&1; then
	TIMEOUT_CMD=timeout
elif command -v gtimeout >/dev/null 2>&1; then
	TIMEOUT_CMD=gtimeout
else
	printf '%s\n' "timeout or gtimeout is required" >&2
	exit 2
fi

PINNED=$(sed -n 's/^version_string=//p' "$PROJECT/tools/toolchain/pin/engine.txt" | head -n 1)
[ -n "$PINNED" ] || { printf '%s\n' "empty pinned engine version" >&2; exit 2; }
[ ! -L "$EVIDENCE_PARENT" ] || { printf '%s\n' "evidence parent must not be a symlink" >&2; exit 2; }
mkdir -p "$STAGE_DIR" "$EVIDENCE_PARENT" || exit 2
[ -d "$EVIDENCE_PARENT" ] && [ ! -L "$EVIDENCE_PARENT" ] || { printf '%s\n' "evidence parent must be a real directory" >&2; exit 2; }
EVIDENCE_DIR=$(mktemp -d "$EVIDENCE_PARENT/cosmetic-surface-evidence.XXXXXX") || exit 2
[ -d "$EVIDENCE_DIR" ] && [ ! -L "$EVIDENCE_DIR" ] || { printf '%s\n' "allocated evidence path is not a real directory" >&2; exit 2; }
printf '[cosmetic-surface] evidence=%s\n' "$EVIDENCE_DIR"
stage=$(mktemp -d "$STAGE_DIR/cosmetic-surface-stage.XXXXXX") || exit 2
trap 'rm -rf "$stage"' EXIT HUP INT TERM
mkdir -p "$stage/src/presentation" "$stage/tests/presentation" "$stage/tools/cosmetic_surface_sampler_lab" \
	"$stage/scratch-tmp" "$stage/xdg-cache" "$stage/xdg-data" "$stage/xdg-config" "$stage/xdg-state" || exit 2
cp "$SCRIPT_DIR/project.godot.template" "$stage/project.godot" || exit 2
cp "$PROJECT/src/presentation/cosmetic_surface_sampler.gd" "$stage/src/presentation/" || exit 2
cp "$PROJECT/src/presentation/jolt_cosmetic_surface_sampler.gd" "$stage/src/presentation/" || exit 2
cp "$PROJECT/tests/presentation/test_cosmetic_surface_sampler.gd" "$stage/tests/presentation/" || exit 2
cp "$SCRIPT_DIR/intentional_failure_control.gd" "$stage/tools/cosmetic_surface_sampler_lab/" || exit 2

run_engine() {
	label=$1
	shift
	log="$EVIDENCE_DIR/$label.log"
	[ ! -e "$log" ] && [ ! -L "$log" ] || { printf 'refusing existing log: %s\n' "$log" >&2; return 1; }
	: >"$log" || return 1
	env TMPDIR="$stage/scratch-tmp" \
		XDG_CACHE_HOME="$stage/xdg-cache" \
		XDG_DATA_HOME="$stage/xdg-data" \
		XDG_CONFIG_HOME="$stage/xdg-config" \
		XDG_STATE_HOME="$stage/xdg-state" \
		"$TIMEOUT_CMD" -k 5 "$TIMEOUT_S" "$GODOT_BIN" "$@" >>"$log" 2>&1
	return $?
}

log_has_errors() {
	grep -qE '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error' "$1"
}

log_has_warnings() {
	grep -qE '^(WARNING|USER WARNING):' "$1"
}

fail() {
	printf '[cosmetic-surface] FAIL: %s\n' "$*" >&2
	exit 1
}

run_engine version --version || fail "engine version command failed"
version_output=$(tail -n 1 "$EVIDENCE_DIR/version.log")
[ "$version_output" = "$PINNED" ] || fail "engine pin mismatch: expected $PINNED, got $version_output"

run_engine import --headless --path "$stage" --import
import_rc=$?
if [ "$import_rc" -ne 0 ] || log_has_errors "$EVIDENCE_DIR/import.log" || log_has_warnings "$EVIDENCE_DIR/import.log"; then
	fail "isolated import failed or logged an error/warning"
fi

run_engine validator --headless --fixed-fps 60 --path "$stage" \
	--script res://tests/presentation/test_cosmetic_surface_sampler.gd
validator_rc=$?
if [ "$validator_rc" -ne 0 ] || log_has_errors "$EVIDENCE_DIR/validator.log" || log_has_warnings "$EVIDENCE_DIR/validator.log"; then
	fail "validator failed or logged an error/warning"
fi
grep -q '^COSMETIC_SURFACE_SUMMARY .*"pass":true' "$EVIDENCE_DIR/validator.log" || fail "validator summary missing pass=true"
grep -q '^CHECKS_TOTAL=.*CHECKS_FAILED=0$' "$EVIDENCE_DIR/validator.log" || fail "validator checks did not all pass"

run_engine validator-failure-control --headless --fixed-fps 60 --path "$stage" \
	--script res://tests/presentation/test_cosmetic_surface_sampler.gd -- inject-failure=validator
validator_control_rc=$?
if [ "$validator_control_rc" -eq 0 ] || log_has_errors "$EVIDENCE_DIR/validator-failure-control.log" || log_has_warnings "$EVIDENCE_DIR/validator-failure-control.log"; then
	fail "validator failure control did not produce a clean nonzero test failure"
fi
grep -q '^COSMETIC_SURFACE_SUMMARY .*"pass":false' "$EVIDENCE_DIR/validator-failure-control.log" || fail "validator failure control summary missing pass=false"
grep -q '^CHECKS_TOTAL=.*CHECKS_FAILED=[1-9][0-9]*$' "$EVIDENCE_DIR/validator-failure-control.log" || fail "validator failure control did not report failed checks"

run_engine engine-error-control --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/cosmetic_surface_sampler_lab/intentional_failure_control.gd
engine_control_rc=$?
if [ "$engine_control_rc" -ne 0 ] || ! log_has_errors "$EVIDENCE_DIR/engine-error-control.log"; then
	fail "engine error control did not produce exit 0 with an engine error"
fi
grep -q 'INTENTIONAL_FAILURE_CONTROL' "$EVIDENCE_DIR/engine-error-control.log" || fail "engine error control marker missing"

{
	printf 'evidence_dir=%s\n' "$EVIDENCE_DIR"
	printf 'engine=%s\n' "$PINNED"
	printf 'backend=Jolt Physics\n'
	printf 'normal_validator=PASS\n'
	printf 'validator_failure_control=PASS\n'
	printf 'engine_error_log_control=PASS\n'
	printf 'normal_error_lines=0\n'
	printf 'normal_warning_lines=0\n'
} >"$EVIDENCE_DIR/runner-summary.txt"
printf '[cosmetic-surface] PASS engine=%s evidence=%s\n' "$PINNED" "$EVIDENCE_DIR"
