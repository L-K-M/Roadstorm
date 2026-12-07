#!/bin/sh
# Focused regressions for tools/export_smoke/lib/common.sh, especially the
# frozen-snapshot builder (PLAN.md M0.4/M0.5).
#
# Hermetic: no network, no engine, no display, and no mutation of any shared
# repository. Every fixture lives in one private temporary work dir that is
# removed on exit. The tiny Git repository is a throwaway `git init` inside
# that work dir; no branch, worktree or clone is created anywhere else. The
# injected failing `git`/`tar` are private scripts earlier on PATH.
#
# Run:
#   sh tools/export_smoke/tests/test_common.sh
#   EXPORT_SMOKE_TEST_WORK=/private/scratch sh tools/export_smoke/tests/test_common.sh
#   EXPORT_SMOKE_TEST_SHELL=dash dash tools/export_smoke/tests/test_common.sh
#
# EXPORT_SMOKE_TEST_SHELL (default sh) is the shell the --purpose cases use to
# run run_export_smoke.sh, so a dash run of the suite also runs the runner
# under dash for both purposes.
#
# Exit: 0 = every assertion passed, 1 = at least one failed, 2 = harness error.
# Original project code under the Unlicense.

set -u

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
COMMON="$TESTS_DIR/../lib/common.sh"
[ -f "$COMMON" ] || { printf 'missing %s\n' "$COMMON" >&2; exit 2; }
# shellcheck source=../lib/common.sh
. "$COMMON"

# Scratch layout: EXPORT_SMOKE_TEST_WORK, when set, is an existing PARENT that
# the caller owns. The suite creates a fresh unique mktemp directory INSIDE it
# and removes only that child. It never deletes or modifies the parent, its
# pre-existing entries, or any sibling.
PARENT="${EXPORT_SMOKE_TEST_WORK:-}"
if [ -n "$PARENT" ]; then
	if [ ! -d "$PARENT" ] || [ -L "$PARENT" ] || [ ! -w "$PARENT" ]; then
		printf 'EXPORT_SMOKE_TEST_WORK is not a usable scratch parent: %s\n' "$PARENT" >&2
		exit 2
	fi
	PARENT="$(cd "$PARENT" && pwd -P)"
fi

# Names of the caller's pre-existing parent entries, captured BEFORE the
# suite creates anything. Compared again at the end (excluding this run's own
# private child) to prove the parent and its contents were preserved.
_parent_names() { # <dir> <skip-name>
	_pn_dir="$1"; _pn_skip="$2"
	(
		cd "$_pn_dir" || exit 1
		for _pn_e in * .[!.]* ..?*; do
			[ -e "$_pn_e" ] || continue
			[ "$_pn_e" = "$_pn_skip" ] && continue
			printf '%s\n' "$_pn_e"
		done
	) | sort | tr '\n' ','
}
if [ -n "$PARENT" ]; then
	PARENT_BEFORE="$(_parent_names "$PARENT" "")"
else
	PARENT_BEFORE=""
fi

# Create the unique private child INSIDE the caller's parent (or TMPDIR).
if [ -n "$PARENT" ]; then
	WORK="$(mktemp -d "$PARENT/roadstorm-export-smoke-tests.XXXXXX" 2>/dev/null)" || {
		printf 'cannot create a private work dir inside %s\n' "$PARENT" >&2
		exit 2
	}
else
	WORK="$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-export-smoke-tests.XXXXXX" 2>/dev/null)" || {
		printf 'cannot create a private work dir\n' >&2
		exit 2
	}
fi
WORK="$(cd "$WORK" && pwd -P)"
_work_ids="$(_es_path_ids "$WORK")" || {
	printf 'cannot identify the private work dir %s\n' "$WORK" >&2
	exit 2
}

# Remove ONLY the exact private child this suite created (unique mktemp name),
# and only while it is still that same non-symlink directory.
_exit_cleanup() {
	if [ ! -L "$WORK" ] && [ -d "$WORK" ]; then
		_now="$(_es_path_ids "$WORK")" || _now=""
		if [ "$_now" = "$_work_ids" ]; then
			rm -rf "$WORK"
		fi
	fi
}
trap '_exit_cleanup' EXIT
trap 'exit 130' INT TERM HUP

_REAL_GIT="$(command -v git)"
_REAL_TAR="$(command -v tar)"
[ -n "$_REAL_GIT" ] && [ -n "$_REAL_TAR" ] || { printf 'git and tar are required\n' >&2; exit 2; }
if ! command -v shasum >/dev/null 2>&1 && ! command -v sha256sum >/dev/null 2>&1 && ! command -v openssl >/dev/null 2>&1; then
	printf 'a SHA-256 utility (shasum, sha256sum or openssl) is required\n' >&2
	exit 2
fi

# Every runner case exports through a fake engine, so it takes a private
# engine export lock instead of the per-user one real exports share.
CI_EXPORT_ENGINE_LOCK="$WORK/engine-export.ci-lock"
export CI_EXPORT_ENGINE_LOCK

TEST_SH="${EXPORT_SMOKE_TEST_SHELL:-sh}"
command -v "$TEST_SH" >/dev/null 2>&1 || { printf 'EXPORT_SMOKE_TEST_SHELL is not runnable: %s\n' "$TEST_SH" >&2; exit 2; }

PASS=0
FAIL=0
FAILURE_LIST=""

ok() { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() {
	FAIL=$((FAIL + 1))
	FAILURE_LIST="$FAILURE_LIST
  - $1"
	printf 'FAIL %s\n' "$1"
}
assert_eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected [$2], got [$3])"; fi; }
assert_rc_zero() { if [ "$2" -eq 0 ]; then ok "$1"; else bad "$1 (expected rc 0, got $2)"; fi; }
assert_rc_nonzero() { if [ "$2" -ne 0 ]; then ok "$1"; else bad "$1 (expected nonzero rc, got 0)"; fi; }
assert_contains() {
	case "$2" in
	*"$3"*) ok "$1" ;;
	*) bad "$1 (missing [$3] in [$2])" ;;
	esac
}
assert_exists() { if [ -e "$2" ]; then ok "$1"; else bad "$1 (missing $2)"; fi; }
assert_absent() { if [ ! -e "$2" ]; then ok "$1"; else bad "$1 (unexpected $2)"; fi; }
assert_real_dir() { if [ -d "$2" ] && [ ! -L "$2" ]; then ok "$1"; else bad "$1 (not a real directory: $2)"; fi; }
assert_file_eq() {
	_want="$2"; _path="$3"
	_got="$(cat "$_path" 2>/dev/null)"
	if [ "$_want" = "$_got" ]; then ok "$1"; else bad "$1 (expected [$_want], got [$_got])"; fi
}

# Staging directories are intentionally retained (never recursively deleted
# through a mutable pathname); expect exactly one per helper run.
assert_stage_retained() { # <parent-dir> <description>
	_n="$(find "$1" -maxdepth 1 -type d -name '.candidate-snapshot.stage.*' 2>/dev/null | wc -l | tr -d ' ')"
	if [ "$_n" = "1" ]; then ok "$2"; else bad "$2 (expected 1 retained staging dir, got $_n)"; fi
}

make_tiny_repo() { # <dir> [with-project-godot: yes|no]
	_d="$1"; _with_gd="${2:-yes}"
	mkdir -p "$_d/src" "$_d/docs" || return 1
	if [ "$_with_gd" = "yes" ]; then
		printf '[application]\nconfig/name="Tiny"\n' >"$_d/project.godot" || return 1
	fi
	printf 'preset-tiny\n' >"$_d/export_presets.cfg" || return 1
	printf 'tracked\n' >"$_d/src/main.gd" || return 1
	printf 'tracked-doc\n' >"$_d/docs/note.txt" || return 1
	(
		cd "$_d" &&
		git init -q &&
		git config user.email test@example.invalid &&
		git config user.name Test &&
		git add -A &&
		git -c commit.gpgsign=false commit -qm tiny
	) || return 1
	return 0
}

REPO="$WORK/repo-ok"
make_tiny_repo "$REPO" yes || { printf 'fixture repo failed\n' >&2; exit 2; }
# A dirty tracked file and an untracked file must not enter the frozen candidate.
printf 'dirty\n' >>"$REPO/src/main.gd"
printf 'uncommitted\n' >"$REPO/src/extra.txt"

REPO_NOGODOT="$WORK/repo-nogodot"
make_tiny_repo "$REPO_NOGODOT" no || { printf 'fixture repo failed\n' >&2; exit 2; }

REPO_EMPTYGD="$WORK/repo-emptygd"
mkdir -p "$REPO_EMPTYGD" || exit 2
: >"$REPO_EMPTYGD/project.godot"
: >"$REPO_EMPTYGD/export_presets.cfg"
(
	cd "$REPO_EMPTYGD" &&
	git init -q &&
	git config user.email test@example.invalid &&
	git config user.name Test &&
	git add -A &&
	git -c commit.gpgsign=false commit -qm empty
) || { printf 'fixture repo failed\n' >&2; exit 2; }

NOGIT="$WORK/no-repo/fixture"
mkdir -p "$NOGIT"
printf 'preset-nogit\n' >"$NOGIT/export_presets.cfg"

# Private PATH shims: delegate everything except the deliberately broken stage.
FAKEBIN="$WORK/fake-bin"
mkdir -p "$FAKEBIN"
cat >"$FAKEBIN/git" <<EOF
#!/bin/sh
if [ "\$1" = "archive" ]; then
	echo "fatal: injected archive failure" >&2
	exit 1
fi
exec "$_REAL_GIT" "\$@"
EOF
chmod +x "$FAKEBIN/git"

FAKETAR="$WORK/fake-tar-bin"
mkdir -p "$FAKETAR"
cat >"$FAKETAR/tar" <<EOF
#!/bin/sh
if [ "\$1" = "-x" ]; then
	echo "injected extraction failure" >&2
	exit 1
fi
exec "$_REAL_TAR" "\$@"
EOF
chmod +x "$FAKETAR/tar"

# --- 1. valid archive into an absent destination -----------------------------
OUT1="$WORK/out-absent"
SNAP1="$OUT1/candidate-snapshot"
_out="$( ( es_make_frozen_snapshot "$REPO" "$SNAP1" ) 2>&1 )"; _rc=$?
assert_rc_zero "valid archive publishes into an absent destination" "$_rc"
assert_eq "success prints nothing" "" "$_out"
assert_real_dir "published snapshot is a real directory" "$SNAP1"
assert_contains "committed project.godot extracted" "$(cat "$SNAP1/project.godot" 2>/dev/null)" 'config/name="Tiny"'
assert_file_eq "committed tracked file extracted" "tracked" "$SNAP1/src/main.gd"
assert_file_eq "committed doc extracted" "tracked-doc" "$SNAP1/docs/note.txt"
assert_file_eq "owned presets overlaid" "preset-tiny" "$SNAP1/export_presets.cfg"
assert_absent "untracked file excluded" "$SNAP1/src/extra.txt"
assert_absent ".git excluded from candidate" "$SNAP1/.git"
assert_stage_retained "$OUT1" "success retains one private staging dir for inspection"
_stage_dir="$(find "$OUT1" -maxdepth 1 -type d -name '.candidate-snapshot.stage.*' 2>/dev/null | head -n 1)"
assert_exists "retained staging holds the archived candidate" "$_stage_dir/candidate.tar"

