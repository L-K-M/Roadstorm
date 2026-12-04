# Independent checkpoint review: Roadstorm e1f4a24 (player progression and local paths)

- Reviewer model/provider: **GLM 5.3 through Pi's direct Z.ai route**.
  The coordinator verified the recorded CLI invocation. The private
  original report mislabeled the client and wrapper.
- Candidate: frozen source snapshot
  `work/agents/continuation-20261203/playable-e1f4a24-glm53/source`,
  claimed SHA `e1f4a246860498c53607d8a03d5c570ae966161c`. Verified: the 13
  files under review (career_cup, profile_schema_v2, local_cup, local_lobby,
  race_world, loadout, time_attack_medal_catalog, race_replay,
  race_simulation, drift_style_policy, main_menu, time_attack_race,
  time_attack_medals.json) are byte-identical to `git show e1f4a24:<path>`.
  Baseline: 9415859 (previously reviewed).
- Scope per task: 1f95bff (Career replay/save closure), 7fcd4ac + 5a8467e
  (Engine/Tires physics, Highlands), fb28b4f + e1f4a24 (Local Cup wiring,
  fixed room), 42b2cf6 (Time Attack medals and handling identity), 5db11fb
  (pure style scoring). Read GAME_DESIGN.md (cup/Local Cup/withdrawal
  sections), plan/IMPLEMENTATION.md, and the linked evidence docs
  (j49, j50 core+races, j54 x3, j58).
- Checks ran in my own stage copies under private HOME/XDG/TMPDIR, engine
  `/opt/homebrew/bin/godot` = `4.7.2.stable.official.ed1daf0bf` (pinned,
  verified). No GUI, no network, no git writes, no installs, no subagents.
  Note: the shared repo HEAD moved to 099c76f during the review, so all
  staging was done from the frozen snapshot, never from the shared checkout
  or `git archive HEAD`.

## What I ran and the outcomes

| Check | Result |
| --- | --- |
| `tools/ci/ci.sh --out <scratch> test` (5 checks + exit-code proof) | PASS (5/5; failure-proof OK) |
| `tools/local_cup_lab/validate_local_cup.gd` (imported stage) | 879 checks, 0 failures |
| `tools/local_cup_lab/validate_local_cup_rounds.gd` (real 2-round Coastal Cup, lobby→RaceWorld→lobby) | 49 checks, 0 failures, exit 0 |
| `tools/career_cup_lab/run_validation.sh` (real ProfileSession saves) | 158 checks, 0 failures (incl. career-replay section) |
| `tools/career_race_lab/validate_career_race.gd` (manually staged: project.godot/src/scenes/assets/content) | 74 checks, 0 failures |
| `tools/time_attack_race_lab/validate_time_attack_medals.gd` | 0 failures |
| `tools/time_attack_race_lab/validate_time_attack_race.gd` | 36 checks, 0 failures |
| `tools/loadout_lab/run_validation.py` | PASS, 5 mutants caught, failure probe OK |
| `tools/race_replay_lab/validate_race_replay_lab.gd` + `failure_probe.gd` | 57 checks, 0 failures; probe exits 3 as designed |
| `tools/drift_style_policy_lab/run_validation.sh` | 40 checks, 0 failures |
| Boot smoke at baseline 9415859 (staged via read-only `git archive 9415859`) vs e1f4a24 | Both PASS; identical `4 ObjectDB instances leaked at exit` warning (pre-existing, not this slice) |

Targeted probes beyond the labs:

- `Engine.get_version_info()["string"]` on the pinned binary is exactly
  `4.7.2-stable (official)`, so `TimeAttackMedalCatalog`'s hardcoded
  engine-revision binding matches the runtime identity (my initial suspicion
  of a dead-code catalog was disproven by running it).
- `JSON.stringify({"engine":0,"tires":0,"chassis":0}).sha256_text()` =
  `bf11299e...` = `STOCK_CONFIGURATION_HASH`; sha256 of
  `content/cars/starter/comet.json` = `246e4e65...` = `RECIPE_SHA256`;
  comet revision `0.2.0` + drift RULE_REVISION 1 = `0.2.0-drift.1`. The
  measured-medal identity chain is internally consistent, and the
  handling-identity format equals the 9415859 baseline, so stock records and
  ghosts keep their keys.
- `content/progression/cups.json`: Highlands `1/0/0` (Engine-only,
  representable); Skyline `1/1/1`, Storm Tour `2/1/1` (Chassis present, so
  still gated pending) — matches the guard and the evidence.

## Findings (ranked)

No important findings (correctness, data loss, broken transitions, duplicate
or stale rewards, invalid profile entries, or binding mistakes) in this
slice. Minor items:

1. **Minor, cosmetic (lobby UI)**: while a cup is pending,
   `select_cup()`/`select_course()` refusals leave the OptionButton visually
   on the newly clicked item; `_refresh()` does not re-pin
   `_cup_option`/`_course_option` to the authoritative static selection. The
   refused state is behaviorally correct (start uses `cup_selection`, which
   is unchanged); only the widget display can mislead. Static analysis; not
   reproduced in a GUI (out of scope). `src/presentation/local_lobby.gd`
   (`_refresh`, cup button handlers).
2. **Minor, message accuracy**: `CareerLaunch.preset_physics_status` prints
   `Engine preset (%d/0/0)` whenever no unrepresentable fields remain. A
   future catalog preset with tires>0, chassis=0 would apply real tire
   physics yet be labeled `(.../0/0)`. No current cup has that configuration,
   so today's message is accurate. `src/progression/career_launch.gd`.
