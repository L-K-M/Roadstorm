#!/bin/sh
set -u

RUNNER=""
PROJECT=""
SCRATCH_PARENT=""

while [ $# -gt 0 ]; do
	case "$1" in
	--runner) RUNNER=$2; shift 2 ;;
	--project) PROJECT=$2; shift 2 ;;
	--scratch-parent) SCRATCH_PARENT=$2; shift 2 ;;
	-h | --help)
		printf '%s\n' "Usage: test_runner_evidence_safety.sh --runner PATH --project DIR --scratch-parent DIR"
		exit 0
		;;
	*) printf 'unknown option: %s\n' "$1" >&2; exit 2 ;;
	esac
done

[ -n "$RUNNER" ] && [ -f "$RUNNER" ] || { printf '%s\n' "missing runner" >&2; exit 2; }
[ -n "$PROJECT" ] && [ -f "$PROJECT/project.godot" ] || { printf '%s\n' "missing project" >&2; exit 2; }
[ -n "$SCRATCH_PARENT" ] || { printf '%s\n' "missing scratch parent" >&2; exit 2; }
[ ! -L "$SCRATCH_PARENT" ] || { printf '%s\n' "scratch parent must not be a symlink" >&2; exit 2; }
mkdir -p "$SCRATCH_PARENT" || exit 2
[ -d "$SCRATCH_PARENT" ] && [ ! -L "$SCRATCH_PARENT" ] || { printf '%s\n' "invalid scratch parent" >&2; exit 2; }
SCRATCH_PARENT=$(CDPATH= cd -- "$SCRATCH_PARENT" && pwd) || exit 2
scratch=$(mktemp -d "$SCRATCH_PARENT/runner-safety.XXXXXX") || exit 2
printf 'RUNNER_SAFETY_SCRATCH %s\n' "$scratch"
fake_godot="$scratch/fail-godot"
printf '#!/bin/sh\nexit 1\n' >"$fake_godot"
chmod 700 "$fake_godot"

checks=0
failures=0
sentinel='RUNNER_SENTINEL_DO_NOT_OVERWRITE'
printf '%s\n' "$sentinel" >"$scratch/expected"

record() {
	checks=$((checks + 1))
	if [ "$1" -eq 0 ]; then
		printf 'PASS %s\n' "$2"
	else
		failures=$((failures + 1))
		printf 'FAIL %s\n' "$2"
	fi
}

case "$scratch" in
	/*) scratch_absolute=0 ;;
	*) scratch_absolute=1 ;;
esac
record "$scratch_absolute" "scratch.absolute"

run_runner() {
	parent=$1
	output=$2
	if sh "$RUNNER" --project "$PROJECT" --godot "$fake_godot" \
		--stage-dir "$scratch/stage" --evidence-dir "$parent" --timeout 5 >"$output" 2>&1; then
		runner_rc=0
	else
		runner_rc=$?
	fi
	[ "$runner_rc" -ne 0 ]
}

regular_parent="$scratch/regular-parent"
mkdir -p "$regular_parent"
printf '%s\n' "$sentinel" >"$regular_parent/version.log"
run_runner "$regular_parent" "$scratch/regular-run.log"
record $? "regular.nonzero_control"
cmp -s "$scratch/expected" "$regular_parent/version.log"
record $? "regular.sentinel_unchanged"
grep -q '^\[cosmetic-surface\] evidence=' "$scratch/regular-run.log"
record $? "regular.output_location_reported"

symlink_parent="$scratch/symlink-parent"
mkdir -p "$symlink_parent"
symlink_target="$scratch/symlink-target"
printf '%s\n' "$sentinel" >"$symlink_target"
ln -s "$symlink_target" "$symlink_parent/version.log"
run_runner "$symlink_parent" "$scratch/symlink-run.log"
record $? "symlink.nonzero_control"
cmp -s "$scratch/expected" "$symlink_target"
record $? "symlink.target_unchanged"
[ -L "$symlink_parent/version.log" ]
record $? "symlink.leaf_preserved"
printf 'SYMLINK_LEAF_TARGET %s\n' "$(readlink "$symlink_parent/version.log")"
[ -e "$symlink_parent/version.log" ] && [ "$(readlink "$symlink_parent/version.log")" = "$symlink_target" ] && cmp -s "$scratch/expected" "$symlink_parent/version.log"
record $? "symlink.target_resolves"
grep -q '^\[cosmetic-surface\] evidence=' "$scratch/symlink-run.log"
record $? "symlink.output_location_reported"

real_parent="$scratch/real-parent"
mkdir -p "$real_parent"
link_parent="$scratch/link-parent"
ln -s "$real_parent" "$link_parent"
printf 'SYMLINK_PARENT_TARGET %s\n' "$(readlink "$link_parent")"
[ -e "$link_parent" ] && [ -d "$link_parent" ] && [ "$(readlink "$link_parent")" = "$real_parent" ]
record $? "parent_symlink.target_resolves"
run_runner "$link_parent" "$scratch/link-parent-run.log"
record $? "parent_symlink.nonzero_control"
[ -z "$(ls -A "$real_parent")" ]
record $? "parent_symlink.target_untouched"
grep -q 'evidence parent must not be a symlink' "$scratch/link-parent-run.log"
record $? "parent_symlink.refused_explicitly"

repeat_parent="$scratch/repeat-parent"
mkdir -p "$repeat_parent"
run_runner "$repeat_parent" "$scratch/repeat-run-1.log"
record $? "repeat.nonzero_control_1"
first_path=$(sed -n 's/^\[cosmetic-surface\] evidence=//p' "$scratch/repeat-run-1.log" | tail -n 1)
[ -n "$first_path" ] && [ -d "$first_path" ] && [ ! -L "$first_path" ]
record $? "repeat.first_fresh_directory"
if [ -n "$first_path" ] && [ -f "$first_path/version.log" ]; then
	first_hash=$(cksum "$first_path/version.log")
else
	first_hash="missing"
fi
run_runner "$repeat_parent" "$scratch/repeat-run-2.log"
record $? "repeat.nonzero_control_2"
second_path=$(sed -n 's/^\[cosmetic-surface\] evidence=//p' "$scratch/repeat-run-2.log" | tail -n 1)
[ -n "$second_path" ] && [ -d "$second_path" ] && [ ! -L "$second_path" ]
record $? "repeat.second_fresh_directory"
[ -n "$first_path" ] && [ -n "$second_path" ] && [ "$first_path" != "$second_path" ]
record $? "repeat.paths_distinct"
if [ -n "$first_path" ] && [ -f "$first_path/version.log" ]; then
	second_hash=$(cksum "$first_path/version.log")
else
	second_hash="missing"
fi
[ "$first_hash" = "$second_hash" ]
record $? "repeat.previous_output_unchanged"

if [ "$failures" -eq 0 ]; then
	pass=true
else
	pass=false
fi
printf 'RUNNER_SAFETY_SUMMARY checks=%d failures=%d pass=%s scratch=%s\n' "$checks" "$failures" "$pass" "$scratch"
[ "$failures" -eq 0 ]
