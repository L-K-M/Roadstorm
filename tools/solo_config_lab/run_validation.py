#!/usr/bin/env python3
"""Disposable pinned-Godot solo menu/race verification, no shared writes."""
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path
ROOT = Path(__file__).resolve().parents[2]
LAB = Path(__file__).resolve().parent
ENGINE = shutil.which(os.environ.get("ROADSTORM_GODOT", "godot"))
if not ENGINE:
    raise SystemExit("missing Godot")
(ROOT / "work" / "tmp").mkdir(parents=True, exist_ok=True)
run = Path(tempfile.mkdtemp(prefix="solo-config-", dir=str(ROOT / "work" / "tmp")))
try:
    stage = run / "stage"
    stage.mkdir()
    for name in ("src", "scenes", "assets", "content"):
        shutil.copytree(ROOT / name, stage / name)
    shutil.copy2(ROOT / "project.godot", stage / "project.godot")
    (stage / "tools" / "solo_config_lab").mkdir(parents=True)
    shutil.copy2(LAB / "validate_solo_config.gd", stage / "tools" / "solo_config_lab" / "validate_solo_config.gd")
    env = dict(os.environ, GODOT_SILENCE_ROOT_WARNING="1", LC_ALL="C")
    for key in ("HOME", "TMPDIR", "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME"):
        path = run / "env" / key.lower()
        path.mkdir(parents=True)
        env[key] = str(path)
    version = subprocess.run([ENGINE, "--version"], text=True, capture_output=True, check=True).stdout.strip()
    if "4.7.2.stable.official.ed1daf0bf" not in version:
        raise SystemExit("wrong Godot: " + version)
    for label, command in (
        ("import", [ENGINE, "--headless", "--editor", "--path", str(stage), "--import"]),
        ("validate", [ENGINE, "--headless", "--max-fps", "60", "--path", str(stage), "--script", "res://tools/solo_config_lab/validate_solo_config.gd"]),
    ):
        try:
            result = subprocess.run(command, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=420)
        except subprocess.TimeoutExpired as error:
            output = error.stdout or b""
            if isinstance(output, bytes):
                output = output.decode(errors="replace")
            print(f"[{label}] TIMEOUT\n{output}")
            raise SystemExit(1)
        print(f"[{label}] rc={result.returncode}\n{result.stdout}")
        bad = re.search(r"SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^USER ERROR:|^FATAL|leaked at exit", result.stdout, re.M)
        if result.returncode or bad:
            raise SystemExit(1)
        if label == "validate" and not re.search(r"CHECKS_TOTAL=[1-9]\d* CHECKS_FAILED=0", result.stdout):
            raise SystemExit(1)
    print("SOLO_CONFIG_PRIVATE_VALIDATION PASS")
finally:
    shutil.rmtree(run, ignore_errors=True)
