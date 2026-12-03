#!/bin/sh
# Private plain-source intent-v2 validation matrix runner. No training or Git mutation.
#
# Real matrices require --source-commit. By default the runner archives exactly
# that commit from --source-repo (default: the project root), overlays the
# listed working-tree files and records every overlay path whose bytes differ
# from the commit. With --source-archive FILE --source-archive-sha256 HEX the
# stage is exactly those verified archive bytes instead: no working-tree file
# is ever copied over it (the frozen route). Midpoint matrices run no Classic rows. A final
# matrix requires exactly one of --classic-out FILE (run Classic once and write
# it) or --classic-reference FILE --classic-reference-sha256 HEX (reuse it).
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
STAGE_DIR=${ROADSTORM_STAGE_DIR:-$PROJECT/work/tmp}
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-1800}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
LOG_FILE=""
INTENT_ACTOR=""
MATRIX="both"
OUTPUT=""
SOURCE_COMMIT=""
SOURCE_REPO=""
SOURCE_ARCHIVE=""
SOURCE_ARCHIVE_SHA256=""
FROZEN=0
CLASSIC_OUT=""
CLASSIC_REFERENCE=""
CLASSIC_REFERENCE_SHA256=""
SELF_TEST=0
PROBE=0
NO_LOCK=0
usage() {
	printf '%s\n' 'Usage: run_intent_matrix.sh [--project DIR] [--godot BIN] [--stage-dir DIR] [--timeout SECONDS] [--log FILE]' \
		'  [--no-lock] (--self-test | --personality-probe --intent-actor FILE [--output FILE] [--source-commit SHA] |' \
		'   --intent-actor FILE --source-commit SHA --matrix midpoint|final|both [--output FILE]' \
		'   [--source-repo DIR | --source-archive FILE --source-archive-sha256 HEX] [--stage-dir DIR]' \
		'   [--classic-out FILE | --classic-reference FILE --classic-reference-sha256 HEX])'
}
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--stage-dir) STAGE_DIR=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	--intent-actor) INTENT_ACTOR=$2; shift 2 ;;
	--matrix) MATRIX=$2; shift 2 ;;
	--output) OUTPUT=$2; shift 2 ;;
	--source-commit) SOURCE_COMMIT=$2; shift 2 ;;
	--source-repo) SOURCE_REPO=$2; shift 2 ;;
	--source-archive) SOURCE_ARCHIVE=$2; shift 2 ;;
	--source-archive-sha256) SOURCE_ARCHIVE_SHA256=$2; shift 2 ;;
	--classic-out) CLASSIC_OUT=$2; shift 2 ;;
	--classic-reference) CLASSIC_REFERENCE=$2; shift 2 ;;
	--classic-reference-sha256) CLASSIC_REFERENCE_SHA256=$2; shift 2 ;;
	--self-test) SELF_TEST=1; shift ;;
	--personality-probe) PROBE=1; shift ;;
	--no-lock) NO_LOCK=1; shift ;;
	-h|--help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done
case "$MATRIX" in both|midpoint|final) ;; *) usage >&2; exit 2 ;; esac
absolute_path() { printf '%s/%s\n' "$(CDPATH= cd -- "$(dirname -- "$1")" && pwd)" "$(basename -- "$1")"; }
is_hex() { printf '%s' "$1" | grep -Eq "^[0-9a-f]{$2}\$"; }
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
[ -f "$PROJECT/src/learning/roadstormer_policy.gd" ] || { echo 'missing policy overlay' >&2; exit 2; }
[ -f "$PROJECT/tools/learning_pilot/m4b_validation_v2.json" ] || { echo 'missing validation manifest' >&2; exit 2; }
[ -f "$SCRIPT_DIR/validate_intent_matrix.gd" ] || { echo 'missing intent matrix validator' >&2; exit 2; }
if [ "$SELF_TEST" -eq 1 ] && [ "$PROBE" -eq 1 ]; then usage >&2; exit 2; fi
if [ "$SELF_TEST" -eq 0 ]; then
	[ -f "$INTENT_ACTOR" ] || { echo 'missing intent actor' >&2; exit 2; }
	INTENT_ACTOR=$(absolute_path "$INTENT_ACTOR")
