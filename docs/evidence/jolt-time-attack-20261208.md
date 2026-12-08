# Opt-in Jolt Time Attack

An explicitly selected Jolt backend now supports a fresh solo Time
Attack attempt with a physical run-up. RaceWorld accepts a timing
crossing only with a same-tick committed witness for the driver, the
expected gate and its road width. The separate Jolt record identity
leaves medals pending for the stock standard entry until a matching
reference has been measured.

The pinned engine passed 22 focused checks. The real launch seam
under the stock balanced starter measured 123,316 µs. The checks
covered ordinary run-up ticks, the physical starting pose, manual
reset and a stale-witness refusal. The existing kinematic menu,
profile, ghost and full-lap lab passed 37 checks on this candidate.

The probe started on all six courses. On Riviera, the existing
Classic planner's commands produced a complete Jolt flying lap
without repositioning. It accepted all 46 timing gates and measured
97.501822 seconds. With a separate full-throttle driver the car
touched a wall while crossing race gate 18. The backend withheld
the crossing time, so the timed attempt became invalid. The other
five courses have start checks only.

Both reviewers accepted source `93de003` with patch SHA-256
`bc927dad2fc851ad8dff3f14ac2f1cd81515660a9f6186a4d91c92a16012841f`.
The 37-check log named `prior-time-attack-lab.log` is the existing
kinematic lab run on the candidate. A rematch replaces the backend
and starts its logical tick count again.

The review retains conservative timing for contact at a gate. The
current result label groups unavailable timing under missed gates.
Run-up fallback placement, a refused rematch and backend revision
maintenance need further checks before promotion. The production
default, Jolt medal references and release readiness remain separate
gates. The logs and full-lap probes are under
`work/agents/resume-jolt-time-attack-integration/`.
[GLM 5.4 review](../../review/implementation/jolt-time-attack-glm54-20261208.md),
[Mistral Large 4 review](../../review/implementation/jolt-time-attack-mistral-large-20261208.md).
