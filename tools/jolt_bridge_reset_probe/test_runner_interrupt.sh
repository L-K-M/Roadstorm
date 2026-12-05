#!/bin/sh
# Verify TERM ends the runner instead of continuing after stage cleanup.
set -eu
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
: "${ROADSTORM_RUNNER_TEST_ROOT:?set ROADSTORM_RUNNER_TEST_ROOT to an existing private directory}"
[ -d "$ROADSTORM_RUNNER_TEST_ROOT" ] && [ ! -L "$ROADSTORM_RUNNER_TEST_ROOT" ] || exit 2
run=$(mktemp -d "$ROADSTORM_RUNNER_TEST_ROOT/jolt-interrupt.XXXXXX")
mkdir "$run/stages"
cat > "$run/fake-godot" <<'FAKE'
#!/bin/sh
if [ "$1" = --version ]; then
  trap '' TERM
  printf '%s\n' "$$" > "$ROADSTORM_FAKE_PID"
  sleep 12 &
  printf '%s\n' "$!" > "$ROADSTORM_FAKE_CHILD_PID"
  : > "$ROADSTORM_FAKE_READY"
  wait "$!"
  : > "$ROADSTORM_FAKE_FINISHED"
  printf '%s\n' '4.7.2.stable.official.ed1daf0bf'
  exit 0
fi
: > "$ROADSTORM_FAKE_MARKER"
exit 1
FAKE
chmod +x "$run/fake-godot"
ROADSTORM_FAKE_READY="$run/ready"
ROADSTORM_FAKE_MARKER="$run/continued"
ROADSTORM_FAKE_PID="$run/engine.pid"
ROADSTORM_FAKE_CHILD_PID="$run/engine-child.pid"
ROADSTORM_FAKE_FINISHED="$run/engine-finished"
export ROADSTORM_FAKE_READY ROADSTORM_FAKE_MARKER ROADSTORM_FAKE_PID ROADSTORM_FAKE_CHILD_PID ROADSTORM_FAKE_FINISHED
runner=${ROADSTORM_RUNNER_OVERRIDE:-$SCRIPT_DIR/run_validation.sh}
sh "$runner" --project "$SCRIPT_DIR/../.." --godot "$run/fake-godot" \
  --stage-root "$run/stages" --lock "$run/lock" > "$run/runner.log" 2>&1 &
pid=$!
tries=0
while [ ! -e "$ROADSTORM_FAKE_READY" ] && [ "$tries" -lt 100 ]; do
  sleep 0.1
  tries=$((tries + 1))
done
if [ ! -e "$ROADSTORM_FAKE_READY" ]; then
  kill "$pid" 2>/dev/null || :
  wait "$pid" 2>/dev/null || :
  echo 'INTERRUPT_TEST: fake engine did not start' >&2
  exit 1
fi
kill -TERM "$pid"
rc=0
wait "$pid" || rc=$?
engine_pid=$(cat "$ROADSTORM_FAKE_PID")
engine_child_pid=$(cat "$ROADSTORM_FAKE_CHILD_PID")
if [ "$rc" -ne 143 ] || [ -e "$ROADSTORM_FAKE_MARKER" ] || [ -e "$ROADSTORM_FAKE_FINISHED" ] || \
  kill -0 "$engine_pid" 2>/dev/null || kill -0 "$engine_child_pid" 2>/dev/null || \
  [ -n "$(find "$run/stages" -mindepth 1 -maxdepth 1 -print -quit)" ]; then
  kill -KILL "$engine_pid" "$engine_child_pid" 2>/dev/null || :
  echo "INTERRUPT_TEST: expected exit 143, terminated engine, cleanup, and no continuation (exit $rc)" >&2
  exit 1
fi
printf 'INTERRUPT_TEST_PASS %s\n' "$run"
