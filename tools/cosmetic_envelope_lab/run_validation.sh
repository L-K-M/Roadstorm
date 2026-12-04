#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)"
PROJECT="$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd -P)"
GODOT="${GODOT_BIN:-godot}"
RUN_ROOT="${ROADSTORM_COSMETIC_ENVELOPE_RUN_ROOT:-$PROJECT/work/cosmetic_envelope_lab}"
PINNED="4.7.2.stable.official.ed1daf0bf"
BASELINE=0

for argument in "$@"; do
	case "$argument" in
		--baseline)
			BASELINE=1
			;;
		-h | --help)
			printf '%s\n' 'Usage: run_validation.sh [--baseline]'
			exit 0
			;;
		*)
			printf 'unknown argument: %s\n' "$argument" >&2
			exit 2
			;;
	esac
done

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

python3 - "$SCRIPT_DIR/validate_cosmetic_envelope_e2e.gd" <<'PY'
import re
import sys

path = sys.argv[1]
text = open(path, encoding="utf-8").read()
patterns = [
    r"ImpactEvent\.Builder",
    r"Impact\.Builder",
    r"Support\.make_event",
    r"ledger\.publish\s*\(",
    r"last_impact_report\s*=(?!=)",
]
matches = []
for pattern in patterns:
    matches.extend(re.findall(pattern, text))
if matches:
    raise SystemExit("synthetic event API references found: " + repr(matches))
print("COSMETIC_ENVELOPE_SYNTHETIC_EVENT_API_MATCHES 0")
PY

run_godot 240 "$RUN_DIR/import.log" "$GODOT" --headless --path "$STAGE" --import
check_engine_log "$RUN_DIR/import.log"

if [ "$BASELINE" -eq 1 ]; then
	set +e
	run_godot 180 "$RUN_DIR/baseline-e2e.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" \
		--script res://tools/cosmetic_envelope_lab/validate_cosmetic_envelope_e2e.gd \
		-- --cosmetic-enabled=1 --output="$RUN_DIR/baseline-e2e.json"
	baseline_rc=$?
	set -e
	check_engine_log "$RUN_DIR/baseline-e2e.log"
	[ "$baseline_rc" -ne 0 ] || { printf '%s\n' "baseline unexpectedly passed" >&2; exit 1; }
	python3 - "$RUN_DIR/baseline-e2e.json" "$baseline_rc" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    result = json.load(handle)
assert int(sys.argv[2]) != 0
assert result["pass"] is False and result["checks_failed"] > 0
rows = {row["mode"]: row for row in result["case_results"]}
assert set(rows) == {"exact_front", "rear", "underbody"}
assert rows["rear"]["pass"] is True
assert rows["underbody"]["pass"] is True
assert rows["exact_front"]["pass"] is False
expected = "committed exact_front event detaches only the front bumper and creates one fragment"
assert expected in rows["exact_front"]["failures"], rows["exact_front"]["failures"]
print("COSMETIC_ENVELOPE_BASELINE_FAILURE_PROVEN checks_failed=%d assertion=%s" % (
    result["checks_failed"], expected))
PY
	printf 'COSMETIC_ENVELOPE_BASELINE_PASS run_dir=%s baseline_rc=%s stage_cleanup=pending main_cache_unchanged=%s\n' \
		"$RUN_DIR" "$baseline_rc" "$main_cache_before"
else
	run_godot 120 "$RUN_DIR/checks.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" \
		--script res://tools/cosmetic_envelope_lab/validate_cosmetic_envelope_checks.gd \
		-- --output="$RUN_DIR/checks.json"
	check_engine_log "$RUN_DIR/checks.log"
	run_godot 180 "$RUN_DIR/enabled.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" \
		--script res://tools/cosmetic_envelope_lab/validate_cosmetic_envelope_e2e.gd \
		-- --cosmetic-enabled=1 --output="$RUN_DIR/enabled.json"
	check_engine_log "$RUN_DIR/enabled.log"
	run_godot 180 "$RUN_DIR/disabled.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" \
		--script res://tools/cosmetic_envelope_lab/validate_cosmetic_envelope_e2e.gd \
		-- --cosmetic-enabled=0 --output="$RUN_DIR/disabled.json"
	check_engine_log "$RUN_DIR/disabled.log"
	python3 - "$RUN_DIR/checks.json" "$RUN_DIR/enabled.json" "$RUN_DIR/disabled.json" <<'PY'
import json
import math
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    checks = json.load(handle)
with open(sys.argv[2], encoding="utf-8") as handle:
    enabled = json.load(handle)
with open(sys.argv[3], encoding="utf-8") as handle:
    disabled = json.load(handle)

assert checks["pass"] is True and checks["checks_failed"] == 0
assert enabled["pass"] is True and enabled["checks_failed"] == 0
assert disabled["pass"] is True and disabled["checks_failed"] == 0
required_checks = {
    "inside_boundary_just_outside",
    "region_eligibility_and_no_fallback",
    "priority_overlap_and_exact_tie",
    "default_exact_before_envelope",
    "all_three_starter_assets",
    "nonfinite_input_atomic",
    "malformed_bounds_fail_closed",
    "idempotence_cooldown_and_effects_toggle",
}
assert required_checks <= {row["case"] for row in checks["case_results"]}
enabled_rows = {row["mode"]: row for row in enabled["case_results"]}
disabled_rows = {row["mode"]: row for row in disabled["case_results"]}
assert set(enabled_rows) == set(disabled_rows) == {"exact_front", "rear", "underbody"}
for mode in enabled_rows:
    assert enabled_rows[mode]["pass"] is True
    assert disabled_rows[mode]["pass"] is True
    assert enabled_rows[mode]["measurements"]["trace"] == disabled_rows[mode]["measurements"]["trace"]
exact = enabled_rows["exact_front"]["measurements"]
assert math.isclose(exact["front_distance_m"], 0.04262356, abs_tol=1e-6)
after = exact["after_committed_pose"]
assert after["front_bumper"]["condition"] == "detached"
assert after["rear_bumper"]["condition"] == "intact"
assert after["debris_count"] == 1
print("COSMETIC_ENVELOPE_VALIDATION_PASS checks=%d e2e_checks=%d modes=%d" % (
    checks["checks"], enabled["checks"], enabled["modes"]))
print("COSMETIC_ENVELOPE_TRACE_IDENTICAL " + exact["trace"]["trace_sha256"])
PY
fi

rm -rf "$STAGE"
[ ! -e "$STAGE" ] || { printf '%s\n' "staged project was not cleaned" >&2; exit 1; }
main_cache_after=absent
[ ! -d "$PROJECT/.godot" ] || main_cache_after=present
[ "$main_cache_before" = "$main_cache_after" ] || { printf '%s\n' "main checkout cache changed" >&2; exit 1; }
if [ "$BASELINE" -eq 1 ]; then
	printf 'COSMETIC_ENVELOPE_BASELINE_PASS run_dir=%s stage_cleanup=pass main_cache_unchanged=%s\n' \
		"$RUN_DIR" "$main_cache_after"
else
	printf 'COSMETIC_ENVELOPE_RUN_PASS run_dir=%s stage_cleanup=pass main_cache_unchanged=%s\n' \
		"$RUN_DIR" "$main_cache_after"
fi
