# Time Attack rules

The pure session starts a flying lap at the run-up finish crossing and
times it in absolute race microseconds. Ordered legal travel crossings
close the lap. Missed or reversed gates, resets and identity changes
invalidate attempts. The record identity includes the car, loadout hash,
assists, course and engine/handling revisions. Its hash survives dictionary
key reordering.

Only the balanced starter at stock levels with Standard assists can receive
standard medals. Exact thresholds use the measured reference's median.
A missing reference leaves standard medals pending. Other identities keep
separate times. Time Attack grants zero credits.

The pin passed 65 checks and its deliberate exit-3 control. Eight new checks
failed on the original candidate. They cover canonical record identity,
harmless reapplication of the same configuration and custom identity
exclusion from standard medals. The regression suite uses synthetic
reference timings. Runtime wiring, measured standards, records and ghosts
remain separate work.

Logs are under `work/agents/continuation-20261203/j56-time-attack/`.