fi
if [ "$SELF_TEST" -eq 0 ] && [ "$PROBE" -eq 0 ]; then
	is_hex "$SOURCE_COMMIT" 40 || { echo 'a real matrix requires --source-commit with a 40-character lowercase commit SHA' >&2; exit 2; }
	if [ "$MATRIX" = midpoint ]; then
		if [ -n "$CLASSIC_OUT$CLASSIC_REFERENCE$CLASSIC_REFERENCE_SHA256" ]; then
			echo 'a midpoint matrix runs no Classic rows and accepts no Classic flags' >&2; exit 2
		fi
	else
		if { [ -n "$CLASSIC_OUT" ] && [ -n "$CLASSIC_REFERENCE" ]; } || { [ -z "$CLASSIC_OUT" ] && [ -z "$CLASSIC_REFERENCE" ]; }; then
			echo 'a final matrix requires exactly one of --classic-out or --classic-reference' >&2; exit 2
		fi
		if [ -n "$CLASSIC_REFERENCE" ]; then
			is_hex "$CLASSIC_REFERENCE_SHA256" 64 || { echo '--classic-reference requires --classic-reference-sha256 HEX' >&2; exit 2; }
			[ -f "$CLASSIC_REFERENCE" ] || { echo 'missing Classic reference' >&2; exit 2; }
			CLASSIC_REFERENCE=$(absolute_path "$CLASSIC_REFERENCE")
			actual=$(shasum -a 256 "$CLASSIC_REFERENCE" | awk '{print $1}')
			[ "$actual" = "$CLASSIC_REFERENCE_SHA256" ] || { echo "Classic reference SHA-256 mismatch: $actual" >&2; exit 2; }
		elif [ -n "$CLASSIC_REFERENCE_SHA256" ]; then
			echo '--classic-reference-sha256 requires --classic-reference' >&2; exit 2
		else
			mkdir -p "$(dirname -- "$CLASSIC_OUT")" || exit 2
			CLASSIC_OUT=$(absolute_path "$CLASSIC_OUT")
		fi
	fi
elif [ -n "$CLASSIC_OUT$CLASSIC_REFERENCE$CLASSIC_REFERENCE_SHA256" ]; then
	echo 'Classic flags apply only to a final matrix' >&2; exit 2
fi
if [ -n "$SOURCE_COMMIT" ]; then
	is_hex "$SOURCE_COMMIT" 40 || { echo '--source-commit must be a 40-character lowercase commit SHA' >&2; exit 2; }
fi
# Frozen route: stage exactly the verified archive of the commit. It needs a
# real matrix (self-test and personality probe keep their own paths) and
# cannot be combined with any overlay source, because none is consulted.
if [ "$SELF_TEST" -eq 1 ] || [ "$PROBE" -eq 1 ]; then
	if [ -n "$SOURCE_ARCHIVE$SOURCE_ARCHIVE_SHA256$SOURCE_REPO" ]; then
		echo '--source-archive and --source-repo apply only to a real matrix' >&2; exit 2
	fi
elif [ -n "$SOURCE_ARCHIVE" ] || [ -n "$SOURCE_ARCHIVE_SHA256" ]; then
	[ -n "$SOURCE_ARCHIVE" ] && [ -n "$SOURCE_ARCHIVE_SHA256" ] || { echo '--source-archive and --source-archive-sha256 are required together' >&2; exit 2; }
	[ -f "$SOURCE_ARCHIVE" ] || { echo 'missing source archive' >&2; exit 2; }
	SOURCE_ARCHIVE=$(absolute_path "$SOURCE_ARCHIVE")
	is_hex "$SOURCE_ARCHIVE_SHA256" 64 || { echo '--source-archive-sha256 must be a 64-character lowercase SHA-256' >&2; exit 2; }
	actual=$(shasum -a 256 "$SOURCE_ARCHIVE" | awk '{print $1}')
	[ "$actual" = "$SOURCE_ARCHIVE_SHA256" ] || { echo "source archive SHA-256 mismatch: $actual" >&2; exit 2; }
	# git archive records the commit in the tar's pax global header, within
	# its first two 512-byte blocks; the archive must name the bound commit.
	head -c 1024 "$SOURCE_ARCHIVE" | grep -aq "comment=$SOURCE_COMMIT" || {
		echo "source archive does not name commit $SOURCE_COMMIT" >&2; exit 2; }
	FROZEN=1
