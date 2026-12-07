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
## The vehicle budget counts playing streams, not admitted sources. A tire or
## ordinary engine voice is one stream. An engine record may request up to
## MAX_ENGINE_STREAMS (a layered engine crossfading two loops); admission then
## reserves the request or whatever remains of the budget, whichever is less,
## and publishes it as the target's `streams` allowance. A backend reports the
## streams it actually holds through set_live_stream_count(); the headroom
## figures use that report, and the reservation until a report arrives.
##
## Category reservations (docs/TECHNICAL_DESIGN.md): a caller that tags every
## car record with an `AudioRole` gets the design's vehicle allocation instead
## of one ranked pool. Admission runs in fixed phases, each ranked by priority
## and loudness as before: local engines (up to LOCAL_ENGINE_STREAMS, each its
## full request), local tires (LOCAL_TIRE_STREAMS), nearby rival engines
## (RIVAL_ENGINE_STREAMS), then any capacity still unreserved is lent to the
## remaining rival engines and tires. A loud rival can therefore never take a
## stream a local engine requested, and a quiet local engine keeps its
## reservation. Lending needs no reclaim step: every update rebuilds admission
## from the local phases down, so a local engine that asks again gets its
## streams back on that update and the total stays within the budget. Records
## left UNASSIGNED (labs that predate the roles) keep the single ranked pool.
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
## Most streams one engine voice may hold: two layers mid-crossfade.
const MAX_ENGINE_STREAMS := 2
## Most cars that may be tagged LOCAL: one per local player.
const MAX_LOCAL_CARS := 4
## Vehicle category reservations from docs/TECHNICAL_DESIGN.md. They add up to
## AUDIO_VOICE_BUDGET; rival tires have no reservation and play only on lent
## capacity.
const LOCAL_ENGINE_STREAMS := 8
const LOCAL_TIRE_STREAMS := 4
const RIVAL_ENGINE_STREAMS := 4
const MAX_POSITION_MAGNITUDE := 1.0e6
const MAX_SPEED_M_S := 1000.0
const MAX_SLIP_DEG := 360.0
const MAX_INPUT_GAIN := 1.0e6
const MAX_PRIORITY := 1000000
## Peak of one admitted voice at unit gain. A layered engine voice keeps the
## sum of its layer amplitudes at or below this (EngineFamilyBank.advance_layers).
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
## Whose sounds a car record carries. Either every record is UNASSIGNED (one
## ranked pool) or none is (category reservations).
enum AudioRole { UNASSIGNED, LOCAL, RIVAL }
## Admission phase that admitted a voice. LENT voices are rival engines or
## tires admitted on capacity that no local or reserved rival voice used.
enum AdmissionPhase { POOLED, LOCAL_ENGINE, LOCAL_TIRE, RIVAL_ENGINE, LENT }
const CATEGORY_PHASES: Array[int] = [
	AdmissionPhase.LOCAL_ENGINE, AdmissionPhase.LOCAL_TIRE, AdmissionPhase.RIVAL_ENGINE, AdmissionPhase.LENT,
]
const POOLED_PHASES: Array[int] = [AdmissionPhase.POOLED]
## Report keys of AdmissionPhase values, in enum order.
const PHASE_NAMES := ["pooled", "local_engine", "local_tire", "rival_engine", "lent"]


class ListenerRecord extends RefCounted:
	## Used only by the multi-listener API; slots may be reordered freely.
	var listener_id := -1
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
	## Streams the engine voice asks for when admitted, 1..MAX_ENGINE_STREAMS.
	var engine_streams := 1
	## AudioDirector.AudioRole of this car's engine and tire.
	var audio_role: int = AudioDirector.AudioRole.UNASSIGNED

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
			and engine_streams >= 1 and engine_streams <= AudioDirector.MAX_ENGINE_STREAMS
			and audio_role >= AudioDirector.AudioRole.UNASSIGNED and audio_role <= AudioDirector.AudioRole.RIVAL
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
	var pan := 0.0
	## Committed drive signals of an admitted engine voice (|speed| and
	## throttle), so a backend can shape a layered engine. Zero otherwise.
	var speed_m_s := 0.0
	var throttle := 0.0
	## Streams reserved for this voice: 1 for a tire, 1..MAX_ENGINE_STREAMS for
	## an engine. A backend must not hold more. Zero when inactive.
	var streams := 0
	## AudioDirector.AdmissionPhase that admitted this voice.
	var phase: int = AudioDirector.AdmissionPhase.POOLED


