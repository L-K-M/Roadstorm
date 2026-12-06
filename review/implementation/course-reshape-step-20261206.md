# Course reshape review (J33/J34)

Important findings remain. Review was read-only; no Godot, builds, exports, network, or agents were used.

## Important

1. **The medal validator's course-hash check is self-referential.** `tools/time_attack_race_lab/validate_time_attack_medals.gd:16-19` passes each medal entry's own `course_source_sha256` into `Catalog.for_identity`. The comparison at `src/modes/time_attack_medal_catalog.gd:39-40` therefore compares the entry to itself, not to the authoritative course catalog/file. A stale or mistyped medal hash can pass this lab while runtime medals are refused. The validator should obtain the expected hash from `content/courses/catalog.json` or the raw course file.

2. **The medal provenance allowlist does not bind provenance to a course or archive.** `src/modes/time_attack_medal_catalog.gd:46-53` accepts any allowlisted `source_revision`, defaults an omitted value to the old catalog source, and never checks `source_archive_sha256`. Thus a 0.2.0 entry with a stale median, omitted source, or wrong archive can still be returned as measured when course ID/revision/hash match. The committed medians are correct, but the loader does not enforce the provenance claim. Bind the reshape label to the intended course hashes and expected archive, and require the archive field for that source.

3. **Generator `--check` is text-exact, not byte-exact.** `tools/course_reshape_lab/generate_reshaped_courses.py:310-313` uses `Path.read_text()`, which normalizes CRLF/CR line endings. A line-ending-only change can pass `--check` while changing the SHA-256 values consumed by the catalog, medals, and Rush references. Compare raw bytes with the generated UTF-8 bytes.

4. **`--check --only <unknown>` succeeds without checking any file.** `tools/course_reshape_lab/generate_reshaped_courses.py:291-296` silently skips every course for an unknown selector, and `:316` then returns success. I reproduced exit 0 with `--check --only not-a-course`. Reject unknown selectors and fail if no course was selected.

## Minor

5. **Arcade Rush top-level provenance is stale for the mixed catalog.** `content/progression/arcade_rush_references.json:2524-2527` still names `dac6ba1` / archive `52cc31...`, while 48 entries name `course-reshape-20261206` / archive `b0db0d...`. Runtime uses per-entry data, so this is provenance ambiguity rather than a timing defect; the evidence mentions the stale `source_revision` but not the stale archive hash.

6. **Stormpeak remains outside the provisional design target and ordering.** The generated length is 3961.5 m (`work/agents/course-reshape/logs/final/generator_check.log:3`) versus about 4.3 km in `docs/GAME_DESIGN.md:138`. Its median is 128.399928 s versus Alpine's 133.998331 s (`content/progression/time_attack_medals.json:8-13`), so reference pace does not make it the hardest. This is an owner tuning/design decision and is already disclosed in the evidence.

## Verified

- Catalog revisions and raw-byte hashes match all six course files. Drift-zone and scenery section references exist; scenery road revisions and grid sections match. Medal and Rush course hashes match the catalog. There are 48 changed Rush entries and 24 unchanged Riviera/Metro entries; both unchanged course files are byte-identical to pristine.
- Emerald's grid zone has 0.0 degrees heading change over the required 30.4 m behind to 50 m ahead of the seam.
- The drift-zone relaxation is sound in context: `CourseDriftZones.resolve` rejects overlaps, so `lookup(end_s) != zone` means null or the adjacent zone; start-inclusive checks remain. Midpoint wrap probes avoid the documented floating-point boundary without dropping wrap coverage.
- The replacement Time Attack route check is not vacuous: route intermediates are unique, the race lab completes the full route, and `tools/time_attack_lab/validate_time_attack_session.gd:63-77` still exercises a greater-than-64-entry route synthetically.
- The generator produced identical output on two `python3 -I -B ... --check` runs and all four committed sources matched.
- Evidence spot-checks match logs: rhythm 228/0 with identical reports, Metro failure probe, content/pair/drift/scenery counts, 78 measurement jobs, 708 clean attempts plus 84 clean warm-ups, reproduced medians, Rush sectors/margins, Time Attack gate counts/times, and the pre-existing Metro race-start failure.
