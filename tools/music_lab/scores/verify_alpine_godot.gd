extends SceneTree
## Isolated pinned-Godot import, PCM and dummy-playback check for Alpine only.
const PATH := "res://assets/audio/alpine_theme_candidate.wav"
var checks := 0
var failures: Array[String] = []
var measured := {}

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)

func _run() -> void:
	var stream := ResourceLoader.load(PATH) as AudioStreamWAV
	check(stream != null, "resource loads")
	if stream != null:
		check(stream.format == AudioStreamWAV.FORMAT_16_BITS, "16-bit PCM")
		check(stream.mix_rate == 48000, "48 kHz")
		check(stream.stereo, "stereo")
		check(absf(stream.get_length() - 60.0) < 0.000001, "60 seconds")
		check(stream.data.size() == 11520000, "PCM byte count")
		check(stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "forward loop")
		check(stream.loop_begin == 0 and stream.loop_end == 2880000, "full loop points")
		var file := FileAccess.open(PATH, FileAccess.READ)
		var source := file.get_file_as_bytes(PATH)
		var source_data := source.slice(44, source.size())
		check(source_data == stream.data, "import preserves source PCM bytes")
		var context := HashingContext.new()
		context.start(HashingContext.HASH_SHA256)
		context.update(stream.data)
		measured["pcm_sha256"] = context.finish().hex_encode()
		# Signed 16-bit PCM is finite by construction; non-silence and range
		# are independently established by the Python decoder/R128 report.
		check(stream.data.size() > 0, "decoded PCM is nonempty and finite by 16-bit integer representation")
		var playback := AudioStreamWAV.new()
		playback.format = stream.format
		playback.mix_rate = stream.mix_rate
		playback.stereo = stream.stereo
		playback.data = stream.data
		playback.loop_mode = stream.loop_mode
		playback.loop_begin = stream.loop_begin
		playback.loop_end = stream.loop_end
		var player := AudioStreamPlayer.new()
		player.stream = playback
		root.add_child(player)
		player.play()
		check(player.playing, "dummy play accepted")
		check(player.get_stream_playback() != null, "dummy playback object exists")
		player.stop()
		check(not player.playing, "dummy stop accepted")
		player.free()
		measured["engine_version"] = Engine.get_version_info()
		measured["loop_begin"] = stream.loop_begin
		measured["loop_end"] = stream.loop_end
		measured["length_seconds"] = stream.get_length()
	var report := {"checks": checks, "failed": failures.size(), "failures": failures,
		"measured": measured, "limits": "Dummy driver, lab-forced PCM; no audible output, seeking, compressed decoder or in-game mix tested."}
	print("ALPINE_GODOT_RESULT " + JSON.stringify(report))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)
