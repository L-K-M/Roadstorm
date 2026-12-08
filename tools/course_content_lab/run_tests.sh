#!/bin/sh
# Roadstorm Racer! - course content source gate (T09).
#
# Standard library only. Runs validate_source.py over the courses in
# courses.json: the shared road-source keys, the width and bank design bands
# and the cohort surface allowlist. It also runs the two negative controls
# that only this gate refuses: nonclosed geometry and an invalid surface ID.
# The in-engine half is the course_content_<course> rows in tools/ci/labs.list.
# A missing course source fails loudly (nonzero exit).
#
# Usage: tools/course_content_lab/run_tests.sh

set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"

python3 -I -B "$HERE/validate_source.py"
