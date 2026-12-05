# Jolt bridge contact sampling probe

The opt-in `tools/jolt_bridge_contact_probe`, initially authored by StepFun
Step 5 through Pi and corrected by the coordinator, builds Riviera Run and one real
Jolt hull, advances twelve bridge decisions, places a static wall, and advances
one further twelve-tick decision. It reads the committed impact ledger and the
backend's per-tick report at the decision boundary. The lab resets the feed
before the measured decision and does not inject events or train a model.

With pinned Godot `4.7.2.stable.official.ed1daf0bf`, the final local wall run
passed 42 checks. A valid committed front impact occurred at tick 144, the first
tick of the decision, and remained in the ledger at the end of tick 155. Its ID
was absent from the report sampled at the boundary, which reported a coalesced
contact. This is expected: the report describes one tick. A consumer requiring
all impacts during a decision must collect each tick's reports. The experiment
does not establish that the feed dropped the event.

The no-wall control ran the same contact assertions and passed its control gate
with exactly the two intended failures, 40 checks total, and an empty ledger.
The hull origin crossed the disabled wall plane. Attribution for the wall run
uses the committed point and normal on the box face and a ray resolving that
face to the actual wall collider; the event ID itself does not encode the wall.
This is one controlled one-car scenario, not multi-car attribution, training
parity, reward, gameplay, or release evidence. An empty refusal at the boundary
does not establish that every earlier tick was accepted.

The final runner used a private archive based on `e0cc484` with the subsequently
committed reset guard overlaid. The coordinator compared all selected SHA-256
values emitted by both modes against the tested files; the selected production
files also match `92dce96`. The selected-file manifest is not a hash of every
project or runner input. `work/agents/resume-jolt-bridge-contact/evidence/final-v3.log`
contains both summaries and the final runner PASS. Its runner's exact-version
pin checks the version string, not executable provenance. The test executable
was the locally verified pinned Godot binary with SHA-256
`c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`.
The selected-project scratch test failed before the coordinator's runner fix
and passes afterward. The fake-engine version and interrupted-process controls
also pass, including the tested `timeout`/`lockf`/engine process group.
The strict project build passed on the preceding candidate. The later body-origin
variable and metric renaming was covered by the final focused run above, but
that broad build was not rerun after the naming-only edit.

Independent static reports are [StepFun](../../review/implementation/jolt-contact-stepfun-20261205.md)
and [Hy4](../../review/implementation/jolt-contact-hy4-20261205.md). They
reviewed while the coordinator was correcting the lab, so their cited initial
validator hashes do not identify the final validator. The coordinator added the
explicit no-wall ledger and selected-hash availability checks, corrected the
selected-project scratch defaults, retained the runner PASS in its log, renamed
body-origin measurements, and reran the real test. The Hy4 report correctly
emphasizes that per-tick reporting is intentional and the no-wall control tests
attribution. Its concern about orphaned engine children was checked with the
stubborn-engine and child interruption control for the tested process chain;
it is not a general proof for arbitrary descendants. Its claim that the
positive and negative initial body-origin offsets differed is not true of the
final retained run: both start at -2.25 m.

The subsequent [StepFun recheck](../../review/implementation/jolt-contact-recheck-stepfun-20261205.md)
and [Hy4 recheck](../../review/implementation/jolt-contact-recheck-hy4-20261205.md)
found no new blocker in the corrected lab and evidence. Both inspected the
working files rather than immutable exports, so these reports are not a
milestone acceptance checkpoint. The coordinator clarified the README's
private-log location after Hy4 noted it was ambiguous. The final validator
SHA-256 is `d5ac2547ecc52220ddb44d586629d14ff5ba0648d66034499d517f993779be46`,
and the runner SHA-256 is
`f568a5263cb34c90f853a9f7039c59c4b3a5095447a13779aa2fb2732bbbce05`.

Hosted CI run `47457069766` passed all six jobs on `92dce96`, including native
headless launches on Ubuntu and Windows. This CI run predates this lab.
