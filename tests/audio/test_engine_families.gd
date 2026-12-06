extends SceneTree
## ci-timeout: 420
## J22 per-car engine families. Every catalog car must resolve one committed
## engine family whose idle/load/coast loops load and loop; cars of different
## families must get different engine audio; the layered crossfade must follow
## idle, load and coast inputs in the pure map, in AudioMixPlayer (one and four
## listeners, full and reduced voice budget) and in a RaceWorld race; a
## missing or malformed family asset or manifest must fall back to the
## procedural engine; and a short RaceWorld race must produce identical
## simulation traces and results with audio on and off.
##
## Review round 1: an engine voice plays at most its stream allowance (two
## layers for a local player, one otherwise), the director's live stream and
## headroom figures equal what the backend holds, the vehicle budget stays at
## 16 streams for one and four listeners, and the summed layer amplitude of a
## voice never exceeds the director's single-source peak assumption.
##
## Review round 2: tagged records get the design's category reservations, so
## loud rivals and tires never take a quiet local engine's streams; a refused
## layer start retries from silence; and the race reports how many ticks each
## engine actually held a layer. Dummy audio proves structure and numbers
## only, never audible quality.
##
## The new API is reached through load() and has_method() so this file also
## runs, and fails with counted checks, on a tree without J22.

const World = preload("res://src/presentation/race_world.gd")
const Presentation = preload("res://src/presentation/flow_scene.gd")
const Director = preload("res://src/audio/audio_director.gd")
const MixPlayer = preload("res://src/audio/audio_mix_player.gd")
const CarCatalog = preload("res://src/data/car_catalog.gd")

const BANK_PATH := "res://src/audio/engine_family_bank.gd"
const MAP_PATH := "res://content/audio/engine_families.json"
const MANIFEST_PATH := "res://assets/audio/engines/engine_family_manifest.json"
const CATALOG_PATH := "res://content/cars/catalog.json"
const MIN_CHECKS := 250
const CATALOG_SIZE := 12
const FAMILY_COUNT := 4
const LOOP_FRAMES := 96000
const LOOP_RATE_HZ := 48000
const LAYERS := ["idle", "load", "coast"]
const STARTER_CARS := {"sparrow": "car.sparrow", "comet": "car.balanced_starter", "slidewinder": "car.slidewinder"}
## Riviera one-lap quick race with the lab driver; the cap only guards a hang.
const RACE_TICK_CAP := 12000
const FRAME_YIELD_TICKS := 60
const EFFECTS_VOLUME := 0.8
const STEP_S := 1.0 / 60.0
## Rounding allowance for sums of renormalized gains and dB round trips.
const GAIN_EPSILON := 1.0e-9
const AMPLITUDE_EPSILON := 1.0e-6
const SILENT := 1.0e-6

var _checks := 0
var _failures: Array[String] = []
var _intentional_failure := false
var _bank_script = null
var _bank = null
var _map: Dictionary = {}
var _manifest: Dictionary = {}
var _catalog_ids: Array[String] = []
var _scratch := ""
## AudioDirector.MAX_ENGINE_STREAMS, read dynamically so this file still parses
## on a tree without it; -1 there fails every check that uses it.
var _max_engine_streams := -1
## AudioDirector's script constants, read dynamically for the same reason.
var _director_constants: Dictionary = {}
var _measured := {}


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			_intentional_failure = true
		else:
			printerr("unknown engine family test argument: " + argument)
			quit(2)
			return
	_scratch = "user://engine-family-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_scratch)) != OK:
		printerr("ENGINE_FAMILY_TEST cannot create scratch " + _scratch)
		quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	var started := Time.get_ticks_msec()
	var sections: Dictionary = {}
	_load_inputs()
	_catalog_coverage()
	_family_streams()
	_crossfade_map()
	_layer_budget()
	sections["pure"] = Time.get_ticks_msec() - started
	await _mix_player_layers()
	await _multi_listener_layers()
	sections["mix_player"] = Time.get_ticks_msec() - started
	await _category_reservations()
	await _retry_from_silence()
	sections["categories_and_retry"] = Time.get_ticks_msec() - started
	_bank_fallbacks()
	sections["fallbacks"] = Time.get_ticks_msec() - started
	await _race_world_voices()
	sections["race_world_voices"] = Time.get_ticks_msec() - started
	await _race_world_fallback()
	sections["race_world_fallback"] = Time.get_ticks_msec() - started
	await _audio_on_off()
	sections["audio_on_off"] = Time.get_ticks_msec() - started
	_measured["cumulative_ms"] = sections
	if _intentional_failure:
		_check(false, "deliberate failure probe")
	_bank = null
	_bank_script = null
	_remove_tree(ProjectSettings.globalize_path(_scratch))
	# Stopped playbacks are released on the audio thread; give it real time so
	# nothing is reported as leaked at exit.
	for _i in range(10):
		OS.delay_msec(50)
		await process_frame
	_measured["elapsed_ms"] = Time.get_ticks_msec() - started
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("ENGINE_FAMILY_TEST ", JSON.stringify({"pass": passed, "checks": _checks, "failed": _failures.size(),
		"min_checks": MIN_CHECKS, "measured": _measured, "failures": _failures}))
	quit(0 if passed else 1)


func _load_inputs() -> void:
	var catalog := CarCatalog.load_catalog(FileAccess.get_file_as_string(CATALOG_PATH), "res://")
	_check(bool(catalog.get("ok", false)), "car catalog loads")
	for entry: Dictionary in catalog.get("entries", []):
		_catalog_ids.append(str(entry["car_id"]))
	_check(_catalog_ids.size() == CATALOG_SIZE, "catalog lists twelve cars")
	_manifest = _json(MANIFEST_PATH)
	_check(_manifest.get("loops") is Array and _manifest["loops"].size() == FAMILY_COUNT * LAYERS.size(), "engine family manifest lists twelve loops")
	_map = _json(MAP_PATH)
	_check(not _map.is_empty(), "engine family map exists at " + MAP_PATH)
	_check(ResourceLoader.exists(BANK_PATH), "engine family bank exists at " + BANK_PATH)
	_director_constants = load("res://src/audio/audio_director.gd").get_script_constant_map()
	_max_engine_streams = int(_director_constants.get("MAX_ENGINE_STREAMS", -1))
	if ResourceLoader.exists(BANK_PATH):
		_bank_script = load(BANK_PATH)
		_bank = _bank_script.load_default()


func _catalog_coverage() -> void:
	if _bank == null:
		_check(false, "catalog coverage needs the engine family bank")
		return
	_check(_bank.problems.is_empty(), "committed map and manifest have no problems: " + str(_bank.problems))
	var mapped: Array = _bank.voices.keys()
	mapped.sort()
	var expected := _catalog_ids.duplicate()
	expected.sort()
	_check(mapped == expected, "map covers exactly the twelve catalog cars")
	var families_used := {}
	for car_id in _catalog_ids:
		var voice = _bank.resolve(car_id)
		_check(voice.uses_family() and voice.fallback_reason.is_empty(), car_id + " resolves a family without fallback")
		if not voice.uses_family():
			continue
		families_used[voice.family_id] = true
		_check(voice.pitch_scale >= _bank_script.MIN_PITCH_SCALE and voice.pitch_scale <= _bank_script.MAX_PITCH_SCALE, car_id + " pitch_scale in bounds")
		_check(voice.rev_scale >= _bank_script.MIN_REV_SCALE and voice.rev_scale <= _bank_script.MAX_REV_SCALE, car_id + " rev_scale in bounds")
		var family = voice.family
		_check(family.streams.size() == LAYERS.size(), car_id + " family has three layers")
		for layer in range(mini(family.streams.size(), LAYERS.size())):
			var stream: AudioStreamWAV = family.streams[layer]
			var label := "%s %s layer" % [car_id, LAYERS[layer]]
			_check(family.paths[layer] == "res://assets/audio/engines/engine_%s_%s.wav" % [voice.family_id, LAYERS[layer]], label + " is the committed loop")
			_check(stream != null and not stream.data.is_empty(), label + " stream has audio data")
			_check(stream != null and stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and stream.loop_begin == 0 and stream.loop_end == LOOP_FRAMES, label + " loops all 96000 frames")
			_check(stream != null and stream.mix_rate == LOOP_RATE_HZ and is_equal_approx(stream.get_length(), 2.0), label + " is 2.0 s at 48 kHz")
			_check(family.reference_hz[layer] > 0.0 and family.trim_db[layer] <= 0.0, label + " has a fundamental and a non-boosting trim")
	_check(families_used.size() == FAMILY_COUNT, "all four committed families are used")
	# Identity anchors from docs/GAME_DESIGN.md and the catalog roles.
	for entry: Dictionary in CarCatalog.load_catalog(FileAccess.get_file_as_string(CATALOG_PATH), "res://")["entries"]:
		var role := str(entry["role"])
		var family_id: String = _bank.resolve(str(entry["car_id"])).family_id
		if role == "muscle":
			_check(family_id == "muscle_low", str(entry["car_id"]) + " (muscle role) uses muscle_low")
		elif role == "rally":
			_check(family_id == "rally_raspy", str(entry["car_id"]) + " (rally role) uses rally_raspy")