fi
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "Godot not found: $GODOT_BIN" >&2; exit 2
fi
[ -d "$(dirname -- "$LOCK_FILE")" ] || mkdir -p "$(dirname -- "$LOCK_FILE")" || exit 2
mkdir -p "$STAGE_DIR" || exit 2
stage=$(mktemp -d "$STAGE_DIR/intent-matrix-stage.XXXXXX") || exit 2
cleanup() { [ "${KEEP_SCRATCH:-0}" = 1 ] || rm -rf "$stage"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$stage/src" "$stage/home" "$stage/tmp" "$stage/xdg_cache" "$stage/xdg_data" "$stage/xdg_config" || exit 2
# Git is read only. A real matrix archives the requested commit, never HEAD.
dirty=""
mark_dirty() { dirty=${dirty:+$dirty,}$1; }
same_file() { [ -f "$1" ] && [ -f "$2" ] && cmp -s "$1" "$2"; }
if [ "$FROZEN" -eq 1 ]; then
	# The orchestrator verified these bytes; the stage is a plain copy of them
	# and no working-tree file (project root or this directory) is overlaid.
	source_sha=$SOURCE_COMMIT
	cp "$SOURCE_ARCHIVE" "$stage/source.tar" || exit 2
	archive_sha=$(shasum -a 256 "$stage/source.tar" | awk '{print $1}')
	[ "$archive_sha" = "$SOURCE_ARCHIVE_SHA256" ] || { echo 'staged source archive differs from the verified archive' >&2; exit 2; }
	tar -xf "$stage/source.tar" -C "$stage/src" || exit 2
else
# Git is read only. A real matrix archives the requested commit, never HEAD.
source_ref=${SOURCE_COMMIT:-HEAD}
source_repo=${SOURCE_REPO:-$PROJECT}
source_sha=$(GIT_OPTIONAL_LOCKS=0 git -C "$source_repo" rev-parse --verify "$source_ref^{commit}") || exit 2
if [ -n "$SOURCE_COMMIT" ] && [ "$source_sha" != "$SOURCE_COMMIT" ]; then
	echo "source commit did not resolve to itself: $source_sha" >&2; exit 2
fi
GIT_OPTIONAL_LOCKS=0 git -C "$source_repo" archive --format=tar "$source_sha" >"$stage/source.tar" || exit 2
tar -xf "$stage/source.tar" -C "$stage/src" || exit 2
# Overlay paths whose working-tree bytes differ from the archived commit are
# recorded in the result; the matrix never silently mixes revisions.
for file in $(cd "$SCRIPT_DIR" && find . -type f ! -name '.DS_Store' ! -path '*/__pycache__/*' | sort); do
	rel=tools/learning_eval_lab/${file#./}
	same_file "$SCRIPT_DIR/$file" "$stage/src/$rel" || mark_dirty "$rel"
done
if [ -d "$stage/src/tools/learning_eval_lab" ]; then
	for file in $(cd "$stage/src/tools/learning_eval_lab" && find . -type f | sort); do
		[ -f "$SCRIPT_DIR/$file" ] || mark_dirty "tools/learning_eval_lab/${file#./}"
	done
fi
rm -rf "$stage/src/tools/learning_eval_lab" || exit 2
cp -R "$SCRIPT_DIR" "$stage/src/tools/learning_eval_lab" || exit 2
for path in \
	src/learning/roadstormer_policy.gd \
	src/learning/roadstormer_inference.gd \
	src/learning/roadstormer_intent.gd \
	src/race/classic_planner.gd \
	src/race/race_simulation.gd \
	src/learning/race_training_bridge.gd \
	tools/learning_pilot/m4b_validation_v2.json; do
	same_file "$PROJECT/$path" "$stage/src/$path" || mark_dirty "$path"
	cp "$PROJECT/$path" "$stage/src/$path" || exit 2
done
fi
find "$stage/src" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
run_godot() {
	_out=$1; shift
	if [ "$NO_LOCK" -eq 1 ]; then
		env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg_cache" \
			XDG_DATA_HOME="$stage/xdg_data" XDG_CONFIG_HOME="$stage/xdg_config" \
			timeout -k 5 "$TIMEOUT_S" "$@"
	elif [ "$(uname -s)" = Darwin ] && [ -x /usr/bin/lockf ]; then
		env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg_cache" \
			XDG_DATA_HOME="$stage/xdg_data" XDG_CONFIG_HOME="$stage/xdg_config" \
			timeout -k 5 "$TIMEOUT_S" /usr/bin/lockf -k -w -t 600 "$LOCK_FILE" "$@"
	else
		env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg_cache" \
			XDG_DATA_HOME="$stage/xdg_data" XDG_CONFIG_HOME="$stage/xdg_config" \
			timeout -k 5 "$TIMEOUT_S" "$@"
	fi
}
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
version=$(run_godot "$stage/version.log" "$GODOT_BIN" --version 2>&1) || exit 2
printf '%s\n' "$version" | grep -q '4\.7\.2\.stable\.official\.ed1daf0bf' || {
	echo "engine is not pinned 4.7.2.stable.official.ed1daf0bf: $version" >&2; exit 2; }
printf '%s\n' "$version" >"$stage/version.log"
[ "$FROZEN" -eq 1 ] || archive_sha=$(shasum -a 256 "$stage/source.tar" | awk '{print $1}')
echo "[intent-matrix] engine $version"
echo "[intent-matrix] source $source_sha route=$( [ "$FROZEN" -eq 1 ] && echo verified-archive || echo git-archive-with-overlays )"
echo "[intent-matrix] source archive sha256 $archive_sha"
echo "[intent-matrix] overlay paths differing from source: ${dirty:-none}"
run_godot "$stage/import.log" "$GODOT_BIN" --headless --path "$stage/src" --import >>"$stage/import.log" 2>&1 || {
	echo 'import failed'; tail -n 40 "$stage/import.log" >&2; exit 1; }
if grep -nE "$error_re" "$stage/import.log"; then echo 'import errors' >&2; exit 1; fi
status=0
provenance="--source-archive-sha256=$archive_sha"
if [ "$SELF_TEST" -eq 1 ]; then
	run_godot "$stage/self-test.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
		--script res://tools/learning_eval_lab/validate_intent_matrix.gd -- --self-test >>"$stage/self-test.log" 2>&1
	rc=$?
	cat "$stage/self-test.log"
	[ "$rc" -eq 0 ] || status=1
	grep '^INTENT_MATRIX_SUMMARY ' "$stage/self-test.log" | grep -q '"pass":true' || status=1
	grep '^CHECKS_TOTAL=' "$stage/self-test.log" | grep -q 'CHECKS_FAILED=0' || status=1
	if grep -nE "$error_re" "$stage/self-test.log"; then status=1; fi
	if [ -n "$LOG_FILE" ]; then cat "$stage/version.log" "$stage/import.log" "$stage/self-test.log" >"$LOG_FILE" || status=1; fi
	[ "$status" -eq 0 ] && echo '[intent-matrix] PASS' || echo '[intent-matrix] FAIL' >&2
	[ "${KEEP_SCRATCH:-0}" = 1 ] && echo "scratch: $stage"
	exit "$status"
fi
[ -n "$OUTPUT" ] || OUTPUT=$PROJECT/work/intent-matrix-$MATRIX.json
mkdir -p "$(dirname -- "$OUTPUT")" || exit 2
OUTPUT=$(absolute_path "$OUTPUT")
if [ "$PROBE" -eq 1 ]; then
	set -- --personality-probe "--intent-actor=$INTENT_ACTOR" "--summary-out=$OUTPUT" "$provenance" \
		"--source-overlay-dirty=$dirty"
	[ -z "$SOURCE_COMMIT" ] || set -- "$@" "--source-commit=$SOURCE_COMMIT"
	run_godot "$stage/probe.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
		--script res://tools/learning_eval_lab/validate_intent_matrix.gd -- "$@" >>"$stage/probe.log" 2>&1
	rc=$?
	cat "$stage/probe.log"
	[ "$rc" -eq 0 ] || status=1
	grep '^INTENT_MATRIX_SUMMARY ' "$stage/probe.log" | grep -q '"pass":true' || status=1
	[ -s "$OUTPUT" ] || status=1
	if grep -nE "$error_re" "$stage/probe.log"; then status=1; fi
	if [ -n "$LOG_FILE" ]; then cat "$stage/version.log" "$stage/import.log" "$stage/probe.log" >"$LOG_FILE" || status=1; fi
	echo "[intent-matrix] personality probe rc=$rc output=$OUTPUT"
	[ "$status" -eq 0 ] && echo '[intent-matrix] PASS' || echo '[intent-matrix] FAIL' >&2
	[ "${KEEP_SCRATCH:-0}" = 1 ] && echo "scratch: $stage"
	exit "$status"
fi
run_one() {
	name=$1
	result=$2
	set -- "--summary-out=$result" "--matrix=$name" "--intent-actor=$INTENT_ACTOR" \
		"--source-commit=$SOURCE_COMMIT" "$provenance" "--source-overlay-dirty=$dirty"
	if [ "$name" = final ]; then
		if [ -n "$CLASSIC_REFERENCE" ]; then
			set -- "$@" "--classic-reference=$CLASSIC_REFERENCE" "--classic-reference-sha256=$CLASSIC_REFERENCE_SHA256"
		else
			set -- "$@" "--classic-out=$CLASSIC_OUT"
		fi
	fi
	run_godot "$stage/$name.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
		--script res://tools/learning_eval_lab/validate_intent_matrix.gd -- "$@" >>"$stage/$name.log" 2>&1
	rc=$?
	cat "$stage/$name.log"
	# 0 is a passing matrix and 1 a completed failing matrix; anything else,
	# including a timeout, is an incomplete run.
	[ "$rc" -eq 0 ] || status=1
	[ "$rc" -le 1 ] || incomplete=1
	grep '^INTENT_MATRIX_SUMMARY ' "$stage/$name.log" | grep -q '"pass":true' || status=1
	[ -s "$result" ] || status=1
	if grep -nE "$error_re" "$stage/$name.log"; then status=1; fi
}
incomplete=0
if [ "$MATRIX" = both ]; then
	run_one midpoint "$stage/midpoint.json"
	run_one final "$stage/final.json"
	python3 - "$stage/midpoint.json" "$stage/final.json" "$OUTPUT" <<'PY'
import json, sys
from pathlib import Path
midpoint = json.loads(Path(sys.argv[1]).read_text())
final = json.loads(Path(sys.argv[2]).read_text())
combined = {"schema": "roadstorm.learning_intent_matrix_pair.v1",
            "pass": bool(midpoint.get("pass")) and bool(final.get("pass")),
            "midpoint": midpoint, "final": final,
            "rows_executed": int(midpoint["rows_executed"]) + int(final["rows_executed"]),
            "classic_rows_executed": int(midpoint["classic_rows_executed"]) + int(final["classic_rows_executed"]),
            "wall_seconds": float(midpoint["wall_seconds"]) + float(final["wall_seconds"]),
            "m4b_acceptance_claim": False}
Path(sys.argv[3]).write_text(json.dumps(combined, sort_keys=True, separators=(",", ":"), allow_nan=False))
PY
	[ $? -eq 0 ] || status=1
else
	run_one "$MATRIX" "$OUTPUT"
fi
if [ -n "$LOG_FILE" ]; then
	: >"$LOG_FILE" || status=1
	for log in "$stage/version.log" "$stage/import.log" "$stage/midpoint.log" "$stage/final.log"; do
		[ ! -f "$log" ] || cat "$log" >>"$LOG_FILE" || status=1
	done
fi
echo "[intent-matrix] matrix=$MATRIX output=$OUTPUT actor_sha256=$(shasum -a 256 "$INTENT_ACTOR" | awk '{print $1}') incomplete=$incomplete"
[ "$status" -eq 0 ] && echo '[intent-matrix] PASS' || echo '[intent-matrix] FAIL' >&2
[ "${KEEP_SCRATCH:-0}" = 1 ] && echo "scratch: $stage"
# Exit 3 marks a refused, timed-out or otherwise incomplete matrix; exit 1 is a
# completed matrix whose gates failed.
[ "$incomplete" -eq 0 ] || exit 3
exit "$status"
