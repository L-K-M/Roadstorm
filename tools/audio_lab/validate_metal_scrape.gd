extends SceneTree
## Headless numeric validator for the bounded metal-scrape synth source.
##
## Pure-kernel checks only: no AudioStreamPlayer, scene, body, clock, listener,
## bus, filesystem, or network. No audible-quality claim.

const Synth = preload("res://src/audio/metal_scrape_synth.gd")
const DriverScript = preload("res://tools/audio_lab/metal_scrape_driver.gd")

const CASE_IDS := [
	"deterministic_replay",
	"invalid_input",
	"duration_bounds",
	"speed_intensity_response",
	"silence_when_disabled_or_stopped",
	"peak_dc_endpoint_limits",
	"seed_independence",
	"extreme_finite_tuning",
	"output_gain_behavior",
	"zero_fade_endpoints",
]

const LIMITATIONS := [
	"pure-kernel numeric checks only; no AudioStreamPlayer, listener, bus, scene, physics, or real-time clock",
	"no audible-quality, mix, comfort, or release-readiness claim; actual listening is required",
	"no live race integration, debris simulation, or voice-budget/director registration",
	"output-rights/provenance: original procedural code, no external samples; LongCat release clearance remains open (OI-02)",
]

var _checks := 0
var _failures: Array[String] = []
var _measured: Dictionary = {}


func _initialize() -> void:
	var requested := _requested_case()
	if requested == "intentional_failure":
		_finish(_run_intentional_failure(), 1)
		return
	var case_ids: Array = []
	if requested == "all":
		case_ids = CASE_IDS.duplicate()
	elif CASE_IDS.has(requested):
		case_ids = [requested]
	else:
		printerr("unknown case '%s'" % requested)
		quit(2)
		return
	var results := []
	for case_id in case_ids:
		results.append(_run_case(String(case_id)))
	var failed_cases := 0
	for result in results:
		if not bool(result["pass"]):
			failed_cases += 1
	var report := {
		"schema": "roadstorm.metal_scrape_lab.validation.v1",
		"engine_version": Engine.get_version_info(),
		"cases": results.size(),
		"checks_total": _checks,
		"checks_failed": _failures.size(),
		"failed_cases": failed_cases,
		"case_results": results,
		"measured": _measured,
		"limitations": LIMITATIONS,
	}
	_finish(report)


func _requested_case() -> String:
	var args := OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	for argument in args:
		if argument.begins_with("--case="):
			return argument.substr(7)
	var env := OS.get_environment("METAL_SCRAPE_CASE")
	if env != "":
		return env
	return "all"


func _run_case(case_id: String) -> Dictionary:
	var driver := DriverScript.new()
	match case_id:
		"deterministic_replay":
			_case_deterministic_replay(driver)
		"invalid_input":
			_case_invalid_input(driver)
		"duration_bounds":
			_case_duration_bounds(driver)
		"speed_intensity_response":
			_case_speed_intensity_response(driver)
		"silence_when_disabled_or_stopped":
			_case_silence(driver)
		"peak_dc_endpoint_limits":
			_case_peak_dc_endpoint_limits(driver)
		"seed_independence":
			_case_seed_independence(driver)
		"extreme_finite_tuning":
			_case_extreme_finite_tuning(driver)
		"output_gain_behavior":
			_case_output_gain_behavior(driver)
		"zero_fade_endpoints":
			_case_zero_fade_endpoints(driver)
	_checks += driver.checks
	for failure in driver.failures:
		_failures.append("%s: %s" % [case_id, failure])
	_measured[case_id] = driver.measured
	return {
		"id": case_id,
		"checks": driver.checks,
		"pass": driver.failures.is_empty(),
		"failures": driver.failures.duplicate(),
	}


func _case_deterministic_replay(driver) -> void:
	var params = driver.params(12.0, 0.8, true, 0.5)
	var a = driver.render(params, 123456)
	var b = driver.render(params, 123456)
	driver.check(a != null and b != null, "identical inputs render")
	if a == null or b == null:
		return
	driver.check_eq(a.pcm_i16_le, b.pcm_i16_le, "identical inputs + seed produce byte-identical PCM")
	driver.check_eq(a.frame_count, b.frame_count, "frame count stable")
	driver.check_eq(a.sample_rate_hz, b.sample_rate_hz, "sample rate stable")
	driver.check_close(float(a.metadata["effective_intensity"]), float(b.metadata["effective_intensity"]), 0.0, "effective intensity stable")
	driver.measure("frame_count", a.frame_count)
	driver.measure("rms", a.rms_amplitude)


