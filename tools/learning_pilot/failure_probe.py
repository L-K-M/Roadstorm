#!/usr/bin/env python3
"""Require the loader to reject a byte-corrupted corpus with its distinct error."""
from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


def main() -> int:
    root = Path(__file__).resolve().parents[2]
    source = root / "tools/demonstration_lab/classic_demonstrations.jsonl"
    marker = b'"action":[1.0,1.0,-1.0,-1.0]'
    if marker not in source.read_bytes():
        raise RuntimeError("Probe anchor is absent; update the probe explicitly")
    scratch = root / "work"
    scratch.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="bc-corruption-", dir=scratch) as temporary:
        corrupted = Path(temporary) / source.name
        corrupted.write_bytes(source.read_bytes().replace(marker, b'"action":[2.0,1.0,-1.0,-1.0]', 1))
        shutil.copyfile(source.with_suffix(source.suffix + ".meta.json"), corrupted.with_suffix(corrupted.suffix + ".meta.json"))
        result = subprocess.run([sys.executable, str(Path(__file__).with_name("pilot.py")),
                                 "--corpus", str(corrupted), "--validate-only"],
                                text=True, capture_output=True)
    expected = result.returncode == 74 and "BC_CORPUS_REFUSED:" in result.stderr and "SHA-256" in result.stderr
    if not expected:
        print(f"FAIL: expected distinctive refusal, got rc={result.returncode}: {result.stderr}", file=sys.stderr)
        return 1
    print("PASS: corrupted corpus refused with rc=74, BC_CORPUS_REFUSED, SHA-256 mismatch")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
