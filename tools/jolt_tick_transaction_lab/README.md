# Jolt tick transaction lab

These headless checks inject returned failures after coordinated Jolt motion,
including rules failure, a later recovery placement failure and race-state
refusal. They check compensating restoration of race-visible state and retry
parity, plus the fields in the car and rules checkpoints.

Run each script with the pinned Godot binary against an imported private project
copy, for example `godot --headless --fixed-fps 60 --path PROJECT --script
res://tools/jolt_tick_transaction_lab/validate_postcommit.gd`. Also run
`validate_retry.gd` and `validate_checkpoints.gd` in the same way. Check the
summary and engine log for errors as well as the process exit status.

Restoring poses after a failure is compensation, not an atomic Jolt physics
transaction. The race-state check assumes the production `RaceState` contract:
a returned running-tick refusal precedes participant mutation.
