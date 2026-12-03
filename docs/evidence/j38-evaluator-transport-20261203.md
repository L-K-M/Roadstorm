# M4B development dry-run evidence repair

The real, unfrozen no-optimization run at `2e735f4` rejected its midpoint
matrix. Pinned Godot transports numeric counters through JSON as doubles.
Python now accepts finite, integral nonnegative values within the exact
transport range, while retaining boolean, identity and binding checks.
The Python regression captures an actual producer row. The earlier
implementation failed that regression with 1,136 schema errors.

The run also exposed an evaluation script error. RaceSimulation exports its
normalized options under `standard_finish_deadline_seconds`; the episode
report now reads that key while retaining the published evidence field name.
The fixture missed-gate reset now checks its actual 148 m anchor on the
reset tick and checks for advancement only on later ticks.

The 26 Python callback tests and the GDScript matrix self-test's 81 checks
passed. The evaluator passed 5,810 checks including real episodes and the
mechanical-deadline regression. No optimizer ran. A fresh complete
development dry run, a frozen candidate and the two checkpoint reviews are
required before training. The optional backend still misses its budget.

Artifacts live under
`work/agents/continuation-20261203/j38-json-integer-repair/`.

## Real development rerun

On `d400b25877c92a6e0072c012cfb1f4f369525fe2` the check-only run
completed eight rollout decisions and all 54 learned midpoint rows.
The matrix passed 742 checks. It records no optimization and identifies
the inherited untracked music candidate. The ledger records
`launch_evidence=false`. Its output is in
`work/agents/continuation-20261203/j38-development-dry-run2/run/`.
