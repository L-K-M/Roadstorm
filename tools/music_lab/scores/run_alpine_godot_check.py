#!/usr/bin/env python3
"""Bounded isolated pinned-Godot Alpine import/playback evidence. No Git."""
import hashlib
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
WORK = ROOT / "work/alpine-candidate-godot"
REPORT = ROOT / "work/music-lab/alpine-godot.json"
PIN = "4.7.2.stable.official.ed1daf0bf"
GODOT = os.environ.get("ROADSTORM_GODOT") or shutil.which("godot") or "godot"


def run(args: list[str], env: dict, timeout: int = 90) -> subprocess.CompletedProcess:
    try:
        result = subprocess.run(args, cwd=WORK, env=env, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired as error:
        raise RuntimeError(f"timeout: {args}\nstdout={error.stdout}\nstderr={error.stderr}") from error
    if result.returncode:
        raise RuntimeError(f"{args}: {result.returncode}\n{result.stdout}\n{result.stderr}")
    return result


def main() -> None:
    if WORK.exists():
        raise SystemExit("refusing to reuse existing scratch directory")
    WORK.mkdir(parents=True)
    try:
        (WORK / "assets/audio").mkdir(parents=True)
        (WORK / "tools/music_lab/scores").mkdir(parents=True)
        (WORK / "project.godot").write_text(
            '[application]\nconfig/name="Alpine Candidate Lab"\n'
            '[audio]\ndriver/enable_input=false\n'
            '[importer_defaults]\nwav={"compress/mode": 0, "edit/loop_mode": 2, '
            '"edit/loop_begin": 0, "edit/loop_end": 2880000}\n'
        )
        name = "alpine_theme_candidate.wav"
        shutil.copy2(ROOT / "assets/audio" / name, WORK / "assets/audio" / name)
        script = ROOT / "tools/music_lab/scores/verify_alpine_godot.gd"
        shutil.copy2(script, WORK / "tools/music_lab/scores/verify_alpine_godot.gd")
        env = dict(os.environ)
        env.update({"HOME": str(WORK / "home"), "XDG_CACHE_HOME": str(WORK / "cache"), "XDG_CONFIG_HOME": str(WORK / "config"),
                    "XDG_DATA_HOME": str(WORK / "data"), "TMPDIR": str(WORK / "tmp")})
        for key in ("home", "cache", "config", "data", "tmp"):
            (WORK / key).mkdir()
        version = run([GODOT, "--version"], env).stdout.strip()
        if PIN not in version:
            raise RuntimeError(f"wrong engine {version}")
        imported = run([GODOT, "--headless", "--path", str(WORK), "--import"], env)
        if re.search(r"^(ERROR|SCRIPT ERROR|FATAL):", imported.stderr, re.M):
            raise RuntimeError("import errors: " + imported.stderr)
        output = run([GODOT, "--headless", "--audio-driver", "Dummy", "--fixed-fps", "60",
                      "--path", str(WORK), "--script", "res://tools/music_lab/scores/verify_alpine_godot.gd"], env)
        line = next(line for line in output.stdout.splitlines() if line.startswith("ALPINE_GODOT_RESULT "))
        result = json.loads(line.split(" ", 1)[1])
        if result["failed"] or "CHECKS_TOTAL=13 CHECKS_FAILED=0" not in output.stdout:
            raise RuntimeError(output.stdout + output.stderr)
        report = {"engine_binary": GODOT, "engine_version": version, "pinned_version": PIN,
                  "import_settings": "isolated project importer defaults, PCM and full forward loop",
                  "source_wav_sha256": hashlib.sha256((ROOT / "assets/audio/alpine_theme_candidate.wav").read_bytes()).hexdigest(),
                  "validator_sha256": hashlib.sha256(script.read_bytes()).hexdigest(),
                  "result": result, "import_stderr": imported.stderr, "validator_stderr": output.stderr,
                  "warning": "Godot Dummy driver ObjectDB leak at process exit is known and non-fatal; no audible output was tested.",
                  "limits": ["lab-forced PCM import, not the runtime compressed setting",
                             "no audible seam, speaker playback, loop seeking, decoder cost or in-game/four-player mix"]}
        REPORT.parent.mkdir(parents=True, exist_ok=True)
        REPORT.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
        print(json.dumps({"status": "pass", "engine": version, "checks": result["checks"], "failed": result["failed"]}, indent=2))
    finally:
        if os.environ.get("ALPINE_KEEP_SCRATCH") != "1":
            shutil.rmtree(WORK)


if __name__ == "__main__":
    main()
