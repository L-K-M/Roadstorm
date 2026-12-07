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
## budget. It reserves no other-audio voices and has no bus, pan, compressor or
## hardware-output policy. Headless dummy playback cannot prove audible output
## or mix quality.
##
## Engine families (J22): setup may receive one EngineFamilyBank.CarVoice per
## car. A car whose voice has a family gets an AudioStreamPolyphonic engine
## player instead of the procedural reference stream. That one admitted voice
## plays at most `target.streams` (1 or 2) of its idle/load/coast loops at a
## time, chosen and crossfaded by EngineFamilyBank.advance_layers() from the
## committed speed and throttle. A layer starts from silence when selected and
## is stopped once faded out, so a swap starts a stream inside the engine, which
## allocates there as play() does. After every commit the adapter reports the
## streams it holds (one per procedural voice, the started layers of a layered
## one) to the director, whose headroom figures use that count. The director's
## volume_db stays on the player, and player pitch stays 1.0 because each layer
## carries its own pitch. Cars without a family keep the procedural engine.

const Director = preload("res://src/audio/audio_director.gd")
const Synth = preload("res://src/audio/vehicle_feedback_synth.gd")
const EngineFamilies = preload("res://src/audio/engine_family_bank.gd")

const VOICE_COUNT := Director.AUDIO_VOICE_BUDGET
const DEFAULT_SAMPLE_RATE_HZ := Synth.DEFAULT_SAMPLE_RATE_HZ
const DEFAULT_SEGMENT_DURATION_S := 0.5
const DEFAULT_SEED := 0x5EED0D15
const TIRE_SEED_SALT := 0x5EEDBEEF
## Simulation time one accepted director revision represents. Engine throttle
## smoothing advances once per new revision, never per apply() call, so pause,
## mute and focus re-applies do not move it.
const ENGINE_SMOOTHING_STEP_S := 1.0 / 60.0
const NO_LAYER := AudioStreamPlaybackPolyphonic.INVALID_ID
## Polyphony of a layered engine stream. Only MAX_LIVE_LAYERS play, but a
## stopped layer frees its slot only at the audio thread's next mix step, so a
## swap within one tick needs spare slots. A start that still finds no slot is
## retried on the next apply(), again from silence.
const LAYER_POLYPHONY := 4

var _director: AudioDirector
## Per car: EngineFamilies.CarVoice or null, the layered playback, its
## per-layer stream IDs (NO_LAYER when not playing), the reused crossfade
## input, the layer playback state and the smoothed throttle state.
var _engine_voices: Array = []
var _layer_playbacks: Array[AudioStreamPlaybackPolyphonic] = []
var _layer_ids: Array = []
var _layer_mix: Array = []
var _layer_states: Array = []
## Per car: true from a fresh playback until its first layer advance, which
## snaps to the current mix; later starts always fade in from silence.
var _layer_fresh: Array[bool] = []
## Per car: play_stream() calls refused for want of a free polyphony slot,
## since setup. Lab and test introspection only.
var _layer_start_refusals: Array[int] = []
var _engine_throttle: Array[float] = []
var _engine_primed: Array[bool] = []
var _pending_speed: Array[float] = []
var _pending_throttle: Array[float] = []
var _pending_streams: Array[int] = []
var _players: Array[AudioStreamPlayer] = []
var _streams: Array[AudioStream] = []
var _pending_active: Array[bool] = []
var _pending_paused: Array[bool] = []
var _pending_pitch: Array[float] = []
var _pending_volume_db: Array[float] = []
var _committed_active: Array[bool] = []
var _committed_paused: Array[bool] = []
var _committed_streams: Array[int] = []
## Pitch and volume last written to each player, NAN before the first write.
## Every volume_db write sends the AudioServer a new bus volume record for the
## playback, so apply() writes only values that changed.
var _written_pitch: Array[float] = []
var _written_volume_db: Array[float] = []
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
		_pending_speed.append(0.0)
		_pending_throttle.append(0.0)
		_pending_streams.append(0)
		_committed_streams.append(0)
		_written_pitch.append(NAN)
		_written_volume_db.append(NAN)
	for _car in range(Director.MAX_CARS):
		_engine_voices.append(null)
		_layer_playbacks.append(null)
		var ids: Array[int] = [NO_LAYER, NO_LAYER, NO_LAYER]
		_layer_ids.append(ids)
		_layer_mix.append(EngineFamilies.LayerMix.new())
		_layer_states.append(EngineFamilies.LayerState.new())
		_layer_fresh.append(false)
		_layer_start_refusals.append(0)
		_engine_throttle.append(0.0)
		_engine_primed.append(false)


