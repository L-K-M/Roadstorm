#!/usr/bin/env bash
# Roadstorm Racer! - focused real-Jolt yaw wall-contact frame regression runner.
#
# Portable executable; stages a private isolated copy (never mutates source),
# pinned Godot 4.7.2, guarded timeouts, retained summary, real return code,
# engine-error scan, cleanup checks. No HOME/CODEX_HOME overrides. No /tmp;
# private TMPDIR under private staging. Avoids copying .git, work, secrets and
# untracked music. Refuses unsafe paths before any mutation.
#
# --out is an OUTPUT PARENT: a unique `run.XXXXXX` directory is created inside
# it; outputs are written ONLY inside that new directory; pre-existing files
# and concurrent runs are preserved; actual run dir is reported.
#
# Usage:
#   run_yaw_wall_contact_frame_lab.sh [--project DIR] [--godot BIN]
#       [--out DIR] [--timeout SECONDS] [--private-parent DIR]
#       [--keep-private] [-h|--help]
#
# Exit: 0 pass; 1 engine/lab/check failure; 2 unsafe input or unusable engine.

set -euo pipefail

PINNED="4.7.2.stable.official.ed1daf0bf"
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_SOURCE:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-${GODOT_BIN:-}}
OUT_PARENT=${YAW_WALL_OUT:-}
PRIVATE_PARENT=${YAW_WALL_PRIVATE_PARENT:-}
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-300}
KEEP_PRIVATE=0
SCRIPT="res://tools/impact_feed_lab/yaw_wall_contact_frame_lab_entry.gd"
ERROR_RE='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|Parse Error|Failed to load script'

usage() {
	cat <<'EOF'
run_yaw_wall_contact_frame_lab.sh [--project DIR] [--godot BIN] [--out DIR]
    [--timeout SECONDS] [--private-parent DIR] [--keep-private] [-h|--help]
--out is an output PARENT; a unique run.XXXXXX dir is created inside it;
outputs only inside that new dir; existing files/concurrent runs preserved.
Private staging; pinned Godot; guarded timeouts; retained summary; real return
code; engine-error scan; cleanup checks. No HOME override. No /tmp; private
TMPDIR under staging. Refuses unsafe paths before mutation.
EOF
}

die_usage() { echo "run_yaw_wall_contact_frame_lab: $1" >&2; usage >&2; exit 2; }

while [ $# -gt 0 ]; do
	case "$1" in
		--project) [ $# -ge 2 ] || die_usage "--project needs a value"; PROJECT=$2; shift 2 ;;
		--project=*) PROJECT=${1#*=}; shift ;;
		--godot) [ $# -ge 2 ] || die_usage "--godot needs a value"; GODOT_BIN=$2; shift 2 ;;
		--godot=*) GODOT_BIN=${1#*=}; shift ;;
		--out) [ $# -ge 2 ] || die_usage "--out needs a value"; OUT_PARENT=$2; shift 2 ;;
		--out=*) OUT_PARENT=${1#*=}; shift ;;
		--timeout) [ $# -ge 2 ] || die_usage "--timeout needs a value"; TIMEOUT_S=$2; shift 2 ;;
		--timeout=*) TIMEOUT_S=${1#*=}; shift ;;
		--private-parent) [ $# -ge 2 ] || die_usage "--private-parent needs a value"; PRIVATE_PARENT=$2; shift 2 ;;
		--private-parent=*) PRIVATE_PARENT=${1#*=}; shift ;;
		--keep-private) KEEP_PRIVATE=1; shift ;;
		-h|--help) usage; exit 0 ;;
		*) die_usage "unknown option: $1" ;;
	esac
done

case "$TIMEOUT_S" in ''|*[!0-9]*) die_usage "--timeout must be a positive integer" ;; esac
[ "$TIMEOUT_S" -gt 0 ] || die_usage "--timeout must be a positive integer"

# ---- tools (no mutation yet) ----
command -v timeout >/dev/null 2>&1 || { echo "missing required executable: timeout" >&2; exit 2; }
command -v tar >/dev/null 2>&1 || { echo "missing required executable: tar" >&2; exit 2; }
command -v mktemp >/dev/null 2>&1 || { echo "missing required executable: mktemp" >&2; exit 2; }

realpath_p() { CDPATH= cd -- "$1" 2>/dev/null && pwd -P; }