func _family_streams() -> void:
	if _bank == null:
		_check(false, "family stream comparison needs the engine family bank")
		return
	var muscle = _bank.resolve("car.longshot")
	var exotic = _bank.resolve("car.prism")
	var muscle_twin = _bank.resolve("car.sandhammer")
	if not (muscle.uses_family() and exotic.uses_family() and muscle_twin.uses_family()):
		_check(false, "comparison cars resolve families")
		return
	_check(muscle.family_id != exotic.family_id, "Longshot and Prism are in different families")
	for layer in range(LAYERS.size()):
		var a: AudioStreamWAV = muscle.family.streams[layer]
		var b: AudioStreamWAV = exotic.family.streams[layer]
		_check(a != b and _sha(a.data) != _sha(b.data), "Longshot and Prism %s layers carry different audio" % LAYERS[layer])
		_check(muscle.family.reference_hz[layer] != exotic.family.reference_hz[layer], "Longshot and Prism %s fundamentals differ" % LAYERS[layer])
		_check(muscle.family.streams[layer] == muscle_twin.family.streams[layer], "same-family cars share the %s stream" % LAYERS[layer])
	# Every pair of families, compared by stream bytes only, layer by layer.
	var family_ids: Array = _bank.families.keys()
	family_ids.sort()
	var distinct_pairs := 0
	for i in range(family_ids.size()):
		for j in range(i + 1, family_ids.size()):
			var distinct := true
			for layer in range(LAYERS.size()):
				var first: AudioStreamWAV = _bank.families[family_ids[i]].streams[layer]
				var second: AudioStreamWAV = _bank.families[family_ids[j]].streams[layer]
				distinct = distinct and _sha(first.data) != _sha(second.data)
			distinct_pairs += 1 if distinct else 0
			_check(distinct, "%s and %s differ in every layer's bytes" % [family_ids[i], family_ids[j]])
	_check(distinct_pairs == 6, "all six family pairs carry different audio")
	var mix_a = _bank_script.LayerMix.new()
	var mix_b = _bank_script.LayerMix.new()
	_bank_script.compute_layers(muscle, 30.0, 0.7, mix_a)
	_bank_script.compute_layers(muscle_twin, 30.0, 0.7, mix_b)
	_check(mix_b.fundamental_hz > mix_a.fundamental_hz, "Sandhammer's per-car pitch sits above Longshot's in one family")


func _crossfade_map() -> void:
	if _bank == null:
		_check(false, "crossfade checks need the engine family bank")
		return
	var reference := _reference_conditions()
	for family_id: String in _bank.families:
		var voice = _bank_script.CarVoice.new()
		voice.car_id = "reference." + family_id
		voice.family_id = family_id
		voice.family = _bank.families[family_id]
		var mix = _bank_script.LayerMix.new()
		# At each loop's own render conditions its layer plays at unit pitch,
		# so the runtime map matches how the manifest rendered the loops.
		for layer in range(LAYERS.size()):
			var condition: Dictionary = reference.get("%s/%s" % [family_id, LAYERS[layer]], {})
			var speed: float = float(condition.get("speed_normalized", -1.0)) * _bank_script.SPEED_FULL_M_S
			_check(_bank_script.compute_layers(voice, speed, float(condition.get("throttle", 0.0)), mix), "%s %s reference mix computes" % [family_id, LAYERS[layer]])
			_check(absf(mix.pitch[layer] - 1.0) < 0.005, "%s %s layer plays at unit pitch at its render point (%.4f)" % [family_id, LAYERS[layer], mix.pitch[layer]])
		_check(_bank_script.compute_layers(voice, 0.0, 0.0, mix), family_id + " idle input computes")
		_check(mix.weights[0] > 0.99 and mix.weights[1] <= SILENT and mix.weights[2] <= SILENT, family_id + " idle input weights only the idle layer")
		_bank_script.compute_layers(voice, 45.0, 1.0, mix)
		_check(mix.weights[1] > 0.99 and mix.weights[0] <= SILENT and mix.weights[2] <= SILENT, family_id + " full throttle at speed weights only the load layer")
		var load_hz: float = mix.fundamental_hz
		_bank_script.compute_layers(voice, 45.0, 0.0, mix)
		_check(mix.weights[2] > 0.99 and mix.weights[0] <= SILENT and mix.weights[1] <= SILENT, family_id + " closed throttle at speed weights only the coast layer")
		_check(mix.fundamental_hz < load_hz, family_id + " lifting lowers the fundamental")
		_bank_script.compute_layers(voice, 0.0, 1.0, mix)
		_check(mix.weights[0] > 0.4 and mix.weights[1] > 0.4, family_id + " revving at standstill blends idle into load")
		var previous := -1.0
		var monotonic := true
		var power_ok := true
		for step in range(14):
			_bank_script.compute_layers(voice, step * 5.0, 0.5, mix)
			monotonic = monotonic and mix.fundamental_hz > previous
			previous = mix.fundamental_hz
			power_ok = power_ok and absf(mix.weights[0] + mix.weights[1] + mix.weights[2] - 1.0) < 1.0e-9
		_check(monotonic, family_id + " fundamental rises with speed")
		_check(power_ok, family_id + " crossfade weights always sum to one before layer selection")
	var procedural = _bank_script.CarVoice.new()
	_check(not _bank_script.compute_layers(procedural, 10.0, 0.5, _bank_script.LayerMix.new()), "a procedural voice has no layer mix")
	var rising: float = _bank_script.smooth_throttle(0.0, 1.0, 1.0 / 60.0)
	var falling: float = 1.0 - float(_bank_script.smooth_throttle(1.0, 0.0, 1.0 / 60.0))
	_check(rising > 0.0 and rising < 1.0 and falling > 0.0 and falling < rising, "throttle smoothing rises faster than it falls")
	var settled := 0.0
	for _i in range(60):
		settled = _bank_script.smooth_throttle(settled, 1.0, 1.0 / 60.0)
	_check(settled > 0.99, "throttle smoothing settles within one second")


## Review round 1, fixes 1 and 2, on the pure layer state machine: at most the
## allowance of layers plays, the strongest are chosen, a faded-out layer stops
## and re-enters from silence, and the summed layer gain stays at or below one
## under abrupt input, so the voice never exceeds the director's per-source
## peak assumption.
func _layer_budget() -> void:
	if _bank == null or not _bank_script.has_method("advance_layers"):
		_check(false, "layer budget checks need EngineFamilyBank.advance_layers")
		return
	_check(_bank_script.MAX_LIVE_LAYERS == 2 and _max_engine_streams == 2, "an engine voice may hold at most two streams")
	var voice = _bank.resolve("car.trailbox")
	var mix = _bank_script.LayerMix.new()
	var state = _bank_script.LayerState.new()
	_bank_script.compute_layers(voice, 0.0, 1.0, mix)
	_bank_script.advance_layers(voice, mix, state, 2, STEP_S, true)
	_check(state.live == [true, true, false], "revving at standstill plays idle and load, not coast")
	_bank_script.compute_layers(voice, 4.0, 0.6, mix)
	var weakest := _weakest(mix.weights)
	state.reset()
	_bank_script.advance_layers(voice, mix, state, 2, STEP_S, true)
	_check(mix.weights.all(func(weight: float) -> bool: return weight > SILENT) and state.live_count() == 2 and not state.live[weakest],
		"three audible weights play only the two strongest layers")
	_check(absf(state.gain[0] + state.gain[1] + state.gain[2] - 1.0) < GAIN_EPSILON, "selected layer gains are renormalized to sum to one")

	# Full throttle at speed, then a lift: load fades out and stops, coast fades
	# in alongside it, and a later full throttle restarts load from silence.
	_bank_script.compute_layers(voice, 45.0, 1.0, mix)
	state.reset()
	_bank_script.advance_layers(voice, mix, state, 2, STEP_S, true)
	_check(state.live == [false, true, false], "full throttle at speed plays only the load layer")
	_bank_script.compute_layers(voice, 45.0, 0.0, mix)
	var fade_steps := 0
	var crossfaded := false
	while state.live[1] and fade_steps < 60:
		_bank_script.advance_layers(voice, mix, state, 2, STEP_S, false)
		fade_steps += 1
		crossfaded = crossfaded or (state.live[1] and state.live[2])
	_check(crossfaded and not state.live[1] and state.live[2], "a lift crossfades load into coast, then stops load")
	_check(fade_steps == ceili(_bank_script.LAYER_FADE_S / STEP_S), "the silent load layer stops after one fade (%d steps)" % fade_steps)
	_bank_script.compute_layers(voice, 45.0, 1.0, mix)
	_bank_script.advance_layers(voice, mix, state, 2, STEP_S, false)
	_check(state.live[1] and state.gain[1] == 0.0 and state.volume_db[1] == Director.MIN_VOLUME_DB, "a re-entering layer restarts from silence")

	# One-stream allowance: the swap is sequential, never two layers at once.
	_bank_script.compute_layers(voice, 45.0, 1.0, mix)
	state.reset()
	_bank_script.advance_layers(voice, mix, state, 1, STEP_S, true)
	_bank_script.compute_layers(voice, 45.0, 0.0, mix)
	var single_ok := true
	for _i in range(12):
		_bank_script.advance_layers(voice, mix, state, 1, STEP_S, false)
		single_ok = single_ok and state.live_count() == 1
	_check(single_ok and state.live[2] and state.gain[2] > 0.99, "a one-stream engine swaps load for coast one layer at a time")

	# Shrinking the allowance while two layers play stops the quieter one at once.
	_bank_script.compute_layers(voice, 0.0, 1.0, mix)
	state.reset()
	_bank_script.advance_layers(voice, mix, state, 2, STEP_S, true)
	_bank_script.advance_layers(voice, mix, state, 1, STEP_S, false)
	_check(state.live_count() == 1, "a shrunken allowance is honoured on the next step")

	var peaks := _manifest_peaks()
	var worst := {"gain_sum": 0.0, "amplitude_sum": 0.0, "peak_bound": 0.0, "layer_starts": 0, "steps": 0}
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026120622
	var invariants_ok := true
	for family_id: String in _bank.families:
		var reference = _bank_script.CarVoice.new()
		reference.car_id = "reference." + family_id
		reference.family_id = family_id
		reference.family = _bank.families[family_id]
		for allowed in [1, 2]:
			for step_s in [STEP_S, 0.25]:
				state.reset()
				var speed := 0.0
				var throttle := 0.0
				var hold := 0
				for index in range(2000):
					if hold <= 0:
						# Abrupt jumps across the whole map, including the corners.
						speed = [0.0, 3.0, 12.0, 45.0, 70.0, rng.randf_range(0.0, 70.0)][rng.randi_range(0, 5)]
						throttle = [0.0, 1.0, 0.5, rng.randf()][rng.randi_range(0, 3)]
						hold = rng.randi_range(1, 20)
					hold -= 1
					_bank_script.compute_layers(reference, speed, throttle, mix)
					var before: Array = state.live.duplicate()
					_bank_script.advance_layers(reference, mix, state, allowed, step_s, index == 0)
					var gain_sum: float = state.gain[0] + state.gain[1] + state.gain[2]
					var amplitude: float = state.amplitude_sum()
					var bound: float = amplitude * float(peaks.get(family_id, 2.0))
					for layer in range(LAYERS.size()):
						if state.live[layer] and not before[layer]:
							worst["layer_starts"] += 1
					worst["gain_sum"] = maxf(worst["gain_sum"], gain_sum)
					worst["amplitude_sum"] = maxf(worst["amplitude_sum"], amplitude)
					worst["peak_bound"] = maxf(worst["peak_bound"], bound)
					worst["steps"] += 1
					invariants_ok = invariants_ok and state.live_count() >= 1 and state.live_count() <= allowed \
						and gain_sum <= 1.0 + GAIN_EPSILON and amplitude <= 1.0 + AMPLITUDE_EPSILON \
						and bound <= Director.SOURCE_PEAK_ASSUMPTION
	_measured["layer_worst_case"] = worst
	_check(worst["steps"] == FAMILY_COUNT * 2 * 2 * 2000, "abrupt-input sweep covered every family, allowance and step size")
	_check(invariants_ok, "abrupt inputs keep one to the allowance of layers live and the layer sum within one")
	_check(worst["amplitude_sum"] <= 1.0 + AMPLITUDE_EPSILON, "worst-case summed layer amplitude %.9f stays within one" % worst["amplitude_sum"])
	_check(worst["peak_bound"] <= Director.SOURCE_PEAK_ASSUMPTION, "worst-case layer sum times loop peak %.6f is within the director's source peak" % worst["peak_bound"])

	# The director caps reserved streams at the vehicle budget even if every
	# engine asks for two: a full eight-car field cannot exceed 16.
	var director := Director.new()
	var cars := _mix_cars([[30.0, 1.0], [30.0, 1.0], [30.0, 1.0], [30.0, 1.0], [30.0, 1.0], [30.0, 1.0], [30.0, 1.0], [30.0, 1.0]])
	for car in cars:
		car.set("engine_streams", 2)
	_check(director.setup(Director.ListenerRecord.new(), cars), "director accepts two-stream engine requests")
	var streams := _director_streams(director)
	_measured["director_two_stream_field"] = {"reserved": streams.get("reserved", -1), "active": director.get_active_voice_count(),
		"evicted": director.get_evicted_request_count(), "headroom": director.get_total_voice_headroom()}
	_check(streams.get("reserved", -1) == Director.AUDIO_VOICE_BUDGET and streams.get("live", -1) == Director.AUDIO_VOICE_BUDGET, "24 requested streams reserve exactly the 16-stream budget")
	_check(director.get_total_voice_headroom() == Director.RESERVED_OTHER_VOICES, "the full reservation leaves the 16 other-audio voices")
	_check(director.get_active_voice_count() < Director.AUDIO_VOICE_BUDGET and director.get_evicted_request_count() > 0, "sources beyond the stream budget are evicted, not overcommitted")
	_check(director.call("set_live_stream_count", 10) if director.has_method("set_live_stream_count") else false, "director accepts a backend live stream report")
	_check(director.get_total_voice_headroom() == Director.GLOBAL_VOICE_BUDGET - 10, "headroom follows the reported live streams")
	_check(not director.call("set_live_stream_count", 17) if director.has_method("set_live_stream_count") else false, "director refuses a report above its reservation")
	cars[0].set("engine_streams", 3)
	_check(not director.update(Director.ListenerRecord.new(), cars), "director refuses a three-stream engine request")
	var plain := Director.new()
	_check(plain.setup(Director.ListenerRecord.new(), _mix_cars([[30.0, 1.0], [30.0, 1.0], [30.0, 1.0], [30.0, 1.0], [30.0, 1.0], [30.0, 1.0], [30.0, 1.0], [30.0, 1.0]])), "director setup with default one-stream engines")
	_check(plain.get_active_voice_count() == 16 and _director_streams(plain).get("reserved", -1) == 16 and plain.get_total_voice_headroom() == 16, "one stream per voice keeps the previous 16-voice admission")


