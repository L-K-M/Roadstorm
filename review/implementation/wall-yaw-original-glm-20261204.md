Coordinator-recorded invocation: OpenCode `zai-coding-plan/glm-5.3-flash`.

# REVIEW — independent review of resume-wall-yaw-fixture TEST-ONLY patch

Reviewer: opencode CLI, model `zai-coding-plan/glm-5.3-flash` (GLM-5.3-Flash via Z.ai coding plan). Scratch dir: `work/agents/resume-wall-yaw-review-glm/` only. No shared-file edits, no Git mutation (read-only `rev-parse`/`show`/`archive`/`apply` on scratch only), no subagents. No `/tmp` or other external-path access (per instruction; see provenance section for the coordinator observation). `HOME` was not overridden. No release or acceptance claim is made here.

## Subject

- Patch: `work/agents/resume-wall-yaw-fixture/out/patch/yaw-wall-yaw-fixture.patch`
- Stated SHA-256: `135d60c9910dd583d0b8e1e3779535c41823386243cb095c01c5c6583c96ad7a`
- Measured SHA-256: identical (verified by `shasum -a 256`).
- Base: `516ff65` = `516ff655f563b1bc3996f08467b58bf32f838d70` (verified via `git rev-parse 516ff65`). Shared `HEAD` has since moved to `3e5f9718` (other agents); irrelevant to this review, which pins the archive.
- Patch content: adds exactly two new files, `tools/impact_feed_lab/yaw_wall_contact_frame_lab.gd` (314 lines) and `tools/impact_feed_lab/yaw_wall_contact_frame_lab_entry.gd` (9 lines). No production, doc, config, or asset file touched (read the full 331-line patch; confirmed by byte-diff below).

## Provenance verification (all passed)

- Fresh extraction: `git archive 516ff65 -o <scratch>/base.tar; tar -xf - -C <scratch>/base` (two steps, no pipeline-loss).
- `git -C <scratch>/base apply --check <patch>`: passes.
- Patch applied to scratch base, then `diff -r` (excluding `.godot`, `.DS_Store`, `__pycache__`, `*.import`, `*.uid`, and the two added lab files) against the task's `baseline/` and `source/` staging trees: both produce no differences. Task `baseline/` == base 516ff65; task `source/` == base + the two patch files only. The `*.import`/`*.uid` extras in the task trees are Godot-generated files from their imports, not source edits.
- `git show 516ff65 -- src/race/race_impact_feed.gd` confirms the accepted production change at base: `_event(... segment.from_transform ...)` -> `segment.to_transform`.

## Source verification (patch claims vs production code)

- Real Jolt, committed: `src/race/race_motion_tick.gd:178-183` documents `probe_override` as a lab seam; null -> `RaceMotionProbe.new()` (line 243), real Jolt `cast_motion`/`test_move`. The lab calls `tick(typed, 1)` with no override. `Status.COMMITTED` set at lines 260/278/296/313; single-witness gate via `wall_witnesses`.
- Wall witness frame: `src/race/race_impact_feed.gd:286-288` constructs the wall event with `segment.to_transform`; `_event` line 478 computes `local := frame.affine_inverse() * point`; gating in `_wall_candidates` (lines 235-298) matches REPORT exactly: exactly one witness, `PHASE_TRAVEL`, `segment_index == -1`, `initial_plan`/`resolver_outcome` present, exact `_matching_wall_segment` identity, road-plane normal, velocity cross-checks, nonfinite/degenerate refusals.
- Collision-time vs final yaw frame: `src/race/race_world_physics.gd:186-237` — every segment `from_transform`/`to_transform` is built with `start_transform.basis` (lines 193/203); yaw is installed only at the accepted endpoint after `_hull_overlaps(Transform3D(proposed_transform.basis, cursor))` (lines 232-237). So the lab's expectation (event local in tick-start-basis `to_transform`, distinct from yawed `final_transform`/`accepted_transform`) is the correct production contract. `src/simulation/wall_impact_producer.gd:35-37` states the normative contract ("the tick-start sweep basis at the colliding substep's committed origin"). The REPORT's contract finding (literal from/to yaw difference is unproducible; segment yaw delta is structurally 0) is correct.
- Physics: `project.godot` line 31 `3d/physics_engine="Jolt Physics"`.

## Independent bounded run (mine, not the candidate's)

Pinned engine verified: `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot` prints `4.7.2.stable.official.ed1daf0bf`.

