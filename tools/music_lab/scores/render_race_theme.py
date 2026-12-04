#!/usr/bin/env python3
"""Render and measure parameterized original Roadstorm race-theme scores.

The committed music_lab oscillator, envelope, mixer and PCM writer are used as a
black box. This wrapper only supplies tempo-aware event placement, normalization
and technical measurement. It writes no manifests and touches no assets.
"""
from __future__ import annotations

import argparse
import array
import hashlib
import json
import math
import random
import re
import subprocess
import sys
import wave
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import render_music as synth

ROOT = Path(__file__).resolve().parents[3]


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def validate(score: dict) -> None:
    required = {"schema_version", "course_id", "title", "tempo_bpm", "meter", "bars",
                "duration_seconds", "sample_rate", "channels", "bits_per_sample", "seed",
                "loop", "sections", "instrument_roles", "instruments", "notes"}
    if not required <= score.keys():
        raise ValueError(f"missing score fields: {sorted(required - score.keys())}")
    if (score["schema_version"], score["sample_rate"], score["channels"], score["bits_per_sample"]) != (1, 48000, 2, 16):
        raise ValueError("expected schema 1, 48 kHz stereo 16-bit PCM")
    if score["meter"] != [4, 4] or score["tempo_bpm"] <= 0:
        raise ValueError("expected 4/4 and positive tempo")
    beats = score["bars"] * 4
    duration = beats * 60 / score["tempo_bpm"]
    if not math.isclose(duration, score["duration_seconds"], abs_tol=1e-9):
        raise ValueError("bars/tempo/duration disagree")
    if score["loop"] != {"start_seconds": 0, "end_seconds": duration, "wrap_note_tails": True}:
        raise ValueError("invalid full-loop declaration")
    if set(score["instruments"]) != set(score["instrument_roles"]):
        raise ValueError("instrument roles/recipes disagree")
    covered = set()
    for section in score["sections"]:
        bars = set(range(section["start_bar"], section["end_bar"] + 1))
        if not bars or covered & bars:
            raise ValueError("empty or overlapping section")
        covered |= bars
    if covered != set(range(score["bars"])):
        raise ValueError("sections do not cover every bar")
    for name, recipe in score["instruments"].items():
        if recipe["gain"] <= 0 or recipe["oscillator"] not in {"sine", "triangle", "additive_saw", "noise"}:
            raise ValueError(f"invalid recipe: {name}")
    for index, note in enumerate(score["notes"]):
        if note["instrument"] not in score["instruments"]:
            raise ValueError(f"unknown instrument at {index}")
        if not 0 <= note["beat"] < beats or note["duration_beats"] <= 0:
            raise ValueError(f"invalid timing at {index}")
        if note["beat"] + note["duration_beats"] > beats + 1e-9:
            raise ValueError(f"event crosses loop at {index}")
        if not 0 <= note["velocity"] <= 1:
            raise ValueError(f"invalid velocity at {index}")


def render(score: dict) -> bytes:
    validate(score)
    frames = round(score["duration_seconds"] * synth.SAMPLE_RATE)
    left = array.array("f", [0.0]) * frames
    right = array.array("f", [0.0]) * frames
    rng = random.Random(score["seed"])
    for source in score["notes"]:
        note = dict(source)
        # Normalize only timing into the committed 120 BPM black-box mixer.
        note["beat"] *= 120 / score["tempo_bpm"]
        note["duration_beats"] *= 120 / score["tempo_bpm"]
        synth.add_event(left, right, score, note, rng)
    for channel in (left, right):
        mean = sum(channel) / frames
        for index in range(frames):
            channel[index] -= mean
    # A declared gentle soft-knee master reduces isolated drum crest without
    # sample clipping. Final uniform gain still sets the -1.5 dBFS ceiling.
    drive = float(score.get("master_drive", 1.0))
    if drive < 1.0:
        raise ValueError("master_drive must be at least 1")
    for channel in (left, right):
        for index in range(frames):
            channel[index] = math.tanh(channel[index] * drive)
    peak = max(max(map(abs, left)), max(map(abs, right)))
    if not math.isfinite(peak) or peak == 0:
        raise ValueError("silent or nonfinite synthesis")
    scale = 10 ** (-1.5 / 20) / peak
    for channel in (left, right):
        for index in range(frames):
            channel[index] *= scale
    return synth.wav_bytes(left, right)


