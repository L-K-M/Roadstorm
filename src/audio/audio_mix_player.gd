class_name AudioMixPlayer
extends Node
## Fixed 16-voice Godot backend for AudioDirector's engine/tire targets.
##
## Setup attaches exactly 16 nonpositional AudioStreamPlayer children. Player
## index is the director's stable `stream_token` (car_id * 2 + voice kind), not
## its rank-dependent slot. Streams are assigned once and never replaced during
## playback. The caller updates the director first, then calls apply().
##
## apply() validates all committed targets into fixed scratch arrays before
## touching playback. A director update refusal therefore requires no backend
## call, and a malformed committed target leaves every player untouched.
## Starts/stops occur only when admission or pause/mute state changes. Pause/mute
## uses stream_paused without replacing admitted voices. No apply() path allocates
## a container, creates a player or replaces a stream.
##
## This component owns its 16 players within the documented 32-voice global
## budget. It reserves no other-audio voices and has no bus, pan, crossfade,
## compressor or hardware-output policy. Headless dummy playback cannot prove
## audible output or mix quality.

const Director = preload("res://src/audio/audio_director.gd")
const Synth = preload("res://src/audio/vehicle_feedback_synth.gd")

const VOICE_COUNT := Director.AUDIO_VOICE_BUDGET
const DEFAULT_SAMPLE_RATE_HZ := Synth.DEFAULT_SAMPLE_RATE_HZ
const DEFAULT_SEGMENT_DURATION_S := 0.5
const DEFAULT_SEED := 0x5EED0D15
const TIRE_SEED_SALT := 0x5EEDBEEF

var _director: AudioDirector
var _players: Array[AudioStreamPlayer] = []
var _streams: Array[AudioStream] = []
var _pending_active: Array[bool] = []
var _pending_paused: Array[bool] = []
var _pending_pitch: Array[float] = []
var _pending_volume_db: Array[float] = []
var _committed_active: Array[bool] = []
var _committed_paused: Array[bool] = []
var _setup_complete := false
var _last_error := ""
var _last_revision := -1


func _init() -> void:
	for _i in range(VOICE_COUNT):
		_players.resize(_players.size() + 1)
		_streams.resize(_streams.size() + 1)
		_pending_active.append(false)
		_pending_paused.append(false)
		_pending_pitch.append(1.0)
		_pending_volume_db.append(Director.MIN_VOLUME_DB)
		_committed_active.append(false)
		_committed_paused.append(true)


## Validate and attach all streams before creating any child. `assignments`
## must contain exactly 16 actual AudioStream instances in stream-token order.
## A completed setup is idempotent and ignores replacement assignments.
func setup(director: AudioDirector, assignments: Array) -> bool:
	if _setup_complete:
		return true
	if not is_inside_tree():
		return _reject("playback node must be inside the scene tree")
	if director == null or not director is Director:
		return _reject("director must be an AudioDirector")
	if not director.is_setup_complete():
		return _reject("director setup must complete before backend setup")
	if assignments == null or assignments.size() != VOICE_COUNT:
		return _reject("assignments must contain exactly 16 AudioStream entries")
	for token in range(VOICE_COUNT):
		var stream = assignments[token]
		if stream == null or not stream is AudioStream:
			return _reject("assignment %d must be an AudioStream" % token)
		var length: float = stream.get_length()
		if not _finite(length) or length <= 0.0:
			return _reject("assignment %d must have finite positive length" % token)
	if not _validate_targets(director):
		return false

	for token in range(VOICE_COUNT):
		var player := AudioStreamPlayer.new()
		player.name = "Voice%02d" % token
		player.stream = assignments[token]
		add_child(player)
		_players[token] = player
		_streams[token] = assignments[token]
		_committed_active[token] = false
	_director = director
	_last_revision = -1
	_setup_complete = true
	_last_error = ""
	_commit_validated_targets()
	return true


## Apply the last successfully committed director mix. No input is accepted
## here: director.update() is the atomic validation boundary. Even so, target
## validation is repeated before any backend mutation to protect against a
## caller violating VoiceTarget's read-only convention.
func apply() -> bool:
	if not _setup_complete or _director == null:
		return _reject("playback is not set up")
	if not _director.is_setup_complete():
		return _reject("director is not set up")
	if not _validate_targets():
		return false
	_commit_validated_targets()
	_last_error = ""
	return true