Setup: base 516ff65 archived to scratch, patch applied there (`git apply`). Environment: `TMPDIR`, `XDG_DATA_HOME`, `XDG_CONFIG_HOME`, `XDG_CACHE_HOME` pointed at `work/agents/resume-wall-yaw-review-glm/run/{tmp,data,config,cache}`; `HOME` untouched; `timeout -k 5 300` on both steps; exit status captured directly from `$?` with no pipeline in the capture path.

Commands and results (scratch paths abbreviated to `R=work/agents/resume-wall-yaw-review-glm`):

```
timeout -k 5 300 "$GODOT" --headless --path <abs R>/base --import > R/run/import.log 2>&1 ; rc=$?
  IMPORT_RC=0 ; engine-error grep count: 0
timeout -k 5 300 "$GODOT" --headless --fixed-fps 60 --path <abs R>/base \
  --script res://tools/impact_feed_lab/yaw_wall_contact_frame_lab_entry.gd > R/run/lab.log 2>&1 ; rc=$?
  LAB_RC=0 ; engine-error grep count: 0
  CHECKS_TOTAL=58 CHECKS_FAILED=0
  YAW_WALL_LAB_SUMMARY {"checks":58,"event_faked":false,"failed":0,"pass":true,"physics":"Jolt Physics","production_modified":false,...}
  YAW_WALL_FAIL lines: 0
```

Measured values from my run are bit-identical to REPORT.md's claims: `final_frame_distance_m=0.000420567812398076`, `accepted_frame_distance_m=0.000420567812398076`, `local_to_vs_old_from_distance_m=0.099609375`, `world_roundtrip_to_error_m=0.0`, `segment_from_to_yaw_delta_rad=0.0`, `final_yaw_rad=1.57099632678718` (= start `1.5707963267949` + `2e-4`), `pre_contact_travel_m=0.099609375`, `contact_fraction=0.3984375`, `local_to_vs_proposed_distance_m=0.900210618972778`. This is strong evidence the fixture is deterministic and genuinely reproduced on real Jolt.

## Task log audit

- `out/focused-run.log`: `CHECKS_TOTAL=58 CHECKS_FAILED=0`, `LAB_RC=0`, pinned version banner; private run dir `out/roadstorm-yaw-wall.CtuJsO/` with `status.txt` (`LAB_RC=0`), `import.log`, `lab.log`.
- `out/parity/impact-feed-lab.log`: `IMPACT_FEED_SUMMARY {"cases":10,"checks":111,"failed":0,...}`; `RACE_SIMULATION_IMPACT_SUMMARY` feed-enabled vs disabled with identical `trace_sha256=9d88eded...63e1` and identical body/car/state/telemetry digests; intentional failure controls `rc=1 (expected nonzero)` twice; `IMPACT_FEED_VALIDATION_PASS`. Matches REPORT.
- Exit-status honesty: REPORT discloses the earlier `PIPESTATUS`/rc=1 episodes and re-runs without pipelines. The retained `LAB_RC=0`/`FOCUSED_RC=0` claims are consistent with the logs, and I independently reproduced rc=0 with clean status capture, so the earlier pipeline-loss episode does not taint the evidence.

## Assessment by requested dimension

1. Genuine Jolt committed wall witness: PASS. Real tick, no probe override, COMMITTED status, one PHASE_TRAVEL witness with exact segment identity match; I reproduced it independently.
2. Event collision-time vs final yaw frame: PASS. Event local is exactly `segment.to_transform.affine_inverse() * world` (roundtrip error 0.0); yawed final/accepted mappings measurably differ (`0.0004205678 m`), old `from_transform` mapping fails by `0.099609375 m` (stale origin = pre-contact travel).
3. Numerical tolerances and negative controls: PASS with a margin note. `POINT_EPS=1e-6` against measured 0.0; `CONTRAST_EPS=1e-4` is asserted strictly smaller than the measured final/accepted/old-from distances (4.2x margin on the smallest). Negative controls are contrast-based on the same real event (not mutant-production runs): if production regressed to `from_transform`, `event.local` would equal `old_from_local` and the `> CONTRAST_EPS` checks would fail; the final-pose assertion is shown intentionally false. Sound regression guard; a mutant-run control would be stronger but is not required for the claim made.
4. Test exit/error handling: PASS. Lab exits 0/1 via `get_tree().quit()`; every early-return path follows a failed check, so partial states exit nonzero; runner (task-private) uses `timeout -k 5`, engine-error scan (`ERROR/SCRIPT ERROR/FATAL/USER ERROR/Parse Error/Failed to load script`), and requires `CHECKS_FAILED=0`. A mid-run script error would break the await chain, hit the timeout, and be caught by the error scan.
5. Patch includes reproducible runner: PARTIAL. The patch contains only the lab + SceneTree entry. The runner `run_yaw_wall_contact_frame_lab.sh` is task-private and explicitly NOT in the patch (REPORT admits this). Reproducibility rests on the two documented direct commands (import + `--script`), which I executed successfully. The new lab is also not wired into the repo's `tools/impact_feed_lab/run_impact_feed_lab.sh` or CI, so nothing automated runs it.