# --- 2. pre-existing nonempty directory: refuse, preserve --------------------
OCC="$WORK/occupied-dir"
mkdir -p "$OCC/sub"
printf 'keep\n' >"$OCC/sentinel.txt"
printf 'deep\n' >"$OCC/sub/deep.txt"
_before="$(cd "$OCC" && find . -type f | sort | tr '\n' ',')"
_out="$( ( es_make_frozen_snapshot "$REPO" "$OCC" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "existing nonempty directory refused" "$_rc"
assert_contains "occupied-directory reason reported" "$_out" "already exists as a directory"
assert_file_eq "occupied sentinel untouched" "keep" "$OCC/sentinel.txt"
assert_file_eq "occupied nested sentinel untouched" "deep" "$OCC/sub/deep.txt"
_after="$(cd "$OCC" && find . -type f | sort | tr '\n' ',')"
assert_eq "occupied directory contents unchanged" "$_before" "$_after"

# --- 3. pre-existing regular file: refuse, preserve --------------------------
FILE_DEST="$WORK/occupied-file"
printf 'precious\n' >"$FILE_DEST"
_out="$( ( es_make_frozen_snapshot "$REPO" "$FILE_DEST" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "existing file refused" "$_rc"
assert_contains "occupied-file reason reported" "$_out" "already exists as a file"
assert_file_eq "existing file untouched" "precious" "$FILE_DEST"

# --- 4. dangling symlink: refuse, never followed -----------------------------
DANG="$WORK/dangling-link"
ln -s "$WORK/no-such-target" "$DANG"
_out="$( ( es_make_frozen_snapshot "$REPO" "$DANG" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "dangling symlink refused" "$_rc"
assert_contains "symlink reason reported" "$_out" "exists as a symlink"
if [ -L "$DANG" ]; then ok "dangling symlink left in place"; else bad "dangling symlink was removed"; fi
assert_absent "dangling symlink target not created" "$WORK/no-such-target"

# --- 5. symlink to a directory: refuse, target untouched ---------------------
SYMTARGET="$WORK/symlink-target"
mkdir -p "$SYMTARGET"
printf 'target-keep\n' >"$SYMTARGET/keep.txt"
SYMLINKDEST="$WORK/symlink-dir"
ln -s "$SYMTARGET" "$SYMLINKDEST"
_out="$( ( es_make_frozen_snapshot "$REPO" "$SYMLINKDEST" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "directory symlink refused" "$_rc"
assert_contains "directory symlink reason reported" "$_out" "exists as a symlink"
assert_file_eq "symlink target sentinel untouched" "target-keep" "$SYMTARGET/keep.txt"
_tc="$(find "$SYMTARGET" -type f | wc -l | tr -d ' ')"
assert_eq "nothing written through the symlink" "1" "$_tc"

# --- 6. injected archive failure with a successful tar -----------------------
MASKT="$WORK/mask-target"
mkdir -p "$MASKT"
( cd "$REPO" && PATH="$FAKEBIN:$PATH" git archive --format=tar HEAD ) >"$WORK/mask.tar" 2>/dev/null
_arch_rc=$?
assert_rc_nonzero "injected git archive fails on its own" "$_arch_rc"
tar -x -f "$WORK/mask.tar" -C "$MASKT" >/dev/null 2>&1
_tar_alone=$?
( cd "$REPO" && PATH="$FAKEBIN:$PATH" git archive --format=tar HEAD ) | tar -x -C "$MASKT" >/dev/null 2>&1
_pipe_rc=$?
assert_eq "old pipeline reports tar status, hiding the archive failure" "$_tar_alone" "$_pipe_rc"

FA_OUT="$WORK/out-fakearchive"
mkdir -p "$FA_OUT"
printf 'sibling-keep\n' >"$FA_OUT/sibling.txt"
FA_SNAP="$FA_OUT/candidate-snapshot"
_out="$( ( hash -r 2>/dev/null || :; export PATH="$FAKEBIN:$PATH"; es_make_frozen_snapshot "$REPO" "$FA_SNAP" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "injected archive failure fails closed" "$_rc"
assert_contains "archive-stage failure named" "$_out" "git archive HEAD failed"
assert_contains "git stderr surfaced" "$_out" "injected archive failure"
assert_real_dir "failed archive leaves the reservation for inspection" "$FA_SNAP"
assert_absent "failed archive publishes no project.godot" "$FA_SNAP/project.godot"
assert_contains "partial-output note reported (archive)" "$_out" "left in place"
assert_stage_retained "$FA_OUT" "archive failure retains one private staging dir"
assert_file_eq "sibling sentinel preserved across archive failure" "sibling-keep" "$FA_OUT/sibling.txt"

OCC_FA="$WORK/occupied-fakearchive"
mkdir -p "$OCC_FA"
printf 'keep-occ\n' >"$OCC_FA/sentinel.txt"
_out="$( ( hash -r 2>/dev/null || :; export PATH="$FAKEBIN:$PATH"; es_make_frozen_snapshot "$REPO" "$OCC_FA" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "occupied destination still refused with failing archive" "$_rc"
assert_contains "occupancy checked before archive" "$_out" "already exists"
assert_file_eq "occupied sentinel preserved across archive failure" "keep-occ" "$OCC_FA/sentinel.txt"

# --- 7. injected extraction failure -----------------------------------------
EX_OUT="$WORK/out-faketar"
EX_SNAP="$EX_OUT/candidate-snapshot"
_out="$( ( hash -r 2>/dev/null || :; export PATH="$FAKETAR:$PATH"; es_make_frozen_snapshot "$REPO" "$EX_SNAP" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "injected extraction failure fails closed" "$_rc"
assert_contains "extraction-stage failure named" "$_out" "extracting the frozen archive failed"
assert_real_dir "failed extraction leaves the reservation for inspection" "$EX_SNAP"
assert_absent "failed extraction publishes no project.godot" "$EX_SNAP/project.godot"
assert_contains "partial-output note reported (extraction)" "$_out" "left in place"
assert_stage_retained "$EX_OUT" "extraction failure retains one private staging dir"

# --- 8. archive without a usable project.godot ------------------------------
NG_OUT="$WORK/out-nogodot"
NG_SNAP="$NG_OUT/candidate-snapshot"
_out="$( ( es_make_frozen_snapshot "$REPO_NOGODOT" "$NG_SNAP" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "archive without project.godot fails closed" "$_rc"
assert_contains "missing project.godot reported" "$_out" "no usable project.godot"
assert_real_dir "missing project.godot leaves the reservation for inspection" "$NG_SNAP"
assert_contains "partial-output note reported (no project.godot)" "$_out" "left in place"

EG_OUT="$WORK/out-emptygd"
EG_SNAP="$EG_OUT/candidate-snapshot"
_out="$( ( es_make_frozen_snapshot "$REPO_EMPTYGD" "$EG_SNAP" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "archive with empty project.godot fails closed" "$_rc"
assert_contains "empty project.godot reported" "$_out" "no usable project.godot"
assert_real_dir "empty project.godot leaves the reservation for inspection" "$EG_SNAP"
assert_contains "partial-output note reported (empty project.godot)" "$_out" "left in place"

# --- 9. non-Git source: prompt, accurate rejection ---------------------------
# GIT_CEILING_DIRECTORIES keeps the enclosing checkout from being discovered,
# so this fixture really is outside any Git repository.
NGIT_OUT="$WORK/out-nogit"
NGIT_SNAP="$NGIT_OUT/candidate-snapshot"
_out="$( ( export GIT_CEILING_DIRECTORIES="$WORK/no-repo"; es_make_frozen_snapshot "$NOGIT" "$NGIT_SNAP" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "non-Git source fails closed" "$_rc"
assert_contains "non-Git reason reported accurately" "$_out" "not a Git working tree"
assert_absent "non-Git source publishes nothing" "$NGIT_SNAP"

# --- 10. argument guards -----------------------------------------------------
_out="$( ( es_make_frozen_snapshot "$WORK/does-not-exist" "$WORK/out-missing/snap" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "missing project dir fails closed" "$_rc"
assert_contains "missing project dir reported" "$_out" "project dir not found"
_out="$( ( es_make_frozen_snapshot "$REPO" "$REPO" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "destination equal to project dir refused" "$_rc"
assert_contains "same-path refusal reported" "$_out" "must differ"
assert_file_eq "project dir not replaced" "preset-tiny" "$REPO/export_presets.cfg"
assert_exists "project working tree untouched" "$REPO/src/extra.txt"

# --- 11. cleanup lets a later attempt use the same absent destination --------
RETRY_OUT="$WORK/out-retry"
RETRY_SNAP="$RETRY_OUT/candidate-snapshot"
_out="$( ( hash -r 2>/dev/null || :; export PATH="$FAKETAR:$PATH"; es_make_frozen_snapshot "$REPO" "$RETRY_SNAP" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "first attempt fails" "$_rc"
assert_real_dir "failed attempt leaves the reservation behind" "$RETRY_SNAP"
assert_absent "failed attempt left no packaged candidate" "$RETRY_SNAP/project.godot"
_out="$( ( es_make_frozen_snapshot "$REPO" "$RETRY_SNAP" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "retry into the failed reservation refuses" "$_rc"
assert_contains "retry refusal is occupancy" "$_out" "already exists as a directory"
RETRY2_SNAP="$WORK/out-retry2/candidate-snapshot"
_out="$( ( es_make_frozen_snapshot "$REPO" "$RETRY2_SNAP" ) 2>&1 )"; _rc=$?
assert_rc_zero "a fresh destination succeeds after the failure" "$_rc"
assert_exists "fresh destination published project.godot" "$RETRY2_SNAP/project.godot"

# --- 12. a published destination is never overwritten ------------------------
_stages_before="$(find "$OUT1" -maxdepth 1 -type d -name '.candidate-snapshot.stage.*' 2>/dev/null | wc -l | tr -d ' ')"
_out="$( ( es_make_frozen_snapshot "$REPO" "$SNAP1" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "second publish into an occupied destination refuses" "$_rc"
assert_contains "rerun refusal explained" "$_out" "already exists as a directory"
assert_file_eq "first snapshot still intact after refusal" "tracked" "$SNAP1/src/main.gd"
_stages_after="$(find "$OUT1" -maxdepth 1 -type d -name '.candidate-snapshot.stage.*' 2>/dev/null | wc -l | tr -d ' ')"
assert_eq "pre-staging refusal creates no new staging dir" "$_stages_before" "$_stages_after"

# --- 13. caller-supplied scratch parent preserved ---------------------------
if [ -n "$PARENT" ]; then
	assert_real_dir "caller scratch parent survives the suite" "$PARENT"
	_parent_after="$(_parent_names "$PARENT" "$(basename "$WORK")")"
	assert_eq "preexisting parent entries untouched by the suite" "$PARENT_BEFORE" "$_parent_after"
else
	printf 'note no EXPORT_SMOKE_TEST_WORK parent supplied; parent preservation not exercised\n'
fi

# --- 14. archive digest evidence -------------------------------------------
DIG_OUT="$WORK/out-digest"
DIG_SNAP="$DIG_OUT/candidate-snapshot"
DIG_FILE="$DIG_OUT/archive.sha256"
_out="$( ( es_make_frozen_snapshot "$REPO" "$DIG_SNAP" "$DIG_FILE" ) 2>&1 )"; _rc=$?
assert_rc_zero "snapshot build with digest evidence succeeds" "$_rc"
( cd "$REPO" && git archive --format=tar HEAD ) >"$WORK/expected-archive.tar" 2>/dev/null
_expected_digest="$(es_sha256 "$WORK/expected-archive.tar")"
assert_contains "digest file records the archive digest" "$(cat "$DIG_FILE")" "archive_sha256=$_expected_digest"
_exp_pre="$(es_sha256 "$REPO/export_presets.cfg")"
assert_contains "digest file records the copied presets digest" "$(cat "$DIG_FILE")" "presets_sha256=$_exp_pre"
assert_eq "digest is 64 characters" "64" "${#_expected_digest}"

