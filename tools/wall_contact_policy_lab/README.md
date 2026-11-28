# Wall-contact policy laboratory

Focused behaviour laboratory for `src/simulation/wall_contact_policy.gd`, the
provisional pure wall-contact episode policy that decides whether a committed
wall witness enters the cosmetic event stream.

## Scope

The suite drives the real policy API (`new_state`, `make_input`, `evaluate`,
`retire`, `decision_name`, `refusal_name`) through committed-tick streams and
checks decisions, publish flags, event/episode/contact identity, cumulative
counters and state serialization, not merely the `ok` flag:

- an onset at or above `PUBLISH_FLOOR_M_S` publishes exactly one event with a
  nonempty `event_id`, a nonempty `episode_key` and an empty `contact_id`;
- a legal exact-zero onset opens an episode, suppresses and allocates no
  identity;
- a long low-delta run stays inside one episode and never floods the stream:
  the onset plus bounded, spaced slide heartbeats, never more than
  `floor(180 / 30) + 1 = 7` published events;
- the provisional sustained-slide rule (below), including the negative control
  that an exact-zero stream never publishes;
- slide heartbeats and severe repeats share one spacing floor, so an episode
  publishes at most one event per 0.5 s whatever the severity mix;
- a severe repeat publishes only after `MIN_REPEAT_SPACING_TICKS`;
- a no-witness gap longer than `MAX_CONTACT_GAP_TICKS` closes the episode and
  the next qualifying contact opens a new episode with new identity;
- an identical same-tick retry replays the cached decision without advancing
  counters or identity, and a conflicting same-tick input refuses with the
  state left content-identical;
- a nonempty `other_car_id` is a car-car pass-through that leaves wall state
  untouched, and `retire()` advances the scope generation, clears the active
  episode and never reissues identity;
- invalid, nonfinite and out-of-order inputs refuse with a stable code and no
  partial state update.

## The provisional sustained-slide rule

Inside a continuing episode, a witness with `0.0 < severity_m_s <
PUBLISH_FLOOR_M_S` is a tangential-slide witness: a nonzero contact-induced
velocity change too small to clear the onset floor, which is the measured
grind population (94% of measured grind witnesses sit below 0.5 m/s). Such a
witness publishes a bounded, spaced slide event (`publish_slide`) at most once
per `SLIDE_SPACING_TICKS` (30 ticks, the design's 0.5 s per-car effect
cooldown), counted from the episode's last published event or, when the episode
has published nothing, from the episode's first contact tick. A slide
heartbeat therefore never fires inside the first 0.5 s of an episode: a brief
brush publishes nothing, and a sustained grind publishes at most one event per
0.5 s, the same worst case as severe repeats.

Rationale, tied to the design's cosmetic-contact intent
(`docs/GAME_DESIGN.md:57`): one physical contact's repeated notifications must
be coalesced, at most one part detaches per impact with a 0.5-second per-car
effect cooldown, and repeated wall grinding cannot spawn an unlimited stream of
copies. The heartbeat is the bounded representation of an ongoing grind, so a
cosmetic consumer can see the contact continue without the pre-policy flood
(144 events over a 180-tick pressed wall, 94% of them below 0.5 m/s).

A slide event carries the true witness severity, which is below the onset
floor and therefore below the design's 2 m/s loosen threshold, so publishing it
cannot loosen or detach a part by itself. It is a contact-continuation signal,
not damage. Whether the accumulated grind must count toward the design's 8 m/s
accumulated detach remains a product decision that is not written down yet;
this rule deliberately does not decide it.

## Provisional status and limits

- The rule is provisional. It is not M1.8 acceptance and has no cosmetic
  consumer. Every threshold in the policy is a cosmetic heuristic, not a
  physics result.
- Exact zero severity never publishes anything, at onset or while continuing.
  A genuine zero-delta tap stays fully suppressed, exactly as before this rule
  existed. Witnesses at or above the onset floor but below the repeat floor
  keep their previous behaviour as suppressed repeats; only the sub-floor
  nonzero grind population gains the heartbeat.
- Episode continuity is heuristic: there is no persistent wall or contact
  identity in the adapter, so sliding along collinear segments, crossing a
  joint or moving between similar faces can merge or split episodes
  incorrectly. A slide heartbeat inherits that limit.
- The policy cannot see physics. `has_wall_witness`, `severity_m_s` and
  `response_normal` are trusted caller inputs, and the adapter's one-winner
  wall selection per tick leaves a multi-contact tick's race-level event count
  undefined here.
- The lab proves the decision function only. It drives no DriveLab, no
  physics bodies, no pinned Jolt run and no cosmetic consumer, and it makes no
  full M1.8 or M1 acceptance claim.

## Files

| Path | Role |
| --- | --- |
| `validate_wall_contact_policy_lab.gd` | headless `SceneTree` entry point |
| `wall_contact_policy_checks.gd` | cases, assertions and JSON result lines |
| `failure_probe.gd` | deliberate failing-check proof (exit 3) |

## Running

There is no in-tree runner for this laboratory. Run it from a private plain
source archive with the pinned Godot 4.7.2 editor, never from the live
checkout, and never from a shared `.godot/` cache:

```sh
# 1. Stage a private copy: git archive of the desired source sha, then overlay
#    src/simulation/wall_contact_policy.gd and tools/wall_contact_policy_lab/**.
# 2. Import and run with private HOME/TMPDIR/XDG dirs, every engine call
#    serialized on work/agents/coordinator/godot-test.lock and bounded by
#    timeout -k 5.
env HOME=<private> TMPDIR=<private> \
    XDG_CACHE_HOME=<private> XDG_CONFIG_HOME=<private> XDG_DATA_HOME=<private> \
  /usr/bin/lockf -k -w -t 600 work/agents/coordinator/godot-test.lock \
    timeout -k 5 300 godot --headless --path <stage> --import

env HOME=<private> TMPDIR=<private> \
    XDG_CACHE_HOME=<private> XDG_CONFIG_HOME=<private> XDG_DATA_HOME=<private> \
  /usr/bin/lockf -k -w -t 600 work/agents/coordinator/godot-test.lock \
    timeout -k 5 300 godot --headless --fixed-fps 60 --path <stage> \
    --script res://tools/wall_contact_policy_lab/validate_wall_contact_policy_lab.gd

env HOME=<private> TMPDIR=<private> \
    XDG_CACHE_HOME=<private> XDG_CONFIG_HOME=<private> XDG_DATA_HOME=<private> \
  /usr/bin/lockf -k -w -t 600 work/agents/coordinator/godot-test.lock \
    timeout -k 5 300 godot --headless --fixed-fps 60 --path <stage> \
    --script res://tools/wall_contact_policy_lab/failure_probe.gd
```

The validator exits 0 only when every check passed; the failure probe must
exit 3 with `"pass":false`, because a passing probe would mean the lab cannot
detect a failing check.

## Result surface

One `WALL_CONTACT_POLICY_LAB_CASE <json>` line per case, one
`WALL_CONTACT_POLICY_LAB_SUMMARY <json>` line and a `CHECKS_TOTAL`/
`CHECKS_FAILED` pair from the validator, plus
`WALL_CONTACT_POLICY_LAB_FAILURE_PROBE <json>` from the probe. The summary
records per-case check counts, failures and measurements such as
`first_slide_tick`, `slide_events` and `published_events`. The lab is not
referenced by `tools/ci/ci.sh` or any hosted workflow, so local evidence is
the only evidence.