class MultiListenerMix extends RefCounted:
	var listeners: Array[ListenerRecord] = []
	var mono := false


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
var _reserved_streams := 0
## Streams the backend reported for the current admission, or -1 until then.
var _live_streams := -1
var _peak_estimate := 0.0
var _limiter_gain := 1.0
var _evicted_requests := 0
var _last_distance := 0.0
var _last_orientation_gain := 1.0
var _multi_mode := false
var _mono := false
var _listeners: Array[ListenerRecord] = []
var _desired_gains: Array[float] = []
var _desired_pans: Array[float] = []
var _start_gains: Array[float] = []
var _start_pans: Array[float] = []
var _committed_gains: Array[float] = []
var _committed_pans: Array[float] = []
var _desired_ambience := {}
var _committed_ambience := {}
var _start_ambience := {}
var _transition_elapsed := 0.0
const LAYOUT_SMOOTHING_SECONDS := 0.25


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
	if not _roles_valid(cars):
		return false
	# Enable target rebuilding for this validated first commit. _accept()
	# refuses before any mutation, so failure simply leaves the director inert.
	_voice_budget = voice_budget
	_configured = true
	if not _accept(listener, cars):
		_configured = false
		return false
	_last_error = ""
	return true


## Multi-listener setup is a mutually exclusive mode. Idempotent setup does not
## replace configuration or advance interpolation; teardown is required to switch.
func setup_multi(mix, cars, voice_budget: int = AUDIO_VOICE_BUDGET) -> bool:
	if _configured:
		return _multi_mode
	if not _validate_multi(mix, voice_budget):
		return false
	if not _validate_cars(cars, "setup"):
		return false
	_voice_budget = voice_budget
	_configured = true
	_multi_mode = true
	_mono = mix.mono
	_copy_listeners(mix)
	_copy_cars(cars)
	_revision += 1
	_transition_elapsed = LAYOUT_SMOOTHING_SECONDS
	_capture_transition(true)
	_rebuild_targets()
	_last_error = ""
	return true


## Atomically accept a new desired layout. Existing targets interpolate only
## when advance_multi is called. Invalid input preserves even transition time.
func update_multi(mix, cars) -> bool:
	if not _configured or not _multi_mode:
		return _reject("update_multi requires successful setup_multi first")
	if not _validate_multi(mix, -1) or not _validate_cars(cars, "mix"):
		return false
	_copy_listeners(mix)
	_copy_cars(cars)
	_mono = mix.mono
	_revision += 1
	_capture_transition(false)
	_rebuild_targets()
	_last_error = ""
	return true


## Explicit deterministic smoothing clock. Oversized steps settle, never overshoot.
func advance_multi(delta_seconds: float) -> bool:
	if not _configured or not _multi_mode:
		return _reject("advance_multi requires successful setup_multi first")
	if not CarMixRecord._valid_number(delta_seconds) or delta_seconds < 0.0:
		return _reject("delta_seconds must be finite and nonnegative")
	_transition_elapsed = minf(LAYOUT_SMOOTHING_SECONDS, _transition_elapsed + delta_seconds)
	_rebuild_targets()
	return true


func get_multi_snapshot() -> Dictionary:
	var snapshot := get_snapshot()
	snapshot["mode"] = "multi" if _multi_mode else "single"
	snapshot["mono"] = _mono
	snapshot["transition_seconds"] = _transition_elapsed
	snapshot["ambience"] = _committed_ambience.duplicate()
	snapshot["listeners"] = _listener_snapshots()
	var targets: Array[Dictionary] = []
	for voice in _voices:
		var target: Dictionary = snapshot["targets"][voice.slot]
		target["pan"] = voice.pan
		targets.append(target)
	snapshot["targets"] = targets
	return snapshot


