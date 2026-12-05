# Frame-driven learning transport

The development JSONL spool yields to the Godot main loop between requests,
reads at most 16 KiB per frame and handles at most one complete request per
frame. Complete buffered lines are consumed before reading more, bounding the
pending buffer even when the client writes faster than responses are produced.
Partial UTF-8 lines wait for a newline; the one-MiB cap is enforced in bytes.
The synchronous kinematic handler and no-network interface remain in use.

Real pinned-Godot tests observed frames during idle with no logical tick or
state-digest change, exact 12-tick steps, ordered batched messages, split JSON
and UTF-8, size boundaries and shutdown. A burst of 128 requests stayed within
the lab's bound; the same test failed against the prior candidate that read
new data before draining complete lines. Separate instrumented old/new
comparisons matched raw and intent reset/decision/query responses. The old
transport responded to an incomplete JSON line; the new one waited. These are
focused local checks, not a training run.

The final transport source SHA-256 is
`7df71975adb5893bbb5bf7ee3f5060d28e50ee26090bb281340a114e9b1bd236`.
A Nemotron review covered those bytes. Its statements that shutdown waits an
extra frame, that memory never exceeds exactly one MiB, and that parsing work
is bounded by 16 KiB per frame are imprecise: shutdown is requested in the
same callback, a final read may temporarily add up to 16 KiB, and searching
and parsing a complete message can process up to the line cap. Its earlier
log reference does not by itself prove intent parity; the coordinator ran a
separate intent comparison. No throughput improvement is claimed.

A second final review was attempted with GLM and then Mistral, both timing out
without a written verdict. The user authorized waiving unavailable reviews
after alternate routes; the missing review is not a pass. The lab uses a
private imported source and direct-child process handles; it does not contain
engine descendants. This change is not wired to Jolt host setup, training,
reward/contact parity, or release acceptance.

## Guarded asynchronous dispatch

The transport now waits for a handler's response before accepting another
request. Existing synchronous handlers continue to pass the polling lab. A
synthetic handler that yields over process and physics frames passes ordered
request checks; omitting `await` produces an engine error, and removing the
pending guard allows a later request to overtake. A separate test-only handler
uses the actual `JoltTrainingHost` with eight Riviera bodies. Its queued setup,
query and 12-tick decision pass in order; the no-guard variant produces
`not_ready` responses ahead of setup. The real handler is test-only, and no
training backend or reward/contact parity is claimed.

The candidate transport SHA-256 was
`7564048d817c8223b5dbb14d7766d276344eb10c21728cf6f57c70745665aa33`.
Independent Nemotron, GLM and alternate Mistral reviews timed out without
verdicts. The user authorized waiving unavailable reviews after alternate
routes; none is recorded as a pass. The coordinator inspected the focused
diff and ran both asynchronous controls and the real-Jolt test. A handler
that encounters an uncaught script error or never completes can leave the
request pending; the external client timeout remains the failure boundary.