## Review round 2, R1-1: with every record tagged, loud rivals and tires (even
## at maximum priority) can never take streams that quiet local engines
## requested, for 1 to 4 local players with one listener and with one listener
## per player. Untagged records keep the single ranked pool, which this
## adversarial field defeats (negative control).
func _category_reservations() -> void:
	var local_role := _role("LOCAL")
	var rival_role := _role("RIVAL")
	if local_role < 0 or rival_role < 0 or not Director.new().has_method("get_category_streams"):
		_check(false, "category reservations need AudioDirector.AudioRole and get_category_streams")
		return
	var cases := {}
	for humans in range(1, 5):
		for multi in [false, true]:
			var cars := _adversarial_cars(humans, local_role, rival_role)
			var director := _adversarial_director(cars, humans, multi)
			var label := "%d local, %s" % [humans, ("%d listener%s per player" % [humans, "" if humans == 1 else "s"]) if multi else "one listener"]
			if director == null:
				_check(false, label + ": director accepts the tagged field")
				continue
			var streams: Dictionary = director.call("get_category_streams")
			var lent := mini(Director.AUDIO_VOICE_BUDGET - 3 * humans - 4, 12 - 2 * humans)
			cases[label] = streams.merged({"reserved": director.call("get_reserved_stream_count"), "evicted": director.get_evicted_request_count()})
			_check(streams == {"pooled": 0, "local_engine": 2 * humans, "local_tire": humans, "rival_engine": 4, "lent": lent},
				"%s: local engines %d, local tires %d, rival engines 4, lent %d (got %s)" % [label, 2 * humans, humans, lent, streams])
			_check(director.call("get_reserved_stream_count") == Director.AUDIO_VOICE_BUDGET, label + ": exactly 16 streams reserved")
			_check(_local_voices_whole(director, humans), label + ": every quiet local engine holds two streams and every local tire one")
	_measured["category_worst_case"] = cases

	# Negative control: untagged, the same field ranks the prioritized rivals
	# and the loud local tires first, so quiet local engines lose streams.
	var untagged := _adversarial_cars(4, -1, -1)
	var pooled := _adversarial_director(untagged, 4, false)
	var pooled_engine_streams := _local_engine_streams(pooled, 4) if pooled != null else -1
	_measured["category_control_untagged_local_engine_streams"] = pooled_engine_streams
	_check(pooled_engine_streams >= 0 and pooled_engine_streams < 8, "control: without roles the field leaves quiet local engines %d of 8 streams" % pooled_engine_streams)

	# Capacity lent to rivals returns to a local engine on the next update.
	var cars := _adversarial_cars(2, local_role, rival_role)
	var director := _adversarial_director(cars, 2, false)
	cars[1].engine_requested = false
	_check(director.update(Director.ListenerRecord.new(), cars), "a local engine that stops asking is accepted")
	var lent_out: Dictionary = director.call("get_category_streams")
	_check(lent_out["local_engine"] == 2 and lent_out["lent"] == 8 and director.call("get_reserved_stream_count") == 16, "its two streams are lent to rivals (lent 8, still 16): %s" % lent_out)
	cars[1].engine_requested = true
	_check(director.update(Director.ListenerRecord.new(), cars), "the local engine asks again")
	var reclaimed: Dictionary = director.call("get_category_streams")
	_check(reclaimed["local_engine"] == 4 and reclaimed["lent"] == 6 and director.call("get_reserved_stream_count") == 16 and _local_voices_whole(director, 2),
		"the next update returns both streams to the local engine without exceeding 16: %s" % reclaimed)

	var mixed := _adversarial_cars(2, local_role, rival_role)
	mixed[5].set("audio_role", 0)
	_check(not Director.new().setup(Director.ListenerRecord.new(), mixed), "a field with some records untagged is refused")
	var crowded := _adversarial_cars(4, local_role, rival_role)
	crowded[4].set("audio_role", local_role)
	_check(not Director.new().setup(Director.ListenerRecord.new(), crowded), "five LOCAL cars are refused")

	# Through the backend: four local players, family engines on every car and
	# abrupt inputs on every revision.
	if _bank == null:
		_check(false, "backend category run needs the engine family bank")
		return
	cars = _adversarial_cars(4, local_role, rival_role)
	director = _adversarial_director(cars, 4, true)
	var player = MixPlayer.new()
	root.add_child(player)
	var voices: Array = []
	for car_id in ["car.sparrow", "car.longshot", "car.prism", "car.rook", "car.vortex", "car.trailbox", "car.meridian", "car.thunderbrick"]:
		voices.append(_bank.resolve(car_id))
	_check(player.call("setup", director, MixPlayer.create_reference_streams(8000, 0.05), voices), "mix player accepts the tagged four-player field")
	var stats := {}
	var locals_whole := true
	var mix := _listeners_for(4)
	for index in range(120):
		for car in range(Director.MAX_CARS):
			var local := car < 4
			cars[car].speed_m_s = 0.0 if local else [60.0, 20.0, 45.0][(index / (car + 1)) % 3]
			cars[car].throttle = float((index / (car + 2)) % 2) if not local else float((index / 7) % 2)
		director.update_multi(mix, cars)
		director.advance_multi(STEP_S)
		player.apply()
		_probe_budget(stats, director, player)
		locals_whole = locals_whole and _local_voices_whole(director, 4)
	_measured["category_backend_four_local"] = stats
	_check(stats.get("violations", 1) == 0 and int(stats.get("samples", 0)) == 120, "tagged four-player field: every apply within allowances, caps and the layer sum")
	_check(locals_whole, "tagged four-player field: local engines and tires kept their reservations on every apply")
	_check(int(stats.get("max_local_engine", 99)) == 8 and int(stats.get("max_local_tire", 99)) == 4 and int(stats.get("max_rival_engine", 99)) == 4 and int(stats.get("max_lent", 99)) == 0,
		"tagged four-player field: local engines 8, local tires 4, rival engines 4, nothing lent")
	await _free_player(player)


