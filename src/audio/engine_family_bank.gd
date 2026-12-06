extends RefCounted
## Per-car engine-family voices for the race mix (J22).
##
## `content/audio/engine_families.json` assigns every catalog car one of the
## committed engine families in `assets/audio/engines/`, plus a small per-car
## pitch and rev character. This module resolves that data into looping
## idle/load/coast streams and supplies the crossfade that `AudioMixPlayer`
## applies to one layered voice per car. It never reads or writes simulation
## objects: callers pass committed speed and throttle values.
##
## Fallback contract: a missing or invalid map, manifest or loop asset makes the
## affected cars resolve to a `CarVoice` without a family, and `AudioMixPlayer`
## keeps the procedural reference engine for them. The reason is recorded on
## the voice and in `Bank.problems`. This module pushes no engine warning or
## error itself, and checks existence before every load(). A loop file that
## exists but cannot be imported or decoded is still opened by load(), which
## may log an engine error; that case is not covered here.
##
## Crossfade model (provisional; no human listening has reviewed it). The race
## simulation exposes no engine RPM, so a normalized engine speed stands in:
##   engine_norm = clamp(|speed| / SPEED_FULL_M_S * rev_scale, 0, 1)
##   idle  = (1 - smoothstep(0, IDLE_FADE_NORM, engine_norm))
##           * (1 - IDLE_THROTTLE_YIELD * throttle)
##   load  = (1 - idle) * throttle
##   coast = (1 - idle) * (1 - throttle)
## Idle, load and coast are variants, not three simultaneous loops
## (docs/TECHNICAL_DESIGN.md). `advance_layers()` plays only the strongest one
## or two of them, as the voice's stream allowance permits, with an equal-gain
## crossfade: the selected weights are renormalized so the layer amplitudes sum
## to at most one, which keeps an engine voice inside the director's
## single-source peak assumption. Selection changes fade the outgoing layer to
## silence and stop it before the incoming layer starts from silence, so a
## re-entering layer restarts its loop phase under a short fade.
##
## Every layer is pitched so its recorded fundamental lands on the family's
## own fundamental map, the one its loops were rendered from:
##   f = idle_hz * pow(top_hz / idle_hz, engine_norm)
##       * (1 + throttle_pitch_lift * throttle) * pitch_scale
## A crossfade therefore changes character at one pitch instead of jumping
## between recorded pitches.

const Director := preload("res://src/audio/audio_director.gd")
const MusicLoop := preload("res://src/audio/music_loop.gd")

const MAP_PATH := "res://content/audio/engine_families.json"
const MAP_SCHEMA := "roadstorm.engine_family_map.v1"
const MANIFEST_SCHEMA_VERSION := 1

enum Layer { IDLE, LOAD, COAST }
const LAYER_COUNT := 3
## Manifest `variant` ids in `Layer` order.
const LAYER_IDS := ["idle", "load", "coast"]
## Most layers one engine voice ever plays; equal to the director's largest
## per-engine stream allowance.
const MAX_LIVE_LAYERS := Director.MAX_ENGINE_STREAMS

## Per-car character bounds. Narrow on purpose: the family carries identity.
const MIN_PITCH_SCALE := 0.85
const MAX_PITCH_SCALE := 1.2
const MIN_REV_SCALE := 0.85
const MAX_REV_SCALE := 1.2

## Top of the engine map, shared with the director. It is also the synth's
## 65 m/s reference that the loops' `speed_normalized` values assume.
const SPEED_FULL_M_S := Director.SPEED_FULL_M_S
## Normalized engine speed by which the idle layer has fully handed over.
const IDLE_FADE_NORM := 0.2
## Share of the idle layer that yields to load when revving at standstill.
const IDLE_THROTTLE_YIELD := 0.5
## Loops are peak-normalized, so their RMS differs by up to 6 dB. Layers louder
## than this RMS are trimmed down to it; quieter ones are left alone. Sample
## RMS from the manifest, not LUFS.
const LAYER_RMS_TARGET_DBFS := -12.0
## Layer pitch clamp. Only lightly weighted layers reach either bound.
const MIN_LAYER_PITCH := 0.25
const MAX_LAYER_PITCH := 4.0
const MIN_VOLUME_DB := -80.0
## Weight or gain at or below which a layer counts as silent.
const SILENT_WEIGHT := 1.0e-6
## Seconds for a layer gain to travel the full 0..1 range.
const LAYER_FADE_S := 0.06
## Selection bonus for an already playing layer, so near-equal weights do not
## swap layers back and forth.
const LAYER_HOLD_BONUS := 0.1
## Throttle smoothing time constants. Rising answers faster than falling, so a
## lift reads as a short coast-down rather than a hard switch.
const THROTTLE_RISE_S := 0.08
const THROTTLE_FALL_S := 0.16
## Inclusive bounds for manifest frequencies, lift and RMS.
const MIN_MANIFEST_HZ := 1.0
const MAX_MANIFEST_HZ := 20000.0
const MAX_THROTTLE_PITCH_LIFT := 4.0
const MIN_RMS_DBFS := -120.0