func _listener_snapshots() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for listener in _listeners:
		result.append({"listener_id": listener.listener_id, "position": listener.position_m, "forward": listener.forward})
	return result


func _validate_multi(mix, voice_budget: int) -> bool:
	if mix == null or not mix is MultiListenerMix:
		return _reject("mix must be a MultiListenerMix")
	if mix.listeners == null or mix.listeners.size() < 1 or mix.listeners.size() > 4:
		return _reject("multi mix requires 1 through 4 listeners")
	if voice_budget != -1 and (voice_budget < 1 or voice_budget > AUDIO_VOICE_BUDGET):
		return _reject("voice_budget must be between 1 and 16")
	var ids := {}
	for entry in mix.listeners:
		if entry == null or not entry is ListenerRecord or not entry.is_valid():
			return _reject("multi listeners must be valid ListenerRecord entries")
		if entry.listener_id < 0 or ids.has(entry.listener_id):
			return _reject("listener IDs must be unique and nonnegative")
		ids[entry.listener_id] = true
	if typeof(mix.mono) != TYPE_BOOL:
		return _reject("mix.mono must be bool")
	return true


func _validate_cars(cars, context: String) -> bool:
	if cars == null or cars.size() != MAX_CARS:
		return _reject("%s requires exactly eight CarMixRecord entries" % context)
	var seen := 0
	for i in range(MAX_CARS):
		var entry = cars[i]
		if entry == null or not entry is CarMixRecord:
			return _reject("car[%d] must be a CarMixRecord" % i)
		if not entry.is_valid():
			return _reject("car[%d] has invalid/out-of-range fields" % i)
		var bit: int = 1 << int(entry.car_id)
		if (seen & bit) != 0:
			return _reject("duplicate car_id %d" % entry.car_id)
		seen |= bit
	if seen != 255:
		return _reject("car IDs must cover 0 through 7 exactly")
	return _roles_valid(cars)


## Roles are all UNASSIGNED or all assigned, with at most MAX_LOCAL_CARS LOCAL.
func _roles_valid(cars: Array) -> bool:
	var unassigned := 0
	var local := 0
	for entry: CarMixRecord in cars:
		if entry.audio_role == AudioRole.UNASSIGNED:
			unassigned += 1
		elif entry.audio_role == AudioRole.LOCAL:
			local += 1
	if unassigned != 0 and unassigned != MAX_CARS:
		return _reject("audio roles must be assigned to every car or to none")
	if local > MAX_LOCAL_CARS:
		return _reject("at most %d cars may be LOCAL" % MAX_LOCAL_CARS)
	return true


func _copy_listeners(mix: MultiListenerMix) -> void:
	# Insertion order is canonical by ID, so float summation never follows slots.
	_listeners.clear()
	for entry in mix.listeners:
		_listeners.append(entry)
	_listeners.sort_custom(func(a, b): return a.listener_id < b.listener_id)
	for i in range(_listeners.size()):
		var copy := ListenerRecord.new()
		copy.listener_id = _listeners[i].listener_id
		copy.position_m = _listeners[i].position_m
		copy.forward = _listeners[i].forward
		_listeners[i] = copy


func _copy_cars(cars: Array) -> void:
	for i in range(MAX_CARS):
		_copy_car(_cars[i], cars[i])


static func _float_array(size: int) -> Array[float]:
	var values: Array[float] = []
	values.resize(size)
	return values


func _capture_transition(immediate: bool) -> void:
	if _committed_gains.size() != AUDIO_VOICE_BUDGET:
		_committed_gains = _float_array(AUDIO_VOICE_BUDGET)
		_committed_pans = _float_array(AUDIO_VOICE_BUDGET)
	_start_gains = _committed_gains.duplicate()
	_start_pans = _committed_pans.duplicate()
	if _start_gains.size() != AUDIO_VOICE_BUDGET:
		_start_gains = _float_array(AUDIO_VOICE_BUDGET)
		_start_pans = _float_array(AUDIO_VOICE_BUDGET)
	# Admission can reorder slots. Activity belongs to stream tokens, not slots.
	_start_gains.fill(0.0)
	_start_pans.fill(0.0)
	for voice in _voices:
		if not voice.active:
			continue
		var token := voice.stream_token
		_start_gains[token] = _committed_gains[token]
		_start_pans[token] = _committed_pans[token]
	_start_ambience = _committed_ambience.duplicate()
	_transition_elapsed = 0.0
	if immediate:
		_start_gains.fill(0.0)
		_start_pans.fill(0.0)
		_start_ambience.clear()
		_transition_elapsed = LAYOUT_SMOOTHING_SECONDS


