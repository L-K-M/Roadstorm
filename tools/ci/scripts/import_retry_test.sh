#!/bin/sh
# Exercise the scratch importer without starting Godot.
set -eu
script_dir="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
. "$script_dir/../lib/common.sh"

test_dir="$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-import-retry.XXXXXX")"
trap 'rm -rf -- "$test_dir"' EXIT
CI_PROJECT="$test_dir/checkout"
CI_PROJECT_COPY="$test_dir/scratch"
mkdir -p "$CI_PROJECT/.godot"
printf '%s\n' preserved > "$CI_PROJECT/.godot/user-cache"
CI_WARNINGS_ALLOW=/dev/null
retries=0
calls=0
first_exit=134
next_exit=0
first_detail='[ DONE ] loading_editor_layout'

ci_run_godot() {
  calls=$((calls + 1))
  CI_LAST_LOG="$test_dir/$calls.log"
  if [ "$1" = import ]; then
    printf '%s\n' "$first_detail" > "$CI_LAST_LOG"
    mkdir -p "$CI_PROJECT_COPY/.godot"
    printf '%s\n' imported > "$CI_PROJECT_COPY/.godot/completed-cache"
    CI_LAST_EXIT=$first_exit
  else
    if [ "$1" != import-retry ] || [ ! -s "$CI_PROJECT_COPY/.godot/completed-cache" ]; then
      CI_LAST_EXIT=77
      return "$CI_LAST_EXIT"
    fi
    retries=$((retries + 1))
    mkdir -p "$CI_PROJECT_COPY/.godot"
    printf '%s\n' '[ DONE ] loading_editor_layout' > "$CI_LAST_LOG"
    CI_LAST_EXIT=$next_exit
  fi
  return "$CI_LAST_EXIT"
}

run_case() {
  expected=$1
  expected_calls=$2
  name=$3
  calls=0
  retries=0
  mkdir -p "$CI_PROJECT_COPY/.godot"
  rc=0
  ci_import_scratch || rc=$?
  if [ "$rc" != "$expected" ] || [ "$calls" != "$expected_calls" ]; then
    printf '%s\n' "FAIL $name: rc=$rc calls=$calls" >&2
    exit 1
  fi
  [ "$(cat "$CI_PROJECT/.godot/user-cache")" = preserved ]
  printf '%s\n' "PASS $name"
}

run_case 0 2 'completed editor abort retries once'
next_exit=134
run_case 134 2 'a second abort fails'
next_exit=0
first_detail='[   0% ] loading_editor_layout'
run_case 1 1 'early abort fails without retry'
first_detail="$(printf '%s\n' 'SCRIPT ERROR: invalid code' '[ DONE ] loading_editor_layout')"
run_case 1 1 'a script error fails without retry'
first_exit=0
first_detail='[ DONE ] loading_editor_layout'
run_case 0 1 'clean import does not retry'