## One engine family resolved from the committed manifest. Shared by every car
## of the family and never mutated after loading.
class Family extends RefCounted:
	var family_id := ""
	var label := ""
	var idle_hz := 0.0
	var top_hz := 0.0
	var throttle_pitch_lift := 0.0
	## Looping streams, recorded fundamentals, gain trims and source paths, all
	## in `Layer` order.
	var streams: Array[AudioStreamWAV] = []
	var reference_hz: Array[float] = []
	var trim_db: Array[float] = []
	var paths: Array[String] = []


## One car's resolved engine voice. `family` is null when the car falls back to
## the procedural reference engine; `fallback_reason` then states why.
class CarVoice extends RefCounted:
	var car_id := ""
	var family_id := ""
	var family: Family = null
	var pitch_scale := 1.0
	var rev_scale := 1.0
	var fallback_reason := ""

	func uses_family() -> bool:
		return family != null


## Preallocated pure crossfade input: per-layer weights for all three variants
## and the pitch each would play at. `compute_layers()` overwrites every field.
class LayerMix extends RefCounted:
	var engine_norm := 0.0
	var fundamental_hz := 0.0
	var weights: Array[float] = [0.0, 0.0, 0.0]
	var pitch: Array[float] = [1.0, 1.0, 1.0]


## Per-car playback state of one layered engine, owned by the backend and
## advanced by `advance_layers()`. `live` marks layers that must be playing
## (a backend clears it when a start is refused, so the next advance starts the
## layer again from silence), `gain` is each layer's current linear amplitude
## before its RMS trim, and `volume_db` is the value playback applies.
class LayerState extends RefCounted:
	var live: Array[bool] = [false, false, false]
	var selected: Array[bool] = [false, false, false]
	var gain: Array[float] = [0.0, 0.0, 0.0]
	var target: Array[float] = [0.0, 0.0, 0.0]
	var volume_db: Array[float] = [MIN_VOLUME_DB, MIN_VOLUME_DB, MIN_VOLUME_DB]

	func live_count() -> int:
		var count := 0
		for layer in range(LAYER_COUNT):
			if live[layer]:
				count += 1
		return count

	## Sum of the linear layer amplitudes playback applies, trims included.
	func amplitude_sum() -> float:
		var total := 0.0
		for layer in range(LAYER_COUNT):
			if live[layer]:
				total += db_to_linear(volume_db[layer]) if volume_db[layer] > MIN_VOLUME_DB else 0.0
		return total

	func reset() -> void:
		for layer in range(LAYER_COUNT):
			live[layer] = false
			selected[layer] = false
			gain[layer] = 0.0
			target[layer] = 0.0
			volume_db[layer] = MIN_VOLUME_DB


class Bank extends RefCounted:
	## car_id -> CarVoice for every well-formed map entry, including fallbacks.
	var voices: Dictionary = {}
	## family_id -> Family for families whose three loops loaded.
	var families: Dictionary = {}
	## Map, manifest and asset problems, in discovery order.
	var problems: Array[String] = []

	## Always returns a voice. Unknown cars fall back with an explicit reason.
	func resolve(car_id: String) -> CarVoice:
		if voices.has(car_id):
			return voices[car_id]
		var voice := CarVoice.new()
		voice.car_id = car_id
		voice.fallback_reason = "no engine family assigned to " + car_id
		if not problems.is_empty():
			voice.fallback_reason += " (" + problems[0] + ")"
		return voice


static func load_default() -> Bank:
	return load_from(MAP_PATH)


