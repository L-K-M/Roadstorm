# Ordered response witnesses

The resolver can optionally capture ordered velocity-changing operations. The
transaction publishes the resulting witnesses only after all cars commit;
refusal or rollback discards the working trace. Capture defaults off and is not
enabled by the production race. With capture off, no trace or witness digest
is allocated. This diagnostic slice does not complete impact attribution or
M1.8/M5.9.

The reviewed patch was `132e91a4698e2d99516a896d5d4eadc46310e7fbd23448eed55b8dc91445f3a1`, based on `186ac92`. Two independent
reviews examined refusal, rollback, ownership transfer and parity. On a fresh
`b452836` archive with that patch applied, the coordinator ran the committed
impact-feed lab and obtained 69 impact, 445 motion and 410 heading checks,
matching enabled/disabled eight-car race traces, and both deliberate failure
controls. The focused witness lab passed 8 cases and 272 checks before the coordinator correction below. Independent
review also reran the 56,275-check resolver lab and the witness negative
controls.

A five-round, rotated eight-car laboratory benchmark found capture enabled
materially slower than capture disabled, even after reducing duplicate work.
Its measurements preceded the final restoration of the `invalid config: `
error prefix by one source edit. The benchmark did not exercise invalid
configurations, but it is not a byte-exact measurement of the final patch.
Its p99 results were noisy and do not prove the 4 ms full-race target.
Further optimization, attribution of wall identity and imparted displacement,
partial-commit rollback coverage and full-race/four-view verification remain
open.

During integration the coordinator found that adding an unused enum member
before `FAILED_COMMIT` changed its numeric value from 6 to 7. The Jolt backend
records this number in telemetry. A new rollback assertion failed against the
reviewed patch, then passed when the unused member was removed. The corrected
focused lab passes 8 cases and 273 checks, with the original status value 6.
The combined impact, motion, heading and race-trace labs were then rerun and
passed on the corrected source. The two original reviews cover the original patch; two scoped reviews
subsequently examined the narrow coordinator correction.

The first scoped status recheck correctly identified the restored value and
inspected the failure/pass logs, but incorrectly said the resolver was
unchanged relative to HEAD. The resolver contains the reviewed witness patch.
The coordinator compared both production files and the probe byte-for-byte
with the corrected, tested integration snapshot; all matched.

The coordinator ran `scripts/build.sh -- --strict-warnings` from the corrected
integration snapshot. Import, resource scan, tooling self-tests, six engine
checks and failure-exit proofs passed. Hosted CI for the prior committed
impact-feed revision `b452836` passed all six jobs, including headless Ubuntu
and Windows launches; this does not substitute for hosted checks of the new
witness commit.
