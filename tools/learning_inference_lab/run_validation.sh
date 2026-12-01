#!/bin/sh
# Roadstorm Racer! - GDScript inference parity laboratory.
#
# Builds a private plain-source archive, generates the held-out NumPy reference
# with tools/learning_pilot/pilot.py, runs the real GDScript actor under the
# pinned headless engine, and requires the deliberate failure probe's rc 75.
# It never imports the live .godot cache and never mutates Git.

set -eu
umask 077

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
if [ -n "${ROADSTORM_GODOT:-}" ]; then
	GODOT_BIN=$ROADSTORM_GODOT
elif command -v godot >/dev/null 2>&1; then
	GODOT_BIN=$(command -v godot)
else
	GODOT_BIN="$PROJECT/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"
fi
if [ -n "${ROADSTORM_PYTHON:-}" ]; then
	PYTHON_BIN=$ROADSTORM_PYTHON
elif [ -x "$PROJECT/work/learning-venv/bin/python" ]; then
	PYTHON_BIN="$PROJECT/work/learning-venv/bin/python"
else
	PYTHON_BIN=${PYTHON_BIN:-python3}
fi
PINNED_VERSION="4.7.2.stable.official.ed1daf0bf"
PINNED_SHA256="c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf"
KEEP_SCRATCH=0

usage() {
	cat <<'EOF'
Usage: run_validation.sh [--project DIR] [--godot BIN] [--python BIN]
       [--work-root DIR] [--keep-scratch]

Runs 10,800 held-out observations from the committed demonstration corpus
through pilot.py:numpy_inference and src/learning/roadstormer_inference.gd.
Requires max absolute action error <= 1e-4, exact repeatability, and refusal of
both corrupted checksum and shape documents. The default private scratch stage
is removed only after every gate passes.
EOF
}

die() {
	echo "LEARNING_INFERENCE_LAB_ERROR $1" >&2
	exit 2
}

while [ $# -gt 0 ]; do
	case "$1" in
	--project)
		[ $# -ge 2 ] || die "--project needs a value"
		PROJECT=$2; shift 2 ;;
	--project=*)
		PROJECT=${1#*=}; shift ;;
	--godot)
		[ $# -ge 2 ] || die "--godot needs a value"
		GODOT_BIN=$2; shift 2 ;;
	--godot=*)
		GODOT_BIN=${1#*=}; shift ;;
	--python)
		[ $# -ge 2 ] || die "--python needs a value"
		PYTHON_BIN=$2; shift 2 ;;
	--python=*)
		PYTHON_BIN=${1#*=}; shift ;;
	--work-root)
		[ $# -ge 2 ] || die "--work-root needs a value"
		WORK_ROOT=$2; shift 2 ;;
	--work-root=*)
		WORK_ROOT=${1#*=}; shift ;;
	--keep-scratch)
		KEEP_SCRATCH=1; shift ;;
	-h|--help)
		usage; exit 0 ;;
	*) die "unknown argument: $1" ;;
	esac
done

PROJECT=$(CDPATH= cd -- "$PROJECT" && pwd)
[ -x "$GODOT_BIN" ] || die "Godot binary is not executable: $GODOT_BIN"
[ -x "$PYTHON_BIN" ] || die "Python binary is not executable: $PYTHON_BIN"
if command -v timeout >/dev/null 2>&1; then
	TIMEOUT_BIN=$(command -v timeout)
elif command -v gtimeout >/dev/null 2>&1; then
	TIMEOUT_BIN=$(command -v gtimeout)
else
	die "timeout or gtimeout is required"
fi

sha256_of() {
	if command -v shasum >/dev/null 2>&1; then
		shasum -a 256 "$1" | awk '{print $1}'
	elif command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | awk '{print $1}'
	else
		die "shasum or sha256sum is required"
	fi
}

ACTUAL_VERSION=$("$GODOT_BIN" --version 2>/dev/null)
[ "$ACTUAL_VERSION" = "$PINNED_VERSION" ] || die "engine version mismatch: $ACTUAL_VERSION"
ACTUAL_SHA256=$(sha256_of "$GODOT_BIN")
[ "$ACTUAL_SHA256" = "$PINNED_SHA256" ] || die "engine SHA-256 mismatch: $ACTUAL_SHA256"

if [ -n "${WORK_ROOT:-}" ]; then
	mkdir -p "$WORK_ROOT"
	WORK_ROOT=$(CDPATH= cd -- "$WORK_ROOT" && pwd)
	STAGE=$(mktemp -d "$WORK_ROOT/roadstorm-inference-lab.XXXXXX")
else
	STAGE=$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-inference-lab.XXXXXX")
fi
ARCHIVE="$STAGE/source.tar"
SOURCE="$STAGE/source"
OUTPUT="$STAGE/output"
mkdir -p "$SOURCE" "$OUTPUT"

cleanup() {
	if [ "$KEEP_SCRATCH" -eq 1 ]; then
		echo "LEARNING_INFERENCE_LAB_SCRATCH $STAGE"
	else
		rm -rf "$STAGE"
	fi
}
trap cleanup EXIT HUP INT TERM

