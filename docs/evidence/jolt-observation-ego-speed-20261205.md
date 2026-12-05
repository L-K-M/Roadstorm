# Observation ego-speed reuse

Base: `510b237`. Each observation already calculates its ego car's forward
and lateral speeds. The neighbor loop now reuses those values rather than
recomputing them for every nearby car. The car state is not changed while an
observation is assembled, and the existing car-state projection functions are
pure. Neighbor objects, ordering, distance filtering and full observation
validation remain in place.

The retained pinned-Godot lab passes 24 checks: ego and neighbor values match
independent calculations, each ego projection is called once, non-finite ego
and neighbor velocities remain invalid, and empty traffic and the exact 70 m
neighbor boundary behave as before. On the baseline, the same lab failed only
the two call-count assertions. A 600-tick six-car Jolt trace, including an
injected recovery, matched the baseline byte-for-byte (SHA-256
`5eaca505cc4e1a4e1dda754224bb48c56755d1db5ec819dc8ce0fda08df237a3`).

A private instrumented baseline measured 10,879 non-replan observations in
354,654 microseconds and 1,000 replan observations in 33,320 microseconds over
1,500 ticks, approximately 0.26 ms per tick in total. This is diagnostic
wall-clock evidence on a shared host, with timing instrumentation; it is not a
release performance measurement or a claim that this change saves that amount.

Mistral Large 4 independently reviewed the change and found the numeric
preservation sound under the documented pure-method and no-mutation
assumptions. Its requested neighbor boundary and invalid-input checks were added, along with
a 600-tick recovery trace and a 1,500-tick race digest. The reviewer also
requested full completed races and repeated stuck/shortcut recovery comparisons.
One completed race now matches as described below; the stuck and shortcut
scenarios and broader seed coverage remain open. StepFun Step 5 and an alternate Z.ai GLM
5.4 review timed out. Under the user's instruction the second review is
waived, not recorded as passed. Local logs and private snapshots are retained
under ignored `work/agents/resume-observation-speed/`.

Four sequential 1,500-tick eight-car samples ran baseline, candidate,
candidate, baseline. All 98 checks passed in each sample; their race digest
`e814d8aa1bce4c393c1587eb2d8af41b56281c5ba9506e4ccee0af617c24561c`
and all non-timing metrics matched. The p99 tick times were 6.795, 6.102,
5.929 and 6.807 ms respectively. The shared host was under varying load; these
samples do not establish a reliable speedup, and all exceed the 4 ms target.
They are scenario tests, not completed races.

A fresh source archive containing the final code passed the pinned-engine
strict import, seven discovered engine checks and both deliberate failure-exit
proofs, followed by the 24-check focused lab without engine errors. The full
tooling self-test suite was not rerun for this slice. Hosted CI for base
`510b237` passed all six jobs (run `47554025326`).

The reviewer report is retained at
[observation-speed-mistral-20261205.md](../../review/implementation/observation-speed-mistral-20261205.md).

## Repeated off-route recoveries

A follow-up 900-tick six-car Jolt comparison forced the same car off route
at ticks 30, 180, 330, 480, 630 and 780. The baseline and candidate trace
files match byte-for-byte (SHA-256
`bd3768cd85b282d28d666063c6472a3efff44b4cea0a9f6a7bb1a9159500a7a3`).
Each injection produced one invalid-world recovery; the post-tick observations
were valid and their reset generation and recovery count increased together
from one through six. Each trace includes per-car ego and neighbor speeds,
commands, rankings, motion summaries and final digest. The generated test
script is reproduced by the retained `repeated-recovery.patch` overlay in
`tools/observation_speed_lab/`; its logs and traces are in ignored
`work/agents/resume-observation-speed/`. This
comparison covers repeated off-route recovery, not the reviewer's separate
stuck and shortcut scenarios or a completed race.

## Completed six-car race comparison

The baseline and candidate each ran a one-lap Riviera race with six AI cars
using the same seed and planner options. Both finished after 11,460 ticks,
with all six classified finishers and no invalid-world recoveries. Their
complete recorded trace files match byte-for-byte (SHA-256
`fb2c3048a5b70a05d7c9c60de7f88513338fe92e972b1c6235dd9f7eeb967675`)
and the final race digest is
`2758fbbbf83c215a5596755a7f7fbabaed642c1ad73dfcf6608965e2759ff0f3`.
Both engine logs contain their successful summaries and no error or warning
lines; the candidate process exited zero. The baseline wrapper then failed
when it assigned to zsh's read-only `status` variable, so its process exit
was not recorded independently. The trace output and completion summary were
already written. The `completed-race.patch` overlay reproduces the exact
script used; the retained traces and logs are under ignored
`work/agents/resume-observation-speed/`. One seed and course do not establish
general race equivalence.
