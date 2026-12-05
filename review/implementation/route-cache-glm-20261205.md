# Route cache independent review

Reviewer route: Z.ai GLM 5.3 Flash through Vibe (`vibe-zai-glm`). Reviewed candidate diff SHA-256 `8457d8fd6290ea85ae4382d2215fe18d0dc8933e26ae1041c8834be3cfd3f2e2`.

Review complete. Both files read in full, the diff hash matches the stated SHA, and the working-tree diff between the two snapshots reproduces `route-cache.diff` exactly (plus a changed `.uid` sidecar).

## Review: route-projection cache (`race_route_motion.gd`)

**Verdict: behaviorally equivalent for all reachable inputs. One minor inconsistency worth noting, no correctness defect.**

### What the change does
Precomputes per-segment `chord` vectors (`_segment_chords`, candidate `race_route_motion.gd:136`) and squared lengths (`_segment_lengths_squared`, `:137`) once in `_init` (`:154-158`), then reads them in the projection loop (`:226-227`) instead of recomputing `b.position - a.position` per candidate per tick.

### Numeric and behavioral equivalence
- The cached expression `b.position - a.position` is byte-identical to the baseline's inline expression, and `length_squared()` is the same call. `PackedFloat64Array` stores the full 64-bit result, so no precision change.
- Chords are now computed for all adjacent pairs, including segments the station-window filter skips (`span <= EPSILON`), but those entries are never read at an index the loop would visit, so this is dead work, not behavior change.
- The prestart virtual segment (`best_index = -1`) keeps its own chord path (`:261-265`) and never touches the cache. Correct.

### Sample mutability
- `ProgressSample` fields are private (`_position` etc.) with getter-only properties (`course_progress.gd:258`) and are written once in `make`. `progress_samples` returns a duplicate (`course_progress.gd:984`), and the `Progress` constructor duplicates the backing array (`:951`). `_samples` is a private copy appended only in `_init` and never mutated afterwards. The comment "Progress samples expose read-only values" is accurate; the cache cannot go stale.

### Initialization, nulls, bounds
- Cache fill sits inside the same `if _progress != null` block as the sample copy in `_init`; with a null progress, `_samples` stays empty and `_input_valid()` rejects before any read. No window where the loop runs against a partially built cache.
- `_segment_chords[index]` is in range: both arrays are appended in lockstep, and candidate indices are bounded by `_samples.size() - 2` via `_append_segment_indices` (`:467-476`).
- Null-sample guard at `race_route_motion.gd:156`: baseline would crash on a null sample at `:216` (`var span := b.station_s - a.station_s`) before reaching the chord; the candidate silently stores `Vector3.ZERO`. This branch is unreachable in practice (samples come from `ProgressSample.make`, and the typed array blocks foreign elements), but it is inconsistent with the rest of the file, which dereferences `_samples[i].station_s` and `.position` without any null checks (`:212-213`, `:498-501`). If a null ever did slip in, the cache would be silently poisoned with zero-length chords (harmlessly skipped by the `length_squared <= EPSILON * EPSILON` filter) while other paths still crash. Either drop the guard to match surrounding code, or validate at the append boundary.

### Other
- The `.uid` sidecar differs (`uid://dj8t6jv465u3w` -> `uid://dkqhd8eo4ldg0`). Benign: the script is loaded only by path (`race_jolt_backend.gd:14`) and no file references the old UID.

Constraints honored: no edits, no tests run, no HOME changes, and nothing under `work/agents/resume-ci-watchdog/source` was touched.
