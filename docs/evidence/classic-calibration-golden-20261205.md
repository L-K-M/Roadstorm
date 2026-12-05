# Classic calibration recipe expectations

The Classic calibration lab's three fixed expectations for the Comet starter
recipe still described the older steering model. Commit `e9729b2` deliberately
retuned its grip yaw gain from 2.4 to 0.12, drift yaw gain from 1.4 to 0.12,
and drift lateral damping from 0.28 to 3.0. The provisional handling decision
record explains the units and invalidates steering-dependent measurements from
the old model; it preserves the zero-steer calibration speed profiles.

The lab now checks the three values in the current committed Comet recipe. It
does not change the recipe, motor, physics, or handling freeze. Before this
change the lab failed exactly those three of 4,133 checks on both the baseline
and the planning-rollback candidate. The private corrected snapshot passed
4,133 checks; the coordinator independently reran it and repeated the test
on a fresh archive of `27bf3b4` with the three-line correction. Both corrected
runs passed without engine script errors using pinned Godot 4.7.2 on macOS
ARM64. This is a lab repair, not a new handling benchmark or acceptance.

StepFun Step 5 prepared the private patch. Fresh read-only StepFun Step 5 and
Mistral Large 4 sessions independently checked the patch and decision record;
StepFun's review was a separate session using the same model family as the
author. Both found no defects within their stated static scopes: [StepFun](../../review/implementation/classic-calibration-step-20261205.md)
and [Mistral](../../review/implementation/classic-calibration-mistral-20261205.md).
Historical steering/drift measurements remain historical and are not revived
by this correction. Source snapshots, logs and the patch are under ignored
`work/agents/resume-calibration-fix/`.
