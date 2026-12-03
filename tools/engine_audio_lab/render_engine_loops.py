#!/usr/bin/env python3
"""Render four original engine-family loop candidates from explicit recipes.

Standard library only. The recipes mirror the committed
``src/audio/vehicle_feedback_synth.gd`` fundamental, level and noise maps and
add a loop-oriented extension: every oscillator and modulation frequency is
quantized to an integer number of cycles in the loop, and noise is shaped with
circular filters so the buffer is periodic by construction.

This is a candidate-generation lab. It is not an in-engine mix, listening
review or M5 acceptance record.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import random
import struct
import sys
from pathlib import Path

SCHEMA_VERSION = 1
GENERATOR_VERSION = "roadstorm-engine-audio-lab-1"
VARIANT_IDS = ("idle", "load", "coast")
SOURCE_FILES = (
    "tools/engine_audio_lab/engine_family_recipes.json",
    "tools/engine_audio_lab/render_engine_loops.py",
    "tools/engine_audio_lab/check_engine_loops.py",
    "tools/engine_audio_lab/README.md",
    "tools/engine_audio_lab/run_validation.sh",
)


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def canonical(value: object) -> bytes:
    return (json.dumps(value, indent=2, sort_keys=True) + "\n").encode("utf-8")


def load_json(path: Path) -> dict:
    value = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(value, dict):
        raise ValueError(f"not a JSON object: {path}")
    return value


def _finite(value: object, name: str) -> float:
    try:
        number = float(value)
    except (TypeError, ValueError) as error:
        raise ValueError(f"{name} is not numeric") from error
    if not math.isfinite(number):
        raise ValueError(f"{name} is not finite")
    return number


def _positive(value: object, name: str) -> float:
    number = _finite(value, name)
    if number <= 0.0:
        raise ValueError(f"{name} must be positive")
    return number


def _in_range(value: object, name: str, low: float, high: float) -> float:
    number = _finite(value, name)
    if number < low or number > high:
        raise ValueError(f"{name} outside [{low}, {high}]")
    return number


def validate_recipes(recipes: dict) -> None:
    if recipes.get("schema_version") != SCHEMA_VERSION:
        raise ValueError("unsupported recipe schema")
    sample_rate = int(recipes.get("sample_rate", 0))
    if sample_rate != 48000:
        raise ValueError("recipes must request 48000 Hz")
    if int(recipes.get("channels", 0)) != 1:
        raise ValueError("recipes must request mono")
    if int(recipes.get("bits_per_sample", 0)) != 16:
        raise ValueError("recipes must request 16-bit PCM")
    duration = _positive(recipes.get("loop_duration_seconds"), "loop_duration_seconds")
    if abs(duration - 2.0) > 1e-9:
        raise ValueError("candidate set requires 2.0 second loops")
    target_peak = _finite(recipes.get("target_peak_dbfs"), "target_peak_dbfs")
    if target_peak > -1.0 or target_peak < -6.0:
        raise ValueError("target peak must sit between -6 and -1 dBFS")
    _in_range(recipes.get("dc_limit"), "dc_limit", 0.0, 0.01)
    families = recipes.get("families")
    if not isinstance(families, list) or len(families) != 4:
        raise ValueError("exactly four engine families are required")
    seen_families: set[str] = set()
    seen_labels: set[str] = set()
    for family in families:
        family_id = family.get("id")
        if not isinstance(family_id, str) or not family_id:
            raise ValueError("family id must be a non-empty string")
        if family_id in seen_families:
            raise ValueError(f"duplicate family id: {family_id}")
        seen_families.add(family_id)
        label = family.get("label")
        if not isinstance(label, str) or not label or label in seen_labels:
            raise ValueError(f"family label must be unique and non-empty: {family_id}")
        seen_labels.add(label)
        synth = family.get("synth")
        extension = family.get("extension")
        if not isinstance(synth, dict) or not isinstance(extension, dict):
            raise ValueError(f"family {family_id} is missing synth/extension recipes")
        idle_hz = _positive(synth.get("idle_hz"), f"{family_id}.idle_hz")
        top_hz = _positive(synth.get("top_hz"), f"{family_id}.top_hz")
        if top_hz <= idle_hz:
            raise ValueError(f"{family_id}.top_hz must exceed idle_hz")
        _in_range(synth.get("throttle_pitch_lift"), f"{family_id}.throttle_pitch_lift", 0.0, 2.0)
        count = synth.get("harmonic_count")
        if not isinstance(count, int) or isinstance(count, bool) or not 1 <= count <= 16:
            raise ValueError(f"{family_id}.harmonic_count must be an int in [1,16]")
        for key in (
            "harmonic_base",
            "harmonic_rolloff",
            "odd_bias",
            "even_bias",
            "sub_octave_gain",
            "detune_gain",
            "noise_floor",
            "throttle_noise_gain",
            "speed_noise_gain",
            "idle_level",
            "output_gain",
        ):
            _in_range(synth.get(key), f"{family_id}.{key}", 0.0, 1.0e6)
        _finite(synth.get("detune_cents"), f"{family_id}.detune_cents")
        _in_range(
            synth.get("amplitude_modulation_depth"),
            f"{family_id}.amplitude_modulation_depth",
            0.0,
            1.0,
        )
        _positive(
            synth.get("amplitude_modulation_rate_ratio"),
            f"{family_id}.amplitude_modulation_rate_ratio",
        )
        if synth.get("amplitude_modulation_shape") not in {"sine", "pulse"}:
            raise ValueError(f"{family_id} has an unknown amplitude modulation shape")
        if extension.get("waveshape") not in {"none", "tanh"}:
            raise ValueError(f"{family_id} has an unknown waveshape")
        _positive(extension.get("drive"), f"{family_id}.drive")
        _positive(extension.get("noise_lowpass_hz"), f"{family_id}.noise_lowpass_hz")
        _positive(extension.get("noise_highpass_hz"), f"{family_id}.noise_highpass_hz")
        _positive(extension.get("output_lowpass_hz"), f"{family_id}.output_lowpass_hz")
        _in_range(
            extension.get("noise_modulation_depth"),
            f"{family_id}.noise_modulation_depth",
            0.0,
            1.0,
        )
        _in_range(
            extension.get("vibrato_depth_radians"),
            f"{family_id}.vibrato_depth_radians",
            0.0,
            0.5,
        )
        _positive(extension.get("vibrato_rate_ratio"), f"{family_id}.vibrato_rate_ratio")
        variants = family.get("variants")
        if not isinstance(variants, list) or len(variants) != 3:
            raise ValueError(f"family {family_id} must define idle/load/coast")
        ids = [variant.get("id") for variant in variants]
        if tuple(ids) != VARIANT_IDS:
            raise ValueError(f"family {family_id} variants must be idle, load, coast")
        for variant in variants:
            _in_range(
                variant.get("speed_normalized"),
                f"{family_id}.{variant['id']}.speed_normalized",
                0.0,
                1.0,
            )
            _in_range(
                variant.get("throttle"),
                f"{family_id}.{variant['id']}.throttle",
                0.0,
                1.0,
            )
            for key in ("level_scale", "noise_scale", "detune_scale"):
                _positive(variant.get(key), f"{family_id}.{variant['id']}.{key}")


def quantize_frequency(frequency_hz: float, frames: int, sample_rate: int) -> float:
    """Snap a frequency to an integer number of cycles in the loop."""
    if not math.isfinite(frequency_hz) or frequency_hz <= 0.0:
        raise ValueError("frequency must be finite and positive")
    cycles = max(1, int(round(frequency_hz * frames / sample_rate)))
    return cycles * sample_rate / frames


def lowpass_alpha(cutoff_hz: float, sample_rate: int) -> float:
    return 1.0 - math.exp(-2.0 * math.pi * cutoff_hz / sample_rate)


def circular_lowpass(values: list[float], alpha: float, passes: int = 6) -> list[float]:
    """One-pole lowpass run around the loop so the result stays periodic."""
    if not 0.0 < alpha < 1.0:
        raise ValueError("lowpass alpha must sit in (0,1)")
    state = 0.0
    output: list[float] = [0.0] * len(values)
    for _ in range(passes):
        for index, value in enumerate(values):
            state += alpha * (value - state)
            output[index] = state
    return output


def periodic_noise(
    seed: int,
    frames: int,
    sample_rate: int,
    lowpass_hz: float,
    highpass_hz: float,
) -> list[float]:
    """Band-shaped noise that is exactly periodic over the loop."""
    if highpass_hz >= lowpass_hz:
        raise ValueError("noise highpass must sit below the lowpass")
    rng = random.Random(seed)
    white = [rng.uniform(-1.0, 1.0) for _ in range(frames)]
    upper = circular_lowpass(white, lowpass_alpha(lowpass_hz, sample_rate))
    lower = circular_lowpass(white, lowpass_alpha(highpass_hz, sample_rate))
    band = [up - down for up, down in zip(upper, lower, strict=True)]
    mean = sum(band) / float(frames)
    band = [value - mean for value in band]
    square_sum = sum(value * value for value in band)
    rms = math.sqrt(square_sum / float(frames))
    if not math.isfinite(rms) or rms <= 0.0:
        raise ValueError("periodic noise collapsed to silence")
    return [value / rms for value in band]


def synth_fundamental(synth: dict, speed_normalized: float, throttle: float) -> float:
    idle_hz = float(synth["idle_hz"])
    top_hz = float(synth["top_hz"])
    lift = float(synth["throttle_pitch_lift"])
    return idle_hz * (top_hz / idle_hz) ** speed_normalized * (1.0 + lift * throttle)


def synth_level(synth: dict, speed_normalized: float, throttle: float) -> float:
    idle_level = float(synth["idle_level"])
    drive = min(1.0, max(0.0, 0.35 * speed_normalized + 0.65 * throttle))
    return idle_level + (1.0 - idle_level) * drive


def synth_noise(synth: dict, speed_normalized: float, throttle: float) -> float:
    return (
        float(synth["noise_floor"])
        + float(synth["throttle_noise_gain"]) * throttle
        + float(synth["speed_noise_gain"]) * speed_normalized
    )


def render_variant(
    family: dict,
    variant: dict,
    sample_rate: int,
    frames: int,
    seed: int,
) -> tuple[list[float], float]:
    synth = family["synth"]
    extension = family["extension"]
    speed = float(variant["speed_normalized"])
    throttle = float(variant["throttle"])
    level = synth_level(synth, speed, throttle) * float(variant["level_scale"])
    noise_amount = synth_noise(synth, speed, throttle) * float(variant["noise_scale"])
    detune_scale = float(variant["detune_scale"])

    fundamental = quantize_frequency(
        synth_fundamental(synth, speed, throttle), frames, sample_rate
    )
    count = int(synth["harmonic_count"])
    base = float(synth["harmonic_base"])
    rolloff = float(synth["harmonic_rolloff"])
    odd_bias = float(synth["odd_bias"])
    even_bias = float(synth["even_bias"])
    partials = [
        base / (n ** rolloff) * (odd_bias if n % 2 else even_bias)
        for n in range(1, count + 1)
    ]
    sub_gain = float(synth["sub_octave_gain"])
    detune_gain = float(synth["detune_gain"]) * detune_scale
    partial_sum = sum(partials) + sub_gain + detune_gain
    amplitude_scale = level * float(synth["output_gain"]) / max(partial_sum, 1.0e-9)

    sub_frequency = quantize_frequency(fundamental * 0.5, frames, sample_rate)
    detune_frequency = quantize_frequency(
        fundamental * (2.0 ** (float(synth["detune_cents"]) / 1200.0)), frames, sample_rate
    )
    am_rate = quantize_frequency(
        max(1.0, fundamental * float(synth["amplitude_modulation_rate_ratio"])),
        frames,
        sample_rate,
    )
    vibrato_rate = quantize_frequency(
        max(0.5, fundamental * float(extension["vibrato_rate_ratio"])),
        frames,
        sample_rate,
    )
    am_depth = float(synth["amplitude_modulation_depth"])
    am_shape = str(synth["amplitude_modulation_shape"])
    vibrato_depth = float(extension["vibrato_depth_radians"])
    noise_mod_depth = float(extension["noise_modulation_depth"])
    waveshape = str(extension["waveshape"])
    drive = float(extension["drive"])

    noise = periodic_noise(
        seed,
        frames,
        sample_rate,
        float(extension["noise_lowpass_hz"]),
        float(extension["noise_highpass_hz"]),
    )

    phase = 0.0
    sub_phase = 0.0
    detune_phase = 0.0
    am_phase = 0.0
    vibrato_phase = 0.0
    omega = math.tau * fundamental / sample_rate
    sub_omega = math.tau * sub_frequency / sample_rate
    detune_omega = math.tau * detune_frequency / sample_rate
    am_omega = math.tau * am_rate / sample_rate
    vibrato_omega = math.tau * vibrato_rate / sample_rate
    tanh_drive = math.tanh(drive) if waveshape == "tanh" else 1.0

    output: list[float] = [0.0] * frames
    for index in range(frames):
        vibrato = vibrato_depth * math.sin(vibrato_phase)
        modulated_phase = phase + vibrato
        oscillator = 0.0
        for harmonic, partial in enumerate(partials, start=1):
            oscillator += partial * math.sin(harmonic * modulated_phase)
        oscillator += sub_gain * math.sin(sub_phase + vibrato * 0.5)
        oscillator += detune_gain * math.sin(detune_phase + vibrato)
        oscillator *= amplitude_scale
        if waveshape == "tanh":
            oscillator = math.tanh(drive * oscillator) / tanh_drive

        if am_shape == "pulse":
            pulse = 0.5 + 0.5 * math.sin(am_phase)
            modulation = 1.0 + am_depth * (2.0 * pulse * pulse - 1.0)
        else:
            modulation = 1.0 + am_depth * math.sin(am_phase)
        noise_modulation = 1.0 - noise_mod_depth + noise_mod_depth * (
            0.5 + 0.5 * math.sin(am_phase)
        )
        output[index] = oscillator * modulation + noise[index] * noise_amount * noise_modulation

        phase += omega
        if phase >= math.tau:
            phase -= math.tau
        sub_phase += sub_omega
        if sub_phase >= math.tau:
            sub_phase -= math.tau
        detune_phase += detune_omega
        if detune_phase >= math.tau:
            detune_phase -= math.tau
        am_phase += am_omega
        if am_phase >= math.tau:
            am_phase -= math.tau
        vibrato_phase += vibrato_omega
        if vibrato_phase >= math.tau:
            vibrato_phase -= math.tau

    output = circular_lowpass(
        output, lowpass_alpha(float(extension["output_lowpass_hz"]), sample_rate), passes=3
    )
    mean = sum(output) / float(frames)
    output = [value - mean for value in output]
    peak = max(abs(value) for value in output)
    if not math.isfinite(peak) or peak <= 0.0:
        raise ValueError("render collapsed to silence")
    return output, peak


def wav_bytes(samples: list[float], sample_rate: int) -> bytes:
    pcm = bytearray(len(samples) * 2)
    for index, value in enumerate(samples):
        encoded = int(round(max(-1.0, min(1.0, value)) * 32767.0))
        encoded = max(-32767, min(32767, encoded))
        if encoded < 0:
            encoded += 65536
        pcm[index * 2] = encoded & 0xFF
        pcm[index * 2 + 1] = (encoded >> 8) & 0xFF
    header = bytearray(b"RIFF\x00\x00\x00\x00WAVEfmt ")
    header.extend(struct.pack("<IHHIIHH", 16, 1, 1, sample_rate, sample_rate * 2, 2, 16))
    header.extend(b"data")
    header.extend(struct.pack("<I", len(pcm)))
    header.extend(pcm)
    struct.pack_into("<I", header, 4, len(header) - 8)
    return bytes(header)


def source_hashes() -> dict:
    hashes = {}
    for relative in SOURCE_FILES:
        path = Path(relative)
        if not path.is_file():
            raise ValueError(f"missing source file: {relative}")
        hashes[relative] = digest(path.read_bytes())
    return hashes


def render_all(
    recipes: dict, output_dir: Path, repeat_dir: Path | None = None
) -> tuple[list[dict], dict, dict]:
    validate_recipes(recipes)
    sample_rate = int(recipes["sample_rate"])
    duration = float(recipes["loop_duration_seconds"])
    frames = int(round(duration * sample_rate))
    target_peak = 10.0 ** (float(recipes["target_peak_dbfs"]) / 20.0)
    base_seed = int(recipes["seed"])
    output_dir.mkdir(parents=True, exist_ok=True)
    if repeat_dir is not None:
        repeat_dir.mkdir(parents=True, exist_ok=True)

    loops = []
    outputs = {}
    repeat_outputs = {}
    for family_index, family in enumerate(recipes["families"]):
        for variant_index, variant in enumerate(family["variants"]):
            seed = base_seed + family_index * 1000 + variant_index * 10 + 1
            samples, peak = render_variant(family, variant, sample_rate, frames, seed)
            scale = target_peak / peak
            samples = [value * scale for value in samples]
            data = wav_bytes(samples, sample_rate)
            filename = f"engine_{family['id']}_{variant['id']}.wav"
            path = output_dir / filename
            path.write_bytes(data)
            if repeat_dir is not None:
                repeat_samples, repeat_peak = render_variant(
                    family, variant, sample_rate, frames, seed
                )
                repeat_scale = target_peak / repeat_peak
                repeat_samples = [value * repeat_scale for value in repeat_samples]
                repeat_data = wav_bytes(repeat_samples, sample_rate)
                (repeat_dir / filename).write_bytes(repeat_data)
                repeat_outputs[filename] = repeat_data
            outputs[filename] = data
            measured_peak = max(abs(value) for value in samples)
            square_sum = sum(value * value for value in samples)
            mean = sum(samples) / float(frames)
            loops.append(
                {
                    "family": family["id"],
                    "family_label": family["label"],
                    "variant": variant["id"],
                    "file": filename,
                    "path": f"assets/audio/engines/{filename}",
                    "sha256": digest(data),
                    "bytes": len(data),
                    "frames": frames,
                    "duration_seconds": duration,
                    "sample_rate": sample_rate,
                    "channels": 1,
                    "bits_per_sample": 16,
                    "seed": seed,
                    "peak_dbfs": 20.0 * math.log10(measured_peak) if measured_peak else -math.inf,
                    "rms_dbfs": 20.0 * math.log10(math.sqrt(square_sum / frames)),
                    "dc_offset": mean,
                    "fundamental_hz": quantize_frequency(
                        synth_fundamental(
                            family["synth"],
                            float(variant["speed_normalized"]),
                            float(variant["throttle"]),
                        ),
                        frames,
                        sample_rate,
                    ),
                    "synth": family["synth"],
                    "extension": family["extension"],
                    "variant_recipe": variant,
                }
            )
    return loops, outputs, repeat_outputs


def build_manifest(recipes: dict, loops: list[dict], output_dir: Path) -> dict:
    technical = {
        "sample_rate": int(recipes["sample_rate"]),
        "channels": int(recipes["channels"]),
        "bits_per_sample": int(recipes["bits_per_sample"]),
        "duration_seconds": float(recipes["loop_duration_seconds"]),
        "target_peak_dbfs": float(recipes["target_peak_dbfs"]),
        "peak_ceiling_dbfs": float(recipes["peak_ceiling_dbfs"]),
        "dc_limit": float(recipes["dc_limit"]),
        "loop_start_seconds": 0.0,
        "loop_end_seconds": float(recipes["loop_duration_seconds"]),
        "loop_construction": (
            "All oscillator, detune, amplitude-modulation and vibrato frequencies are "
            "quantized to integer cycles per loop; noise is band-shaped with circular "
            "one-pole filters, so the buffer is periodic without an endpoint fade."
        ),
    }
    manifest = {
        "schema_version": SCHEMA_VERSION,
        "artifact_id": recipes["artifact_id"],
        "artifact_date_utc": "2026-12-03",
        "origin": "llm_script_generated",
        "authoring": {
            "task": "four original engine-family loop candidates",
            "agent": "pi implementation worker ff26a92c-b073-4cdf-bc35-ed55f5f8fbfc",
            "provider_model": "not recorded in task metadata",
        },
        "license": {
            "spdx": "CC0-1.0",
            "status": "candidate-for-later-CC0-dedication",
            "scope": "Original recipes and synthesis program; no external samples or generation services.",
            "note": "Rights dedication and provenance OI-02 remain release gates.",
        },
        "reproducibility": "canonical_deterministic on the tested Python host",
        "generator_version": GENERATOR_VERSION,
        "seed": int(recipes["seed"]),
        "regeneration_command": "python3 tools/engine_audio_lab/render_engine_loops.py",
        "source_hashes": source_hashes(),
        "technical": technical,
        "loops": loops,
        "review": {
            "technical": "pending",
            "listening": "not performed",
            "in_game_mix": "not tested",
            "m5_acceptance": "not claimed",
        },
        "limitations": [
            "RMS is not LUFS; no LUFS or true-peak measurement is claimed.",
            "Sample-domain seam checks do not establish audible loop quality.",
            "No Godot decoder, in-engine loop, bus mix or runtime integration is tested.",
            "No human or capable independent listener has approved these candidates.",
        ],
    }
    return manifest


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--recipes",
        type=Path,
        default=Path("tools/engine_audio_lab/engine_family_recipes.json"),
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=Path("assets/audio/engines"),
    )
    parser.add_argument(
        "--manifest",
        type=Path,
        default=Path("assets/audio/engines/engine_family_manifest.json"),
    )
    parser.add_argument(
        "--repeat-dir",
        type=Path,
        help="render a second copy here and require byte-identical WAVs",
    )
    args = parser.parse_args()
    try:
        recipes = load_json(args.recipes)
        loops, outputs, repeat_outputs = render_all(recipes, args.output_dir, args.repeat_dir)
        manifest = build_manifest(recipes, loops, args.output_dir)
        manifest["manifest_content_sha256"] = digest(canonical(manifest))
        args.manifest.parent.mkdir(parents=True, exist_ok=True)
        args.manifest.write_bytes(canonical(manifest))
        repeat_identical = None
        if args.repeat_dir is not None:
            repeat_identical = all(
                repeat_outputs.get(filename) == data for filename, data in outputs.items()
            )
            if not repeat_identical:
                raise ValueError("repeat render is not byte-identical")
        print(
            json.dumps(
                {
                    "status": "rendered",
                    "loops": len(loops),
                    "output_dir": str(args.output_dir),
                    "manifest": str(args.manifest),
                    "manifest_content_sha256": manifest["manifest_content_sha256"],
                    "repeat_byte_identical": repeat_identical,
                },
                indent=2,
                sort_keys=True,
            )
        )
        return 0
    except Exception as error:
        print(f"render_engine_loops: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