func _case_invalid_input(driver) -> void:
	driver.check(Synth.ScrapeParams.create(NAN, 1.0) == null, "NaN speed refused")
	driver.check(Synth.ScrapeParams.create(INF, 1.0) == null, "inf speed refused")
	driver.check(Synth.ScrapeParams.create(-1.0, 1.0) == null, "negative speed refused")
	driver.check(Synth.ScrapeParams.create(1.0, NAN) == null, "NaN intensity refused")
	driver.check(Synth.ScrapeParams.create(1.0, -0.1) == null, "negative intensity refused")
	driver.check(Synth.ScrapeParams.create(1.0, 1.1) == null, ">1 intensity refused")
	driver.check(Synth.ScrapeParams.create(1.0, 1.0, true, 0.0) == null, "zero duration refused")
	driver.check(Synth.ScrapeParams.create(1.0, 1.0, true, -1.0) == null, "negative duration refused")
	driver.check(Synth.ScrapeParams.create(1.0, 1.0, true, NAN) == null, "NaN duration refused")
	driver.check(Synth.ScrapeParams.create(1.0, 1.0, true, 0.5, 99) == null, "invalid loop mode refused")

	var p = Synth.ScrapeParams.create(10.0, 0.5, true, 0.5)
	driver.check(p != null, "valid params construct")
	if p != null:
		var accepted := p.set_from_raw(NAN, 0.5, true, 0.5, Synth.LoopMode.ONE_SHOT)
		driver.check(not accepted, "failed set_from_raw refused")
		driver.check_close(p.slide_speed_m_s, 10.0, 0.0, "failed update keeps prior speed")
		driver.check_close(p.intensity, 0.5, 0.0, "failed update keeps prior intensity")

	var bad = Synth.ScrapeParams.new()
	bad.slide_speed_m_s = INF
	driver.check(driver.render(bad, 1) == null, "direct nonfinite speed render refused")

	var tuning = driver.default_tuning()
	tuning.sample_rate_hz = 1000
	driver.check(not tuning.validate(), "too-low sample rate refused")
	tuning = driver.default_tuning()
	tuning.max_speed_m_s = -1.0
	driver.check(not tuning.validate(), "negative max speed refused")
	tuning = driver.default_tuning()
	tuning.ring_gain = 1.0e300
	driver.check(not tuning.validate(), "nonfinite/overlarge gain refused")


func _case_duration_bounds(driver) -> void:
	var tuning = driver.default_tuning()
	tuning.sample_rate_hz = 22050
	var too_short = driver.render(driver.params(10.0, 1.0, true, 0.001), 1, tuning)
	driver.check(too_short != null, "short duration clamped/renders")
	if too_short != null:
		driver.check(too_short.duration_clamped, "short duration marked clamped")
		driver.check_between(too_short.duration_s, Synth.MIN_SEGMENT_DURATION_S - 0.001, Synth.MIN_SEGMENT_DURATION_S + 0.001, "short duration clamped to min")
		driver.check_eq(too_short.frame_count, int(round(Synth.MIN_SEGMENT_DURATION_S * 22050.0)), "frame count matches min")
	var too_long = driver.render(driver.params(10.0, 1.0, true, 99.0), 1, tuning)
	driver.check(too_long != null, "long duration clamped/renders")
	if too_long != null:
		driver.check(too_long.duration_clamped, "long duration marked clamped")
		driver.check(too_long.frame_count <= Synth.MAX_SEGMENT_FRAMES, "frame cap enforced")
		driver.check_between(too_long.duration_s, 0.0, Synth.MAX_SEGMENT_DURATION_S + 0.001, "duration within max")
	driver.measure("min_frames", 0 if too_short == null else too_short.frame_count)
	driver.measure("max_frames", 0 if too_long == null else too_long.frame_count)


