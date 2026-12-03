#!/bin/sh
# Bounded, isolated validation for the original Roadstorm UI font.
#
# Stages only the font and this lab into an ignored job directory, verifies the
# deterministic generator, lexical coverage and outline contour validity,
# imports/runs pinned Godot, and proves that the Godot, coverage and contour
# validators reject deliberate bad inputs. No shared .godot cache is touched.
set -eu

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT="$(cd "$SCRIPT_DIR/../.." && pwd)"
JOB_DIR=${ROADSTORM_FONT_JOB_DIR:-$PROJECT/work/agents/3e7670db-5597-4d7b-97f3-2eb438be9cdc}
PYTHON_BIN=${ROADSTORM_PYTHON:-$PROJECT/work/learning-venv/bin/python}
GODOT_BIN=${ROADSTORM_GODOT:-$PROJECT/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
PINNED_VERSION="4.7.2.stable.official.ed1daf0bf"

usage() {
	cat <<'EOF'
Usage: tools/font_lab/run_validation.sh [options]

Options:
  --godot <path>    Pinned Godot editor binary
  --python <path>   Python with fontTools 4.69.1 and Pillow
  --job-dir <path>  Ignored scratch/report directory
  -h, --help        Show this help

Environment equivalents: ROADSTORM_GODOT, ROADSTORM_PYTHON,
ROADSTORM_FONT_JOB_DIR, ROADSTORM_GODOT_LOCK.
EOF
}

while [ $# -gt 0 ]; do
	case "$1" in
		--godot)
			[ $# -ge 2 ] || { echo "run_validation: --godot needs a path" >&2; exit 2; }
			GODOT_BIN=$2
			shift 2
			;;
		--python)
			[ $# -ge 2 ] || { echo "run_validation: --python needs a path" >&2; exit 2; }
			PYTHON_BIN=$2
			shift 2
			;;
		--job-dir)
			[ $# -ge 2 ] || { echo "run_validation: --job-dir needs a path" >&2; exit 2; }
			JOB_DIR=$2
			shift 2
			;;
		-h|--help)
			usage
			exit 0
			;;
		*)
			echo "run_validation: unknown argument: $1" >&2
			usage >&2
			exit 2
			;;
	esac
done

for tool in git cp mkdir rm grep shasum timeout lockf env tr awk; do
	command -v "$tool" >/dev/null 2>&1 || { echo "run_validation: missing tool: $tool" >&2; exit 2; }
done
[ -x "$PYTHON_BIN" ] || { echo "run_validation: Python is not executable: $PYTHON_BIN" >&2; exit 2; }
[ -x "$GODOT_BIN" ] || { echo "run_validation: Godot is not executable: $GODOT_BIN" >&2; exit 2; }

RUN_DIR="$JOB_DIR/font-lab-run"
STAGE="$RUN_DIR/stage"
LOGS="$RUN_DIR/logs"
HOME_DIR="$RUN_DIR/home"
TMP_DIR="$RUN_DIR/tmp"
XDG_DATA="$RUN_DIR/xdg-data"
XDG_CONFIG="$RUN_DIR/xdg-config"
XDG_CACHE="$RUN_DIR/xdg-cache"
rm -rf "$RUN_DIR"
mkdir -p "$STAGE/assets/fonts" "$LOGS" "$HOME_DIR" "$TMP_DIR" "$XDG_DATA" "$XDG_CONFIG" "$XDG_CACHE"

CHECKOUT_SHA=$(git -C "$PROJECT" rev-parse HEAD)
SOURCE_SHA=$($PYTHON_BIN -c 'import json, sys; print(json.load(open(sys.argv[1]))["repository_source_sha"] or "")' "$PROJECT/assets/fonts/roadstorm_ui_manifest.json")
FONT_SHA=$(shasum -a 256 "$PROJECT/assets/fonts/roadstorm_ui.ttf" | awk '{print $1}')
GLYPH_SHA=$(shasum -a 256 "$PROJECT/assets/fonts/roadstorm_ui_glyphs.json" | awk '{print $1}')
GENERATOR_SHA=$(shasum -a 256 "$PROJECT/tools/font_lab/generate_font.py" | awk '{print $1}')

cp "$PROJECT/assets/fonts/roadstorm_ui.ttf" "$STAGE/assets/fonts/roadstorm_ui.ttf"
cp "$PROJECT/assets/fonts/roadstorm_ui_manifest.json" "$STAGE/assets/fonts/roadstorm_ui_manifest.json"
cp "$PROJECT/tools/font_lab/font_lab_project.godot" "$STAGE/project.godot"
mkdir -p "$STAGE/tools/font_lab"
cp "$PROJECT/tools/font_lab/font_lab.gd" "$STAGE/tools/font_lab/font_lab.gd"

