class_name AudioDirector
extends RefCounted
## Deterministic shared eight-car mix targets, without an audio backend.
##
## The caller owns simulation and rendering. It passes complete listener and car
## records; this component never reads or writes a scene, stream, player or
## simulation object. `update()` validates the entire mix before committing any
## output. Targets live in 32 preallocated voice slots and can be consumed by a
## backend. No update allocates containers or renders audio.
##
## Sixteen slots are reserved for the eight engine/tire pairs. The other sixteen
## belong to the documented global 32-voice budget (debris/impacts/UI/etc.); the
## director does not activate them. Full participation therefore uses 16 voices
## and exposes 16 total headroom, all of it in the non-audio reservation.
##
## Priority is descending caller priority, then descending attenuated loudness,
## then ascending car ID, then engine before tire. Each update rebuilds the
## admission decision deterministically. Retained slot indices are stable for an
## unchanged priority order; changes need not preserve a backend playhead, which
## is an adapter concern. The director never starts or restarts anything.
##
## Coefficients are provisional laboratory choices. Headless numeric targets do
## not establish audible quality, speaker output, four-player presentation or
## M3 acceptance.

const MAX_CARS := 8
const VOICES_PER_CAR := 2
const AUDIO_VOICE_BUDGET := 16
const GLOBAL_VOICE_BUDGET := 32
const RESERVED_OTHER_VOICES := GLOBAL_VOICE_BUDGET - AUDIO_VOICE_BUDGET
const MAX_POSITION_MAGNITUDE := 1.0e6
const MAX_SPEED_M_S := 1000.0
const MAX_SLIP_DEG := 360.0
const MAX_INPUT_GAIN := 1.0e6
const MAX_PRIORITY := 1000000
const SOURCE_PEAK_ASSUMPTION := 1.0
const PEAK_CEILING := 0.89
const SILENCE_LINEAR := 1.0e-4
const MIN_VOLUME_DB := -80.0
const SPEED_FULL_M_S := 65.0
const TIRE_SPEED_GATE_M_S := 3.0
const TIRE_SPEED_REFERENCE_M_S := 30.0
const TIRE_SLIP_THRESHOLD_DEG := 2.0
const TIRE_SLIP_FULL_DEG := 35.0
const REFERENCE_DISTANCE_M := 10.0
const ROLLOFF_DISTANCE_M := 80.0
const FAR_GAIN := 0.02
const FRONT_GAIN := 1.0
const BEHIND_GAIN := 0.35
const SIDE_GAIN := 0.5

enum VoiceKind { ENGINE, TIRE }


class ListenerRecord extends RefCounted:
	var position_m := Vector3.ZERO
	var forward := Vector3.FORWARD

	func is_valid() -> bool:
		return CarMixRecord._valid_vector(position_m) and CarMixRecord._valid_vector(forward) and forward.length_squared() > 1.0e-12


class CarMixRecord extends RefCounted:
	var car_id := -1
	var priority := 0
	var position_m := Vector3.ZERO
	var speed_m_s := 0.0
	var slip_deg := 0.0
	var throttle := 0.0
	var grounded := true
	var engine_requested := true
	var tire_requested := true
	var engine_input_gain := 1.0
	var tire_input_gain := 1.0

	func is_valid() -> bool:
		return (
			car_id >= 0 and car_id < AudioDirector.MAX_CARS
			and priority >= -AudioDirector.MAX_PRIORITY
			and priority <= AudioDirector.MAX_PRIORITY
			and _valid_vector(position_m)
			and _valid_number(speed_m_s) and absf(speed_m_s) <= AudioDirector.MAX_SPEED_M_S
			and _valid_number(slip_deg) and absf(slip_deg) <= AudioDirector.MAX_SLIP_DEG
			and _valid_number(throttle) and throttle >= 0.0 and throttle <= 1.0
			and _valid_number(engine_input_gain)
			and engine_input_gain >= 0.0 and engine_input_gain <= AudioDirector.MAX_INPUT_GAIN
			and _valid_number(tire_input_gain)
			and tire_input_gain >= 0.0 and tire_input_gain <= AudioDirector.MAX_INPUT_GAIN
		)

	static func _valid_number(value: float) -> bool:
		return not is_nan(value) and not is_inf(value)

	static func _valid_vector(value: Vector3) -> bool:
		return (
			_valid_number(value.x) and _valid_number(value.y) and _valid_number(value.z)
			and absf(value.x) <= AudioDirector.MAX_POSITION_MAGNITUDE
			and absf(value.y) <= AudioDirector.MAX_POSITION_MAGNITUDE
			and absf(value.z) <= AudioDirector.MAX_POSITION_MAGNITUDE
		)


