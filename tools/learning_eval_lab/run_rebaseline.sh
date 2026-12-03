#!/bin/sh
# M4B v2 plan prerequisite 2: evaluation-only re-baseline of the existing v1
# Surge and Switch actors (162 held-out rows) plus GDScript/NumPy parity.
# No training, optimization, network, installs or Git mutation. Historical
# artifacts are read only; results go to --output-dir.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
PYTHON_BIN=${ROADSTORM_PYTHON:-$PROJECT/work/learning-venv/bin/python}
STAGE_DIR=${ROADSTORM_STAGE_DIR:-$PROJECT/work/tmp}
# Plan section 14 caps the re-baseline at 10 minutes of evaluation wall time.
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-600}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
OUTPUT_DIR=""
SOURCE_COMMIT=""
usage() { printf '%s\n' 'Usage: run_rebaseline.sh --output-dir DIR [--project DIR] [--godot BIN] [--python BIN] [--stage-dir DIR] [--timeout SECONDS] [--source-commit SHA]'; }
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--python) PYTHON_BIN=$2; shift 2 ;;
	--stage-dir) STAGE_DIR=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	--output-dir) OUTPUT_DIR=$2; shift 2 ;;
	--source-commit) SOURCE_COMMIT=$2; shift 2 ;;
	-h|--help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done
[ -n "$OUTPUT_DIR" ] || { usage >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
[ -x "$PYTHON_BIN" ] || { echo "Python not found: $PYTHON_BIN" >&2; exit 2; }
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "Godot not found: $GODOT_BIN" >&2; exit 2
fi
mkdir -p "$OUTPUT_DIR" "$STAGE_DIR" || exit 2
OUTPUT_DIR=$(CDPATH= cd -- "$OUTPUT_DIR" && pwd)
[ -d "$(dirname -- "$LOCK_FILE")" ] || mkdir -p "$(dirname -- "$LOCK_FILE")" || exit 2
stage=$(mktemp -d "$STAGE_DIR/rebaseline-stage.XXXXXX") || exit 2
cleanup() { [ "${KEEP_SCRATCH:-0}" = 1 ] || rm -rf "$stage"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$stage/src" "$stage/home" "$stage/tmp" "$stage/xdg_cache" "$stage/xdg_data" "$stage/xdg_config" || exit 2
# The committed source supplies the repaired v1 bridge, simulation and actors.
# Only this evaluation-lab directory is overlaid; differing files are recorded.
source_sha=$(git -C "$PROJECT" rev-parse --verify "${SOURCE_COMMIT:-HEAD}^{commit}") || exit 2
git -C "$PROJECT" archive --format=tar "$source_sha" >"$stage/source.tar" || exit 2
tar -xf "$stage/source.tar" -C "$stage/src" || exit 2
dirty=""
for file in $(cd "$SCRIPT_DIR" && find . -type f ! -name '.DS_Store' ! -path '*/__pycache__/*' | sort); do
	cmp -s "$SCRIPT_DIR/$file" "$stage/src/tools/learning_eval_lab/${file#./}" 2>/dev/null || dirty=${dirty:+$dirty,}tools/learning_eval_lab/${file#./}
done
rm -rf "$stage/src/tools/learning_eval_lab" || exit 2
cp -R "$SCRIPT_DIR" "$stage/src/tools/learning_eval_lab" || exit 2
find "$stage/src" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
run_godot() {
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
version=$(run_godot "$GODOT_BIN" --version 2>&1) || exit 2
printf '%s\n' "$version" | grep -q '4\.7\.2\.stable\.official\.ed1daf0bf' || {
	echo "engine is not pinned 4.7.2.stable.official.ed1daf0bf: $version" >&2; exit 2; }
archive_sha=$(shasum -a 256 "$stage/source.tar" | awk '{print $1}')
{
	echo "[rebaseline] engine $version"
	echo "[rebaseline] frozen source $source_sha"
	echo "[rebaseline] source archive sha256 $archive_sha"
	echo "[rebaseline] overlay paths differing from source: ${dirty:-none}"
} | tee "$OUTPUT_DIR/provenance.txt"
run_godot "$GODOT_BIN" --headless --path "$stage/src" --import >"$stage/import.log" 2>&1 || {
	echo 'import failed'; tail -n 40 "$stage/import.log" >&2; exit 1; }
if grep -nE "$error_re" "$stage/import.log"; then echo 'import errors' >&2; exit 1; fi
status=0
started_at=$(date +%s)
run_godot "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage/src" \
	--script res://tools/learning_eval_lab/rebaseline_v1_styles.gd -- \
	--summary-out="$OUTPUT_DIR/rebaseline-summary.json" \
	--parity-samples-out="$OUTPUT_DIR/parity-samples.jsonl" >"$OUTPUT_DIR/rebaseline.log" 2>&1
rc=$?
elapsed=$(($(date +%s) - started_at))
echo "[rebaseline] evaluation rc=$rc wall_seconds=$elapsed timeout_seconds=$TIMEOUT_S"
[ "$rc" -eq 0 ] || status=1
[ "$rc" -ne 124 ] || echo '[rebaseline] evaluation exceeded the 10-minute cap: incomplete evidence' >&2
if grep -nE "$error_re" "$OUTPUT_DIR/rebaseline.log"; then status=1; fi
grep '^REBASELINE_SUMMARY ' "$OUTPUT_DIR/rebaseline.log" | grep -q '"ok":true' || status=1
if [ -s "$OUTPUT_DIR/rebaseline-summary.json" ] && [ -s "$OUTPUT_DIR/parity-samples.jsonl" ]; then
	env PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$stage/src/tools/learning_pilot" "$PYTHON_BIN" \
		"$stage/src/tools/learning_eval_lab/rebaseline_parity.py" --samples "$OUTPUT_DIR/parity-samples.jsonl" \
		--summary "$OUTPUT_DIR/rebaseline-summary.json" --actor-root "$stage/src/tools/learning_pilot/artifacts" \
		--output "$OUTPUT_DIR/parity.json" || status=1
else
	echo '[rebaseline] no summary or parity samples; parity not computed' >&2
	status=1
fi
grep '^REBASELINE_SUMMARY ' "$OUTPUT_DIR/rebaseline.log" | tail -n 1
[ "$status" -eq 0 ] && echo '[rebaseline] PASS (162 rows executed, parity within 1e-4)' || echo '[rebaseline] FAIL' >&2
exit "$status"
