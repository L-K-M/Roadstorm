# Open-course Jolt start-grid correction

The prior open-course Jolt setup placed every negative grid row at the start
line. A real six-car open-straight reproduction then refused the first tick
because its bodies could not be projected back onto the route. The source
also had no road collision behind the start line.

The candidate extends the first course frame backwards over the bounded grid,
bakes a visible road approach with matching static collision, and projects its
negative stations onto a bounded virtual route segment. Closed-course scene
serialization is unchanged in the checked fixture. Open-course placement uses
the full banked road frame, and its support threshold accounts for the rise
needed by an upright box on a banked grade. The static-safe placement check
continues to reject overlapping hulls. The virtual rear-boundary rule only
applies while the previous route cursor is negative: a regression showed the
broader rule could reject an authored hairpin behind the starting tangent.
The virtual candidate itself also enforces the local search radius: a separate
regression showed that a positive cursor could otherwise jump to a distant
part of the virtual segment. Both the ordinary and permissive-distance
controls failed before the guard and passed after it.

A motion review also found an existing terminal-speed fall bug, and a possible
stale support result when an open-course route change changes the support
threshold at the same pose. Both were reproduced in the real-Jolt laboratory:
the old code failed the fall and cache assertions, while the corrected code
passes. The support threshold is now included in the cache key, and terminal
velocity continues to produce downward motion.

On a fresh source export based on `08ec77a`, the pinned-engine runner passed
157 route checks, 60 scene-geometry checks, and 65 flat plus 67 banked/graded
eight-car Jolt checks. The Jolt cases include a stationary first tick with no
initial projection credit, airborne sensing, terminal-speed descent, grid
spacing, static road ownership and racing through the line with zero
invalid-world recoveries. The banked fixture also checks cache invalidation.
The route regression for the hairpin failed before the narrowing fix and
passed after it; the overlapping-triangle validation control likewise failed
before its fix and passed after. A valid non-axis-aligned unit frame exposed
float drift from normalizing descriptor axes twice: the earlier validator
rejected the baker's own mesh, while the corrected validator uses the exact
baked axes and passes the regression. The existing open baker suite passed 1,721
checks with its expected road-owner count updated for the new approach.

The existing 120-tick closed-course Jolt trace on the prior candidate matched
the `08ec77a` baseline byte for byte, SHA-256
`9e00cfa1592bc55206c4b6f73c9316639096ecc9fb9d2e7a066fcabaee419071`.
The final trace matched as well. The strict build result is recorded below. The macOS-local runner pins the verified local binary digest. It
rejects a Git checkout, a scratch directory inside its source, and a
wrong engine. It retains logs but removes its own project and cache copies.

Independent Mistral geometry and motion inspections were completed on private
snapshots. The motion report identified the two reproduced defects above;
a scoped follow-up inspected the corrections. The follow-up cites a stale
53-check banked run; the exact final source instead passed 67 checks. A Step
review timed out. An independent GLM attempt also timed out before a verdict;
its partial observation led to the normalization regression and fix. The
missing independent-model verdict was waived under the user's direction, not
counted as an approval. The scoped geometry recheck is recorded below.

These are technical checks, not a four-player visual assessment, complete
handling acceptance, an eight-car performance-budget result or release
approval. The 0.8 m open-course footprint-rise cap and the 0.4 m support
margin remain bounded development parameters; terrain beyond the exercised
flat and banked/graded fixtures has not been accepted by these tests.

The v2 strict build passed before the normalization and final route-bound fixes.
A v3 strict build passed all seven engine checks but failed two export-lock
self-tests after a stopped watchdog waited for its full 300-second timeout.
The v4 strict build, which has the final runtime source and differs from the
final v5 archive only in the additional route test assertion, is still
running. The final v5 focused runner and scan passed. The closed trace cited
above was run on v4; its runtime source is byte-identical to v5. A separate
CI watchdog correction is in progress; no broad-build pass is claimed for v5.

The [geometry review](../../review/implementation/open-grid-geometry-mistral-20261205.md),
[motion review](../../review/implementation/open-grid-motion-mistral-20261205.md),
[motion recheck](../../review/implementation/open-grid-motion-recheck-mistral-20261205.md),
[geometry recheck](../../review/implementation/open-grid-geometry-recheck-mistral-20261205.md),
and [search recheck](../../review/implementation/open-grid-search-recheck-mistral-20261205.md)
are scoped static Mistral inspections, not independent approvals by two
models of the final source.