## Read-only-by-convention target exposed for backend introspection. Callers
## must use the getters below rather than changing a committed slot.
class VoiceTarget extends RefCounted:
	var slot := -1
	var active := false
	var car_id := -1
	var kind := VoiceKind.ENGINE
	var gain := 0.0
	var pitch := 1.0
	var volume_db := MIN_VOLUME_DB
	var priority := 0
	var stream_token := -1


var _listener := ListenerRecord.new()
var _cars: Array[CarMixRecord] = []
var _pending_cars: Array[CarMixRecord] = []
var _voices: Array[VoiceTarget] = []
var _configured := false
var _paused := false
var _muted := false
var _last_error := ""
var _revision := 0
var _active_voices := 0
var _voice_budget := AUDIO_VOICE_BUDGET
var _peak_estimate := 0.0
var _limiter_gain := 1.0
var _evicted_requests := 0
var _last_distance := 0.0
var _last_orientation_gain := 1.0


func _init() -> void:
	for i in range(MAX_CARS):
		_cars.append(CarMixRecord.new())
	_pending_cars.resize(MAX_CARS)
	for i in range(MAX_CARS):
		_pending_cars[i] = CarMixRecord.new()
	_voices.resize(GLOBAL_VOICE_BUDGET)
	for i in range(GLOBAL_VOICE_BUDGET):
		var voice := VoiceTarget.new()
		voice.slot = i
		_voices[i] = voice


## Explicit setup is idempotent and validates any supplied configuration.
## `setup(listener, cars)` requires exactly eight unique car records. No record
## is retained or modified; the director stores only scalar/vector values.
func setup(listener, cars, voice_budget: int = AUDIO_VOICE_BUDGET) -> bool:
	if _configured:
		return true
	if voice_budget < 1 or voice_budget > AUDIO_VOICE_BUDGET:
		return _reject("voice_budget must be between 1 and 16")
	if listener == null or not listener is ListenerRecord:
		return _reject("setup listener must be a ListenerRecord")
	if not listener.is_valid():
		return _reject("setup listener has nonfinite/overflowed position or zero/nonfinite forward")
	if cars == null or cars.size() != MAX_CARS:
		return _reject("setup requires exactly eight CarMixRecord entries")
	var seen := 0
	for entry in cars:
		if entry == null or not entry is CarMixRecord:
			return _reject("setup cars must contain only CarMixRecord entries")
		if not entry.is_valid():
			return _reject("setup car %d has invalid fields" % entry.car_id)
		var bit: int = 1 << int(entry.car_id)
		if (seen & bit) != 0:
			return _reject("setup has duplicate car_id %d" % entry.car_id)
		seen |= bit
	if seen != 255:
		return _reject("setup car IDs must cover 0 through 7 exactly")
	# Enable target rebuilding for this validated first commit. _accept()
	# refuses before any mutation, so failure simply leaves the director inert.
	_voice_budget = voice_budget
	_configured = true
	if not _accept(listener, cars):
		_configured = false
		return false
	_last_error = ""
	return true


## Atomically replace the complete listener/car mix. Empty participation is
## represented by both request flags false, never by omitting cars. Any bad
## entry preserves every voice target, counters and revision from the last
## accepted complete mix. Returns false and records an actionable reason.
func update(listener, cars) -> bool:
	if not _configured:
		return _reject("update requires successful setup first")
	if not _accept(listener, cars):
		return false
	_last_error = ""
	return true


func set_paused(value: bool) -> void:
	_paused = value
	_rebuild_targets()


func set_muted(value: bool) -> void:
	_muted = value
	_rebuild_targets()


func is_paused() -> bool:
	return _paused


func is_muted() -> bool:
	return _muted


