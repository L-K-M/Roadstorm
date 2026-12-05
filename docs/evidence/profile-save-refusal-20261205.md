# Profile save conflict refusal

When newer snapshots conflict but an older snapshot remains readable,
recovery may correctly return that older profile as a successful read-only
load. `ProfileSession.save()` previously propagated that read success as a
successful save, even though no candidate had been written. Callers could
then report a save or payout that never happened.

The save path now reports failure for non-writable recovery while preserving
the conflict code, readable older snapshot, evidence paths and slot details.
Read-only loads retain their existing behavior. A real-filesystem regression
creates the conflict after a valid prior save and checks the refused result,
unchanged slot bytes, retained evidence, and released lease.

On pinned Godot 4.7.2 in isolated macOS projects, the corrected test failed
exactly the false-success assertion on the original source and passed all 108
checks with the fix. The combined suite with the Quick Race profile guard
passed 110 checks. The existing corrupt-UTF-8 cases emit Unicode parsing
diagnostics. An initial test incorrectly required successful saves to return
the `ok` code; the API currently returns an empty success code, so that
assertion was corrected before the retained red/green comparison.

One independent [Step review](../../review/implementation/profile-save-refusal-step-20261205.md)
passed. A Mistral review timed out, and an alternate Z.ai review could not
complete after its workspace policy rejected a temporary-directory command.
The owner authorized waiving reviews when alternate routes fail; the second
independent review is therefore waived, not recorded as passed. Ambiguous
publication after a lease-release error and pending-result retention, retry,
export and later-event blocking remain open.
