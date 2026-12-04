class_name StormpeakTurbineAnimation
extends Node3D

## Visual-only owner for the three authored turbine rotors. All pivots and
## meshes are cached at construction; advancing time only updates three angles.

const DEFAULT_PERIOD_S := 5.0
const SPEED_DEG_PER_S := 360.0

var period_s := DEFAULT_PERIOD_S
var paused := false
var _elapsed_s := 0.0
var _pivots: Array[Node3D] = []
var _phases: Array[float] = []

func configure(p_period_s: float) -> void:
	period_s = p_period_s if p_period_s > 0.0 else DEFAULT_PERIOD_S

func _ready() -> void:
	set_process(false)
	# Geometry constructs these children before the owner enters the tree.
	for index in range(get_child_count()):
		var pivot := get_child(index) as Node3D
		if pivot == null:
			continue
		_pivots.append(pivot)
		_phases.append(float(pivot.get_meta(&"rotor_phase", 0.0)))
		pivot.rotation_degrees.x = fposmod(_phases[-1] + SPEED_DEG_PER_S * _elapsed_s / period_s, 360.0)
	set_process(true)

func _process(delta: float) -> void:
	if not paused:
		advance(delta)

func advance(delta: float) -> void:
	if paused or delta < 0.0 or _pivots.is_empty():
		return
	sample_at(_elapsed_s + delta)

func set_scenic_paused(value: bool) -> void:
	paused = value

func sample_at(elapsed_s: float) -> void:
	_elapsed_s = fposmod(maxf(0.0, elapsed_s), period_s)
	var turn := SPEED_DEG_PER_S * _elapsed_s / period_s
	for index in range(_pivots.size()):
		_pivots[index].rotation_degrees.x = fposmod(_phases[index] + turn, 360.0)