## Review round 2, N1: a layer whose start is refused for want of a polyphony
## slot must, once a slot frees, start at gain 0 and then fade in. The test
## fills the engine player's free slots with its own silent streams so the
## real AudioStreamPlaybackPolyphonic refuses the start.
func _retry_from_silence() -> void:
	if _bank == null:
		_check(false, "retry checks need the engine family bank")
		return
	var director := Director.new()
	var cars := _mix_cars([[45.0, 1.0], [5.0, 0.0], [5.0, 0.0], [5.0, 0.0], [5.0, 0.0], [5.0, 0.0], [5.0, 0.0], [5.0, 0.0]])
	cars[0].set("engine_streams", 2)
	var listener := Director.ListenerRecord.new()
	_check(director.setup(listener, cars), "retry director setup")
	var player = MixPlayer.new()
	root.add_child(player)
	var voices: Array = []
	for _car in range(Director.MAX_CARS):
		voices.append(_bank.resolve("car.sparrow"))
	_check(player.call("setup", director, MixPlayer.create_reference_streams(8000, 0.05), voices), "retry mix player setup")
	var before: Dictionary = player.get_engine_voice_snapshot(0)
	_check(before.get("layer_live", []) == [false, true, false], "full throttle at speed holds the load layer only")
	# Let earlier stops release their slots, then take every free slot.
	OS.delay_msec(100)
	await process_frame
	var playback := player.get_player(0).get_stream_playback() as AudioStreamPlaybackPolyphonic
	var filler: AudioStream = MixPlayer.create_reference_streams(8000, 0.05)[1]
	var fillers: Array[int] = []
	for _i in range(8):
		var id := playback.play_stream(filler, 0.0, Director.MIN_VOLUME_DB, 1.0) if playback != null else AudioStreamPlaybackPolyphonic.INVALID_ID
		if id == AudioStreamPlaybackPolyphonic.INVALID_ID:
			break
		fillers.append(id)
	var polyphony := int(load("res://src/audio/audio_mix_player.gd").get_script_constant_map().get("LAYER_POLYPHONY", -1))
	_check(polyphony > 1 and fillers.size() == polyphony - 1, "the test filled the free polyphony slots (%d of %d)" % [fillers.size(), polyphony])
	# Revving at standstill selects idle beside load; every idle start is refused.
	cars[0].speed_m_s = 0.0
	var refused_ok := true
	var refusals_before := int(before.get("start_refusals", -1))
	for _i in range(4):
		director.update(listener, cars)
		player.apply()
		var blocked: Dictionary = player.get_engine_voice_snapshot(0)
		refused_ok = refused_ok and int(blocked.get("held_layers", 0)) == 1 and blocked.get("layer_live", [])[0] == false \
			and float(blocked.get("layer_gain", [1.0])[0]) == 0.0
	var after_refusals := int(player.get_engine_voice_snapshot(0).get("start_refusals", -1))
	_check(refused_ok and refusals_before >= 0 and after_refusals - refusals_before == 4, "each refused idle start leaves idle silent and not live (%d refusals)" % (after_refusals - refusals_before))
	playback.stop_stream(fillers.pop_back())
	OS.delay_msec(100)
	await process_frame
	var gains: Array[float] = []
	var volumes: Array[float] = []
	var held: Array[int] = []
	for _i in range(5):
		director.update(listener, cars)
		player.apply()
		var snapshot: Dictionary = player.get_engine_voice_snapshot(0)
		gains.append(float(snapshot.get("layer_gain", [0.0])[0]))
		volumes.append(float(snapshot.get("layer_volume_db", [0.0])[0]))
		held.append(int(snapshot.get("held_layers", 0)))
	_measured["retry_from_silence"] = {"idle_gain": gains, "idle_volume_db": volumes, "held": held, "refusals": after_refusals - refusals_before}
	_check(held[0] == 2 and gains[0] == 0.0 and volumes[0] == Director.MIN_VOLUME_DB, "the successful retry starts idle at gain 0 (-80 dB): %s" % [gains])
	var step: float = STEP_S / float(_bank_script.LAYER_FADE_S)
	_check(gains[1] > 0.0 and gains[1] <= step + GAIN_EPSILON and gains[2] > gains[1], "then idle fades in one step at a time: %s" % [gains])
	_check(absf(gains[4] - 0.5) < GAIN_EPSILON and held.all(func(count: int) -> bool: return count == 2), "and settles at its share (0.5) with both layers held")
	for id in fillers:
		playback.stop_stream(id)
	await _free_player(player)


## Eight records: cars below `humans` are local cars coasting in a slide with
## a quiet engine (input gain 0.01) and a loud tire, asking for two-stream
## engines; the rest are loud rivals (60 m/s, full throttle, 30 degrees of
## slip, maximum priority). A negative role leaves every record untagged.
func _adversarial_cars(humans: int, local_role: int, rival_role: int) -> Array:
	var cars: Array = []
	for car in range(Director.MAX_CARS):
		var record := Director.CarMixRecord.new()
		record.car_id = car
		var local := car < humans
		record.position_m = Vector3(float(car) * 3.0 - 4.0, 0.0, -10.0) if local else Vector3(float(car) * 2.0 - 8.0, 0.0, -6.0)
		record.speed_m_s = 30.0 if local else 60.0
		record.throttle = 0.0 if local else 1.0
		record.slip_deg = 30.0
		record.priority = 0 if local else Director.MAX_PRIORITY
		record.engine_input_gain = 0.01 if local else 1.0
		record.tire_input_gain = 1.0
		record.set("engine_streams", 2 if local else 1)
		if local_role >= 0:
			record.set("audio_role", local_role if local else rival_role)
		cars.append(record)
	return cars


func _adversarial_director(cars: Array, humans: int, multi: bool) -> Director:
	var director := Director.new()
	var accepted := director.setup_multi(_listeners_for(humans), cars) if multi else director.setup(Director.ListenerRecord.new(), cars)
	return director if accepted else null


## Listeners beside the rivals, so in multi-listener mode the rivals are loud.
func _listeners_for(count: int) -> Director.MultiListenerMix:
	var mix := Director.MultiListenerMix.new()
	for seat in range(count):
		var listener := Director.ListenerRecord.new()
		listener.listener_id = seat
		listener.position_m = Vector3(float(seat) * 2.0 - 3.0, 0.0, 0.0)
		mix.listeners.append(listener)
	return mix


## Whether every local car (IDs below `humans`) has its engine admitted with
## its full two-stream request and its tire admitted.
func _local_voices_whole(director: Director, humans: int) -> bool:
	var engine_streams := {}
	var tires := {}
	for slot in range(Director.GLOBAL_VOICE_BUDGET):
		var voice := director.get_voice(slot)
		if not voice.active or voice.car_id >= humans:
			continue
		if voice.kind == Director.VoiceKind.ENGINE:
			engine_streams[voice.car_id] = int(voice.get("streams"))
		else:
			tires[voice.car_id] = true
	for car in range(humans):
		if int(engine_streams.get(car, 0)) != 2 or not tires.has(car):
			return false
	return true


func _local_engine_streams(director: Director, humans: int) -> int:
	var total := 0
	for slot in range(Director.GLOBAL_VOICE_BUDGET):
		var voice := director.get_voice(slot)
		if voice.active and voice.car_id < humans and voice.kind == Director.VoiceKind.ENGINE:
			total += int(voice.get("streams"))
	return total


## AudioDirector.AudioRole value by name, or -1 on a tree without roles.
func _role(name: String) -> int:
	var roles: Variant = _director_constants.get("AudioRole", {})
	return int(roles.get(name, -1)) if roles is Dictionary else -1


