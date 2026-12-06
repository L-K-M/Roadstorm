# Pending race results

A race result is now acknowledged only after its profile save succeeds. Before
this change a failed save in solo Quick Race, Career, Time Attack or Arcade
Rush produced only a line of text; Rematch, menu return or another event then
discarded the result, and nothing stopped a new profile-writing event.

## Behavior

- Before each solo profile save, RaceWorld freezes the exact sealed candidate
  with its base generation, canonical base text, event identity, digests and a
  plain summary. If the save fails, `PendingResultStore` keeps that record in
  memory for the rest of the process. It holds at most one record, stores only
  plain data and deep-copies on every read and write.
- The results screen says RESULT NOT SAVED and offers Retry Save, Export
  Result and Return to Menu. It does not offer Rematch, Retry Run or Retry
  Round, and `rematch()` refuses keyboard, gamepad and button replays. Credits,
  records and the wallet are shown only after acknowledgement. A Career round's
  outcome text appears only once the round is saved.
- Retry reloads through a fresh `ProfileSession` and classifies the recovered
  profile with the existing `PendingResultReconcile`. If the exact candidate is
  already present, the result is acknowledged without writing. If the base is
  unchanged, the exact frozen candidate is saved. Every other state (newer or
  conflicting generation, changed base, unreadable or contested profile, a
  profile created elsewhere) keeps the record and explains why. Nothing is
  rebased and no generation is bumped.
- Export writes validated JSON with the record, candidate digest and last
  error to a new uniquely named file under `user://pending-results`. It never
  overwrites a file and never clears the record.
- The menu shows a persistent banner with Retry Save, Export Result and
  Discard Result. Discard needs a second press on the same result. While a
  result is pending the menu refuses saved-profile Quick Race, Career, Time
  Attack and Arcade Rush, profile and garage saves, and switches to other
  saved slots. Guest, the pending profile's own slot, Practice and local play
  stay available. Reload and conflict resolution stay available so a disk
  conflict can be resolved before a retry.

## Verification

Pinned Godot `4.7.2.stable.official.ed1daf0bf`, headless, on this Mac. The
implementation was written by a Claude Code worker in a private snapshot of
`d85e97e`; the coordinator reran everything on a copy of `5dbe917` with the
change applied.

- New CI-discovered test `tests/save/test_pending_result.gd`: on unchanged
  code 78 of 111 checks failed without script errors; on the change 126 of 126
  pass with no engine errors or warnings, and the deliberate-failure flag exits
  1. It drives the real menu and RaceWorld scenes with a write-fault seam:
  Quick Race failure and retention, refused replays, two exports, a retry
  during the fault, menu blocking and banner, retry after the fault writing
  exactly once with no double credit on retry or reload, a hold after another
  writer advanced the profile, two-press discard, Guest and Practice
  availability, a Career round retained and then saved once with the round not
  re-drivable, and an Arcade Rush run. Quick Race and Career results are
  synthetic ordered gate crossings; Arcade Rush uses the existing lab driver.
- Existing suites on the same copy: profile slot guard 113/0, J40 runtime
  110/0, menu profile 44/0, local profiles 51/0, pending-result comparison
  440/0, Quick Race progress 18/0, Time Attack race 36/0, Arcade Rush race
  28/0, Career race 74/0, Career cup 158/0, garage 30/0, plus the record-mode
  guard, Career token, record-entry and both Guest probes. The scene probes
  logged the known audio ObjectDB exit warnings; the import logged the known
  nested `tools/tick_probe` project warning.

## Reviews

StepFun Step 5 and GLM 5.3 Flash reviewed the change independently. GLM found
no important issues. StepFun reported two, both declined:

- Retry's reload can let recovery promote a newer complete snapshot before the
  result is classified. Recovery only publishes complete existing snapshots, as
  it does on every load. A newer snapshot either is this exact result (which
  then reads as already saved) or means the base had already changed, so
  promotion cannot make a saveable result unsaveable.
- Reload and conflict resolution remain available while a result is pending.
  They start no event and apply no progress, and blocking them would prevent
  the conflict resolution a retry may need. GLM reached the same conclusion.

Deferred minor findings: discard is not disarmed by every unrelated menu
action; an unsealable candidate (not reachable from current callers) would not
be retained; a Time Attack ghost blob written before a failed save stays on
disk; quarantine is blocked until the pending result is resolved; tests did not
cover a Time Attack failure or the garage-save block (closed below). Reports
are in `review/implementation/`.

## Limits

- The record is memory-only. A crash, or closing the window, before
  acknowledgement loses it, which the design allows. The menu's Quit button
  warns first (see Quit guard below); the window close request is not
  intercepted.
- No cross-instance event lease. Another game instance saving first makes the
  retry hold rather than apply.
- A save whose lock release failed may leave the profile contested; without a
  stale-lock verifier only discard clears the record.

## Quit guard follow-up

The menu's Quit button used to quit at once, silently dropping a pending
result. While a result is pending, the first press now changes the button to
"Quit and Lose Unsaved Result" and adds a banner note pointing to Export
Result; a second press on the same result quits. Retry, Export, Discard,
blocked actions and a refused profile switch disarm it, and the button returns
to "Quit" once nothing is pending.

`tests/save/test_pending_quit_guard.gd` (CI) failed 2 of 4 checks on the old
menu and exited 1; on the fix it passes 10 of 10, and the deliberate-failure
flag exits 1. The second, quitting press is not exercised because it ends the
process. Pending result 126/0, slot guard 113/0, menu profile 44/0, local
profiles 51/0 and J40 runtime 110/0 pass. The menu anchor warning and the
intermittent audio ObjectDB exit warning also appear on unmodified `13aba98`.

GLM 5.3 Flash found no important issues. StepFun Step 5 found that a refused
profile switch left Quit armed; that was fixed, covered by the test and
rechecked with no remaining findings. Reports:
`review/implementation/quit-guard-*-20261206.md`.

## Coverage follow-up

`tests/save/test_pending_result.gd` now also covers the two gaps above. A
Time Attack flying lap whose save fails registers a pending result whose
frozen candidate holds the record and its ghost under one key; the ghost blob
stays on disk, replays are refused, the old generation stays on disk, and
Retry Save publishes exactly the frozen candidate with a ghost that verifies.
A real paint change in the garage is refused while a result is pending and
writes nothing. The case removes only ghost files it created, because
`user://ghosts/` is the real player directory when the canonical project runs
the test.

The suite passes 145 of 145 (73 s locally against a 300 s CI limit) and the
deliberate-failure flag exits 1. A mutant without the garage gate, whose Time
Attack save skips pending registration, fails 16 checks. GLM 5.3 Flash found
no important issues. StepFun Step 5 found that the case could return silently
after a failed pre-run save and that ghost cleanup could leak or delete
blobs; both were fixed and rechecked with no remaining findings. Reports:
`review/implementation/pending-tests-*-20261206.md`.