func is_setup_complete() -> bool:
	return _configured


func get_last_error() -> String:
	return _last_error


func get_revision() -> int:
	return _revision


func get_active_voice_count() -> int:
	return _active_voices


func get_total_voice_headroom() -> int:
	return GLOBAL_VOICE_BUDGET - _active_voices


func get_reserved_other_headroom() -> int:
	return RESERVED_OTHER_VOICES + AUDIO_VOICE_BUDGET - _active_voices


func get_voice_budget() -> int:
	return _voice_budget


func get_unused_slot_count() -> int:
	return _voice_budget - _active_voices


func get_peak_estimate() -> float:
	return _peak_estimate


func get_limiter_gain() -> float:
	return _limiter_gain


func get_evicted_request_count() -> int:
	return _evicted_requests


func get_voice(slot: int) -> VoiceTarget:
	if slot < 0 or slot >= GLOBAL_VOICE_BUDGET:
		return null
	return _voices[slot]


## Return the committed mix as scalar values. Introspection allocates; update
## does not. Tests use this only at measurement boundaries.
func get_snapshot() -> Dictionary:
	var targets: Array[Dictionary] = []
	for voice in _voices:
		targets.append({
			"slot": voice.slot, "active": voice.active, "car_id": voice.car_id,
			"kind": voice.kind, "gain": voice.gain, "pitch": voice.pitch,
			"volume_db": voice.volume_db, "priority": voice.priority,
			"stream_token": voice.stream_token,
		})
	return {
		"revision": _revision, "active_voices": _active_voices,
		"total_headroom": get_total_voice_headroom(),
		"reserved_other_headroom": get_reserved_other_headroom(),
		"voice_budget": _voice_budget, "unused_slots": get_unused_slot_count(), "peak": _peak_estimate,
		"limiter_gain": _limiter_gain, "evicted": _evicted_requests,
		"listener_position": _listener.position_m, "listener_forward": _listener.forward,
		"targets": targets,
	}


## Clear pause/mute and all accepted targets. Configuration is discarded; setup
## must be called again. Repeated calls are safe.
func teardown() -> void:
	_configured = false
	_paused = false
	_muted = false
	_last_error = ""
	_revision += 1
	_active_voices = 0
	_voice_budget = AUDIO_VOICE_BUDGET
	_peak_estimate = 0.0
	_limiter_gain = 1.0
	_evicted_requests = 0
	_listener = ListenerRecord.new()
	for i in range(MAX_CARS):
		_cars[i] = CarMixRecord.new()
	for voice in _voices:
		voice.active = false
		voice.car_id = -1
		voice.gain = 0.0
		voice.pitch = 1.0
		voice.volume_db = MIN_VOLUME_DB
		voice.stream_token = -1


func _accept(listener, cars) -> bool:
	if listener == null or not listener is ListenerRecord:
		return _reject("listener must be a ListenerRecord")
	if not listener.is_valid():
		return _reject("listener has nonfinite/overflowed position or zero/nonfinite forward")
	if cars == null or cars.size() != MAX_CARS:
		return _reject("mix requires exactly eight complete CarMixRecord entries")
	var seen := 0
	for i in range(MAX_CARS):
		var entry = cars[i]
		if entry == null or not entry is CarMixRecord:
			return _reject("car[%d] must be a CarMixRecord" % i)
		if not entry.is_valid():
			return _reject("car[%d] id=%d has invalid/out-of-range fields" % [i, entry.car_id])
		var bit: int = 1 << int(entry.car_id)
		if (seen & bit) != 0:
			return _reject("duplicate car_id %d; all eight IDs must be unique" % entry.car_id)
		seen |= bit
	if seen != 255:
		return _reject("car IDs must cover 0 through 7 exactly")
	# Commit only after all validation. Copy scalars into fixed preallocated
	# records; neither the caller's array nor any of its records is retained.
	_listener.position_m = listener.position_m
	_listener.forward = listener.forward
	for i in range(MAX_CARS):
		_copy_car(_cars[i], cars[i])
	_revision += 1
	_rebuild_targets()
	return true


