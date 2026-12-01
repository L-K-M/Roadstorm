#!/usr/bin/env python3
"""Require PPO actor transfer to refuse a shape-corrupted BC checkpoint."""
from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from pathlib import Path

import ppo_pilot


def main() -> int:
    source = Path(__file__).with_name("artifacts") / "actor.json"
    model = json.loads(source.read_text())
    first = model["tensors"][0]
    if first["name"] != "layers.0.weight":
        raise RuntimeError("probe anchor changed")
    first["values"].pop()  # 2048 -> 2047, same JSON list structure but wrong shape
    first["shape"][1] -= 1
    canonical = json.dumps(model["tensors"], sort_keys=True, separators=(",", ":"), allow_nan=False).encode()
    import hashlib
    model["checksum"] = hashlib.sha256(canonical).hexdigest()
    with tempfile.TemporaryDirectory(prefix="ppo-transfer-", dir=Path(__file__).resolve().parents[2] / "work") as temporary:
        corrupted = Path(temporary) / "actor.json"
        corrupted.write_text(json.dumps(model))
        result = subprocess.run([sys.executable, str(Path(__file__).with_name("ppo_pilot.py")),
                                 "--bc-actor", str(corrupted), "--validate-transfer-only"],
                                text=True, capture_output=True)
    expected = result.returncode == 75 and "PPO_TRANSFER_REFUSED:" in result.stderr and "shape mismatch" in result.stderr
    if not expected:
        print(f"FAIL: expected shape refusal, got rc={result.returncode}: {result.stderr}", file=sys.stderr)
        return 1
    print("PASS: shape-corrupted BC actor refused with rc=75, PPO_TRANSFER_REFUSED, shape mismatch")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