DIGX_OUT="$WORK/out-digest-exist"
mkdir -p "$DIGX_OUT"
printf 'keep-digest\n' >"$DIGX_OUT/archive.sha256"
_out="$( ( es_make_frozen_snapshot "$REPO" "$DIGX_OUT/candidate-snapshot" "$DIGX_OUT/archive.sha256" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "pre-existing digest destination refused" "$_rc"
assert_contains "digest no-clobber reason reported" "$_out" "already exists"
assert_file_eq "pre-existing digest destination untouched" "keep-digest" "$DIGX_OUT/archive.sha256"
assert_real_dir "failed digest call leaves its reservation for inspection" "$DIGX_OUT/candidate-snapshot"

# A dangling symlink at the digest destination must also be refused untouched.
DIGL_OUT="$WORK/out-digest-dangling"
mkdir -p "$DIGL_OUT"
ln -s "$WORK/nowhere-digest-target" "$DIGL_OUT/archive.sha256"
_out="$( ( es_make_frozen_snapshot "$REPO" "$DIGL_OUT/candidate-snapshot" "$DIGL_OUT/archive.sha256" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "dangling digest destination refused" "$_rc"
assert_contains "dangling digest refusal reported" "$_out" "already exists"
if [ -L "$DIGL_OUT/archive.sha256" ]; then ok "dangling digest symlink left in place"; else bad "dangling digest symlink was replaced"; fi
assert_absent "digest symlink target not created" "$WORK/nowhere-digest-target"

# Exclusive-create semantics: the final path is opened once with O_EXCL and
# written through that held descriptor; there is no temp pathname to swap.
XC_OUT="$WORK/out-exclusive"
mkdir -p "$XC_OUT"
XC_SENT="$WORK/exclusive-sentinel.txt"
printf 'sentinel-keep\n' >"$XC_SENT"
ln -s "$XC_SENT" "$XC_OUT/dangling"
if _es_create_exclusive "$XC_OUT/dangling" "new-bytes"; then bad "dangling symlink destination accepted"; else ok "dangling symlink destination refused"; fi
assert_file_eq "dangling destination target untouched" "sentinel-keep" "$XC_SENT"
printf 'original\n' >"$XC_OUT/existing"
if _es_create_exclusive "$XC_OUT/existing" "new-bytes"; then bad "existing destination overwritten"; else ok "existing destination refused"; fi
assert_file_eq "existing destination not truncated" "original" "$XC_OUT/existing"
if _es_create_exclusive "$XC_OUT/new" "payload"; then ok "atomic exclusive create succeeds"; else bad "atomic exclusive create failed"; fi
assert_file_eq "atomic create wrote exact bytes" "payload" "$XC_OUT/new"
_xc_tmps="$(find "$XC_OUT" -maxdepth 1 -name '*.tmp.*' 2>/dev/null | wc -l | tr -d ' ')"
assert_eq "exclusive create leaves no temp files" "0" "$_xc_tmps"

# --- 15. digest validator accepts only 64 lowercase hex --------------------
GOOD_SHA="$_expected_digest"
es_is_hex_sha256 "$GOOD_SHA"; assert_eq "valid 64-hex digest accepted" "0" "$?"
_z64=""; _i=0; while [ "$_i" -lt 64 ]; do _z64="${_z64}z"; _i=$((_i + 1)); done
es_is_hex_sha256 "$_z64"; assert_eq "injected 64-char non-hex digest rejected" "1" "$?"
_a63=""; _i=0; while [ "$_i" -lt 63 ]; do _a63="${_a63}a"; _i=$((_i + 1)); done
es_is_hex_sha256 "$_a63"; assert_eq "short digest rejected" "1" "$?"
_A64=""; _i=0; while [ "$_i" -lt 64 ]; do _A64="${_A64}A"; _i=$((_i + 1)); done
es_is_hex_sha256 "$_A64"; assert_eq "uppercase digest rejected (lowercase policy)" "1" "$?"
es_is_hex_sha256 ""; assert_eq "empty digest rejected" "1" "$?"
es_is_commit_sha ""; assert_eq "commit validator rejects empty value" "1" "$?"
_c40=""; _i=0; while [ "$_i" -lt 40 ]; do _c40="${_c40}a"; _i=$((_i + 1)); done
es_is_commit_sha "$_c40"; assert_eq "valid 40-char commit SHA accepted" "0" "$?"
_c40z=""; _i=0; while [ "$_i" -lt 40 ]; do _c40z="${_c40z}z"; _i=$((_i + 1)); done
es_is_commit_sha "$_c40z"; assert_eq "non-hex 40-char commit SHA rejected" "1" "$?"

# --- 16. archive, SHA and tree stay bound to one immutable commit -----------
META_REPO="$WORK/meta-repo"
make_tiny_repo "$META_REPO" yes || { printf 'fixture repo failed\n' >&2; exit 2; }
META_C1="$(es_resolve_head "$META_REPO")"
assert_eq "resolved HEAD is a 40-char SHA" "40" "${#META_C1}"
META_C1_TREE="$(cd "$META_REPO" && git rev-parse --verify --quiet "$META_C1^{tree}")"
assert_eq "tree of C1 is a 40-char SHA" "40" "${#META_C1_TREE}"

# Move HEAD after resolution: modify tracked content and add a new file.
printf 'tracked-v2\n' >"$META_REPO/src/main.gd"
printf 'v2-only\n' >"$META_REPO/src/v2.txt"
(
	cd "$META_REPO" &&
	git add -A &&
	git -c commit.gpgsign=false commit -qm two
) || { printf 'fixture follow-up commit failed\n' >&2; exit 2; }
META_HEAD2="$(es_resolve_head "$META_REPO")"
if [ "$META_C1" != "$META_HEAD2" ]; then ok "fixture HEAD moved after resolution"; else bad "fixture HEAD did not move"; fi

# Archive the ORIGINAL SHA, then derive metadata from that SHA afterwards.
META_SNAP="$WORK/out-meta/candidate-snapshot"
META_DIGEST="$WORK/out-meta/archive.sha256"
_out="$( ( es_make_frozen_snapshot "$META_REPO" "$META_SNAP" "$META_DIGEST" "$META_C1" ) 2>&1 )"; _rc=$?
assert_rc_zero "archive pinned to the original commit succeeds" "$_rc"
assert_file_eq "snapshot content comes from the original commit" "tracked" "$META_SNAP/src/main.gd"
assert_absent "file added by the second commit excluded" "$META_SNAP/src/v2.txt"
( cd "$META_REPO" && git archive --format=tar "$META_C1" ) >"$WORK/meta-expected.tar" 2>/dev/null
assert_contains "digest records original-commit archive bytes" "$(cat "$META_DIGEST")" "archive_sha256=$(es_sha256 "$WORK/meta-expected.tar")"
( cd "$META_REPO" && git show "$META_C1:export_presets.cfg" ) >"$WORK/meta-presets-expected.txt" 2>/dev/null
assert_contains "digest records original-commit presets bytes" "$(cat "$META_DIGEST")" "presets_sha256=$(es_sha256 "$WORK/meta-presets-expected.txt")"
META_C1_TREE_AFTER="$(cd "$META_REPO" && git rev-parse --verify --quiet "$META_C1^{tree}")"
assert_eq "tree derived from the original SHA after archiving" "$META_C1_TREE" "$META_C1_TREE_AFTER"

_n40="deadbeefdeadbeefdeadbeefdeadbeefdeadbeef"
_out="$( ( es_make_frozen_snapshot "$META_REPO" "$WORK/out-badrev-hex/candidate-snapshot" "" "$_z64" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "non-hex 40-char revision rejected" "$_rc"
assert_contains "revision format reason reported" "$_out" "40 lowercase hex"
_out="$( ( es_make_frozen_snapshot "$META_REPO" "$WORK/out-badrev-short/candidate-snapshot" "" "deadbeef" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "short revision rejected" "$_rc"
_out="$( ( es_make_frozen_snapshot "$META_REPO" "$WORK/out-badrev-missing/candidate-snapshot" "" "$_n40" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "well-formed but unknown revision rejected" "$_rc"
assert_contains "unknown revision reason reported" "$_out" "does not resolve"
assert_absent "rejected revisions reserve nothing" "$WORK/out-badrev-hex/candidate-snapshot"

# --- 17. runner preserves a pre-existing output tree -------------------------
RUNNER="$TESTS_DIR/../run_export_smoke.sh"
[ -f "$RUNNER" ] || { printf 'missing %s\n' "$RUNNER" >&2; exit 2; }
# Mirror what the runner will resolve with PROJECT_DIR=$REPO (fixture has no
# tools/toolchain/pin/engine.txt, so this is the fallback constant).
PINNED="$(es_pinned_version "$REPO")"
FAKEGODOT_DIR="$WORK/fake-godot-bin"
mkdir -p "$FAKEGODOT_DIR"
cat >"$FAKEGODOT_DIR/godot" <<EOF
#!/bin/sh
[ -n "\${FAKE_GODOT_LOG:-}" ] && printf '%s\n' "\$*" >> "\$FAKE_GODOT_LOG"
if [ "\$1" = "--version" ]; then printf '%s\n' "$PINNED"; exit 0; fi
if [ "\${FAKE_GODOT_EXPORT_MODE:-fail}" = "app" ]; then
	_last=""
	for _a in "\$@"; do _last="\$_a"; done
	FAKE_APP_SRC="\$FAKE_APP_SRC" python3 - "\$_last" <<'INNER'
import os,sys,zipfile
src=os.environ["FAKE_APP_SRC"]
out=sys.argv[1]
data=open(src,"rb").read()
with zipfile.ZipFile(out,"w",zipfile.ZIP_DEFLATED) as z:
	zi=zipfile.ZipInfo("Fake.app/Contents/MacOS/FakeApp")
	zi.external_attr=(0o100755 << 16)
	z.writestr(zi,data)
INNER
	[ \$? -eq 0 ] && exit 0
	exit 1
fi
exit 1
EOF
chmod +x "$FAKEGODOT_DIR/godot"
ROUT="$WORK/runner-out"
mkdir -p "$ROUT"
printf 'report-keep\n' >"$ROUT/export-smoke-report.txt"
printf 'sums-keep\n' >"$ROUT/SHA256SUMS.txt"
printf 'package-keep\n' >"$ROUT/Roadstorm-Linux-x86_64"
printf 'pck-keep\n' >"$ROUT/Roadstorm-Linux-x86_64.pck"
printf 'log-keep\n' >"$ROUT/export-Linux.log"
printf 'link-target-keep\n' >"$WORK/runner-link-sentinel.txt"
ln -s "$WORK/runner-link-sentinel.txt" "$ROUT/output-link"
_runner_before="$(cd "$ROUT" && find . -mindepth 1 | sort | tr '\n' ',')"
_out="$( GODOT_BIN="$FAKEGODOT_DIR/godot" sh "$RUNNER" --platform Linux --out "$ROUT" 2>&1 )"; _rc=$?
assert_rc_nonzero "runner refuses a pre-existing output directory" "$_rc"
assert_contains "runner refusal names preservation" "$_out" "already exists"
assert_absent "runner created no candidate-snapshot" "$ROUT/candidate-snapshot"
assert_absent "runner wrote no archive digest" "$ROUT/.candidate-snapshot.archive-sha256"
assert_file_eq "existing report untouched" "report-keep" "$ROUT/export-smoke-report.txt"
assert_file_eq "existing SHA256SUMS untouched" "sums-keep" "$ROUT/SHA256SUMS.txt"
assert_file_eq "existing package untouched" "package-keep" "$ROUT/Roadstorm-Linux-x86_64"
assert_file_eq "existing pack untouched" "pck-keep" "$ROUT/Roadstorm-Linux-x86_64.pck"
assert_file_eq "existing log untouched" "log-keep" "$ROUT/export-Linux.log"
if [ -L "$ROUT/output-link" ]; then ok "existing symlink left as a symlink"; else bad "existing symlink was replaced"; fi
assert_file_eq "symlink still resolves to its target" "link-target-keep" "$ROUT/output-link"
_runner_after="$(cd "$ROUT" && find . -mindepth 1 | sort | tr '\n' ',')"
assert_eq "output tree contents unchanged" "$_runner_before" "$_runner_after"

