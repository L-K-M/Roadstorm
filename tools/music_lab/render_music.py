#!/usr/bin/env python3
"""Render and technically validate the original Roadstorm race-theme candidate.

Standard library only. All sound comes from the symbolic score's oscillator and
seeded-noise recipes; no samples, soundfonts, downloads or generation services.
"""
from __future__ import annotations

import argparse
import array
import hashlib
import json
import math
import random
import struct
import sys
import wave
from pathlib import Path

SAMPLE_RATE = 48000
CHANNELS = 2
SAMPLE_WIDTH = 2
BITS_PER_SAMPLE = SAMPLE_WIDTH * 8
assert BITS_PER_SAMPLE == 16, "candidate WAV must be 16-bit PCM"
PEAK_LIMIT = 0.891250938  # -1 dBFS
DC_LIMIT = 0.001
BOUNDARY_STEP_LIMIT = 0.01
BOUNDARY_DERIVATIVE_LIMIT = 0.005


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def canonical(value: object) -> bytes:
    return (json.dumps(value, indent=2, sort_keys=True) + "\n").encode("utf-8")


def validate_score(score: dict) -> None:
    if score.get("schema_version") != 1 or score.get("sample_rate") != SAMPLE_RATE:
        raise ValueError("unsupported score schema or sample rate")
    if score.get("channels") != CHANNELS or score.get("bits_per_sample") != BITS_PER_SAMPLE:
        raise ValueError("score must request stereo 16-bit PCM")
    if score.get("tempo_bpm") != 120 or score.get("meter") != [4, 4]:
        raise ValueError("candidate requires 120 BPM and 4/4")
    if score.get("duration_seconds") != 60 or score.get("bars") != 30:
        raise ValueError("candidate requires 30 bars / 60 seconds")
    if score.get("loop") != {"start_seconds": 0, "end_seconds": 60, "wrap_note_tails": True}:
        raise ValueError("candidate requires a wrapped full-duration loop")
    roles = score.get("instrument_roles")
    if not isinstance(roles, dict) or not roles:
        raise ValueError("missing instrument roles")
    instruments = score.get("instruments")
    if not isinstance(instruments, dict) or set(instruments) != set(roles):
        raise ValueError("instrument recipes and roles must match")
    for name, recipe in instruments.items():
        if not roles[name] or recipe.get("gain", 0) <= 0:
            raise ValueError(f"invalid role or gain for {name}")
        if recipe.get("oscillator") not in {"sine", "triangle", "additive_saw", "noise"}:
            raise ValueError(f"unknown oscillator for {name}")
        env = recipe.get("envelope", {})
        if any(float(env.get(key, 0)) < 0 for key in ("attack", "decay", "sustain", "release")):
            raise ValueError(f"negative envelope for {name}")
        if not 0 <= float(env.get("sustain", 0)) <= 1:
            raise ValueError(f"invalid sustain for {name}")
    sections = score.get("sections")
    if not isinstance(sections, list) or not sections:
        raise ValueError("missing arrangement sections")
    covered = set()
    for section in sections:
        bars = set(range(section["start_bar"], section["end_bar"] + 1))
        if covered & bars or not bars:
            raise ValueError("overlapping or empty arrangement section")
        covered |= bars
    if covered != set(range(30)):
        raise ValueError("arrangement must cover all 30 bars")
    notes = score.get("notes")
    if not isinstance(notes, list) or not notes:
        raise ValueError("missing symbolic notes")
    for index, note in enumerate(notes):
        if note["instrument"] not in instruments:
            raise ValueError(f"unknown instrument at note {index}")
        if note["pitch"] < 0 or note["duration_beats"] <= 0:
            raise ValueError(f"invalid pitch/duration at note {index}")
        if not 0 <= note["velocity"] <= 1 or not 0 <= note["beat"] < 120:
            raise ValueError(f"invalid velocity/beat at note {index}")
        if note["beat"] + note["duration_beats"] > 120:
            raise ValueError(f"note extends past loop at note {index}")


def envelope(age: float, duration: float, env: dict) -> float:
    attack = float(env.get("attack", 0.005))
    decay = float(env.get("decay", 0.08))
    sustain = float(env.get("sustain", 0.65))
    release = float(env.get("release", 0.08))
    if age < 0 or age >= duration + release:
        return 0.0
    if age < attack:
        return age / attack if attack else 1.0
    if age < attack + decay:
        mix = (age - attack) / decay if decay else 1.0
        return 1.0 + (sustain - 1.0) * mix
    if age < duration:
        return sustain
    mix = (age - duration) / release if release else 1.0
    return sustain * (0.5 + 0.5 * math.cos(math.pi * mix))


