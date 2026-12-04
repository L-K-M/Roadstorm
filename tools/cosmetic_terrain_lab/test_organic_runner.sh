#!/bin/sh
# Check the organic runner's version gate and no-wall failure control.
set -eu
if [ "$#" -ne 3 ]; then
	printf '%s\n' 'usage: test_organic_runner.sh RUNNER PROJECT EXISTING_SCRATCH_PARENT' >&2
	exit 2
fi
runner=$1
project=$2
parent=$3
if [ ! -d "$parent" ] || [ -L "$parent" ]; then
	printf '%s\n' 'scratch parent must be an existing non-symlink directory' >&2
	exit 2
fi
run=$(mktemp -d "$parent/organic-runner-test.XXXXXX")
version=$(awk -F= '/^version_string=/{print $2; exit}' "$project/tools/toolchain/pin/engine.txt")
[ -n "$version" ] || exit 2
cat >"$run/fake-engine" <<'EOF'
#!/bin/sh
if [ "${1-}" = '--version' ]; then
	printf '%s\n' "$FAKE_VERSION"
else
	printf '%s\n' 'ORGANIC_TERRAIN_SUMMARY {"checks":8,"checks_failed":0,"pass":true}'
fi
exit 0
EOF
chmod 700 "$run/fake-engine"
mkdir "$run/wrong" "$run/passing"
set +e
FAKE_VERSION='0.0.0.fake' GODOT_BIN="$run/fake-engine" ROADSTORM_PROJECT="$project" \
	ROADSTORM_ORGANIC_WORK="$run/wrong" sh "$runner" >"$run/wrong.log" 2>&1
wrong_rc=$?
FAKE_VERSION="$version" GODOT_BIN="$run/fake-engine" ROADSTORM_PROJECT="$project" \
	ROADSTORM_ORGANIC_WORK="$run/passing" sh "$runner" >"$run/passing.log" 2>&1
passing_rc=$?
set -e
if [ "$wrong_rc" -ne 2 ] || ! grep -q 'engine version mismatch' "$run/wrong.log" \
	|| [ -n "$(ls -A "$run/wrong")" ]; then
	printf 'FAIL: wrong-version control (exit %s, evidence %s)\n' "$wrong_rc" "$run" >&2
	exit 1
fi
if [ "$passing_rc" -ne 1 ] || ! grep -q 'no-wall control failed' "$run/passing.log"; then
	printf 'FAIL: false-success control (exit %s, evidence %s)\n' "$passing_rc" "$run" >&2
	exit 1
fi
printf 'ORGANIC_RUNNER_TEST_PASS %s\n' "$run"
