#!/bin/sh
# Stages a private frozen copy, verifies pinned Godot, imports, runs the lab,
# and deletes the copy. No shared cache, lock, source fetch or Git mutation.
set -eu
project=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd -P)
godot_bin=${ROADSTORM_GODOT:-godot}
pinned=$(sed -n 's/^version_string=//p' "$project/tools/toolchain/pin/engine.txt" | head -n 1)
[ -n "$pinned" ] && command -v "$godot_bin" >/dev/null 2>&1 || { echo "Missing pinned engine or engine pin" >&2; exit 2; }
stage=$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-drift-zones.XXXXXX")
stage=$(CDPATH= cd -- "$stage" && pwd -P)
cleanup() { rm -rf "$stage"; }
trap cleanup EXIT HUP INT TERM
cp "$project/project.godot" "$stage/"
cp -R "$project/src" "$project/content" "$project/scenes" "$stage/"
mkdir -p "$stage/tools/course_drift_zones_lab" "$stage/tmp" "$stage/cache" "$stage/config" "$stage/data"
cp "$project/tools/course_drift_zones_lab/validate.gd" "$stage/tools/course_drift_zones_lab/"
export TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/cache" XDG_CONFIG_HOME="$stage/config" XDG_DATA_HOME="$stage/data"
version=$("$godot_bin" --version)
[ "$version" = "$pinned" ] || { echo "Wrong engine: $version, expected $pinned" >&2; exit 2; }
echo "Pinned engine: $version"
timeout -k 5 60 "$godot_bin" --headless --log-file "$stage/editor-engine.log" --path "$stage" --import >"$stage/import.log" 2>&1 || { tail -n 60 "$stage/import.log"; exit 1; }
if grep -E '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Parse Error' "$stage/import.log"; then exit 1; fi
timeout -k 5 60 "$godot_bin" --headless --log-file "$stage/validator-engine.log" --path "$stage" --script res://tools/course_drift_zones_lab/validate.gd >"$stage/validate.log" 2>&1 || status=$?
status=${status:-0}
tail -n 100 "$stage/validate.log"
if grep -E '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Parse Error' "$stage/validate.log"; then status=1; fi
[ "$status" -eq 0 ] && echo "DRIFT_ZONES_LAB_PASS"
exit "$status"