## Atomically replace the complete listener/car mix. Empty participation is
## represented by both request flags false, never by omitting cars. Any bad
## entry preserves every voice target, counters and revision from the last
## accepted complete mix. Returns false and records an actionable reason.
func update(listener, cars) -> bool:
	if _multi_mode:
		return _reject("update is unavailable in multi mode; use update_multi or teardown")
	if not _configured:
		return _reject("update requires successful setup first")
	if not _accept(listener, cars):
		return false
	_last_error = ""
	return true


## Pause and mute rebuild the targets only when they change. Every other input
## of _rebuild_targets() rebuilds them when it changes, so a rebuild for an
## unchanged flag would recompute the same targets. It would also drop the
## backend's live stream report, which only a later apply() sends again.
func set_paused(value: bool) -> void:
	if value == _paused:
		return
	_paused = value
	_rebuild_targets()


func set_muted(value: bool) -> void:
	if value == _muted:
		return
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


## Global voices not held by vehicle streams: GLOBAL_VOICE_BUDGET minus the
## live stream count.
func get_total_voice_headroom() -> int:
	return GLOBAL_VOICE_BUDGET - get_live_stream_count()


func get_reserved_other_headroom() -> int:
	return RESERVED_OTHER_VOICES + AUDIO_VOICE_BUDGET - get_live_stream_count()


## Streams admission reserved for the committed targets (sum of `streams`).
func get_reserved_stream_count() -> int:
	return _reserved_streams


## Streams the backend reported holding, or the reservation before a report.
func get_live_stream_count() -> int:
	return _reserved_streams if _live_streams < 0 else _live_streams


## Backend report of the streams it holds for the committed targets. Refused
## when negative or above the reservation; the previous figure is kept.
func set_live_stream_count(count: int) -> bool:
	if not _configured or count < 0 or count > _reserved_streams:
		return false
	_live_streams = count
	return true


func get_voice_budget() -> int:
	return _voice_budget


## Reserved streams per admission phase: "pooled", "local_engine",
## "local_tire", "rival_engine" and "lent". Allocates; for labs and tests.
func get_category_streams() -> Dictionary:
	var streams := {"pooled": 0, "local_engine": 0, "local_tire": 0, "rival_engine": 0, "lent": 0}
	for voice in _voices:
		if voice.active:
			streams[PHASE_NAMES[voice.phase]] += voice.streams
	return streams


