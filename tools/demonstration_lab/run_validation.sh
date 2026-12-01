#!/bin/sh
# Private plain-source demonstration lab. No installs, network or Git mutation.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
STAGE_DIR=${ROADSTORM_STAGE_DIR:-$PROJECT/work/tmp}
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-300}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
LOG_FILE=""
usage() { printf '%s\n' 'Usage: run_validation.sh [--project DIR] [--godot BIN] [--stage-dir DIR] [--timeout SECONDS] [--log FILE]'; }
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--stage-dir) STAGE_DIR=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	-h|--help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "Godot not found: $GODOT_BIN" >&2; exit 2
fi
[ -d "$(dirname -- "$LOCK_FILE")" ] || mkdir -p "$(dirname -- "$LOCK_FILE")" || exit 2
mkdir -p "$STAGE_DIR" || exit 2
stage=$(mktemp -d "$STAGE_DIR/demonstration-lab-stage.XXXXXX") || exit 2
cleanup() { [ "${KEEP_SCRATCH:-0}" = 1 ] || rm -rf "$stage"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$stage/src" "$stage/home" "$stage/tmp" "$stage/xdg_cache" "$stage/xdg_data" "$stage/xdg_config"
tar -cf "$stage/source.tar" -C "$PROJECT" --exclude=./.git --exclude=./.godot --exclude=./work --exclude=./build . || exit 2
tar -xf "$stage/source.tar" -C "$stage/src" || exit 2
rm -rf "$stage/src/tools/demonstration_lab" "$stage/src/tools/learning_toolchain"
cp -R "$SCRIPT_DIR" "$stage/src/tools/demonstration_lab" || exit 2
cp -R "$PROJECT/tools/learning_toolchain" "$stage/src/tools/learning_toolchain" || exit 2
find "$stage/src" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
run_godot() {
	_out=$1; shift
	if [ "$(uname -s)" = Darwin ] && [ -x /usr/bin/lockf ]; then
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
echo "[demonstration] engine $version"
echo "[demonstration] source archive sha256 $(shasum -a 256 "$stage/source.tar" | awk '{print $1}')"
run_godot "$stage/import.log" "$GODOT_BIN" --headless --path "$stage/src" --import >>"$stage/import.log" 2>&1 || {
	echo 'import failed'; tail -n 40 "$stage/import.log" >&2; exit 1; }
if grep -nE "$error_re" "$stage/import.log"; then echo 'import errors' >&2; exit 1; fi
# A clean checkout may still contain the historical small corpus. Generate in
# the private stage and validate that fresh artifact; never compare it to the
# possibly stale tracked JSONL or its old digest.
status=0
run_godot "$stage/generate.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
	--script res://tools/demonstration_lab/generate_corpus.gd >>"$stage/generate.log" 2>&1 || status=1
if grep -nE "$error_re" "$stage/generate.log"; then status=1; fi
grep '^DEMONSTRATION_GENERATION_SUMMARY ' "$stage/generate.log" | grep -q '"teacher_refusals":0' || status=1
grep '^DEMONSTRATION_GENERATION_SUMMARY ' "$stage/generate.log" | grep -q '"rejected_steps":0' || status=1
actual=$(shasum -a 256 "$stage/src/tools/demonstration_lab/classic_demonstrations.jsonl" | awk '{print $1}')
recorded=$(awk -F '"' '/"corpus_sha256"/ {print $4; exit}' "$stage/src/tools/demonstration_lab/classic_demonstrations.jsonl.meta.json")
[ -n "$actual" ] && [ "$actual" = "$recorded" ] || {
	echo 'regenerated corpus does not match its fresh metadata digest' >&2; status=1; }
echo "[demonstration] regenerated corpus sha256 $actual"
cat "$stage/generate.log"
run_godot "$stage/validate.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
	--script res://tools/demonstration_lab/validate_corpus.gd >>"$stage/validate.log" 2>&1 || status=1
if grep -nE "$error_re" "$stage/validate.log"; then status=1; fi
grep '^DEMONSTRATION_VALIDATION_SUMMARY ' "$stage/validate.log" | grep -q '"pass":true' || status=1
cat "$stage/validate.log"
run_godot "$stage/probe.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
	--script res://tools/demonstration_lab/failure_probe.gd >>"$stage/probe.log" 2>&1
probe_rc=$?
if [ "$probe_rc" -ne 73 ] || ! grep '^DEMONSTRATION_FAILURE_PROBE ' "$stage/probe.log" | grep -q '"pass":false'; then
	echo "failure probe did not fail as expected (rc=$probe_rc, expected 73)" >&2; status=1
fi
if grep -nE "$error_re" "$stage/probe.log"; then status=1; fi
cat "$stage/probe.log"
if [ -n "$LOG_FILE" ]; then
	cat "$stage/generate.log" "$stage/validate.log" "$stage/probe.log" >"$LOG_FILE" || status=1
fi
if [ "$status" -eq 0 ]; then echo '[demonstration] PASS'; else echo '[demonstration] FAIL' >&2; fi
[ "${KEEP_SCRATCH:-0}" = 1 ] && echo "scratch: $stage"
exit "$status"
