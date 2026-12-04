class_name MetalScrapeLabDriver
extends RefCounted
## Black-box numeric helpers for the metal-scrape synth lab checks.
## Calls the real MetalScrapeSynth; does not re-implement synthesis.

const Synth = preload("res://src/audio/metal_scrape_synth.gd")

var checks := 0
var failures: Array[String] = []
var measured: Dictionary = {}


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func check_eq(actual, expected, message: String) -> void:
	checks += 1
	if actual != expected:
		failures.append("%s (actual=%s expected=%s)" % [message, str(actual), str(expected)])


func check_close(actual: float, expected: float, tolerance: float, message: String) -> void:
	checks += 1
	if is_nan(actual) or is_inf(actual) or absf(actual - expected) > tolerance:
		failures.append("%s (actual=%s expected=%s tol=%s)" % [message, actual, expected, tolerance])


func check_between(value: float, low: float, high: float, message: String) -> void:
	checks += 1
	if is_nan(value) or is_inf(value) or value < low - 1e-9 or value > high + 1e-9:
		failures.append("%s (value=%s range=[%s,%s])" % [message, value, low, high])


func measure(key: String, value) -> void:
	measured[key] = value


func default_tuning():
	return Synth.ScrapeTuning.new()


func params(
	slide_speed_m_s: float,
	intensity: float = 1.0,
	enabled: bool = true,
	duration_s: float = 0.5,
	loop_mode: int = Synth.LoopMode.ONE_SHOT
):
	return Synth.ScrapeParams.create(slide_speed_m_s, intensity, enabled, duration_s, loop_mode)


func render(params, seed_value: int = 0, tuning = null):
	return Synth.render_scrape(params, seed_value, tuning)


func decode_segment(segment) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if segment == null:
		return out
	out.resize(segment.frame_count)
	for i in range(segment.frame_count):
		out[i] = segment.float_at(i)
	return out


func max_abs(samples: PackedFloat32Array) -> float:
	var peak := 0.0
	for value in samples:
		peak = maxf(peak, absf(value))
	return peak


func mean(samples: PackedFloat32Array) -> float:
	if samples.is_empty():
		return 0.0
	var total := 0.0
	for value in samples:
		total += value
	return total / float(samples.size())


func rms(samples: PackedFloat32Array) -> float:
	if samples.is_empty():
		return 0.0
	var square_sum := 0.0
	for value in samples:
		square_sum += value * value
	return sqrt(square_sum / float(samples.size()))


func all_finite(samples: PackedFloat32Array) -> bool:
	for value in samples:
		if is_nan(value) or is_inf(value):
			return false
	return true


func measurements_finite(segment) -> bool:
	if segment == null:
		return false
	var values := [
		segment.peak_amplitude_before_limit,
		segment.gain_applied,
		segment.peak_amplitude,
		segment.rms_amplitude,
		segment.dc_offset_before_removal,
		segment.dc_offset,
	]
	for value in values:
		if is_nan(float(value)) or is_inf(float(value)):
			return false
	return true


func encoded_values_in_range(segment) -> bool:
	for i in range(segment.frame_count):
		var quantized: int = segment.pcm_i16_le[i * 2] | (segment.pcm_i16_le[i * 2 + 1] << 8)
		if quantized >= 32768:
			quantized -= 65536
		if quantized < -32768 or quantized > 32767:
			return false
	return true


func expected_intensity(tuning, slide_speed_m_s: float, intensity: float, enabled: bool) -> float:
	if not enabled:
		return 0.0
	var speed_norm: float = clampf(
		(slide_speed_m_s - tuning.min_speed_m_s) / maxf(0.0001, tuning.max_speed_m_s - tuning.min_speed_m_s),
		0.0,
		1.0
	)
	var shaped := smoothstep(0.0, 1.0, speed_norm)
	return shaped * clampf(intensity, 0.0, 1.0)
