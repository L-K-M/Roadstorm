extends SceneTree
## Pinned-Godot isolated import and playback validator for the committed
## 60-second original race-theme WAV.
##
## Run from an isolated project copy after a headless import:
##   godot --headless --audio-driver Dummy --path <project> \
##       --script res://tools/music_lab/verify_godot_import.gd --case=all
##
## The runner stages a private copy and writes a lab-only `.wav.import` sidecar
## that forces uncompressed 16-bit PCM with a full-duration forward loop. That
## makes the imported stream bytes inspectable; it is not a claim about the
## project's eventual compressed-import settings.
##
## These checks prove resource type, format, sample rate, stereo layout,
## duration, source-data preservation, decoded sample finiteness, loop points
## and dummy-driver play/stop flags. They do NOT prove audible output, mix
## balance, compressed-decoder cost, engine loop seeking or M5 acceptance.

const WAV_PATH := "res://assets/audio/race_theme_candidate.wav"
const EXPECTED_SAMPLE_RATE := 48000
const EXPECTED_CHANNELS := 2
const EXPECTED_BITS_PER_SAMPLE := 16
const EXPECTED_DURATION_SECONDS := 60.0
const EXPECTED_FRAMES := 2880000
const EXPECTED_DATA_BYTES := EXPECTED_FRAMES * EXPECTED_CHANNELS * 2
const EXPECTED_FORMAT_TAG_PCM := 1

const CASE_IDS := [
	"imported_stream",
	"decoded_pcm",
	"loop_configuration",
	"dummy_playback",
]

const LIMITATIONS := [
	"Dummy audio driver only: play/stop flags and stream assignment are observed, never audible output, timbre, comfort or speaker balance.",
	"Godot's dummy audio driver leaves its playback objects for process exit and prints a known ObjectDB leak warning; playback uses a lab-created equivalent stream so the cached import resource is not pinned and no ERROR-level engine diagnostic is emitted.",
	"The lab forces uncompressed 16-bit PCM and a forward loop through a private import sidecar so decoded bytes are inspectable; the project's eventual compressed import settings and decoder cost are not tested.",
	"Loop checks verify configured sample points and the imported loop region; they do not prove runtime loop seeking, click-free seam audibility or engine playback scheduling.",
	"No bus routing, listener, attenuation, stereo placement, four-player mix or in-game integration is exercised.",
	"Technical import and playback evidence is not listening approval and makes no M5 acceptance claim.",
]

var _checks := 0
var _failures: Array[String] = []
var _measured: Dictionary = {}
var _case_measured: Dictionary = {}
var _frame := 0
var _requested_case := "all"
var _stream: AudioStreamWAV = null
var _source: Dictionary = {}


func _initialize() -> void:
	for argument in OS.get_cmdline_args():
		if argument.begins_with("--case="):
			_requested_case = argument.substr(7)
	var from_environment := OS.get_environment("MUSIC_GODOT_CASE")
	if from_environment != "":
		_requested_case = from_environment


func _process(_delta: float) -> bool:
	# Let the tree finish initialization so AudioStreamPlayer.play() behaves like
	# a running scene under the dummy driver.
	_frame += 1
	if _frame < 2:
		return false
	_run_all()
	return true