func _mix_player_layers() -> void:
	var director := Director.new()
	var cars := _mix_cars([[0.0, 0.0], [45.0, 1.0], [45.0, 0.0], [20.0, 0.5], [10.0, 0.2], [30.0, 0.9], [5.0, 0.0], [12.0, 0.3]])
	# Cars 0 to 2 play as local players (two-stream engines); the rest as rivals.
	for car in range(3):
		cars[car].set("engine_streams", 2)
	var listener := Director.ListenerRecord.new()
	_check(director.setup(listener, cars), "director setup for layered playback")
	# Untyped on purpose: the J22 API is called dynamically (see header).
	var player = MixPlayer.new()
	root.add_child(player)
	var streams := MixPlayer.create_reference_streams(8000, 0.05)
	var voices: Array = []
	var families := ["car.sparrow", "car.longshot", "car.prism", "car.rook", "car.vortex", "car.trailbox", "car.meridian"]
	if _bank != null:
		for car_id in families:
			voices.append(_bank.resolve(car_id))
		voices.append(_bank.resolve("car.not_in_catalog"))
	var accepted: bool = player.call("setup", director, streams, voices) if _bank != null else player.setup(director, streams)
	_check(accepted, "mix player accepts eight engine voices: " + player.get_last_error())
	_check(player.get_child_count() == MixPlayer.VOICE_COUNT, "layered engines keep exactly sixteen players")
	if not player.has_method("get_engine_voice_snapshot") or _bank == null:
		_check(false, "mix player exposes engine voice snapshots")
		await _free_player(player)
		return
	for car in range(7):
		var snap: Dictionary = player.get_engine_voice_snapshot(car)
		var allowance := 2 if car < 3 else 1
		_check(snap["mode"] == "family" and player.get_player(car * 2).stream is AudioStreamPolyphonic, "car %d engine is a layered family voice" % car)
		_check(int(snap.get("stream_allowance", 0)) == allowance, "car %d engine holds a %d-stream allowance" % [car, allowance])
		_check(bool(snap.get("playback", false)) and int(snap.get("held_layers", 0)) >= 1 and int(snap.get("held_layers", 99)) <= allowance, "car %d engine plays one to %d layers" % [car, allowance])
		_check(player.get_player(car * 2).pitch_scale == 1.0, "car %d layered engine keeps player pitch at 1.0" % car)
		_check(player.get_player(car * 2 + 1).stream is AudioStreamWAV, "car %d tire voice is unchanged" % car)
	_check(_director_streams(director).get("reserved", -1) == Director.AUDIO_VOICE_BUDGET, "three two-stream engines fill the 16-stream reservation")
	_check(director.get_active_voice_count() + director.get_evicted_request_count() == 16 and director.get_evicted_request_count() >= 1, "19 requested streams evict the quietest sources instead of exceeding 16")
	var stats := {}
	_probe_budget(stats, director, player)
	_check(stats.get("violations", 1) == 0, "director live streams equal the held layers and fit the reservation")
	_check(_director_streams(director).get("live", 99) < Director.AUDIO_VOICE_BUDGET, "steady single-layer engines leave reserved streams unheld")
	var fallback: Dictionary = player.get_engine_voice_snapshot(7)
	_check(fallback["mode"] == "procedural" and str(fallback["fallback_reason"]).contains("car.not_in_catalog"), "unmapped car falls back with a reason")
	_check(player.get_player(14).stream is AudioStreamWAV and player.get_player(14).stream == streams[14], "fallback engine keeps the procedural stream")
	# pitch_scale is stored as a 32-bit float; the director pitch is a double.
	_check(is_equal_approx(player.get_player(14).pitch_scale, director.get_voice(_slot_for_token(director, 14)).pitch), "fallback engine keeps director pitch")
	var idle: Dictionary = player.get_engine_voice_snapshot(0)
	var full_load: Dictionary = player.get_engine_voice_snapshot(1)
	var coast: Dictionary = player.get_engine_voice_snapshot(2)
	_check(_dominant_live(idle) == 0, "idle input: the idle layer dominates and plays")
	_check(_dominant_live(full_load) == 1, "load input: the load layer dominates and plays")
	_check(_dominant_live(coast) == 2, "coast input: the coast layer dominates and plays")
	_check(int(full_load.get("held_layers", 0)) == 1 and int(coast.get("held_layers", 0)) == 1, "a single audible variant holds a single stream")
	_measured["mix_idle_db"] = idle["layer_volume_db"]
	_measured["mix_load_db"] = full_load["layer_volume_db"]
	_measured["mix_coast_db"] = coast["layer_volume_db"]

	# Car 0 opens the throttle at speed: smoothing moves one step per accepted
	# revision, and repeated apply() without a new revision does not move it.
	cars[0].speed_m_s = 40.0
	cars[0].throttle = 1.0
	_check(director.update(listener, cars) and player.apply(), "throttle step accepted")
	var first: Dictionary = player.get_engine_voice_snapshot(0)
	_check(float(first["smoothed_throttle"]) > 0.0 and float(first["smoothed_throttle"]) < 1.0, "first revision moves throttle part way")
	player.apply()
	_check(player.get_engine_voice_snapshot(0)["smoothed_throttle"] == first["smoothed_throttle"], "re-apply without a revision keeps smoothing still")
	var held_two := false
	for _i in range(60):
		director.update(listener, cars)
		player.apply()
		_probe_budget(stats, director, player)
		held_two = held_two or int(player.get_engine_voice_snapshot(0).get("held_layers", 0)) == 2
	_check(_dominant_live(player.get_engine_voice_snapshot(0)) == 1, "after one simulated second the load layer dominates and plays")
	_check(held_two, "opening the throttle crossfades on two held layers")
	cars[0].throttle = 0.0
	# Car 4 is a one-stream rival: its own lift must swap layers one at a time.
	cars[4].speed_m_s = 45.0
	cars[4].throttle = 1.0
	for _i in range(60):
		director.update(listener, cars)
		player.apply()
		_probe_budget(stats, director, player)
	cars[4].throttle = 0.0
	for _i in range(60):
		director.update(listener, cars)
		player.apply()
		_probe_budget(stats, director, player)
	_check(_dominant_live(player.get_engine_voice_snapshot(0)) == 2, "after lifting the coast layer dominates and plays")
	_check(_dominant_live(player.get_engine_voice_snapshot(4)) == 2 and int(player.get_engine_voice_snapshot(4).get("held_layers", 0)) == 1, "the one-stream rival coasts on a single layer")
	# Abrupt input on every revision: inputs jump between the corners of the map.
	for index in range(240):
		for car in range(Director.MAX_CARS):
			cars[car].speed_m_s = [0.0, 45.0, 8.0][(index / (car + 2)) % 3]
			cars[car].throttle = float((index / (car + 1)) % 2)
		director.update(listener, cars)
		player.apply()
		_probe_budget(stats, director, player)
	_measured["mix_player_budget"] = stats
	_check(stats.get("violations", 1) == 0 and int(stats.get("samples", 0)) == 421, "every apply kept held layers within allowances and the layer sum within one")
	_check(int(stats.get("max_live", 99)) <= Director.AUDIO_VOICE_BUDGET and int(stats.get("max_held", 0)) == 2, "abrupt inputs hold at most two layers per engine and 16 streams in total")

	# Revving at standstill holds idle and load. Give the audio thread real time
	# first so the stops above have released their polyphony slots.
	OS.delay_msec(100)
	await process_frame
	cars[0].speed_m_s = 0.0
	cars[0].throttle = 1.0
	for _i in range(30):
		director.update(listener, cars)
		player.apply()
	var held_before := int(player.get_engine_voice_snapshot(0).get("held_layers", 0))
	director.set_paused(true)
	player.apply()
	_check(player.get_player(0).stream_paused and player.get_engine_voice_snapshot(0)["playback"], "pause keeps the layered playback paused")
	# A re-admission with a one-stream allowance while paused stops the extra
	# layer at once, so the reported live count stays within the reservation.
	cars[0].set("engine_streams", 1)
	_check(director.update(listener, cars) and player.apply(), "paused one-stream re-admission accepted")
	var shrunk: Dictionary = player.get_engine_voice_snapshot(0)
	_check(held_before == 2 and int(shrunk.get("stream_allowance", 0)) == 1 and int(shrunk.get("held_layers", 99)) == 1, "a paused engine drops from two held layers to its new one-stream allowance")
	_check(_director_streams(director).get("live", -1) == player.get_live_stream_count(), "the director's live count matches the backend after the paused shrink")
	cars[0].set("engine_streams", 2)
	director.update(listener, cars)
	director.set_paused(false)
	player.apply()
	var resumed: Dictionary = player.get_engine_voice_snapshot(0)
	_check(not player.get_player(0).stream_paused and resumed["playback"] and int(resumed.get("held_layers", 0)) >= 1 and int(resumed.get("held_layers", 99)) <= 2, "resume restarts the playing layers within the allowance")

	cars[1].engine_requested = false
	_check(director.update(listener, cars) and player.apply(), "engine eviction accepted")
	var evicted: Dictionary = player.get_engine_voice_snapshot(1)
	_check(not player.get_player(2).playing and not evicted["playback"], "evicted engine releases its layers")
	cars[1].engine_requested = true
	_check(director.update(listener, cars) and player.apply(), "engine readmission accepted")
	_check(player.get_engine_voice_snapshot(1)["playback"], "readmitted engine restarts its layers")

	var wrong_size = MixPlayer.new()
	root.add_child(wrong_size)
	_check(not wrong_size.call("setup", director, streams, [voices[0]]), "setup refuses a partial engine voice list")
	_check(wrong_size.get_child_count() == 0, "refused setup creates no players")
	var bad_type: Array = voices.duplicate()
	bad_type[3] = "not a voice"
	_check(not wrong_size.call("setup", director, streams, bad_type), "setup refuses a non-voice entry")
	await _free_player(wrong_size)
	player.teardown()
	_check(player.get_child_count() == 0 and player.get_engine_voice_snapshot(0)["mode"] == "procedural", "teardown releases layered engines")
	await _free_player(player)


## Split-screen path: four listeners and a six-stream budget, then the full
## 16-stream budget with four local players. Layered engines must start
## exactly for the engine voices the director admits, and the four players'
## two-stream engines must keep the field within the 16-stream allocation.
func _multi_listener_layers() -> void:
	if _bank == null:
		_check(false, "multi-listener layered engines need the engine family bank")
		return
	var director := Director.new()
	var mix := Director.MultiListenerMix.new()
	for seat in range(4):
		var listener := Director.ListenerRecord.new()
		listener.listener_id = seat
		listener.position_m = Vector3(float(seat) * 20.0, 0.0, 0.0)
		mix.listeners.append(listener)
	var cars := _mix_cars([[0.0, 0.0], [45.0, 1.0], [45.0, 0.0], [20.0, 0.5], [10.0, 0.2], [30.0, 0.9], [5.0, 0.0], [12.0, 0.3]])
	for car in range(4):
		cars[car].set("engine_streams", 2)
	_check(director.setup_multi(mix, cars, 6), "four-listener director setup with a six-stream budget")
	var player = MixPlayer.new()
	root.add_child(player)
	var voices: Array = []
	for car_id in ["car.sparrow", "car.longshot", "car.prism", "car.rook", "car.vortex", "car.trailbox", "car.meridian", "car.thunderbrick"]:
		voices.append(_bank.resolve(car_id))
	_check(player.call("setup", director, MixPlayer.create_reference_streams(8000, 0.05), voices), "mix player accepts layered engines in four-listener mode")
	_check(_director_streams(director).get("reserved", -1) == 6 and director.get_active_voice_count() <= 6 and player.get_child_count() == MixPlayer.VOICE_COUNT, "six reserved streams, sixteen fixed players")
	_check(_layers_follow_admission(director, player), "only admitted engines run layers in four-listener mode")
	var small := {}
	_probe_budget(small, director, player)
	_check(_dominant(player.get_engine_voice_snapshot(1)) == 1, "four-listener mode keeps the load input on car 1")
	_check(not player.get_engine_voice_snapshot(0)["playback"], "quiet idling car 0 is not admitted under the six-voice budget")
	cars[0].speed_m_s = 40.0
	cars[0].throttle = 1.0
	for _i in range(60):
		director.update_multi(mix, cars)
		director.advance_multi(1.0 / 60.0)
		player.apply()
		_probe_budget(small, director, player)
	_check(player.get_engine_voice_snapshot(0)["playback"] and _dominant_live(player.get_engine_voice_snapshot(0)) == 1, "car 0 is admitted once loud and plays its load layer")
	_check(_layers_follow_admission(director, player), "layers still follow admission after the change")
	_measured["four_listener_six_streams"] = small
	_check(small.get("violations", 1) == 0 and int(small.get("max_reserved", 99)) <= 6, "the six-stream budget holds on every apply")
	await _free_player(player)

	# Full field, four local players: 8 local engine streams, 4 local tires and
	# 8 rival sources compete for 16 streams (docs/TECHNICAL_DESIGN.md: local
	# engines 8, rival engines 4, local tire blends 4).
	director = Director.new()
	_check(director.setup_multi(mix, cars), "four-listener director setup with the full budget")
	player = MixPlayer.new()
	root.add_child(player)
	_check(player.call("setup", director, MixPlayer.create_reference_streams(8000, 0.05), voices), "mix player accepts the four-player field")
	var full := {}
	for index in range(240):
		for car in range(Director.MAX_CARS):
			cars[car].speed_m_s = [0.0, 45.0, 8.0, 30.0][(index / (car + 3)) % 4]
			cars[car].throttle = float((index / (car + 1)) % 2)
		director.update_multi(mix, cars)
		director.advance_multi(1.0 / 60.0)
		player.apply()
		_probe_budget(full, director, player)
		full["min_headroom"] = mini(int(full.get("min_headroom", 99)), director.get_total_voice_headroom())
	_measured["four_listener_full_field"] = full
	_check(full.get("violations", 1) == 0 and int(full.get("samples", 0)) == 240, "four-player field: held layers within allowances on every apply")
	_check(int(full.get("max_reserved", 99)) == Director.AUDIO_VOICE_BUDGET and int(full.get("max_live", 99)) <= Director.AUDIO_VOICE_BUDGET, "four-player field never reserves or holds more than 16 streams")
	_check(int(full.get("min_headroom", -1)) >= Director.RESERVED_OTHER_VOICES, "four-player field always leaves the 16 other-audio voices")
	await _free_player(player)


