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


static func _wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w


## Seamless filtered-noise loop; the tail is crossfaded into the head.
static func noise_loop(length: float, lowpass: float, highpass: float, seed: int, pulses: int = 0) -> AudioStreamWAV:
	var n := int(length * RATE)
	var fade := int(0.1 * RATE)
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var lp := 0.0
	var hp_prev := 0.0
	var hp := 0.0
	var a_lp := 1.0 - exp(-TAU * lowpass / float(RATE))
	var a_hp := exp(-TAU * highpass / float(RATE))
	for i in n + fade:
		lp += (rng.randf_range(-1.0, 1.0) - lp) * a_lp
		hp = a_hp * (hp + lp - hp_prev)
		hp_prev = lp
		raw[i] = hp
	var peak := 0.0001
	for v in raw:
		peak = maxf(peak, absf(v))
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var v := raw[i]
		if i < fade:
			var t := float(i) / float(fade)
			v = raw[i] * t + raw[n + i] * (1.0 - t)
		# A whole number of beats keeps the blade or rail rhythm seamless.
		if pulses > 0:
			var phase := TAU * float(i) * pulses / n
			v *= 0.22 + 0.78 * pow(0.5 + 0.5 * cos(phase), 4.0)
		out[i] = v / peak * 0.8
	return _wav(out, true)


## Tyre squeal: wavering tones over band-passed noise. Integer frequencies
## complete whole cycles over the one-second loop, so the seam is clean.
static func squeal_loop() -> AudioStreamWAV:
	var n := RATE
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var lp := 0.0
	var bp := 0.0
	for i in n:
		var t := float(i) / float(RATE)
		var wob := sin(TAU * 7.0 * t) * 0.5 + sin(TAU * 3.0 * t) * 0.5
		var v := sin(TAU * 980.0 * t + wob * 2.2) * 0.45 + sin(TAU * 1330.0 * t + wob * 1.6) * 0.25
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.35
		bp += (lp - bp) * 0.2
		v += (lp - bp) * 0.6
		out[i] = v * 0.6
	return _wav(out, true)


## Barrier impact: a noise burst sweeping down plus a low thump.
static func crash(length: float = 0.55) -> AudioStreamWAV:
	var n := int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var lp := 0.0
	for i in n:
		var t := float(i) / float(RATE)
		var cutoff := lerpf(6000.0, 300.0, t / length)
		var a := 1.0 - exp(-TAU * cutoff / float(RATE))
		lp += (rng.randf_range(-1.0, 1.0) - lp) * a
		var thump := sin(TAU * (70.0 - t * 60.0) * t) * exp(-t * 14.0)
		var env := exp(-t * 7.0) * minf(t / 0.003, 1.0)
		out[i] = (lp * 1.6 + thump * 0.9) * env
	return _wav(out, false)