func _validate_targets(source_director: AudioDirector = null) -> bool:
	var director := _director if source_director == null else source_director
	if director == null or not director.is_setup_complete():
		return _reject("director is not set up")
	for token in range(VOICE_COUNT):
		_pending_active[token] = false
		_pending_paused[token] = false
		_pending_pitch[token] = 1.0
		_pending_volume_db[token] = Director.MIN_VOLUME_DB
	var active_count := 0
	for slot in range(Director.GLOBAL_VOICE_BUDGET):
		var target: Director.VoiceTarget = director.get_voice(slot)
		if target == null or target.slot != slot:
			return _reject("director returned an invalid voice slot")
		if not target.active:
			continue
		if slot >= VOICE_COUNT:
			return _reject("active voice slot %d is outside the 16-voice backend" % slot)
		var token := target.stream_token
		if token < 0 or token >= VOICE_COUNT:
			return _reject("voice slot %d has invalid stream_token %d" % [slot, token])
		if _pending_active[token]:
			return _reject("stream_token %d is admitted more than once" % token)
		if target.car_id != token / Director.VOICES_PER_CAR or target.kind != token % Director.VOICES_PER_CAR:
			return _reject("voice slot %d stream_token does not match car/kind" % slot)
		if not _finite(target.gain) or target.gain < 0.0:
			return _reject("voice slot %d has invalid gain" % slot)
		if not _finite(target.pitch) or target.pitch <= 0.0:
			return _reject("voice slot %d has invalid pitch" % slot)
		if not _finite(target.volume_db) or target.volume_db < Director.MIN_VOLUME_DB or target.volume_db > 0.0:
			return _reject("voice slot %d has invalid volume_db" % slot)
		_pending_active[token] = true
		_pending_paused[token] = director.is_paused() or director.is_muted()
		_pending_pitch[token] = target.pitch
		_pending_volume_db[token] = target.volume_db
		active_count += 1
	if active_count != director.get_active_voice_count():
		return _reject("director active voice count does not match committed targets")
	if active_count > director.get_voice_budget():
		return _reject("director exceeded its configured voice budget")
	return true


func _commit_validated_targets() -> void:
	# Validation is complete. Stop retired voices first so rank permutations
	# never temporarily exceed the 16-voice reservation, then start new voices.
	for token in range(VOICE_COUNT):
		if _committed_active[token] and not _pending_active[token]:
			_players[token].stop()
	for token in range(VOICE_COUNT):
		var player := _players[token]
		player.pitch_scale = _pending_pitch[token]
		player.volume_db = _pending_volume_db[token]
		player.stream_paused = _pending_paused[token]
		if _pending_active[token] and not _pending_paused[token] and (not _committed_active[token] or _committed_paused[token]):
			player.play()
		_committed_active[token] = _pending_active[token]
		_committed_paused[token] = _pending_paused[token]
		_pending_active[token] = false
	_last_revision = _director.get_revision()


## Stop and remove only this adapter's players. The caller retains ownership of
## the director and may reuse the adapter with a fresh setup.
func teardown() -> void:
	for token in range(VOICE_COUNT):
		var player := _players[token]
		if player != null:
			player.stop()
			if player.get_parent() == self:
				remove_child(player)
			player.free()
		_players[token] = null
		_streams[token] = null
		_committed_active[token] = false
		_committed_paused[token] = true
		_pending_active[token] = false
	_director = null
	_setup_complete = false
	_last_error = ""
	_last_revision = -1


## Allocate eight deterministic engine/tire reference pairs for lab setup.
## Tokens 0,2,...14 are engines; 1,3,...15 are tires. This is setup-only work
## and deliberately not called by apply().
static func create_reference_streams(
	sample_rate_hz := DEFAULT_SAMPLE_RATE_HZ,
	segment_duration_s := DEFAULT_SEGMENT_DURATION_S,
	seed_value := DEFAULT_SEED
) -> Array[AudioStreamWAV]:
	var engine_tuning := Synth.EngineTuning.new()
	engine_tuning.sample_rate_hz = sample_rate_hz
	var tire_tuning := Synth.TireTuning.new()
	tire_tuning.sample_rate_hz = sample_rate_hz
	if not engine_tuning.validate() or not tire_tuning.validate():
		return []
	var engine_params := Synth.EngineParams.create(
		engine_tuning.max_speed_m_s,
		1.0, segment_duration_s, Synth.LoopMode.LOOP
	)
	var tire_params := Synth.TireParams.create(
		35.0, 30.0, true, segment_duration_s, Synth.LoopMode.LOOP
	)
	if engine_params == null or tire_params == null:
		return []
	var engine := Synth.render_engine(engine_params, seed_value, engine_tuning)
	var tire := Synth.render_tire(tire_params, (seed_value ^ TIRE_SEED_SALT) & 0xFFFFFFFF, tire_tuning)
	if engine == null or tire == null:
		return []
	var engine_stream := _segment_to_stream(engine)
	var tire_stream := _segment_to_stream(tire)
	if engine_stream == null or tire_stream == null:
		return []
	var streams: Array[AudioStreamWAV] = []
	for _car_id in range(Director.MAX_CARS):
		streams.append(engine_stream)
		streams.append(tire_stream)
	return streams


static func _segment_to_stream(segment: Synth.SynthSegment) -> AudioStreamWAV:
	if segment == null or segment.frame_count <= 0 or segment.pcm_i16_le.size() != segment.frame_count * 2:
		return null
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = segment.sample_rate_hz
	stream.stereo = false
	stream.data = segment.pcm_i16_le
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = segment.frame_count
	return stream


func is_setup_complete() -> bool:
	return _setup_complete


func get_last_error() -> String:
	return _last_error


func get_director() -> AudioDirector:
	return _director


func get_player(token: int) -> AudioStreamPlayer:
	if token < 0 or token >= VOICE_COUNT:
		return null
	return _players[token]


func get_stream(token: int) -> AudioStream:
	if token < 0 or token >= VOICE_COUNT:
		return null
	return _streams[token]


func get_last_revision() -> int:
	return _last_revision


func _reject(reason: String) -> bool:
	_last_error = reason
	return false


static func _finite(value: float) -> bool:
	return not is_nan(value) and not is_inf(value)