func _layers_follow_admission(director: Director, player) -> bool:
	for car in range(Director.MAX_CARS):
		var admitted := false
		for slot in range(Director.GLOBAL_VOICE_BUDGET):
			var voice := director.get_voice(slot)
			admitted = admitted or (voice.active and voice.stream_token == car * Director.VOICES_PER_CAR)
		if bool(player.get_engine_voice_snapshot(car).get("playback", false)) != admitted:
			return false
	return true


func _bank_fallbacks() -> void:
	if _bank == null:
		_check(false, "fallback checks need the engine family bank")
		return
	var manifest := _manifest.duplicate(true)
	for loop: Dictionary in manifest["loops"]:
		if loop["family"] == "muscle_low" and loop["variant"] == "idle":
			loop["path"] = "assets/audio/engines/engine_muscle_low_idle_absent.wav"
	var manifest_path := _scratch.path_join("manifest-missing-loop.json")
	_write(manifest_path, JSON.stringify(manifest))
	var map := _map.duplicate(true)
	map["family_manifest"] = manifest_path
	var map_path := _scratch.path_join("map-missing-loop.json")
	_write(map_path, JSON.stringify(map))
	var missing_loop = _bank_script.load_from(map_path)
	var reason: String = missing_loop.resolve("car.longshot").fallback_reason
	_check(not missing_loop.resolve("car.longshot").uses_family() and reason.contains("missing") and reason.contains("engine_muscle_low_idle_absent.wav"), "missing muscle loop falls back with the path: " + reason)
	_check(not missing_loop.resolve("car.thunderbrick").uses_family(), "every muscle car falls back")
	_check(missing_loop.resolve("car.prism").uses_family() and missing_loop.resolve("car.sparrow").uses_family(), "other families still resolve")
	_check(missing_loop.problems.size() == 1, "one problem recorded for one missing loop")

	var absent = _bank_script.load_from(_scratch.path_join("absent-map.json"))
	_check(not absent.resolve("car.sparrow").uses_family() and absent.resolve("car.sparrow").fallback_reason.contains("missing"), "missing map falls back with a reason")
	var broken_path := _scratch.path_join("broken-map.json")
	_write(broken_path, "{not json")
	var broken = _bank_script.load_from(broken_path)
	_check(not broken.resolve("car.vortex").uses_family() and str(broken.problems).contains("not valid JSON"), "malformed map falls back without an engine error")
	map = _map.duplicate(true)
	map["cars"][0]["pitch_scale"] = 3.0
	map["family_manifest"] = "res://does/not/exist.json"
	var bounded_path := _scratch.path_join("map-out-of-bounds.json")
	_write(bounded_path, JSON.stringify(map))
	var bounded = _bank_script.load_from(bounded_path)
	_check(str(bounded.problems).contains("out of bounds") and str(bounded.problems).contains("manifest is missing"), "bad per-car value and missing manifest are both recorded")
	_check(not bounded.resolve(str(_map["cars"][0]["car_id"])).uses_family(), "out-of-bounds car falls back")

	# Review round 1, fix 3: wrong types and an inverted rev map fall back with
	# a recorded reason and no engine error (the run log is scanned for ERROR).
	# Each case is [label, target, key, value]: target "" is the manifest root,
	# "family/variant" one loop and "family/*" all three loops of a family.
	var cases := [
		["schema_version as an array", "", "schema_version", [1]],
		["fractional schema_version", "", "schema_version", 1.5],
		["schema_version as a string", "", "schema_version", "1"],
		["schema_version as a boolean", "", "schema_version", true],
		["loops as an object", "", "loops", {"idle": 1}],
		["fundamental_hz as an object", "muscle_low/idle", "fundamental_hz", {"hz": 55.0}],
		["fundamental_hz as a string", "muscle_low/load", "fundamental_hz", "55"],
		["fundamental_hz as an array", "muscle_low/coast", "fundamental_hz", [55.0]],
		["synth idle_hz as an array", "muscle_low/idle", "synth.idle_hz", [55.0]],
		["synth top_hz as a string", "muscle_low/*", "synth.top_hz", "300"],
		["synth as a string", "muscle_low/load", "synth", "loud"],
		["rms_dbfs as a boolean", "muscle_low/idle", "rms_dbfs", false],
		["inverted rev map", "muscle_low/*", "synth.swap", null],
		["flat rev map", "muscle_low/*", "synth.flat", null],
		["loop entry as a number", "muscle_low/idle", "", 7],
	]
	var malformed_ok := 0
	for index in range(cases.size()):
		var case: Array = cases[index]
		var whole: bool = str(case[1]).is_empty()
		var path := _scratch.path_join("manifest-malformed-%d.json" % index)
		_write(path, JSON.stringify(_mutated_manifest(case[1], case[2], case[3])))
		map = _map.duplicate(true)
		map["family_manifest"] = path
		var case_map := _scratch.path_join("map-malformed-%d.json" % index)
		_write(case_map, JSON.stringify(map))
		var loaded = _bank_script.load_from(case_map)
		var muscle = loaded.resolve("car.longshot")
		var exotic = loaded.resolve("car.prism")
		var ok: bool = not muscle.uses_family() and not muscle.fallback_reason.is_empty() and not loaded.problems.is_empty() \
			and loaded.resolve("car.thunderbrick").uses_family() == false and exotic.uses_family() != whole
		_check(ok, "malformed manifest (%s) falls back with a reason: %s" % [case[0], muscle.fallback_reason])
		malformed_ok += 1 if ok else 0
	_measured["malformed_manifest_cases"] = {"cases": cases.size(), "fallbacks": malformed_ok}

	var typed_map := _map.duplicate(true)
	typed_map["cars"][0]["pitch_scale"] = "1.0"
	typed_map["cars"][1]["rev_scale"] = [1.0]
	var typed_path := _scratch.path_join("map-wrong-types.json")
	_write(typed_path, JSON.stringify(typed_map))
	var typed = _bank_script.load_from(typed_path)
	_check(not typed.resolve(str(_map["cars"][0]["car_id"])).uses_family() and not typed.resolve(str(_map["cars"][1]["car_id"])).uses_family()
		and typed.resolve(str(_map["cars"][2]["car_id"])).uses_family() and typed.problems.size() == 2, "string and array per-car scales are refused for those cars only")
	typed_map = _map.duplicate(true)
	typed_map["family_manifest"] = 5
	_write(typed_path, JSON.stringify(typed_map))
	typed = _bank_script.load_from(typed_path)
	_check(not typed.resolve("car.vortex").uses_family() and str(typed.problems).contains("family_manifest"), "a numeric family_manifest falls back with a reason")


func _race_world_voices() -> void:
	var world := _make_world("car.longshot", "")
	_check(world.ownership_report()["initialized"] and world.ownership_report()["audio"]["setup"], "RaceWorld with Longshot initializes audio")
	_check(world._audio_mix.get_child_count() == MixPlayer.VOICE_COUNT and _count_players(world) == MixPlayer.VOICE_COUNT + 1, "RaceWorld keeps sixteen mix players and one music player")
	var expected := _expected_families()
	var sparrow_index := -1
	for car in range(world._audio_ids.size()):
		var id: String = world._audio_ids[car]
		var catalog_car: String = "car.longshot" if car == 0 else str(STARTER_CARS.get(world._recipe_for_id[id], ""))
		if catalog_car == "car.sparrow" and sparrow_index < 0:
			sparrow_index = car
		var snapshot := _engine_snapshot(world, car)
		_check(snapshot.get("mode", "") == "family" and snapshot.get("family", "") == expected.get(catalog_car, "?"), "participant %s engine uses %s's family %s" % [id, catalog_car, expected.get(catalog_car, "?")])
	_check(sparrow_index > 0, "field contains a Sparrow AI")
	_check(_engine_signature(world, 0) != _engine_signature(world, sparrow_index), "Longshot and Sparrow AI engines carry different audio")
	var report: Dictionary = world.ownership_report()["audio"]
	_check(report.get("engine_voices", []).size() == Director.MAX_CARS, "ownership report lists eight engine voices")
	var live := int(report.get("live_streams", 99))
	_check(int(report.get("reserved_streams", -1)) == Director.AUDIO_VOICE_BUDGET and live <= Director.AUDIO_VOICE_BUDGET
		and int(report.get("total_headroom", -1)) == Director.GLOBAL_VOICE_BUDGET - live, "ownership report: 16 reserved streams and headroom on the held ones")
	_check(int(_engine_snapshot(world, 0).get("stream_allowance", 0)) == _max_engine_streams, "the local player's engine has a two-stream allowance")
	var rivals_single := true
	for car in range(1, Director.MAX_CARS):
		rivals_single = rivals_single and int(_engine_snapshot(world, car).get("stream_allowance", 99)) <= 1
	_check(rivals_single, "rival engines have at most a one-stream allowance")
	var categories: Dictionary = world._audio_director.call("get_category_streams") if world._audio_director.has_method("get_category_streams") else {}
	_check(categories == {"pooled": 0, "local_engine": 2, "local_tire": 1, "rival_engine": 4, "lent": 9},
		"RaceWorld tags its records: human engine 2 and tire 1 reserved, 4 rival engines, 9 streams lent (got %s)" % categories)

	# Countdown: no input, so the human engine idles.
	var race_stats := {}
	world.set_lab_driver(true)
	world.advance_fixed_tick()
	_probe_budget(race_stats, world._audio_director, world._audio_mix)
	_check(_dominant_live(_engine_snapshot(world, 0)) == 0, "countdown idles the human engine")
	var sim: RaceSimulation = world.simulation
	var guard := 0
	while sim.state.phase != RaceState.Phase.RUNNING and guard < 600:
		world.advance_fixed_tick()
		_probe_budget(race_stats, world._audio_director, world._audio_mix)
		guard += 1
	for _i in range(240):
		world.advance_fixed_tick()
		_probe_budget(race_stats, world._audio_director, world._audio_mix)
	var loaded := _engine_snapshot(world, 0)
	_measured["race_load_snapshot"] = _brief(loaded)
	_check(_dominant_live(loaded) == 1 and float(loaded.get("engine_norm", 0.0)) > 0.3, "full-throttle running loads the human engine")
	var coast_command := DriverCommand.create(0.0, 0.0, 0.0, 0.0)
	var human_two := 0
	for _i in range(45):
		world.advance_fixed_tick(coast_command)
		_probe_budget(race_stats, world._audio_director, world._audio_mix)
		human_two += 1 if int(_engine_snapshot(world, 0).get("held_layers", 0)) == 2 else 0
	var coasting := _engine_snapshot(world, 0)
	_measured["race_coast_snapshot"] = _brief(coasting)
	race_stats["human_two_layer_ticks_in_lift"] = human_two
	_measured["race_world_budget"] = race_stats
	_check(_dominant_live(coasting) == 2, "lifting at speed coasts the human engine")
	_check(human_two > 0, "the lift crossfades the human engine on two layers")
	_check(race_stats.get("violations", 1) == 0 and int(race_stats.get("samples", 0)) == guard + 286, "every race tick kept engines within their allowances and the field within 16 streams")
	_check(float(coasting.get("layer_pitch", [0.0, 0.0, 0.0])[2]) < float(loaded.get("layer_pitch", [0.0, 0.0, 0.0])[2]), "coasting lowers the engine pitch")
	world.toggle_pause()
	_check(world._audio_mix.get_player(0).stream_paused, "race pause pauses the layered engine")
	world.toggle_pause()
	_check(not world._audio_mix.get_player(0).stream_paused and _engine_snapshot(world, 0).get("playback", false), "race resume restarts the layered engine")
	await _free_world(world)


