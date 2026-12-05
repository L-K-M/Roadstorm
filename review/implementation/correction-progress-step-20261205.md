# Independent candidate review

Reviewer route: StepFun 5 via Pi, provider stepfun, model step-5.

## Findings

### 1. High: arbitrary `place_on_route()` can make already credited route travel earnable again

**Candidate:** `work/agents/resume-correction-progress/source/src/race/race_jolt_backend.gd:166-178`, `:437-450`

`place_on_route()` moves the physical body and unconditionally rebases `projection_station_s` to the requested station, but leaves `runtime.distance_m` unchanged. Subsequent `TRAVEL` is credited from that new physical cursor.

Concrete open-route scenario:

1. Car has credited `distance_m = 100`.
2. Caller invokes `place_on_route(id, 0.0, 0.0)`.
3. Physical cursor becomes `0`; credited distance remains `100`.
4. Car drives the same 100 m again.
5. `next_distance += swept.travel_station_delta_m` at line 450 produces `distance_m = 200`.

That also increases `RaceTrainingBridge` v1 progress reward, which reads distance delta at `src/learning/race_training_bridge.gd:764-766`, and changes race ranking/progress. Closed routes have the analogous problem, with line 175 choosing an unwrapped branch near credited distance rather than establishing a safe relationship between physical and credited progress.

This is an actual bug under the stated premise that `place_on_route()` is an arbitrary public relocation API. If every production caller is contractually restricted to recovery at credited progress, the exploit is not reachable through normal gameplay, but that restriction is neither enforced nor documented by this method.

### 2. High: default open-course negative grid can enter permanent recovery

**Candidate:** `race_jolt_backend.gd:116`, `:288-297`, `:598-617`; `race_route_motion.gd:163-168`, `:190-195`, `:219-221`

Open-route grid distances are negative by design. With default grid spacing, the pole slot is approximately `-6.5 m` (`race_simulation.gd:52`, `:219-223`). The Jolt route search radius is only 4 m.

Scenario:

1. Open-route car starts with `projection_station_s = runtime.distance_m = -6.5`.
2. Placement clamps the physical pose to route station 0 because `_route_pose_at()` clamps open lookups.
3. First running tick calls `route.project(-6.5, body_at_0)`.
4. The bounded search rejects every segment because the search interval is entirely before station 0.
5. `_recover_invalid_world()` reanchors using `_station_for(distance_m)`, which remains `-6.5` on an open route.
6. Placement again clamps the body to station 0, while runtime and cursor remain `-6.5`.
7. The 12-tick hold expires and the same failed projection/recovery repeats indefinitely.

The car cannot leave the start. This defect also exists in the shared committed implementation, so it is inherited rather than introduced by the candidate, but it remains a correctness blocker for open-course Jolt races.

### 3. Medium: successful placement does not mean the physical cursor matches the placed body

**Candidate:** `race_jolt_backend.gd:166-178`, `:205-210`, `:598-608`

`place_on_route()` sets `projection_station_s` from the requested `station`, not from a projection of the final body transform. However, `_place_initial_or_recovery()` can return success after falling back to `last_safe_transform` at a different location.

Concrete scenario:

1. Last safe pose is at station 8.
2. Recovery requests station 11.
3. The station-11 anchor is blocked.
4. Lines 209-210 restore the station-8 pose and return success.
5. `place_on_route()` still sets the cursor to 11.
6. `_recover_invalid_world()` still sets `runtime.station_m = 11` and starts a 12-tick hold.

Because 8 m is within the 4 m search radius of 11 m, the next `route.project(11, body_at_8)` can succeed. The preflight check at lines 288-289 therefore does not detect the mismatch. During the hold, runtime claims station 11 while the body remains at station 8.

The fallback behavior predates the candidate, but assigning the new physical cursor to the requested station makes the candidate’s physical/credited separation internally inconsistent. A recovery-specific success result needs to distinguish “placed at requested anchor” from “restored previous safe anchor,” and the cursor should derive from the actual accepted pose.

### 4. Medium: a segment ending exactly on a gate plane never earns the gate

**Shared and candidate:** `race_route_motion.gd:317-318`

The crossing condition requires `to_plane < 0.0`. A forward segment from before the gate to exactly on the gate is rejected. On the following tick, `from_plane == 0.0` is also rejected by `from_plane >= 0.0`.

Scenario:

1. Expected gate lies at station 10.
2. Accepted `TRAVEL` ends exactly at the gate plane.
3. No crossing is emitted.
4. Next tick starts on the plane and moves forward.
5. No crossing is emitted then either.

The gate is permanently missed unless the car reverses and crosses again. Collision truncation or deterministic synthetic motion can produce exact endpoints. Existing route tests cross beyond the gate, so they do not cover this boundary.

### 5. Test issues: the original correction lab is stale, and integration coverage misses the risky APIs

- `tools/correction_progress_lab/correction_progress_lab.gd:117-118` still computes distance delta as `projection.station_s - from_station`, ignoring the new `travel_station_delta_m`. It will therefore continue reporting correction credit even when the production fix works.
- The same lab checks for the removed source text `next_distance = swept.projection.station_s` at `:159`, so its source-link assertion also fails against the candidate.
- `tools/correction_progress_lab/backend_probe.gd:62-70` calls `place_on_route(..., 5.0, ...)` and then manually rewrites distance, station, lateral, and participant progress to 5.0. That masks precisely the public-relocation divergence finding 1.
- `tools/route_travel_delta_lab/route_travel_delta_lab.gd:40-41` explicitly does not execute the backend or scoring. It covers signed travel, corrections, rejected sweeps, and closed seams, but not negative open grids, recovery fallback, holds, external relocation, exact gate endpoints, or public relocation.
- No examined test asserts that `projection_station_s` equals the projection of the actual final body after successful placement/recovery.

## inspected behavior that is not a bug

- Ordinary external body relocation within projection bounds is not directly credited: `sweep()` projects the first segment’s start before calculating travel delta (`race_route_motion.gd:295-307`).
- Refused sweeps do not publish partial travel credit. `travel_station_delta_m` is assigned only after the complete sweep succeeds at `:346-347`, and the backend requires `swept.get_ok()` at `race_jolt_backend.gd:448`.
- Closed-loop negative grid stations and seam travel appear branch-continuous in the synthetic path inspected.
- Recovery ticks explicitly suppress crossings and credit at `race_jolt_backend.gd:443-447`.

No files were edited and no commands were run.
