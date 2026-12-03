#!/bin/sh
# Isolated, pinned-Godot real-filesystem Career cup contract lab.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SOURCE=$(CDPATH= cd -- "$HERE/../.." && pwd)
JOB=${ROADSTORM_JOB_DIR:-"$SOURCE/work/career-cup-lab"}
GODOT=${ROADSTORM_GODOT:-/opt/homebrew/bin/godot}
PINNED=${ROADSTORM_GODOT_VERSION:-4.7.2.stable.official.ed1daf0bf}
mkdir -p "$JOB"
STAGE=$(mktemp -d "$JOB/stage.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT HUP INT TERM
cp -R "$SOURCE/src" "$SOURCE/content" "$STAGE/"
mkdir -p "$STAGE/tools"
cp -R "$HERE" "$STAGE/tools/career_cup_lab"
cp "$HERE/lab_project.godot" "$STAGE/project.godot"
export HOME="$STAGE/home" TMPDIR="$STAGE/tmp" XDG_CACHE_HOME="$STAGE/cache" XDG_CONFIG_HOME="$STAGE/config" XDG_DATA_HOME="$STAGE/data"
mkdir -p "$HOME" "$TMPDIR" "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"
actual=$($GODOT --version)
[ "$actual" = "$PINNED" ] || { echo "Unpinned Godot: $actual" >&2; exit 2; }
echo "engine=$actual stage=$STAGE"
python3 -c 'import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:], timeout=45).returncode)' "$GODOT" --headless --path "$STAGE" --import >"$JOB/import.log" 2>&1
python3 -c 'import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:], timeout=45).returncode)' "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/career_cup_lab/validate_career_cup.gd >"$JOB/validation.log" 2>&1 || { rc=$?; tail -n 80 "$JOB/validation.log"; exit "$rc"; }
grep -E '^(CAREER_CUP_SUMMARY|FAIL:|SCRIPT ERROR|ERROR:)' "$JOB/validation.log"
! grep -Eq '^(SCRIPT ERROR|ERROR:|FAIL:)' "$JOB/validation.log"
grep -q '^CAREER_CUP_SUMMARY .*"pass":true' "$JOB/validation.log"
echo "PASS logs=$JOB"
