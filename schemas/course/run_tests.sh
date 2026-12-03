#!/bin/sh
# Roadstorm Racer! - course scenery recipe contract suite.
#
# Ownership: schemas/course/** (job J35). Standard library only. Validates the
# six content/courses/scenery recipes and runs the negative controls. A missing
# recipe, road source or contract document fails loudly (nonzero exit).
#
# Usage: schemas/course/run_tests.sh

set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"

python3 -I -B "$HERE/validate_course_scenery.py"
python3 -I -B "$HERE/tests/test_course_scenery.py" -v