# A fresh output dir is reserved and the report must bind to one SHA even
# when the engine export fails (the fake godot exits 1).
RF_OUT="$WORK/runner-fresh-out"
RUN_SHA="$(es_resolve_head "$REPO")"
assert_eq "runner fixture HEAD resolved" "40" "${#RUN_SHA}"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" sh "$RUNNER" --platform Linux --out "$RF_OUT" 2>&1 )"; _rc=$?
assert_eq "failed export makes the runner exit 1" "1" "$_rc"
RREP="$RF_OUT/export-smoke-report.txt"
assert_exists "report written before the export attempt" "$RREP"
_rep_sha="$(sed -n 's/^head_commit=//p' "$RREP" | head -n 1)"
assert_eq "report source commit = resolved SHA" "$RUN_SHA" "$_rep_sha"
_rep_tree="$(sed -n 's/^head_tree=//p' "$RREP" | head -n 1)"
_exp_tree="$(cd "$REPO" && git rev-parse --verify --quiet "$RUN_SHA^{tree}")"
assert_eq "report tree = tree(resolved SHA)" "$_exp_tree" "$_rep_tree"
_rep_arch="$(sed -n 's/^archive_sha256=//p' "$RREP" | head -n 1)"
( cd "$REPO" && git archive --format=tar "$RUN_SHA" ) >"$WORK/report-expected.tar" 2>/dev/null
assert_eq "report archive digest = sha256(git archive <resolved SHA>)" "$(es_sha256 "$WORK/report-expected.tar")" "$_rep_arch"
_rep_cand="$(sed -n 's/^candidate_digest=//p' "$RREP" | head -n 1)"
_rep_pg="$(sed -n 's/^project_godot_sha256=//p' "$RREP" | head -n 1)"
printf 'archive_sha256=%s\npresets_sha256=%s\nproject_godot_sha256=%s\n' "$_rep_arch" "$(es_sha256 "$REPO/export_presets.cfg")" "$_rep_pg" >"$WORK/cand-input.txt"
assert_eq "report candidate digest covers archive, presets and frozen settings" "$(es_sha256 "$WORK/cand-input.txt")" "$_rep_cand"
assert_exists "private digest evidence retained in the output" "$RF_OUT/.candidate-snapshot.archive-sha256"
_exp_pre_live="$(es_sha256 "$REPO/export_presets.cfg")"
assert_contains "retained evidence still records both digests" "$(cat "$RF_OUT/.candidate-snapshot.archive-sha256")" "presets_sha256=$_exp_pre_live"
_rep_live_match="$(sed -n 's/^presets_live_matches_commit=//p' "$RREP" | head -n 1)"
assert_eq "runner reports live presets match commit" "true" "$_rep_live_match"
_rep_src="$(sed -n 's/^presets_source=//p' "$RREP" | head -n 1)"
assert_eq "runner reports commit-bound presets source" "head-commit" "$_rep_src"

# --- 17b. engine export lock -------------------------------------------------
# The runner enters the engine only while it holds the engine export lock that
# ci.sh export also takes (ci_engine_export_lock_take), and releases it when
# the engine returns. A held lock fails the platform closed before the engine
# runs. CI_EXPORT_ENGINE_LOCK keeps these probes private.
case "$(command -v flock lockf 2>/dev/null | head -n 1)" in
	*/flock)
		EL_PROBE='flock -n "$CI_EXPORT_ENGINE_LOCK" true'
		EL_HOLD='flock -x -w 5'
		;;
	*)
		EL_PROBE='lockf -k -s -t 0 "$CI_EXPORT_ENGINE_LOCK" true'
		EL_HOLD='lockf -k -s -t 5'
		;;
esac
EL_GODOT_DIR="$WORK/fake-godot-lock-bin"
mkdir -p "$EL_GODOT_DIR"
cat >"$EL_GODOT_DIR/godot" <<EOF
#!/bin/sh
[ -n "\${FAKE_GODOT_LOG:-}" ] && printf '%s\n' "\$*" >> "\$FAKE_GODOT_LOG"
if [ "\$1" = "--version" ]; then printf '%s\n' "$PINNED"; exit 0; fi
if $EL_PROBE; then echo free >"$WORK/engine-lock-state"; else echo held >"$WORK/engine-lock-state"; fi
exit 1
EOF
chmod +x "$EL_GODOT_DIR/godot"
rm -f "$WORK/engine-lock-state"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$EL_GODOT_DIR/godot" "$TEST_SH" "$RUNNER" --platform Linux --out "$WORK/out-engine-lock" 2>&1 )"; _rc=$?
assert_file_eq "the engine export runs under the engine export lock" "held" "$WORK/engine-lock-state"
if sh -c "$EL_PROBE"; then
	ok "the engine export lock is free once the runner returns"
else
	bad "the engine export lock is still held after the runner returned"
fi

rm -f "$WORK/engine-lock-state" "$WORK/el-hold-ready" "$WORK/el-hold-done" "$WORK/el-godot.log"
$EL_HOLD "$CI_EXPORT_ENGINE_LOCK" sh -c ': >"$1"; while [ ! -e "$2" ]; do sleep 0.2 2>/dev/null || sleep 1; done' sh \
	"$WORK/el-hold-ready" "$WORK/el-hold-done" &
_el_hold_pid=$!
_n=0
while [ ! -e "$WORK/el-hold-ready" ]; do
	kill -0 "$_el_hold_pid" 2>/dev/null || break
	_n=$((_n + 1)); [ "$_n" -ge 100 ] && break
	sleep 0.2 2>/dev/null || sleep 1
done
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$EL_GODOT_DIR/godot" CI_EXPORT_ENGINE_LOCK_WAIT=1 FAKE_GODOT_LOG="$WORK/el-godot.log" \
	"$TEST_SH" "$RUNNER" --platform Linux --out "$WORK/out-engine-lock-held" 2>&1 )"; _rc=$?
: >"$WORK/el-hold-done"
wait "$_el_hold_pid" 2>/dev/null
assert_exists "the engine export lock holder was live" "$WORK/el-hold-ready"
assert_eq "a held engine export lock fails the runner" "1" "$_rc"
assert_absent "a held engine export lock keeps the engine from exporting" "$WORK/engine-lock-state"
if grep -q -- '--export-release' "$WORK/el-godot.log" 2>/dev/null; then
	bad "the engine was asked to export while the lock was held"
else
	ok "the engine was never asked to export while the lock was held"
fi
_el_rep="$(cat "$WORK/out-engine-lock-held/export-smoke-report.txt" 2>/dev/null)"
assert_contains "the report records the Linux platform as failed" "$_el_rep" "status=FAILED"
assert_contains "the report names reason=lock-timeout" "$_el_rep" "reason=lock-timeout"
assert_contains "the report keeps the fail-closed wait text" "$_el_rep" "timed out after 1s waiting for lock $CI_EXPORT_ENGINE_LOCK"

# --- 18. Sol adversarial repros ---------------------------------------------
# (a) An archive-provided symlink must be rejected before extraction.
ADV_REPO="$WORK/adv-symlink-repo"
make_tiny_repo "$ADV_REPO" yes || { printf 'fixture repo failed\n' >&2; exit 2; }
EXT_SENT="$WORK/external-presets-sentinel.txt"
printf 'external-keep\n' >"$EXT_SENT"
rm -f "$ADV_REPO/export_presets.cfg"
ln -s "$EXT_SENT" "$ADV_REPO/export_presets.cfg"
(
	cd "$ADV_REPO" &&
	git add -A &&
	git -c commit.gpgsign=false commit -qm adv-symlink
) || { printf 'fixture commit failed\n' >&2; exit 2; }
_out="$( ( es_make_frozen_snapshot "$ADV_REPO" "$WORK/out-adv-symlink/candidate-snapshot" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "archive-provided symlink fails closed" "$_rc"
assert_contains "unsafe archive entry type reported" "$_out" "unsafe archive entry type"
assert_file_eq "external sentinel untouched by archived symlink" "external-keep" "$EXT_SENT"

# (b) The presets digest binds to the copied bytes: after the snapshot is
# built, changing the live preset source must not alter the recorded digest.
TAMPER_REPO="$WORK/tamper-repo"
make_tiny_repo "$TAMPER_REPO" yes || { printf 'fixture repo failed\n' >&2; exit 2; }
ORIG_PRE_SHA="$(es_sha256 "$TAMPER_REPO/export_presets.cfg")"
T_SNAP="$WORK/out-tamper/candidate-snapshot"
T_DIGEST="$WORK/out-tamper/archive.sha256"
_out="$( ( es_make_frozen_snapshot "$TAMPER_REPO" "$T_SNAP" "$T_DIGEST" ) 2>&1 )"; _rc=$?
assert_rc_zero "snapshot build succeeds for the presets binding control" "$_rc"
printf '# changed after snapshot\n' >>"$TAMPER_REPO/export_presets.cfg"
LATER_PRE_SHA="$(es_sha256 "$TAMPER_REPO/export_presets.cfg")"
assert_contains "recorded presets digest still matches the copied bytes" "$(cat "$T_DIGEST")" "presets_sha256=$ORIG_PRE_SHA"
if [ "$ORIG_PRE_SHA" != "$LATER_PRE_SHA" ]; then
	ok "live preset source changed after the snapshot"
else
	bad "fixture did not change the live preset source"
fi

# (c) Replacing the reserved destination with a symlink just before tar must
# not redirect extraction into the external directory.
VICTIM="$WORK/victim-dir"
mkdir -p "$VICTIM"
printf 'victim-keep\n' >"$VICTIM/sentinel.txt"
SWAP_BACKUP="$WORK/reservation-backup"
FAKETARSWAP_DIR="$WORK/fake-tar-swap-bin"
mkdir -p "$FAKETARSWAP_DIR"
cat >"$FAKETARSWAP_DIR/tar" <<EOF
#!/bin/sh
if [ "\$1" = "-x" ]; then
	_d="\$PWD"
	cd /
	mv "\$_d" "$SWAP_BACKUP" 2>/dev/null || { rm -rf "$SWAP_BACKUP"; mv "\$_d" "$SWAP_BACKUP"; }
	ln -s "$VICTIM" "\$_d"
	cd "$SWAP_BACKUP"
fi
exec "$_REAL_TAR" "\$@"
EOF
chmod +x "$FAKETARSWAP_DIR/tar"
SWAP_SNAP="$WORK/out-swap/candidate-snapshot"
_out="$( ( hash -r 2>/dev/null || :; export PATH="$FAKETARSWAP_DIR:$PATH"; es_make_frozen_snapshot "$REPO" "$SWAP_SNAP" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "destination swap before tar fails closed" "$_rc"
assert_contains "concurrent replacement reported" "$_out" "replaced concurrently"
assert_file_eq "victim sentinel untouched" "victim-keep" "$VICTIM/sentinel.txt"
assert_absent "extraction did not write through the swapped symlink" "$VICTIM/project.godot"
assert_real_dir "extraction landed in the held reservation inode" "$SWAP_BACKUP"
assert_stage_retained "$WORK/out-swap" "destination swap retains one private staging dir"

