# Opt-in impact reports across a bridge decision

The earlier [contact probe](jolt-decision-contact-20261205.md) showed that the
per-tick Jolt impact report at a twelve-tick decision boundary does not include
an earlier tick's publication. The training bridge now offers an opt-in,
bounded decision diagnostic. It copies each successful running tick's
committed feed outcome before the next tick replaces it. It is off by default
and does not change observations, rewards or the existing response when off.
The diagnostic does not enable training or claim full impact attribution.

Each decision stores at most twelve running or failed records. Successful
countdown calls are counted separately because the bridge's logical clock does
not advance during countdown; they cannot displace later running reports. A
record distinguishes published events, coalesced sustained contact, clean
no-contact ticks, explicit feed refusals, unavailable evidence and failed ticks.
A successful terminal tick is included when its result and feed report bind to
its pre-step race tick. Copies use dictionaries and arrays rather than mutable
simulation event objects. Overflow is counted and makes the diagnostic
incomplete; `complete` covers report attribution, not every physical contact.
An invalid step request leaves the last completed diagnostic available.

The candidate was initially implemented by StepFun Step 5 through Pi and
repaired by OpenCode `opencode/hy4-flash-free` workers. The first repair's
explicit before/fix-after regression failed 26 checks and then passed 144. Its
controlled countdown boundary deliberately double-advanced a race tick, so a
second worker added an ordinary three-call countdown followed by twelve running
ticks, with a late event, and a separate controlled finish transition. Its
first regression attempt had a test parse error and was invalid. After repairing
that test, the before-fix run failed 41 assertions without engine errors,
including lost late and terminal impacts. The coordinator reran the corrected
candidate after the worker's final command referenced an incorrect path; the
pinned-engine lab passed 226 checks with no script errors.

The coordinator combined that candidate with the committed contact lab without
reverting its selected-project scratch defaults, exact version check, signal
cleanup or retained PASS marker. On this combined snapshot, the real-wall lab
passed 42 checks; its no-wall control passed with exactly two intended failures
across 40 checks; and the diagnostic lab passed all 226 checks. The runner's
fake-engine pin/path controls and stubborn-engine interruption control passed.
The existing kinematic bridge suites passed 684 and 152 checks. The strict
`scripts/build.sh -- --strict-warnings` build passed. The lab's real wall case
is one car on Riviera; countdown, refusal, failure and finish controls are
controlled-backend tests, not proof of multi-car production contact parity.

The tested combined source was based on `910beb5`. Relevant SHA-256 values:

- `src/learning/race_training_bridge.gd`: `c6b5ccebcaef749f7a2bbddab49607c26de84458aa67fc86610fd278b061c88d`
- `src/race/race_impact_feed.gd`: `9bbbb5c149359d6109d60ff644dd5c9ed52a879d21272c9da9e8983f6792dde0`
- `tools/jolt_bridge_contact_probe/validate_decision_probe.gd`: `ef4333b2b2108ece4d3bfac56a20c3e111fd5468c9cbec37617eb6f9eb549235`
- `tools/jolt_bridge_contact_probe/run_validation.sh`: `951f89cab0dd8996849ed17f4a34f77e0d8ba82add4e9fd235ae151aad51f910`

Logs and source snapshots are retained under
`work/agents/resume-jolt-collector-integrated/` and
`work/agents/resume-jolt-countdown-fix/`. The pinned engine was the locally
verified `4.7.2.stable.official.ed1daf0bf`. The eight-car timing gate, complete
contact attribution, production host reset lifecycle, actual training and
release acceptance are not established by this slice.

The original isolated-source reviews were
[Mistral Large 4](../../review/implementation/jolt-decision-capture-mistral-20261205.md)
and [Nemotron](../../review/implementation/jolt-decision-capture-nemotron-20261205.md).
Nemotron's claim that `accept(result, false)` always returns null is incorrect:
the feed allocates a report when it has contact candidates, and the combined
real-Jolt wall run captured the first-tick event. The README's older hashes are
explicitly labeled as the initial contact-only run, not as hashes of this
candidate. The intent-action revision is assigned by external hosts, including
`tools/learning_pilot/bridge_transport.gd`.

After these reviews, the coordinator found a distinct issue neither report
identified: an allocation-free conflicting retry can return null while
`last_refusal()` is nonempty, so the original candidate would incorrectly label
that outcome clean. A separate malformed-witness probe also reproduced a script
error in the existing feed's null-report refusal binding. These findings require
fixes and fresh validation; the reviewed hashes above identify the pre-fix
candidate and do not approve later changes.

## Corrected refusal paths

The collector fix distinguishes an allocation-free null refusal from a clean
null report by checking `last_refusal()`. Its new controlled regression uses
the real feed's conflicting same-tick retry: five intended assertions failed
before the bridge fix and all passed afterward. Only the single available
refusal string is recoverable when no report was allocated.

Separately, the feed's structural-refusal binding now handles a null report
without dereferencing it, while binding the tick, fingerprint and reason for
retries. A real two-wall regression then exposed that an intermediate fix
changed `last_refusal()` from the first reported reason to the last; the
coordinator corrected that regression and verified both cases before combining
the fixes. Both workers used `/tmp` despite their task instructions. Their
before/fix logs were copied under `work/agents/`; the coordinator reran the
final combined tests from project-local private scratch.

On that final snapshot, the diagnostic lab passed 255 checks; the wall lab
passed 42 checks and its no-wall control passed with the two expected failures
in 40 checks. The impact feed lab passed 132 checks, motion tick 445 and heading
reuse 410; feed-enabled and disabled eight-car trace digests matched. Existing
kinematic bridge labs passed 684 and 152 checks, and the strict build passed.
These results are local development evidence; they do not establish the
performance or training gates.

Final SHA-256 values:

- `src/learning/race_training_bridge.gd`: `7af1af6784d83e271a352e5f7f0df0f932bf7df552d2b243c518c16ad572741b`
- `src/race/race_impact_feed.gd`: `d4b982f8d9b741da6fabd5bac574eeaea353834bbae6f9e0c7989a6c85389726`
- `tools/jolt_bridge_contact_probe/validate_decision_probe.gd`: `2cd31557d5cea480bffb8458656ec645518ff6f3c1755f12619c8288f2ab242c`
- `tools/impact_feed_lab/validate_impact_feed_lab.gd`: `16f59a05e52c435ebca498550465d8e5773eb5fcae8057662037058584d54239`

The two final scoped rechecks on the corrected combined source, through
Mistral Large 4 via Vibe and OpenCode `opencode/nemotron-3.5-super-vl-free`,
timed out without verdicts. An alternate [GLM 5.3 Flash recheck](../../review/implementation/jolt-decision-final-glm-20261205.md)
passed the corrected refusal paths and independently ran both named labs. A
second final scoped verdict remains unavailable. The user directed continuing
the implementation; this is not a milestone acceptance review.

The coordinator exported committed source `c04247a`, verified its changed
runtime and test files byte-for-byte against the tested candidate, and reran
the contact runner from a private scratch project. The committed source passed
42 wall checks, the 40-check no-wall control with two expected failures, and
all 255 decision checks. The hosted workflows for that commit were still
running when this was recorded.

Hosted CI run `47465310110` and Windows manifest run `47465310113` subsequently
passed on `c04247a`. The CI run includes the engine checks, export preparation,
contract suites and native headless launches on Ubuntu and Windows.
