#!/bin/sh
# Exercise the real runner's engine gate without executing Godot.
set -eu
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
: "${ROADSTORM_PIN_TEST_ROOT:?set ROADSTORM_PIN_TEST_ROOT to an existing private directory}"
[ -d "$ROADSTORM_PIN_TEST_ROOT" ] && [ ! -L "$ROADSTORM_PIN_TEST_ROOT" ] || {
  echo 'PIN_GATE_TEST: root must be an existing non-symlink directory' >&2
  exit 2
}
run=$(mktemp -d "$ROADSTORM_PIN_TEST_ROOT/jolt-pin-gate.XXXXXX")
mkdir "$run/stages"
cat > "$run/fake-godot" <<'FAKE'
#!/bin/sh
if [ "$1" = --version ]; then
  printf '%s\n' "$ROADSTORM_FAKE_VERSION"
  exit 0
fi
printf 'engine invoked after version\n' > "$ROADSTORM_FAKE_MARKER"
exit 1
FAKE
chmod +x "$run/fake-godot"
for case_name in wrong-dots extra-suffix exact; do
  case "$case_name" in
    wrong-dots) ROADSTORM_FAKE_VERSION='4X7X2XstableXofficialXed1daf0bf' ;;
    extra-suffix) ROADSTORM_FAKE_VERSION='4.7.2.stable.official.ed1daf0bf-extra' ;;
    exact) ROADSTORM_FAKE_VERSION='4.7.2.stable.official.ed1daf0bf' ;;
  esac
  ROADSTORM_FAKE_MARKER="$run/$case_name.marker"
  export ROADSTORM_FAKE_VERSION ROADSTORM_FAKE_MARKER
  rc=0
  sh "$SCRIPT_DIR/run_validation.sh" --godot "$run/fake-godot" \
    --stage-root "$run/stages" --lock "$run/godot.lock" > "$run/$case_name.log" 2>&1 || rc=$?
  if [ "$case_name" = exact ]; then
    [ "$rc" -eq 1 ] && [ -f "$ROADSTORM_FAKE_MARKER" ] || {
      echo 'PIN_GATE_TEST: exact version did not reach the import control' >&2; exit 1;
    }
  else
    [ "$rc" -eq 2 ] && [ ! -e "$ROADSTORM_FAKE_MARKER" ] || {
      echo "PIN_GATE_TEST: $case_name reached another engine invocation" >&2; exit 1;
    }
  fi
done
# The selected project owns the default scratch and lock paths.
unset ROADSTORM_PROBE_DIR ROADSTORM_STAGE_ROOT ROADSTORM_GODOT_LOCK
project_root=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
selected="$run/selected-project"
mkdir -p "$selected/src" "$selected/scenes" "$selected/assets" "$selected/content" "$selected/tools/learning_bridge_lab"
cp "$project_root/project.godot" "$selected/project.godot"
cp -R "$SCRIPT_DIR" "$selected/tools/jolt_bridge_reset_probe"
cp "$project_root/tools/learning_bridge_lab/learning_bridge_fixture.gd" "$selected/tools/learning_bridge_lab/"
ROADSTORM_FAKE_VERSION='4.7.2.stable.official.ed1daf0bf-extra'
ROADSTORM_FAKE_MARKER="$run/override.marker"
export ROADSTORM_FAKE_VERSION ROADSTORM_FAKE_MARKER
rc=0
sh "$SCRIPT_DIR/run_validation.sh" --project "$selected" --godot "$run/fake-godot" > "$run/override.log" 2>&1 || rc=$?
[ "$rc" -eq 2 ] && [ -f "$selected/work/jolt_bridge_reset_probe/godot-test.lock" ] && [ ! -e "$ROADSTORM_FAKE_MARKER" ] || {
  echo 'PIN_GATE_TEST: scratch did not follow selected project' >&2; exit 1;
}
printf 'PIN_GATE_TEST_PASS %s\n' "$run"