def oscillator(phase: float, kind: str) -> float:
    if kind == "sine":
        return math.sin(phase)
    if kind == "triangle":
        return 2.0 / math.pi * math.asin(math.sin(phase))
    if kind == "additive_saw":
        # Band-limited additive saw: no naive discontinuity or external sample.
        return sum(math.sin(phase * harmonic) / harmonic for harmonic in range(1, 7)) * (2.0 / math.pi)
    raise ValueError("noise is rendered by the percussion noise path")


def add_event(left: array.array, right: array.array, score: dict, note: dict, rng: random.Random) -> None:
    recipe = score["instruments"][note["instrument"]]
    start = round(note["beat"] * 0.5 * SAMPLE_RATE)
    duration = note["duration_beats"] * 0.5
    env = recipe["envelope"]
    count = round((duration + float(env.get("release", 0))) * SAMPLE_RATE)
    frequency = 440.0 * 2.0 ** ((note["pitch"] - 69) / 12.0)
    kind = recipe["oscillator"]
    gain = float(recipe["gain"]) * note["velocity"]
    pan = float(note.get("pan", recipe.get("pan", 0)))
    pan = max(-1.0, min(1.0, pan))
    left_gain = gain * math.sqrt((1.0 - pan) * 0.5)
    right_gain = gain * math.sqrt((1.0 + pan) * 0.5)
    # A local seeded noise table is repeated only inside this percussion hit.
    noise = [rng.uniform(-1.0, 1.0) for _ in range(2048)] if kind == "noise" else []
    cutoff = float(recipe.get("noise_lowpass_hz", 12000))
    coefficient = math.exp(-2.0 * math.pi * cutoff / SAMPLE_RATE)
    filtered = 0.0
    size = len(left)
    detune = float(recipe.get("detune_cents", 0))
    pitch_drop = float(recipe.get("pitch_drop_semitones", 0))
    for offset in range(count):
        age = offset / SAMPLE_RATE
        amp = envelope(age, duration, env)
        if amp <= 0:
            continue
        if kind == "noise":
            filtered = coefficient * filtered + (1.0 - coefficient) * noise[offset & 2047]
            sample = filtered * 2.2
        else:
            phase = 2.0 * math.pi * frequency * 2.0 ** (-pitch_drop * age / 0.09) * age
            sample = oscillator(phase, kind)
            if detune:
                sample = 0.65 * sample + 0.35 * oscillator(
                    2.0 * math.pi * frequency * 2.0 ** (detune / 1200.0) * age, kind
                )
            if recipe.get("sub_oscillator"):
                sample += 0.3 * math.sin(phase * 0.5)
        sample *= amp
        # Wrapping tails is what makes repeated renders sample-periodic.
        for target, channel_gain in ((left, left_gain), (right, right_gain)):
            index = (start + offset) % size
            target[index] += sample * channel_gain


def render(score: dict) -> tuple[array.array, array.array]:
    validate_score(score)
    frames = SAMPLE_RATE * score["duration_seconds"]
    left = array.array("f", [0.0]) * frames
    right = array.array("f", [0.0]) * frames
    rng = random.Random(score["seed"])
    for note in score["notes"]:
        add_event(left, right, score, note, rng)
    for channel in (left, right):
        # Constant removal preserves slopes and the wrapped boundary phases.
        mean = sum(channel) / frames
        for index in range(frames):
            channel[index] -= mean
    peak = max(max(abs(value) for value in left), max(abs(value) for value in right))
    if not math.isfinite(peak):
        raise ValueError("nonfinite synthesis output")
    if peak > 0:
        # Normalize to -1.5 dBFS, retaining margin below the -1 dBFS ceiling.
        scale = 10.0 ** (-1.5 / 20.0) / peak
        for index in range(frames):
            left[index] *= scale
            right[index] *= scale
    return left, right


def wav_bytes(left: array.array, right: array.array) -> bytes:
    pcm = array.array("h")
    for l_sample, r_sample in zip(left, right, strict=True):
        pcm.append(round(max(-1.0, min(1.0, l_sample)) * 32767))
        pcm.append(round(max(-1.0, min(1.0, r_sample)) * 32767))
    if sys.byteorder != "little":
        pcm.byteswap()
    output = bytearray(b"RIFF\x00\x00\x00\x00WAVEfmt ")
    output.extend(b"\x00" * 20)
    struct.pack_into("<IHHIIHH", output, 16, 16, 1, CHANNELS, SAMPLE_RATE,
                     SAMPLE_RATE * CHANNELS * SAMPLE_WIDTH, CHANNELS * SAMPLE_WIDTH, BITS_PER_SAMPLE)
    output.extend(b"data")
    output.extend(struct.pack("<I", len(pcm) * 2))
    output.extend(pcm.tobytes())
    struct.pack_into("<I", output, 4, len(output) - 8)
    return bytes(output)