## Read the map and its family manifest, then load every referenced family.
## Pushes no engine warning or error itself; see the fallback contract above.
static func load_from(map_path: String) -> Bank:
	var bank := Bank.new()
	var map: Variant = _read_json(map_path, "engine family map")
	if map is String:
		bank.problems.append(map)
		return bank
	if not map.get("schema") is String or map["schema"] != MAP_SCHEMA:
		bank.problems.append("engine family map schema must be " + MAP_SCHEMA)
		return bank
	var entries: Variant = map.get("cars")
	if not entries is Array:
		bank.problems.append("engine family map needs a cars array")
		return bank
	_read_cars(bank, entries)

	var manifest_path: Variant = map.get("family_manifest")
	var manifest: Variant = "engine family map needs a family_manifest path"
	if manifest_path is String:
		manifest = _read_json(manifest_path, "engine family manifest")
	if manifest is String:
		bank.problems.append(manifest)
		for voice: CarVoice in bank.voices.values():
			voice.fallback_reason = manifest
		return bank

	var specs := _family_specs(bank, manifest)
	var family_reasons := {}
	for voice: CarVoice in bank.voices.values():
		var family_id := voice.family_id
		if not bank.families.has(family_id) and not family_reasons.has(family_id):
			var loaded: Variant = _load_family(family_id, specs)
			if loaded is Family:
				bank.families[family_id] = loaded
			else:
				family_reasons[family_id] = loaded
				bank.problems.append(loaded)
		if bank.families.has(family_id):
			voice.family = bank.families[family_id]
		else:
			voice.fallback_reason = family_reasons[family_id]
	return bank


## Pure weights and pitches for one voice. Returns false and leaves `out`
## untouched for a procedural voice or nonfinite input.
static func compute_layers(voice: CarVoice, speed_m_s: float, throttle: float, out: LayerMix) -> bool:
	if voice == null or voice.family == null or out == null:
		return false
	if not is_finite(speed_m_s) or not is_finite(throttle):
		return false
	var family := voice.family
	var engine_norm := clampf(absf(speed_m_s) / SPEED_FULL_M_S * voice.rev_scale, 0.0, 1.0)
	var drive := clampf(throttle, 0.0, 1.0)
	var idle := (1.0 - smoothstep(0.0, IDLE_FADE_NORM, engine_norm)) * (1.0 - IDLE_THROTTLE_YIELD * drive)
	var moving := 1.0 - idle
	out.engine_norm = engine_norm
	out.weights[Layer.IDLE] = idle
	out.weights[Layer.LOAD] = moving * drive
	out.weights[Layer.COAST] = moving * (1.0 - drive)
	out.fundamental_hz = (
		family.idle_hz * pow(family.top_hz / family.idle_hz, engine_norm)
		* (1.0 + family.throttle_pitch_lift * drive) * voice.pitch_scale
	)
	for layer in range(LAYER_COUNT):
		out.pitch[layer] = clampf(out.fundamental_hz / family.reference_hz[layer], MIN_LAYER_PITCH, MAX_LAYER_PITCH)
	return true


## Advance one engine's layer playback toward `mix`, playing at most
## `max_live` layers (clamped to 1..MAX_LIVE_LAYERS). `snap` jumps straight to
## the targets and is used when the voice itself starts; otherwise gains move
## at most `step_s / LAYER_FADE_S` per call, a deselected layer stops once its
## gain has faded to silence, and a newly selected layer starts from silence
## only when the allowance has room. With selected targets summing to one,
## this keeps the sum of layer gains at or below one at every step.
static func advance_layers(voice: CarVoice, mix: LayerMix, state: LayerState, max_live: int, step_s: float, snap: bool) -> void:
	if voice == null or voice.family == null or mix == null or state == null:
		return
	var allowed := clampi(max_live, 1, MAX_LIVE_LAYERS)
	_select_layers(mix, state, allowed)
	if snap:
		for layer in range(LAYER_COUNT):
			state.live[layer] = state.selected[layer]
			state.gain[layer] = state.target[layer] if state.selected[layer] else 0.0
	else:
		var rate := maxf(step_s, 0.0) / LAYER_FADE_S
		for layer in range(LAYER_COUNT):
			state.gain[layer] = move_toward(state.gain[layer], state.target[layer], rate) if state.live[layer] else 0.0
			if state.live[layer] and not state.selected[layer] and state.gain[layer] <= SILENT_WEIGHT:
				state.live[layer] = false
				state.gain[layer] = 0.0
		# Only reachable if the allowance shrank while layers played: stop the
		# quietest extra layer at once rather than exceed the allowance.
		while state.live_count() > allowed:
			_stop_quietest(state)
		_start_selected(state, allowed)
	for layer in range(LAYER_COUNT):
		var gain := state.gain[layer]
		if not state.live[layer] or gain <= SILENT_WEIGHT:
			state.volume_db[layer] = MIN_VOLUME_DB
		else:
			state.volume_db[layer] = clampf(linear_to_db(gain) + voice.family.trim_db[layer], MIN_VOLUME_DB, 0.0)


