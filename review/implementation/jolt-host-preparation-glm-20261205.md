Reviewer route: GLM 5.3 Flash through Vibe (`zai-glm-5-3-flash`).

# Independent review: Jolt host preparation source integrity

Reviewer: GLM 5.3 Flash via Vibe (`zai-glm-5-3-flash`).
Date: 2026-12-05.

## Scope and method

Static inspection of the exact on-disk files under
`work/agents/resume-host-preparation-final/source/`, hash verification, diff
against the tracked shared checkout, and comparison with the preserved
evidence in `work/agents/resume-host-preparation-integrity/evidence/`. No
tests were run, no engine was executed, no Git writes, no `HOME`/`CODEX_HOME`
changes, no `/tmp` use, no process signals, no agents, no training. This
report is the only file written.

## Verified hashes (on-disk, exact)

| File | SHA-256 | Expected | Match |
|---|---|---|---|
| `source/src/learning/jolt_training_host.gd` | `afe1d7575072ff5361fc91d3c78070cb52b480b7cdb8d141f27c68e4d8d2e494` | `afe1d7575072ff5361fc91d3c78070cb52b480b7cdb8d141f27c68e4d8d2e494` | yes |
| `source/tools/jolt_host_preparation_lab/validate_jolt_host_preparation.gd` | `c029aed5903948d7631cca0db2a0de1a6d44027d1fcfa4730ab1dc3f4db7dcae` | `c029aed5903948d7631cca0db2a0de1a6d44027d1fcfa4730ab1dc3f4db7dcae` | yes |
| `source/tools/jolt_host_preparation_lab/README.md` | `4b372c395b04192ab331b9c35ce663ba11ac76a15908fe7bb49e018179c438d9` | (coordinator report) | yes |
| `source/tools/jolt_host_preparation_lab/run_validation.sh` | `8d1aa00161c750aa7666924dd784d3e7f5c12c13ba6eb3e2259596d87901952b` | (coordinator report) | yes |

`evidence/after/source-sha256.txt` records byte-identical hashes for the host,
validator, README and runner, so the preserved after-fix run corresponds to
the exact bytes reviewed here.

## Comparison with the shared tracked checkout

- Tracked `src/learning/jolt_training_host.gd` at HEAD (unchanged since
  `789ba7a`, clean worktree) hashes `3464041d7c63f34424c533c8f0501e901eb14eb151fe5db69cfda2cf69b05b6d`.
  The candidate differs by exactly the 140-line preparation-seam delta:
  `_prepare`/`_prepared_positions` state, the `PREPARATION_PLANAR_TOLERANCE_M`
  constant, the optional `p_prepare` parameter threaded through
  `setup`/`start_setup`/`start_reset`, `_run_preparation`, the
  `_validate_placement` planar-anchor block, and cleanup clears. No unrelated
  changes to the tracked host logic are present in the diff.
- `tools/jolt_host_preparation_lab/` does not exist in the shared checkout and
  no branch contains it (`git log --all` empty). The tracked lab is
  `tools/jolt_training_host_lab/` with validator
  `validate_jolt_training_host.gd` (`717c1a411c39133bb8a6d4beb07d76919d4464c5633b4e75d261df72de05b65a`
  in the evidence freeze). The reviewed lab is candidate-only, as documented.

## Findings by requested focus

### Callback ownership and reentrancy

- Identities are captured before the trusted callback
  (`jolt_training_host.gd:278-284`): duplicated `initial_capture`, `progress`,
  `training_id`, `difficulty`, episode id, reset generation, phase.
- Reentrant `shutdown()` from inside preparation is caught by the
  `_operation_is_current` guard immediately after the callback
  (`jolt_training_host.gd:288-289`) and again after every await in
  `_await_placement` (`:421`, `:424`, `:427`) and in both completion paths
  (`:376`, `:394`). The validator exercises this with a callback that calls
  `shutdown()`; the host returns `interrupted`, never becomes READY, and
  leaves no host nodes or backend (validator `:132-143`).