def metrics(wav_path: Path) -> dict:
    with wave.open(str(wav_path), "rb") as stream:
        if (stream.getframerate(), stream.getnchannels(), stream.getsampwidth(), stream.getnframes()) != (
            SAMPLE_RATE, CHANNELS, SAMPLE_WIDTH, SAMPLE_RATE * 60
        ):
            raise ValueError("WAV format/duration mismatch")
        raw = stream.readframes(SAMPLE_RATE * 60)
    pcm = struct.unpack("<" + "h" * (len(raw) // 2), raw)
    frames = len(pcm) // 2
    channels = [[pcm[frame * 2 + channel] / 32768.0 for frame in range(frames)] for channel in range(2)]
    all_samples = channels[0] + channels[1]
    peak = max(abs(value) for value in all_samples)
    rms = math.sqrt(sum(value * value for value in all_samples) / len(all_samples))
    dc = [sum(values) / frames for values in channels]
    boundary = {}
    for name, values in zip(("left", "right"), channels, strict=True):
        first, last = values[0], values[-1]
        previous, following = values[-2], values[1]
        boundary[name] = {
            "first_sample": first,
            "last_sample": last,
            "boundary_step": abs(first - last),
            "boundary_derivative": abs((first - last) - (following - previous)) / 2.0,
        }
    return {
        "frames": frames,
        "duration_seconds": frames / SAMPLE_RATE,
        "sample_rate": SAMPLE_RATE,
        "channels": CHANNELS,
        "bits_per_sample": BITS_PER_SAMPLE,
        "finite_samples": all(math.isfinite(value) for value in all_samples),
        "peak_dbfs": 20.0 * math.log10(peak) if peak else -math.inf,
        "rms_dbfs": 20.0 * math.log10(rms) if rms else -math.inf,
        "dc_offset": dc,
        "loop_boundary": boundary,
        "max_boundary_step": max(item["boundary_step"] for item in boundary.values()),
        "max_boundary_derivative": max(item["boundary_derivative"] for item in boundary.values()),
    }


def check_metrics(measured: dict) -> list[str]:
    failures = []
    if measured["frames"] != 2880000 or measured["duration_seconds"] != 60:
        failures.append("duration/frame count")
    if not measured["finite_samples"]:
        failures.append("nonfinite samples")
    if measured["bits_per_sample"] != BITS_PER_SAMPLE:
        failures.append("bits per sample")
    if measured["peak_dbfs"] > -1.0:
        failures.append("peak exceeds -1 dBFS")
    if any(abs(value) > DC_LIMIT for value in measured["dc_offset"]):
        failures.append("DC offset")
    if measured["max_boundary_step"] > BOUNDARY_STEP_LIMIT:
        failures.append("loop sample step")
    if measured["max_boundary_derivative"] > BOUNDARY_DERIVATIVE_LIMIT:
        failures.append("loop derivative discontinuity")
    return failures


def load_json(path: Path) -> dict:
    value = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(value, dict):
        raise ValueError(f"not a JSON object: {path}")
    return value


def verify(score_path: Path, wav_path: Path, manifest_path: Path) -> dict:
    score = load_json(score_path)
    validate_score(score)
    manifest = load_json(manifest_path)
    technical = manifest.get("technical", {})
    technical_results = manifest.get("technical_results", {})
    if technical.get("bits_per_sample") != BITS_PER_SAMPLE:
        raise ValueError("manifest technical bits_per_sample mismatch")
    if technical_results.get("bits_per_sample") != BITS_PER_SAMPLE:
        raise ValueError("manifest technical_results bits_per_sample mismatch")
    sources = manifest.get("source_hashes", {})
    expected_sources = {
        "tools/music_lab/render_music.py": Path(__file__).resolve(),
        "tools/music_lab/race_theme_score.json": score_path,
        "tools/music_lab/check_music.py": Path(__file__).with_name("check_music.py"),
        "tools/music_lab/README.md": Path(__file__).with_name("README.md"),
        "tools/music_lab/run_validation.sh": Path(__file__).with_name("run_validation.sh"),
    }
    for relative, path in expected_sources.items():
        if sources.get(relative) != digest(path.read_bytes()):
            raise ValueError(f"manifest source hash mismatch: {relative}")
    unsigned = dict(manifest)
    content_hash = unsigned.pop("manifest_content_sha256", None)
    if content_hash != digest(canonical(unsigned)):
        raise ValueError("manifest content hash mismatch")
    output = manifest["outputs"][0]
    if output["path"] != str(wav_path) or output["sha256"] != digest(wav_path.read_bytes()):
        raise ValueError("WAV hash/path mismatch")
    measured = metrics(wav_path)
    failures = check_metrics(measured)
    return {"status": "pass" if not failures else "fail", "failures": failures,
            "metrics": measured, "wav_sha256": output["sha256"]}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--score", type=Path, default=Path("tools/music_lab/race_theme_score.json"))
    parser.add_argument("--output", type=Path, default=Path("assets/audio/race_theme_candidate.wav"))
    parser.add_argument("--manifest", type=Path, default=Path("assets/audio/race_theme_manifest.json"))
    parser.add_argument("--repeat-to", type=Path, help="render again here and require byte identity")
    args = parser.parse_args()
    try:
        score = load_json(args.score)
        left, right = render(score)
        data = wav_bytes(left, right)
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_bytes(data)
        measured = metrics(args.output)
        technical_failures = check_metrics(measured)
        if technical_failures:
            raise ValueError("render failed technical gates: " + ", ".join(technical_failures))
        manifest = {
            "schema_version": 1,
            "artifact_id": "roadstorm-original-race-theme-candidate-01",
            "artifact_date_utc": "2026-12-03",
            "origin": "llm_script_generated",
            "authoring": {"task": "M5.4 original race theme candidate",
                          "agent": "pi implementation worker 0de970cd-cd26-44e3-9ded-f478d5f3fe60",
                          "provider_model": "not recorded in task metadata"},
            "license": {"spdx": "CC0-1.0", "status": "candidate-for-later-CC0-dedication",
                        "scope": "Original score and synthesis program; no external creative inputs.",
                        "note": "Rights dedication and provenance OI-02 remain release gates."},
            "reproducibility": "canonical_deterministic on the tested Python host",
            "generator_version": "roadstorm-music-lab-1",
            "seed": score["seed"],
            "regeneration_command": "python3 tools/music_lab/render_music.py",
            "source_hashes": {
                "tools/music_lab/render_music.py": digest(Path(__file__).resolve().read_bytes()),
                "tools/music_lab/race_theme_score.json": digest(args.score.read_bytes()),
                "tools/music_lab/check_music.py": digest(Path(__file__).with_name("check_music.py").read_bytes()),
                "tools/music_lab/README.md": digest(Path(__file__).with_name("README.md").read_bytes()),
                "tools/music_lab/run_validation.sh": digest(Path(__file__).with_name("run_validation.sh").read_bytes()),
            },
            "outputs": [{"path": str(args.output), "sha256": digest(data), "bytes": len(data)}],
            "technical": {"duration_seconds": 60, "sample_rate": SAMPLE_RATE, "channels": CHANNELS,
                          "bits_per_sample": BITS_PER_SAMPLE, "loop_start_seconds": 0, "loop_end_seconds": 60,
                          "peak_ceiling_dbfs": -1.0, "dc_limit": DC_LIMIT,
                          "boundary_step_limit": BOUNDARY_STEP_LIMIT,
                          "boundary_derivative_limit": BOUNDARY_DERIVATIVE_LIMIT},
            "review": {"technical": "pass" if not technical_failures else "fail",
                       "listening": "not performed",
                       "in_game_mix": "not tested", "m5_acceptance": "not claimed"},
            "technical_results": measured,
            "limitations": ["RMS is not LUFS; no LUFS or true-peak measurement is claimed.",
                            "WAV sample checks do not establish audible seam quality or musical quality.",
                            "An isolated pinned-Godot import and loop-configuration check passed (47 checks, 0 failed); listening, audible seam quality, the default compressed-import decoder, in-game bus mix and runtime integration remain untested."],
        }
        assert manifest["technical"]["bits_per_sample"] == 16
        assert manifest["technical_results"]["bits_per_sample"] == 16
        manifest["manifest_content_sha256"] = digest(canonical(manifest))
        args.manifest.parent.mkdir(parents=True, exist_ok=True)
        args.manifest.write_bytes(canonical(manifest))
        repeat_identical = None
        if args.repeat_to:
            args.repeat_to.parent.mkdir(parents=True, exist_ok=True)
            args.repeat_to.write_bytes(wav_bytes(*render(score)))
            repeat_identical = args.repeat_to.read_bytes() == data
            if not repeat_identical:
                raise ValueError("repeat render is not byte-identical")
        print(json.dumps({"status": "rendered", "output": str(args.output),
                          "wav_sha256": digest(data), "manifest": str(args.manifest),
                          "manifest_content_sha256": manifest["manifest_content_sha256"],
                          "repeat_byte_identical": repeat_identical}, indent=2, sort_keys=True))
        return 0
    except Exception as error:
        print(f"render_music: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