FONTTOOLS_VERSION=$($PYTHON_BIN -c 'import fontTools; print(fontTools.__version__)')
[ "$FONTTOOLS_VERSION" = "4.69.1" ] || {
	echo "run_validation: expected fontTools 4.69.1, got $FONTTOOLS_VERSION" >&2
	exit 2
}

echo "[font-lab] checkout sha: $CHECKOUT_SHA"
echo "[font-lab] recorded font source sha (provenance): $SOURCE_SHA"
echo "[font-lab] font sha256: $FONT_SHA"
echo "[font-lab] scratch: $RUN_DIR"

$PYTHON_BIN "$PROJECT/tools/font_lab/generate_font.py" \
	--glyphs "$PROJECT/assets/fonts/roadstorm_ui_glyphs.json" \
	--output "$PROJECT/assets/fonts/roadstorm_ui.ttf" \
	--manifest "$PROJECT/assets/fonts/roadstorm_ui_manifest.json" \
	--verify >"$LOGS/generator-verify.json"

TMPDIR="$TMP_DIR" $PYTHON_BIN -m unittest discover \
	-s "$PROJECT/tools/font_lab" -p 'test_*.py' -v >"$LOGS/verification-tests.txt" 2>&1

$PYTHON_BIN "$PROJECT/tools/font_lab/validate_coverage.py" \
	--root "$PROJECT" --font "$PROJECT/assets/fonts/roadstorm_ui.ttf" --json \
	>"$LOGS/coverage.json"

NEGATIVE_ROOT="$RUN_DIR/coverage-negative"
mkdir -p "$NEGATIVE_ROOT/src" "$NEGATIVE_ROOT/scenes"
printf '%s\n' '[node name="NegativeCoverage" type="Label"]' 'text = "unsupported snowman: ☃"' >"$NEGATIVE_ROOT/scenes/negative.tscn"
set +e
$PYTHON_BIN "$PROJECT/tools/font_lab/validate_coverage.py" \
	--root "$NEGATIVE_ROOT" --font "$PROJECT/assets/fonts/roadstorm_ui.ttf" --json \
	>"$LOGS/coverage-negative.json" 2>"$LOGS/coverage-negative.stderr"
COVERAGE_NEGATIVE_RC=$?
set -e
[ "$COVERAGE_NEGATIVE_RC" -eq 1 ] || {
	echo "run_validation: coverage negative control returned $COVERAGE_NEGATIVE_RC, expected 1" >&2
	exit 1
}
grep -Fq '"status": "fail"' "$LOGS/coverage-negative.json"
grep -Fq 'U+2603' "$LOGS/coverage-negative.json"

$PYTHON_BIN "$PROJECT/tools/font_lab/validate_contours.py" \
	--font "$PROJECT/assets/fonts/roadstorm_ui.ttf" --json >"$LOGS/contours.json"
grep -Fq '"status": "pass"' "$LOGS/contours.json"

# Negative control: the malformed m and G recipes from font revision 1.000.
CONTOUR_NEGATIVE_FONT="$RUN_DIR/contours-negative.ttf"
$PYTHON_BIN -c 'import sys; sys.path.insert(0, sys.argv[1]); from test_contours import write_head_defect_font; write_head_defect_font(sys.argv[2])' \
	"$PROJECT/tools/font_lab" "$CONTOUR_NEGATIVE_FONT"
set +e
$PYTHON_BIN "$PROJECT/tools/font_lab/validate_contours.py" \
	--font "$CONTOUR_NEGATIVE_FONT" --json \
	>"$LOGS/contours-negative.json" 2>"$LOGS/contours-negative.stderr"
CONTOUR_NEGATIVE_RC=$?
set -e
[ "$CONTOUR_NEGATIVE_RC" -eq 1 ] || {
	echo "run_validation: contour negative control returned $CONTOUR_NEGATIVE_RC, expected 1" >&2
	exit 1
}
grep -Fq '"failing_characters": "Gm"' "$LOGS/contours-negative.json"

run_engine() {
	log=$1
	shift
	timeout -k 5 700 /usr/bin/lockf -k -w -t 600 "$LOCK_FILE" \
		env HOME="$HOME_DIR" TMPDIR="$TMP_DIR" \
		XDG_DATA_HOME="$XDG_DATA" XDG_CONFIG_HOME="$XDG_CONFIG" XDG_CACHE_HOME="$XDG_CACHE" \
		timeout -k 5 120 "$GODOT_BIN" "$@" >"$log" 2>&1
	return $?
}

