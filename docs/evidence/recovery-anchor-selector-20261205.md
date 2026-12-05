# Pure recovery anchor selection

The selector chooses the latest eligible, unoccupied caller-supplied anchor at
or behind committed progress and an optional missed-gate cap. It validates the
entire request before selection, uses a stable ID to break equal-distance ties,
returns `HOLD` when no candidate qualifies, and copies returned data. Callers
must provide lap-expanded distances and real static-clear and occupancy
evidence; this component does not establish that evidence or move a car.

Pinned Godot 4.7.2 on macOS passed seven focused cases and 378 checks. Removing
the occupied-candidate filter caused three expected failures without a script
error. A review found that integers above 2^53 could round across a limit; four
new checks failed before the guard and passed afterward. The corrected selector
refuses those integers before conversion.

Independent [Step](../../review/implementation/recovery-anchor-step-20261205.md)
and [Mistral](../../review/implementation/recovery-anchor-mistral-20261205.md)
reviews covered the selector; a [scoped Step recheck](../../review/implementation/recovery-anchor-precision-step-20261205.md)
covered the precision correction. The implementation report described testing
as pending because it was written before the coordinator ran these checks.
Live recovery, actual occupancy/static queries, rollback, timing, immunity and
mode behavior remain open.
