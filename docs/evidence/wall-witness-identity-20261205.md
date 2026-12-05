# Wall witness identity

Base: `8394d60`. The normal and point of a wall contact were selected from one
Jolt collision index, but its collider came from index zero and its shape index
remained -1. The binding now takes collider, shape, normal and point from the
same selected index, skipping a null collider. The selection, movement, masks
and commit code are unchanged. Shape identity intentionally changes impact
coalescing for different shapes on the same collider.

The real-Jolt witness lab passes 28 checks. Before the fix it failed five of
26 checks. Its diagonal multi-contact case selects index 4, shape 1 rather than
index 0, shape 0, but calls the binding seam directly rather than the full
planner. A separate real-Jolt test feeds three committed contacts into the
impact feed, manually repositioning the car between them. Before the fix all
shape indices were -1 and four of 15 checks failed; after it, shapes 0, 0, 1
produce published/coalesced counts 1/0, 0/1, 1/0 and all 16 checks pass. This
does not prove continuous wall following or contact expiry. Neither a
different-collider mismatch nor an all-null collision was reproduced.

A fresh source copy passed strict import and seven discovered engine checks,
plus the 28 witness, 27 static-clip, 445 motion, 410 heading and 132 impact
checks. The final witness fixture adds a guard against dereferencing an absent
segment; an invalid-config mutation produced assertion failures and a summary
without a script error. Final focused tests passed after that change. Scratch
project naming was changed after import to isolate user data. The worker's
unsafe shell wrappers are excluded.

Mistral Large 4 and Step 5 independently reviewed the production fix and found
no blocking issue. Step incorrectly said the main checkout already contained
the fix; the coordinator verified it did not. Step separately reviewed the
final impact test and requested external timeout, error and summary checks.
The existing near-zero wall recovery and race performance problems remain open.
