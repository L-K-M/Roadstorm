#!/bin/sh
# Roadstorm Racer! - car catalog standard-library gate.
#
# Runs the strict Python validator (validate_catalog.py) over the committed
# content/cars/catalog.json and the lab's negative controls, including the
# nonfinite-source control in a private temporary stage
# (run_validation.py --python-only). Standard library only: no engine,
# network or third-party dependency; it writes only that stage under
# ${TMPDIR:-/tmp} and removes it. The committed GDScript loader half runs in
# the lab registry (`car_catalog` in tools/ci/labs.list); run_validation.py
# without --python-only runs both.
#
# Usage: sh tools/car_catalog_lab/run_tests.sh   (from any directory)
# Exit codes: 0 = committed catalog accepted and every control refused as
# expected, nonzero = otherwise.

set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"

# Not -I: run_validation.py imports its sibling validate_catalog.py from the
# script directory. -B keeps __pycache__ out of the checkout.
python3 -B "$HERE/run_validation.py" --python-only
