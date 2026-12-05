# Record-mode entry guard probe

`guard_probe.gd` instantiates the real menu with unique profile paths for each
case. It injects known load or write refusal flags for Time Attack and Arcade
Rush, checks mode-specific messages and unchanged primary-file existence, and
checks Guest and real saved-profile entry. It writes disposable test profiles
under a unique `user://record-guard-*` directory; run it only with disposable
Godot user data. It calls handlers directly and does not prove that an actual
filesystem failure sets each flag or that every possible file remains unchanged.

For a small warning-free canonical check, `tests/presentation/record_mode_guard.gd`
checks the four early-refusal paths. The larger probe prints
`RECORD_GUARD_PROBE` and exits nonzero on failed assertions; engine script errors
also invalidate a run.
