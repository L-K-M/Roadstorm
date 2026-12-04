class_name MetalScrapeSynth
extends RefCounted
## Deterministic procedural metal-slide scrape PCM source (bounded lab slice).
##
## Pure generator for one sliding-debris scrape texture. It owns no
## AudioStreamPlayer, scene, clock, physics query, global RNG, filesystem,
## network, or simulation mutation. Identical validated inputs and seed produce
## byte-identical 16-bit little-endian mono PCM. A later reviewed integration
## step may route segments through AudioDirector/voice budget; this module does
## not.
##
## Scope seams (deliberately absent):
##   * no playback node, bus, listener, mix, or voice-budget registration;
##   * no race, debris, collision, spark, AI, score, or surface-state mutation;
##   * no external samples/assets/streams/files.
##
## The sound is a synthetic metallic scrape approximation: seeded broadband
## noise shaped by a fixed one-pole highpass/lowpass band, plus a small set of
## inharmonic ring partials to suggest metal contact. Coefficients are
## provisional laboratory values, not a frozen audio specification.
##
## Output-rights/provenance: source is original procedural code in this
## repository (no external samples). LongCat-authored creative-source release
## clearance remains open (provenance OI-02); this tool does not resolve it.
## No audible-quality claim is made; actual listening is required before use.

const DEFAULT_SAMPLE_RATE_HZ := 44100
const MIN_SAMPLE_RATE_HZ := 8000
const MAX_SAMPLE_RATE_HZ := 48000
const MIN_SEGMENT_DURATION_S := 0.05
const MAX_SEGMENT_DURATION_S := 2.0
const MAX_SEGMENT_FRAMES := 192000
const PEAK_LIMIT := 0.89
const MAX_OUTPUT_GAIN := 4.0
const MAX_COMPONENT_GAIN := 1.0e6

## One-shot or loop intent. Both modes pin exact zero endpoints. When fade_s>0
## a symmetric raised-cosine fade is applied; fade_s==0 keeps interior samples
## but still pins endpoints. Loop intent is advisory for a future director.
enum LoopMode { ONE_SHOT, LOOP }

const _NOISE_HIGHPASS_ALPHA := 0.72
const _NOISE_LOWPASS_ALPHA := 0.22


class ScrapeTuning extends RefCounted:
	var sample_rate_hz := DEFAULT_SAMPLE_RATE_HZ
	## Slide speed mapped to full intensity, m/s.
	var max_speed_m_s := 30.0
	## Below this speed the scrape is silent.
	var min_speed_m_s := 0.5
	## Inharmonic ring partial frequencies (Hz); fixed count keeps cost bounded.
	var ring_hz := PackedFloat32Array([740.0, 1180.0, 1760.0, 2630.0])
	## Relative ring gain.
	var ring_gain := 0.18
	## Broadband noise gain.
	var noise_gain := 0.72
	## Slow roughness AM depth (0..1).
	var roughness_depth := 0.35
	## Roughness rate at max speed, Hz.
	var roughness_hz := 23.0
	## Output gain before peak limiting.
	var output_gain := 1.0
	## Symmetric fade length in seconds when it fits.
	var fade_s := 0.015

	func validate() -> bool:
		return (
			_is_positive_int(sample_rate_hz)
			and sample_rate_hz >= MIN_SAMPLE_RATE_HZ
			and sample_rate_hz <= MAX_SAMPLE_RATE_HZ
			and _finite(max_speed_m_s) and max_speed_m_s > 0.0
			and _finite(min_speed_m_s) and min_speed_m_s >= 0.0
			and min_speed_m_s < max_speed_m_s
			and ring_hz != null and ring_hz.size() > 0 and ring_hz.size() <= 16
			and _finite_ring_hz()
			and _finite(ring_gain) and ring_gain >= 0.0 and ring_gain <= MAX_COMPONENT_GAIN
			and _finite(noise_gain) and noise_gain >= 0.0 and noise_gain <= MAX_COMPONENT_GAIN
			and _finite(roughness_depth) and roughness_depth >= 0.0 and roughness_depth <= 1.0
			and _finite(roughness_hz) and roughness_hz >= 0.0 and roughness_hz <= 200.0
			and _finite(output_gain) and output_gain >= 0.0 and output_gain <= MAX_OUTPUT_GAIN
			and _finite(fade_s) and fade_s >= 0.0
		)

	func _finite_ring_hz() -> bool:
		for value in ring_hz:
			var hz := float(value)
			if not _finite(hz) or hz <= 0.0 or hz > 20000.0:
				return false
		return true

	func snapshot() -> Dictionary:
		var rings: Array[float] = []
		for value in ring_hz:
			rings.append(float(value))
		return {
			"sample_rate_hz": sample_rate_hz,
			"max_speed_m_s": max_speed_m_s,
			"min_speed_m_s": min_speed_m_s,
			"ring_hz": rings,
			"ring_gain": ring_gain,
			"noise_gain": noise_gain,
			"roughness_depth": roughness_depth,
			"roughness_hz": roughness_hz,
			"output_gain": output_gain,
			"fade_s": fade_s,
		}

	func _finite(value: float) -> bool:
		return not is_nan(value) and not is_inf(value)

	func _is_positive_int(value: int) -> bool:
		return value > 0


