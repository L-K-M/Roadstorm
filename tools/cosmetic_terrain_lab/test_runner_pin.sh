#!/bin/sh
# Verify that an unpinned engine cannot produce a passing terrain lab result.
set -eu

if [ "$#" -ne 3 ]; then
	printf '%s\n' 'usage: test_runner_pin.sh RUNNER PROJECT EXISTING_SCRATCH_PARENT' >&2
	exit 2
fi
runner=$1
project=$2
parent=$3
if [ ! -d "$parent" ] || [ -L "$parent" ]; then
	printf '%s\n' 'scratch parent must be an existing non-symlink directory' >&2
	exit 2
fi
run=$(mktemp -d "$parent/terrain-pin-test.XXXXXX")
cat > "$run/fake-godot" <<'EOF'
#!/bin/sh
if [ "$1" = '--version' ]; then
	printf '%s\n' '4.0.0.stable.official.fake'
elif [ "${1-}" = '--headless' ]; then
	printf '%s\n' 'COSMETIC_TERRAIN_SUMMARY {"pass":true}'
fi
exit 0
EOF
chmod 700 "$run/fake-godot"
set +e
GODOT_BIN="$run/fake-godot" ROADSTORM_PROJECT="$project" \
	ROADSTORM_TERRAIN_WORK="$run/output" sh "$runner" >"$run/runner.log" 2>&1
rc=$?
set -e
if [ "$rc" -ne 2 ] || [ -e "$run/output" ] || ! grep -q 'engine version mismatch' "$run/runner.log"; then
	printf 'FAIL: wrong engine was not rejected safely (rc=%s, evidence=%s)\n' "$rc" "$run" >&2
	exit 1
fi
printf 'TERRAIN_RUNNER_PIN_TEST_PASS evidence=%s\n' "$run"
