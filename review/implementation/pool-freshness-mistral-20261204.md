# Debris visibility recheck

Reviewer: Mistral Vibe `mistral-large-4-0-3`

# Independent review: resume-debris-pool.patch

## Patch identity and integrity (verified)

- `work/agents/resume-debris-pool/evidence/resume-debris-pool.patch` SHA-256 = `6823d95faf23d408594cb7bb28472c187d634ca6b945969ced39f32b1747e865` — matches the requested digest and `evidence/SHA256SUMS`.
- Patch touches exactly 3 files (672 insertions, 14 deletions): `src/presentation/cosmetic_damage_controller.gd`, `tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_checks.gd`, `tools/cosmetic_damage_visual_lab/README.md`. No scratch/`.godot`/UID/log files in the patch — the coordinator's exclusion note is satisfied (`candidate/work/` run artifacts exist on disk but are outside the patch; `diff -r base candidate -x work` shows only the 3 files).
- I extracted `evidence/de528e2-source.tar` (SHA `a442bf0a…`, matches SHA256SUMS) into a scratchpad, ran `git apply --check` + `git apply` there: applies cleanly, and all 3 patched files **byte-match** the candidate tree (`cmp` clean). Candidate controller/checks hashes match SHA256SUMS (`04742653…`, `5596a4a2…`).

## Runtime verification (my own run, scratchpad only, repo untouched)

Ran `tools/cosmetic_damage_visual_lab/run_validation.sh --godot /opt/homebrew/bin/godot` (4.7.2.stable.official.ed1daf0bf) against the fresh-archive+patch tree: **COSMETIC_VISUAL_ACCEPTANCE_PASS** — visual lab 22 cases / 808 checks / 0 failed, reducer lab 15 / 120 / 0 failed, `engine-errors.txt` empty, embedded source hashes match. This reproduces `evidence/review-fresh-verification/summary.json`. Failing-before evidence is consistent: `evidence/review-final-tests-before-fix/summary.json` shows 66 failures across all 7 new visibility cases against the pre-fix controller (`legacy-repro/`), confirming the regressions actually fail before the fix. Repo main checkout untouched: HEAD still `de528e2`, no tracked changes.

## Findings by review area

**1. Stale visibility — addressed, no defect found.**
`candidate/src/presentation/cosmetic_damage_controller.gd:286-287`: `advance_visuals` with no current sample marks all records `stale` + conservatively visible (`visible_in_any_view=true`, `offscreen_seconds=0`, alpha reapplied) *before* aging, so a stale all-false sample cannot keep fading. Freshness is consumed at `:316-317`. Recycling refuses when not current (`_oldest_offscreen_debris_index`, `:632-634`). Regression: `_case_debris_visibility_freshness_and_camera_changes` (`checks.gd:808`) asserts the omitted-frame transition to `stale`/`stale_visibility_frame` and that stale state cannot recycle (`_case_debris_visibility_event_spawn_and_reset_order`, `checks.gd:904`). The coordinator's stale-negative concern is closed. Nonpositive/nonfinite deltas early-return at `:284-285` without consuming freshness (asserted in `checks.gd:739` case).

**2. Invalid/incomplete batch atomicity — addressed, no defect found.**
`_visibility_batch_error` (`:576-592`) validates everything before any mutation: camera count 1–4, Dictionary root, `input.size() == _debris.size()` (catches missing *and* extra keys), int keys, per-record presence, per-value Array of exactly `camera_count` all-`bool` entries (`:595-601`; NAN/INF are floats, rejected). Any failure → `_set_all_debris_visibility("invalid", code)` (`:604-610`) marks *every* record invalid+visible, sets `visibility_error()`, returns `false`; no partial application. The intermediate per-record behavior the Glyph review flagged (preserved in `verification/src/presentation/cosmetic_damage_controller.gd:235-260`, which applies valid entries and returns `true` on partial batches) is gone in the candidate. Regressions: `_case_debris_visibility_rejects_partial_batches_atomically` (`checks.gd:853`, incl. extra serial 999, non-dict root, counts 0/5) and `_case_debris_visibility_missing_invalid_nonfinite` (`checks.gd:739`).

