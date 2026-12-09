class_name Synth
extends RefCounted
## Tiny offline synthesiser: renders short effects to 16-bit AudioStreamWAV
## at startup, so the game ships no sample files for its interface sounds.

const RATE := 22050


## Tone with a pitch sweep. wave: "square", "saw", "sine", "tri", "noise".
static func tone(f0: float, f1: float, length: float, wave: String = "square", volume: float = 0.5, attack: float = 0.004, release: float = 0.06) -> AudioStreamWAV:
	var n := int(length * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	var noise_v := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = int(f0 * 31.0 + f1)
	for i in n:
		var t := float(i) / float(RATE)
		var k := t / length
		var f := lerpf(f0, f1, k)
		phase = fmod(phase + f / float(RATE), 1.0)
		var v := 0.0
		match wave:
			"square":
				v = 1.0 if phase < 0.5 else -1.0
			"saw":
				v = phase * 2.0 - 1.0
			"sine":
				v = sin(phase * TAU)
			"tri":
				v = 1.0 - 4.0 * absf(phase - 0.5)
			"noise":
				if phase < f / float(RATE) * 1.5:
					noise_v = rng.randf_range(-1.0, 1.0)
				v = noise_v
		var env := minf(t / attack, 1.0) * clampf((length - t) / release, 0.0, 1.0)
		var s := int(clampf(v * env * volume, -1.0, 1.0) * 32000.0)
		data.encode_s16(i * 2, s)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w


## Concatenates several streams rendered by `tone`.
static func sequence(parts: Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	for p: AudioStreamWAV in parts:
		data.append_array(p.data)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	return w
