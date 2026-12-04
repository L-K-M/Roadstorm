#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)"
PROJECT="$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd -P)"
GODOT="${GODOT_BIN:-godot}"
RUN_ROOT="${ROADSTORM_COSMETIC_RACE_RUN_ROOT:-$PROJECT/work/cosmetic_race_integration_lab}"
PINNED="4.7.2.stable.official.ed1daf0bf"

command -v "$GODOT" >/dev/null 2>&1 || { printf '%s\n' "Godot binary not found: $GODOT" >&2; exit 2; }
command -v timeout >/dev/null 2>&1 || { printf '%s\n' "timeout is required" >&2; exit 2; }
command -v python3 >/dev/null 2>&1 || { printf '%s\n' "python3 is required" >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { printf '%s\n' "not a project root" >&2; exit 2; }

actual="$("$GODOT" --version)"
[ "$actual" = "$PINNED" ] || { printf '%s\n' "Expected Godot $PINNED, got $actual" >&2; exit 2; }

mkdir -p "$RUN_ROOT"
RUN_DIR="$(mktemp -d "$RUN_ROOT/run.XXXXXX")"
STAGE="$RUN_DIR/stage"
mkdir -p "$STAGE" "$RUN_DIR/tmp" "$RUN_DIR/data" "$RUN_DIR/config" "$RUN_DIR/cache"
export TMPDIR="$RUN_DIR/tmp"
export XDG_DATA_HOME="$RUN_DIR/data"
export XDG_CONFIG_HOME="$RUN_DIR/config"
export XDG_CACHE_HOME="$RUN_DIR/cache"

main_cache_before=absent
[ ! -d "$PROJECT/.godot" ] || main_cache_before=present
cleanup() {
	rm -rf "$STAGE" "$RUN_DIR/tmp" "$RUN_DIR/data" "$RUN_DIR/config" "$RUN_DIR/cache"
}
trap cleanup EXIT
trap 'exit 143' HUP INT TERM

tar -C "$PROJECT" \
	--exclude='./work' \
	--exclude='./build' \
	--exclude='./dist' \
	--exclude='./captures/tmp' \
	--exclude='./saves' \
	--exclude='.godot' \
	--exclude='__pycache__' \
	--exclude='*.py[cod]' \
	--exclude='.DS_Store' \
	--exclude='.idea' \
	--exclude='.vscode' \
	--exclude='.env' \
	--exclude='.env.*' \
	-cf - . | tar -C "$STAGE" -xf -

run_godot() {
	local limit="$1"
	local log="$2"
	shift 2
	if timeout -k 5 "$limit" "$@" >"$log" 2>&1; then
		return 0
	else
		local rc=$?
		printf '%s\n' "command failed rc=$rc log=$log" >&2
		return "$rc"
	fi
}

check_engine_log() {
	local log="$1"
	if grep -Eq '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|Parse Error|Failed to load script|ObjectDB instances were leaked|Leaked instance:' "$log"; then
		printf '%s\n' "engine errors or leaks in $log" >&2
		return 1
	fi
}

run_godot 240 "$RUN_DIR/import.log" "$GODOT" --headless --path "$STAGE" --import
check_engine_log "$RUN_DIR/import.log"

run_godot 180 "$RUN_DIR/enabled.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/cosmetic_race_integration_lab/validate_cosmetic_race_integration.gd \
	-- --cosmetic-enabled=1 --output="$RUN_DIR/enabled.json"
check_engine_log "$RUN_DIR/enabled.log"

run_godot 180 "$RUN_DIR/disabled.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/cosmetic_race_integration_lab/validate_cosmetic_race_integration.gd \
	-- --cosmetic-enabled=0 --output="$RUN_DIR/disabled.json"
check_engine_log "$RUN_DIR/disabled.log"

python3 - "$RUN_DIR/enabled.json" "$RUN_DIR/disabled.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    enabled = json.load(handle)
with open(sys.argv[2], encoding="utf-8") as handle:
    disabled = json.load(handle)

assert enabled["pass"] and enabled["checks_failed"] == 0
assert disabled["pass"] and disabled["checks_failed"] == 0
assert enabled["trace"] == disabled["trace"]
assert enabled["cosmetic"]["active"] is True
assert disabled["cosmetic"]["active"] is False
required = {
    "live_jolt_feed_event_consumed_with_tick_evidence",
    "live_jolt_wall_contact_mapping_envelope",
    "prepared_impact_region_boundary_controls",
    "conservative_frustum_aabb_intersection",
    "missing_camera_does_not_freeze_debris_lifetime",
    "multiple_same_frame_events_exactly_once",
    "recovery_repairs_only_committed_car_and_keeps_debris",
    "pause_freezes_debris_and_race",
    "visibility_freshness_and_complete_camera_batches",
    "teardown_clears_controller_and_debris",
    "practice_grid_restart_repairs_and_keeps_debris",
}
names = {row["case"] for row in enabled["case_results"]}
assert required <= names, required - names
print("COSMETIC_RACE_TRACE_IDENTICAL " + enabled["trace"]["trace_sha256"])
print("COSMETIC_RACE_ENABLED_CHECKS " + str(enabled["checks"]))
print("COSMETIC_RACE_DISABLED_CHECKS " + str(disabled["checks"]))
PY

set +e
run_godot 180 "$RUN_DIR/failure-control.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" \
	--script res://tools/cosmetic_race_integration_lab/validate_cosmetic_race_integration.gd \
	-- --cosmetic-enabled=1 --fail-case=multiple_same_frame_events_exactly_once \
	--output="$RUN_DIR/failure-control.json"
failure_rc=$?
set -e
check_engine_log "$RUN_DIR/failure-control.log"
[ "$failure_rc" -ne 0 ] || { printf '%s\n' "failure control unexpectedly passed" >&2; exit 1; }
python3 - "$RUN_DIR/failure-control.json" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as handle:
    result = json.load(handle)
assert result["pass"] is False and result["checks_failed"] > 0
PY

grep '^COSMETIC_RACE_INTEGRATION_SUMMARY ' "$RUN_DIR/enabled.log" >"$RUN_DIR/enabled-summary.log"
grep '^COSMETIC_RACE_INTEGRATION_SUMMARY ' "$RUN_DIR/disabled.log" >"$RUN_DIR/disabled-summary.log"
rm -rf "$STAGE"
[ ! -e "$STAGE" ] || { printf '%s\n' "staged project was not cleaned" >&2; exit 1; }
main_cache_after=absent
[ ! -d "$PROJECT/.godot" ] || main_cache_after=present
[ "$main_cache_before" = "$main_cache_after" ] || { printf '%s\n' "main checkout cache changed" >&2; exit 1; }
printf 'COSMETIC_RACE_INTEGRATION_VALIDATION_PASS run_dir=%s failure_control_rc=%s stage_cleanup=pass main_cache_unchanged=%s\n' \
	"$RUN_DIR" "$failure_rc" "$main_cache_after"