# canon_path <path> : canonicalize WITHOUT creating anything.
# Make absolute; find longest existing (possibly symlink) ancestor; resolve it
# with cd/pwd -P or readlink; re-append unresolved components. Rejects nothing;
# caller runs refuse_unsafe on the result BEFORE any mkdir.
canon_path() {
	p=$1
	case "$p" in
		/*) ;;
		*) p="$(pwd -P)/$p" ;;
	esac
	remainder=
	cur=$p
	while [ ! -e "$cur" ] && [ ! -L "$cur" ]; do
		base=${cur##*/}
		[ -n "$base" ] || break
		if [ -n "$remainder" ]; then remainder="$base/$remainder"; else remainder=$base; fi
		parent=${cur%/*}
		[ -n "$parent" ] || parent=/
		[ "$parent" != "$cur" ] || break
		cur=$parent
	done
	if [ -d "$cur" ]; then
		canon_base=$(CDPATH= cd -- "$cur" 2>/dev/null && pwd -P) || canon_base=$cur
	elif [ -L "$cur" ]; then
		target=$(readlink "$cur" 2>/dev/null || printf '%s' "$cur")
		case "$target" in
			/*) canon_base=$target ;;
			*) canon_base=$(dirname -- "$cur")/$target ;;
		esac
	elif [ -e "$cur" ]; then
		canon_base=$(CDPATH= cd -- "$(dirname -- "$cur")" 2>/dev/null && pwd -P)/${cur##*/}
	else
		canon_base=$cur
	fi
	canon_base=${canon_base%/}
	if [ -n "$remainder" ]; then
		printf '%s/%s\n' "$canon_base" "$remainder"
	else
		printf '%s\n' "$canon_base"
	fi
}

