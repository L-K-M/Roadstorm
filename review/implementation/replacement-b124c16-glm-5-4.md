# Independent checkpoint review: in-race controller replacement (b124c16)

Coordinator's invocation record: GLM 5.4 via Pi (`PI_PROVIDER=zai`).

Reviewer model/provider: `glm-5.4` via `zai` (pi, reasoning high), no child agents.
Candidate: immutable `source/` snapshot labelled b124c16, scoped to the delta from
3108eec. No Git commands were run, so the delta itself was not diffed; the review
covers the named files as they exist in the snapshot.

Files inspected: `src/input/local_race_controls.gd`, `src/presentation/race_world.gd`
(replacement paths), `src/input/input_router.gd` and `src/input/session_lifecycle.gd`
(`replace_device`, `active_human_slots`, `reconnect`), and
`tools/local_race_controls_lab/validate_local_device_replacement.gd`.

## Reproduction (pinned Godot 4.7.2.stable.official.ed1daf0bf)

All runs used a private copy of the snapshot under `/private/tmp/rs-review-b124c16.N9GXhD`
with private absolute `HOME`, `XDG_DATA_HOME`, `XDG_CONFIG_HOME`, `XDG_CACHE_HOME`,
`XDG_STATE_HOME`, `XDG_RUNTIME_DIR` and `TMPDIR`. Each run used
`godot --headless --audio-driver Dummy --fixed-fps 60 --path <private copy> --script res://<script>`.
The import step (`--import`) exited 0 with no script or parse errors.

| Test | Result |
| --- | --- |
| `tools/local_race_controls_lab/validate_local_device_replacement.gd` (48 checks) | pass, `LOCAL_DEVICE_REPLACEMENT_RESULT {"checks":48,"failures":[]}`, exit 0, 8 s |
| `tools/local_race_controls_lab/validate_local_race_controls.gd` (180 checks) | pass, `LOCAL_RACE_CONTROLS_RESULT checks=180 failures=0`, exit 0 |
| `tools/local_cup_lab/validate_local_cup_garage_live.gd` (93 checks, optional) | pass, `LOCAL_CUP_GARAGE_LIVE_SUMMARY {"checks":93,"failures":[]}`, exit 0, 81 s |
| Reviewer probe, 48 checks in the private copy only (not added to the candidate) | pass, exit 0 |

Bounded failures: none of the candidate fixtures failed. The reviewer probe log
prints a Godot `ObjectDB instances leaked at exit` warning (20 instances). The three
candidate logs contain no script errors or errors.

Not run: the 35-check host reconnect fixture and the 34-check withdrawal fixture
(I did not locate the reconnect script within the time box). Everything used
synthetic controller events; no physical controllers, GUI, hot-plug or platform
acceptance was exercised.

## Claims verified by the probe on the real RaceWorld

Three seats: P1 keyboard host, P2 pad index 0, P3 pad index 1.

- Routing index and GUID are distinct. A pad reusing P3's index with a new GUID
  claims P3. A rogue pad on P2's routing index is refused on release and on a
  fresh A press, and P2 keeps its device. The keyboard and P3's recorded original
  cannot claim.
- Authorization: host selects and confirms P3. With the host disconnected, P3 is
  refused while P2 is available, and P2 (lowest available) arms the replacement of
  the host seat. After a fresh A claims the host seat, `host_slot()` stays 0, all
  three seats are active and the race stays paused.
- Fresh A edge: an already-held A returns `waiting`; a release then a press claims.
- Resume is refused while a selection is pending. A held throttle sample is
  refused twice with reason `neutral_required` until a neutral sample arrives.
- Participants and the cup grid are unchanged by a replacement.

Verified by reading only: the cached frame validator is rebuilt once on a
successful claim and at `from_config`, never per tick; focus loss calls
`focus_lost()` and pauses; a reconnect with the same index and GUID cancels a
pending selection; a reconnect with a different GUID is ignored.

## Confirmed issues, ranked

1. Low to medium, `src/presentation/race_world.gd:2568`: the authorizer check in
   `_request_device_replacement` runs only when `active_human_slots()` is non-empty.
   When every human seat is unavailable, a button activation by the disconnected
   host seat reaches confirm and arms pairing (probe: both true). A fresh A on a
   controller and an explicit Resume are still required, so this is a gap in the
   stated host-or-lowest chain, not a way to drive a car.
2. Low, `src/presentation/race_world.gd:2365`: refusal notices read the `error`
   key, but `LocalRaceControls._refuse` returns `message`. A refused offer on a
   pending selection always shows "Replacement refused" and drops the adapter's
   reason. Not exercised at runtime, because the headless run has no connected pads.
3. Low, UX, `src/presentation/race_world.gd:2574`: while a selection is already
   pending, pressing the same seat's Replace button re-enters the confirm state.
   The menu then shows "CONFIRM replacement for disconnected P3" beside the Cancel
   button, and the second press shows "cancel the current replacement selection
   first". The pending selection is kept and pairing still works.

No issue found with authority, participant identity, cup records, camera or car
settings, stale held input, or the validator refresh.

## Verdict

Scoped pass for b124c16 against 3108eec on the named delta: the 48-check
replacement fixture, the 180-check controls fixture and the 93-check Garage Cup
live lab reproduce on the pinned engine in a private environment. Issue 1 is the
only finding that touches the stated authorization chain and is worth a follow-up
before physical pairing is described as host-or-lowest in every state. Physical
controller pairing, hot-plug timing and platform acceptance remain open and are
not assessed here.
