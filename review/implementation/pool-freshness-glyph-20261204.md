# Debris visibility recheck

Reviewer: Command Code `stealth/glyph-cluster:free`

**Scope / limits**
- Read-only inspection only: `work/agents/resume-debris-pool/evidence/resume-debris-pool.patch` (848 lines) and prior report `work/agents/resume-pool-review-glyph/output.log` (27 lines). I also inspected the current base/candidate working-tree files (`src/presentation/cosmetic_damage_controller.gd`, `tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_checks.gd`, `tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_support.gd`, `tools/cosmetic_damage_visual_lab/README.md`) and `docs/GAME_DESIGN.md:58-65` for the design contract.
- I could not verify the patch SHA-256 (`shell_command` was permission-blocked), could not run `git apply --check`, and could not execute the cosmetic-damage/reducer labs. No edits/agents/Git mutations.
- The current working tree is **unpatched/base** for this slice (e.g. `src/presentation/cosmetic_damage_controller.gd` has no visibility API; `tools/cosmetic_damage_visual_lab/README.md:42` still states old cap behavior). The “candidate” findings below are from the patch contents.

**Prior concerns (from output.log) vs this patch**
- Batch atomicity / partial snapshots: addressed. `update_debris_visibility()` validates the whole batch first (`_visibility_batch_error`, patch `controller.gd` +183-209) and only mutates on success; any invalid/incomplete root/entry returns `false` and marks all records conservatively visible (`+238-275`). Size mismatch, missing/extra serial coverage, non-int keys, wrong camera-count/array length, and non-bool values (including NaN/INF as non-bools) are rejected before apply.
- Freshness/staleness: addressed. Successful updates mark frame current (`+254-258`); `advance_visuals()` treats missing current frame as stale, conservatively restores all records, then ages, then clears freshness/requires resample (`+274-303`, `+342-346`). Invalid/nonpositive deltas early-return with no state change (`+277-279`).

**Concrete findings (patch)**
- No concrete correctness bug found in the scoped patch logic for: fresh-sample lifecycle across frames, multiple same-frame spawns, view-count changes, failure atomicity, off-screen fade/recycling, or the documented test/order contract.
  - Same-frame spawns preserve a fresh unchanged-record sample while requiring post-event resample for new serials (`_spawn_debris` sets only `_visibility_resample_required = true`, `+530-545`; new records default missing/visible, `+536-544`). Recycling requires a current valid off-screen sample (`_oldest_offscreen_debris_index`, `+573-581`), so stale/missing/invalid/all-visible states cannot recycle.
  - View-count changes are enforced per full batch (`camera_count` 1–4 and each entry length == `camera_count`, `+183-209`).
  - Off-screen fade is 1s, resets on any visible camera/re-entry, and does not shorten the 6s lifetime (`+284-320`, `+561-571`).

**Integration/contract risks (not patch-correctness bugs)**
- `src/presentation/cosmetic_damage_controller.gd:81-84` (base, unchanged by patch) still auto-advances in `_process()` without a visibility sample. With the new stale semantics, default-process integration will conservatively disable off-screen fading/recycling and continuously mark stale unless integration disables process and follows the documented order. The README now documents this (`README.md` patch +25, +31), but the code does not enforce it; double-advance/manual+process misuse remains an integration hazard.
- The patch is controller/lab/README only; no live RaceWorld/camera wiring is included. Race-level requirements from `docs/GAME_DESIGN.md:58-65` (shared race/all-cameras pool ownership, four-view visual/perf acceptance, pause integration, production wiring) remain unverified/out of scope.

**Tests reviewed (patch)**
- Added cases cover all-camera visibility/fade, oldest-off-screen recycling, all-visible skip/no-recycle, missing/invalid/nonfinite inputs, freshness/camera-count changes, partial-batch atomic rejection, event-spawn/reset ordering, and multiple same-frame spawns (`tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_checks.gd` patch cases around +301-715 and helper assertions +725-799). No runtime test result is claimed.