class ScrapeParams extends RefCounted:
	## Sliding speed along the road, m/s. Negative/NaN/inf invalid.
	var slide_speed_m_s := 0.0
	## Contact intensity/pressure proxy, normalized 0..1.
	var intensity := 1.0
	## Airborne/disabled contact emits silence.
	var enabled := true
	var duration_s := 0.5
	var loop_mode := LoopMode.ONE_SHOT

	static func create(
		p_slide_speed_m_s := 0.0,
		p_intensity := 1.0,
		p_enabled := true,
		p_duration_s := 0.5,
		p_loop_mode: int = LoopMode.ONE_SHOT
	) -> ScrapeParams:
		var params := ScrapeParams.new()
		if not params.set_from_raw(p_slide_speed_m_s, p_intensity, p_enabled, p_duration_s, p_loop_mode):
			return null
		return params

	func set_from_raw(
		p_slide_speed_m_s: float,
		p_intensity: float,
		p_enabled: bool,
		p_duration_s: float,
		p_loop_mode: int
	) -> bool:
		if not _finite(p_slide_speed_m_s) or not _finite(p_intensity) or not _finite(p_duration_s):
			return false
		if p_slide_speed_m_s < 0.0 or p_intensity < 0.0 or p_intensity > 1.0:
			return false
		if p_duration_s <= 0.0:
			return false
		if p_loop_mode != LoopMode.ONE_SHOT and p_loop_mode != LoopMode.LOOP:
			return false
		slide_speed_m_s = p_slide_speed_m_s
		intensity = p_intensity
		enabled = p_enabled
		duration_s = p_duration_s
		loop_mode = p_loop_mode
		return true

	func is_normalized() -> bool:
		return (
			_finite(slide_speed_m_s) and slide_speed_m_s >= 0.0
			and _finite(intensity) and intensity >= 0.0 and intensity <= 1.0
			and _finite(duration_s) and duration_s > 0.0
			and (loop_mode == LoopMode.ONE_SHOT or loop_mode == LoopMode.LOOP)
		)

	func copy() -> ScrapeParams:
		var params := ScrapeParams.new()
		params.slide_speed_m_s = slide_speed_m_s
		params.intensity = intensity
		params.enabled = enabled
		params.duration_s = duration_s
		params.loop_mode = loop_mode
		return params

	static func _finite(value: float) -> bool:
		return not is_nan(value) and not is_inf(value)


class ScrapeSegment extends RefCounted:
	var source := &"metal_scrape"
	var sample_rate_hz := 0
	var frame_count := 0
	var requested_duration_s := 0.0
	var duration_s := 0.0
	var duration_clamped := false
	var loop_mode := LoopMode.ONE_SHOT
	var seed := 0
	var pcm_i16_le := PackedByteArray()
	var peak_amplitude_before_limit := 0.0
	var gain_applied := 1.0
	var peak_amplitude := 0.0
	var rms_amplitude := 0.0
	var dc_offset_before_removal := 0.0
	var dc_offset := 0.0
	var fade_s := 0.0
	var metadata := {}

	func byte_size() -> int:
		return pcm_i16_le.size()

	func float_at(frame_index: int) -> float:
		var offset := frame_index * 2
		var low := pcm_i16_le[offset]
		var high := pcm_i16_le[offset + 1]
		var unsigned := low | (high << 8)
		if unsigned >= 32768:
			unsigned -= 65536
		return float(unsigned) / 32767.0


