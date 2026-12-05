#!/bin/sh
# Bounded runner gate tests. Fake engines never run Godot or touch /tmp.
set -eu
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
: "${TMPDIR:?private TMPDIR required}"
: "${XDG_CACHE_HOME:?private XDG_CACHE_HOME required}"
: "${XDG_DATA_HOME:?private XDG_DATA_HOME required}"
: "${XDG_CONFIG_HOME:?private XDG_CONFIG_HOME required}"
TASK=$(CDPATH= cd -P -- "$TMPDIR/.." && pwd)
ROOT=$(mktemp -d "$TASK/runner-gate-tests.XXXXXX")
trap 'rm -rf "$ROOT"' EXIT HUP INT TERM
PROJECT=$ROOT/project
mkdir -p "$PROJECT/.git" "$PROJECT/.godot" "$PROJECT/work" "$PROJECT/tools/ci/out" "$PROJECT/.commandcode" "$PROJECT/commandcode"
: >"$PROJECT/.commandcode/private-marker"
: >"$PROJECT/commandcode/private-marker"
: >"$PROJECT/.git/private-marker"
: >"$PROJECT/work/private-marker"
: >"$PROJECT/tools/ci/out/private-marker"
: >"$PROJECT/.godot/private-marker"
mkdir -p "$PROJECT/build" "$PROJECT/dist" "$PROJECT/saves" "$PROJECT/captures/tmp" "$PROJECT/src/__pycache__" "$PROJECT/assets/nested"
for file in .env .env.private local.properties .DS_Store assets/nested/private.pem assets/nested/private.p12 assets/nested/private.p8 assets/nested/private.keystore src/__pycache__/cached.pyc; do : >"$PROJECT/$file"; done
mkdir -p "$ROOT/tmp" "$ROOT/cache" "$ROOT/data" "$ROOT/config"
mkdir -p "$PROJECT/src/race" "$PROJECT/src/learning" "$PROJECT/src/course" \
	"$PROJECT/content/courses" "$PROJECT/content/cars/starter" \
	"$PROJECT/tools/learning_eval_lab" "$PROJECT/tools/learning_pilot" \
	"$PROJECT/tools/learning_bridge_lab"
for path in project.godot src/race/race_jolt_backend.gd src/race/race_simulation.gd \
	src/learning/race_training_bridge.gd src/race/race_route_motion.gd \
	src/course/road_source.gd src/course/road_arc_sampler.gd src/course/road_transport_frame.gd \
	src/course/course_progress.gd src/course/course_scene_baker.gd src/course/course_scene_instance.gd \
	content/courses/riviera_run.json content/cars/starter/sparrow.json content/cars/starter/comet.json \
	content/cars/starter/slidewinder.json tools/learning_eval_lab/learning_eval_lab.gd \
	tools/learning_pilot/bridge_transport.gd tools/learning_bridge_lab/learning_bridge_fixture.gd; do
	: >"$PROJECT/$path"
done
cat >"$ROOT/fake-godot" <<'SH'
#!/bin/sh
if [ "$1" = "--version" ]; then
	case "${FAKE_VERSION:-valid}" in
	valid) printf '%s\n' '4.7.2.stable.official.ed1daf0bf' ;;
	whitespace) printf ' 4.7.2.stable.official.ed1daf0bf \n' ;;
	multiline) printf '%s\n%s\n' '4.7.2.stable.official.ed1daf0bf' 'extra' ;;
	wrong) printf '%s\n' '4.7.1.stable.official.ed1daf0bf' ;;
	esac
	exit 0