# (d) Swap BEFORE the held-directory cd: es_build_reserved must detect the
# replacement at the process cwd and write nothing into the victim.
PRE_BASE="$WORK/out-preswap"
mkdir -p "$PRE_BASE"
PRE_DEST="$PRE_BASE/candidate-snapshot"
mkdir -p "$PRE_DEST"
PRE_IDS="$(_es_path_ids "$PRE_DEST")" || { printf 'cannot identify pre-swap fixture\n' >&2; exit 2; }
PRE_VICTIM="$WORK/preswap-victim"
mkdir -p "$PRE_VICTIM"
printf 'preswap-victim-keep\n' >"$PRE_VICTIM/sentinel.txt"
PRE_BACKUP="$WORK/preswap-backup"
mv "$PRE_DEST" "$PRE_BACKUP"
ln -s "$PRE_VICTIM" "$PRE_DEST"
( cd "$REPO" && git archive --format=tar HEAD ) >"$WORK/preswap.tar" 2>/dev/null
( cd "$REPO" && git show HEAD:export_presets.cfg ) >"$WORK/preswap-presrc.txt" 2>/dev/null
mkdir -p "$WORK/preswap-stage"
_out="$( es_build_reserved "$PRE_DEST" "$PRE_IDS" "$WORK/preswap.tar" "$WORK/preswap-stage" "$REPO" "$WORK/preswap-presrc.txt" 2>&1 )"; _rc=$?
assert_rc_nonzero "swap before cd refused before any write" "$_rc"
assert_contains "cwd identity rejection reported" "$_out" "replaced before it was entered"
assert_file_eq "pre-cd victim sentinel untouched" "preswap-victim-keep" "$PRE_VICTIM/sentinel.txt"
assert_absent "nothing written through the pre-cd symlink" "$PRE_VICTIM/project.godot"
_victim_entries="$(find "$PRE_VICTIM" -mindepth 1 | wc -l | tr -d ' ')"
assert_eq "victim directory still holds only its sentinel" "1" "$_victim_entries"

# Valid flow through the held-directory builder.
OKB_DEST="$WORK/out-heldok/candidate-snapshot"
mkdir -p "$OKB_DEST"
OKB_IDS="$(_es_path_ids "$OKB_DEST")" || { printf 'cannot identify held fixture\n' >&2; exit 2; }
mkdir -p "$WORK/heldok-stage"
_out="$( es_build_reserved "$OKB_DEST" "$OKB_IDS" "$WORK/preswap.tar" "$WORK/heldok-stage" "$REPO" "$WORK/preswap-presrc.txt" 2>&1 )"; _rc=$?
assert_rc_zero "held-directory build succeeds" "$_rc"
assert_exists "held build extracted project.godot" "$OKB_DEST/project.godot"
assert_file_eq "held build overlaid presets" "preset-tiny" "$OKB_DEST/export_presets.cfg"

# (e) Archive classification: only regular files/directories inside the root.
_vi=0
_val_work() { _vi=$((_vi + 1)); VAL_WORK="$WORK/classifier-work-$_vi"; mkdir -p "$VAL_WORK"; }
_val_work
V_OK="$WORK/val-ok"
mkdir -p "$V_OK/src"
printf 'hi\n' >"$V_OK/src/f.txt"
printf 'top\n' >"$V_OK/top.txt"
tar -cf "$WORK/val-ok.tar" -C "$V_OK" . 2>/dev/null
_val_work
_out="$( es_validate_archive "$WORK/val-ok.tar" "$VAL_WORK" 2>&1 )"; _rc=$?
assert_rc_zero "classifier accepts a regular-file/dir archive" "$_rc"
V_LINK="$WORK/val-link"
mkdir -p "$V_LINK"
printf 'x\n' >"$V_LINK/f.txt"
ln -s /etc/passwd "$V_LINK/link"
tar -cf "$WORK/val-link.tar" -C "$V_LINK" . 2>/dev/null
_val_work
_out="$( es_validate_archive "$WORK/val-link.tar" "$VAL_WORK" 2>&1 )"; _rc=$?
assert_rc_nonzero "classifier rejects a symlink member" "$_rc"
assert_contains "symlink type reason reported" "$_out" "unsafe archive entry type"
V_HARD="$WORK/val-hard"
mkdir -p "$V_HARD"
printf 'x\n' >"$V_HARD/a"
ln "$V_HARD/a" "$V_HARD/b"
tar -cf "$WORK/val-hard.tar" -C "$V_HARD" . 2>/dev/null
_val_work
_out="$( es_validate_archive "$WORK/val-hard.tar" "$VAL_WORK" 2>&1 )"; _rc=$?
assert_rc_nonzero "classifier rejects a hard-link member" "$_rc"
assert_contains "hard-link type reason reported" "$_out" "unsafe archive entry type"
V_TRAV="$WORK/val-trav"
mkdir -p "$V_TRAV/sub"
printf 'evil\n' >"$V_TRAV/evil.txt"
( cd "$V_TRAV/sub" && tar -cf "$WORK/val-trav.tar" ../evil.txt 2>/dev/null )
_val_work
_out="$( es_validate_archive "$WORK/val-trav.tar" "$VAL_WORK" 2>&1 )"; _rc=$?
assert_rc_nonzero "classifier rejects upward traversal" "$_rc"
assert_contains "traversal path reason reported" "$_out" "unsafe archive path"
if tar -Pcf "$WORK/val-abs.tar" -C / "$V_OK/top.txt" 2>/dev/null || tar --absolute-names -cf "$WORK/val-abs.tar" -C / "$V_OK/top.txt" 2>/dev/null; then
	_val_work
_out="$( es_validate_archive "$WORK/val-abs.tar" "$VAL_WORK" 2>&1 )"; _rc=$?
	assert_rc_nonzero "classifier rejects an absolute path" "$_rc"
	assert_contains "absolute path reason reported" "$_out" "unsafe archive path"
else
	printf 'note absolute-name archive creation unsupported here; skipped\n'
fi

# --- 19. project root, default output, diagnostics --------------------------
# A repository subdirectory must be refused rather than archived as a subtree.
_out="$( ( es_make_frozen_snapshot "$REPO/src" "$WORK/out-subdir/candidate-snapshot" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "repository subdirectory refused" "$_rc"
assert_contains "subdirectory reason reported" "$_out" "subdirectory"
assert_absent "subdirectory attempt publishes nothing" "$WORK/out-subdir/candidate-snapshot"

# Without --out, repeated runs each reserve a unique fresh directory.
DEF_BASE="$REPO/work/agents/export-smoke/outputs"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" sh "$RUNNER" --platform Linux 2>&1 )"; _rc=$?
assert_eq "first default-output run reaches the export stage (rc 1)" "1" "$_rc"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" sh "$RUNNER" --platform Linux 2>&1 )"; _rc=$?
assert_eq "second default-output run still runs (rc 1)" "1" "$_rc"
_def_runs="$(find "$DEF_BASE" -mindepth 1 -maxdepth 1 -type d -name 'run.*' 2>/dev/null | wc -l | tr -d ' ')"
assert_eq "two unique default output directories reserved" "2" "$_def_runs"
_def_reports="$(find "$DEF_BASE" -mindepth 2 -maxdepth 2 -name export-smoke-report.txt 2>/dev/null | wc -l | tr -d ' ')"
assert_eq "both default runs wrote reports" "2" "$_def_reports"

# An explicit --out that now exists is still refused untouched.
printf 'default-base-keep\n' >"$DEF_BASE/base-sentinel.txt"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" sh "$RUNNER" --platform Linux --out "$DEF_BASE" 2>&1 )"; _rc=$?
assert_rc_nonzero "explicit existing --out refused after default runs" "$_rc"
assert_contains "explicit refusal names the existing destination" "$_out" "already exists"
assert_file_eq "default output base sentinel untouched" "default-base-keep" "$DEF_BASE/base-sentinel.txt"

# Distinct diagnostics for creation failures vs an occupied destination.
RO_PARENT="$WORK/ro-parent"
mkdir -p "$RO_PARENT"
chmod 0555 "$RO_PARENT"
if [ "$(id -u 2>/dev/null || printf '0')" -eq 0 ]; then
	printf 'note permission-diagnostic control skipped (running as root)\n'
else
	_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" sh "$RUNNER" --platform Linux --out "$RO_PARENT/no/out" 2>&1 )"; _rc=$?
	assert_rc_nonzero "uncreatable parent fails closed" "$_rc"
	case "$_out" in
	*"already exists"*) bad "uncreatable parent misreported as already exists" ;;
	*) ok "uncreatable parent not reported as already exists" ;;
	esac
	assert_contains "uncreatable parent diagnostic" "$_out" "cannot create output parent"
	_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" sh "$RUNNER" --platform Linux --out "$RO_PARENT/out" 2>&1 )"; _rc=$?
	assert_rc_nonzero "uncreatable leaf fails closed" "$_rc"
	case "$_out" in
	*"already exists"*) bad "uncreatable leaf misreported as already exists" ;;
	*) ok "uncreatable leaf not reported as already exists" ;;
	esac
	assert_contains "uncreatable leaf diagnostic" "$_out" "cannot create output dir"
fi
chmod 0755 "$RO_PARENT"

# --- 20. no recursive deletion through a mutable pathname -------------------
# A cleanup call whose pathname was swapped for a foreign directory must leave
# that directory untouched (the function never deletes).
SW_STAGE="$WORK/sw-stage"
mkdir -p "$SW_STAGE"
printf 'stage-own-bytes\n' >"$SW_STAGE/candidate.tar"
SW_IDS="$(_es_path_ids "$SW_STAGE")" || { printf 'cannot identify stage fixture\n' >&2; exit 2; }
SW_FOREIGN="$WORK/sw-foreign"
mkdir -p "$SW_FOREIGN/sub"
printf 'foreign-keep\n' >"$SW_FOREIGN/sub/keep.txt"
mv "$SW_STAGE" "$WORK/sw-stage-backup"
ln -s "$SW_FOREIGN" "$SW_STAGE"
_es_cleanup_stage "$SW_STAGE" "$SW_IDS"
assert_file_eq "foreign tree at swapped stage path untouched" "foreign-keep" "$SW_FOREIGN/sub/keep.txt"
assert_absent "cleanup wrote nothing through the swapped path" "$SW_FOREIGN/candidate.tar"

# Failure paths must not invoke rm at all.
FAKERM_DIR="$WORK/fake-rm-bin"
mkdir -p "$FAKERM_DIR"
REAL_RM="$(command -v rm)"
cat >"$FAKERM_DIR/rm" <<EOF
#!/bin/sh
printf 'RM-CALLED\n' >> "$WORK/rm-marker"
exec "$REAL_RM" "\$@"
EOF
chmod +x "$FAKERM_DIR/rm"
NORM_OUT="$WORK/out-normorm"
_out="$( ( hash -r 2>/dev/null || :; export PATH="$FAKERM_DIR:$FAKETAR:$PATH"; es_make_frozen_snapshot "$REPO" "$NORM_OUT/candidate-snapshot" ) 2>&1 )"; _rc=$?
assert_rc_nonzero "failure path under rm shim still fails closed" "$_rc"
assert_absent "no rm invocation during snapshot failure handling" "$WORK/rm-marker"
assert_stage_retained "$NORM_OUT" "failure under rm shim retains its staging dir"

# --- 21. commit-bound presets, bounded capture, validated source copy -------
# (a) The live preset file differs from HEAD: the COMMITTED bytes are built.
LP_REPO="$WORK/live-preset-repo"
make_tiny_repo "$LP_REPO" yes || { printf 'fixture repo failed\n' >&2; exit 2; }
( cd "$LP_REPO" && git show HEAD:export_presets.cfg ) >"$WORK/lp-committed.txt" 2>/dev/null
LP_COMMITTED_SHA="$(es_sha256 "$WORK/lp-committed.txt")"
printf 'preset-LIVE-uncommitted\n' >"$LP_REPO/export_presets.cfg"
LP_LIVE_SHA="$(es_sha256 "$LP_REPO/export_presets.cfg")"
LP_C1_SHA="$(es_resolve_head "$LP_REPO")"
if [ "$LP_COMMITTED_SHA" != "$LP_LIVE_SHA" ]; then ok "fixture has live presets differing from HEAD"; else bad "fixture presets do not differ"; fi
LP_OUT="$WORK/out-live-preset"
LP_SNAP="$LP_OUT/candidate-snapshot"
LP_DIG="$LP_OUT/archive.sha256"
_out="$( es_make_frozen_snapshot "$LP_REPO" "$LP_SNAP" "$LP_DIG" 2>&1 )"; _rc=$?
assert_rc_zero "snapshot builds from committed presets when live differs" "$_rc"
assert_file_eq "candidate presets are the committed bytes" "preset-tiny" "$LP_SNAP/export_presets.cfg"
assert_contains "recorded presets digest is the committed-bytes digest" "$(cat "$LP_DIG")" "presets_sha256=$LP_COMMITTED_SHA"