# refuse_unsafe <label> <value> : absolute, not /, not /tmp, no '..', no newline.
# Apply to CANONICALIZED path (symlink ancestors resolved) BEFORE any mutation.
refuse_unsafe() {
	label=$1; value=$2
	[ -n "$value" ] || die_usage "$label empty"
	case "$value" in
		/*) ;;
		*) die_usage "$label must be absolute: $value" ;;
	esac
	[ "$value" != "/" ] || die_usage "refusing $label /"
	case "$value" in
		/tmp|/tmp/*|/private/tmp|/private/tmp/*|/var/tmp|/var/tmp/*) die_usage "refusing /tmp for $label: $value" ;;
	esac
	case "$value" in
		*/..|*/../*|*/.|*/./*) die_usage "refusing '..' in $label: $value" ;;
	esac
	case "$value" in
		*$'\n'*) die_usage "refusing newline in $label" ;;
	esac
}

# ---- resolve + validate PROJECT before any mutation ----
[ -n "$PROJECT" ] || die_usage "empty project"
[ -d "$PROJECT" ] || die_usage "not a directory: $PROJECT"
PROJECT=$(realpath_p "$PROJECT") || die_usage "cannot resolve project: $PROJECT"
[ "$PROJECT" != "/" ] || die_usage "refusing project root /"
[ -f "$PROJECT/project.godot" ] || die_usage "not a project root (no project.godot): $PROJECT"
for required in src scenes tools/impact_feed_lab; do
	[ -e "$PROJECT/$required" ] || die_usage "missing required path: $PROJECT/$required"
done
[ -f "$PROJECT/tools/impact_feed_lab/yaw_wall_contact_frame_lab_entry.gd" ] || die_usage "missing focused lab entry point"
[ -f "$PROJECT/tools/impact_feed_lab/yaw_wall_contact_frame_lab.gd" ] || die_usage "missing focused lab"

# ---- validate + pinned engine (no mutation) ----
[ -n "$GODOT_BIN" ] || die_usage "no Godot binary; set --godot or GODOT_BIN"
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "run_yaw_wall_contact_frame_lab: Godot binary not found: $GODOT_BIN" >&2
	exit 2
fi
GODOT_RESOLVED=$(command -v "$GODOT_BIN" 2>/dev/null || printf '%s' "$GODOT_BIN")
ACTUAL=$(timeout "$TIMEOUT_S" "$GODOT_RESOLVED" --version 2>/dev/null | tail -n 1) || {
	echo "run_yaw_wall_contact_frame_lab: engine --version failed or timed out" >&2; exit 2; }
if [ "$ACTUAL" != "$PINNED" ]; then
	echo "run_yaw_wall_contact_frame_lab: engine is not the pinned $PINNED (got: $ACTUAL)" >&2
	exit 2
fi

# ---- canonicalize + validate BEFORE any mutation ----
# raw-form guards first (no '..'/newline/tmp/absolute), then symlink-ancestor
# canonicalization WITHOUT creating, re-check canonical target, then mkdir.
validate_outside() {
	label=$1; raw=$2
	case "$raw" in
		/*) ;;
		*) die_usage "$label must be absolute: $raw" ;;
	esac
	case "$raw" in
		*/..|*/../*|*/.|*/./*) die_usage "refusing '..' in $label: $raw" ;;
	esac
	case "$raw" in *$'\n'*) die_usage "refusing newline in $label" ;; esac
	canon=$(canon_path "$raw")
	refuse_unsafe "$label" "$canon"
	case "$canon" in
		"$PROJECT"|"$PROJECT/"*) die_usage "$label must be outside project (canonical): $canon" ;;
	esac
	printf '%s\n' "$canon"
}

# ---- validate OUT_PARENT before creating it ----
if [ -z "$OUT_PARENT" ]; then
	OUT_PARENT=$(dirname -- "$PROJECT")/resume-wall-yaw-out
fi
OUT_PARENT=$(validate_outside "out parent" "$OUT_PARENT")

# ---- validate PRIVATE_PARENT before creating it ----
if [ -z "$PRIVATE_PARENT" ]; then
	PRIVATE_PARENT=$(dirname -- "$PROJECT")/resume-wall-yaw-private
fi
PRIVATE_PARENT=$(validate_outside "private parent" "$PRIVATE_PARENT")

# ---- create dirs only after canonical validation ----
mkdir -p "$OUT_PARENT"
OUT_PARENT=$(realpath_p "$OUT_PARENT") || die_usage "cannot resolve out parent"
refuse_unsafe "out parent" "$OUT_PARENT"
case "$OUT_PARENT" in "$PROJECT"|"$PROJECT/"*) die_usage "out parent must be outside project" ;; esac

mkdir -p "$PRIVATE_PARENT"
PRIVATE_PARENT=$(realpath_p "$PRIVATE_PARENT") || die_usage "cannot resolve private parent"
refuse_unsafe "private parent" "$PRIVATE_PARENT"
case "$PRIVATE_PARENT" in "$PROJECT"|"$PROJECT/"*) die_usage "private parent must be outside project" ;; esac

# ---- unique per-run output dir inside OUT_PARENT ----
RUN_DIR=$(mktemp -d "$OUT_PARENT/run.XXXXXX") || { echo "cannot create run dir" >&2; exit 2; }
# ---- private staging (unique; never mutates source) ----
STAGE=$(mktemp -d "$PRIVATE_PARENT/roadstorm-yaw-wall-stage.XXXXXX") || { echo "cannot create staging dir" >&2; exit 2; }
mkdir -p "$STAGE"/tmp "$STAGE"/data "$STAGE"/config "$STAGE"/cache "$STAGE"/source

_CLEANUP_DONE=0
cleanup() {
	if [ "$_CLEANUP_DONE" -eq 1 ]; then return 0; fi
	_CLEANUP_DONE=1
	if [ "$KEEP_PRIVATE" -eq 0 ]; then
		rm -rf -- "$STAGE" 2>/dev/null || true
	fi
	if [ "$KEEP_PRIVATE" -eq 0 ] && [ -e "$STAGE" ]; then
		echo "run_yaw_wall_contact_frame_lab: cleanup check failed: staging still exists: $STAGE" >&2
		return 1
	fi
	return 0
}
trap 'cleanup' EXIT
trap 'exit 143' HUP INT TERM

# private tmp/cache; NOTE: HOME intentionally NOT overridden; CODEX_HOME untouched.
export TMPDIR="$STAGE/tmp"
export XDG_DATA_HOME="$STAGE/data"
export XDG_CONFIG_HOME="$STAGE/config"
export XDG_CACHE_HOME="$STAGE/cache"

# ---- stage private copy; never copy .git/work/secrets/untracked music ----
timeout "$TIMEOUT_S" tar \
	--exclude='./.git' --exclude='.git' \
	--exclude='./work' --exclude='./work/*' --exclude='work' \
	--exclude='.godot' --exclude='__pycache__' --exclude='*.py[cod]' \
	--exclude='.DS_Store' --exclude='.idea' --exclude='.vscode' \
	--exclude='.env' --exclude='.env.*' \
	--exclude='*.pem' --exclude='*.key' --exclude='*.p12' --exclude='*.pfx' \
	--exclude='id_rsa' --exclude='id_rsa.*' --exclude='id_ed25519' --exclude='id_ed25519.*' \
	--exclude='*.secret' --exclude='secrets' --exclude='*.secrets' \
	--exclude='*.ogg' --exclude='*.wav' --exclude='*.mp3' --exclude='*.flac' \
	--exclude='*.m4a' --exclude='*.aac' --exclude='*.opus' --exclude='*.mid' --exclude='*.midi' \
	-C "$PROJECT" -cf - . | tar -C "$STAGE/source" -xf -

scan_engine_errors() {
	log=$1
	if [ -f "$log" ] && grep -nE "$ERROR_RE" "$log" >/dev/null 2>&1; then
		echo "run_yaw_wall_contact_frame_lab: engine errors in $log" >&2
		grep -nE "$ERROR_RE" "$log" >&2 || true
		return 1
	fi
	return 0
}

RC=0
STATUS_LOG="$RUN_DIR/status.txt"
SUMMARY_LOG="$RUN_DIR/summary.txt"
IMPORT_LOG="$RUN_DIR/import.log"
LAB_LOG="$RUN_DIR/lab.log"
: > "$STATUS_LOG"
: > "$SUMMARY_LOG"

echo "[yaw-wall] run dir: $RUN_DIR"
echo "[yaw-wall] staging private copy: $STAGE"
echo "[yaw-wall] engine $ACTUAL"
echo "[yaw-wall] project $PROJECT"

set +e
timeout -k 5 "$TIMEOUT_S" "$GODOT_RESOLVED" --headless --path "$STAGE/source" --import >"$IMPORT_LOG" 2>&1
IMPORT_RC=$?
set -e
if [ "$IMPORT_RC" -ne 0 ]; then
	echo "run_yaw_wall_contact_frame_lab: headless import failed rc=$IMPORT_RC" >&2
	RC=1
elif ! scan_engine_errors "$IMPORT_LOG"; then
	RC=1
fi

if [ "$RC" -eq 0 ]; then
	set +e
	timeout -k 5 "$TIMEOUT_S" "$GODOT_RESOLVED" --headless --fixed-fps 60 \
		--path "$STAGE/source" --script "$SCRIPT" >"$LAB_LOG" 2>&1
	LAB_RC=$?
	set -e
	echo "LAB_RC=$LAB_RC" >> "$STATUS_LOG"
	if [ "$LAB_RC" -ne 0 ]; then
		echo "run_yaw_wall_contact_frame_lab: lab failed rc=$LAB_RC" >&2
		RC=$LAB_RC
	elif ! scan_engine_errors "$LAB_LOG"; then
		RC=1
	fi
	if ! grep -q '^CHECKS_TOTAL=.*CHECKS_FAILED=0$' "$LAB_LOG"; then
		echo "run_yaw_wall_contact_frame_lab: no CHECKS_FAILED=0 summary" >&2
		RC=1
	fi
	if ! grep -q 'YAW_WALL_LAB_SUMMARY .*"pass":true' "$LAB_LOG"; then
		echo "run_yaw_wall_contact_frame_lab: no YAW_WALL_LAB_SUMMARY pass=true" >&2
		RC=1
	fi
	grep -E '^(YAW_WALL_LAB_CASE|YAW_WALL_LAB_SUMMARY|CHECKS_TOTAL)' "$LAB_LOG" >> "$SUMMARY_LOG" 2>/dev/null || true
fi

echo "FINAL_RC=$RC" >> "$STATUS_LOG"
echo "PINNED=$PINNED" >> "$STATUS_LOG"
echo "ACTUAL=$ACTUAL" >> "$STATUS_LOG"
echo "RUN_DIR=$RUN_DIR" >> "$STATUS_LOG"
echo "PRIVATE_STAGE=$STAGE" >> "$STATUS_LOG"
cp "$SUMMARY_LOG" "$RUN_DIR/retained-summary.txt" 2>/dev/null || true

cat "$STATUS_LOG" >&2 || true
if [ -s "$SUMMARY_LOG" ]; then cat "$SUMMARY_LOG" || true; fi

if [ "$KEEP_PRIVATE" -eq 0 ]; then
	rm -rf -- "$STAGE" 2>/dev/null || true
	if [ -e "$STAGE" ]; then
		echo "run_yaw_wall_contact_frame_lab: cleanup check failed" >&2
		RC=1
	fi
	_CLEANUP_DONE=1
fi

echo "RETAINED_SUMMARY=$RUN_DIR/retained-summary.txt"
echo "ACTUAL_RUN_DIR=$RUN_DIR"
exit "$RC"