func _run_all() -> void:
	_source = _read_source_wav()
	if ResourceLoader.exists(WAV_PATH):
		_stream = load(WAV_PATH) as AudioStreamWAV
	if _requested_case == "intentional_failure":
		var proof := _run_intentional_failure()
		_finish(proof, 1)
		return
	var case_ids: Array = []
	if _requested_case == "all":
		case_ids = CASE_IDS.duplicate()
	elif CASE_IDS.has(_requested_case):
		case_ids = [_requested_case]
	else:
		printerr(
			"unknown case '%s'; use all, one of %s, or intentional_failure"
			% [_requested_case, str(CASE_IDS)]
		)
		_finish({}, 2)
		return
	var results := []
	for case_id in case_ids:
		results.append(_run_case(String(case_id)))
	var failed_cases := 0
	for result in results:
		if not bool(result["pass"]):
			failed_cases += 1
	var report := {
		"schema": "roadstorm.music_godot_import.validation.v1",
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


func _run_case(case_id: String) -> Dictionary:
	var before_checks := _checks
	var before_failures := _failures.size()
	_case_measured = {}
	match case_id:
		"imported_stream":
			_case_imported_stream()
		"decoded_pcm":
			_case_decoded_pcm()
		"loop_configuration":
			_case_loop_configuration()
		"dummy_playback":
			_case_dummy_playback()
	var case_failures: Array[String] = []
	for index in range(before_failures, _failures.size()):
		case_failures.append(_failures[index])
	_measured[case_id] = _case_measured.duplicate(true)
	return {
		"id": case_id,
		"checks": _checks - before_checks,
		"pass": case_failures.is_empty(),
		"failures": case_failures,
	}


# --- Cases ------------------------------------------------------------------


func _case_imported_stream() -> void:
	check(ResourceLoader.exists(WAV_PATH), "ResourceLoader sees the committed WAV")
	check(_stream != null, "the committed WAV imports as a resource")
	if _stream == null:
		return
	check(_stream is AudioStreamWAV, "imported resource is an AudioStreamWAV")
	check_eq(_stream.get_class(), "AudioStreamWAV", "imported class name is AudioStreamWAV")
	check_eq(
		_stream.format,
		AudioStreamWAV.FORMAT_16_BITS,
		"imported stream format is 16-bit PCM",
	)
	check_eq(_stream.mix_rate, EXPECTED_SAMPLE_RATE, "imported mix rate is 48000 Hz")
	check(_stream.stereo, "imported stream is stereo")
	check_close(
		_stream.get_length(),
		EXPECTED_DURATION_SECONDS,
		1e-6,
		"imported stream length is 60 seconds",
	)
	check_eq(_stream.data.size(), EXPECTED_DATA_BYTES, "imported PCM byte size matches 60 s stereo 16-bit")
	check_eq(
		_stream.data.size() % (EXPECTED_CHANNELS * 2),
		0,
		"imported PCM byte size is frame-aligned",
	)

	check(bool(_source.get("ok", false)), "source WAV parsed from the committed file")
	if bool(_source.get("ok", false)):
		check_eq(_source["audio_format"], EXPECTED_FORMAT_TAG_PCM, "source WAV is PCM")
		check_eq(_source["channels"], EXPECTED_CHANNELS, "source WAV is stereo")
		check_eq(_source["sample_rate"], EXPECTED_SAMPLE_RATE, "source WAV is 48 kHz")
		check_eq(_source["bits_per_sample"], EXPECTED_BITS_PER_SAMPLE, "source WAV is 16-bit")
		check_eq(_source["data"].size(), EXPECTED_DATA_BYTES, "source WAV data chunk is 60 s stereo 16-bit")
		var source_pcm_hash := _sha256(_source["data"])
		var imported_pcm_hash := _sha256(_stream.data)
		check_eq(
			imported_pcm_hash,
			source_pcm_hash,
			"imported PCM bytes match the source WAV data chunk",
		)
		_case_measured["source_wav_sha256"] = _sha256(_source["bytes"])
		_case_measured["source_pcm_sha256"] = source_pcm_hash
		_case_measured["imported_pcm_sha256"] = imported_pcm_hash
	_case_measured["format"] = _stream.format
	_case_measured["mix_rate"] = _stream.mix_rate
	_case_measured["stereo"] = _stream.stereo
	_case_measured["length_seconds"] = _stream.get_length()
	_case_measured["data_bytes"] = _stream.data.size()


func _case_decoded_pcm() -> void:
	if _stream == null:
		check(false, "no imported stream to decode")
		return
	var data := _stream.data
	var sample_count := data.size() / 2
	check_eq(
		sample_count,
		EXPECTED_FRAMES * EXPECTED_CHANNELS,
		"decoded sample count matches 60 s stereo",
	)
	var peak := 0.0
	var sum_squares := 0.0
	var nonfinite := 0
	for index in range(sample_count):
		var value := float(data.decode_s16(index * 2)) / 32768.0
		if is_nan(value) or is_inf(value):
			nonfinite += 1
			continue
		var magnitude := absf(value)
		if magnitude > peak:
			peak = magnitude
		sum_squares += value * value
	check_eq(nonfinite, 0, "all decoded PCM samples are finite")
	check(peak > 0.0, "decoded PCM is non-silent")
	check(peak <= 1.0, "decoded PCM stays inside the normalized range")
	var rms := 0.0
	if sample_count > 0:
		rms = sqrt(sum_squares / float(sample_count))
	check(rms > 0.0, "decoded PCM has nonzero RMS")
	_case_measured["decoded_samples"] = sample_count
	_case_measured["decoded_peak"] = peak
	_case_measured["decoded_rms"] = rms
	_case_measured["decoded_peak_dbfs"] = linear_to_db(peak) if peak > 0.0 else -INF
	_case_measured["decoded_rms_dbfs"] = linear_to_db(rms) if rms > 0.0 else -INF
	_case_measured["nonfinite_samples"] = nonfinite


func _case_loop_configuration() -> void:
	if _stream == null:
		check(false, "no imported stream to configure")
		return
	check_eq(
		_stream.loop_mode,
		AudioStreamWAV.LOOP_FORWARD,
		"imported loop mode is forward",
	)
	check_eq(_stream.loop_begin, 0, "imported loop begins at frame zero")
	check_eq(_stream.loop_end, EXPECTED_FRAMES, "imported loop ends at the full frame count")
	check(_stream.loop_begin < _stream.loop_end, "imported loop region is nonempty")

	var configured := _stream.duplicate() as AudioStreamWAV
	check(configured != null, "imported stream can be duplicated for lab configuration")
	if configured == null:
		return
	configured.loop_mode = AudioStreamWAV.LOOP_FORWARD
	configured.loop_begin = 0
	configured.loop_end = EXPECTED_FRAMES
	check_eq(configured.loop_mode, AudioStreamWAV.LOOP_FORWARD, "configured loop mode is forward")
	check_eq(configured.loop_begin, 0, "configured loop begins at frame zero")
	check_eq(configured.loop_end, EXPECTED_FRAMES, "configured loop ends at the full frame count")
	check_eq(configured.data.size(), _stream.data.size(), "loop configuration keeps the PCM payload")
	check_close(
		configured.get_length(),
		EXPECTED_DURATION_SECONDS,
		1e-6,
		"loop configuration keeps the 60-second length",
	)

	var interior_begin := EXPECTED_SAMPLE_RATE
	var interior_end := EXPECTED_FRAMES - EXPECTED_SAMPLE_RATE
	configured.loop_begin = interior_begin
	configured.loop_end = interior_end
	check_eq(configured.loop_begin, interior_begin, "configured interior loop begin is exact")
	check_eq(configured.loop_end, interior_end, "configured interior loop end is exact")
	configured.loop_begin = 0
	configured.loop_end = EXPECTED_FRAMES
	check_eq(configured.loop_begin, 0, "restored loop begins at frame zero")
	check_eq(configured.loop_end, EXPECTED_FRAMES, "restored loop ends at the full frame count")

	_case_measured["imported_loop_mode"] = _stream.loop_mode
	_case_measured["imported_loop_begin"] = _stream.loop_begin
	_case_measured["imported_loop_end"] = _stream.loop_end
	_case_measured["configured_loop_begin"] = configured.loop_begin
	_case_measured["configured_loop_end"] = configured.loop_end
	_case_measured["interior_loop_begin"] = interior_begin
	_case_measured["interior_loop_end"] = interior_end
	configured = null


func _case_dummy_playback() -> void:
	if _stream == null:
		check(false, "no imported stream to play")
		return
	var player := AudioStreamPlayer.new()
	player.stream = _stream
	check(player.stream == _stream, "player accepts the imported stream")

	# Play an equivalent lab-created stream rather than the cached import
	# resource. The dummy driver keeps its playback object until process exit;
	# using a copy keeps that known exit-time leak from pinning the imported
	# res:// resource and tripping the engine's resource audit.
	var playback_stream := AudioStreamWAV.new()
	playback_stream.format = _stream.format
	playback_stream.mix_rate = _stream.mix_rate
	playback_stream.stereo = _stream.stereo
	playback_stream.data = _stream.data
	playback_stream.loop_mode = _stream.loop_mode
	playback_stream.loop_begin = _stream.loop_begin
	playback_stream.loop_end = _stream.loop_end
	check_eq(playback_stream.format, _stream.format, "playback copy keeps the format")
	check_eq(playback_stream.mix_rate, _stream.mix_rate, "playback copy keeps the mix rate")
	check_eq(playback_stream.stereo, _stream.stereo, "playback copy keeps the stereo layout")
	check_eq(playback_stream.data.size(), _stream.data.size(), "playback copy keeps the PCM size")
	check_eq(playback_stream.loop_begin, _stream.loop_begin, "playback copy keeps the loop begin")
	check_eq(playback_stream.loop_end, _stream.loop_end, "playback copy keeps the loop end")

	player.stream = playback_stream
	root.add_child(player)
	check(player.stream == playback_stream, "player holds the playback copy")
	player.play()
	check(player.playing, "dummy audio driver accepts the play request")
	check(player.get_stream_playback() != null, "dummy playback object exists after play")
	player.stop()
	check(not player.playing, "stop clears the dummy playing flag")
	_case_measured["dummy_play_flag"] = true
	_case_measured["playback_copy_loop_begin"] = playback_stream.loop_begin
	_case_measured["playback_copy_loop_end"] = playback_stream.loop_end
	player.stream = null
	player.free()
	playback_stream = null


# --- Deliberate failure proof ----------------------------------------------


func _run_intentional_failure() -> Dictionary:
	# Deliberately false expectation about a real imported stream: a configured
	# AudioStreamWAV mix rate is never zero. This assertion must fail and the
	# process must exit nonzero, proving the harness detects failures rather
	# than inferring a pass from the exit status.
	var mix_rate := 0
	if _stream != null:
		mix_rate = _stream.mix_rate
	check(_stream != null, "intentional-failure fixture loads the imported WAV")
	check_eq(mix_rate, 0, "intentional failure probe: mix rate unexpectedly zero")
	var proof := {
		"schema": "roadstorm.music_godot_import.validation.v1",
		"proof": "intentional_failure",
		"expected_nonzero_exit": true,
		"observed_checks_failed": _failures.size(),
		"pass": _failures.is_empty(),
		"failures": _failures.duplicate(),
	}
	print("INTENTIONAL_FAILURE_PROOF " + JSON.stringify(proof))
	return proof


# --- WAV parsing and check helpers -----------------------------------------


func _read_source_wav() -> Dictionary:
	var result := {"ok": false, "error": ""}
	var file := FileAccess.open(WAV_PATH, FileAccess.READ)
	if file == null:
		result["error"] = "cannot open source WAV"
		return result
	var size := file.get_length()
	var bytes := file.get_buffer(size)
	file.close()
	if bytes.size() != size:
		result["error"] = "short read from source WAV"
		return result
	if bytes.size() < 12:
		result["error"] = "source WAV is too short"
		return result
	if _chunk_id(bytes, 0) != "RIFF" or _chunk_id(bytes, 8) != "WAVE":
		result["error"] = "source WAV lacks RIFF/WAVE markers"
		return result

	var offset := 12
	var found_format := false
	var found_data := false
	while offset + 8 <= bytes.size():
		var chunk_id := _chunk_id(bytes, offset)
		var chunk_size := bytes.decode_u32(offset + 4)
		var data_start := offset + 8
		if data_start + chunk_size > bytes.size():
			result["error"] = "source WAV chunk exceeds the file"
			return result
		if chunk_id == "fmt ":
			if chunk_size < 16:
				result["error"] = "source WAV fmt chunk is too short"
				return result
			result["audio_format"] = bytes.decode_u16(data_start)
			result["channels"] = bytes.decode_u16(data_start + 2)
			result["sample_rate"] = bytes.decode_u32(data_start + 4)
			result["byte_rate"] = bytes.decode_u32(data_start + 8)
			result["block_align"] = bytes.decode_u16(data_start + 12)
			result["bits_per_sample"] = bytes.decode_u16(data_start + 14)
			found_format = true
		elif chunk_id == "data":
			result["data"] = bytes.slice(data_start, data_start + chunk_size)
			result["data_offset"] = data_start
			found_data = true
		offset = data_start + chunk_size + (chunk_size & 1)
	if not found_format:
		result["error"] = "source WAV lacks a fmt chunk"
		return result
	if not found_data:
		result["error"] = "source WAV lacks a data chunk"
		return result
	result["bytes"] = bytes
	result["ok"] = true
	return result


func _chunk_id(bytes: PackedByteArray, offset: int) -> String:
	return bytes.slice(offset, offset + 4).get_string_from_ascii()


func _sha256(data: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(data)
	return context.finish().hex_encode()


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)


func check_eq(actual, expected, message: String) -> void:
	_checks += 1
	if actual != expected:
		_failures.append("%s (actual=%s expected=%s)" % [message, str(actual), str(expected)])


func check_close(actual: float, expected: float, tolerance: float, message: String) -> void:
	_checks += 1
	if is_nan(actual) or is_inf(actual) or absf(actual - expected) > tolerance:
		_failures.append(
			"%s (actual=%s expected=%s tol=%s)" % [message, actual, expected, tolerance]
		)


func _finish(report: Dictionary, forced_exit: int = -1) -> void:
	var passed := _failures.is_empty() and int(report.get("failed_cases", 0)) == 0
	var code := forced_exit
	if code < 0:
		code = 0 if passed else 1
	print("MUSIC_GODOT_RESULT " + JSON.stringify(report))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [_checks, _failures.size()])
	# Release the imported resource before quitting so the engine's exit audit
	# does not report an externally held resource.
	_stream = null
	_source.clear()
	quit(code)