def measure(path: Path, expected_duration: float) -> dict:
    with wave.open(str(path), "rb") as stream:
        params = stream.getparams()
        pcm = array.array("h", stream.readframes(params.nframes))
    if sys.byteorder != "little":
        pcm.byteswap()
    channels = [[pcm[i] / 32768 for i in range(c, len(pcm), 2)] for c in range(2)]
    flat = [v / 32768 for v in pcm]
    peak = max(map(abs, flat))
    rms = math.sqrt(sum(v * v for v in flat) / len(flat))
    boundary = {}
    for name, values in zip(("left", "right"), channels):
        first, last = values[0], values[-1]
        boundary[name] = {
            "boundary_step": abs(first - last),
            "boundary_derivative": abs((first - last) - (values[1] - values[-2])) / 2,
            "first_sample": first, "last_sample": values[-1],
        }
    result = {
        "frames": params.nframes, "duration_seconds": params.nframes / params.framerate,
        "sample_rate": params.framerate, "channels": params.nchannels,
        "bits_per_sample": params.sampwidth * 8,
        "finite_samples": all(math.isfinite(v) for v in flat),
        "peak_dbfs": 20 * math.log10(peak), "rms_dbfs": 20 * math.log10(rms),
        "dc_offset": [sum(c) / len(c) for c in channels],
        "loop_boundary": boundary,
        "max_boundary_step": max(v["boundary_step"] for v in boundary.values()),
        "max_boundary_derivative": max(v["boundary_derivative"] for v in boundary.values()),
    }
    result["failures"] = []
    expected_frames = round(expected_duration * params.framerate)
    if (params.nframes, params.framerate, params.nchannels, params.sampwidth) != (expected_frames, 48000, 2, 2):
        result["failures"].append("format/duration")
    if result["peak_dbfs"] > -1 or not result["finite_samples"]:
        result["failures"].append("peak/finite")
    if any(abs(v) > synth.DC_LIMIT for v in result["dc_offset"]):
        result["failures"].append("DC")
    if result["max_boundary_step"] > synth.BOUNDARY_STEP_LIMIT:
        result["failures"].append("loop step")
    if result["max_boundary_derivative"] > synth.BOUNDARY_DERIVATIVE_LIMIT:
        result["failures"].append("loop derivative")
    ff = subprocess.run(
        ["ffmpeg", "-hide_banner", "-nostats", "-i", str(path), "-filter_complex",
         "ebur128=peak=true", "-f", "null", "-"],
        capture_output=True, text=True, timeout=90, check=True,
    )
    summary = re.findall(
        r"Integrated loudness:\s+I:\s+(-?[\d.]+) LUFS.*?Loudness range:\s+LRA:\s+(-?[\d.]+) LU.*?True peak:\s+Peak:\s+(-?[\d.]+) dBFS",
        ff.stderr, re.S,
    )
    if not summary:
        raise ValueError("could not parse EBU R128 summary")
    integrated, lra, true_peak = map(float, summary[-1])
    result.update(integrated_lufs=integrated, loudness_range_lu=lra, true_peak_dbtp=true_peak,
                  meter_version=subprocess.run(["ffmpeg", "-version"], capture_output=True,
                                               text=True, check=True, timeout=10).stdout.splitlines()[0],
                  loudness_method="ffmpeg ebur128=peak=true; gated BS.1770/EBU R128 integrated loudness, short-term LRA and oversampled true peak")
    if not -18 <= integrated <= -14:
        result["failures"].append("music loudness target -18..-14 LUFS")
    if true_peak > -1:
        result["failures"].append("true peak above -1 dBTP")
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--score", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--report", type=Path, required=True)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    try:
        score = json.loads(args.score.read_text())
        validate(score)
        if args.verify:
            if render(score) != args.output.read_bytes():
                raise ValueError("re-render differs from WAV")
            measured = measure(args.output, score["duration_seconds"])
            measured["repeat_byte_identical"] = True
            measured["wav_sha256"] = sha(args.output.read_bytes())
        else:
            data = render(score)
            if data != render(score):
                raise ValueError("second in-memory render differs")
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_bytes(data)
            measured = measure(args.output, score["duration_seconds"])
            measured.update(repeat_byte_identical=True, wav_sha256=sha(data), pcm_sha256=sha(pcm_bytes(args.output)))
        if measured["failures"]:
            raise ValueError(", ".join(measured["failures"]))
        report = {"course_id": score["course_id"], "title": score["title"],
                  "tempo_bpm": score["tempo_bpm"], "bars": score["bars"],
                  "note_event_count": len(score["notes"]), "score_sha256": sha(args.score.read_bytes()),
                  "renderer_sha256": sha(Path(__file__).read_bytes()),
                  "mixer_sha256": sha((ROOT / "tools/music_lab/render_music.py").read_bytes()),
                  **measured}
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
        print(json.dumps(report, indent=2, sort_keys=True))
        return 0
    except Exception as error:
        print(f"render_race_theme: {error}", file=sys.stderr)
        return 1


def pcm_bytes(path: Path) -> bytes:
    with wave.open(str(path), "rb") as stream:
        return stream.readframes(stream.getnframes())


if __name__ == "__main__":
    raise SystemExit(main())