static func render_scrape(
	params: ScrapeParams,
	seed_value: int = 0,
	tuning: ScrapeTuning = null
) -> ScrapeSegment:
	if params == null or not params.is_normalized():
		return null
	var st := _tuning_or_null(tuning)
	if st == null:
		return null
	var planned := _plan_segment(params.duration_s, st.sample_rate_hz)
	if not bool(planned["valid"]):
		return null
	var frames := int(planned["frame_count"])
	var samples := PackedFloat32Array()
	samples.resize(frames)
	var intensity := _scrape_intensity(st, params.slide_speed_m_s, params.intensity, params.enabled)
	var rng := RandomNumberGenerator.new()
	rng.seed = _normalize_seed(seed_value)
	var highpass_state := 0.0
	var band_state := 0.0
	var ring_phases := PackedFloat32Array()
	ring_phases.resize(st.ring_hz.size())
	var ring_omegas := PackedFloat32Array()
	ring_omegas.resize(st.ring_hz.size())
	for i in range(st.ring_hz.size()):
		ring_phases[i] = 0.0
		ring_omegas[i] = TAU * float(st.ring_hz[i]) / float(st.sample_rate_hz)
	var roughness_phase := 0.0
	var speed_norm: float = clampf(params.slide_speed_m_s / st.max_speed_m_s, 0.0, 1.0)
	var roughness_omega := TAU * st.roughness_hz * (0.35 + 0.65 * speed_norm) / float(st.sample_rate_hz)

	for i in range(frames):
		var white := rng.randf_range(-1.0, 1.0)
		var highpassed := white - highpass_state
		highpass_state += _NOISE_HIGHPASS_ALPHA * (white - highpass_state)
		band_state += _NOISE_LOWPASS_ALPHA * (highpassed - band_state)
		var ring_sum := 0.0
		for r in range(st.ring_hz.size()):
			var phase := float(ring_phases[r]) + float(ring_omegas[r])
			if phase >= TAU:
				phase = fmod(phase, TAU)
			ring_phases[r] = phase
			# Slight per-partial shape difference keeps it metallic, not tonal.
			ring_sum += sin(phase + 0.17 * float(r)) / sqrt(float(r) + 1.0)
		ring_sum = ring_sum / maxf(1.0, sqrt(float(st.ring_hz.size())))
		var roughness := 1.0 - st.roughness_depth * (0.5 + 0.5 * sin(roughness_phase))
		roughness_phase += roughness_omega
		if roughness_phase >= TAU:
			roughness_phase = fmod(roughness_phase, TAU)
		var value := (band_state * st.noise_gain + ring_sum * st.ring_gain) * intensity * roughness * st.output_gain
		samples[i] = value
	return _finalize_segment(
		samples,
		&"metal_scrape",
		params.loop_mode,
		seed_value,
		float(planned["duration_s"]),
		float(planned["requested_duration_s"]),
		bool(planned["clamped"]),
		st.sample_rate_hz,
		st.fade_s,
		{
			"slide_speed_m_s": params.slide_speed_m_s,
			"speed_normalized": speed_norm,
			"input_intensity": params.intensity,
			"enabled": params.enabled,
			"effective_intensity": intensity,
			"tuning": st.snapshot(),
		}
	)


static func _tuning_or_null(tuning) -> ScrapeTuning:
	if tuning == null:
		var defaults := ScrapeTuning.new()
		return defaults if defaults.validate() else null
	if tuning is ScrapeTuning and tuning.validate():
		return tuning
	return null


static func _scrape_intensity(st: ScrapeTuning, slide_speed_m_s: float, intensity: float, enabled: bool) -> float:
	if not enabled:
		return 0.0
	var speed_norm := clampf(
		(slide_speed_m_s - st.min_speed_m_s) / maxf(0.0001, st.max_speed_m_s - st.min_speed_m_s),
		0.0,
		1.0
	)
	var shaped := smoothstep(0.0, 1.0, speed_norm)
	return shaped * clampf(intensity, 0.0, 1.0)


static func _plan_segment(requested_s: float, sample_rate_hz: int) -> Dictionary:
	if not _finite(requested_s) or requested_s <= 0.0:
		return {"valid": false}
	var clamped := clampf(requested_s, MIN_SEGMENT_DURATION_S, MAX_SEGMENT_DURATION_S)
	var clamped_flag := absf(clamped - requested_s) > 1e-12
	var frames := int(round(clamped * float(sample_rate_hz)))
	frames = clampi(frames, 1, MAX_SEGMENT_FRAMES)
	var actual := float(frames) / float(sample_rate_hz)
	return {
		"valid": true,
		"frame_count": frames,
		"duration_s": actual,
		"requested_duration_s": requested_s,
		"clamped": clamped_flag or frames != int(round(requested_s * float(sample_rate_hz))),
	}


