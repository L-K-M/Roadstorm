# J24 shared-world motion/contacts tick slice

Date: 2026-12-03. Frozen base: `fdaf315273594c1e172b79e0347a5b30030e7a06`.
Actual route: Pi, StepFun 5 Preview. No subagents, additional model calls, Git
mutations, branches, worktrees, clones or desktop operations were used.

This is a production typed component and real-Jolt laboratory slice. It does
not integrate `RaceSimulation` or `RaceWorld`, change the default race backend,
own a motor, advance progression, or make a race/gameplay/release acceptance
claim.

## Delivered overlay

Implementation is under
`work/agents/continuation-20261203/j24-pair-tick/overlay/`:

- `src/race/race_motion_tick.gd`: transactional shared tick coordinator.
- `src/race/race_motion_probe.gd`: static-only per-car Jolt resolver probe.
- `src/race/race_world_physics.gd`: additive explicit-transform phase planner
  and multi-phase commit API.
- `tools/race_motion_tick_lab/`: pinned headless Jolt cases, failure control,
  bounded runner and README.
- This evidence record.

No file in the shared checkout was modified. The validation source tree is a
private `git archive` of the exact frozen commit with this overlay copied in.

## Component contract

`RaceMotionTick.CarInput` accepts each active car's `CharacterBody3D`, typed
`BoxShape3D`, captured tick-start world transform, stable ID, mass, start and
proposed headings, motor-proposed world transform and velocity, contact-enabled
flag and respawn-immunity flag. Inactive records are counted and left untouched.
Respawn immunity maps to the resolver's `contact_enabled = false` contract.

The tick canonicalizes active IDs, validates that bodies still match their
captured tick-start poses, requires engine `collision_mask == 0`, and requires
racer layers to be disjoint from the explicit static mask. It then:

1. Plans every proposed transform against the static world without moving a
   body. Blocked travel and wall witnesses come from those typed plans.
2. Removes only the into-wall velocity component reported by those plans.
3. Calls `CarCarResolver.resolve()` exactly once for the nonempty shared
   snapshot, with `RaceMotionProbe` supplying reusable static-only per-car
   rechecks from explicit simulated transforms.
4. Treats any failed resolver query as a fault. The resolver fails that query
   closed, and the tick refuses the whole transaction before commit.
5. Replans a bounded static-safe path to each resolver travel endpoint, then a
   separate correction phase. Travel and correction are published separately.
6. Commits each body once in stable ID order through
   `RaceWorldPhysics.Session.commit_plans()`. Every segment uses explicit
   bounded displacement. A failed commit or published-pose mismatch rolls all
   bodies back to their captured starts.

`Result` publishes committed cars in stable order, final world transforms and
velocities, initial/final typed plans, ordered `TravelSegment` records, accepted
travel and correction vectors, typed `WallWitness` and `PairWitness` records,
resolver diagnostics, probe calls/faults and prediction/commit discrepancy.
Body velocity is not integrated or written; the caller commits the published
velocity to its own state.

### Additive RaceWorldPhysics phase API

The existing one-plan `Session` API could not commit travel and correction as
one body write while also installing a final yaw without a provisional pose.
Two additive methods were therefore required:

- `plan_from(from, proposed_transform)` performs the same nonmutating one-shot
  plan as `query()`, but accepts an explicit endpoint basis.
- `commit_plans(plans)` validates a contiguous plan chain and commits it in one
  authoritative call, installing each phase basis at its boundary and rolling
  back to the captured start on prediction/commit discrepancy.

`CommitResult.wall_contacts` adds ordered contacted segments while retaining
the existing scalar wall fields. Existing `plan()`/`commit()` behavior is
preserved and covered by the prior motion laboratory.

## Validation isolation

Paths used for the final run:

```sh
ROOT=/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm
J="$ROOT/work/agents/continuation-20261203/j24-pair-tick"
GODOT="$ROOT/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"
mkdir -p "$J"/{overlay/src/race,overlay/tools/race_motion_tick_lab,scratch,cache,artifacts,logs,private-tmp}
git archive --format=tar fdaf315273594c1e172b79e0347a5b30030e7a06 \
  | tar -xf - -C "$J/scratch"
cp "$J/overlay/src/race/"*.gd "$J/scratch/src/race/"
cp -R "$J/overlay/tools/race_motion_tick_lab" "$J/scratch/tools/"
cd "$J/scratch"
GODOT_BIN="$GODOT" J24_PRIVATE_DIR="$J/runtime-final" \
  timeout 900 tools/race_motion_tick_lab/run_validation.sh
```

