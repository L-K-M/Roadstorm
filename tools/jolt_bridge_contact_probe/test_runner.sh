#!/bin/sh
# Exercise version rejection and selected-project scratch defaults.
set -eu
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
: "${ROADSTORM_RUNNER_TEST_ROOT:?set ROADSTORM_RUNNER_TEST_ROOT to a private directory}"
[ -d "$ROADSTORM_RUNNER_TEST_ROOT" ] && [ ! -L "$ROADSTORM_RUNNER_TEST_ROOT" ] || exit 2
run=$(mktemp -d "$ROADSTORM_RUNNER_TEST_ROOT/contact-runner.XXXXXX")
mkdir -p "$run/stages" "$run/project/src" "$run/project/scenes" "$run/project/assets" \
  "$run/project/content" "$run/project/tools/learning_bridge_lab" "$run/project/tools/cosmetic_terrain_lab"
cp "$PROJECT/project.godot" "$run/project/project.godot"
cp -R "$SCRIPT_DIR" "$run/project/tools/jolt_bridge_contact_probe"
cp -R "$PROJECT/tools/jolt_bridge_probe" "$run/project/tools/jolt_bridge_probe"
cp "$PROJECT/tools/learning_bridge_lab/learning_bridge_fixture.gd" "$run/project/tools/learning_bridge_lab/"
cp "$PROJECT/tools/cosmetic_terrain_lab/validate_organic_terrain.gd" "$run/project/tools/cosmetic_terrain_lab/"
cat > "$run/fake-godot" <<'FAKE'
#!/bin/sh
if [ "$1" = --version ]; then printf '%s\n' "$ROADSTORM_FAKE_VERSION"; exit 0; fi
: > "$ROADSTORM_FAKE_MARKER"
exit 1
FAKE
chmod +x "$run/fake-godot"
for case_name in wrong-dots extra-suffix exact; do
  case "$case_name" in
    wrong-dots) ROADSTORM_FAKE_VERSION=4X7X2XstableXofficialXed1daf0bf ;;
    extra-suffix) ROADSTORM_FAKE_VERSION=4.7.2.stable.official.ed1daf0bf-extra ;;
    exact) ROADSTORM_FAKE_VERSION=4.7.2.stable.official.ed1daf0bf ;;
  esac
  ROADSTORM_FAKE_MARKER="$run/$case_name.marker"
  export ROADSTORM_FAKE_VERSION ROADSTORM_FAKE_MARKER
  rc=0
  sh "$SCRIPT_DIR/run_validation.sh" --project "$run/project" --godot "$run/fake-godot" \
    --stage-root "$run/stages" --lock "$run/lock" > "$run/$case_name.log" 2>&1 || rc=$?
  if [ "$case_name" = exact ]; then
    [ "$rc" -eq 1 ] && [ -f "$ROADSTORM_FAKE_MARKER" ] || exit 1
  else
    [ "$rc" -eq 2 ] && [ ! -e "$ROADSTORM_FAKE_MARKER" ] || exit 1
  fi
done
unset ROADSTORM_PROBE_DIR ROADSTORM_STAGE_ROOT ROADSTORM_GODOT_LOCK
ROADSTORM_FAKE_VERSION=4.7.2.stable.official.ed1daf0bf-extra
ROADSTORM_FAKE_MARKER="$run/project.marker"
export ROADSTORM_FAKE_VERSION ROADSTORM_FAKE_MARKER
rc=0
sh "$SCRIPT_DIR/run_validation.sh" --project "$run/project" --godot "$run/fake-godot" \
  > "$run/project.log" 2>&1 || rc=$?
[ "$rc" -eq 2 ] && [ -f "$run/project/work/jolt_bridge_contact_probe/godot-test.lock" ] \
  && [ ! -e "$ROADSTORM_FAKE_MARKER" ] || exit 1
printf 'CONTACT_RUNNER_TEST_PASS %s\n' "$run"