func _case_speed_intensity_response(driver) -> void:
	var tuning = driver.default_tuning()
	var slow = driver.render(driver.params(1.0, 1.0, true, 0.4), 77, tuning)
	var med = driver.render(driver.params(8.0, 1.0, true, 0.4), 77, tuning)
	var fast = driver.render(driver.params(25.0, 1.0, true, 0.4), 77, tuning)
	driver.check(slow != null and med != null and fast != null, "speed variants render")
	if slow == null or med == null or fast == null:
		return
	var slow_rms: float = driver.rms(driver.decode_segment(slow))
	var med_rms: float = driver.rms(driver.decode_segment(med))
	var fast_rms: float = driver.rms(driver.decode_segment(fast))
	driver.check(slow_rms < med_rms, "medium speed louder than slow")
	driver.check(med_rms < fast_rms, "fast speed louder than medium")
	driver.check_close(float(slow.metadata["effective_intensity"]), driver.expected_intensity(tuning, 1.0, 1.0, true), 0.0001, "slow intensity matches formula")
	driver.check_close(float(fast.metadata["effective_intensity"]), driver.expected_intensity(tuning, 25.0, 1.0, true), 0.0001, "fast intensity matches formula")
	var half = driver.render(driver.params(20.0, 0.5, true, 0.4), 77, tuning)
	driver.check(half != null, "half intensity renders")
	if half != null:
		driver.check(driver.rms(driver.decode_segment(half)) < fast_rms, "lower input intensity reduces RMS")
	driver.measure("slow_rms", slow_rms)
	driver.measure("med_rms", med_rms)
	driver.measure("fast_rms", fast_rms)


func _case_silence(driver) -> void:
	var tuning = driver.default_tuning()
	var stopped = driver.render(driver.params(0.0, 1.0, true, 0.3), 5, tuning)
	var disabled = driver.render(driver.params(20.0, 1.0, false, 0.3), 5, tuning)
	var below_min = driver.render(driver.params(0.1, 1.0, true, 0.3), 5, tuning)
	driver.check(stopped != null and disabled != null and below_min != null, "silence cases render")
	if stopped == null or disabled == null or below_min == null:
		return
	for pair in [[stopped, "stopped"], [disabled, "disabled"], [below_min, "below_min"]]:
		var seg = pair[0]
		var name = pair[1]
		var samples = driver.decode_segment(seg)
		driver.check(driver.max_abs(samples) <= 0.0001, "%s is silent" % name)
		driver.check_close(driver.rms(samples), 0.0, 0.0001, "%s RMS near zero" % name)
		driver.check_eq(seg.pcm_i16_le[0], 0, "%s first PCM byte zero" % name)
	driver.measure("stopped_peak", driver.max_abs(driver.decode_segment(stopped)))
	driver.measure("disabled_peak", driver.max_abs(driver.decode_segment(disabled)))


func _case_peak_dc_endpoint_limits(driver) -> void:
	var tuning = driver.default_tuning()
	tuning.output_gain = 4.0 # max valid; combined with gains this should overdrive
	tuning.noise_gain = 1.0
	tuning.ring_gain = 1.0
	var seg = driver.render(driver.params(25.0, 1.0, true, 0.6, Synth.LoopMode.LOOP), 99, tuning)
	driver.check(seg != null, "overdriven render returns segment")
	if seg == null:
		return
	var samples = driver.decode_segment(seg)
	driver.check(driver.all_finite(samples), "samples finite")
	driver.check(driver.measurements_finite(seg), "measurements finite")
	driver.check(seg.peak_amplitude_before_limit > Synth.PEAK_LIMIT, "overdrive triggers limiting")
	driver.check(seg.gain_applied < 1.0, "gain applied downward")
	driver.check(seg.peak_amplitude <= Synth.PEAK_LIMIT + 0.0001, "post-limit peak bounded")
	driver.check(absf(seg.dc_offset) < 0.01, "DC offset small")
	driver.check(driver.encoded_values_in_range(seg), "encoded 16-bit in range")
	driver.check_close(samples[0], 0.0, 0.0001, "loop start endpoint zero")
	driver.check_close(samples[samples.size() - 1], 0.0, 0.0001, "loop end endpoint zero")
	# fade region moves inward: endpoints are exact zero and early fade region
	# stays well below the limited peak.
	var fade_frames := int(round(tuning.fade_s * seg.sample_rate_hz))
	driver.check(fade_frames > 10, "fade has expected frame count")
	var early_max := 0.0
	for i in range(1, mini(32, samples.size())):
		early_max = maxf(early_max, absf(samples[i]))
	driver.check(early_max < Synth.PEAK_LIMIT, "early fade region below peak limit")
	driver.check(absf(samples[1]) < 0.2, "sample after endpoint is attenuated")
	driver.measure("pre_limit_peak", seg.peak_amplitude_before_limit)
	driver.measure("gain_applied", seg.gain_applied)
	driver.measure("post_peak", seg.peak_amplitude)


