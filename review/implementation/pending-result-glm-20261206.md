# Pending-result retention review — fix.diff against main 5dbe917

Read-only review of `work/agents/pending-integrate/` (patched sources in `source/`),
checked against docs/TECHNICAL_DESIGN.md lines 150-170. Godot 4.7, typed GDScript.

## Verdict

No important findings. The change meets the requirement: a result is acknowledged
only after an ok-and-writable publication; a failed publication freezes the exact
candidate before the save attempt and retains it application-wide; retry writes
only the frozen candidate over an unchanged (or absent-then-created, or
already-applied) base; every other disk state holds with the record kept.

## Double-apply / changed-base / loss / premature-report

- Acknowledgement requires `saved.ok and saved.writable` (race_world.gd:2046-2050);
  `ProfileSession.save` sets `writable` only after the store write succeeds
  (profile_session.gd:157-163), so the UI cannot report saved before the disk
  protocol succeeds. Credits/records/wallet are only echoed after that.
- Retry is exact-candidate only: `PendingResults.retry` reloads through a fresh
  `ProfileSession`, and `Reconcile` authorizes a write only when the recovered
  canonical text equals the frozen baseline (RETRY) or the candidate
  (ALREADY_APPLIED, no write); every newer/conflicting/stale generation holds
  (pending_result_store.gd:126-160, pending_result_reconcile.gd:118-147). The
  post-save canonical re-check in `_publish` (store:264-268) makes an
  off-candidate write impossible; even its unreachable failure path is
  recoverable (next retry acknowledges ALREADY_SAVED without writing).
- Base-absent retry never merges: absent base + candidate present = already_saved;
  absent base + different profile = `profile_created_elsewhere` hold
  (store:133-141). The event-ID receipt (`applied_transaction_ids`, checked by
  `RaceProgress.complete`/`CareerCup.complete`) gives a second dedupe layer.
- In-scene state stays consistent on failure: `_solo_profile` and
  `Presentation.profile_snapshot` keep the pre-candidate profile
  (race_world.gd:2046-2051); the results text withholds the payout
  (race_world.gd:2158-2161, 2372-2379).
- The only discard is the menu's digest-checked two-press
  (store:217-229; main_menu.gd:903-917); a stale digest cannot clear another
  record (store:222-224).
- Retention is memory-only, which the design explicitly allows for a result
  never persisted.

## Profile-writing paths while pending

- `_begin_attempt` refuses before allocating the event ID
  (race_world.gd:1150-1154), so all event starts route through the gate.
- `rematch()` — the single funnel for the R key, pad Y and the results button —
  refuses (race_world.gd:2849-2856). TA/Arcade restarts require Flow RACING,
  a state that cannot coexist with a pending record.
- Menu: Career (main_menu.gd:704-707, covering both `_session.save` calls at
  727 and 790), Quick Race / Time Attack / Arcade Rush (1084-1086, 1122-1124,
  1155-1157), profile save (983-985, before the quarantine branch), and garage
  save (553-556) all refuse while pending. Guest bypasses the gate and writes
  nothing; local cup results never touch the profile (race_world.gd:1893-1895).
- Slot switches are refused for every saved slot except the pending profile's
  own, which only reloads from disk (main_menu.gd:309-320).
- Recovery/conflict promotion can still write while pending, but any subsequent
  retry then holds (HOLD_*) and the record survives — safe, noted as minor
  UX below.

## Regressions

- Guest: gate bypassed at both layers (`_refuse_while_pending` checks `_guest`;
  race-world gate needs a bound session). Guest finish still returns
  GUEST_RESULT_MESSAGE before any publish (race_world.gd:2144-2148). Tested.
- Practice: not in PROFILE_WRITING_MODES; restart and starts stay available.
  Tested ("quick: Practice starts while pending").
- Normal saves: success path is byte-identical plus a freeze/canonicalize/digest;
  write count verified ("quick: acknowledgement wrote exactly once").
- Career progression: publish moved after the outcome text is built but the
  claims are withheld until ack; standings derive from `attempt.profile`
  (candidate) or `_solo_profile` (already applied) — display only. Tested
  through round 1 → round 2 handoff.
- Arcade Rush records: same publish path, tested end to end with the lab driver.
- Time Attack: unchanged code path plus the same publish wrapper; the ghost
  blob is written before publication, so a failed save leaves the content-
  addressed blob on disk (see minor 3).

## GDScript correctness (Godot 4.7)

Static vars, static funcs, inner `class Outcome extends RefCounted`, `preload`
consts, typed loops over untyped consts, `match typeof(...)`, `not x is
Dictionary`, `Crypto.new().generate_random_bytes(6).hex_encode()`,
`String.validate_filename()`, `error_string()`, `FileAccess.get_open_error()`
are all valid in 4.x. `_record_error` pins the record to exactly RECORD_KEYS
and re-verifies digests on every write (store:241-270), so a retained record can
never drift from its canonical candidate. `Session.new(path, path, id, id, fs)`
matches `ProfileSession._init` (profile_session.gd:33-39).

## Test assessment (tests/save/test_pending_result.gd)

Proves its claims well: real menu and RaceWorld scenes, a write-fault seam,
freeze contents (generations, canonical base, receipt, digest), single failed
write, withheld payout text, exact button set, refusal of rematch via R/Y/button,
export idempotence, attempt counting, hold-vs-discard semantics, two-press
discard with disarm-on-other-action, guest and practice availability, slot-switch
refusals, post-ack resume with the next sequence, and no double credit on
repeated retry/reload (`replay.already_applied`). `MIN_CHECKS >= 100` plus the
`--intentional-failure` probe guard against silent pass-through. Store contract
covers deep-copy reads, one-record limit, stale-digest discard, absent-base
retry and created-elsewhere hold.

## Minor findings

1. race_world.gd:2052-2055 — the `saved.ok` but not `writable` branch is
   unreachable (`ProfileSession.save` never returns ok with writable false).
   Defensive only; harmless.
2. race_world.gd:2058-2063 — if `freeze` fails (candidate unsealable) the save
   still runs and a failure is reported but not retained: the result is lost
   without an explicit discard. Unreachable for candidates that just passed
   `RaceProgress`/`CareerCup` sealing, but it is the one retention gap in the
   design sentence "retain the pending result".
3. Time Attack: the ghost blob is committed to `user://ghosts/` before
   publication (race_world.gd:2176-2186); a failed save or discard leaves an
   orphaned content-addressed blob. Harmless, but not cleaned up.
4. main_menu.gd:983-985 — with both a quarantined profile and a pending result,
   "Create new profile (quarantine old)" is blocked; the player must discard
   first. The refusal names the pending actions but not this dependency.
5. The diff headers are malformed (`a/src/... b/work/agents/pending-integrate/...`),
   and the new `.uid` files present under `source/` are not part of fix.diff;
   whoever applies it must carry them.
6. Test gaps: Time Attack pending (ghost candidate) and the garage-save block
   are not exercised; `_press_rematch_inputs` sends `InputEventAction`, which
   exercises `is_action_pressed` but not real key routing.

## Conclusion

No important issues remain. The five minor items above are non-blocking.
