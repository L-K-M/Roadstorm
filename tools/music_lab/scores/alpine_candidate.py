#!/usr/bin/env python3
"""Author, render and verify the original Alpine Switchback theme candidate.

No samples or downloads. Reuses the committed music-lab oscillator and envelope
primitives; tempo-aware event placement and all Alpine composition/metering are
new. Run from the checkout root with PYTHONDONTWRITEBYTECODE=1.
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
SCORE = ROOT / "tools/music_lab/scores/alpine_candidate.json"
WAV = ROOT / "assets/audio/alpine_theme_candidate.wav"
MANIFEST = ROOT / "assets/audio/alpine_theme_manifest.json"
REPORT = ROOT / "work/music-lab/alpine-technical.json"
BPM = 128
BARS = 32
BEATS = BARS * 4
SECONDS = BEATS * 60 / BPM


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def author() -> dict:
    score = {
        "schema_version": 1,
        "title": "Alpine Switchback: Pinewater Climb",
        "subtitle": "Original 60-second race-theme candidate, not release approved",
        "composition_note": "Original A-minor alpine-folk synthesis: open-fifth horn answers, a recurring three-plus-three-plus-two gallop, clipped traverse bass, and a half-time echo break. No named melody, recording or arrangement was used.",
        "tempo_bpm": BPM, "meter": [4, 4], "bars": BARS,
        "duration_seconds": SECONDS, "loop": {"start_seconds": 0, "end_seconds": SECONDS, "wrap_note_tails": True},
        "instrument_roles": {
            "horn": "open-fifth alpine call and answering motif",
            "reed": "picked double-stop-style synth response",
            "pad": "sparse minor/add9 mountain air",
            "bass": "galloping climb and clipped traverse bass",
            "kick": "climb drive, reduced in break",
            "snare": "backbeat and traverse tom-like body",
            "hat": "short offbeat noise ticks",
            "echo": "break bell with long wrapped release",
        },
        "instruments": {
            "horn": {"oscillator": "additive_saw", "gain": 0.15, "pan": -0.08, "detune_cents": 5,
                     "envelope": {"attack": 0.035, "decay": 0.12, "sustain": 0.68, "release": 0.16}},
            "reed": {"oscillator": "triangle", "gain": 0.18, "pan": 0.22, "detune_cents": 4,
                     "envelope": {"attack": 0.006, "decay": 0.07, "sustain": 0.36, "release": 0.08}},
            "pad": {"oscillator": "sine", "gain": 0.10, "pan": 0.0, "detune_cents": 6,
                    "envelope": {"attack": 0.24, "decay": 0.3, "sustain": 0.72, "release": 0.5}},
            "bass": {"oscillator": "triangle", "gain": 0.27, "sub_oscillator": True,
                     "envelope": {"attack": 0.004, "decay": 0.09, "sustain": 0.5, "release": 0.06}},
            "kick": {"oscillator": "sine", "gain": 0.45, "pitch_drop_semitones": 24,
                     "envelope": {"attack": 0.001, "decay": 0.12, "sustain": 0.0, "release": 0.025}},
            "snare": {"oscillator": "noise", "gain": 0.17, "noise_lowpass_hz": 4800, "pan": 0.04,
                      "envelope": {"attack": 0.001, "decay": 0.11, "sustain": 0.0, "release": 0.04}},
            "hat": {"oscillator": "noise", "gain": 0.052, "noise_lowpass_hz": 9000, "pan": 0.28,
                    "envelope": {"attack": 0.001, "decay": 0.022, "sustain": 0.0, "release": 0.01}},
            "echo": {"oscillator": "sine", "gain": 0.19, "pan": -0.25,
                     "envelope": {"attack": 0.005, "decay": 0.32, "sustain": 0.12, "release": 0.65}},
        },
        "sections": [
            {"name": "climb_intro", "start_bar": 0, "end_bar": 3, "description": "horn call, pad and pickup; no full kit"},
            {"name": "switchback_climb", "start_bar": 4, "end_bar": 11, "description": "galloping 3+3+2 drive and open-fifth answers"},
            {"name": "narrow_traverse", "start_bar": 12, "end_bar": 19, "description": "clipped offbeat bass, syncopated reed and reduced kick"},
            {"name": "viaduct_break", "start_bar": 20, "end_bar": 23, "description": "half-time echo motif over sustained add9; drums rest"},
            {"name": "downhill_return", "start_bar": 24, "end_bar": 31, "description": "full drive, octave horn lift, turnaround into bar zero"},
        ],
    }
    notes = []

    def add(inst: str, pitch: int, beat: float, length: float, vel: float, pan: float | None = None) -> None:
        if beat + length > BEATS + 1e-9:
            raise ValueError("event crosses loop")
        item = {"instrument": inst, "pitch": pitch, "beat": round(beat, 6),
                "duration_beats": round(length, 6), "velocity": vel}
        if pan is not None:
            item["pan"] = pan
        notes.append(item)

    # A minor / F / C / G, with Dm and E tension at section joins.
    chords = [[57, 60, 64], [53, 57, 60], [48, 52, 55], [55, 59, 62],
              [50, 53, 57], [52, 56, 59], [53, 57, 60], [55, 59, 62]]
    for bar in range(BARS):
        beat = bar * 4
        chord = chords[(bar // 2) % len(chords)]
        if bar in (11, 19, 23, 31):
            chord = [52, 56, 59] if bar != 31 else [52, 56, 59]
        for j, pitch in enumerate(chord):
            add("pad", pitch, beat, 3.85, 0.55 if 20 <= bar < 24 else 0.68)
        if bar in (20, 21, 22, 23):
            add("pad", chord[0] + 12, beat + 2, 1.8, 0.35)
        if bar < 4 or 20 <= bar < 24:
            continue
        if 12 <= bar < 20:
            # Deliberately contrasts the Riviera four-on-floor pattern.
            add("bass", chord[0] - 12, beat, 0.45, 0.86)
            add("bass", chord[0] - 12, beat + 1.5, 0.4, 0.68)
            add("kick", 36, beat, 0.5, 0.78)
            if bar % 2:
                add("kick", 36, beat + 2.75, 0.4, 0.55)
            for off in (1.0, 3.0):
                add("snare", 60, beat + off, 0.25, 0.62)
            for off in (0.5, 1.5, 2.5, 3.5):
                add("hat", 72, beat + off, 0.125, 0.48)
        else:
            add("kick", 36, beat, 0.5, 0.9)
            add("kick", 36, beat + 2, 0.5, 0.74)
            add("snare", 60, beat + 1, 0.25, 0.7)
            add("snare", 60, beat + 3, 0.25, 0.78)
            for off in (0.5, 1.5, 2.5, 3.5):
                add("hat", 72, beat + off, 0.125, 0.5)
            # 3+3+2 bass articulation, not the Riviera straight octave pulse.
            for off, length, vel in ((0, 0.7, 0.9), (1.5, 0.65, 0.72), (3, 0.65, 0.8)):
                add("bass", chord[0] - 12, beat + off, length, vel)
            if bar >= 28:
                add("bass", chord[0], beat + 3.5, 0.4, 0.5)

    # Original five-note horn cell: open fifth, stepwise turn, held peak.
    horn_cell = [(0, 0.7, 69), (1.0, 0.45, 76), (1.5, 0.7, 74), (2.5, 0.4, 72), (3.0, 0.75, 69)]
    for bar in range(BARS):
        beat = bar * 4
        chord = chords[(bar // 2) % len(chords)]
        if 20 <= bar < 24:
            echo_notes = [(0, 1.4, 81), (1.5, 0.7, 76), (2.5, 1.25, 74)] if bar % 2 == 0 else [(0.5, 1.0, 72), (2, 1.6, 69)]
            for off, length, pitch in echo_notes:
                add("echo", pitch, beat + off, length, 0.72)
            continue
        transpose = 0 if bar < 24 else 12
        for off, length, pitch in horn_cell:
            if 12 <= bar < 20 and bar % 2:
                continue
            if bar < 4 and off > 0:
                continue
            add("horn", pitch + transpose, beat + off, length, 0.78 if off == 0 else 0.65)
        if bar >= 4:
            # Reed replies in the gaps, never doubling the whole horn line.
            replies = [(0.75, 0.35, chord[2] + 12), (2.25, 0.4, chord[1] + 12)]
            for off, length, pitch in replies:
                add("reed", pitch, beat + off, length, 0.62)
    score["seed"] = 271828
    score["notes"] = notes
    score["note_event_count"] = len(notes)
    return score


def render(score: dict) -> bytes:
    frames = round(SECONDS * synth.SAMPLE_RATE)
    left = array.array("f", [0.0]) * frames
    right = array.array("f", [0.0]) * frames
    rng = random.Random(score["seed"])
    seconds_per_beat = 60 / BPM
    for note in score["notes"]:
        recipe = score["instruments"][note["instrument"]]
        start = round(note["beat"] * seconds_per_beat * synth.SAMPLE_RATE)
        duration = note["duration_beats"] * seconds_per_beat
        env = recipe["envelope"]
        count = round((duration + env["release"]) * synth.SAMPLE_RATE)
        frequency = 440.0 * 2 ** ((note["pitch"] - 69) / 12)
        kind = recipe["oscillator"]
        gain = recipe["gain"] * note["velocity"]
        pan = note.get("pan", recipe.get("pan", 0))
        gains = (gain * math.sqrt((1 - pan) / 2), gain * math.sqrt((1 + pan) / 2))
        noise = [rng.uniform(-1, 1) for _ in range(2048)] if kind == "noise" else []
        cutoff = recipe.get("noise_lowpass_hz", 12000)
        coef = math.exp(-2 * math.pi * cutoff / synth.SAMPLE_RATE)
        filtered = 0.0
        detune = recipe.get("detune_cents", 0)
        drop = recipe.get("pitch_drop_semitones", 0)
        for offset in range(count):
            age = offset / synth.SAMPLE_RATE
            amp = synth.envelope(age, duration, env)
            if amp <= 0:
                continue
            if kind == "noise":
                filtered = coef * filtered + (1 - coef) * noise[offset & 2047]
                sample = filtered * 2.2
            else:
                phase = 2 * math.pi * frequency * 2 ** (-drop * age / 0.09) * age
                sample = synth.oscillator(phase, kind)
                if detune:
                    sample = 0.65 * sample + 0.35 * synth.oscillator(phase * 2 ** (detune / 1200), kind)
                if recipe.get("sub_oscillator"):
                    sample += 0.3 * math.sin(phase / 2)
            sample *= amp
            index = (start + offset) % frames
            left[index] += sample * gains[0]
            right[index] += sample * gains[1]
    for channel in (left, right):
        mean = sum(channel) / frames
        for i in range(frames):
            channel[i] -= mean
    peak = max(max(map(abs, left)), max(map(abs, right)))
    scale = 10 ** (-1.5 / 20) / peak
    pcm = array.array("h", (round(max(-1, min(1, value * scale)) * 32767) for value in left + right))
    if sys.byteorder != "little":
        pcm.byteswap()
    import struct
    out = bytearray(b"RIFF\x00\x00\x00\x00WAVEfmt " + b"\x00" * 20)
    struct.pack_into("<IHHIIHH", out, 16, 16, 1, 2, 48000, 192000, 4, 16)
    out.extend(b"data" + struct.pack("<I", len(pcm) * 2) + pcm.tobytes())
    struct.pack_into("<I", out, 4, len(out) - 8)
    return bytes(out)


def measure(path: Path) -> dict:
    with wave.open(str(path), "rb") as w:
        params = w.getparams()
        pcm = array.array("h", w.readframes(w.getnframes()))
    if sys.byteorder != "little":
        pcm.byteswap()
    channels = [[pcm[i] / 32768 for i in range(c, len(pcm), 2)] for c in range(2)]
    flat = [v / 32768 for v in pcm]
    peak = max(map(abs, flat))
    rms = math.sqrt(sum(v * v for v in flat) / len(flat))
    boundary = {name: {"boundary_step": abs(c[0] - c[-1]),
                       "boundary_derivative": abs((c[0] - c[-1]) - (c[1] - c[-2])) / 2,
                       "first_sample": c[0], "last_sample": c[-1]}
                for name, c in zip(("left", "right"), channels)}
    result = {"frames": params.nframes, "duration_seconds": params.nframes / params.framerate,
              "sample_rate": params.framerate, "channels": params.nchannels, "bits_per_sample": params.sampwidth * 8,
              "finite_samples": all(math.isfinite(v) for v in flat), "peak_dbfs": 20 * math.log10(peak),
              "rms_dbfs": 20 * math.log10(rms), "dc_offset": [sum(c) / len(c) for c in channels],
              "loop_boundary": boundary,
              "max_boundary_step": max(v["boundary_step"] for v in boundary.values()),
              "max_boundary_derivative": max(v["boundary_derivative"] for v in boundary.values())}
    result["failures"] = []
    if (params.nframes, params.framerate, params.nchannels, params.sampwidth) != (2880000, 48000, 2, 2):
        result["failures"].append("format/duration")
    if result["peak_dbfs"] > -1 or not result["finite_samples"]:
        result["failures"].append("peak/finite")
    if any(abs(v) > 0.001 for v in result["dc_offset"]):
        result["failures"].append("DC")
    if result["max_boundary_step"] > 0.01 or result["max_boundary_derivative"] > 0.005:
        result["failures"].append("loop continuity")
    # EBU R128 via an already-installed, versioned ffmpeg. This is measurement,
    # not generation; no network, samples or encoder output are used.
    ff = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(path), "-filter_complex",
                         "ebur128=peak=true", "-f", "null", "-"], capture_output=True, text=True, timeout=90)
    if ff.returncode:
        raise RuntimeError("ffmpeg meter failed: " + ff.stderr[-1000:])
    summaries = re.findall(r"Integrated loudness:\s+I:\s+(-?[\d.]+) LUFS.*?True peak:\s+Peak:\s+(-?[\d.]+) dBFS", ff.stderr, re.S)
    if not summaries:
        raise RuntimeError("could not parse EBU R128 summary")
    integrated, true_peak = map(float, summaries[-1])
    result["integrated_lufs"] = integrated
    result["true_peak_dbtp"] = true_peak
    result["loudness_method"] = "ffmpeg ebur128=peak=true, integrated gated BS.1770/EBU R128"
    if not -18 <= integrated <= -14:
        result["failures"].append("music loudness target -18..-14 LUFS")
    if true_peak > -1:
        result["failures"].append("true peak above -1 dBTP")
    version = subprocess.run(["ffmpeg", "-version"], capture_output=True, text=True, check=True).stdout.splitlines()[0]
    result["meter_version"] = version
    result["meter_log"] = ff.stderr
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case", choices=("author", "render", "verify"), default="render")
    args = parser.parse_args()
    try:
        if args.case == "author":
            SCORE.write_text(json.dumps(author(), indent=2) + "\n")
            print(f"authored {SCORE}")
            return 0
        score = json.loads(SCORE.read_text())
        if args.case == "verify":
            committed = json.loads(MANIFEST.read_text())
            unsigned = dict(committed)
            content_hash = unsigned.pop("manifest_content_sha256", None)
            if content_hash != sha(synth.canonical(unsigned)):
                raise ValueError("manifest content hash mismatch")
            for relative, expected in committed["source_hashes"].items():
                if sha((ROOT / relative).read_bytes()) != expected:
                    raise ValueError(f"manifest source hash mismatch: {relative}")
            if committed["outputs"][0]["sha256"] != sha(WAV.read_bytes()):
                raise ValueError("committed WAV hash mismatch")
        data = render(score)
        repeat = render(score)
        if data != repeat:
            raise ValueError("repeat render differs")
        if args.case == "verify" and data != WAV.read_bytes():
            raise ValueError("re-render differs from committed WAV")
        if args.case == "render":
            WAV.write_bytes(data)
        measured = measure(WAV)
        measured["repeat_byte_identical"] = True
        measured["wav_sha256"] = sha(data)
        if measured["failures"]:
            raise ValueError(", ".join(measured["failures"]))
        if args.case == "verify":
            if measured["wav_sha256"] != sha(WAV.read_bytes()):
                raise ValueError("WAV hash changed")
            print(json.dumps({k: v for k, v in measured.items() if k != "meter_log"}, indent=2, sort_keys=True))
            return 0
        REPORT.parent.mkdir(parents=True, exist_ok=True)
        REPORT.write_text(json.dumps(measured, indent=2, sort_keys=True) + "\n")
        manifest = {
            "artifact_id": "roadstorm-alpine-switchback-theme-candidate-01",
            "artifact_date_utc": "2026-12-04", "origin": "llm_script_generated",
            "authoring": {"task": "distinct original Alpine Switchback theme candidate",
                          "agent": "Pi continuation worker alpine-original-score-step",
                          "provider_model": "StepFun Step 5 Preview (PI_MODEL=step-5-preview; PI_PROVIDER=stepfun)",
                          "provider_evidence": "session environment recorded at authoring time; provider terms/output rights not independently audited"},
            "license": {"spdx": "CC0-1.0", "status": "candidate-for-later-CC0-dedication",
                        "scope": "new original symbolic score and renderer wrapper; shared committed oscillator/envelope primitives remain under project license",
                        "note": "No external creative inputs. The project tracks applicable direct StepFun terms in OI-03. Release inclusion and listening approval remain open."},
            "seed": score["seed"], "tempo_bpm": BPM, "bars": BARS, "note_event_count": score["note_event_count"],
            "regeneration_command": "PYTHONDONTWRITEBYTECODE=1 python3 tools/music_lab/scores/alpine_candidate.py --case author && PYTHONDONTWRITEBYTECODE=1 python3 tools/music_lab/scores/alpine_candidate.py --case render",
            "source_hashes": {str(p.relative_to(ROOT)): sha(p.read_bytes()) for p in
                              (Path(__file__), SCORE, ROOT / "tools/music_lab/render_music.py",
                               ROOT / "tools/music_lab/scores/verify_alpine_godot.gd",
                               ROOT / "tools/music_lab/scores/run_alpine_godot_check.py",
                               ROOT / "tools/music_lab/scores/ALPINE_README.md")},
            "outputs": [{"path": str(WAV.relative_to(ROOT)), "sha256": sha(data), "bytes": len(data)}],
            "technical": {"duration_seconds": SECONDS, "sample_rate": 48000, "channels": 2, "bits_per_sample": 16,
                          "loop_begin_seconds": 0, "loop_end_seconds": SECONDS, "integrated_lufs": measured["integrated_lufs"],
                          "true_peak_dbtp": measured["true_peak_dbtp"], "sample_peak_dbfs": measured["peak_dbfs"]},
            "technical_report": str(REPORT.relative_to(ROOT)),
            "review": {"technical": "pass", "listening": "not performed", "audible_seam": "not reviewed",
                       "godot_import": "pass: pinned 4.7.2.stable.official.ed1daf0bf, 13 checks, 0 failed; lab-forced PCM and Dummy driver only",
                       "four_view_mix": "authoring estimate only; not measured",
                       "godot_evidence": "docs/evidence/j57-alpine-theme-20261204.md",
                       "release_approval": "not claimed"},
            "limitations": ["Numerical seam checks do not establish audible continuity or musical quality.",
                            "Four-view balance is an authoring estimate, not an actual mix measurement.",
                            "No compressed runtime encoding, seeking or decoder cost has been measured.",
                            "Provenance and provider terms require coordinator review before release."],
        }
        manifest["manifest_content_sha256"] = sha(synth.canonical(manifest))
        MANIFEST.write_bytes(synth.canonical(manifest))
        print(json.dumps({"status": "pass", "wav_sha256": sha(data), "lufs": measured["integrated_lufs"],
                          "true_peak_dbtp": measured["true_peak_dbtp"], "events": score["note_event_count"]}, indent=2))
        return 0
    except Exception as error:
        print(f"alpine_candidate: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