- `_finish_operation` clears `_pending_operation` only when it is the same
  object (`:411-414`), so a cancelled generation cannot clobber a replacement
  generation's pending handle.
- A callback that re-enters `start_setup`/`start_reset` on the same host hits
  the `busy` guard; a callback that swaps `bridge.simulation` is refused with
  `ownership_changed` and the caller's replacement is preserved intact
  (validator `:146-160`). A foreign backend attached by preparation is
  refused with `preparation_backend_attached` and preserved
  (validator `:162-186`).
- No reentrancy gap found in the reviewed paths.

### Episode, phase and finite-state integrity

- The host rejects changed episode id or reset generation
  (`preparation_changed_episode_identity`, `:304-305`), changed phase
  (`:306-307`), and any zero-tick invariant break: difficulty, logical ticks,
  race ticks, episode steps, elapsed ticks, terminal, truncated
  (`:308-310`).
- Per car it rejects non-finite or out-of-range `station_m`/`lateral_m`
  (`:316-319`), non-finite `distance_m`, `car.position_m`, `velocity_m_s`,
  `heading_rad` (`:320-326`), and a car position contradicting the logical
  station/lateral (`:327-328`).
- The validator wires all eight integrity controls to the exact error codes,
  and the codes match the host returns one-for-one (validator `:193-218`).
  Non-finite checks run before the `is_equal_approx` consistency check, so
  NaN cannot slip through as "inconsistent".