Pinned engine:

```text
Godot v4.7.2.stable.official.ed1daf0bf
SHA-256 c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf
physics/3d/physics_engine = Jolt Physics
```

The runner uses private HOME, TMPDIR, XDG data/config/cache and lock paths,
checks the exact engine version, bounds every engine call, gates engine errors,
requires the passing summary, requires the deliberate failure control to exit
nonzero with `pass:false`, and runs the canonical project scan.

## Final checks

`logs/validation-final.log`, exit 0:

```text
RACE_MOTION_TICK_CASE {"failed":0,"id":"simultaneous_two_car","measurements":{"pair_count":1,"segments":2}}
RACE_MOTION_TICK_CASE {"failed":0,"id":"wall_closure","measurements":{"front_x":0.0983287021517754,"wall_witnesses":1}}
RACE_MOTION_TICK_CASE {"failed":0,"id":"immunity_and_inactive","measurements":{}}
RACE_MOTION_TICK_CASE {"failed":0,"id":"permutation","measurements":{"fingerprint":"7a8c2b08755563f3"}}
RACE_MOTION_TICK_CASE {"failed":0,"id":"correction_exclusion","measurements":{"correction_m":[0.0,0.0,0.5]}}
RACE_MOTION_TICK_CASE {"failed":0,"id":"orientation_phase","measurements":{}}
RACE_MOTION_TICK_CASE {"failed":0,"id":"transactional_refusal","measurements":{"probe_calls":6,"probe_faults":6}}
RACE_MOTION_TICK_CASE {"failed":0,"id":"bounded_refusal","measurements":{}}
RACE_MOTION_TICK_CASE {"failed":0,"id":"eight_car_wall_chain","measurements":{"cars":8,"pairs":5,"probe_calls":13,"segments":32,"walls":1}}
RACE_MOTION_TICK_CASE {"failed":0,"id":"eight_car_cross_pile","measurements":{"correction_saturated":true,"fallback":"none","pairs":19}}
RACE_MOTION_TICK_SUMMARY {"cases":10,"checks":442,"engine":"4.7.2-stable (official)","failed":0,"pass":true,"performance_claim":false,"physics":"Jolt Physics","race_integration":false,"schema":"roadstorm.race_motion_tick_lab.summary.v1"}
RACE_MOTION_TICK_FAILURE_CONTROL rc=1 (expected nonzero)
[ci-scan] summary files=2184 scripts=393 scenes=16 resources=0 fails=0 warns=0
[ci-scan] RESULT: PASS (0 warning(s))
RACE_MOTION_TICK_VALIDATION_PASS private=/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/continuation-20261203/j24-pair-tick/runtime-final
```

The deliberate failing-case control reported:

```text
RACE_MOTION_TICK_SUMMARY {"cases":10,"checks":470,"engine":"4.7.2-stable (official)","failed":28,"pass":false,"performance_claim":false,"physics":"Jolt Physics","race_integration":false,"schema":"roadstorm.race_motion_tick_lab.summary.v1"}
```

Prior static-world motion regression on the final overlay,
`logs/motion-regression-final.log`, exit 0:

```sh
GODOT_BIN="$GODOT" J24_CACHE_DIR="$J/cache" J24_TMP_DIR="$J/private-tmp/tmp" \
  timeout 900 tools/race_backend_lab/run_validation.sh
```

```text
SLICE_SUMMARY {"cases":7,"checks":58,"failed":0,"pass":true,"slice":"j24-static-world-motion"}
[ci-scan] summary files=2184 scripts=393 scenes=16 resources=0 fails=0 warns=0
[ci-scan] RESULT: PASS (0 warning(s))
```

Existing resolver regression on this frozen source plus overlay,
`logs/car-car-regression.log`, exit 0:

