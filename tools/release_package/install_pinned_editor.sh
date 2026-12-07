#!/bin/sh
# Download, verify and extract the pinned macOS Godot editor for release builds.
#
# Usage: install_pinned_editor.sh <dest-dir>
#
# <dest-dir> must not exist. The editor archive named by editor_url in
# tools/toolchain/pin/engine.txt is downloaded into it and compared with the
# pinned publisher SHA-512 (editor_archive_sha512) BEFORE anything is
# extracted. The editor binary inside is compared with editor_sha256 in
# tools/toolchain/pin/checksums.txt BEFORE it is executed, and its --version
# output must equal the pinned version_string. The last line printed on stdout
# is the verified binary path. Any mismatch exits nonzero and leaves nothing
# runnable behind. macOS only: the release packages are built on macOS because
# the macOS package must be codesigned and launched there.
#
# Original project code under the Unlicense.

set -eu

die() {
	printf 'install_pinned_editor: %s\n' "$1" >&2
	exit 1
}

[ "$#" -eq 1 ] || die "usage: install_pinned_editor.sh <dest-dir>"
[ "$(uname -s)" = Darwin ] || die "the pinned editor archive is the macOS build; run this on macOS"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PIN="$ROOT/tools/toolchain/pin/engine.txt"
SUMS="$ROOT/tools/toolchain/pin/checksums.txt"

field() {
	sed -n "s/^$1=//p" "$2" | tail -n 1
}

url="$(field editor_url "$PIN")"
archive_sha512="$(field editor_archive_sha512 "$PIN")"
binary_sha256="$(field editor_sha256 "$SUMS")"
version_string="$(field version_string "$PIN")"
[ -n "$url" ] || die "no editor_url in $PIN"
[ -n "$archive_sha512" ] || die "no editor_archive_sha512 in $PIN; refusing an unverifiable download"
[ -n "$binary_sha256" ] || die "no editor_sha256 in $SUMS; refusing to run an unverified binary"
[ -n "$version_string" ] || die "no version_string in $PIN"

dest="$1"
[ ! -e "$dest" ] && [ ! -L "$dest" ] || die "$dest already exists"
mkdir -p "$dest"
archive="$dest/editor.zip"

curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 30 --max-time 1800 -o "$archive" "$url"
actual="$(shasum -a 512 "$archive" | cut -d ' ' -f 1)"
if [ "$actual" != "$archive_sha512" ]; then
	rm -f "$archive"
	die "editor archive SHA-512 $actual does not match the pinned $archive_sha512"
fi
printf 'editor archive SHA-512 matches the pin: %s\n' "$actual" >&2

mkdir "$dest/editor"
ditto -x -k "$archive" "$dest/editor"
binary="$dest/editor/Godot.app/Contents/MacOS/Godot"
[ -f "$binary" ] || die "the verified archive has no Godot.app/Contents/MacOS/Godot"
actual="$(shasum -a 256 "$binary" | cut -d ' ' -f 1)"
if [ "$actual" != "$binary_sha256" ]; then
	rm -rf "$dest/editor"
	die "editor binary SHA-256 $actual does not match the pinned $binary_sha256"
fi
printf 'editor binary SHA-256 matches the pin: %s\n' "$actual" >&2

reported="$("$binary" --headless --version 2>/dev/null | tail -n 1)"
[ "$reported" = "$version_string" ] || die "editor reports '$reported', pinned '$version_string'"
printf 'editor version matches the pin: %s\n' "$reported" >&2
printf '%s\n' "$binary"