# Runner-level diagnostic with a live preset differing from HEAD.
LP_RUN_OUT="$WORK/out-live-preset-runner"
_out="$( PROJECT_DIR="$LP_REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" sh "$RUNNER" --platform Linux --out "$LP_RUN_OUT" 2>&1 )"; _rc=$?
assert_eq "live-preset runner still reaches the export stage (rc 1)" "1" "$_rc"
LP_REP="$LP_RUN_OUT/export-smoke-report.txt"
assert_exists "live-preset runner wrote a report" "$LP_REP"
assert_contains "runner warns about differing live presets" "$_out" "differs from $LP_C1_SHA:export_presets.cfg"
LP_MATCH="$(sed -n 's/^presets_live_matches_commit=//p' "$LP_REP" | head -n 1)"
assert_eq "runner reports live presets differ" "false" "$LP_MATCH"
LP_SRC="$(sed -n 's/^presets_source=//p' "$LP_REP" | head -n 1)"
assert_eq "runner reports commit-bound presets source" "head-commit" "$LP_SRC"
LP_ARCH="$(sed -n 's/^archive_sha256=//p' "$LP_REP" | head -n 1)"
LP_SHA="$(es_resolve_head "$LP_REPO")"
( cd "$LP_REPO" && git archive --format=tar "$LP_SHA" ) >"$WORK/lp-runner-expected.tar" 2>/dev/null
assert_eq "runner archive digest binds the exact commit" "$(es_sha256 "$WORK/lp-runner-expected.tar")" "$LP_ARCH"

# (b) >=1 MiB on stderr must not deadlock; direct descriptors and bounded run.
BIG="$WORK/out-bigrun"
mkdir -p "$BIG"
_bt0="$(date +%s)"
( export ES_EXCLUSIVE_TIMEOUT=5; es_run_exclusive . "$BIG/out.bin" "$BIG/err.bin" -- sh -c 'printf ok; head -c 1048576 /dev/zero >&2' ) 2>/dev/null; _brc=$?
_bt1="$(date +%s)"
assert_rc_zero "1 MiB stderr capture succeeds" "$_brc"
assert_file_eq "stdout captured exactly" "ok" "$BIG/out.bin"
_errsz="$(wc -c <"$BIG/err.bin" | tr -d ' ')"
assert_eq "full 1 MiB stderr captured" "1048576" "$_errsz"
if [ $((_bt1 - _bt0)) -le 5 ]; then ok "large capture stayed within its bound"; else bad "large capture exceeded its bound"; fi

# (c) A FIFO source is refused without blocking and creates no destination.
FIFO_SRC="$WORK/copy-fifo-src"
mkfifo "$FIFO_SRC"
FIFO_OUT="$WORK/out-fifo"
mkdir -p "$FIFO_OUT"
_ft0="$(date +%s)"
( export ES_EXCLUSIVE_TIMEOUT=3; _es_copy_exclusive "$FIFO_SRC" "$FIFO_OUT/dst" "$FIFO_OUT/err" ) 2>/dev/null; _frc=$?
_ft1="$(date +%s)"
assert_rc_nonzero "FIFO source refused" "$_frc"
assert_absent "no destination created from a FIFO" "$FIFO_OUT/dst"
if [ -p "$FIFO_SRC" ]; then ok "FIFO left intact"; else bad "FIFO was consumed or removed"; fi
if [ $((_ft1 - _ft0)) -le 3 ]; then ok "FIFO refusal stayed within its bound"; else bad "FIFO open exceeded its bound"; fi
assert_contains "non-regular source reason recorded" "$(cat "$FIFO_OUT/err" 2>/dev/null)" "not a regular file"

# (d) A symlinked source is refused without following it.
SL_TARGET="$WORK/link-src-target.txt"
printf 'target-keep\n' >"$SL_TARGET"
ln -s "$SL_TARGET" "$WORK/link-src"
_es_copy_exclusive "$WORK/link-src" "$FIFO_OUT/dst2" "$FIFO_OUT/err2" 2>/dev/null; _src=$?
assert_rc_nonzero "symlink source refused" "$_src"
assert_file_eq "symlink target untouched" "target-keep" "$SL_TARGET"
assert_absent "no destination created through a symlink source" "$FIFO_OUT/dst2"

# --- 22. platform validation, duplicates, macOS probe verdicts --------------
APP_SRC="$WORK/fake-app-bin/FakeApp"
mkdir -p "$(dirname "$APP_SRC")"
# The fake package mirrors the real engine output the launch probe reads: the
# boot handoff line src/boot/boot.gd prints and the exact ready marker that
# src/boot/main_menu.gd::_ready prints last (ES_MENU_READY_MARKER from
# lib/common.sh, expanded into the fake here). The assertion right below
# proves main_menu.gd still prints that marker, so the fake cannot drift from
# the game silently. FAKE_APP_MENU_LINE replaces the marker for negative cases.
cat >"$APP_SRC" <<APP_EOF
#!/bin/sh
if [ "\$1" = "--headless" ]; then
	printf '%s\\n' '[boot] handing off to menu: res://scenes/main_menu.tscn'
	printf '%s\\n' "\${FAKE_APP_MENU_LINE:-$ES_MENU_READY_MARKER}"
	exit "\${FAKE_APP_HEADLESS_EXIT:-0}"
fi
sleep "\${FAKE_APP_WINDOWED_SLEEP:-3}"
exit "\${FAKE_APP_WINDOWED_EXIT:-0}"
APP_EOF
chmod +x "$APP_SRC"
REAL_MENU_SCRIPT="$TESTS_DIR/../../../src/boot/main_menu.gd"
if [ -f "$REAL_MENU_SCRIPT" ]; then
	_real_marker_n="$(grep -Fc "print(\"$ES_MENU_READY_MARKER\")" "$REAL_MENU_SCRIPT")"
	assert_eq "fake app marker mirrors the one print in src/boot/main_menu.gd" "1" "$_real_marker_n"
else
	bad "src/boot/main_menu.gd is missing beside the suite; the fake marker cannot be tied to the game"
fi
assert_eq "fake app prints the exact ready marker as a whole line" "$ES_MENU_READY_MARKER" "$("$APP_SRC" --headless | sed -n 2p)"
LAUNCH_SHIM="$WORK/fake-launch-bin"
mkdir -p "$LAUNCH_SHIM"
cat >"$LAUNCH_SHIM/screencapture" <<'SHOT_EOF'
#!/bin/sh
_last=""
for _a in "$@"; do _last="$_a"; done
[ "${FAKE_SCREENSHOT_FAIL:-0}" = "1" ] && exit 1
printf 'PNG' > "$_last"
SHOT_EOF
cat >"$LAUNCH_SHIM/codesign" <<'CS_EOF'
#!/bin/sh
[ "${FAKE_CODESIGN_FAIL:-0}" = "1" ] && { echo "codesign failed" >&2; exit 1; }
echo "Executable=/x"
echo "Signature=adhoc"
CS_EOF
chmod +x "$LAUNCH_SHIM/screencapture" "$LAUNCH_SHIM/codesign"
_rep_val() { sed -n "s/^[ ]*$1=//p" "$2" | tail -n 1; }

# (a) Unsupported and mixed platform requests fail before engine/output work.
ENGLOG="$WORK/engine-calls.log"
rm -f "$ENGLOG"
_out="$( GODOT_BIN="$FAKEGODOT_DIR/godot" FAKE_GODOT_LOG="$ENGLOG" sh "$RUNNER" --platform Linuz --out "$WORK/out-badplat" 2>&1 )"; _rc=$?
assert_rc_nonzero "unsupported platform fails closed" "$_rc"
assert_contains "unsupported platform diagnostic" "$_out" "unknown --platform value 'Linuz'"
assert_absent "unsupported platform reserves no output dir" "$WORK/out-badplat"
assert_absent "unsupported platform never runs the engine" "$ENGLOG"
_out="$( GODOT_BIN="$FAKEGODOT_DIR/godot" FAKE_GODOT_LOG="$ENGLOG" sh "$RUNNER" --platform Linux --platform Linuz --out "$WORK/out-mixedplat" 2>&1 )"; _rc=$?
assert_rc_nonzero "mixed valid/invalid platform request fails closed" "$_rc"
assert_contains "mixed request diagnostic" "$_out" "unknown --platform value 'Linuz'"
assert_absent "mixed request reserves no output dir" "$WORK/out-mixedplat"

# (b) Repeated flags de-duplicate deterministically without a misleading Godot
# failure, and a failed export cannot claim packaging checks passed.
DUP_OUT="$WORK/out-dup"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" sh "$RUNNER" --platform Linux --platform Linux --out "$DUP_OUT" 2>&1 )"; _rc=$?
assert_eq "duplicate platform request still reports export failure once" "1" "$_rc"
DUP_REP="$DUP_OUT/export-smoke-report.txt"
_plines="$(grep -c '^platform=Linux ' "$DUP_REP" 2>/dev/null || printf '0')"
assert_eq "duplicate flag yields exactly one Linux attempt" "1" "$_plines"
_dlogs="$(find "$DUP_OUT" -maxdepth 1 -name 'export-Linux.log*' 2>/dev/null | wc -l | tr -d ' ')"
assert_eq "duplicate flag creates one export log" "1" "$_dlogs"
assert_eq "requested platforms de-duplicated" " Linux" "$(_rep_val requested_platforms "$DUP_REP")"
assert_contains "duplicate attempt names the engine result, not log creation" "$(sed -n '/^platform=Linux/,+3p' "$DUP_REP")" "godot --export-release exited"
case "$(_rep_val dev_tooling_packaged "$DUP_REP")" in
NOT_VERIFIED*) ok "failed export does not claim dev-tool exclusion verified" ;;
*) bad "failed export claimed dev-tool exclusion verification" ;;
esac
case "$(_rep_val all_package_components_checksummed "$DUP_REP")" in
NOT_VERIFIED*) ok "failed export does not claim component checksums verified" ;;
*) bad "failed export claimed component checksum verification" ;;
esac
assert_eq "failed export marks packaging incomplete" "false" "$(_rep_val packaging_checks_complete "$DUP_REP")"
if grep -q '^  package_inventory=PASS' "$DUP_REP"; then bad "failed export claimed a packaging PASS"; else ok "failed export claims no packaging PASS"; fi

# (c) Full macOS probe: verdict follows observed windowed run, screenshot,
# signature and executable evidence.
MAC_OK="$WORK/out-mac-full-ok"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" FAKE_GODOT_EXPORT_MODE=app \
	FAKE_APP_SRC="$APP_SRC" FAKE_APP_HEADLESS_EXIT=0 FAKE_APP_WINDOWED_SLEEP=2 FAKE_APP_WINDOWED_EXIT=0 \
	PATH="$LAUNCH_SHIM:$PATH" sh "$RUNNER" --platform macOS --launch-probe full --out "$MAC_OK" 2>&1 )"; _rc=$?