fi
if [ "$1" = "--headless" ] && [ "$4" = "--import" ]; then
    for excluded in .git .godot work tools/ci/out .commandcode commandcode; do
        if [ -e "$3/$excluded/private-marker" ]; then
            echo "unexpected excluded project data: $excluded" >&2
            if [ -n "${FAKE_STAGE_CHECK:-}" ]; then printf "%s\n" "$excluded" >"$FAKE_STAGE_CHECK"; fi
            exit 33
        fi
    done
    for excluded in .env .env.private local.properties .DS_Store assets/nested/private.pem assets/nested/private.p12 assets/nested/private.p8 assets/nested/private.keystore src/__pycache__/cached.pyc; do
        if [ -e "$3/$excluded" ]; then
            if [ -n "${FAKE_STAGE_CHECK:-}" ]; then printf "%s\n" "$excluded" >"$FAKE_STAGE_CHECK"; fi
            echo "unexpected ignored project data: $excluded" >&2
            exit 33
        fi
    done
    for excluded in build dist saves captures/tmp; do
        if [ -d "$3/$excluded" ]; then
            if [ -n "${FAKE_STAGE_CHECK:-}" ]; then printf "%s\n" "$excluded" >"$FAKE_STAGE_CHECK"; fi
            echo "unexpected ignored project data: $excluded" >&2
            exit 33
        fi
    done
    exit 0
fi
python3 - "$FAKE_VALIDATOR" <<'PY'
import json, sys
names = ["off_line_after_body_setup", "in_corridor_control", "off_line_repeat", "faster_pursuer_in_corridor"]
failures = [f"{n}: {a}" for n in (names[0], names[2]) for a in (
    "actual production body pose does not match requested corridor-edge pose",
    "observed body is at the clamped road hull-center bound")]
cases = [{"name": n, "motion": {"movement_m": {str(i): 0.002 for i in range(8)}}} for n in names]
mode = sys.argv[1]
s = {"pass": mode in ("pass", "pass_rc1"), "failed": 0 if mode in ("pass", "pass_rc1") else 4, "failures": [] if mode in ("pass", "pass_rc1") else failures, "cases": cases}
print("JOLT_SCENARIO_SUMMARY " + json.dumps(s, separators=(",", ":")))
raise SystemExit({"pass": 0, "expected": 1, "malfunction": 7, "pass_rc1": 1}[mode])
PY
SH
chmod +x "$ROOT/fake-godot"
run() {
	label=$1; expected=$2; shift 2
	set +e
	env TMPDIR="$ROOT/tmp" XDG_CACHE_HOME="$ROOT/cache" XDG_DATA_HOME="$ROOT/data" \
	XDG_CONFIG_HOME="$ROOT/config" FAKE_VERSION="$version" FAKE_VALIDATOR="$validator" \
	"$SCRIPT_DIR/run_validation.sh" --project "$PROJECT" --godot "$ROOT/fake-godot" \
	--stage-root "$ROOT/stage" --timeout 10 "$@" >"$ROOT/$label.console" 2>&1
	rc=$?
	set -e
	if [ "$rc" -ne "$expected" ]; then
		echo "FAIL $label: expected $expected got $rc" >&2
		cat "$ROOT/$label.console" >&2
		[ ! -f "$ROOT/${label#*-}/run.log" ] || cat "$ROOT/${label#*-}/run.log" >&2
		return 1
	fi
	echo "PASS $label: exit $rc"
}
version=valid; validator=expected
run expected-negative-success 0 --control trust-logical-only --output-dir "$ROOT/expected"
run positive-rejected 1 --output-dir "$ROOT/fake-positive"
# Even a correct intended-failure summary with the wrong exit code is malfunction.
validator=malfunction
run negative-malfunction-rejected 1 --control trust-logical-only --output-dir "$ROOT/malfunction"
validator=pass
run negative-wrong-assertions-rejected 1 --control trust-logical-only --output-dir "$ROOT/wrong"
validator=pass_rc1
run negative-pass-rc1-rejected 1 --control trust-logical-only --output-dir "$ROOT/pass-rc1"
validator=expected
for variant in whitespace multiline wrong; do
	version=$variant
	run version-$variant-rejected 1 --output-dir "$ROOT/version-$variant"
done
version=valid
run overwrite-rejected 2 --control trust-logical-only --output-dir "$ROOT/expected"
run unsafe-stage-rejected 2 --output-dir "$ROOT/unsafe-output" --stage-root /tmp
run source-output-rejected 2 --output-dir "$PROJECT/evidence"
echo 'PASS all runner gate tests (fake engines only)'
