# Career cup save/resume lab

Run from the archive root:

```sh
tools/career_cup_lab/run_validation.sh
```

The runner requires Godot `4.7.2.stable.official.ed1daf0bf` (override with
`ROADSTORM_GODOT`), stages only `src`, `content` and this lab into a temporary
directory under `career-cup-lab-job/`, and redirects cache/config/data/home and
temporary paths there. It retains `import.log` and `validation.log` in that job
directory and bounds each Godot process to 45 seconds.

`validate_career_cup.gd` uses real `ProfileSession` saves and reopened files.
Each section runs independently, so a script abort in one is reported as a
missing section marker rather than hiding the others.

- `e2e`: start Coastal Cup with a fixed eight-participant roster, save and
  reopen the active track, refuse a human DNF, a forged classification and a
  stale token, then complete two ordered events, the first with a classified AI
  DNF. The final candidate must contain the race credits, 20 human cup points,
  and the earned Trailbox and Longshot awards. An identical duplicate is
  idempotent and a conflicting duplicate refused. The negative control attempts
  Skyline Cup while Highlands is still locked. It also checks the unchanged
  legacy v2 seal, explicit conservative legacy completion migration through a
  real save, and existing v1 migration.
- `defect-1`: the schema accepts classified AI DNFs; the completeness check
  runs after both `finish_order` and `dnf` were walked.
- `defect-2`: malformed roster, result and metadata containers and elements are
  refused without a script error or a false pass.
- `defect-3`: a partial active track is neither a prerequisite nor an award;
  a completed track needs every scheduled round, a place derived from its
  results, and unlocks bounded by the catalog thresholds; legacy three-field
  rows keep their closure.
- `defect-4`: a solo Quick Race that advances the event sequence leaves the cup
  token stale; `resume` reports it, `rebind_pending` publishes a fresh sealed
  candidate that preserves points and results, and old tokens, duplicates and
  conflicting prior completions stay safe.
- `defect-5`: restarting a completed cup is an explicit refusal; legacy
  partial rows are still replaced and the next cup still opens.
- `defect-6`: results are bound to the round's scheduled course, the catalog
  lap count and the exact pending token of the matching profile.

This is a service contract lab, not gameplay or UI verification. It does not
launch races, test power-loss durability, or validate non-macOS platforms.