func _race_world_fallback() -> void:
	var probe := World.new()
	var supported := "engine_family_map_path" in probe
	probe.free()
	_check(supported, "RaceWorld exposes engine_family_map_path")
	if not supported:
		return
	var world := _make_world("car.sparrow", _scratch.path_join("absent-map.json"))
	_check(world.ownership_report()["initialized"] and world.ownership_report()["audio"]["setup"], "RaceWorld initializes with a missing engine family map")
	_check(str(world.ownership_report()["audio"]["error"]).is_empty(), "missing map is not an audio error")
	for car in range(Director.MAX_CARS):
		var snapshot := _engine_snapshot(world, car)
		var player := world._audio_mix.get_player(car * 2)
		_check(snapshot.get("mode", "") == "procedural" and str(snapshot.get("fallback_reason", "")).contains("missing"), "car %d falls back to the procedural engine" % car)
		_check(player.stream is AudioStreamWAV and player.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "car %d procedural engine loops" % car)
	world.set_lab_driver(true)
	for _i in range(240):
		world.advance_fixed_tick()
	_check(world.ownership_report()["ticks_advanced"] == 240 and world.ownership_report()["audio"]["accepted_updates"] >= 240, "fallback race advances with audio updates")
	await _free_world(world)


func _audio_on_off() -> void:
	var on := await _race_trace(true)
	var off := await _race_trace(false)
	_measured["race_on"] = on.get("summary", {})
	_measured["race_off"] = off.get("summary", {})
	_check(bool(on.get("finished", false)) and bool(off.get("finished", false)), "both one-lap races finish inside the tick cap")
	var race_ticks := int(on.get("ticks", -1))
	var human_held := int(on.get("human_held_ticks", -1))
	_check(int(on.get("audio_updates", 0)) > 1000 and int(on.get("human_two_stream_ticks", -1)) == race_ticks,
		"audio-on race admitted the human's family engine with two streams on every tick (%d of %d)" % [on.get("human_two_stream_ticks", -1), race_ticks])
	_check(human_held + int(on.get("human_silent_ticks", -1)) == race_ticks and float(human_held) >= 0.9 * float(race_ticks),
		"the human engine held at least one layer on %d of %d ticks" % [human_held, race_ticks])
	var budget_on: Dictionary = on.get("budget", {})
	_check(budget_on.has("violations") and int(budget_on.get("unexplained_silent_samples", 0)) == 0,
		"every silent engine tick followed a refused layer start (%d silent engine ticks)" % int(budget_on.get("silent_engine_samples", 0)))
	var budget: Dictionary = on.get("budget", {})
	_check(budget.get("violations", 1) == 0 and int(budget.get("samples", 0)) == int(on.get("ticks", -1)), "every audio-on race tick kept engines within allowances and the layer sum within one")
	_check(int(budget.get("max_reserved", 99)) <= Director.AUDIO_VOICE_BUDGET and int(budget.get("max_live", 99)) <= Director.AUDIO_VOICE_BUDGET, "the full race never reserved or held more than 16 vehicle streams")
	_check(bool(off.get("audio_torn_down", false)) and int(off.get("audio_updates", -1)) == 0, "audio-off race ran with audio torn down")
	_check(on.get("ticks", -1) == off.get("ticks", -2), "audio on and off advance the same number of ticks")
	_check(not str(on.get("trace", "")).is_empty() and on.get("trace") == off.get("trace"), "every-tick car-state trace digests match with audio on and off")
	_check(on.get("telemetry") == off.get("telemetry"), "retained simulation telemetry digests match with audio on and off")
	_check(on.get("results") == off.get("results"), "race results match with audio on and off")
	_check(on.get("perturbed") != on.get("trace"), "negative control: one 1e-9 change at one tick changes the trace digest")


## Drive one Longshot quick race with the lab driver and hash every committed
## tick: per car, in sorted ID order, position, velocity, heading, progress,
## drift slip, distance and the executed command. RaceWorld keeps only the
## last 600 telemetry rows, so that digest is compared as well, not instead.
func _race_trace(audio_on: bool) -> Dictionary:
	var created := Time.get_ticks_msec()
	var world := _make_world("car.longshot", "")
	_measured["create_ms_%s" % audio_on] = Time.get_ticks_msec() - created
	if not audio_on:
		world._teardown_audio()
	world.set_lab_driver(true)
	var sim: RaceSimulation = world.simulation
	var ids: Array = sim.cars.keys()
	ids.sort()
	var trace := HashingContext.new()
	trace.start(HashingContext.HASH_SHA256)
	var perturbed := HashingContext.new()
	perturbed.start(HashingContext.HASH_SHA256)
	var started := Time.get_ticks_msec()
	var human_two_stream_ticks := 0
	var human_held_ticks := 0
	var two_layer_ticks := 0
	var silent_ticks: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]
	var budget := {}
	var ticks := 0
	while not sim.state.is_finished and ticks < RACE_TICK_CAP:
		world.advance_fixed_tick()
		ticks += 1
		var row := PackedFloat64Array()
		for id: String in ids:
			var runtime: RaceSimulation.CarRuntime = sim.cars[id]
			var car: CarState = runtime.car
			var command: DriverCommand = runtime.executed_command
			row.append_array([car.position_m.x, car.position_m.y, car.velocity_m_s.x, car.velocity_m_s.y,
				car.heading_rad, car.valid_progress_m, car.drift_slip_deg, runtime.distance_m,
				command.steer, command.throttle, command.brake, command.handbrake])
		trace.update(row.to_byte_array())
		if ticks == 1000:
			row[0] += 1.0e-9
		perturbed.update(row.to_byte_array())
		if audio_on:
			# Car 0 is the human. A car counts as silent on a tick when its family
			# engine is admitted but holds no layer.
			for car in range(Director.MAX_CARS):
				var engine := _engine_snapshot(world, car)
				if engine.get("mode", "") != "family" or int(engine.get("stream_allowance", 0)) <= 0:
					continue
				var held := int(engine.get("held_layers", 0))
				silent_ticks[car] += 1 if held == 0 else 0
				if car == 0:
					human_two_stream_ticks += 1 if int(engine.get("stream_allowance", 0)) == _max_engine_streams else 0
					human_held_ticks += 1 if held > 0 else 0
					two_layer_ticks += 1 if held == 2 else 0
			_probe_budget(budget, world._audio_director, world._audio_mix)
		# Yield like a running game. Measured: after thousands of ticks with no
		# frame, later frames took about 88 s each in headless runs.
		if ticks % FRAME_YIELD_TICKS == 0:
			await process_frame
	var report := world.ownership_report()
	var digest := trace.finish().hex_encode()
	var results := sim.state.results()
	var outcome := {
		"finished": sim.state.is_finished, "ticks": ticks, "trace": digest,
		"perturbed": perturbed.finish().hex_encode(),
		"telemetry": RaceSimulation.digest(sim.telemetry), "results": RaceSimulation.digest(results),
		"audio_updates": int(report["audio"]["accepted_updates"]), "audio_torn_down": bool(report["audio"]["torn_down"]),
		"human_two_stream_ticks": human_two_stream_ticks, "human_held_ticks": human_held_ticks,
		"human_silent_ticks": silent_ticks[0], "budget": budget,
		"summary": {"ticks": ticks, "telemetry_rows": sim.telemetry.size(), "finish_count": results["finish_count"],
			"wall_ms": Time.get_ticks_msec() - started, "trace": digest.substr(0, 16),
			"human_two_stream_ticks": human_two_stream_ticks, "human_held_ticks": human_held_ticks,
			"human_two_layer_ticks": two_layer_ticks, "human_silent_ticks": silent_ticks[0],
			"rival_silent_ticks": silent_ticks.slice(1), "budget": budget},
	}
	var freeing := Time.get_ticks_msec()
	await _free_world(world)
	_measured["free_ms_%s" % audio_on] = Time.get_ticks_msec() - freeing
	return outcome


