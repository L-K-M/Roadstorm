# Independent checkpoint review: a76cb1d (runtime since 95075da)

Candidate: `a76cb1d` (this immutable source snapshot). Base: `95075da`
(commit recorded in docs/evidence/playable-95075da-checkpoint-20261204.md). Scope: runtime
changes since 95075da (all-six drift style, Stormpeak turbine scenic animation,
Alpine QOA theme selection, deferred Local Cup host authority).

Reviewer: Command Code assistant (provider/model not exposed by this CLI session;
recorded per prior checkpoint convention as Reflection Beam Contributor).
Date (UTC): 2026-12-04T03:44:58Z
Engine: Godot 4.7.2.stable.official.ed1daf0bf (pinned), macOS ARM64, headless.

## Checks run (immutable source, private scratch cache)

- `godot --headless --path . --script res://tools/drift_style_policy_lab/validate_drift_style_policy.gd` -> PASS, 40/40
- `godot --headless --path . --script res://tools/riviera_style_lab/validate.gd` -> PASS, 211/211
- `godot --headless --path . --script res://tools/course_drift_zones_lab/validate_five_courses.gd` -> PASS, 318/318
- `godot --headless --path . --script res://tools/music_lab/scores/validate_theme_selection.gd` -> PASS, 14/14 (Alpine selects QOA theme, Riviera keeps race theme; loop_end matches 60 s manifest)
- `godot --headless --path . --script res://tools/stormpeak_landmarks_lab/validate_stormpeak_turbine_animation.gd` -> PASS, 26/26 (3 rotors, 5 s period, phase returns after 300 updates, 90.683 m clearance, 0 new collision bodies)
- `godot --headless --path . --script res://tools/stormpeak_landmarks_lab/validate_stormpeak_landmarks_lab.gd` -> PASS, 52/52
- `godot --headless --path . --script res://tools/metro_landmarks_lab/validate_metro_landmarks_lab.gd` -> PASS, 42/42
- `godot --headless --path . --script res://tools/alpine_landmarks_lab/validate_alpine_landmarks_lab.gd` -> PASS, 26/26
- `godot --headless --path . --script res://tools/local_cup_lab/validate_local_cup_deferred_host.gd` -> PASS, 35/35 (last connected host waits with no eligible survivor; P3 keeps device/seat; authority transfers on reconnect; race stays paused/live; frozen grid unchanged)
- `godot --headless --path . --script res://tools/race_world_audio_lab/validate_race_world_audio.gd` -> PASS, 125/125

## Source behavior reviewed

- RaceWorld (`src/presentation/race_world.gd`): single `_scenic_animation_owner: Node3D` bound during course landmark construction; `paused` setter propagates to it via `set_scenic_paused`. Alpine (`alpine_cable_car_animation.gd`) and Stormpeak (`stormpeak_turbine_animation.gd`) both implement `set_scenic_paused`; Alpine uses `_paused`, Stormpeak uses `paused`. Animation is visual-only; no collision bodies/shapes added.
- Style scoring (`src/race/race_simulation.gd:796`): requires kinematic backend (`jolt_backend == null`), non-empty matching zones, GRID phase, and human participant; only mutates `style_state`/recovery generation, never motor trajectory or station. `_award_solo_finish` reads `style_points` after a classified finish; DNF/abandon paths do not convert style to credits.
- Alpine theme (`race_world.gd:723`): selects `ALPINE_THEME_PATH` only for `course.alpine_switchback`, otherwise Riviera theme; loop_end derived from decoded stream length, not QOA byte size. Candidate-exclusion check confirms QOA import and 60 s manifest loop.
- Deferred host (`race_world.gd` withdrawal/reconnect paths and session lifecycle): retired host waits with no eligible survivor; disconnected P3 retains device/seat and is not retired or withdrawn in RaceState; authority transfers on reconnect; attempt stays live/paused; frozen cup grid unchanged.

## Findings

No blocking or major defects found in the scoped runtime behavior. Minor/observational notes:

1. Alpine cable-car animation `advance()` does not itself check `_paused`; reliance is on `_process` guarding `advance(delta)`. Direct lab callers can still advance while paused. Non-blocking (visual only), but the pause contract is enforced only at the process boundary.
2. `_scenic_animation_owner` is assigned only when `landmarks["root"] != null`; if a course has no landmark root the owner stays null and pause propagation is a no-op. Consistent with current courses, all of which attach landmarks.
3. `_begin_attempt` sets `paused = false` while already false on first attempt, so the scenic owner's initial paused state is not re-pushed; both owners default to unpaused, so no mismatch observed. Rematch path sets paused true -> false and propagates correctly.

## Verdict

Scoped verdict: **pass** for the runtime behavior added since 95075da (all-six kinematic drift style, shared scenic animation pause/clearance, Alpine QOA selection, deferred host authority), with the minor notes above.

Not verified (unchanged from prior checkpoint; cannot be inferred from this review): larger cinematic feel, Jolt full performance, public provenance, audible listening, actual controllers, whole-game acceptance, target-OS launches.

## Artifacts

- Private logs: this review's Godot output captured under the session scratchpad only; no files added to the source tree.
- No implementation edits were made.