func _case_seed_independence(driver) -> void:
	var params = driver.params(14.0, 0.9, true, 0.4)
	var a = driver.render(params, 1)
	var b = driver.render(params, 2)
	var c = driver.render(params, 1)
	driver.check(a != null and b != null and c != null, "seed variants render")
	if a == null or b == null or c == null:
		return
	driver.check(a.pcm_i16_le != b.pcm_i16_le, "different seeds produce different PCM")
	driver.check_eq(a.pcm_i16_le, c.pcm_i16_le, "same seed reproduces")
	# independence: two renders do not share mutable state
	var p1 = driver.params(5.0, 1.0, true, 0.2)
	var p2 = driver.params(25.0, 1.0, true, 0.2)
	var first = driver.render(p1, 10)
	var second = driver.render(p2, 10)
	var first_again = driver.render(p1, 10)
	driver.check(first != null and second != null and first_again != null, "independent renders")
	if first != null and second != null and first_again != null:
		driver.check_eq(first.pcm_i16_le, first_again.pcm_i16_le, "later different render does not affect earlier result")
		driver.check(first.pcm_i16_le != second.pcm_i16_le, "different params differ")


func _case_extreme_finite_tuning(driver) -> void:
	var tuning = driver.default_tuning()
	tuning.ring_gain = 1.0e6
	tuning.noise_gain = 1.0e6
	tuning.output_gain = 4.0
	var seg = driver.render(driver.params(25.0, 1.0, true, 0.2), 42, tuning)
	driver.check(seg != null, "extreme finite gains still render (bounded)")
	if seg != null:
		driver.check(driver.all_finite(driver.decode_segment(seg)), "extreme finite samples finite")
		driver.check(seg.peak_amplitude <= Synth.PEAK_LIMIT + 0.0001, "extreme finite peak bounded")
	# truly invalid/non-representable
	var bad = driver.default_tuning()
	bad.noise_gain = INF
	driver.check(not bad.validate(), "infinite gain rejected")
	bad = driver.default_tuning()
	bad.noise_gain = NAN
	driver.check(not bad.validate(), "NaN gain rejected")
	bad = driver.default_tuning()
	bad.ring_hz = PackedFloat32Array([100.0, NAN])
	driver.check(not bad.validate(), "NaN ring hz rejected")
	bad = driver.default_tuning()
	bad.ring_hz = PackedFloat32Array([])
	driver.check(not bad.validate(), "empty ring list rejected")



func _case_output_gain_behavior(driver) -> void:
	var base_tuning = driver.default_tuning()
	base_tuning.output_gain = 1.0
	var params = driver.params(18.0, 1.0, true, 0.4)
	var base = driver.render(params, 4242, base_tuning)
	driver.check(base != null, "base render")
	if base == null:
		return
	var base_rms: float = driver.rms(driver.decode_segment(base))

	var silent_tuning = driver.default_tuning()
	silent_tuning.output_gain = 0.0
	var silent = driver.render(params, 4242, silent_tuning)
	driver.check(silent != null, "zero output_gain renders")
	if silent != null:
		var silent_samples = driver.decode_segment(silent)
		driver.check(driver.max_abs(silent_samples) <= 0.0001, "zero output_gain is silent")
		driver.check_close(driver.rms(silent_samples), 0.0, 0.0001, "zero output_gain RMS zero")

	var low_tuning = driver.default_tuning()
	low_tuning.output_gain = 0.1
	var low = driver.render(params, 4242, low_tuning)
	driver.check(low != null, "low output_gain renders")
	if low != null:
		var low_rms: float = driver.rms(driver.decode_segment(low))
		driver.check(low_rms > 0.0, "low output_gain not silent")
		driver.check(low_rms < base_rms, "low output_gain below base")
		# proportional in non-limited region: ratio should be near 0.1
		var ratio: float = low_rms / maxf(base_rms, 0.000001)
		driver.check_between(ratio, 0.05, 0.2, "low output_gain roughly proportional")
		driver.measure("gain_ratio_low", ratio)

	var high_tuning = driver.default_tuning()
	high_tuning.output_gain = 4.0
	var high = driver.render(params, 4242, high_tuning)
	driver.check(high != null, "high output_gain renders")
	if high != null:
		driver.check(driver.all_finite(driver.decode_segment(high)), "high output_gain samples finite")
		driver.check(high.peak_amplitude <= Synth.PEAK_LIMIT + 0.0001, "high output_gain peak bounded")
		driver.check(high.gain_applied <= 1.0 + 0.0001, "high output_gain limiter gain sane")
	# determinism with non-default gain
	var a = driver.render(params, 99, high_tuning)
	var b = driver.render(params, 99, high_tuning)
	driver.check(a != null and b != null, "gain determinism renders")
	if a != null and b != null:
		driver.check_eq(a.pcm_i16_le, b.pcm_i16_le, "output_gain path deterministic")
	driver.measure("base_rms", base_rms)



