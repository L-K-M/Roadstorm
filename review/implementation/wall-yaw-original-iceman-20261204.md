Coordinator-recorded invocation: OpenCode `opencode/iceman-free`.

# Independent review: yaw wall-contact fixture patch

- Reviewer model/route: `opencode/iceman-free` (session model `iceman-free`; no subagents)
- Reviewed artifact: `work/agents/resume-wall-yaw-fixture/out/patch/yaw-wall-yaw-fixture.patch`
- Patch SHA-256 (verified): `135d60c9910dd583d0b8e1e3779535c41823386243cb095c01c5c6583c96ad7a` (`shasum -a 256 ...` matches)
- Base: `516ff65` (`516ff655f563b1bc3996f08467b58bf32f838d70`, "Use collision endpoint for wall impacts")
- Scope: read-only review except writes under `work/agents/resume-wall-yaw-review-iceman/`; no Git mutations, no shared-checkout edits, no subagents.

## What I inspected

- Patch contents (tests only): adds `tools/impact_feed_lab/yaw_wall_contact_frame_lab.gd` and `.../yaw_wall_contact_frame_lab_entry.gd`.
- Fixture report/notes: `work/agents/resume-wall-yaw-fixture/REPORT.md`, `COORDINATOR_NOTES.md`.
- Production contract/code at base: `src/race/race_impact_feed.gd` (uses `segment.to_transform`), `src/race/race_world_physics.gd` (segments built with `start_transform.basis`; yaw applied only to `accepted_transform` after endpoint overlap check), `src/simulation/impact_event.gd` (wall local point = tick-start sweep basis at colliding substep committed origin, before yaw finalized; not final post-yaw pose).
- Existing runner/contract reference: `tools/impact_feed_lab/run_impact_feed_lab.sh`.
- Fixture parity log present: `work/agents/resume-wall-yaw-fixture/out/parity/impact-feed-lab.log`.

## Actual commands/results (independent)

1. `shasum -a 256 work/agents/resume-wall-yaw-fixture/out/patch/yaw-wall-yaw-fixture.patch`
   - Result: `135d60c9910dd583d0b8e1e3779535c41823386243cb095c01c5c6583c96ad7a` (matches).
2. `diff -rq --exclude='.godot' work/agents/resume-wall-yaw-fixture/baseline/src work/agents/resume-wall-yaw-fixture/source/src`
   - Result: no diff (`SRC_IDENTICAL`).
3. `git apply --check .../yaw-wall-yaw-fixture.patch` on a private copy of baseline (`work/agents/resume-wall-yaw-review-iceman/out/applycheck`)
   - Result: `APPLY_OK`.
4. Independent bounded real-Jolt run (private temp/cache under review dir, no HOME/CODEX_HOME override, no /tmp, timeout-guarded):
   - Command: `GODOT_BIN=/Volumes/.../work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot PRIVATE_PARENT=/Volumes/.../work/agents/resume-wall-yaw-review-iceman/out timeout 300 work/agents/resume-wall-yaw-fixture/run_yaw_wall_contact_frame_lab.sh > work/agents/resume-wall-yaw-review-iceman/out/focused-run.log 2>&1; echo RC=$?`
   - Result: `RC=0`; `GODOT=4.7.2.stable.official.ed1daf0bf`; `LAB_RC=0`; `CHECKS_TOTAL=58 CHECKS_FAILED=0`; summary `{"checks":58,"event_faked":false,"failed":0,"full_m1_8_acceptance":false,"pass":true,"physics":"Jolt Physics","production_modified":false,...}`.
   - Private output: `work/agents/resume-wall-yaw-review-iceman/out/roadstorm-yaw-wall.N7m9pH/` (log captured at `work/agents/resume-wall-yaw-review-iceman/out/focused-run.log`).

### Independently observed key measurements (from the RC=0 run)

- Real Jolt committed wall impact: `physics_engine=Jolt Physics`, `tick_committed=True`, `wall_witness_count=1`, `witness_phase=0 (TRAVEL)`, `witness_segment_index=-1`, `contact_fraction=0.3984375`, `pre_contact_travel_m=0.099609375`.
- Yaw/endpoint: `start_yaw_rad=1.5707963267949`, `proposed_yaw_rad=1.57099632678718`, `accepted_endpoint_yaw_rad=1.57099632678718`, `final_yaw_rad=1.57099632678718`, `requested_yaw_delta_rad=0.000199999992281041`.
- Segment frame: `segment_from_to_yaw_delta_rad=0.0`, `segment_to_vs_accepted_yaw_delta_rad=0.000199999992281041` (segment uses tick-start basis; accepted/final yaw differs).
- Local-frame contract: `world_roundtrip_to_error_m=0.0` (event local == `segment.to_transform.affine_inverse()*world`); `world_roundtrip_old_from_error_m=0.099609375`; `world_roundtrip_final_error_m=0.000420567812398076`.
- Numeric contrast: `local_to_vs_old_from_distance_m=0.099609375`; `local_to_vs_final_distance_m=0.000420567812398076`; `final_frame_distance_m=0.000420567812398076`; `accepted_frame_distance_m=0.000420567812398076`; `assertion_tolerance_m=0.0001`; `tolerance_strictly_smaller_than_final_frame_distance=True`.
- Negative controls present in test: old-from mapping/roundtrip asserted to fail; final-pose mapping and roundtrip asserted to fail (`final_pose_mapping_holds==false` path); accepted/start/proposed mappings also differ. `trace_parity_accept_nonmutating=True`.
- Coverage flags: `tiny_angle_coverage=True`, `endpoint_overlap_refusal_observed=False` (this run used the tiny angle; report documents larger angles refused by endpoint overlap).