## Provenance contradiction (reported, per coordinator instruction)

- Coordinator observation: an orphan shell command wrote `/tmp/parity_base.log`. I did not access `/tmp` or verify this (instructed not to); noted as coordinator observation only.
- Repo-internal corroboration: the task's own `output.log` (lines 1715-1716) shows the candidate attempted `rm -f /tmp/parity_base.log /tmp/parity_src.log /tmp/pb.txt /tmp/ps.txt` and it was auto-rejected, i.e. the candidate itself acted as if such `/tmp` files existed.
- REPORT.md line 3 claims "No `/tmp` output." and line 133 repeats "no /tmp", while REPORT.md line 130 admits the orphaned parity probe ran "with `/tmp` output" and line 211 discusses stray artifacts from it. The blanket header claim contradicts the report's own body and the coordinator observation. The contradiction is real but bounded: the orphan probe is explicitly excluded from evidence, and no parity claim rests on it (REPORT line 130/209; consistent with the instruction that the stopped probe is not evidence). Parity evidence is the bounded `run_impact_feed_lab.sh` run plus the lab's own nonmutation check, both of which I independently reproduced or verified from retained logs.

## Findings summary

- F1 (provenance, disclosed but contradictory): REPORT header "No `/tmp` output" is false as a blanket claim given its own line 130 admission and the coordinator-observed orphan write. Evidence integrity is unaffected because the orphan run is excluded and the load-bearing runs are bounded, logged, and independently reproduced. Recommend correcting the header wording if the report is retained.
- F2 (reproducibility, moderate): runner not included in the tests-only patch; the new lab is not integrated into any repo runner or CI. Anyone applying the patch alone gets the test but no harness; the REPORT's direct commands work (verified).
- F3 (margin, minor): the contrast margin `1e-4` vs `0.0004206 m` is ~4.2x; fixture geometry changes could shrink it below tolerance. Failure mode is a loud fixture failure, not a false pass; acceptable.
- F4 (minor): the "Jolt" check reads the `ProjectSettings` string rather than querying the active physics server. Combined with the real Jolt-only contact geometry and reproducible numbers this is acceptable, but it is not a backend probe.
- F5 (minor): coverage is a single ~2e-4 rad yaw delta on one wall pose; REPORT itself labels this tiny-angle coverage and documents endpoint-overlap refusals at larger angles. No robustness claim beyond that is warranted (none is made).

## Limits

- I ran the focused lab and static/source checks only; I did not re-run the full `run_impact_feed_lab.sh` parity suite myself (its retained log was audited and its numbers cross-check with the REPORT).
- Per instruction, `/tmp` was not accessed; the orphan-probe `/tmp` write is reported solely as a coordinator observation with repo-internal corroboration.
- No Git mutation, no shared-file edits, no subagents; scratch confined to `work/agents/resume-wall-yaw-review-glm/`.

## Verdict

The patch is genuinely tests-only, applies cleanly to base `516ff65`, and its lab passes independently under me (`LAB_RC=0`, `CHECKS_TOTAL=58 CHECKS_FAILED=0`, no engine errors, bit-identical measurements to the REPORT). The fixture proves a real committed Jolt wall impact whose published event local point lives in the tick-start-basis `segment.to_transform` frame and measurably differs from the yawed final/accepted frames and from the stale `from_transform` mapping; the REPORT's contract finding (literal segment from/to yaw difference is unproducible with this adapter) is correct and is honestly disclosed rather than fabricated. Provenance caveats stand: the header-level "No `/tmp` output" claim is contradicted by the report body and by the coordinator-observed orphan write (excluded from evidence), and the runner is not part of the patch. This review verifies the fixture and its evidence only; it makes no release, gameplay-readiness, or full-acceptance claim.
