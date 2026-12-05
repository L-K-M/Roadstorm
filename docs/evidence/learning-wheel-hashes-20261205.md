# Selected learning wheel archive hashes

An OpenCode `opencode/hy4-flash-free` worker retrieved the 25 wheel archives
selected by `tools/learning_pilot/artifacts/environment.json` at source
`6deb4c8`. It restricted artifact retrieval to HTTPS `files.pythonhosted.org`
and did not install or execute the archives. Its script attempted byte and time
limits, but a later review found that a blocked read can exceed the wall
deadline and failed partial downloads are excluded from the total-byte count.
The reported successful files total 117,464,007 bytes; the script's limits are
not proof of a strict total transfer or wall-time bound. The worker also
retained per-version PyPI JSON metadata. The compact
[artifact record](learning-wheel-hashes-20261205.json) records each filename,
URL, size, computed SHA-256 and comparison result.

All 25 downloaded files, totaling 117,464,007 bytes, matched their recorded
manifest hashes and a SHA-256 for the same package and version in
`tools/learning_pilot/requirements.lock`. All 25 retained PyPI metadata records
listed the selected filename and URL with the same digest and did not mark it
yanked. The coordinator independently rehashed every downloaded wheel, checked
package versions and lock membership, and inspected the retained metadata.
The complete raw artifacts, metadata, audit script and worker report remain
under the ignored `work/agents/resume-learning-wheel-audit/wheel_artifact_audit/`
directory; they are not distribution inputs.

A [StepFun review](../../review/implementation/learning-wheel-stepfun-20261205.md)
independently verified all 25 results and found that the one-off downloader
checks lock hashes but does not compare lock versions. The coordinator's
independent comparison did check those versions; all 25 agree. The downloader
is retained as historical evidence, not accepted as a reusable verification
tool without those corrections. A second review attempt through OpenCode
`opencode/mimo-v2.6-flash-free` timed out without a verdict; it is not counted
as a completed review.

This establishes byte identity with the recorded archive digests, not
publisher-signature verification or equivalence of the installed environment
to these archives. The installed interpreter's 3.11.18 versus 3.11.9 pin,
full environment provenance, notices, final-backend checker and bounded smoke,
and training throughput remain open. No training was performed.
