# StepFun step-5 review rounds, six-course CI coverage and catalog (2026-12-08)

## Round 1

- minor — docs/evidence/course-catalog-ci-20261208.md:69-74 overstates the Alpine negative-control evidence. In tools/course_content_lab/validate_course_content_lab.gd:250-269, the nonclosed and invalid-surface controls only inspect mutated dictionary values; they never call a refusing parser or cohort validator. The Python source gate does exercise refusals, but no CI job runs it. Normal per-course checks still reject those defects, so this is an evidence/wording issue rather than a coverage regression; narrow the claim or wire the Python gate into CI.
- minor — tools/course_content_lab/validate_course_content_lab.gd:237-240 repeats validation on the identical table and bake objects. The hash meaningfully checks validator determinism, but not deterministic regeneration of the strip bake. If broader reproducibility is intended, repeat from `repeat_table` and a freshly baked strip; the current wording only claims a repeated validation, so this is optional hardening.

No important findings. The six extended `course_content_*` rows have valid registry fields, nonzero-check markers and 600 s limits; the runner validates every row and the self-test proves five-/three-/four-shard partitions on the real 98-row extended registry. The two catalog fast rows and three added contract suites are present in the workflow, fail closed when missing/failing, and have matching required inventory entries.

Course validation uses the committed source recipes, closed transported tables, `RoadStripBaker`, RaceWorld-equivalent gate stations, the default largest envelope and margin, all eight contracts, and a specific `gate_in_grid` refusal control. Catalog JSON digests are unchanged; CAR_NAMES now matches the catalog IDs and display names. The loader/README account of `status` and `release_included` matches the consumers inspected, and the remaining identity/ID copy is disclosed rather than falsely claimed as removed.

Reviewed the diff, candidate source, base-sensitive code, evidence and worker logs. Candidate files checked against the logged worker tree were byte-identical. Logs support the reported nine-row pass, 120-lab fast pass, 344-case self-test, contract-suite passes, UI regression failure/pass and catalog mutants. Per instructions, I ran no Godot, builds, network commands or other agents; rendered UI and hosted execution remain unverified.

VERDICT: PASS

## Round 2

- minor — `tools/ci/tests/run_tests.sh:2642-2643`: the whole-line extractor handles indentation but not single- or double-quoted suite entries. A valid quoted loop entry is reported missing, so the rule is not quoting-robust; the current unquoted workflow passes.
- minor — `tools/course_content_lab/validate_course_content_lab.gd:236-244`: the repeat now does re-bake from `repeat_table`, but `strip_summary_sha256` hashes `RoadStripBaker.Bake.summary()`, which contains counts and segment metadata, not mesh vertices/indices or collision faces (`src/course/road_strip_baker.gd:364-380`). The mutant proves chunking changes are caught, not full geometry determinism; narrow the claim or hash the bake arrays.
- minor — `tools/course_content_lab/validate_source.py:64`: `abs(NaN) > 12` is false, so Python's JSON parser accepts `bank_deg: NaN` and the newly required source suite passes it. Add a finite check and control; the engine lab still rejects nonfinite bank, limiting impact.

No important findings. The eleven-suite workflow list and required inventory agree, the new script is executable, and missing/failing suites fail closed. Independent registry arithmetic reproduces 98 extended rows, timeout loads of 9420/9420/9420/9420/9300 s (155 to 157 minutes), and 81 of 95 base rows moving, matching the evidence and `ci.yml` comment. The helper preserves the original validator options and all eight contract checks. The rebase retains main's 3600 s `grip_drift_full` row; shell syntax and diff whitespace checks pass. Worker logs support the reported 345-case self-test and mutation results. No Godot, builds, network or other agents were run.

VERDICT: PASS