## Unreserved streams in the configured vehicle budget.
func get_unused_slot_count() -> int:
	return _voice_budget - _reserved_streams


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
			"stream_token": voice.stream_token, "streams": voice.streams, "phase": voice.phase,
		})
	return {
		"revision": _revision, "active_voices": _active_voices,
		"total_headroom": get_total_voice_headroom(),
		"reserved_other_headroom": get_reserved_other_headroom(),
		"voice_budget": _voice_budget, "unused_slots": get_unused_slot_count(), "peak": _peak_estimate,
		"reserved_streams": _reserved_streams, "live_streams": get_live_stream_count(),
		"category_streams": get_category_streams(),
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
	_reserved_streams = 0
	_live_streams = -1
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
		voice.pan = 0.0
		voice.speed_m_s = 0.0
		voice.throttle = 0.0
		voice.streams = 0
		voice.phase = AdmissionPhase.POOLED
	_multi_mode = false
	_mono = false
	_listeners.clear()
	_desired_gains.clear()
	_desired_pans.clear()
	_start_gains.clear()
	_start_pans.clear()
	_committed_gains.clear()
	_committed_pans.clear()
	_desired_ambience = {}
	_committed_ambience = {}
	_start_ambience = {}
	_transition_elapsed = 0.0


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
	if not _roles_valid(cars):
		return false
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
	destination.engine_streams = source.engine_streams
	destination.audio_role = source.audio_role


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
		voice.speed_m_s = 0.0
		voice.throttle = 0.0
		voice.streams = 0
		voice.phase = AdmissionPhase.POOLED
	_active_voices = 0
	_reserved_streams = 0
	_live_streams = -1
	_evicted_requests = 0
	_peak_estimate = 0.0
	_limiter_gain = 1.0
	if not _configured:
		return
	if _multi_mode:
		_compute_multi_desired()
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
		if _multi_mode:
			_pending_cars[i].engine_input_gain = _desired_gains[car.car_id * VOICES_PER_CAR]
			_pending_cars[i].tire_input_gain = _desired_gains[car.car_id * VOICES_PER_CAR + 1]
		else:
			_pending_cars[i].engine_input_gain = car.engine_input_gain * _engine_level(car) * attenuation
			_pending_cars[i].tire_input_gain = car.tire_input_gain * _tire_level(car) * attenuation
		if _active_voices == 0:
			_last_distance = distance
			_last_orientation_gain = orientation
	# Every source is represented by exactly one of 16 candidates. Selection
	# includes request flags, so optional tire/engine participation can evict.
	# Admission stops when the stream budget, or the current phase's category
	# reservation, is used. An engine asking for more streams than remain gets
	# the remainder rather than displacing the next candidate, so with one
	# stream per voice the pooled phase admits exactly the `_voice_budget` best
	# candidates, as before category reservations existed.
	var category_mode := _cars[0].audio_role != AudioRole.UNASSIGNED
	var phases: Array[int] = CATEGORY_PHASES if category_mode else POOLED_PHASES
	for phase in phases:
		var phase_streams := 0
		var phase_cap := _phase_cap(phase)
		for _pick in range(AUDIO_VOICE_BUDGET):
			var room := mini(_voice_budget - _reserved_streams, phase_cap - phase_streams)
			if room <= 0:
				break
			var selected := -1
			var selected_kind := VoiceKind.ENGINE
			for i in range(MAX_CARS):
				var car := _cars[i]
				if car.engine_requested and _pending_cars[i].engine_requested and _in_phase(car, VoiceKind.ENGINE, phase):
					if _candidate_better(i, VoiceKind.ENGINE, selected, selected_kind):
						selected = i
						selected_kind = VoiceKind.ENGINE
				if car.tire_requested and _pending_cars[i].tire_requested and _in_phase(car, VoiceKind.TIRE, phase):
					if _candidate_better(i, VoiceKind.TIRE, selected, selected_kind):
						selected = i
						selected_kind = VoiceKind.TIRE
			if selected < 0:
				break
			var streams := mini(_cars[selected].engine_streams, room) if selected_kind == VoiceKind.ENGINE else 1
			_admit(selected, selected_kind, streams, phase)
			phase_streams += streams
	for i in range(MAX_CARS):
		if _cars[i].engine_requested and _pending_cars[i].engine_requested:
			_evicted_requests += 1
		if _cars[i].tire_requested and _pending_cars[i].tire_requested:
			_evicted_requests += 1
	_apply_limiter()


## Commit one admitted candidate into the next voice slot.
func _admit(selected: int, selected_kind: int, streams: int, phase: int) -> void:
	if selected_kind == VoiceKind.ENGINE:
		_pending_cars[selected].engine_requested = false
	else:
		_pending_cars[selected].tire_requested = false
	# Selected is a fixed-array position, not the public car identity.
	var selected_car := _cars[selected]
	var voice := _voices[_active_voices]
	voice.active = true
	voice.car_id = selected_car.car_id
	voice.kind = selected_kind
	voice.priority = selected_car.priority
	voice.pitch = _engine_pitch(selected_car) if selected_kind == VoiceKind.ENGINE else 1.0
	var is_engine := selected_kind == VoiceKind.ENGINE
	voice.speed_m_s = absf(selected_car.speed_m_s) if is_engine else 0.0
	voice.throttle = selected_car.throttle if is_engine else 0.0
	voice.streams = streams
	voice.phase = phase
	_reserved_streams += streams
	var source_gain: float = (
		_pending_cars[selected].engine_input_gain
		if selected_kind == VoiceKind.ENGINE
		else _pending_cars[selected].tire_input_gain
	)
	voice.gain = source_gain
	voice.stream_token = selected_car.car_id * VOICES_PER_CAR + int(selected_kind)
	voice.pan = 0.0
	if _multi_mode:
		var token := voice.stream_token
		var progress := _transition_elapsed / LAYOUT_SMOOTHING_SECONDS
		if progress >= 1.0:
			# Avoid lerp round-off at the endpoint so identical desired states
			# remain bit-identical even when their start was limiter-scaled.
			voice.gain = _desired_gains[token]
			voice.pan = 0.0 if _mono else _desired_pans[token]
		else:
			voice.gain = lerpf(_start_gains[token], _desired_gains[token], progress)
			voice.pan = 0.0 if _mono else lerpf(_start_pans[token], _desired_pans[token], progress)
		source_gain = voice.gain
	voice.volume_db = MIN_VOLUME_DB
	_peak_estimate += source_gain * SOURCE_PEAK_ASSUMPTION
	_active_voices += 1


func _apply_limiter() -> void:
	_limiter_gain = minf(1.0, PEAK_CEILING / maxf(_peak_estimate, 1.0e-12))
	if _multi_mode:
		# Tokens absent from this admission must not retain stale starts.
		_committed_gains.fill(0.0)
		_committed_pans.fill(0.0)
	for i in range(AUDIO_VOICE_BUDGET):
		var voice := _voices[i]
		if not voice.active:
			continue
		voice.gain *= _limiter_gain
		if _multi_mode:
			# Capture what is audible before pause/mute zero the output. A later
			# update must resume from this limited gain, including while silent.
			var token := voice.stream_token
			_committed_gains[token] = voice.gain
			_committed_pans[token] = voice.pan
		if _paused or _muted:
			voice.gain = 0.0
		voice.volume_db = MIN_VOLUME_DB if voice.gain <= SILENCE_LINEAR else clampf(linear_to_db(voice.gain), MIN_VOLUME_DB, 0.0)
	_peak_estimate *= _limiter_gain


## Greater priority wins; then louder; then lower ID; then engine. The selected
## flags use the caller's requested flags, while the unused flags mark already
## admitted candidates. This keeps the comparison stateless and repeatable.
func _compute_multi_desired() -> void:
	if _desired_gains.size() != AUDIO_VOICE_BUDGET:
		_desired_gains.resize(AUDIO_VOICE_BUDGET)
		_desired_pans.resize(AUDIO_VOICE_BUDGET)
		_committed_gains = _float_array(AUDIO_VOICE_BUDGET)
		_committed_pans = _float_array(AUDIO_VOICE_BUDGET)
	var strongest := -1.0
	var best_id := 0
	_desired_ambience = {}
	for car in _cars:
		var attenuation_sum := 0.0
		var pan_sum := 0.0
		for listener in _listeners:
			var distance := _copy_finite_vector(car.position_m).distance_to(listener.position_m)
			var attenuation := _distance_gain(distance) * _orientation_for(car.position_m, listener)
			attenuation_sum += attenuation
			pan_sum += _pan_for(car.position_m, listener) * attenuation
			# Relevance has no source-independent ambience input. Select the
			# strongest car/listener pair; ID and exact geometry break ties.
			if _ambience_better(attenuation, listener, strongest, best_id, _desired_ambience):
				strongest = attenuation
				best_id = listener.listener_id
				_desired_ambience = {
					"gain": attenuation, "pan": 0.0 if _mono else _pan_for(car.position_m, listener),
					"listener_id": listener.listener_id, "position": listener.position_m,
					"forward": listener.forward,
				}
		var pan := 0.0 if attenuation_sum <= 0.0 or _mono else clampf(pan_sum / attenuation_sum, -1.0, 1.0)
		var engine_attenuation := attenuation_sum / float(_listeners.size())
		_desired_gains[car.car_id * VOICES_PER_CAR] = car.engine_input_gain * _engine_level(car) * engine_attenuation
		_desired_gains[car.car_id * VOICES_PER_CAR + 1] = car.tire_input_gain * _tire_level(car) * engine_attenuation
		_desired_pans[car.car_id * VOICES_PER_CAR] = pan
		_desired_pans[car.car_id * VOICES_PER_CAR + 1] = pan
	if _transition_elapsed >= LAYOUT_SMOOTHING_SECONDS:
		_committed_ambience = _desired_ambience.duplicate()
	elif _desired_ambience.is_empty():
		_committed_ambience = {}
	else:
		_committed_ambience = _interpolated_ambience()


func _interpolated_ambience() -> Dictionary:
	var progress := _transition_elapsed / LAYOUT_SMOOTHING_SECONDS
	if _start_ambience.is_empty():
		return _desired_ambience.duplicate()
	return {
		"gain": lerpf(float(_start_ambience["gain"]), float(_desired_ambience["gain"]), progress),
		"pan": 0.0 if _mono else lerpf(float(_start_ambience["pan"]), float(_desired_ambience["pan"]), progress),
		"listener_id": _desired_ambience["listener_id"],
		"position": _desired_ambience["position"], "forward": _desired_ambience["forward"],
	}


func _ambience_better(attenuation: float, listener: ListenerRecord, strongest: float, best_id: int, best: Dictionary) -> bool:
	if best.is_empty() or attenuation != strongest:
		return best.is_empty() or attenuation > strongest
	if listener.listener_id != best_id:
		return listener.listener_id < best_id
	var old_position: Vector3 = best["position"]
	var old_forward: Vector3 = best["forward"]
	if listener.position_m != old_position:
		return _vector_lex_less(listener.position_m, old_position)
	return _vector_lex_less(listener.forward, old_forward)


static func _vector_lex_less(a: Vector3, b: Vector3) -> bool:
	if a.x != b.x:
		return a.x < b.x
	if a.y != b.y:
		return a.y < b.y
	return a.z < b.z


func _orientation_for(position_m: Vector3, listener: ListenerRecord) -> float:
	var offset := _copy_finite_vector(position_m) - listener.position_m
	if offset.length_squared() <= 1.0e-12:
		return FRONT_GAIN
	return clampf(SIDE_GAIN + 0.5 * offset.normalized().dot(listener.forward.normalized()), BEHIND_GAIN, FRONT_GAIN)


func _pan_for(position_m: Vector3, listener: ListenerRecord) -> float:
	var offset := _copy_finite_vector(position_m) - listener.position_m
	if offset.length_squared() <= 1.0e-12:
		return 0.0
	var right := listener.forward.normalized().cross(Vector3.UP)
	if right.length_squared() <= 1.0e-12:
		right = Vector3.RIGHT
	return clampf(offset.normalized().dot(right.normalized()), -1.0, 1.0)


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


## Whether a candidate belongs to an admission phase. LENT takes every rival
## source the earlier phases left, engines and tires alike.
static func _in_phase(car: CarMixRecord, kind: int, phase: int) -> bool:
	match phase:
		AdmissionPhase.LOCAL_ENGINE:
			return car.audio_role == AudioRole.LOCAL and kind == VoiceKind.ENGINE
		AdmissionPhase.LOCAL_TIRE:
			return car.audio_role == AudioRole.LOCAL and kind == VoiceKind.TIRE
		AdmissionPhase.RIVAL_ENGINE:
			return car.audio_role == AudioRole.RIVAL and kind == VoiceKind.ENGINE
		AdmissionPhase.LENT:
			return car.audio_role == AudioRole.RIVAL
	return true


static func _phase_cap(phase: int) -> int:
	match phase:
		AdmissionPhase.LOCAL_ENGINE:
			return LOCAL_ENGINE_STREAMS
		AdmissionPhase.LOCAL_TIRE:
			return LOCAL_TIRE_STREAMS
		AdmissionPhase.RIVAL_ENGINE:
			return RIVAL_ENGINE_STREAMS
	return AUDIO_VOICE_BUDGET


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
