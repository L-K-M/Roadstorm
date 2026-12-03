#!/usr/bin/env bash
# Checks route-owned surge predicates and their DriveLab integration privately.
set -euo pipefail

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
godot=${1:-${ROADSTORM_GODOT:-godot}}
stage=$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-surge.XXXXXX")
stage=$(CDPATH= cd -- "$stage" && pwd -P)
trap 'rm -rf "$stage"' EXIT
trap 'exit 143' HUP INT TERM
mkdir -p "$stage/project" "$stage/home" "$stage/tmp" "$stage/cache" "$stage/config" "$stage/data"
git -C "$root" archive HEAD | tar -xf - -C "$stage/project"
mkdir -p "$stage/project/tools/surge_policy_lab"
cp "$root/src/simulation/surge_policy.gd" "$stage/project/src/simulation/"
cp "$root/src/laboratory/drive_lab.gd" "$stage/project/src/laboratory/"
cp "$root/tools/surge_policy_lab/validate_surge_policy.gd" "$stage/project/tools/surge_policy_lab/"
cd "$stage/project"
export HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/cache"
export XDG_CONFIG_HOME="$stage/config" XDG_DATA_HOME="$stage/data"

timeout -k 5 10 "$godot" --version | grep -Fx '4.7.2.stable.official.ed1daf0bf'
timeout -k 5 120 "$godot" --headless --path "$stage/project" --import >"$stage/import.log" 2>&1
validate() {
	timeout -k 5 45 "$godot" --headless --path "$stage/project" \
		--script res://tools/surge_policy_lab/validate_surge_policy.gd "$@"
}
validate >"$stage/checks.log" 2>&1
grep -E '^surge_policy checks=[1-9][0-9]* failures=0$' "$stage/checks.log"
rc=0
validate -- --deliberate-failure >"$stage/negative.log" 2>&1 || rc=$?
test "$rc" -eq 3
grep -F 'surge_policy checks=1 failures=1' "$stage/negative.log"
if grep -Ei 'SCRIPT ERROR|Parse Error|^ERROR:|^FATAL| leaked at exit' "$stage/"*.log; then
	exit 1
fi
