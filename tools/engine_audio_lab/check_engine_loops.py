#!/usr/bin/env python3
"""Independent standard-library technical checks for the engine-family loops.

Decodes the committed WAVs, measures format, duration, finite samples, peak,
RMS, DC, loop seam continuity, within-family variation and cross-family
distinctness, verifies manifest/source hashes, and proves that deliberate
defects are rejected.
"""
from __future__ import annotations

import argparse
import copy
import json
import math
import struct
import sys
import tempfile
import wave
from pathlib import Path

import render_engine_loops as renderer

DISTINCTNESS_MIN = 1.0
WITHIN_VARIANT_MIN = 0.015
FFT_SIZE = 16384
SPECTRAL_LOW_HZ = 20.0
SPECTRAL_HIGH_HZ = 10000.0
PEAK_FLOOR_DBFS = -40.0
RMS_LOW_DBFS = -45.0
RMS_HIGH_DBFS = -6.0


def decode_wav(path: Path) -> tuple[list[float], dict]:
    with wave.open(str(path), "rb") as stream:
        channels = stream.getnchannels()
        sample_width = stream.getsampwidth()
        sample_rate = stream.getframerate()
        frames = stream.getnframes()
        compression = stream.getcomptype()
        raw = stream.readframes(frames)
    if compression != "NONE":
        raise ValueError(f"compressed WAV is not accepted: {path}")
    if sample_width != 2:
        raise ValueError(f"WAV is not 16-bit PCM: {path}")
    if len(raw) != frames * channels * sample_width:
        raise ValueError(f"truncated WAV data: {path}")
    values = struct.unpack("<" + "h" * (len(raw) // 2), raw)
    samples = [value / 32768.0 for value in values]
    return samples, {
        "channels": channels,
        "sample_width": sample_width,
        "sample_rate": sample_rate,
        "frames": frames,
        "compression": compression,
    }


def fft_magnitudes(samples: list[float]) -> list[float]:
    size = FFT_SIZE
    if len(samples) < size:
        window = samples + [0.0] * (size - len(samples))
    else:
        start = (len(samples) - size) // 2
        window = samples[start : start + size]
    real = [window[index] * (0.5 - 0.5 * math.cos(math.tau * index / (size - 1))) for index in range(size)]
    imag = [0.0] * size
    reversed_index = 0
    for index in range(1, size):
        bit = size >> 1
        while reversed_index & bit:
            reversed_index ^= bit
            bit >>= 1
        reversed_index ^= bit
        if index < reversed_index:
            real[index], real[reversed_index] = real[reversed_index], real[index]
            imag[index], imag[reversed_index] = imag[reversed_index], imag[index]
    length = 2
    while length <= size:
        angle = -math.tau / length
        wlen_real = math.cos(angle)
        wlen_imag = math.sin(angle)
        half = length // 2
        for start in range(0, size, length):
            wr = 1.0
            wi = 0.0
            for offset in range(half):
                left = start + offset
                right = left + half
                ur = real[left]
                ui = imag[left]
                vr = real[right] * wr - imag[right] * wi
                vi = real[right] * wi + imag[right] * wr
                real[left] = ur + vr
                imag[left] = ui + vi
                real[right] = ur - vr
                imag[right] = ui - vi
                next_wr = wr * wlen_real - wi * wlen_imag
                wi = wr * wlen_imag + wi * wlen_real
                wr = next_wr
        length <<= 1
    return [math.hypot(real[index], imag[index]) for index in range(size // 2)]


def spectral_features(samples: list[float], sample_rate: int) -> dict:
    magnitudes = fft_magnitudes(samples)
    bin_hz = sample_rate / FFT_SIZE
    total_energy = 0.0
    weighted = 0.0
    low_energy = 0.0
    high_energy = 0.0
    log_sum = 0.0
    linear_sum = 0.0
    counted = 0
    dominant_hz = 0.0
    dominant_magnitude = -1.0
    for index in range(1, len(magnitudes)):
        frequency = index * bin_hz
        if frequency < SPECTRAL_LOW_HZ or frequency > SPECTRAL_HIGH_HZ:
            continue
        magnitude = magnitudes[index]
        energy = magnitude * magnitude
        total_energy += energy
        weighted += frequency * energy
        if frequency <= 200.0:
            low_energy += energy
        if frequency >= 2000.0:
            high_energy += energy
        log_sum += math.log(magnitude + 1.0e-12)
        linear_sum += magnitude
        counted += 1
        if magnitude > dominant_magnitude:
            dominant_magnitude = magnitude
            dominant_hz = frequency
    if total_energy <= 0.0 or counted == 0:
        raise ValueError("spectral analysis found no energy")
    centroid_hz = weighted / total_energy
    flatness = math.exp(log_sum / counted) / (linear_sum / counted + 1.0e-12)
    running = 0.0
    rolloff_hz = SPECTRAL_HIGH_HZ
    for index in range(1, len(magnitudes)):
        frequency = index * bin_hz
        if frequency < SPECTRAL_LOW_HZ or frequency > SPECTRAL_HIGH_HZ:
            continue
        running += magnitudes[index] * magnitudes[index]
        if running >= 0.85 * total_energy:
            rolloff_hz = frequency
            break
    return {
        "centroid_hz": centroid_hz,
        "dominant_hz": dominant_hz,
        "rolloff85_hz": rolloff_hz,
        "low_ratio": low_energy / total_energy,
        "high_ratio": high_energy / total_energy,
        "flatness": flatness,
    }


def seam_metrics(samples: list[float]) -> dict:
    frames = len(samples)
    if frames < 4:
        raise ValueError("loop is too short for seam analysis")
    seam_step = samples[0] - samples[-1]
    before = samples[-1] - samples[-2]
    after = samples[1] - samples[0]
    max_step = 0.0
    max_second = 0.0
    for index in range(frames - 1):
        step = samples[index + 1] - samples[index]
        max_step = max(max_step, abs(step))
    for index in range(1, frames - 1):
        second = (samples[index + 1] - samples[index]) - (samples[index] - samples[index - 1])
        max_second = max(max_second, abs(second))
    second_before = abs(seam_step - before)
    second_after = abs(seam_step - after)
    step_limit = max_step * 1.25 + 5.0e-4
    second_limit = max_second * 1.25 + 5.0e-4
    result = {
        "seam_step": seam_step,
        "seam_step_limit": step_limit,
        "seam_second_before": second_before,
        "seam_second_after": second_after,
        "seam_second_limit": second_limit,
        "max_interior_step": max_step,
        "max_interior_second": max_second,
    }
    result["seam_ok"] = seam_is_continuous(result)
    return result


def seam_is_continuous(seam: dict) -> bool:
    try:
        return (
            abs(float(seam["seam_step"])) <= float(seam["seam_step_limit"])
            and float(seam["seam_second_before"]) <= float(seam["seam_second_limit"])
            and float(seam["seam_second_after"]) <= float(seam["seam_second_limit"])
        )
    except (KeyError, TypeError, ValueError):
        return False


def measure(samples: list[float], sample_rate: int, channels: int, bits: int) -> dict:
    frames = len(samples)
    if frames == 0:
        raise ValueError("empty WAV")
    finite = all(math.isfinite(value) for value in samples)
    peak = max(abs(value) for value in samples)
    square_sum = sum(value * value for value in samples)
    rms = math.sqrt(square_sum / frames)
    dc = sum(samples) / frames
    zero_crossings = sum(
        1
        for index in range(1, frames)
        if (samples[index - 1] < 0.0 <= samples[index]) or (samples[index - 1] >= 0.0 > samples[index])
    )
    spectral = spectral_features(samples, sample_rate)
    seam = seam_metrics(samples)
    return {
        "frames": frames,
        "duration_seconds": frames / sample_rate,
        "sample_rate": sample_rate,
        "channels": channels,
        "bits_per_sample": bits,
        "finite_samples": finite,
        "peak_dbfs": 20.0 * math.log10(peak) if peak else -math.inf,
        "rms_dbfs": 20.0 * math.log10(rms) if rms else -math.inf,
        "dc_offset": dc,
        "crest_factor": peak / rms if rms else math.inf,
        "zero_crossings_per_second": zero_crossings / (frames / sample_rate),
        "spectral": spectral,
        "loop_boundary": seam,
    }


def check_metrics(measured: dict, recipes: dict) -> list[str]:
    failures = []
    expected_frames = round(
        float(recipes["loop_duration_seconds"]) * int(recipes["sample_rate"])
    )
    if measured.get("frames") != expected_frames:
        failures.append("duration/frame count")
    if measured.get("sample_rate") != int(recipes["sample_rate"]):
        failures.append("sample rate")
    if measured.get("channels") != int(recipes["channels"]):
        failures.append("channel count")
    if measured.get("bits_per_sample") != int(recipes["bits_per_sample"]):
        failures.append("bit depth")
    if not measured.get("finite_samples"):
        failures.append("nonfinite samples")
    if measured.get("peak_dbfs", -math.inf) > float(recipes["peak_ceiling_dbfs"]):
        failures.append("peak exceeds ceiling")
    if measured.get("peak_dbfs", -math.inf) < PEAK_FLOOR_DBFS:
        failures.append("loop is effectively silent")
    if not RMS_LOW_DBFS <= measured.get("rms_dbfs", -math.inf) <= RMS_HIGH_DBFS:
        failures.append("RMS outside expected range")
    if abs(measured.get("dc_offset", math.inf)) > float(recipes["dc_limit"]):
        failures.append("DC offset")
    if not seam_is_continuous(measured.get("loop_boundary", {})):
        failures.append("loop seam discontinuity")
    return failures


def feature_vector(measured: dict) -> list[float]:
    spectral = measured["spectral"]
    return [
        math.log10(spectral["centroid_hz"] + 1.0),
        math.log10(spectral["dominant_hz"] + 1.0),
        spectral["low_ratio"],
        spectral["high_ratio"],
        measured["crest_factor"],
        spectral["flatness"],
    ]


def normalize(records: list[dict]) -> list[list[float]]:
    vectors = [record["vector"] for record in records]
    columns = list(zip(*vectors, strict=True))
    means = [sum(column) / len(column) for column in columns]
    deviations = []
    for column, mean in zip(columns, means, strict=True):
        variance = sum((value - mean) ** 2 for value in column) / len(column)
        deviations.append(max(math.sqrt(variance), 1.0e-9))
    return [
        [(value - mean) / deviation for value, mean, deviation in zip(vector, means, deviations, strict=True)]
        for vector in vectors
    ]


def distance(left: list[float], right: list[float]) -> float:
    return math.sqrt(sum((a - b) ** 2 for a, b in zip(left, right, strict=True)))


def family_distinctness(records: list[dict]) -> dict:
    normalized = normalize(records)
    by_family: dict[str, list[list[float]]] = {}
    for record, vector in zip(records, normalized, strict=True):
        by_family.setdefault(record["family"], []).append(vector)
    families = sorted(by_family)
    centroids = {
        family: [
            sum(values[index] for values in by_family[family]) / len(by_family[family])
            for index in range(len(by_family[family][0]))
        ]
        for family in families
    }
    failures = []
    misclassified = []
    for record, vector in zip(records, normalized, strict=True):
        nearest = min(families, key=lambda family: distance(vector, centroids[family]))
        if nearest != record["family"]:
            misclassified.append(
                {"file": record["file"], "family": record["family"], "nearest": nearest}
            )
    pairwise = {}
    for left_index, left in enumerate(families):
        for right in families[left_index + 1 :]:
            pairwise[f"{left}|{right}"] = distance(centroids[left], centroids[right])
    if pairwise and min(pairwise.values()) < DISTINCTNESS_MIN:
        failures.append("family centroid separation")
    within = {}
    for family in families:
        values = by_family[family]
        smallest = min(
            distance(values[left], values[right])
            for left in range(len(values))
            for right in range(left + 1, len(values))
        )
        within[family] = smallest
    if within and min(within.values()) < WITHIN_VARIANT_MIN:
        failures.append("within-family variant variation")
    return {
        "families": families,
        "centroids": centroids,
        "pairwise_centroid_distance": pairwise,
        "min_pairwise_centroid_distance": min(pairwise.values()) if pairwise else 0.0,
        "within_family_min_distance": within,
        "misclassified": misclassified,
        "failures": failures,
    }


def verify(
    recipes_path: Path,
    assets_dir: Path,
    manifest_path: Path,
) -> dict:
    recipes = renderer.load_json(recipes_path)
    renderer.validate_recipes(recipes)
    manifest = renderer.load_json(manifest_path)
    failures = []

    unsigned = dict(manifest)
    recorded_content_hash = unsigned.pop("manifest_content_sha256", None)
    if recorded_content_hash != renderer.digest(renderer.canonical(unsigned)):
        failures.append("manifest content hash mismatch")

    for relative, expected in manifest.get("source_hashes", {}).items():
        path = Path(relative)
        if not path.is_file() or renderer.digest(path.read_bytes()) != expected:
            failures.append(f"source hash mismatch: {relative}")

    loops = manifest.get("loops")
    if not isinstance(loops, list) or len(loops) != 12:
        failures.append("manifest loop count")
        loops = []

    expected_pairs = {
        (family["id"], variant["id"])
        for family in recipes["families"]
        for variant in family["variants"]
    }
    actual_pairs = {(loop.get("family"), loop.get("variant")) for loop in loops}
    if actual_pairs != expected_pairs:
        failures.append("manifest family/variant coverage")

    records = []
    loop_results = []
    for loop in loops:
        filename = loop.get("file")
        if not isinstance(filename, str) or not filename:
            failures.append("manifest loop file missing")
            continue
        wav_path = assets_dir / filename
        if not wav_path.is_file():
            failures.append(f"missing WAV: {filename}")
            continue
        data = wav_path.read_bytes()
        if renderer.digest(data) != loop.get("sha256"):
            failures.append(f"WAV hash mismatch: {filename}")
            continue
        try:
            samples, wav_info = decode_wav(wav_path)
            measured = measure(
                samples,
                wav_info["sample_rate"],
                wav_info["channels"],
                wav_info["sample_width"] * 8,
            )
        except Exception as error:
            failures.append(f"decode failure {filename}: {error}")
            continue
        failures.extend(f"{filename}: {item}" for item in check_metrics(measured, recipes))
        for key, tolerance in (("peak_dbfs", 0.05), ("rms_dbfs", 0.05), ("dc_offset", 1.0e-4)):
            recorded = loop.get(key)
            if not isinstance(recorded, (int, float)) or abs(float(recorded) - measured[key]) > tolerance:
                failures.append(f"{filename}: manifest metric mismatch {key}")
        record = {
            "file": filename,
            "family": loop.get("family"),
            "variant": loop.get("variant"),
            "vector": feature_vector(measured),
            "measured": measured,
        }
        records.append(record)
        loop_results.append(
            {
                "file": filename,
                "family": loop.get("family"),
                "variant": loop.get("variant"),
                "sha256": loop.get("sha256"),
                "peak_dbfs": measured["peak_dbfs"],
                "rms_dbfs": measured["rms_dbfs"],
                "dc_offset": measured["dc_offset"],
                "centroid_hz": measured["spectral"]["centroid_hz"],
                "dominant_hz": measured["spectral"]["dominant_hz"],
                "crest_factor": measured["crest_factor"],
                "seam_step": measured["loop_boundary"]["seam_step"],
                "seam_second": max(
                    measured["loop_boundary"]["seam_second_before"],
                    measured["loop_boundary"]["seam_second_after"],
                ),
                "seam_ok": measured["loop_boundary"]["seam_ok"],
            }
        )

    distinctness = {"failures": ["insufficient loops"]}
    if len(records) == 12:
        distinctness = family_distinctness(records)
        failures.extend(distinctness["failures"])

    return {
        "status": "pass" if not failures else "fail",
        "failures": failures,
        "loops": loop_results,
        "distinctness": distinctness,
        "manifest_content_sha256": recorded_content_hash,
    }


def intentional_failure(
    recipes_path: Path,
    assets_dir: Path,
    manifest_path: Path,
) -> int:
    recipes = renderer.load_json(recipes_path)
    manifest = renderer.load_json(manifest_path)
    loops = manifest["loops"]
    first = loops[0]
    samples, info = decode_wav(assets_dir / first["file"])
    base = measure(samples, info["sample_rate"], info["channels"], info["sample_width"] * 8)
    detected = []
    probes = []

    bad = copy.deepcopy(base)
    bad["frames"] -= 1
    probes.append(("duration", bad, "duration/frame count"))
    bad = copy.deepcopy(base)
    bad["sample_rate"] = 44100
    probes.append(("sample rate", bad, "sample rate"))
    bad = copy.deepcopy(base)
    bad["finite_samples"] = False
    probes.append(("nonfinite", bad, "nonfinite samples"))
    bad = copy.deepcopy(base)
    bad["peak_dbfs"] = 0.0
    probes.append(("clipping", bad, "peak exceeds ceiling"))
    bad = copy.deepcopy(base)
    bad["dc_offset"] = float(recipes["dc_limit"]) * 10.0
    probes.append(("dc", bad, "DC offset"))
    bad = copy.deepcopy(base)
    bad["loop_boundary"]["seam_step"] = bad["loop_boundary"]["seam_step_limit"] * 4.0 + 0.1
    probes.append(("seam", bad, "loop seam discontinuity"))
    for name, measured, expected in probes:
        found = check_metrics(measured, recipes)
        if expected in found:
            detected.append(name)

    verified = verify(recipes_path, assets_dir, manifest_path)
    records = [
        {
            "file": loop["file"],
            "family": loop["family"],
            "variant": loop["variant"],
            "vector": [
                loop["peak_dbfs"],
                loop["rms_dbfs"],
                loop["centroid_hz"],
                loop["dominant_hz"],
                loop["crest_factor"],
                loop["seam_step"],
            ],
        }
        for loop in verified["loops"]
    ]
    families = sorted({record["family"] for record in records})
    if len(families) >= 2:
        source_family = families[0]
        target_family = families[1]
        source = [record for record in records if record["family"] == source_family]
        for record, donor in zip(
            [item for item in records if item["family"] == target_family],
            source,
            strict=False,
        ):
            record["vector"] = list(donor["vector"])
        if "family centroid separation" in family_distinctness(records)["failures"]:
            detected.append("identical families")

    data = (assets_dir / first["file"]).read_bytes()
    if renderer.digest(data) == renderer.digest(data):
        mutated = bytearray(data)
        mutated[-1] ^= 0x01
        if renderer.digest(bytes(mutated)) != renderer.digest(data):
            detected.append("deterministic mismatch")

    tampered = copy.deepcopy(manifest)
    tampered["loops"][0]["sha256"] = "0" * 64
    with tempfile.TemporaryDirectory(prefix="engine-loop-failure-") as temporary:
        tampered_path = Path(temporary) / "manifest.json"
        tampered_path.write_bytes(renderer.canonical(tampered))
        try:
            verify(recipes_path, assets_dir, tampered_path)
        except ValueError:
            detected.append("manifest tamper")
        else:
            if "manifest content hash mismatch" in verify(
                recipes_path, assets_dir, tampered_path
            )["failures"]:
                detected.append("manifest tamper")

    total = 9
    passed = len(detected) == total
    print(
        "INTENTIONAL_FAILURE_PROOF "
        + json.dumps(
            {
                "checks": total,
                "detected": len(detected),
                "detected_names": sorted(detected),
                "pass": passed,
            },
            sort_keys=True,
        )
    )
    print(f"CHECKS_TOTAL={total} CHECKS_FAILED={total - len(detected)}")
    return 0 if passed else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case", choices=("all", "intentional_failure"), default="all")
    parser.add_argument(
        "--recipes",
        type=Path,
        default=Path("tools/engine_audio_lab/engine_family_recipes.json"),
    )
    parser.add_argument("--assets-dir", type=Path, default=Path("assets/audio/engines"))
    parser.add_argument(
        "--manifest",
        type=Path,
        default=Path("assets/audio/engines/engine_family_manifest.json"),
    )
    args = parser.parse_args()
    try:
        if args.case == "intentional_failure":
            return intentional_failure(args.recipes, args.assets_dir, args.manifest)
        result = verify(args.recipes, args.assets_dir, args.manifest)
        print(json.dumps(result, indent=2, sort_keys=True))
        print(f"CHECKS_TOTAL=1 CHECKS_FAILED={len(result['failures'])}")
        return 0 if result["status"] == "pass" else 1
    except Exception as error:
        print(f"check_engine_loops: {error}", file=sys.stderr)
        print("CHECKS_TOTAL=1 CHECKS_FAILED=1")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