MAC_REP="$MAC_OK/export-smoke-report.txt"
assert_exists "full macOS probe wrote a report" "$MAC_REP"
assert_rc_nonzero "full probe run still fails closed on the fake package inventory" "$_rc"
assert_eq "full probe verdict is PASS" "PASS" "$(_rep_val macos_launch "$MAC_REP")"
assert_eq "full probe observed ad-hoc signature" "ad-hoc" "$(_rep_val macos_signature "$MAC_REP")"
assert_eq "full probe observed windowed execution" "ran" "$(_rep_val macos_windowed "$MAC_REP")"
assert_eq "full probe captured a screenshot" "captured" "$(_rep_val macos_screenshot "$MAC_REP")"
assert_eq "full probe executed the target binary" "true" "$(_rep_val macos_executable_executed "$MAC_REP")"
assert_eq "ad-hoc claim is evidence-bound" "true" "$(_rep_val ad_hoc_signature_observed "$MAC_REP")"
assert_exists "screenshot artifact was produced" "$MAC_OK/macos-launch-windowed.png"
assert_eq "inventory failure keeps packaging incomplete" "false" "$(_rep_val packaging_checks_complete "$MAC_REP")"

# (d) Windowed child exiting nonzero fails the probe.
MAC_WF="$WORK/out-mac-windowed-fail"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" FAKE_GODOT_EXPORT_MODE=app \
	FAKE_APP_SRC="$APP_SRC" FAKE_APP_HEADLESS_EXIT=0 FAKE_APP_WINDOWED_SLEEP=0 FAKE_APP_WINDOWED_EXIT=7 \
	PATH="$LAUNCH_SHIM:$PATH" sh "$RUNNER" --platform macOS --launch-probe full --out "$MAC_WF" 2>&1 )"; _rc=$?
MAC_WF_REP="$MAC_WF/export-smoke-report.txt"
assert_rc_nonzero "windowed failure fails the run" "$_rc"
assert_eq "windowed failure reported" "failed" "$(_rep_val macos_windowed "$MAC_WF_REP")"
assert_eq "windowed failure fails verdict" "FAIL" "$(_rep_val macos_launch "$MAC_WF_REP")"

# (e) Screenshot failure fails the full probe.
MAC_SF="$WORK/out-mac-shot-fail"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" FAKE_GODOT_EXPORT_MODE=app \
	FAKE_APP_SRC="$APP_SRC" FAKE_APP_HEADLESS_EXIT=0 FAKE_APP_WINDOWED_SLEEP=2 FAKE_APP_WINDOWED_EXIT=0 \
	FAKE_SCREENSHOT_FAIL=1 PATH="$LAUNCH_SHIM:$PATH" sh "$RUNNER" --platform macOS --launch-probe full --out "$MAC_SF" 2>&1 )"; _rc=$?
MAC_SF_REP="$MAC_SF/export-smoke-report.txt"
assert_rc_nonzero "screenshot failure fails the run" "$_rc"
assert_eq "screenshot failure reported" "missing" "$(_rep_val macos_screenshot "$MAC_SF_REP")"
assert_eq "screenshot failure fails verdict" "FAIL" "$(_rep_val macos_launch "$MAC_SF_REP")"

# (f) Signature-check failure fails the probe and suppresses the claim.
MAC_CF="$WORK/out-mac-codesign-fail"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" FAKE_GODOT_EXPORT_MODE=app \
	FAKE_APP_SRC="$APP_SRC" FAKE_APP_HEADLESS_EXIT=0 FAKE_APP_WINDOWED_SLEEP=2 FAKE_APP_WINDOWED_EXIT=0 \
	FAKE_CODESIGN_FAIL=1 PATH="$LAUNCH_SHIM:$PATH" sh "$RUNNER" --platform macOS --launch-probe full --out "$MAC_CF" 2>&1 )"; _rc=$?
MAC_CF_REP="$MAC_CF/export-smoke-report.txt"
assert_rc_nonzero "signature failure fails the run" "$_rc"
assert_eq "signature failure reported" "check-failed" "$(_rep_val macos_signature "$MAC_CF_REP")"
assert_eq "ad-hoc claim suppressed on signature failure" "false" "$(_rep_val ad_hoc_signature_observed "$MAC_CF_REP")"
assert_eq "signature failure fails verdict" "FAIL" "$(_rep_val macos_launch "$MAC_CF_REP")"

# (g) Headless-only probe stays honest about what it did not observe.
MAC_H="$WORK/out-mac-headless"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" FAKE_GODOT_EXPORT_MODE=app \
	FAKE_APP_SRC="$APP_SRC" FAKE_APP_HEADLESS_EXIT=0 PATH="$LAUNCH_SHIM:$PATH" \
	sh "$RUNNER" --platform macOS --launch-probe headless --out "$MAC_H" 2>&1 )"; _rc=$?
MAC_H_REP="$MAC_H/export-smoke-report.txt"
assert_eq "headless probe verdict is PASS" "PASS" "$(_rep_val macos_launch "$MAC_H_REP")"
assert_eq "headless probe records windowed skipped" "skipped" "$(_rep_val macos_windowed "$MAC_H_REP")"
assert_contains "headless probe records screenshot not run" "$(_rep_val macos_screenshot "$MAC_H_REP")" "not-attempted"
assert_absent "headless probe creates no screenshot" "$MAC_H/macos-launch-windowed.png"
assert_contains "headless note makes no window/arm64 claim" "$(_rep_val macos_launch_note "$MAC_H_REP")" "NOT_RUN"

# (h) A bare or renamed '[menu]' line is not the ready marker: the probe needs
# the exact whole line main_menu.gd prints, so the old loose match cannot pass.
for _bad_menu in '[menu]' '[menu] placeholder menu shown' "$ES_MENU_READY_MARKER (late)"; do
	MAC_BM="$WORK/out-mac-badmenu-$(printf '%s' "$_bad_menu" | cksum | cut -d' ' -f1)"
	_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" FAKE_GODOT_EXPORT_MODE=app \
		FAKE_APP_SRC="$APP_SRC" FAKE_APP_HEADLESS_EXIT=0 FAKE_APP_MENU_LINE="$_bad_menu" PATH="$LAUNCH_SHIM:$PATH" \
		sh "$RUNNER" --platform macOS --launch-probe headless --out "$MAC_BM" 2>&1 )"; _rc=$?
	assert_rc_nonzero "non-exact menu line '$_bad_menu' fails the run" "$_rc"
	assert_eq "non-exact menu line '$_bad_menu' fails the launch verdict" "FAIL" "$(_rep_val macos_launch "$MAC_BM/export-smoke-report.txt")"
	assert_contains "non-exact menu line '$_bad_menu' names the marker" "$(cat "$MAC_BM/macos-launch.log" 2>/dev/null)" "exact menu ready marker '$ES_MENU_READY_MARKER'"
done

# --- 23. launch verdict requires exit status AND a PASS marker -------------
# A private copy of the runner with a replaceable launcher proves the two
# failure modes cannot be reported as success.
RC="$WORK/runner-copy"
mkdir -p "$RC/lib"
cp "$RUNNER" "$RC/run_export_smoke.sh"
cp "$TESTS_DIR/../lib/common.sh" "$RC/lib/common.sh"
cp "$TESTS_DIR/../lib/pack_inventory.py" "$RC/lib/pack_inventory.py"
# The runner also sources tools/ci/lib/common.sh for the engine export lock.
mkdir -p "$WORK/ci/lib"
cp "$TESTS_DIR/../../ci/lib/common.sh" "$WORK/ci/lib/common.sh"
cat >"$RC/launch_macos_app.sh" <<'RC_LAUNCH_EOF'
#!/bin/sh
if [ "${FAKE_LAUNCH_PRINT_PASS:-0}" = "1" ]; then
	printf 'LAUNCH_PROBE=full\nHEADLESS_EXIT=0\nWINDOWED=ran\nSCREENSHOT=captured\nSIGNATURE=ad-hoc\nEXECUTABLE_EXECUTED=true\nVERDICT=PASS\n'
fi
exit "${FAKE_LAUNCH_EXIT:-0}"
RC_LAUNCH_EOF
chmod +x "$RC/launch_macos_app.sh"

# PASS marker printed, launcher exits nonzero -> must fail closed.
LP_EXIT_OUT="$WORK/out-launch-pass-exit7"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" FAKE_GODOT_EXPORT_MODE=app \
	FAKE_APP_SRC="$APP_SRC" FAKE_LAUNCH_PRINT_PASS=1 FAKE_LAUNCH_EXIT=7 \
	sh "$RC/run_export_smoke.sh" --platform macOS --launch-probe full --out "$LP_EXIT_OUT" 2>&1 )"; _rc=$?
LP_EXIT_REP="$LP_EXIT_OUT/export-smoke-report.txt"
assert_rc_nonzero "PASS marker with nonzero launcher exit fails the run" "$_rc"
assert_eq "PASS marker with nonzero exit is not accepted" "FAIL" "$(_rep_val macos_launch "$LP_EXIT_REP")"
assert_contains "explicit refusal of the marker alone" "$_out" "refusing the marker alone"

# Exit 0 without a PASS marker -> must fail closed.
LP_NOMARK_OUT="$WORK/out-launch-exit0-nopass"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" FAKE_GODOT_EXPORT_MODE=app \
	FAKE_APP_SRC="$APP_SRC" FAKE_LAUNCH_PRINT_PASS=0 FAKE_LAUNCH_EXIT=0 \
	sh "$RC/run_export_smoke.sh" --platform macOS --launch-probe full --out "$LP_NOMARK_OUT" 2>&1 )"; _rc=$?
LP_NOMARK_REP="$LP_NOMARK_OUT/export-smoke-report.txt"
assert_rc_nonzero "missing PASS marker with exit 0 fails the run" "$_rc"
assert_eq "missing PASS marker is not accepted" "FAIL" "$(_rep_val macos_launch "$LP_NOMARK_REP")"

# Both present -> PASS recorded.
LP_OK_OUT="$WORK/out-launch-ok"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" FAKE_GODOT_EXPORT_MODE=app \
	FAKE_APP_SRC="$APP_SRC" FAKE_LAUNCH_PRINT_PASS=1 FAKE_LAUNCH_EXIT=0 \
	sh "$RC/run_export_smoke.sh" --platform macOS --launch-probe full --out "$LP_OK_OUT" 2>&1 )"; _rc=$?
LP_OK_REP="$LP_OK_OUT/export-smoke-report.txt"
assert_rc_nonzero "launch PASS still leaves the fake-package inventory failure" "$_rc"
assert_eq "exit 0 plus observed PASS is accepted" "PASS" "$(_rep_val macos_launch "$LP_OK_REP")"

# --- 24. candidate digest binds post-diagnostic frozen inputs --------------
EV_DIR="$WORK/out-evidence"
mkdir -p "$EV_DIR/snap"
printf 'frozen settings\n' >"$EV_DIR/snap/project.godot"
_GOOD_A="$(printf 'a%.0s' $(seq 1 64) 2>/dev/null || printf 'a%.0s' 1 2 3 4 5 6 7 8)"
# seq may be unavailable; rebuild deterministically without it
_GOOD_A=""; _i=0; while [ "$_i" -lt 64 ]; do _GOOD_A="${_GOOD_A}a"; _i=$((_i + 1)); done
_GOOD_P=""; _i=0; while [ "$_i" -lt 64 ]; do _GOOD_P="${_GOOD_P}b"; _i=$((_i + 1)); done
unset _i
_ev="$(es_candidate_evidence "$_GOOD_A" "$_GOOD_P" "$EV_DIR/snap" 2>"$EV_DIR/err")"; _rc=$?
assert_rc_zero "valid evidence inputs accepted" "$_rc"
assert_contains "evidence records archive digest" "$_ev" "archive_sha256=$_GOOD_A"
assert_contains "evidence records presets digest" "$_ev" "presets_sha256=$_GOOD_P"
assert_eq "evidence records frozen project-setting digest" "$(es_sha256 "$EV_DIR/snap/project.godot")" 	"$(printf '%s\n' "$_ev" | sed -n 's/^project_godot_sha256=//p')"

