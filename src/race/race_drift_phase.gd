class_name RaceDriftPhase
extends RefCounted
## Committed race adapter for the stock DriftPhaseModel. No scoring or solver.

const DriftPhaseModel := preload("res://src/simulation/drift_phase_model.gd")
const RULE_REVISION := 1

## Stronger stability for a human slot's optional `strong` assist
## (docs/GAME_DESIGN.md:13, "an optional stronger stability setting limits
## extreme yaw"). It starts at the top of the 12-40 degree useful slip band, so
## ordinary drifts are untouched, and ramps to a lower floor over a shorter
## span than Standard's 50-90 degrees. Standard stays the stock tuning that AI
## and calibration drivers use. Changing these values changes Strong records:
## bump `PlayerRoster.ASSIST_TUNING_REVISION` with them.
const STRONG_STABILITY_START_DEG := 40.0
const STRONG_STABILITY_FULL_DEG := 70.0
const STRONG_STABILITY_FLOOR_FACTOR := 0.1


static func tuning() -> DriftPhaseModel.Tuning:
	return DriftPhaseModel.Tuning.new()


## Tuning for a slot stability level, or null for an unknown level. Standard is
## exactly `tuning()`; only the stability fields differ for Strong.
static func tuning_for_assist(p_level: String) -> DriftPhaseModel.Tuning:
	if p_level == PlayerRoster.STABILITY_STANDARD:
		return tuning()
	if p_level != PlayerRoster.STABILITY_STRONG:
		return null
	var strong := tuning()
	strong.stability_start_deg = STRONG_STABILITY_START_DEG
	strong.stability_full_deg = STRONG_STABILITY_FULL_DEG
	strong.stability_floor_factor = STRONG_STABILITY_FLOOR_FACTOR
	return strong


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
