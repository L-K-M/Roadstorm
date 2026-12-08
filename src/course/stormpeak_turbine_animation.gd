class_name StormpeakTurbineAnimation
extends Node3D

## Visual-only owner for the three authored turbine rotors. All pivots and
## meshes are cached at construction; presenting only updates three angles.
## It has no clock of its own: StormpeakSpectacles poses the rotors from the
## `stormpeak_finale.sp.turbines` phase of the shared race clock, one turn per
## authored period, so they stop while the race is paused.

var _pivots: Array[Node3D] = []
var _phases: Array[float] = []

## Adds a rotor pivot at its fixed phase (degrees about local X). The static
## silhouette at phase zero is the authored one.
func add_rotor(p_pivot: Node3D, p_phase_deg: float) -> void:
	add_child(p_pivot)
	_pivots.append(p_pivot)
	_phases.append(p_phase_deg)
	p_pivot.rotation_degrees.x = p_phase_deg

## Turns every rotor to a phase in [0, 1) of one authored period.
func present(p_phase: float) -> void:
	var turn := 360.0 * fposmod(p_phase, 1.0)
	for index in range(_pivots.size()):
		_pivots[index].rotation_degrees.x = fposmod(_phases[index] + turn, 360.0)