func _case_zero_fade_endpoints(driver) -> void:
	# Contract: both loop modes have exact zero endpoints even when fade is zero.
	var tuning = driver.default_tuning()
	tuning.fade_s = 0.0
	for mode in [Synth.LoopMode.ONE_SHOT, Synth.LoopMode.LOOP]:
		var p = driver.params(18.0, 1.0, true, 0.4, mode)
		var seg = driver.render(p, 9001, tuning)
		var label := "one_shot" if mode == Synth.LoopMode.ONE_SHOT else "loop"
		driver.check(seg != null, "%s zero-fade renders" % label)
		if seg == null:
			continue
		var samples = driver.decode_segment(seg)
		driver.check_close(samples[0], 0.0, 0.0, "%s zero-fade first endpoint exact zero" % label)
		driver.check_close(samples[samples.size() - 1], 0.0, 0.0, "%s zero-fade last endpoint exact zero" % label)
		# Interior should not be globally flattened by endpoint pinning.
		driver.check(driver.max_abs(samples) > 0.01, "%s zero-fade interior non-silent" % label)
		driver.check(seg.peak_amplitude <= Synth.PEAK_LIMIT + 0.0001, "%s zero-fade peak bounded" % label)
		driver.check(driver.all_finite(samples), "%s zero-fade samples finite" % label)
		driver.check(absf(seg.dc_offset) < 0.02, "%s zero-fade DC small" % label)
		driver.check_close(float(seg.fade_s), 0.0, 0.0, "%s effective fade zero" % label)
	# determinism preserved
	var p = driver.params(18.0, 1.0, true, 0.4, Synth.LoopMode.LOOP)
	var a = driver.render(p, 9001, tuning)
	var b = driver.render(p, 9001, tuning)
	driver.check(a != null and b != null and a.pcm_i16_le == b.pcm_i16_le, "zero-fade deterministic")


func _run_intentional_failure() -> Dictionary:
	# Proves the harness reports failure (not exit-code greenwashing).
	var driver := DriverScript.new()
	driver.check(false, "intentional failure proof")
	return {
		"schema": "roadstorm.metal_scrape_lab.validation.v1",
		"case": "intentional_failure",
		"pass": false,
		"checks": driver.checks,
		"checks_failed": driver.failures.size(),
		"failures": driver.failures.duplicate(),
		"limitations": LIMITATIONS,
	}


func _finish(report: Dictionary, forced_exit_code: int = -1) -> void:
	var json := JSON.stringify(report)
	print("METAL_SCRAPE_LAB_RESULT %s" % json)
	print("CHECKS_TOTAL %d" % int(report.get("checks_total", report.get("checks", 0))))
	print("CHECKS_FAILED %d" % int(report.get("checks_failed", report.get("checks_failed", 0))))
	var exit_code := 0
	if forced_exit_code >= 0:
		exit_code = forced_exit_code
	elif int(report.get("checks_failed", 0)) > 0 or int(report.get("failed_cases", 0)) > 0:
		exit_code = 1
	quit(exit_code)
