# Recheck of the interrupted profile recovery candidate

StepFun 5 Preview and GLM 5.4 independently reproduced the 262 storage
checks and the 68 runtime and 44 menu checks on `3742bf3`. Both reproduced
preservation when promoting from backup and the ability to retry an explicit
conflict choice after interruption.

StepFun requested changes after reproducing a menu that retained and could
resurrect a deleted profile. It also observed that a failed save omitted the
path of its preserved temporary file. GLM passed the repaired storage scope
and found that explicit quarantine could incorrectly report a newly restored
profile as created. The coordinator reproduced the deletion failure and
added coverage for all three findings. The repaired menu opens fresh defaults
after a confirmed missing profile, blocks a stale save before reload,
preserves evidence diagnostics on write failure, and refuses explicit
quarantine when a valid profile appears. The pinned macOS suite verifies
78 runtime and 44 menu assertions with both deliberate failure controls.

The completed rechecks are [StepFun 5 Preview](../../review/implementation/checkpoint-3742bf3-step-5-preview.md)
and [GLM 5.4](../../review/implementation/checkpoint-3742bf3-glm-5-4.md).
The amended candidate still requires a scoped independent recheck.
Power-loss durability and safe automatic stale-owner verification outside
the observed test process remain open.

## Scoped rechecks and process witness correction

The StepFun 5 Preview and GLM 5.4 rechecks of `edd3c91` independently
reproduced the repaired menu outcomes. They also found that the runtime lab
omitted an await on its two-instance test. Some process assertions therefore
never ran, and a child could emit a late error after the parent ended.
The earlier aggregate counts did not establish the two-process result.

The corrected harness awaits the actual child processes with wall-clock
bounds and atomic handoff records. It observes a test child exit while
leaving its lock record, then checks that a separate contender can reclaim
that exact recorded owner under the test verifier. The runner checks all log
streams once the process witnesses and failure controls finish. Four isolated
runs pass 92 runtime and 44 menu checks, both deliberate controls and the
engine error checks. Production profile code is byte-identical to the
rechecked `edd3c91` source. Production automatic death verification and
power-loss durability remain open.

Read the [StepFun recheck](../../review/implementation/checkpoint-edd3c91-step-5-preview.md)
and [GLM recheck](../../review/implementation/checkpoint-edd3c91-glm-5-4.md).