func _copy_car(destination: CarMixRecord, source: CarMixRecord) -> void:
	destination.car_id = source.car_id
	destination.priority = source.priority
	destination.position_m = source.position_m
	destination.speed_m_s = source.speed_m_s
	destination.slip_deg = source.slip_deg
	destination.throttle = source.throttle
	destination.grounded = source.grounded
	destination.engine_requested = source.engine_requested
	destination.tire_requested = source.tire_requested
	destination.engine_input_gain = source.engine_input_gain
	destination.tire_input_gain = source.tire_input_gain


## No containers, record construction, sorting or backend calls. The 16
## candidates are visited in deterministic rank order using repeated selection.
func _rebuild_targets() -> void:
	for voice in _voices:
		voice.active = false
		voice.car_id = -1
		voice.gain = 0.0
		voice.pitch = 1.0
		voice.volume_db = MIN_VOLUME_DB
		voice.stream_token = -1
	_active_voices = 0
	_evicted_requests = 0
	_peak_estimate = 0.0
	_limiter_gain = 1.0
	if not _configured:
		return
	for i in range(MAX_CARS):
		var car := _cars[i]
		var distance := _distance_to(car.position_m)
		var orientation := _orientation_gain(car.position_m)
		var attenuation := _distance_gain(distance) * orientation
		_pending_cars[i].car_id = car.car_id
		_pending_cars[i].position_m = car.position_m
		_pending_cars[i].speed_m_s = car.speed_m_s
		_pending_cars[i].slip_deg = car.slip_deg
		_pending_cars[i].throttle = car.throttle
		_pending_cars[i].grounded = car.grounded
		_pending_cars[i].engine_requested = car.engine_requested
		_pending_cars[i].tire_requested = car.tire_requested
		_pending_cars[i].priority = car.priority
		_pending_cars[i].engine_input_gain = car.engine_input_gain * _engine_level(car) * attenuation
		_pending_cars[i].tire_input_gain = car.tire_input_gain * _tire_level(car) * attenuation
		if _active_voices == 0:
			_last_distance = distance
			_last_orientation_gain = orientation
	# Every source is represented by exactly one of 16 candidates. Selection
	# includes request flags, so optional tire/engine participation can evict.
	var admitted := 0
	for rank in range(_voice_budget):
		var selected := -1
		var selected_kind := VoiceKind.ENGINE
		for i in range(MAX_CARS):
			var car := _cars[i]
			if car.engine_requested and _pending_cars[i].engine_requested:
				if _candidate_better(i, VoiceKind.ENGINE, selected, selected_kind):
					selected = i
					selected_kind = VoiceKind.ENGINE
			if car.tire_requested and _pending_cars[i].tire_requested:
				if _candidate_better(i, VoiceKind.TIRE, selected, selected_kind):
					selected = i
					selected_kind = VoiceKind.TIRE
		if selected < 0:
			break
		if selected_kind == VoiceKind.ENGINE:
			_pending_cars[selected].engine_requested = false
		else:
			_pending_cars[selected].tire_requested = false
		# Selected is a fixed-array position, not the public car identity.
		var selected_car := _cars[selected]
		var voice := _voices[admitted]
		voice.active = true
		voice.car_id = selected_car.car_id
		voice.kind = selected_kind
		voice.priority = selected_car.priority
		voice.pitch = _engine_pitch(selected_car) if selected_kind == VoiceKind.ENGINE else 1.0
		var source_gain: float = (
			_pending_cars[selected].engine_input_gain
			if selected_kind == VoiceKind.ENGINE
			else _pending_cars[selected].tire_input_gain
		)
		voice.gain = source_gain
		voice.stream_token = selected_car.car_id * VOICES_PER_CAR + int(selected_kind)
		voice.volume_db = MIN_VOLUME_DB
		_peak_estimate += source_gain * SOURCE_PEAK_ASSUMPTION
		admitted += 1
		_active_voices = admitted
	for i in range(MAX_CARS):
		if _cars[i].engine_requested and _pending_cars[i].engine_requested:
			_evicted_requests += 1
		if _cars[i].tire_requested and _pending_cars[i].tire_requested:
			_evicted_requests += 1
	_limiter_gain = minf(1.0, PEAK_CEILING / maxf(_peak_estimate, 1.0e-12))
	for i in range(AUDIO_VOICE_BUDGET):
		var voice := _voices[i]
		if not voice.active:
			continue
		voice.gain *= _limiter_gain
		if _paused or _muted:
			voice.gain = 0.0
		voice.volume_db = MIN_VOLUME_DB if voice.gain <= SILENCE_LINEAR else clampf(linear_to_db(voice.gain), MIN_VOLUME_DB, 0.0)
	_peak_estimate *= _limiter_gain