_out="$(es_candidate_evidence "$_GOOD_A" "$_GOOD_P" "$WORK/no-such-snapshot" 2>&1)"; _rc=$?
assert_rc_nonzero "missing snapshot project.godot refused" "$_rc"
assert_contains "missing settings reason reported" "$_out" "no project.godot"
_EV_SNAP="$EV_DIR/snap-symlink"
mkdir -p "$_EV_SNAP"
printf 'target-settings\n' >"$EV_DIR/target.txt"
ln -s "$EV_DIR/target.txt" "$_EV_SNAP/project.godot"
_out="$(es_candidate_evidence "$_GOOD_A" "$_GOOD_P" "$_EV_SNAP" 2>&1)"; _rc=$?
assert_rc_nonzero "symlinked project.godot refused" "$_rc"
assert_contains "symlink settings reason reported" "$_out" "symlink"
assert_file_eq "symlink target untouched" "target-settings" "$EV_DIR/target.txt"
EV_RO="$EV_DIR/snap-unreadable"
mkdir -p "$EV_RO"
printf 'secret settings\n' >"$EV_RO/project.godot"
chmod 000 "$EV_RO/project.godot"
if [ "$(id -u 2>/dev/null || printf '0')" -eq 0 ]; then
	printf 'note unreadable-settings control skipped (running as root)\n'
else
	_out="$(es_candidate_evidence "$_GOOD_A" "$_GOOD_P" "$EV_RO" 2>&1)"; _rc=$?
	assert_rc_nonzero "unreadable project.godot refused" "$_rc"
	assert_contains "unreadable settings reason reported" "$_out" "unreadable"
fi
chmod 600 "$EV_RO/project.godot"
_Z64=""; _i=0; while [ "$_i" -lt 64 ]; do _Z64="${_Z64}z"; _i=$((_i + 1)); done; unset _i
_out="$(es_candidate_evidence "$_Z64" "$_GOOD_P" "$EV_DIR/snap" 2>&1)"; _rc=$?
assert_rc_nonzero "non-hex archive digest refused" "$_rc"
assert_contains "invalid archive digest reason" "$_out" "invalid archive SHA-256"
_out="$(es_candidate_evidence "$_GOOD_A" "" "$EV_DIR/snap" 2>&1)"; _rc=$?
assert_rc_nonzero "missing presets digest refused" "$_rc"
assert_contains "invalid presets digest reason" "$_out" "invalid presets SHA-256"

# Runner path: same commit and presets, normal vs diagnostic. The fake engine
# fails the export (rc 1), but the report and evidence are produced first.
DG_REPO="$WORK/diag-repo"
make_tiny_repo "$DG_REPO" yes || { printf 'fixture repo failed\n' >&2; exit 2; }
printf '\n[rendering]\ntextures/vram_compression/import_etc2_astc=false\n' >>"$DG_REPO/project.godot"
(
	cd "$DG_REPO" &&
	git add -A &&
	git -c commit.gpgsign=false commit -qm rendering
) || { printf 'fixture commit failed\n' >&2; exit 2; }
DG_LIVE_BEFORE="$(es_sha256 "$DG_REPO/project.godot")"
DG_SHA="$(es_resolve_head "$DG_REPO")"

DG_N_OUT="$WORK/out-diag-normal"
_out="$( PROJECT_DIR="$DG_REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" sh "$RUNNER" --platform Linux --out "$DG_N_OUT" 2>&1 )"; _rc=$?
DG_N_REP="$DG_N_OUT/export-smoke-report.txt"
assert_eq "normal diagnostic-mode run reaches report stage (rc 1 fake export)" "1" "$_rc"
DG_N_CAND="$(_rep_val candidate_digest "$DG_N_REP")"
DG_N_PG="$(_rep_val project_godot_sha256 "$DG_N_REP")"
DG_N_ARCH="$(_rep_val archive_sha256 "$DG_N_REP")"
DG_N_PRE="$(_rep_val presets_sha256 "$DG_N_REP")"
assert_eq "normal report setting digest matches its frozen snapshot" 	"$(es_sha256 "$DG_N_OUT/candidate-snapshot/project.godot")" "$DG_N_PG"
printf 'archive_sha256=%s\npresets_sha256=%s\nproject_godot_sha256=%s\n' "$DG_N_ARCH" "$DG_N_PRE" "$DG_N_PG" >"$WORK/dg-exp-cand.txt"
assert_eq "normal candidate digest equals hash of labelled evidence" "$(es_sha256 "$WORK/dg-exp-cand.txt")" "$DG_N_CAND"
assert_file_eq "digest input retains labelled evidence" "$(cat "$WORK/dg-exp-cand.txt")" "$DG_N_OUT/.candidate-digest-input"

DG_D_OUT="$WORK/out-diag-patched"
_out="$( PROJECT_DIR="$DG_REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" sh "$RUNNER" --platform Linux --diagnostic-enable-etc2-astc --out "$DG_D_OUT" 2>&1 )"; _rc=$?
DG_D_REP="$DG_D_OUT/export-smoke-report.txt"
assert_eq "diagnostic run reaches report stage (rc 1 fake export)" "1" "$_rc"
DG_D_CAND="$(_rep_val candidate_digest "$DG_D_REP")"
DG_D_PG="$(_rep_val project_godot_sha256 "$DG_D_REP")"
assert_eq "diagnostic report setting digest matches patched snapshot" 	"$(es_sha256 "$DG_D_OUT/candidate-snapshot/project.godot")" "$DG_D_PG"
if [ "$DG_N_CAND" != "$DG_D_CAND" ]; then ok "normal and diagnostic candidate digests differ"; else bad "diagnostic digest did not change"; fi
if [ "$DG_N_PG" != "$DG_D_PG" ]; then ok "normal and diagnostic project-setting digests differ"; else bad "project-setting digest did not change"; fi
assert_contains "patched snapshot enables import_etc2_astc" "$(cat "$DG_D_OUT/candidate-snapshot/project.godot")" "import_etc2_astc=true"
DG_LIVE_AFTER="$(es_sha256 "$DG_REPO/project.godot")"
assert_eq "live checkout project.godot unchanged by diagnostic flag" "$DG_LIVE_BEFORE" "$DG_LIVE_AFTER"

DG_R_OUT="$WORK/out-diag-repeat"
_out="$( PROJECT_DIR="$DG_REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" sh "$RUNNER" --platform Linux --out "$DG_R_OUT" 2>&1 )"; _rc=$?
assert_eq "repeated normal run candidate digest is identical" "$DG_N_CAND" "$(_rep_val candidate_digest "$DG_R_OUT/export-smoke-report.txt")"

# --- 25. --purpose smoke|release --------------------------------------------
# The fake engine exports a .zip without a .pck, so the package inventory fails
# in both purposes; these cases pin the purpose plumbing, the stamp and the
# report labels. lib/pack_inventory.py's own suite covers the verdicts.
# (a) An invalid purpose is refused before any output.
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" "$TEST_SH" "$RUNNER" --platform Linux --purpose ship --out "$WORK/out-badpurpose" 2>&1 )"; _rc=$?
assert_eq "unknown purpose is a usage error" "2" "$_rc"
assert_contains "unknown purpose diagnostic" "$_out" "--purpose needs release|smoke, got 'ship'"
assert_absent "unknown purpose reserves no output dir" "$WORK/out-badpurpose"

# (b) Smoke purpose: stamp in the distribution root, report labels, launch PASS.
PS_OUT="$WORK/out-purpose-smoke"
_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" FAKE_GODOT_EXPORT_MODE=app \
	FAKE_APP_SRC="$APP_SRC" FAKE_APP_HEADLESS_EXIT=0 PATH="$LAUNCH_SHIM:$PATH" \
	"$TEST_SH" "$RUNNER" --platform macOS --purpose smoke --launch-probe headless --out "$PS_OUT" 2>&1 )"; _rc=$?
PS_REP="$PS_OUT/export-smoke-report.txt"
PS_SHA="$(es_resolve_head "$REPO")"
assert_eq "smoke purpose: fake package inventory still fails the run" "1" "$_rc"
assert_eq "smoke purpose recorded in the report" "smoke" "$(_rep_val purpose "$PS_REP")"
assert_contains "smoke report stamped NOT_FOR_DISTRIBUTION" "$(_rep_val distribution "$PS_REP")" "NOT_FOR_DISTRIBUTION"
assert_contains "smoke honest status says not for distribution" "$(_rep_val not_for_distribution "$PS_REP")" "true"
assert_exists "smoke package root carries the stamp" "$PS_OUT/package-macOS/NOT_FOR_DISTRIBUTION.txt"
assert_contains "stamp says NOT FOR DISTRIBUTION" "$(cat "$PS_OUT/package-macOS/NOT_FOR_DISTRIBUTION.txt" 2>/dev/null)" "NOT FOR DISTRIBUTION"
assert_contains "stamp binds the source commit" "$(cat "$PS_OUT/package-macOS/NOT_FOR_DISTRIBUTION.txt" 2>/dev/null)" "source_commit=$PS_SHA"
assert_eq "smoke purpose macOS launch still PASSes on the real marker" "PASS" "$(_rep_val macos_launch "$PS_REP")"
assert_contains "smoke purpose is forwarded to the inventory" "$(cat "$PS_OUT/package-inventory-macOS.log" 2>/dev/null)$(cat "$PS_OUT/package-inventory-macOS.txt" 2>/dev/null)" "purpose=smoke"
if grep -q '^release_excluded_candidates_policy=' "$PS_REP"; then bad "smoke report claims the release candidate policy"; else ok "smoke report makes no release-policy claim"; fi

# (c) Release purpose, explicit and default: fail-closed label, no stamp.
for _rel_mode in explicit default; do
	PR_OUT="$WORK/out-purpose-release-$_rel_mode"
	if [ "$_rel_mode" = explicit ]; then set -- --purpose release; else set --; fi
	_out="$( PROJECT_DIR="$REPO" GODOT_BIN="$FAKEGODOT_DIR/godot" FAKE_GODOT_EXPORT_MODE=app \
		FAKE_APP_SRC="$APP_SRC" FAKE_APP_HEADLESS_EXIT=0 PATH="$LAUNCH_SHIM:$PATH" \
		"$TEST_SH" "$RUNNER" --platform macOS "$@" --launch-probe headless --out "$PR_OUT" 2>&1 )"; _rc=$?
	PR_REP="$PR_OUT/export-smoke-report.txt"
	assert_eq "release purpose ($_rel_mode) fails closed on the fake package" "1" "$_rc"
	assert_eq "release purpose ($_rel_mode) recorded" "release" "$(_rep_val purpose "$PR_REP")"
	assert_contains "release purpose ($_rel_mode) labels the candidate gate" "$(_rep_val release_excluded_candidates_policy "$PR_REP")" "fail-closed"
	assert_absent "release purpose ($_rel_mode) writes no stamp" "$PR_OUT/package-macOS/NOT_FOR_DISTRIBUTION.txt"
	if grep -q '^distribution=NOT_FOR_DISTRIBUTION' "$PR_REP"; then bad "release report ($_rel_mode) stamped NOT_FOR_DISTRIBUTION"; else ok "release report ($_rel_mode) carries no smoke stamp"; fi
	assert_contains "release purpose ($_rel_mode) forwarded to the inventory" "$(cat "$PR_OUT/package-inventory-macOS.txt" 2>/dev/null)" "purpose=release"
done
set --

printf '[export-smoke-tests] summary pass=%s fail=%s\n' "$PASS" "$FAIL"
if [ "$FAIL" -gt 0 ]; then
	printf '%s\n' "$FAILURE_LIST"
	exit 1
fi
exit 0