```sh
ROADSTORM_GODOT="$GODOT" ROADSTORM_GODOT_LOCK="$J/runtime/car-car.lock" \
ROADSTORM_STAGE_DIR="$J/runtime/car-car-stage" \
  timeout 900 tools/car_car_resolver_lab/run_car_car_resolver_lab.sh \
  --timeout 300 --outer-timeout 900
```

```text
CAR_CAR_RESOLVER_LAB_SUMMARY {"cases":16,"checks":56275,"checks_failed":0,"cross_platform_determinism":false,"engine":"4.7.2-stable (official)","failed_cases":0,"full_m1_8_acceptance":false,"m4_4_acceptance":false,"motor":"laboratory bounded-acceleration target follower, not ArcadeMotor","pass":true,"physics_engine":"Jolt Physics","race_integration":false,"resolver_schema":"roadstorm.car_car_resolver.v1","schema":"roadstorm.car_car_resolver_lab.summary.v1","world_probes":["analytic_planes","pinned_jolt_static_slabs"]}
CHECKS_TOTAL=56275 CHECKS_FAILED=0
[run-car-car-resolver] PASS
```

No timing benchmark or p99 measurement was run. Contact, segment and probe
counts above are correctness diagnostics, not performance evidence.

## Final source hashes

```text
3eeb8314ca377bf70bc17d796f4eee42e3985c729e8cee9722958a6a9a348c4e  src/race/race_motion_tick.gd
d233e946c84638bfd57c2529de5ed9477460324d80dff3f604fc4aa99dc25599  src/race/race_motion_probe.gd
35811fd6b828f699a7af38878dcf19be873c4344e321eb0462ebeac48302230a  src/race/race_world_physics.gd
96d87f3abde679f7c4b8f8b4b5f456fdf6cc30aba7f640e9805a8d99f894aa96  tools/race_motion_tick_lab/README.md
ac9850f3e8c2423466658b865de58c0141ed85a3e3aa6747abe8edb328006be7  tools/race_motion_tick_lab/race_motion_tick_lab.gd
111a6bfdbbbc70e6e66183b186f6c88b28260616f4a35bd8961159e95be77dc2  tools/race_motion_tick_lab/race_motion_tick_lab_entry.gd
2b648a56e9c89d4b9397af02222485a6bb5b2ab0759f676b91a1f75857f5a7bf  tools/race_motion_tick_lab/run_validation.sh
```

## Limits

- `CarCarResolver` publishes accepted travel and correction endpoints, not its
  internal piecewise integration path. This coordinator replans a bounded
  static-safe path to the published travel endpoint. The ordered segments are
  the path actually committed, not a claim to reproduce resolver-internal
  intermediate vertices.
- Translation sweeps retain each phase's start hull basis. Final orientation is
  overlap-checked, but intermediate yaw is not continuously swept. This is the
  existing RaceWorldPhysics limitation.
- Wall witnesses use the existing bounded local `test_move` recovery, not a
  general contact manifold.
- The explicit static mask and zero engine racer mask are caller contracts.
  Respawn immunity deliberately permits car overlap while static-world motion
  remains active.
- The correction-only case reaches the resolver's 0.5 m total cap with residual
  overlap. Safe recovery remains the coordinator's responsibility.
- The failing-probe case exercises transactional refusal before commit. The
  implementation rolls back all bodies on a later commit failure, but the lab
  does not fault-inject a failure after an earlier car has already committed.
- Validation is headless Jolt on this macOS host. It does not prove Windows or
  Linux behavior, rendered/interactive play, cross-platform determinism, frame
  pacing, the 4 ms p99 race budget, race acceptance or release readiness.

## Coordinator integration

The coordinator reproduced all 442 assertions, the deliberate exit-1
control and a clean resource scan on the scoped overlay over `300863d`.
The runner uses isolated cache directories outside the source tree.

Both eight-car stress fixtures completed. The pair solver still publishes
a final displacement. The slice recomputes a bounded static-safe path to
that endpoint, and the published travel records describe the path actually
written to each body. The production backend needs to verify that the
committed paths preserve the resolver's pair-contact timing as well as
the endpoint. J18 endurance, integrated tick performance and learning
parity remain open.
