# Coordinated car-car contact resolver laboratory (J23)

Laboratory for `src/simulation/car_car_resolver.gd`, the backend-agnostic
resolver described in docs/TECHNICAL_DESIGN.md "Movement and contacts":
a shared tick-start snapshot, relative swept hulls, bounded mass-weighted
response in a stable order, capped positional correction with a static-world
recheck, and paired `ImpactEvent`s through the existing
`CarCarImpactProducer`.

## What the resolver does each tick

1. Canonicalizes participants by ID and copies them. It never writes an input.
2. Sweeps every enabled pair with an exact relative separating-axis test from
   the shared tick-start poses (tick-start headings, as `MotorBodyAdapter`
   does). A vertical interval keeps cars on different levels apart. Normals
   are always road-plane vectors. A pair that faces its neighbour across a gap
   of at most `speculative_margin_m` (0.1 m) becomes a speculative contact. It
   may close the gap but not cross it, so a pile-up impulse reaches a bunched
   car in the same tick.
3. Solves velocities with sequential impulses and accumulated clamping. It
   uses capped restitution (0.15, at most 2 m/s separation), Coulomb friction
   (0.3) and a per-iteration velocity-change cap (25 m/s). It runs at most
   four iterations, alternating physical order and its reverse. Cars a contact
   pushes toward a barrier get speculative wall constraints from the probe.
4. If inward velocity remains above 0.01 m/s, it is removed and the result
   reports `velocity_saturated`. This uses at most 16 arithmetic-only plastic
   sweeps. As a last resort the island collapses to a momentum-preserving
   common velocity. A collinear island collapses only its shared normal
   component, so squeezed or stacked cars are not glued together.
5. Moves each responding car along its proposed path to its earliest contact
   time. For the rest of the tick it moves with its post-contact velocity.
   Every resolver move uses a bounded two-cast slide against the static world.
6. Corrects remaining overlap in at most two passes, split by inverse mass:
   at most 0.25 m per pass and 0.5 m per tick. Each move is rechecked against
   the world. A car the world blocks is immovable in later passes, and
   residual overlap above 0.1 m sets `needs_recovery`.
7. Removes inward velocity left by world clamps or late overlaps. World-locked
   cars are treated as immovable here.

Contacts are processed in physical order: contact time, then contact point,
then the pair's centre bounds. Every per-pair formula is written so swapping
the roles negates the normal exactly. Results are therefore independent of
input order and of which label sorts first. The four budget values (4
iterations, 2 passes, 0.25 m, 0.5 m) are hard ceilings. A `Config` may lower
them, never raise them.

The resolver owns no clock, RNG, node or physics body. `CarContactWorldProbe`
is the only static-world seam. It is a global script so the canonical
resource scan can reload it without retaining the resolver's nested classes:

- `AnalyticWallProbe` stands in for a kinematic route-local backend.
- `JoltWallProbe` uses `cast_motion()` and `get_rest_info()` against pinned
  Jolt static slabs.

A probe must block only motion that approaches a surface. Parallel or
separating motion from a touching pose is clear.

## Cases

| Case | What it proves |
| --- | --- |
| `rear_end`, `rear_end_mass_weighted` | Swept contact time, exact mass-weighted impulse, capped restitution, front/rear regions, epochs on recontact |
| `side_swipe` | Lateral normal, Coulomb-bounded speed loss, right/left regions, one record pair for a grinding contact |
| `offset_aligned`, `offset_yawed` | Shared-face midpoint; corner contact point, bounded friction deflection |
| `three_car_pileup` | Impulse propagates to the leading car; only adjacent pairs touch |
| `four_car_squeeze` | Four abreast in a 7.4 m corridor pushed into one barrier; no wall penetration, overlap within slop, distinct forward speeds |
| `four_car_squeeze_jolt` | The same squeeze against real Jolt slabs; within 5 cm of the analytic outcome |
| `separated_controls` | Parallel gap, time-separated crossing (with a frozen-rival false positive as discriminator), overpass, reset immunity, diverging touch, maximum-speed near miss: bit-identical untouched outputs and no events |
| `max_speed_head_on_offset` | 130 m/s closing: longitudinal normal where an endpoint test would pick the 0.3 m lateral axis; no pass-through |
| `max_speed_t_bone` | 65 m/s side impact; no pass-through |
| `world_recheck_clamps` | Remainder clamp when the wall probe cannot see the barrier; correction clamp with the partner taking the rest; a pressed car keeps sliding |
| `saturation_and_caps` | 0.25/0.5 m caps and recovery flag on a 1.2 m spawn overlap; forced plastic fallback; island fallback |
| `refusals_and_purity` | Stable refusals, no partial output, input nonmutation, faulty probe treated as blocked, producer refuses a disagreeing committed state, injective epoch IDs |
| `resolver_cost` | Eight-car pack for 300 ticks; informational wall time only |
| `source_contract` | No physics server, node, clock or RNG in the resolver; design defaults |

Every scenario case runs five variants:

- canonical;
- reversed input order;
- reversed labels, so the canonical order is reversed;
- reversed labels with reversed input;
- a fresh world.

Full digests must match byte for byte across canonical, reversed-input and
fresh-world runs. These digests cover IDs, every resolver output, every event
and the ledger contents. Label-free physical digests must match across all
five runs. That digest canonicalizes only the sign of zero, because the
producer's negated normal for the second perspective flips that bit. Per-tick
invariants include finite outputs, unchanged Y, Y velocity and heading,
correction caps, and no residual inward velocity. Momentum conservation is
checked where no static world acted. Overlap and wall clearance are
recomputed independently by vertex projection. Paired records must have
severity equal to each car's committed velocity change.

## Running

```sh
tools/car_car_resolver_lab/run_car_car_resolver_lab.sh --help
tools/car_car_resolver_lab/run_car_car_resolver_lab.sh \
    --project <snapshot> --stage-dir <scratch> --lock <lock-file>
```

The runner stages a private plain-source copy and gives the engine private
`HOME`, `TMPDIR` and XDG directories. It verifies the pinned engine, imports,
then runs the validator and `failure_probe.gd` under a lock and outer timeout.
Exit 0 requires all of the following:

- the validator printed `"pass":true` with `CHECKS_FAILED=0`;
- no engine error lines appeared;
- the failure probe exited nonzero with `"pass":false`.

The probe compares the physical digest of a pile-up against the same pile-up
with one car one kilogram heavier, and must fail. The engine's own exit code
is not trusted on its own: a GDScript parse error in the driver exited 0
during development.

## Limits

- The motor is a laboratory bounded-acceleration follower, not `ArcadeMotor`.
- Barriers are straight vertical planes or slabs on flat ground.
- This is not race integration (J24), not M1.8, M4.4 or M1 acceptance, and
  not a cross-platform determinism claim.
- Corner contacts classify their region in the committed end-of-tick frame,
  as TECHNICAL_DESIGN requires. A striking corner can therefore read as
  `left`/`right` instead of `front`.
- A car with several contacts in one tick reports its total resolver velocity
  change in each of its records.
- A pressed four-car squeeze reports `velocity_saturated` on most ticks. The
  bounded plastic sweeps resolve it, and an M1 budget decision may revisit
  this.
- Timing is GDScript wall time on a shared host and is not gated.
