# Scoped checkpoint review: 1ac84ce (in-race controller replacement)

Coordinator's invocation record: GLM 5.4 via Pi (`PI_PROVIDER=zai`).

Scope: `src/presentation/race_world.gd` and `src/input/local_race_controls.gd`, with
`InputRouter.replace_device`, `PlayerRoster.replace_device` and
`SessionLifecycle.replace_device/active_human_slots` read as dependencies.
No Git, GUI, child agents or other reports were used. All engine runs used
private scratch copies (`run/a`, `run/b` under this agent directory, deleted
after review) with private HOME and XDG directories. The candidate snapshot
was not modified.

## Candidate and engine

- Candidate: directory `source`, stated as 1ac84ce. Commit id not independently
  verified (Git use was prohibited); content fingerprints instead:
  - race_world.gd sha256 6e41a19cef0f9103...
  - local_race_controls.gd sha256 b0fc7b359cdd3adc...
  - validate_local_device_replacement.gd sha256 faaf65fb49289b1f...
  - validate_all_race_worlds.gd sha256 376b549ea3a50367...
- Engine: /opt/homebrew/bin/godot = 4.7.2.stable.official.ed1daf0bf (matches the pin).
  Binary sha256 c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf
  (not compared against a pin record in this review).
- Flags: `--headless --audio-driver Dummy --fixed-fps 60 --script ...` after
  `--headless --import` (import exit 0, no script errors).

## Tests run

| Test | Result | Exit |
| --- | --- | --- |
| tools/riviera_style_lab/validate_all_race_worlds.gd | ALL_STYLE_RACE_WORLDS checks=54 failures=[] | 0 |
| tools/local_race_controls_lab/validate_local_device_replacement.gd | LOCAL_DEVICE_REPLACEMENT_RESULT checks=57 failures=[] | 0 |
| Review probe (scratch only, 3 all-pad seats, not in candidate) | PROBE_RESULT checks=39, 1 failure, see note 3 | 1 |

Test A prints "WARNING: 20 ObjectDB instances were leaked at exit". Not
attributed to this change; not investigated further.

## Previous issues, verified independently

1. Solo null access: every replacement and local-menu path in race_world.gd
   is gated on `_local_controls != null` (`_rebuild_buttons`, `_input`,
   `_unhandled_input`, `toggle_pause`, `_apply_local_pause`). Confirmed by
   54/54: six circuits each start, show the ordinary solo menu, pause with
   the ordinary pause menu, no replacement label, and close through
   `return_to_menu()` to the real main menu.
2. Duplicate Replace on an armed seat: `_rebuild_buttons` emits either the
   single "Cancel controller replacement (B)" button or the per-seat Replace
   buttons, never both (`pending_replacement_slot() != -1` branch). Covered by
   57/57 and by the probe (exactly one Cancel, no Replace or CONFIRM, in both
   the one-authorizer and the all-disconnected armed states). A stale
   `replace_device_N` action on an armed seat is refused.
3. Authorization bypass when all seats disconnect: `_request_device_replacement`
   admits `actor_slot == -1` only when `active_human_slots()` is empty, and
   otherwise requires the host if active, else `active[0]` (lowest slot, since
   the lifecycle builds the list in slot order). Probe confirmed with pads in
   slots 0, 1, 2: disconnected host refused; seat 2 refused while seat 1 is
   lowest; seat 1 cannot complete with seat 2; actor -1 refused while seats
   are connected; when every seat is disconnected seats 0 and 2 are refused and
   only the menu path confirms and arms. The confirm is bound to the authorizer:
   if that authorizer disconnects, the next authorizer must confirm again.
4. Focused GUI button consuming A: A and B for replacement are handled in
   `_input` (runs before GUI input in the engine's input order) and marked
   handled. Reads correct. Two limits: (a) `_handle_device_replacement_input`
   requires `Input.get_connected_joypads().has(device)`, so no headless run
   (including the shipped 57-check test, which calls
   `offer_replacement_button` directly) exercises this path; (b) on this
   engine and project `ui_accept` is Enter, Kp Enter, Space only (probe
   output), so a focused Button could not have consumed gamepad A through
   `ui_accept` here anyway. The reorder is defensive, not reproducible.

## Other verified behavior

- Reused GUID: same routing index with a new GUID claims only the selected
  seat; the original pad of another disconnected seat is refused; nothing is
  offerable without a selection. Roster host, slot settings, participant and
  camera are preserved (57/57).
- Press/release: held A, then release, then fresh press is required; B cannot
  claim; B or Cancel clears; original-controller reconnect cancels a pending
  selection; replacement never auto-resumes and Start/P resume is blocked
  while armed.
- Records and neutral sample: `_fresh_neutral_slots` is set for the replaced
  seat, the frame validator is rebuilt for all owners, the claiming A sample
  stays unauthorized and the seat drives only after a neutral frame.

## Ranked findings

No confirmed correctness, security or data-loss issue in the scoped change.

1. Low, informational: the adapter has no change notification, so the scene's
   button list is refreshed only by its caller. The one production caller
   (`_handle_device_replacement_input`) calls `_apply_local_pause()` on
   success. The probe's direct adapter call left a stale Cancel button, which
   is the single probe failure and not a production path. Likewise the
   `selection_stale` refusal updates the notice without rebuilding buttons,
   but the reconnect path cancels and rebuilds first.
2. Low: B from any connected pad, including a non-authorizer's or an unowned
   pad, cancels an armed selection. Matches the stated "B or Cancel" rule;
   nuisance only, no seat can be claimed this way.
3. Low, by design: the replacement device receives the default preset for its
   kind; a custom binding preset of the replaced device is not carried over.
   Slot settings are preserved. Documented in `InputRouter.replace_device`.

## Not verified

Physical controllers, hot-plug timing, the `_input` handler end to end,
audio, rendering, non-macOS platforms, and any release readiness.

## Scoped verdict

Approve for the scoped checkpoint. The four previous issues are addressed in
code and by the pinned-engine checks (54/54 and 57/57, exit 0). Remaining
items are low severity and informational.
