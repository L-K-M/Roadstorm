# Quick Race profile refusal

Quick Race could start with no bound profile after a write conflict, stale
writer, or failed profile load, even though a completed solo race is normally
eligible for credits. The menu now refuses non-Guest Quick Race entry while
either profile condition remains unresolved and shows a recovery instruction.
Guest entry remains available. This is a preventive entry guard; it does not
retain, retry or export a result whose save fails after the race starts.

In isolated macOS projects using pinned Godot 4.7.2, the same-generation
conflict and stale-writer regressions each failed two new assertions before the
write guard and passed afterward. The final live-session suite passed 94
checks, and the local-profile suite passed 51, including Guest Quick Race and
Practice entry. The runtime suite intentionally reads corrupt UTF-8 and emits
Unicode parsing diagnostics; there were no script or engine `ERROR` lines.
The corrupt-profile test separately failed two entry assertions before its guard
and passed after it, with the original corrupt bytes unchanged. The retained
failure and passing copies have identical test scripts and differ in production
code only by the load-refusal guard.

The headless play check passed 38 checks across two cars on one course after
its synthetic no-progression fixture was switched to Guest. This is not an
audible, controller, multi-course or release acceptance test. The Guest finish
path still needs its own non-rewarding result behavior.

Independent [Step](../../review/implementation/quick-race-refusal-step-20261205.md)
and [Mistral](../../review/implementation/quick-race-refusal-mistral-20261205.md)
reviews found the load-refusal gap, which was fixed and received a
[scoped Step recheck](../../review/implementation/quick-race-load-refusal-step-20261205.md).
Mistral's initial broad claim that all unguarded credit entry was closed did
not include that gap. The scoped review described an isolated-HOME runner, but
the coordinator ran Godot directly using distinct project names and private
temporary/XDG paths without overriding `HOME`. Its red-source provenance note
predated the retained exact red copy described above.