## One deterministic smoothing step from `current` toward `target`.
static func smooth_throttle(current: float, target: float, step_s: float) -> float:
	var tau := THROTTLE_RISE_S if target > current else THROTTLE_FALL_S
	var alpha := 1.0 - exp(-maxf(step_s, 0.0) / tau)
	return clampf(current + (target - current) * alpha, 0.0, 1.0)


## Select the `allowed` strongest audible layers (a playing layer scores
## LAYER_HOLD_BONUS higher; ties keep layer order) and renormalize their
## weights into targets that sum to one.
static func _select_layers(mix: LayerMix, state: LayerState, allowed: int) -> void:
	for layer in range(LAYER_COUNT):
		state.selected[layer] = false
	for _pick in range(allowed):
		var best := -1
		var best_score := -1.0
		for layer in range(LAYER_COUNT):
			if state.selected[layer] or mix.weights[layer] <= SILENT_WEIGHT:
				continue
			var score := mix.weights[layer] + (LAYER_HOLD_BONUS if state.live[layer] else 0.0)
			if score > best_score:
				best = layer
				best_score = score
		if best < 0:
			break
		state.selected[best] = true
	var total := 0.0
	for layer in range(LAYER_COUNT):
		if state.selected[layer]:
			total += mix.weights[layer]
	for layer in range(LAYER_COUNT):
		state.target[layer] = mix.weights[layer] / total if state.selected[layer] and total > 0.0 else 0.0


static func _stop_quietest(state: LayerState) -> void:
	var quietest := -1
	for layer in range(LAYER_COUNT):
		if state.live[layer] and (quietest < 0 or state.gain[layer] < state.gain[quietest]):
			quietest = layer
	state.live[quietest] = false
	state.gain[quietest] = 0.0


## Start not-yet-playing selected layers, strongest target first, from silence.
static func _start_selected(state: LayerState, allowed: int) -> void:
	for _pick in range(LAYER_COUNT):
		if state.live_count() >= allowed:
			return
		var best := -1
		for layer in range(LAYER_COUNT):
			if state.selected[layer] and not state.live[layer] and (best < 0 or state.target[layer] > state.target[best]):
				best = layer
		if best < 0:
			return
		state.live[best] = true
		state.gain[best] = 0.0


static func _read_cars(bank: Bank, entries: Array) -> void:
	for index in range(entries.size()):
		var entry: Variant = entries[index]
		if not entry is Dictionary:
			bank.problems.append("engine family map car %d must be an object" % index)
			continue
		var car_id: Variant = entry.get("car_id")
		var family_id: Variant = entry.get("family")
		if not car_id is String or car_id.is_empty() or not family_id is String or family_id.is_empty():
			bank.problems.append("engine family map car %d needs car_id and family strings" % index)
			continue
		if bank.voices.has(car_id):
			bank.problems.append("engine family map repeats " + car_id)
			continue
		var pitch_scale := _bounded(entry.get("pitch_scale", 1.0), MIN_PITCH_SCALE, MAX_PITCH_SCALE)
		var rev_scale := _bounded(entry.get("rev_scale", 1.0), MIN_REV_SCALE, MAX_REV_SCALE)
		if is_nan(pitch_scale) or is_nan(rev_scale):
			bank.problems.append("engine family map %s has pitch_scale or rev_scale out of bounds" % car_id)
			continue
		var voice := CarVoice.new()
		voice.car_id = car_id
		voice.family_id = family_id
		voice.pitch_scale = pitch_scale
		voice.rev_scale = rev_scale
		bank.voices[car_id] = voice


## Group manifest loops by family. Malformed loops are reported and skipped, so
## their family later fails the three-layer completeness check.
static func _family_specs(bank: Bank, manifest: Dictionary) -> Dictionary:
	var specs := {}
	if _whole_number(manifest.get("schema_version")) != MANIFEST_SCHEMA_VERSION or not manifest.get("loops") is Array:
		bank.problems.append("engine family manifest must be schema_version 1 with a loops array")
		return specs
	for loop: Variant in manifest["loops"]:
		var row := _loop_row(loop)
		if row.is_empty():
			bank.problems.append("engine family manifest has a malformed loop entry")
			continue
		var family: Dictionary = specs.get(row["family"], {})
		if family.has(row["variant"]):
			bank.problems.append("engine family manifest repeats %s/%s" % [row["family"], row["variant"]])
			continue
		family[row["variant"]] = row
		specs[row["family"]] = family
	return specs


