#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
GODOT=${1:-godot}
if [ "$#" -gt 0 ]; then shift; fi
PINNED=4.7.2.stable.official.ed1daf0bf
actual=$("$GODOT" --version)
if [ "$actual" != "$PINNED" ]; then
	printf 'drift_style_policy: expected Godot %s, got %s\n' "$PINNED" "$actual" >&2
	exit 2
fi
STAGE=$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-drift-style.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT HUP INT TERM
mkdir -p "$STAGE/cache" "$STAGE/data" "$STAGE/config" "$STAGE/tmp" "$STAGE/project"
cp -R "$ROOT/src" "$ROOT/content" "$ROOT/project.godot" "$STAGE/project/"
mkdir -p "$STAGE/project/tools/drift_style_policy_lab"
cp "$ROOT/tools/drift_style_policy_lab/validate_drift_style_policy.gd" "$STAGE/project/tools/drift_style_policy_lab/"
XDG_CACHE_HOME="$STAGE/cache" XDG_DATA_HOME="$STAGE/data" XDG_CONFIG_HOME="$STAGE/config" TMPDIR="$STAGE/tmp" \
	timeout -k 5 120 "$GODOT" --headless --log-file "$STAGE/editor.log" --path "$STAGE/project" --editor --import >"$STAGE/import.log" 2>&1 || {
		cat "$STAGE/import.log" >&2
		exit 1
	}
XDG_CACHE_HOME="$STAGE/cache" XDG_DATA_HOME="$STAGE/data" XDG_CONFIG_HOME="$STAGE/config" TMPDIR="$STAGE/tmp" \
	timeout -k 5 45 "$GODOT" --headless --log-file "$STAGE/engine.log" --path "$STAGE/project" --script tools/drift_style_policy_lab/validate_drift_style_policy.gd "$@"