REQUIRED_FILES="project.godot
src/learning/roadstormer_inference.gd
tools/learning_pilot/pilot.py
tools/learning_pilot/artifacts/actor.json
tools/demonstration_lab/classic_demonstrations.jsonl
tools/demonstration_lab/classic_demonstrations.jsonl.meta.json
tools/learning_inference_lab/prepare_reference.py
tools/learning_inference_lab/validate_inference.gd
tools/learning_inference_lab/failure_probe.gd"
for relative in $REQUIRED_FILES; do
	[ -f "$PROJECT/$relative" ] || die "missing source file: $relative"
done

echo "+ tar -cf $ARCHIVE -C $PROJECT $REQUIRED_FILES"
# The explicit file list keeps the archive plain, private, and free of caches.
tar -cf "$ARCHIVE" -C "$PROJECT" $REQUIRED_FILES
ARCHIVE_SHA256=$(sha256_of "$ARCHIVE")
echo "+ tar -xf $ARCHIVE -C $SOURCE"
tar -xf "$ARCHIVE" -C "$SOURCE"

REFERENCE="$OUTPUT/reference.jsonl"
METADATA="$OUTPUT/reference_meta.json"
SUMMARY="$OUTPUT/summary.json"
REFERENCE_LOG="$OUTPUT/reference.log"
VALIDATOR_LOG="$OUTPUT/validator.log"
PROBE_LOG="$OUTPUT/failure_probe.log"

echo "+ $PYTHON_BIN $SOURCE/tools/learning_inference_lab/prepare_reference.py --actor ... --corpus ... --output ... --metadata ..."
if ! "$TIMEOUT_BIN" -k 5 120 "$PYTHON_BIN" \
	"$SOURCE/tools/learning_inference_lab/prepare_reference.py" \
	--actor "$SOURCE/tools/learning_pilot/artifacts/actor.json" \
	--corpus "$SOURCE/tools/demonstration_lab/classic_demonstrations.jsonl" \
	--output "$REFERENCE" --metadata "$METADATA" >"$REFERENCE_LOG" 2>&1; then
	cat "$REFERENCE_LOG" >&2
	die "NumPy reference generation failed"
fi
cat "$REFERENCE_LOG"

echo "+ $GODOT_BIN --headless --path $SOURCE --script res://tools/learning_inference_lab/validate_inference.gd -- ..."
set +e
"$TIMEOUT_BIN" -k 5 120 "$GODOT_BIN" --headless --path "$SOURCE" \
	--script res://tools/learning_inference_lab/validate_inference.gd -- \
	--actor="$SOURCE/tools/learning_pilot/artifacts/actor.json" \
	--corpus="$SOURCE/tools/demonstration_lab/classic_demonstrations.jsonl" \
	--reference="$REFERENCE" --metadata="$METADATA" --summary-out="$SUMMARY" \
	>"$VALIDATOR_LOG" 2>&1
VALIDATOR_RC=$?
set -e
cat "$VALIDATOR_LOG"
if [ "$VALIDATOR_RC" -ne 0 ]; then
	die "GDScript parity validator failed with rc $VALIDATOR_RC"
fi
[ -f "$SUMMARY" ] || die "validator did not write a passing summary"

"$PYTHON_BIN" - "$SUMMARY" <<'PY'
import json
import sys
from pathlib import Path
summary = json.loads(Path(sys.argv[1]).read_text())
expected_checks = 6 + 10_800 * 9
assert summary["pass"] is True, summary
assert summary["cases"] == 10_800, summary
assert summary["checks"] == expected_checks, summary
assert summary["checks_failed"] == 0, summary
assert summary["action_checks"] == 43_200, summary
assert summary["contract_checks"] == 43_200, summary
assert summary["determinism_checks"] == 10_800, summary
assert summary["max_abs_error"] <= summary["tolerance"] == 1e-4, summary
print("SUMMARY_GATE_PASS " + json.dumps(summary, sort_keys=True))
PY

echo "+ $GODOT_BIN --headless --path $SOURCE --script res://tools/learning_inference_lab/failure_probe.gd -- ... (expected rc 75)"
set +e
"$TIMEOUT_BIN" -k 5 120 "$GODOT_BIN" --headless --path "$SOURCE" \
	--script res://tools/learning_inference_lab/failure_probe.gd -- \
	--actor="$SOURCE/tools/learning_pilot/artifacts/actor.json" \
	--output-dir="$OUTPUT/failure_probe" >"$PROBE_LOG" 2>&1
PROBE_RC=$?
set -e
cat "$PROBE_LOG"
[ "$PROBE_RC" -eq 75 ] || die "failure probe returned rc $PROBE_RC instead of 75"
grep -q "GDSCRIPT_INFERENCE_FAILURE_PROBE_PASS checksum_refused=true shape_refused=true" "$PROBE_LOG" \
	|| die "failure probe pass marker is absent"

echo "LEARNING_INFERENCE_LAB_PASS engine=$ACTUAL_VERSION engine_sha256=$ACTUAL_SHA256 archive_sha256=$ARCHIVE_SHA256 cases=10800 checks=97206 max_abs_error=$("$PYTHON_BIN" -c 'import json,sys; print(json.load(open(sys.argv[1]))["max_abs_error"])' "$SUMMARY") failure_probe_rc=$PROBE_RC"