func _make_world(car_id: String, map_path: String) -> World:
	Presentation.flow = null
	Presentation.selected_car_id = car_id
	Presentation.profile_snapshot = {
		"profile_id": "engine.family.test", "display_name": "Engine Family Test",
		"settings": {"effects_volume": EFFECTS_VOLUME, "music_volume": 0.25, "units": "metric"},
	}
	var world := World.new()
	if not map_path.is_empty():
		world.set("engine_family_map_path", map_path)
	root.add_child(world)
	# Ready re-enables processing for scripts that define the callbacks; turn it
	# off afterwards so a yielded frame never adds an unscripted tick.
	world.set_physics_process(false)
	world.set_process(false)
	return world


func _free_world(world: World) -> void:
	world.free()
	await process_frame


func _free_player(player: Node) -> void:
	if player.has_method("teardown"):
		player.teardown()
	player.free()
	await process_frame


func _engine_snapshot(world: World, car: int) -> Dictionary:
	var mix = world._audio_mix
	if mix == null or not mix.has_method("get_engine_voice_snapshot"):
		return {}
	return mix.get_engine_voice_snapshot(car)


## Identity of the audio an engine voice plays: the family layers' bytes for a
## layered voice, otherwise the single engine stream's bytes. Bytes only, so
## two families with identical audio would compare equal.
func _engine_signature(world: World, car: int) -> String:
	var snapshot := _engine_snapshot(world, car)
	var mix = world._audio_mix
	if snapshot.get("mode", "") == "family":
		var family = mix._engine_voices[car].family
		var parts: Array[String] = []
		for stream: AudioStreamWAV in family.streams:
			parts.append(_sha(stream.data))
		return ":".join(parts)
	var stream = mix.get_player(car * 2).stream
	return "single:" + (_sha(stream.data) if stream is AudioStreamWAV else "unknown")


func _expected_families() -> Dictionary:
	var expected := {}
	for entry in _map.get("cars", []):
		if entry is Dictionary:
			expected[str(entry.get("car_id", ""))] = str(entry.get("family", ""))
	return expected


## Manifest render conditions keyed by "family/variant".
func _reference_conditions() -> Dictionary:
	var conditions := {}
	for loop in _manifest.get("loops", []):
		if loop is Dictionary and loop.get("variant_recipe") is Dictionary:
			conditions["%s/%s" % [loop["family"], loop["variant"]]] = loop["variant_recipe"]
	return conditions


func _mix_cars(drive: Array) -> Array:
	var cars: Array = []
	for car in range(Director.MAX_CARS):
		var record := Director.CarMixRecord.new()
		record.car_id = car
		record.position_m = Vector3(float(car) * 2.0, 0.0, -5.0)
		record.speed_m_s = float(drive[car][0])
		record.throttle = float(drive[car][1])
		record.engine_input_gain = EFFECTS_VOLUME
		record.tire_input_gain = EFFECTS_VOLUME
		cars.append(record)
	return cars


func _slot_for_token(director: Director, token: int) -> int:
	for slot in range(Director.GLOBAL_VOICE_BUDGET):
		var voice := director.get_voice(slot)
		if voice.active and voice.stream_token == token:
			return slot
	return 0


func _dominant(snapshot: Dictionary) -> int:
	var weights: Array = snapshot.get("weights", [])
	if weights.size() != LAYERS.size():
		return -1
	var best := 0
	for layer in range(1, weights.size()):
		if float(weights[layer]) > float(weights[best]):
			best = layer
	return best


## Dominant weighted layer, or -1 unless that layer is also live (playing).
func _dominant_live(snapshot: Dictionary) -> int:
	var dominant := _dominant(snapshot)
	var live: Array = snapshot.get("layer_live", [])
	if dominant < 0 or live.size() != LAYERS.size() or not live[dominant]:
		return -1
	return dominant


func _weakest(weights: Array) -> int:
	var weakest := 0
	for layer in range(1, weights.size()):
		if float(weights[layer]) < float(weights[weakest]):
			weakest = layer
	return weakest


## Largest manifest loop peak per family, as a linear amplitude. Missing data
## yields 2.0, which fails every peak-bound check.
func _manifest_peaks() -> Dictionary:
	var peaks := {}
	for loop in _manifest.get("loops", []):
		if not loop is Dictionary or not loop.get("peak_dbfs") is float:
			continue
		var family := str(loop.get("family", ""))
		peaks[family] = maxf(float(peaks.get(family, 0.0)), db_to_linear(loop["peak_dbfs"]))
	return peaks


## The director's stream figures, or {} on a tree without them.
func _director_streams(director: Director) -> Dictionary:
	if not director.has_method("get_live_stream_count") or not director.has_method("get_reserved_stream_count"):
		return {}
	return {"live": director.call("get_live_stream_count"), "reserved": director.call("get_reserved_stream_count")}


## One budget sample after an apply(): every layered engine holds no more
## layers than its allowance and keeps its summed layer amplitude within one,
## and the director's live streams equal what the backend holds, within the
## reservation, the configured budget and the global headroom arithmetic.
func _probe_budget(stats: Dictionary, director: Director, player) -> void:
	stats["samples"] = int(stats.get("samples", 0)) + 1
	if player == null or not player.has_method("get_engine_voice_snapshot"):
		stats["violations"] = int(stats.get("violations", 0)) + 1
		return
	var streams := _director_streams(director)
	var ok: bool = not streams.is_empty() and player.has_method("get_live_stream_count")
	if ok:
		var live: int = streams["live"]
		var reserved: int = streams["reserved"]
		ok = live == int(player.call("get_live_stream_count")) and live <= reserved and reserved <= director.get_voice_budget() \
			and director.get_total_voice_headroom() == Director.GLOBAL_VOICE_BUDGET - live
		stats["max_live"] = maxi(int(stats.get("max_live", 0)), live)
		stats["max_reserved"] = maxi(int(stats.get("max_reserved", 0)), reserved)
		var categories: Dictionary = director.call("get_category_streams") if director.has_method("get_category_streams") else {}
		if not categories.is_empty():
			var category_total := 0
			for key: String in categories:
				category_total += int(categories[key])
				stats["max_" + key] = maxi(int(stats.get("max_" + key, 0)), int(categories[key]))
			ok = ok and category_total == reserved \
				and int(categories["local_engine"]) <= int(_director_constants.get("LOCAL_ENGINE_STREAMS", -1)) \
				and int(categories["local_tire"]) <= int(_director_constants.get("LOCAL_TIRE_STREAMS", -1)) \
				and int(categories["rival_engine"]) <= int(_director_constants.get("RIVAL_ENGINE_STREAMS", -1))
	for car in range(Director.MAX_CARS):
		var snapshot: Dictionary = player.get_engine_voice_snapshot(car)
		if snapshot.get("mode", "") != "family":
			continue
		var held := int(snapshot.get("held_layers", 99))
		var amplitude := float(snapshot.get("amplitude_sum", 99.0))
		ok = ok and held <= int(snapshot.get("stream_allowance", 0)) and amplitude <= 1.0 + AMPLITUDE_EPSILON
		stats["max_held"] = maxi(int(stats.get("max_held", 0)), held)
		stats["max_amplitude"] = maxf(float(stats.get("max_amplitude", 0.0)), amplitude)
		# An admitted engine without a held layer is only acceptable right after
		# a refused start, which the adapter counts.
		var refusals := int(snapshot.get("start_refusals", -1))
		var previous: Dictionary = stats.get("refusals_by_car", {})
		if bool(snapshot.get("playback", false)) and int(snapshot.get("stream_allowance", 0)) > 0 and held == 0:
			stats["silent_engine_samples"] = int(stats.get("silent_engine_samples", 0)) + 1
			if refusals < 0 or refusals <= int(previous.get(car, 0)):
				stats["unexplained_silent_samples"] = int(stats.get("unexplained_silent_samples", 0)) + 1
				ok = false
		previous[car] = refusals
		stats["refusals_by_car"] = previous
	if not ok:
		stats["violations"] = int(stats.get("violations", 0)) + 1
	elif not stats.has("violations"):
		stats["violations"] = 0


## Copy of the committed manifest with one field replaced. `target` is "" for
## the root, "family/variant" for one loop or "family/*" for all of a family's
## loops. `key` "synth.<name>" edits the synth block, "synth.swap" swaps
## idle_hz and top_hz, "synth.flat" sets top_hz to idle_hz, and "" replaces
## the loop entry itself.
func _mutated_manifest(target: String, key: String, value: Variant) -> Dictionary:
	var manifest := _manifest.duplicate(true)
	if target.is_empty():
		manifest[key] = value
		return manifest
	var parts := target.split("/")
	var loops: Array = manifest["loops"]
	for index in range(loops.size()):
		var loop: Dictionary = loops[index]
		if loop["family"] != parts[0] or (parts[1] != "*" and loop["variant"] != parts[1]):
			continue
		if key.is_empty():
			loops[index] = value
		elif key == "synth.swap":
			var idle: float = loop["synth"]["idle_hz"]
			loop["synth"]["idle_hz"] = loop["synth"]["top_hz"]
			loop["synth"]["top_hz"] = idle
		elif key == "synth.flat":
			loop["synth"]["top_hz"] = loop["synth"]["idle_hz"]
		elif key.begins_with("synth."):
			loop["synth"][key.substr(6)] = value
		else:
			loop[key] = value
	return manifest


func _brief(snapshot: Dictionary) -> Dictionary:
	var brief := {}
	for key in ["family", "engine_norm", "fundamental_hz", "smoothed_throttle", "weights", "layer_live", "layer_gain",
			"layer_volume_db", "layer_pitch", "held_layers", "stream_allowance", "amplitude_sum"]:
		brief[key] = snapshot.get(key)
	return brief


func _count_players(node: Node) -> int:
	var count := 1 if node is AudioStreamPlayer else 0
	for child in node.get_children():
		count += _count_players(child)
	return count


func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return {}
	return json.data


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	_check(file != null, "scratch write " + path)
	if file != null:
		file.store_string(text)
		file.close()


func _sha(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)


func _remove_tree(path: String) -> void:
	if not path.begins_with(ProjectSettings.globalize_path("user://")):
		return
	for directory in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(directory))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)
