# Visual expiry recheck

Reviewer: Mistral Vibe `mistral-large-4-0-3`

Review complete. Read-only throughout: no files edited, no agents spawned, no Git mutations (verification used `git archive`/`git apply --check` against a scratch copy in `/tmp`, plus read-only inspection of the work directory).

## Verification of the artifact under review

- `changes.patch` SHA-256 = `9f1b576e...c90fab`, matches `scope.txt` and `evidence/patch-sha256.txt`.
- Patch applies cleanly to base `d9f4be4` (`git apply --check` passed) and consists of exactly 8 new files, 0 deleted/modified lines — no tracked shared files touched, consistent with `scope.txt` (`shared_tracked_edits=0`, `race_world_changed=0`).
- `source-d9f4be4/` is byte-identical to base + patch (verified by diff after applying to a pristine archive).
- `evidence/visual-lab-summary.json` reports pass=true, 14/14 cases, 329 checks, 0 failures, and its embedded `source_sha256` hashes match the files in `source-d9f4be4` exactly, so the recorded evidence corresponds to this patch revision.

## Focus area 1: stale debris reference cleanup (expiry / reset / redetach)

Prior finding #1 from `resume-visual-reset-recheck-a/fallback.log` is **fixed** in this revision:

- `source-d9f4be4/src/presentation/cosmetic_damage_controller.gd:520-530` (`_remove_debris`) now clears the owning `PartBinding.debris` when — and only when — `part.debris == record` (lines 522-526). The identity guard is what makes reset/redetach safe: an older record expiring after a re-detach cannot clear the newer fragment's reference.
- Regression coverage exists and is correctly targeted: `tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_checks.gd:549-574` (`debris_expiry_clears_part_reference`) asserts `has_debris` true after detach (557), false after natural expiry (560), coexistence of old+new fragments after reset/redetach (566), that the older record's expiry preserves the newer reference (568-569), and final expiry clears it (571-572).
- Reset path: `_restore_binding` (controller:503-512) nulls `part.debris` and `detachment_handled` but deliberately leaves records in `_debris`; this matches `docs/GAME_DESIGN.md:63` ("earlier debris simply expires") and is tested at checks:459-486. `clear_debris` (controller:202-208) clears both records and part references; tested at checks:492-518.

No remaining concrete defect in this area. Two documented, intentional semantics worth stating explicitly (not bugs): after `reset_car`, the snapshot's per-part `has_debris` (controller:288) is false while `debris_count`/`debris` (299-309) still list the preserved record until expiry — disclosed in checks:109 and the README. And at `MAX_DEBRIS` the controller still skips rather than recycles the oldest off-screen piece (controller:468), diverging from `docs/GAME_DESIGN.md:61`; this revision now discloses that mismatch explicitly (checks:107, README limitations) rather than fixing it.

## Focus area 2: nonfinite numeric helper and tests

Prior coordinator note is **addressed**:

- `Case.near_float` (`cosmetic_damage_visual_lab_checks.gd:32-38`) now fails explicitly on nonfinite `actual`/`expected`/`tolerance` and on negative tolerance, before the `absf(...) > tolerance` comparison that NaN previously bypassed.
- Negative controls are dedicated and meaningful: `_case_numeric_guard_rejects_nonfinite` (checks:116-132) exercises NAN actual, NAN expected, INF actual, -INF expected, NAN tolerance, negative tolerance (all must fail), plus finite in-range (passes) and out-of-range (fails) controls. The NAN-sentinel pattern used elsewhere (checks:465, 476-477) now fails loudly instead of silently passing.
- Supporting helpers behave fail-loud: `Support.vector_close` (support:144-145) returns false for NaN/INF inputs since `NaN <= tolerance` is false. Controller entry guards: `set_ground_y` (controller:226), `advance_visuals` (233), `_parse_vector3` (629), `_validate_surfaces` (579). Nonfinite event payloads cannot reach debris spawn because the reducer refuses invalid events first (`cosmetic_damage_state.gd:479-483` → `impact_event.gd:295-327`, including "nonfinite post-contact velocity" at 319-320) and `_sync_binding` only runs on accepted outcomes.

Minor residual hardening notes (edge cases, not demonstrated defects): controller:495 uses `Vector3.limit_length(100.0)`, whose float32 `length()` overflows to INF for velocity components above ~1.8e19, so an extreme-but-valid committed velocity would clamp debris velocity to zero rather than 100 m/s (the codebase's own `Impact.stable_norm` exists for this overflow but isn't used here); and `advance_visuals` rejects only nonfinite/nonpositive delta, so a huge finite delta could write an INF node position. Both fail in the safe direction and are outside what the tests exercise.

## Limitations of this review

- Static read-only pass; I did not execute Godot or `run_validation.sh` myself. The PASS evidence is the patch's own recorded `evidence/visual-lab-summary.json`, which I verified is internally consistent and hash-matched to this exact source, but I did not re-run it.
- I did not review the render proof pixels or the other six patch files in depth beyond confirming they are new, self-contained lab files; the scoped focus areas are fully covered above.
- No race-integration, four-view, performance, or release-readiness claims are made or endorsed; the patch itself marks everything `release_inclusion=false`.
