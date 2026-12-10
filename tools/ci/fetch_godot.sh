#!/usr/bin/env bash
# Downloads a pinned official Godot artifact and verifies it against the
# publisher's digest in tools/ci/pin/engine.txt BEFORE extracting it, and the
# editor binary before running it. Linux x86-64 runners.
#
#   tools/ci/fetch_godot.sh editor <dir>     prints bin=<editor binary> on stdout
#   tools/ci/fetch_godot.sh templates <dir>  installs the export templates
set -euo pipefail
cd "$(dirname "$0")/../.."

pin=tools/ci/pin/engine.txt
field() {
  local v
  v="$(grep -E "^$1=" "$pin" | head -n 1 | cut -d= -f2-)"
  if [ -z "$v" ]; then
    echo "missing $1 in $pin" >&2
    exit 1
  fi
  printf '%s' "$v"
}
fetch() {
  curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 30 --max-time 1800 -o "$2" "$1"
}

kind="${1:?usage: fetch_godot.sh editor|templates <dir>}"
dir="${2:?usage: fetch_godot.sh editor|templates <dir>}"
mkdir -p "$dir"

case "$kind" in
  editor)
    archive="$dir/godot.zip"
    fetch "$(field release_archive_url)" "$archive"
    echo "$(field release_archive_sha512)  $archive" | shasum -a 512 -c - >&2
    unzip -q -o "$archive" -d "$dir"
    bin="$(find "$dir" -maxdepth 1 -type f -name 'Godot_v*' | head -n 1)"
    if [ -z "$bin" ]; then
      echo "the verified archive contained no Godot binary" >&2
      exit 1
    fi
    echo "$(field release_binary_sha256)  $bin" | shasum -a 256 -c - >&2
    chmod +x "$bin"
    "$bin" --headless --version >&2
    echo "bin=$bin"
    ;;
  templates)
    archive="$dir/templates.tpz"
    fetch "$(field templates_url)" "$archive"
    echo "$(field templates_archive_sha512)  $archive" | shasum -a 512 -c -
    unzip -q -o "$archive" -d "$dir"
    version="$(field major).$(field minor).$(field patch).stable"
    dest="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/$version"
    mkdir -p "$dest"
    cp -r "$dir/templates/." "$dest/"
    if [ "$(tr -d '[:space:]' < "$dest/version.txt")" != "$version" ]; then
      echo "installed templates report $(cat "$dest/version.txt"), expected $version" >&2
      exit 1
    fi
    echo "templates $version installed in $dest"
    ;;
  *)
    echo "unknown kind: $kind" >&2
    exit 2
    ;;
esac