## Validate and attach all streams before creating any child. `assignments`
## must contain exactly 16 actual AudioStream instances in stream-token order.
## `engine_voices` is empty (procedural engines only) or holds one
## EngineFamilies.CarVoice or null per car; a voice with a family replaces that
## car's engine stream with a layered one.
## A completed setup is idempotent and ignores replacement assignments.
func setup(director: AudioDirector, assignments: Array, engine_voices: Array = []) -> bool:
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
	if not _validate_engine_voices(engine_voices):
		return false
	if not _validate_targets(director):
		return false

	for car in range(Director.MAX_CARS):
		_engine_voices[car] = null if engine_voices.is_empty() else engine_voices[car]
		_layer_start_refusals[car] = 0
	for token in range(VOICE_COUNT):
		var player := AudioStreamPlayer.new()
		player.name = "Voice%02d" % token
		var stream: AudioStream = assignments[token]
		if _is_layered(token):
			var layered := AudioStreamPolyphonic.new()
			layered.polyphony = LAYER_POLYPHONY
			stream = layered
		player.stream = stream
		add_child(player)
		_players[token] = player
		_streams[token] = stream
		_committed_active[token] = false
		_written_pitch[token] = NAN
		_written_volume_db[token] = NAN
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
		_pending_streams[token] = 0
	var active_count := 0
	var reserved_streams := 0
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
		if not _finite(target.speed_m_s) or target.speed_m_s < 0.0 or target.speed_m_s > Director.MAX_SPEED_M_S:
			return _reject("voice slot %d has invalid speed_m_s" % slot)
		if not _finite(target.throttle) or target.throttle < 0.0 or target.throttle > 1.0:
			return _reject("voice slot %d has invalid throttle" % slot)
		var stream_limit := Director.MAX_ENGINE_STREAMS if target.kind == Director.VoiceKind.ENGINE else 1
		if target.streams < 1 or target.streams > stream_limit:
			return _reject("voice slot %d has invalid stream allowance %d" % [slot, target.streams])
		_pending_active[token] = true
		_pending_paused[token] = director.is_paused() or director.is_muted()
		_pending_pitch[token] = target.pitch
		_pending_volume_db[token] = target.volume_db
		_pending_speed[token] = target.speed_m_s
		_pending_throttle[token] = target.throttle
		_pending_streams[token] = target.streams
		active_count += 1
		reserved_streams += target.streams
	if active_count != director.get_active_voice_count():
		return _reject("director active voice count does not match committed targets")
	if reserved_streams != director.get_reserved_stream_count():
		return _reject("director reserved stream count does not match committed targets")
	if reserved_streams > director.get_voice_budget():
		return _reject("director exceeded its configured voice budget")
	return true


func _commit_validated_targets() -> void:
	var new_revision := _director.get_revision() != _last_revision
	# Validation is complete. Stop retired voices first so rank permutations
	# never temporarily exceed the 16-voice reservation, then start new voices.
	for token in range(VOICE_COUNT):
		if _committed_active[token] and not _pending_active[token]:
			_players[token].stop()
			if _is_layered(token):
				_release_layers(token / Director.VOICES_PER_CAR)
	for token in range(VOICE_COUNT):
		var player := _players[token]
		var layered := _is_layered(token)
		var pitch := 1.0 if layered else _pending_pitch[token]
		if pitch != _written_pitch[token]:
			player.pitch_scale = pitch
			_written_pitch[token] = pitch
		if _pending_volume_db[token] != _written_volume_db[token]:
			player.volume_db = _pending_volume_db[token]
			_written_volume_db[token] = _pending_volume_db[token]
		player.stream_paused = _pending_paused[token]
		if _pending_active[token] and not _pending_paused[token] and (not _committed_active[token] or _committed_paused[token]):
			player.play()
			if layered:
				_start_layers(token)
		if layered and _pending_active[token]:
			_apply_layers(token, new_revision)
		_committed_active[token] = _pending_active[token]
		_committed_paused[token] = _pending_paused[token]
		_committed_streams[token] = _pending_streams[token] if _pending_active[token] else 0
		_pending_active[token] = false
	_last_revision = _director.get_revision()
	# Each started layer is within its voice's validated allowance, so the
	# director cannot refuse this report.
	var reported := _director.set_live_stream_count(get_live_stream_count())
	assert(reported, "backend holds more streams than the director reserved")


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
		_committed_streams[token] = 0
		_pending_active[token] = false
		_written_pitch[token] = NAN
		_written_volume_db[token] = NAN
	for car in range(Director.MAX_CARS):
		_release_layers(car)
		_engine_voices[car] = null
	_director = null
	_setup_complete = false
	_last_error = ""
	_last_revision = -1