**3. Frame ordering — addressed, documented.**
`_spawn_debris` (`:533-573`) sets only `_visibility_resample_required = true` and does not clear `_visibility_frame_current`, so a fresh pre-event sample stays usable for unchanged records during event consumption; `advance_visuals` consumes it. The required order (pre-event full snapshot → consume events → optional post-event resample → one advance) is documented in `README.md:29-38` with `set_process(false)` guidance, as the coordinator asked. Regression: `_case_debris_visibility_event_spawn_and_reset_order` (`checks.gd:904`) covers stale pre-event → skip, fresh pre-event → recycle, post-reset stale → skip, fresh post-reset → recycle.

**4. Same-frame spawn — addressed, no defect found.**
Multiple same-frame events each recycle a distinct fresh off-screen record because the first removal mutates `_debris` before the next scan; new serials start `missing`+visible and one post-event full sample covers them. Regression: `_case_debris_visibility_multiple_events_use_fresh_sample` (`checks.gd:963`) — events recycle serials 3 then 19, new 25/26 both `missing`/visible, cap stays 24.

**5. Camera changes — addressed, with one contract limitation.**
Count is validated per call (1–4, `MAX_CAMERA_VIEWS` at `:12`); arrays must match that call's count, so a short array after a count change is rejected atomically (`:590`); count may change freely between calls; `_visibility_camera_count` is exposed via `snapshot()` (`:372`). Regressions in `checks.gd:808` (1→2→4→1, short-array rejection). **Limitation (by design, documented `README.md:23`):** with an unchanged count, a change of *which* cameras are active is indistinguishable — the controller does no frustum/camera queries, so camera-identity changes rely entirely on the caller supplying a fresh snapshot each frame.

**6. Fade / recycling / reset — no defect found.**
- Fade: `_apply_debris_alpha` (`:620-629`) = `min(lifetime_alpha, offscreen_fade)`; off-screen time accrues only while not visible (`:294-297`), resets on re-entry (`:261-262`, `:294-295`); the 1 s off-screen fade never alters the 6 s lifetime (`:291-293`). Regressions in `checks.gd:586`.
- Recycling at the 24 cap (`:550-554`): oldest *inserted* record with `visibility_input == "valid"` and off-screen, only under a current frame; otherwise the fragment is skipped while the part stays detached (`_sync_binding` `:523-527`). `_remove_debris` clears `part.debris` only when identical (`:664-665`), so recycling an old record cannot clear a newer part reference. Regressions: `checks.gd:646` (recycles serial 7, retains 19, appends 25) and `checks.gd:691` (all-visible skip, no part reference, missing-visibility prevents speculative recycling).
- Reset: `reset_car`/`reset_all` → `_restore_binding` (`:642-651`) preserves `_debris` and its clocks; `clear_debris` (`:212-223`) is the explicit teardown and also resets all four visibility flags. Regressions in `checks.gd:646`, `:691`, `:904` plus the pre-existing `reset_preserves_active_debris_until_expiry` / `clear_debris_is_explicit_teardown`.

## Minor observations (not defects)

- `advance_visuals` sets `_visibility_resample_required = true` on every valid advance (`:317`), even with an empty pool — the flag really means "an advance/spawn happened since the last accepted sample", slightly broader than the README's "new serials still need a sample" phrasing (`README.md:33`). Harmless; cleared by the next accepted update or `clear_debris`.
- A fragment skipped at capacity is one-way for that detachment until reset/redetach (`detachment_handled` set at `:526` even on skip) — matches the design rule in `docs/GAME_DESIGN.md:62` ("if every piece is visible, skip the new fragment while still showing the car's correct detached state") and is documented; the prior review's finding #4 stands as design-aligned, not a bug.
- Prior review findings #1–#3 (per-record non-atomic apply, accepted partial snapshots, no freshness guard) are all fixed in this patch; I confirmed the old behavior only survives in the intermediate `verification/` tree, not in the candidate/patch.

## Verification limitations

- Slice-only: no race-world wiring exists in the main checkout (only the lab tools reference the controller), so live four-view/split-screen behavior, camera production, and `RaceWorld` ordering are unverified by construction — the patch itself claims none of this.
- I did not run the full canonical CI (`tools/ci/ci.sh`) or export smoke; only the cosmetic visual + reducer labs on a fresh archive+patch.
- Camera-identity changes at constant count are untestable by design (caller-supplied snapshot; no frustum queries).
- The 24-piece pool policy is proven for one controller instance, not a race-owned shared director.
- Read-only honored: all apply/run steps executed in my session scratchpad; the repo's Git state, tracked files, and `work/agents/resume-debris-pool/` evidence are unchanged (HEAD `de528e2`, clean tracked status re-checked after the run).
