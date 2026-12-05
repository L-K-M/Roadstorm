# Jolt host difficulty selection

The development Jolt training host accepts an optional difficulty on setup and
reset. An empty value retains the bridge's current choice; `rookie`, `racer`
and `expert` are passed to the bridge reset. Invalid values are refused before
a ready host is torn down or the caller's bridge is changed. This prepares a
needed curriculum interface without enabling training.

The new real-Jolt test failed four explicit interface checks before the change.
Afterward it passed 21 checks, including all three difficulties, both awaitable
and non-awaiting invalid requests, eight-body setup, preservation of a ready
generation after refusal, and a twelve-tick decision. The existing 96-check
host lifecycle lab also passed; the preparation lab passed its 95 positive
checks and all three expected controls. No unexpected engine or script errors
were present in those logs. Tested host SHA-256:
`850b606c61b98fb9e217a76584a4f7c0ba77a3b6aa126a9ded97094e33e89da8`.

Nemotron, GLM and alternate Mistral reviews timed out without verdicts. The
user authorized waiving unavailable reviews after alternate routes; no review
is recorded as a pass. The coordinator inspected the focused diff and ran the
checks above. Physical curriculum placement, reward/contact parity and training
throughput remain open; off-line preparation is still refused.