## Evidence from fixture logs (not independently re-executed by me)

- `work/agents/resume-wall-yaw-fixture/out/parity/impact-feed-lab.log` shows `IMPACT_FEED_SUMMARY ... "cases":10,"checks":111,"failed":0,"pass":true,"physics":"Jolt Physics"`, `RaceSimulation trace identical with feed enabled and disabled`, and `IMPACT_FEED_VALIDATION_PASS ...`. I did not rerun this repo parity lab myself; I only read the saved log.

## Findings (ranked)

1. **Medium (report accuracy / process): "No /tmp output" is inaccurate.** REPORT.md states "No /tmp output." / "No /tmp output used", but also notes a `/tmp` cleanup attempt after an orphaned probe and coordinator notes record an orphaned unbounded parity probe writing `/tmp` (`/tmp/parity_base.log`, coordinator observation). I did not access `/tmp` to confirm contents; the inconsistency is evidenced by the report's own text plus coordinator observation. The report should clearly state the orphan probe wrote outside task-private output and was invalid/stopped.
2. **Low (reproducibility packaging): patch does not include the runnable lab runner.** The patch is tests-only (`yaw_wall_contact_frame_lab.gd` + entry). The reproducible runner exists as `work/agents/resume-wall-yaw-fixture/run_yaw_wall_contact_frame_lab.sh` (task-private, not in patch) and works (I executed it). Including the runner in-patch would make reproduction self-contained; as-is, reproduction depends on an out-of-patch script.
3. **Low (coverage limitation, documented): yaw contrast is tiny-angle only.** Requested/accepted yaw delta is 0.0002 rad (~0.0115 deg). The final-vs-to frame distance is 0.000420568 m, which is > 0.0001 m tolerance (passes the "strictly smaller tolerance" requirement) but small; old-from contrast is large (0.099609375 m). Larger yaw angles hit `REFUSED_MOTION_BOUND` / endpoint-overlap refusal on this fixture (documented, not observed in this run). This proves the contract/mapping for this tiny-angle case, not broad yaw robustness.
4. **Note (contract, correctly documented): literal segment from/to yaw difference is not producible by this adapter.** `RaceWorldPhysics.plan()` builds both segment bases from tick-start basis; yaw is only in `accepted_transform`/final pose. The test/report correctly do not fabricate segment yaw difference and instead prove changed accepted endpoint yaw plus correct `segment.to_transform` collision-time frame. This matches the source contract.

## Checks requested by task

- Real Jolt committed wall witness: **yes** (independently reproduced; committed tick, 1 TRAVEL wall witness, segment_index -1).
- Event collision-time vs final yaw frame: **correct frame is `segment.to_transform` (collision-time/accepted endpoint sweep basis, pre-yaw)**; event local matches it exactly (0 roundtrip error). Final/accepted yawed frames differ and are explicitly rejected by negative controls.
- Numeric contrast and meaningful negative controls: **yes**, with small but strictly-greater-than-tolerance final-frame delta (0.000420568 m > 0.0001 m) and large old-from delta (0.099609375 m); negative controls assert old-from and final-pose mappings/roundtrips fail.
- Exit/error handling: runner uses `set -euo pipefail`, `timeout -k 5`, pinned Godot version check, import/run RC checks, engine-error grep, and requires `CHECKS_FAILED=0`; lab exits nonzero on failures. **Looks sound.**
- Patch includes reproducible runner: **no** (tests only). Runner exists outside patch and works.

## Limits

- No `/tmp` inspection performed (user/coordinator constraint); orphan `/tmp` probe noted only from coordinator observation/report.
- Did not independently rerun `tools/impact_feed_lab/run_impact_feed_lab.sh` parity suite; relied on saved fixture parity log for that claim.
- Did not run broader suites/full acceptance; not requested and bounded.
- No gameplay/release/full M1.8 acceptance claims.

## Verdict

**Accept with noted report/packaging caveats.** The patch is test-only, applies cleanly, and the focused real-Jolt lab independently passes (RC=0, 58 checks) with a genuine committed wall witness and the correct collision-time (`segment.to_transform`) local-frame mapping. Negative controls meaningfully reject old `from_transform` and final yawed pose mappings. Main caveats: report's `/tmp` wording is inconsistent with the coordinator-observed orphan probe, the reproducible runner is not included in the patch, and yaw-frame contrast is proven only at a tiny angle.