static func _finalize_segment(
	samples: PackedFloat32Array,
	source: StringName,
	loop_mode: int,
	seed_value: int,
	duration_s: float,
	requested_duration_s: float,
	duration_clamped: bool,
	sample_rate_hz: int,
	fade_s: float,
	metadata: Dictionary
) -> ScrapeSegment:
	if samples.is_empty():
		return null
	var finite := true
	var total := 0.0
	for sample in samples:
		if not _finite(float(sample)):
			finite = false
			break
		total += float(sample)
	if not finite:
		return null
	var dc := total / float(samples.size())
	var peak_before := 0.0
	for i in range(samples.size()):
		var value := float(samples[i]) - dc
		samples[i] = value
		peak_before = maxf(peak_before, absf(value))
	var gain := 1.0
	if peak_before > PEAK_LIMIT and peak_before > 0.0:
		gain = PEAK_LIMIT / peak_before
	if gain < 1.0:
		for i in range(samples.size()):
			samples[i] = float(samples[i]) * gain
	_apply_fade(samples, sample_rate_hz, fade_s)
	var post_peak := 0.0
	var post_total := 0.0
	var square_sum := 0.0
	for sample in samples:
		var value := float(sample)
		if not _finite(value):
			return null
		post_peak = maxf(post_peak, absf(value))
		post_total += value
		square_sum += value * value
	if post_peak > PEAK_LIMIT + 0.0001:
		return null
	var segment := ScrapeSegment.new()
	segment.source = source
	segment.sample_rate_hz = sample_rate_hz
	segment.frame_count = samples.size()
	segment.requested_duration_s = requested_duration_s
	segment.duration_s = duration_s
	segment.duration_clamped = duration_clamped
	segment.loop_mode = loop_mode
	# seed is the requested seed value as passed by caller (metadata). The
	# actual RNG uses _normalize_seed(seed_value) (32-bit mask); values differing
	# only by multiples of 2^32 produce identical samples and identical
	# normalized RNG state.
	segment.seed = seed_value
	segment.pcm_i16_le = _encode_pcm16(samples)
	segment.peak_amplitude_before_limit = peak_before
	segment.gain_applied = gain
	segment.peak_amplitude = post_peak
	segment.rms_amplitude = sqrt(square_sum / float(samples.size()))
	segment.dc_offset_before_removal = dc
	segment.dc_offset = post_total / float(samples.size())
	segment.fade_s = _effective_fade_s(samples.size(), sample_rate_hz, fade_s)
	segment.metadata = metadata
	return segment


static func _apply_fade(samples: PackedFloat32Array, sample_rate_hz: int, fade_s: float) -> void:
	# Always pin exact zero endpoints so both LoopMode.ONE_SHOT and LoopMode.LOOP
	# satisfy the documented endpoint contract even when fade_s == 0.
	if samples.is_empty():
		return
	var fade_frames := int(round(maxf(0.0, fade_s) * float(sample_rate_hz)))
	fade_frames = mini(fade_frames, samples.size() / 2)
	if fade_frames > 0:
		for i in range(fade_frames):
			var phase := 0.5 - 0.5 * cos(PI * float(i) / float(fade_frames))
			samples[i] = float(samples[i]) * phase
			var tail := samples.size() - 1 - i
			samples[tail] = float(samples[tail]) * phase
	samples[0] = 0.0
	samples[samples.size() - 1] = 0.0


static func _effective_fade_s(frame_count: int, sample_rate_hz: int, fade_s: float) -> float:
	var fade_frames := int(round(maxf(0.0, fade_s) * float(sample_rate_hz)))
	fade_frames = mini(fade_frames, frame_count / 2)
	return float(fade_frames) / float(sample_rate_hz)


static func _encode_pcm16(samples: PackedFloat32Array) -> PackedByteArray:
	var pcm := PackedByteArray()
	pcm.resize(samples.size() * 2)
	var limit := PEAK_LIMIT
	for i in range(samples.size()):
		var normalized := clampf(float(samples[i]), -limit, limit)
		var value := int(round(normalized * 32767.0))
		var max_code := int(floor(limit * 32767.0))
		value = clampi(value, -max_code, max_code)
		if value < 0:
			value += 65536
		pcm[i * 2] = value & 0xFF
		pcm[i * 2 + 1] = (value >> 8) & 0xFF
	return pcm


static func _normalize_seed(seed_value: int) -> int:
	return seed_value & 0xFFFFFFFF


static func _finite(value: float) -> bool:
	return not is_nan(value) and not is_inf(value)