- The checks deliberately do not compare distance, progress, gates or
  velocity against pre-callback values, which is what permits the intended
  traffic arrangement (validator comment `:188-191`, README "Bounded
  integrity checks"). Consistent between host, validator and README.

### Refreshed traffic history and cached observation

- After a valid preparation the host replaces the tick-zero sample with
  `bridge._record_traffic()` and rebuilds `bridge._last_observation`
  (`:336-339`). The bridge's `_record_traffic` pops and re-records a same-tick
  snapshot, so the last history entry is the arranged-car sample
  (`race_training_bridge.gd:922-934`).
- The validator's `_prepare_slower_lead` deliberately restores the stale
  pre-arrangement snapshot to model a caller that does not refresh caches,
  then asserts the host refresh repaired both the traffic history and the
  cached observation (`:276-288`). The refresh is load-bearing, not cosmetic.

### Conservative corridor

- The corridor is `width/2 - 1.4 m` per side: `(width - 1.8) * 0.5 - 0.5`
  (`:331-333`), i.e. 0.5 m inside the backend's `width/2 - 0.9 m` legal
  clamp. The error text reads "conservative preparation corridor", matching
  the README. Degenerate narrow frames (`half_width <= 0`) fail closed.
- The `accept-off-line` negative control proves an `off_line_recovery`
  arrangement is refused before any backend or body allocation
  (validator `:105-118`); the runner pins the exact expected failure label.

### Planar placement versus projection

- The enforced predicate is the planar world anchor (x/z origin only)
  against `backend._route_transform(_road_lateral(...), _route_heading(...))`
  at 0.01 m (`:455-488`). `RouteProjection.project` values are recorded only
  as diagnostics inside the mismatch detail; a failed projection is itself an
  error (`preparation_projection_failed`, `:463-465`).
- The 0.01 m tolerance is named `PREPARATION_PLANAR_TOLERANCE_M` in the host
  and `PLANAR_TOLERANCE_M` in the validator, with the cached-chord caveat,
  the station-420 `0.0217927 m` case, the `0.0434505 m` maximum lateral
  discrepancy, and the post-step projection writeback documented in host
  comments (`:62-66`, `:466-476`) and the README ("Planar anchor only").
- Metrics carry `planar_only: true`, `parity_claim: false`,
  `full_parity_claim: false`, `training: false`,
  `transport_integration: false`, and
  `projection_writeback_documented: true` (validator `:543-548`). No parity
  or training claim is made anywhere in the three files.
- The anchor compares origin only; body yaw and height are not asserted. This
  is consistent with the documented planar-anchor scope, and the mismatch
  detail is flagged `planar_only: true`.

### Documented limits

README sections "Planar anchor only", "Conservative corridor", "Bounded
integrity checks", "Trusted callback limits" and "Private execution" match
the code. The trusted-callback non-sandbox disclaimer appears in both the
host (`:285-287` region comment) and the README, and does not overstate
containment.

## Pending-actual-body exact assertion

The instruction was to inspect the exact assertion behind the passing `72/0`
pending-actual-body summary and not to infer that Jolt corrected the
displacement.

- The control starts a prepared setup, then displaces the real pending ego
  hull by 0.25 m via a one-shot `physics_frame` mutation
  (validator `:248-255`), and records `pending_mutation_offset_m: 0.25` in
  metrics (confirmed present in the preserved summary).
- The pass criterion is the exact assertion at `validator:261`:
  `prepared_setup.get("error") == "preparation_planar_mismatch"`, labelled
  "host rejects actual pending body displacement", followed by backend
  detachment and node release checks (`:262-264`). The runner classifies this
  mode as positive: exit 0 with `failed: 0` (`run_validation.sh:145-151`).
- Therefore a passing `72/0` means the host's setup returned
  `preparation_planar_mismatch` and refused the generation. It is evidence of
  host rejection, not of Jolt resolving the displacement. Had Jolt snapped the
  body back, the planar error would have been within tolerance, the host would
  have accepted, and the control would have failed.
- Preserved evidence agrees: `evidence/after/pending-actual-body-summary.json`
  shows `checks: 72, failed: 0, pass: true`; the before-fix run shows the
  same control failing with the displacement check among 17 failures, i.e.
  the old host accepted the displaced body.

## Runner signal cleanup (not approved)

The runner's `stop_on_signal` (`run_validation.sh`) attempts a process-group
kill when `ps -o pgid= -p "$active_pid"` equals `$active_pid`. Under plain
`sh` without job control, the backgrounded `timeout` child shares the
script's process group, so that comparison is normally false and the kill
falls to the single-PID branch, relying on `timeout` to forward the signal to
Godot. The group-kill branch is therefore effectively unreachable as written,
and `active_pid` has a set/wait race window.

Per instruction this item has separate ongoing remediation and this review
does not approve it. It is recorded here only as observed behavior; it does
not affect the reviewed host, validator, or README bytes.

## Discrepancies against the coordinator report

None found. All four hashes in its "After" table match the on-disk candidate
files, its four-mode result table matches the preserved summary JSONs
(95/0 pass, 95/1 and 94/1 expected failures, 72/0 pass), its description of
the host, validator, runner and README changes matches the code, and its
residual-limits section matches the documented limits in the reviewed files.

## Minor observations (no action requested)

- The pending-actual-body control depends on the one-shot mutation landing
  inside the placement window after `last_safe_transform` exists. Different
  frame ordering could produce `placement_not_ready` instead of
  `preparation_planar_mismatch` and fail the control. The coordinator report
  already discloses this timing dependence.
- The corridor check runs only when a preparation callback is supplied; the
  legacy no-preparation path keeps the historical reset placement. Intended
  and documented.

## Verdict

The on-disk candidate files match the expected SHA-256 hashes exactly. The
host preparation seam implements the reviewed integrity controls as
documented, with no reentrancy or ownership gap found in static inspection.
The `72/0` pending-actual-body result means the host returned
`preparation_planar_mismatch` and refused the displaced pending body; it is
not evidence that Jolt corrected the displacement. The candidate source is
consistent with the preserved evidence and with the coordinator report.
The runner signal-cleanup item remains unapproved pending its separate
remediation.

Not verified by execution: no engine run was permitted in this review, so all
behavioral statements above rest on static code inspection plus the
preserved pinned-engine evidence, which corresponds byte-for-byte to the
reviewed files.
