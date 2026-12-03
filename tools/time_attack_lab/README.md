# Time Attack pure rules laboratory

This laboratory validates `src/modes/time_attack_session.gd` against exact
`2e735f4503f82b7657d2bd3d9a3e4f95bc4d3d70`. It creates a fresh minimal private
Godot project under this directory, imports only the owned script and lab, runs
the validator and deliberate failure control, then removes the private cache.
It does not import the shared checkout or use a live `.godot` directory.

Run:

```sh
tools/time_attack_lab/run_validation.sh
```

`ROADSTORM_GODOT` may override the coordinator's pinned editor path. The runner
requires Godot `4.7.2.stable.official.ed1daf0bf` and bounds every engine call to
120 seconds. Exit 0 requires 57 passing checks, no engine errors, failure-probe
exit 3 with one deliberate failed check, and verified private cleanup.

## Component API

```gdscript
var loaded := TimeAttackSession.from_dictionary(config, route_gate_indices, reference)
var session: TimeAttackSession = loaded["session"]
var result := session.consume_tick(crossings, tick_end_us)
var fresh := session.reset()
var changed := session.reconfigure(new_config, new_reference)
var state := session.snapshot()
```

`config` contains exactly `mode`, `car_id`, `configuration`,
`configuration_hash`, `assists`, `course_id`, `course_revision`,
`handling_revision`, and `engine_revision`. `mode` is `time_attack` and
`configuration` is `stock` or `garage`.

`route_gate_indices` is an ordered array of nonnegative physical route gate
indices. The first and last entry are the same finish gate; intermediate gates
are unique. For example `[41, 7, 93, 41]` has timing ordinals 0, 1, 2, 3 and
physical IDs 41, 7, 93, 41. `next_route_ordinal` never aliases a physical ID.

`crossings` is an array of dictionaries or `GateCrossing`-shaped objects with
integer `gate_index` and `crossing_time_us`. Dictionary samples may also carry
integer `motion_kind` (`0` is legal `TRAVEL`) and boolean `forward`. Times are
absolute race microseconds. The finish crossing at the start of a run-up starts
the flying-lap clock at that exact timestamp. Ordered checkpoints and the final
finish then complete the lap. Same-timestamp ordered crossings are legal.

A skipped/out-of-order gate, backward crossing, reset motion, checkpoint before
the start finish, or configuration change invalidates the attempt. `reset()`
clears the active lap and immediately returns to a fresh run-up. Malformed and
non-fatal non-`TRAVEL` samples are reported in `rejected`; `RESET` motion is an
invalidation. Completed and invalid snapshots ignore later ticks until reset.

The stock balanced starter with Standard assists is eligible for standard
medals. When its reference is missing, `medal_status` and any completed
`medal` are `pending`. Other identities receive `ineligible` medal status
and remain eligible for their own records when persistence is connected.
A supplied standard reference must declare
`schema = "roadstorm.time_attack_reference.v1"`, `measured = true`, nonempty
`revision` and `provenance`, positive integer `flying_lap_median_us`, and a
`binding` exactly equal to the session identity. Bronze/Silver/Gold thresholds
are exact integer round-half-up calculations of 1.25/1.12/1.05 times that median.
A lap exactly on a threshold earns that medal; one microsecond above does not.

The component returns `credits = 0`. It has no scene binding, physics, clock
source, persistence, records, ghost transforms/files, network, or reward logic.
The synthetic fixture reference is explicitly not gameplay measurement and is
not a production medal source.
