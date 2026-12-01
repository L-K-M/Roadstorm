#!/usr/bin/env python3
"""Record the resolved, isolated development stack without claiming OI-06 closure."""
from __future__ import annotations

import argparse
import hashlib
import importlib.metadata
import json
import platform
import sys
from pathlib import Path
from urllib.request import urlopen

from packaging.tags import sys_tags


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    supported = {str(tag): rank for rank, tag in enumerate(sys_tags())}
    records = []
    for dist in sorted(importlib.metadata.distributions(), key=lambda d: d.metadata["Name"].lower()):
        name, version = dist.metadata["Name"], dist.version
        wheel_metadata = dist.read_text("WHEEL") or ""
        tags = [line.split(": ", 1)[1] for line in wheel_metadata.splitlines() if line.startswith("Tag: ")]
        candidates = []
        with urlopen(f"https://pypi.org/pypi/{name}/{version}/json", timeout=30) as response:
            metadata = json.load(response)
        for item in metadata["urls"]:
            if item["packagetype"] == "sdist":
                compatible = len(metadata["urls"]) == 1
            else:
                parts = item["filename"].removesuffix(".whl").split("-")
                compatible = len(parts) >= 5 and any(tag in supported for tag in "-".join(parts[-3:]).split("."))
            if compatible:
                rank = min(supported[tag] for tag in "-".join(parts[-3:]).split(".") if tag in supported) if item["packagetype"] != "sdist" else len(supported)
                candidates.append(({"filename": item["filename"], "url": item["url"],
                                    "sha256": item["digests"]["sha256"]}, rank))
        if not candidates:
            raise RuntimeError(f"No compatible artifact for {name} {version}")
        artifact, rank = min(candidates, key=lambda item: item[1])
        license_files = []
        for file in dist.files or []:
            lowered = str(file).lower()
            if "license" in lowered or "copying" in lowered or "notice" in lowered:
                path = Path(dist.locate_file(file))
                if path.is_file():
                    license_files.append({"path": str(file), "sha256": sha256(path)})
        records.append({
            "name": name, "version": version, "artifact": artifact,
            "wheel_tags": tags,
            "license": dist.metadata.get("License-Expression") or dist.metadata.get("License") or "see bundled license files",
            "license_files": license_files,
            "project_urls": dist.metadata.get_all("Project-URL") or [],
            "requires": dist.requires or [],
        })
    result = {
        "schema": "roadstorm.learning_pilot.environment.v1",
        "status": "resolved_development_only_oi06_partial_not_closed",
        "python": sys.version,
        "python_executable": sys.executable,
        "platform": platform.platform(),
        "machine": platform.machine(),
        "processor": platform.processor(),
        "index": "https://pypi.org/simple",
        "artifact_verification": "SHA-256 values from official PyPI JSON; uv installed with --require-hashes. Publisher signatures not verified.",
        "notice_review": "License expressions and bundled license/notice file hashes recorded. Texts remain in this private venv.",
        "oi06_remaining": ["publisher signatures where available", "Gymnasium checker and bounded SB3/PPO smoke", "three-seed production-training preregistration"],
        "packages": records,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n")
    print(f"Recorded {len(records)} resolved packages: {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