## Greater priority wins; then louder; then lower ID; then engine. The selected
## flags use the caller's requested flags, while the unused flags mark already
## admitted candidates. This keeps the comparison stateless and repeatable.
func _candidate_better(candidate: int, kind: int, selected: int, selected_kind: int) -> bool:
	if selected < 0:
		return true
	var candidate_car := _cars[candidate]
	var selected_car := _cars[selected]
	if candidate_car.priority != selected_car.priority:
		return candidate_car.priority > selected_car.priority
	var candidate_loudness: float = (
		_pending_cars[candidate].engine_input_gain
		if kind == VoiceKind.ENGINE else _pending_cars[candidate].tire_input_gain
	)
	var selected_loudness: float = (
		_pending_cars[selected].engine_input_gain
		if selected_kind == VoiceKind.ENGINE else _pending_cars[selected].tire_input_gain
	)
	if candidate_loudness != selected_loudness:
		return candidate_loudness > selected_loudness
	if candidate_car.car_id != selected_car.car_id:
		return candidate_car.car_id < selected_car.car_id
	return kind < selected_kind


static func _copy_finite_vector(value: Vector3) -> Vector3:
	return Vector3(
		clampf(value.x, -MAX_POSITION_MAGNITUDE, MAX_POSITION_MAGNITUDE),
		clampf(value.y, -MAX_POSITION_MAGNITUDE, MAX_POSITION_MAGNITUDE),
		clampf(value.z, -MAX_POSITION_MAGNITUDE, MAX_POSITION_MAGNITUDE)
	)


func _distance_to(position_m: Vector3) -> float:
	return _listener.position_m.distance_to(_copy_finite_vector(position_m))


func _orientation_gain(position_m: Vector3) -> float:
	var offset := _copy_finite_vector(position_m) - _listener.position_m
	if offset.length_squared() <= 1.0e-12:
		return FRONT_GAIN
	var direction := offset.normalized()
	var facing := direction.dot(_listener.forward.normalized())
	return clampf(SIDE_GAIN + 0.5 * facing, BEHIND_GAIN, FRONT_GAIN)


func _distance_gain(distance_m: float) -> float:
	if distance_m <= REFERENCE_DISTANCE_M:
		return FRONT_GAIN
	var fraction := clampf(
		(distance_m - REFERENCE_DISTANCE_M) / (ROLLOFF_DISTANCE_M - REFERENCE_DISTANCE_M),
		0.0, 1.0
	)
	return lerpf(FRONT_GAIN, FAR_GAIN, fraction)


static func _engine_pitch(car: CarMixRecord) -> float:
	var normalized := clampf(absf(car.speed_m_s) / SPEED_FULL_M_S, 0.0, 1.0)
	return pow(240.0 / 55.0, normalized) * (1.0 + 0.25 * car.throttle)


static func _engine_level(car: CarMixRecord) -> float:
	var normalized := clampf(absf(car.speed_m_s) / SPEED_FULL_M_S, 0.0, 1.0)
	return 0.18 + 0.82 * clampf(0.35 * normalized + 0.65 * car.throttle, 0.0, 1.0)


static func _tire_level(car: CarMixRecord) -> float:
	if not car.grounded:
		return 0.0
	var slip := clampf(absf(car.slip_deg) / TIRE_SLIP_FULL_DEG, 0.0, 1.0)
	var speed := clampf(
		(absf(car.speed_m_s) - TIRE_SPEED_GATE_M_S)
		/ (TIRE_SPEED_REFERENCE_M_S - TIRE_SPEED_GATE_M_S), 0.0, 1.0
	)
	return smoothstep(TIRE_SLIP_THRESHOLD_DEG / TIRE_SLIP_FULL_DEG, 1.0, slip) * speed


func _reject(reason: String) -> bool:
	_last_error = reason
	return false