func _is_layered(token: int) -> bool:
	if token % Director.VOICES_PER_CAR != Director.VoiceKind.ENGINE:
		return false
	var voice = _engine_voices[token / Director.VOICES_PER_CAR]
	return voice != null and voice.uses_family()


func _validate_engine_voices(engine_voices: Array) -> bool:
	if engine_voices.is_empty():
		return true
	if engine_voices.size() != Director.MAX_CARS:
		return _reject("engine_voices must be empty or hold one entry per car")
	for car in range(Director.MAX_CARS):
		var voice = engine_voices[car]
		if voice == null:
			continue
		if not voice is EngineFamilies.CarVoice:
			return _reject("engine voice %d must be an EngineFamilyBank.CarVoice or null" % car)
		if not voice.uses_family():
			continue
		var family: EngineFamilies.Family = voice.family
		if family.streams.size() != EngineFamilies.LAYER_COUNT or family.reference_hz.size() != EngineFamilies.LAYER_COUNT \
				or family.trim_db.size() != EngineFamilies.LAYER_COUNT:
			return _reject("engine voice %d family must hold three layers" % car)
		for layer in range(EngineFamilies.LAYER_COUNT):
			var stream := family.streams[layer]
			if stream == null or not _finite(stream.get_length()) or stream.get_length() <= 0.0:
				return _reject("engine voice %d layer %d must have finite positive length" % [car, layer])
			if not _finite(family.reference_hz[layer]) or family.reference_hz[layer] <= 0.0 or not _finite(family.trim_db[layer]):
				return _reject("engine voice %d layer %d has invalid reference data" % [car, layer])
	return true


## Called right after the layered player started a fresh playback, which
## holds no layer yet. The next _apply_layers() snaps to the current mix.
func _start_layers(token: int) -> void:
	var car := token / Director.VOICES_PER_CAR
	var player := _players[token]
	var playback: AudioStreamPlaybackPolyphonic = null
	if player.has_stream_playback():
		playback = player.get_stream_playback() as AudioStreamPlaybackPolyphonic
	_layer_playbacks[car] = playback
	var ids: Array[int] = _layer_ids[car]
	ids.fill(NO_LAYER)
	var state: EngineFamilies.LayerState = _layer_states[car]
	state.reset()
	_layer_fresh[car] = true


func _apply_layers(token: int, new_revision: bool) -> void:
	var car := token / Director.VOICES_PER_CAR
	var target_throttle := _pending_throttle[token]
	if not _engine_primed[car]:
		_engine_throttle[car] = target_throttle
		_engine_primed[car] = true
	elif new_revision:
		_engine_throttle[car] = EngineFamilies.smooth_throttle(_engine_throttle[car], target_throttle, ENGINE_SMOOTHING_STEP_S)
	var mix: EngineFamilies.LayerMix = _layer_mix[car]
	EngineFamilies.compute_layers(_engine_voices[car], _pending_speed[token], _engine_throttle[car], mix)
	# Runs while paused too: a re-admission with a smaller allowance must stop
	# the extra layer at once so the reported stream count stays true. Resume
	# restarts the playback, which starts layers afresh.
	if _layer_playbacks[car] == null:
		return
	var state: EngineFamilies.LayerState = _layer_states[car]
	# Only a fresh playback snaps. A layer whose start was refused is not live,
	# so advance_layers() starts it again at gain 0 and fades it in.
	var step_s := ENGINE_SMOOTHING_STEP_S if new_revision else 0.0
	EngineFamilies.advance_layers(_engine_voices[car], mix, state, _pending_streams[token], step_s, _layer_fresh[car])
	_layer_fresh[car] = false
	_sync_layers(car)


