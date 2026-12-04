extends RefCounted

const Director := preload("res://src/audio/audio_director.gd")


static func from_wav(path: String) -> AudioStreamWAV:
	var imported := load(path) as AudioStreamWAV
	if imported == null or imported.data.is_empty():
		return null
	# A fresh stream lets a retained Dummy playback object release the import.
	var stream := AudioStreamWAV.new()
	stream.format = imported.format
	stream.mix_rate = imported.mix_rate
	stream.stereo = imported.stereo
	stream.data = imported.data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	# QOA data is compressed. The decoded duration gives the loop frame count.
	stream.loop_end = roundi(stream.get_length() * float(stream.mix_rate))
	return stream if stream.loop_end > 0 else null


static func volume_db(volume: float) -> float:
	if not is_finite(volume) or volume <= Director.SILENCE_LINEAR:
		return Director.MIN_VOLUME_DB
	return clampf(linear_to_db(volume), Director.MIN_VOLUME_DB, 0.0)
