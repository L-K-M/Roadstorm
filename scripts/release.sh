#!/usr/bin/env bash
# Tags a Roadstorm release through the shared lkm-release engine. Pushing the
# tag starts .github/workflows/release.yml, which builds, assembles and
# publishes; this script only checks the version and creates the tag.
#
# Version scheme: the tag is exactly "v" + project.godot
# application/config/version (first build: v0.1.0-dev.1). Bump the numeric
# pre-release suffix in its own reviewed commit, then run this with that
# version; the pre-tag hook refuses any other version.
#
# Usage: scripts/release.sh X.Y.Z-dev.N [--push] | --check
# Shared engine: https://github.com/L-K-M/release-tool (this stub only sets config).
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

export RELEASE_APP_NAME="Roadstorm Racer!"
export RELEASE_KIND="tag-only"
export RELEASE_CI_NOTE="Pushing the tag starts .github/workflows/release.yml: it builds the three packages, runs the hosted headless checks and publishes a GitHub pre-release only if the assembler reports DEVELOPMENT_PRERELEASE; NOT_FOR_DISTRIBUTION is refused and nothing is published."
export RELEASE_INVOKED_AS="scripts/release.sh"
# The release workflow refuses a tag that differs from the committed build
# identity, so the pre-tag hook refuses it here first, before the tag exists.
export RELEASE_PRE_TAG="scripts/release.sh --pre-tag-check"

# Internal: the RELEASE_PRE_TAG hook (RELEASE_NEW_VERSION is set by lkm-release).
check_committed_version() {
  local committed
  committed="$(python3 tools/release_package/assemble.py identity --repo . | sed -n 's/^version=//p')"
  if [[ -z "$committed" || "$committed" != "${RELEASE_NEW_VERSION:-}" ]]; then
    echo "error: project.godot config/version is ${committed:-unreadable}, not ${RELEASE_NEW_VERSION:-unset}; commit that version first (the release workflow needs tag v<config/version>)." >&2
    return 1
  fi
}

describe_release_pipeline() {
  local version
  version="$(sed -n 's/^config\/version="\(.*\)"$/\1/p' project.godot)"
  cat <<DESCRIPTION
Roadstorm GitHub release pipeline (.github/workflows/release.yml)
  committed version: ${version:-unreadable}; the release tag must be v${version:-<config/version>}
  on tag push:  macOS runner builds Windows, Linux and macOS packages with the
                pinned editor and templates (publisher digests checked before
                extraction), assembles them with tools/release_package/assemble.py,
                runs the hosted headless journey on Ubuntu 24.04 and Windows
                Server 2025, then creates a GitHub pre-release with the archives,
                SHA256SUMS, release-manifest.json and RELEASE_NOTES.md
  publishes:    only DEVELOPMENT_PRERELEASE (as a pre-release) or
                DISTRIBUTION_CANDIDATE; NOT_FOR_DISTRIBUTION is refused
  dry run:      Actions > release > Run workflow with dry_run=true builds and
                assembles from any branch and uploads workflow artifacts only
  not claimed:  signing, notarization, Windows 11 or desktop Linux verification,
                or any PLAN gate the assembler still reports open
DESCRIPTION
}

if [[ "${1:-}" == "--pre-tag-check" ]]; then
  check_committed_version
  exit 0
fi

if [[ "${1:-}" == "--check" ]]; then
  describe_release_pipeline
  echo
fi

BIN="${LKM_RELEASE_BIN:-lkm-release}"
command -v "$BIN" >/dev/null 2>&1 || {
  echo "error: lkm-release not found — clone https://github.com/L-K-M/release-tool and run ./install.sh" >&2
  exit 1
}
# An engine without RELEASE_PRE_TAG would tag without the version check.
if ! "$BIN" --capabilities 2>/dev/null | grep -qx RELEASE_PRE_TAG; then
  echo "error: $BIN does not support RELEASE_PRE_TAG; update https://github.com/L-K-M/release-tool" >&2
  exit 1
fi
exec "$BIN" "$@"
