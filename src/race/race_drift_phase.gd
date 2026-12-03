class_name RaceDriftPhase
extends RefCounted
## Committed race adapter for the stock DriftPhaseModel. No scoring or solver.

const DriftPhaseModel := preload("res://src/simulation/drift_phase_model.gd")
const RULE_REVISION := 1

static func tuning() -> DriftPhaseModel.Tuning:
	return DriftPhaseModel.Tuning.new()


static func reset(p_handbrake: float = 0.0, p_brake: float = 0.0) -> DriftPhaseModel.State:
	var state := DriftPhaseModel.State.new()
	state.previous_handbrake = clampf(p_handbrake, 0.0, 1.0)
	state.previous_brake = clampf(p_brake, 0.0, 1.0)
	return state


## Returns a staged proposal; callers commit only after rules/body acceptance.
## Contact is a safe full-grip setback, not a physics impulse or reward event.
static func propose(
	p_car: CarState,
	p_command: DriverCommand,
	p_state: DriftPhaseModel.State,
	p_previous_forward_speed_m_s: float,
	p_contact: bool,
	p_tuning: DriftPhaseModel.Tuning
) -> Dictionary:
	var state := p_state
	if state == null:
		state = reset(p_command.handbrake, p_command.brake)
	if p_contact:
		state = reset(p_command.handbrake, p_command.brake)
	var impact := maxf(0.0, p_previous_forward_speed_m_s - p_car.forward_speed_m_s())
	var phase := DriftPhaseModel.propose(p_car, p_command, state, p_tuning,
		DriftPhaseModel.DT, impact)
	if phase == null:
		return {"ok": false, "error": "drift phase refused"}
	return {"ok": true, "state": phase.state, "proposal": phase}