## Make the playback match the layer state: stop layers that left it first, so
## a swap never holds more than the allowance, then start entering layers and
## update gain and pitch.
func _sync_layers(car: int) -> void:
	var playback := _layer_playbacks[car]
	var ids: Array[int] = _layer_ids[car]
	var state: EngineFamilies.LayerState = _layer_states[car]
	var mix: EngineFamilies.LayerMix = _layer_mix[car]
	var family: EngineFamilies.Family = _engine_voices[car].family
	for layer in range(EngineFamilies.LAYER_COUNT):
		if ids[layer] != NO_LAYER and not state.live[layer]:
			playback.stop_stream(ids[layer])
			ids[layer] = NO_LAYER
	for layer in range(EngineFamilies.LAYER_COUNT):
		if not state.live[layer]:
			continue
		if ids[layer] != NO_LAYER:
			playback.set_stream_volume(ids[layer], state.volume_db[layer])
			playback.set_stream_pitch_scale(ids[layer], mix.pitch[layer])
			continue
		ids[layer] = playback.play_stream(family.streams[layer], 0.0, state.volume_db[layer], mix.pitch[layer])
		if ids[layer] == NO_LAYER:
			# No free polyphony slot until the audio thread mixes again. Mark the
			# layer not live, so the next advance_layers() starts it afresh at
			# gain 0 (it stays selected) instead of fading an unheard layer up.
			state.live[layer] = false
			state.gain[layer] = 0.0
			state.volume_db[layer] = Director.MIN_VOLUME_DB
			_layer_start_refusals[car] += 1


## Layers of one car that hold a playing stream.
func _held_layer_count(car: int) -> int:
	var held := 0
	for id: int in _layer_ids[car]:
		if id != NO_LAYER:
			held += 1
	return held


## The player has stopped (or is being torn down): forget its playback so the
## audio server can free it, and re-prime smoothing on the next admission.
func _release_layers(car: int) -> void:
	_layer_playbacks[car] = null
	var ids: Array[int] = _layer_ids[car]
	ids.fill(NO_LAYER)
	var state: EngineFamilies.LayerState = _layer_states[car]
	state.reset()
	_layer_fresh[car] = false
	_engine_primed[car] = false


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


## Streams this adapter holds for the committed admission: one per admitted
## procedural voice and the started layers of each admitted layered voice.
func get_live_stream_count() -> int:
	var live := 0
	for token in range(VOICE_COUNT):
		if _committed_active[token]:
			live += _held_layer_count(token / Director.VOICES_PER_CAR) if _is_layered(token) else 1
	return live


## Allocating snapshot of one car's engine voice, for labs and tests only.
## `mode` is "family" for a layered voice and "procedural" otherwise; a
## procedural car with a declared family carries its fallback reason.
func get_engine_voice_snapshot(car_id: int) -> Dictionary:
	if car_id < 0 or car_id >= Director.MAX_CARS:
		return {}
	var voice = _engine_voices[car_id]
	var layered := _setup_complete and _is_layered(car_id * Director.VOICES_PER_CAR)
	var snapshot := {
		"car_id": car_id, "mode": "family" if layered else "procedural",
		"catalog_car_id": voice.car_id if voice != null else "",
		"family": voice.family_id if voice != null else "",
		"fallback_reason": voice.fallback_reason if voice != null else "",
	}
	if not layered:
		return snapshot
	var mix: EngineFamilies.LayerMix = _layer_mix[car_id]
	var state: EngineFamilies.LayerState = _layer_states[car_id]
	snapshot["pitch_scale"] = voice.pitch_scale
	snapshot["rev_scale"] = voice.rev_scale
	snapshot["smoothed_throttle"] = _engine_throttle[car_id]
	snapshot["engine_norm"] = mix.engine_norm
	snapshot["fundamental_hz"] = mix.fundamental_hz
	snapshot["weights"] = mix.weights.duplicate()
	snapshot["layer_pitch"] = mix.pitch.duplicate()
	snapshot["layer_live"] = state.live.duplicate()
	snapshot["layer_gain"] = state.gain.duplicate()
	snapshot["layer_volume_db"] = state.volume_db.duplicate()
	snapshot["amplitude_sum"] = state.amplitude_sum()
	snapshot["layer_ids"] = (_layer_ids[car_id] as Array).duplicate()
	snapshot["held_layers"] = _held_layer_count(car_id)
	snapshot["start_refusals"] = _layer_start_refusals[car_id]
	snapshot["stream_allowance"] = _committed_streams[car_id * Director.VOICES_PER_CAR]
	snapshot["playback"] = _layer_playbacks[car_id] != null
	return snapshot


## Per-car mode/family/fallback summary for ownership reports.
func get_engine_voice_report() -> Array[Dictionary]:
	var report: Array[Dictionary] = []
	for car in range(Director.MAX_CARS):
		var snapshot := get_engine_voice_snapshot(car)
		report.append({
			"car_id": car, "mode": snapshot["mode"], "catalog_car_id": snapshot["catalog_car_id"],
			"family": snapshot["family"], "fallback_reason": snapshot["fallback_reason"],
		})
	return report


func _reject(reason: String) -> bool:
	_last_error = reason
	return false


static func _finite(value: float) -> bool:
	return not is_nan(value) and not is_inf(value)