if ! run_engine "$LOGS/version.txt" --version; then
	echo "run_validation: pinned Godot version probe failed" >&2
	exit 2
fi
ACTUAL_VERSION=$(tr -d '\r\n' <"$LOGS/version.txt")
[ "$ACTUAL_VERSION" = "$PINNED_VERSION" ] || {
	echo "run_validation: expected Godot $PINNED_VERSION, got $ACTUAL_VERSION" >&2
	exit 2
}

if ! run_engine "$LOGS/import.txt" --headless --path "$STAGE" --import; then
	echo "run_validation: isolated Godot import failed" >&2
	cat "$LOGS/import.txt" >&2
	exit 1
fi

if ! run_engine "$LOGS/font-lab.txt" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/font_lab/font_lab.gd; then
	echo "run_validation: FontFile lab failed" >&2
	cat "$LOGS/font-lab.txt" >&2
	exit 1
fi
grep -Fq 'FONT_LAB_PASS' "$LOGS/font-lab.txt"
if grep -Eq 'SCRIPT ERROR|(^|[[:space:]])ERROR:' "$LOGS/font-lab.txt"; then
	echo "run_validation: FontFile lab logged an engine/script error" >&2
	exit 1
fi

set +e
run_engine "$LOGS/font-lab-negative.txt" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/font_lab/font_lab.gd -- --expected-glyph-count=84
GODOT_NEGATIVE_RC=$?
set -e
[ "$GODOT_NEGATIVE_RC" -eq 3 ] || {
	echo "run_validation: Godot negative control returned $GODOT_NEGATIVE_RC, expected 3" >&2
	cat "$LOGS/font-lab-negative.txt" >&2
	exit 1
}
grep -Fq 'FONT_LAB_FAIL' "$LOGS/font-lab-negative.txt"
grep -Fq 'failed=1' "$LOGS/font-lab-negative.txt"

PROOF_PATH="$JOB_DIR/proof-sheet.png"
$PYTHON_BIN "$PROJECT/tools/font_lab/render_proof.py" \
	--font "$STAGE/assets/fonts/roadstorm_ui.ttf" --output "$PROOF_PATH" \
	>"$LOGS/proof-sheet.json"

PROOF_SHA=$(shasum -a 256 "$PROOF_PATH" | awk '{print $1}')
COVERAGE_SHA=$(shasum -a 256 "$LOGS/coverage.json" | awk '{print $1}')
CONTOURS_SHA=$(shasum -a 256 "$LOGS/contours.json" | awk '{print $1}')
MANIFEST_SHA=$(shasum -a 256 "$PROJECT/assets/fonts/roadstorm_ui_manifest.json" | awk '{print $1}')

cat >"$JOB_DIR/font-lab-summary.json" <<EOF
{
  "status": "pass",
  "checkout_sha": "$CHECKOUT_SHA",
  "recorded_font_source_sha": "$SOURCE_SHA",
  "source_sha_role": "provenance; not substituted during deterministic verification",
  "godot_version": "$ACTUAL_VERSION",
  "fonttools_version": "$FONTTOOLS_VERSION",
  "font_sha256": "$FONT_SHA",
  "glyph_source_sha256": "$GLYPH_SHA",
  "generator_sha256": "$GENERATOR_SHA",
  "manifest_sha256": "$MANIFEST_SHA",
  "coverage_report_sha256": "$COVERAGE_SHA",
  "coverage_status": "pass",
  "coverage_negative_control_rc": $COVERAGE_NEGATIVE_RC,
  "contour_status": "pass",
  "contour_report_sha256": "$CONTOURS_SHA",
  "contour_negative_control_rc": $CONTOUR_NEGATIVE_RC,
  "godot_lab_status": "pass",
  "godot_negative_control_rc": $GODOT_NEGATIVE_RC,
  "proof_sheet": "$PROOF_PATH",
  "proof_sheet_sha256": "$PROOF_SHA",
  "visual_approval": "not claimed; coordinator image review remains separate"
}
EOF

echo "[font-lab] PASS: deterministic build, coverage, contour validity, pinned FontFile lab, and negative controls"
echo "[font-lab] proof sheet: $PROOF_PATH"
echo "[font-lab] summary: $JOB_DIR/font-lab-summary.json"