3. **Minor, defensive**: `main_menu._on_career_pressed` reads
   `track["completed_event_ids"]` on entries without `status`; the schema
   guarantees that key for legacy 3-key rows, so validated profiles are safe.
4. **Pre-existing, not this slice**: the boot-smoke `4 ObjectDB instances
   leaked at exit` warning is not in `tools/ci/warnings.allow` and is
   reported as an unexpected (non-fatal) warning by `ci.sh test`. It is
   byte-identical at baseline 9415859, so it is not a regression of this
   slice, but it is also not a recorded acceptance.

## Reward/save-closure and binding verification (the asked-for risks)

- **Career replay (1f95bff)**: `_retain_best` archives exactly one best
  completion; `complete()` erases the archive only when a non-legacy replay
  strictly beats it; `_car_earned`/`_completed_cups` accept the archived best
  during an active replay, so earned cars and prerequisites never regress
  mid-replay. Schema v2 accepts the 12-key entry only when the nested archive
  is itself a valid completed/legacy track, refuses event-ID overlap between
  current and archived results, and refuses empty/malformed archives. Old
  event tokens cannot re-apply (`stale-event-id`), duplicate submission is
  idempotent with zero credits, a better replay awards a newly earned car
  exactly once. All exercised by the career-cup lab's `career-replay`
  section (real save/reopen) and the career race lab (menu double-press
  confirm gate, "Confirm replay (keep best ...)"), both green in my stage.
- **Local Cup wiring (fb28b4f, e1f4a24)**: the room freezes roster, stock
  loaners, seed and difficulty; join/leave/course/mode changes are refused
  while pending; each round's immutable event token binds course, and
  identical replays are no-ops while conflicting ones are refused; points
  match actual classifications; no profile writes and no reward eligibility.
  RaceWorld validates the pending event against the session, refuses
  rematch/restart for cup rounds, and returns to the same lobby room with
  cumulative standings. Verified live by the real two-round run (49 checks).
  Input routing: commands are keyed by `cup.slot.N` participants through the
  frozen `LocalRaceControls` lifecycle; host-status/HUD/lab-driver paths were
  correctly generalized from `HUMAN_ID` to the host's cup participant.
- **Engine/Tires (7fcd4ac, 5a8467e)**: stock trajectories are bit-identical
  (caps default INF, blend default 0.35 equals the drift reference);
  per-car drift tuning only diverges when upgraded; replay identity records
  optional upgraded keys only, and mismatched tuning is refused on restore.
  Highlands AI run the declared 1/0/0 preset through the same loadout
  adapter; humans stay stock (no claim of human loadout application).
- **Time Attack medals (42b2cf6)**: measured references bind car, recipe
  sha, course source sha, revisions and engine string; mismatches fall back
  to pending/ineligible without affecting records or ghosts; thresholds use
  the published factors with integer rounding. Personal-record and ghost
  identity keys equal the 9415859 format.

## Intentionally pending registered milestones (not bugs in this slice)

- **Pure style scoring (5db11fb)**: `DriftStylePolicy` is deliberately
  unwired; no race code references it, and evidence j54 registers it as
  awaiting authoritative zone/motion samples, with live credits and exit
  surge open. No false claim in code.
- **Chassis**: refused atomically (Skyline, Storm Tour stay gated); the
  refusal names both unrepresentable fields. Correct per plan.
- **Garage mode for Local Cup**: only Stock loaners exist; the lobby label
  says "Garage unavailable; stock loaners only" — accurate. Design's Garage
  snapshot remains open.
- **Withdrawal**: `LocalCup.withdraw()`/`apply_event_boundary` exist at
  service level (rules-lab covered), but there is no player-facing path
  (Leave is refused during a cup); j50-races registers player-facing
  withdrawal/replacement input as open. The code does not claim more.
- **Device replacement/reconnection, physical pads, learned Roadstormer
  inference** (Classic Only is used), and application of Garage loadouts to
  humans: all open, none claimed by this code.

## Limitations

- Headless only; no visual/audio/hardware judgment (excluded by task).
- The two heavy real-race labs ran while another reviewer executed the same
  labs concurrently on this machine; outcomes were clean regardless, but
  wall-clock timings are not meaningful.
- `ci.sh validate`/`import` subcommands were exercised implicitly (each lab
  imports its own stage; `ci.sh test` copies and imports a scratch project);
  I did not run the full `ci.sh all` doctor/export-prep path, and no export
  smoke (out of scope).
- Cosmetic finding 1 is static analysis only; I did not drive the lobby UI
  graphically to observe the stale dropdown selection.
- I did not re-measure the medal medians (they are pinned to 9415859
  evidence; stock physics equality at e1f4a24 was verified by code reading
  and the drift/replay labs, not by re-timing five laps).

## Verdict

**Pass** for the reviewed slice at exact source e1f4a24: the Career
replay/save closure, Engine/Tires motor application, Local Cup race wiring
with the fixed room, Time Attack medal binding and the pure style policy all
behave as claimed under independent seeded replay/save/transition checks on
the pinned engine. The minor cosmetic items above do not require changes
before merge; the pre-existing boot-smoke leak warning and the unwired style
policy are registered/known states, not defects of this slice.

Scratch artifacts (logs, stage scripts, CI reports):
`work/agents/continuation-20261203/playable-e1f4a24-glm53/scratch/`.
