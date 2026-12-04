# License document decoder: NUL and UTF-8

The license screen's string-level `\u0000` literal was rewritten by the
pinned GDScript parser as the replacement character U+FFFD. As a result, the
decoder rejected otherwise valid UTF-8 containing U+FFFD. The associated NUL
test had the same literal and did not exercise a real NUL byte.

The decoder now checks the original bytes for zero before decoding. The lab
constructs a real zero byte and a valid U+FFFD encoding explicitly. A typed
before/fix-after control rejected U+FFFD before the fix and accepted it after,
while both versions rejected the real NUL. The checked-in license lab passed
267 checks on a fresh `dc712c6` archive plus the exact patch. The fresh import
emitted zero unexpected-NUL notices; the corresponding pre-fix import emitted
two. An earlier combined-archive attempt omitted the patch due to its Git
working-directory context and was discarded; the corrected archive's two
changed files were compared to the reviewed candidate before testing.

The [Mistral review](../../review/implementation/license-nul-mistral-20261205.md)
was a static review of the patch and retained logs; it did not run the engine.

The coordinator also ran `scripts/build.sh -- --strict-warnings` from that
corrected archive. Import, resource scan, tooling self-tests, all seven engine
checks and both deliberate failure-exit proofs passed. This is local validation;
it is not a hosted CI or release-readiness claim.

The attempted independent Flint review timed out without a verdict; a
replacement Vibe GLM 5.3 Flash invocation exited without a report. The user
waived the unavailable second review after alternate models failed. Neither
attempt is counted as a passing review.