## A validated loop row with numbers already converted to float, or {} when
## any field has the wrong type or range, or the rev map is not increasing.
static func _loop_row(loop: Variant) -> Dictionary:
	if not loop is Dictionary or not loop.get("synth") is Dictionary:
		return {}
	var synth: Dictionary = loop["synth"]
	for key in ["family", "variant", "path"]:
		if not loop.get(key) is String or loop[key].is_empty():
			return {}
	if not loop["variant"] in LAYER_IDS:
		return {}
	var fundamental := _bounded(loop.get("fundamental_hz"), MIN_MANIFEST_HZ, MAX_MANIFEST_HZ)
	var idle := _bounded(synth.get("idle_hz"), MIN_MANIFEST_HZ, MAX_MANIFEST_HZ)
	var top := _bounded(synth.get("top_hz"), MIN_MANIFEST_HZ, MAX_MANIFEST_HZ)
	var lift := _bounded(synth.get("throttle_pitch_lift"), 0.0, MAX_THROTTLE_PITCH_LIFT)
	var rms := _bounded(loop.get("rms_dbfs"), MIN_RMS_DBFS, 0.0)
	if is_nan(fundamental) or is_nan(idle) or is_nan(top) or is_nan(lift) or is_nan(rms):
		return {}
	if top <= idle:
		return {}
	var label: Variant = loop.get("family_label", "")
	return {
		"family": loop["family"], "label": label if label is String else "",
		"variant": loop["variant"], "path": loop["path"],
		"fundamental_hz": fundamental, "rms_dbfs": rms,
		"idle_hz": idle, "top_hz": top, "throttle_pitch_lift": lift,
	}


## Returns a Family, or a String reason when any layer is absent or unusable.
static func _load_family(family_id: String, specs: Dictionary) -> Variant:
	if not specs.has(family_id):
		return "engine family %s is not in the manifest" % family_id
	var rows: Dictionary = specs[family_id]
	var family := Family.new()
	family.family_id = family_id
	for layer in range(LAYER_COUNT):
		var variant: String = LAYER_IDS[layer]
		if not rows.has(variant):
			return "engine family %s has no %s loop" % [family_id, variant]
		var row: Dictionary = rows[variant]
		var idle_hz: float = row["idle_hz"]
		var top_hz: float = row["top_hz"]
		var lift: float = row["throttle_pitch_lift"]
		if layer == Layer.IDLE:
			family.label = row["label"]
			family.idle_hz = idle_hz
			family.top_hz = top_hz
			family.throttle_pitch_lift = lift
		elif idle_hz != family.idle_hz or top_hz != family.top_hz or lift != family.throttle_pitch_lift:
			return "engine family %s loops disagree on the fundamental map" % family_id
		var path: String = row["path"]
		var resource_path := path if path.begins_with("res://") else "res://" + path
		# Check first: load() of an absent path would log an engine error.
		if not ResourceLoader.exists(resource_path):
			return "engine family %s loop asset is missing: %s" % [family_id, resource_path]
		var stream: AudioStreamWAV = MusicLoop.from_wav(resource_path)
		if stream == null:
			return "engine family %s loop asset has no decodable audio: %s" % [family_id, resource_path]
		var rms_dbfs: float = row["rms_dbfs"]
		family.streams.append(stream)
		family.reference_hz.append(row["fundamental_hz"])
		family.trim_db.append(minf(0.0, LAYER_RMS_TARGET_DBFS - rms_dbfs))
		family.paths.append(resource_path)
	return family


## Returns a String reason or the parsed Dictionary. Uses JSON.parse() rather
## than parse_string(), which would log an engine error on malformed text.
static func _read_json(path: String, what: String) -> Variant:
	if not FileAccess.file_exists(path):
		return "%s is missing: %s" % [what, path]
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return "%s is not valid JSON: %s line %d" % [what, path, json.get_error_line()]
	if not json.data is Dictionary:
		return "%s must be a JSON object: %s" % [what, path]
	return json.data


## Finite int or float inside [low, high], else NAN. Strings, booleans, arrays
## and objects are refused before any conversion.
static func _bounded(value: Variant, low: float, high: float) -> float:
	if not (value is float or value is int):
		return NAN
	var number := float(value)
	return number if is_finite(number) and number >= low and number <= high else NAN


## Integral number (JSON numbers parse as float), else -1. Fractional,
## nonfinite and non-numeric values are refused before any conversion.
static func _whole_number(value: Variant) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and value == floorf(value) and absf(value) < 1.0e9:
		return int(value)
	return -1
