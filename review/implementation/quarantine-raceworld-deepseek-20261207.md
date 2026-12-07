# Review: quarantine-raceworld (work/agents/quarantine-raceworld/fix.diff)

Scope: read-only review of the applied tree (work/agents/qrw-verify/source/).
Method: read the diff, then git show on the cited commits, read the product and
tooling source, checked the engine source (scene_tree.cpp, audio_server.cpp,
audio_driver_dummy.cpp), and ran the allowance functions against synthetic
files under bash (no Godot, no network). File:line cites are the applied tree.

## 1. Allowance implementation (tools/ci/ci.sh, tools/ci/lib/common.sh)

Gate correctness holds. A pass requires every engine error line to be covered
and every entry to appear exactly its count (ci.sh:2281-2289,
common.sh:799-839), so an allowance can never make an unrelated error pass.

- Anchoring: a pattern must match the shell case `'^ERROR: '[A-Za-z0-9]*'$'`
  (common.sh:761), i.e. a literal alphanumeric first char after "ERROR: " and a
  trailing `$`; alternation and a trailing escaped `\$` are rejected
  (common.sh:762-767). Literals use `grep -cxF` (exact whole-line fixed
  string). No `.*`-first or bare-character-class start is possible.
- Never-allowable (SCRIPT ERROR / Parse Error / Failed to load script) is
  filtered in both validate and judge (common.sh:729, 774, 803). FATAL: and
  USER ERROR: lines can never be covered because an allowance must begin
  "ERROR: ", so they always fall through to engine-errors (verified by test).
- A line counts for the first matching entry only: the judge removes matched
  lines from the pool per entry (common.sh:812-818); ordering cannot double
  count. Exact-count enforcement means an empty pool with nonzero wants fails.
- Path traversal: `'' | /* | *..* | res://*` rejected (ci.sh:1825); empty and
  malformed files rejected; registry validation runs for every line on every
  `labs` invocation (ci.sh:1817-1854, before the tier filter).
- CRLF and trailing whitespace produce a false FAILURE, never a false pass
  (verified): the entry never matches, so the deliberate line stays uncovered.
- Runner proof case 5 (ci.sh:2394-2415) is strong: each synthetic allowance is
  validated, then judged for pass (literal+pattern), engine-errors (unexpected
  extra), and error-allowance (missing line / wrong count), asserting the exact
  reason. `bash -n`/`sh -n` clean; functions are POSIX (no `local`).

Minor: (a) a broad pattern like `^ERROR: RaceWorld setup failed: .*$` passes
validation (literal "RaceWorld" prefix) and could mask a future same-prefix
error; the committed allowances are all exact literals, so this is a footgun,
not a current bypass. (b) trailing whitespace / CRLF in an entry validate but
then fail confusingly as engine-errors rather than being rejected up front.
None is important.

## 2. Reclassifications

- race_world_course_selection: 3c6d021 confirmed. race_world.gd:343 sets
  "EventConfig: <error>" before the catalog lookup, so empty selection is
  refused as "course_id must be a course.* catalog id"; allowance literal
  matches. Still regression-sensitive: if EventConfig validation regressed,
  the EventConfig line would stop appearing and the allowance fails (count 0).
- race_world_car_selection: 0bb37a7 confirmed (main_menu.gd:1109-1112 gate).
  _apply_garage_profile is valid: four legacy cups earn all nine award cars
  (profile_schema_v2.gd:45-50, legacy branch :302-304), upgrades duplicated,
  12 == catalog size. Sealing all-cars does NOT hide the "race scene loaded"
  check: that check is preserved and now actually loads; the gate is covered by
  the new garage-locked-car negative control (default profile, trailbox
  locked). Prism case was not reproduced and is disclosed as such; the root
  cause is independently established by bisect (d356c8c passed, 0bb37a7 failed
  at Trailbox) and code, so this is a minor residual, not a hidden regression.
- race_world_audio: deliberate push_error (race_world.gd:258/266) kept; the
  allowance names the exact line "profile volumes must be finite numbers in
  [0, 1]" (present in the product).
- practice_flow: 6935d82 confirmed (game.gd:102-106 forwards + marks handled).

## 3. practice_flow probe

Sound. scene_tree.cpp:1461-1464 shows `_input` dispatch breaks on
`is_input_handled()` and iterates reverse tree order (scene_tree.cpp:340-355).
Moving the probe to the last root child (practice_flow_lab.gd:254-256) makes it
record before the host consumes. Recording in `_input` proves delivery into the
input dispatch; the movement checks are the forwarding proof, and the
no-delivery mutation confirms non-vacuity. Minor note only: the probe no longer
proves the key reached DriveLab specifically, but movement checks cover that.

## 4. audio_shutdown_stress

Wall-clock wait does not hide a product leak. Mechanism verified in engine
source: stop_playback_stream marks FADE_OUT_TO_DELETION (audio_server.cpp:1317),
the Dummy driver mixes in wall time (audio_driver_dummy.cpp:56-73),
AudioServer::update -> _cleanup_lists -> playback_list.maybe_cleanup drops the
ref (audio_server.cpp:1626-1640), and finish() does not drain playback_list
(:1653-1663). Retention controls still fail, so detection is preserved. The
exit-window leak is characterized correctly as benign (memory reclaimed at
process exit; misleading warning) and disclosed/deferred; worker log
bisect-stress-d8ca810.log confirms "live_streams:100 ... pass:false ... ObjectDB
instances were leaked".

## 5. Tier and timeouts

Reasonable and consistent with local timings: course 300s (46-56s), car 900s
(196-262s), audio 300s (21-26s), stress 120s (9-10s), practice fast 120s (4-5s).
Stress kept out of blocking for timing dependence is disclosed, not hidden.

## 6. Evidence accuracy

Corroborated: worker logs match the before/after table (car log: trailbox +
"race scene loaded" + checks_failed; practice bisect: the two failing check
names). The 30 self-test cases count is exact (15 validator + 3 committed + 7
judge + 5 registry). Evidence states what was not run (hosted CI, other OS,
wrappers) and flags the un-reproduced Prism case honestly.

No important findings remain. The allowance gate is tight (exact counts, no
never-allowable bypass, no path traversal), each reclassification is confirmed
against the cited commits and still fails on a real regression, the input and
audio analyses are backed by engine source, and tier/evidence are accurate.
Only minor footguns: broad-pattern masking for future allowances, and
confusing-but-safe failure on trailing-whitespace/CRLF entries.

Verdict: APPROVE as-is; nothing important blocks merging.
