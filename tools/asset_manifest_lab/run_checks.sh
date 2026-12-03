#!/bin/sh
# Focused candidate-registry checks plus the existing full contract validator.
# Run from the repository root (or any directory; paths are resolved here).
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$ROOT"

python3 tools/asset_manifest_lab/check_candidates.py --root .
python3 tools/asset_manifest/validate_manifest.py --root . assets/manifest.json --check-hashes
