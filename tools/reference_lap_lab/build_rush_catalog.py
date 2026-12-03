#!/usr/bin/env python3
"""Build candidate event data from one complete measured course/car matrix."""

import argparse
from hashlib import sha256
import json
from pathlib import Path

from validate_calibration import validate


def build(matrix: Path, repo: Path) -> dict:
    courses = json.loads((repo / "content/courses/catalog.json").read_text())["entries"]
    cars = json.loads((repo / "content/cars/catalog.json").read_text())["entries"]
    archive_hash = (matrix / "source-sha.txt").read_text().strip()
    revision = (matrix / "source-revision.txt").read_text().strip()
    entries = {}
    for course in courses:
        for car in cars:
            course_id, car_id = course["course_id"], car["car_id"]
            raw = matrix / "results" / course_id / car_id / "measurements.json"
            errors = validate(raw, course_id, car_id)
            if errors:
                raise ValueError(f"{course_id}/{car_id}: {'; '.join(errors)}")
            measured = json.loads(raw.read_text())
            control = measured["attempts"][0]
            series = measured["series"][0]
            if (measured["source_sha"] != archive_hash
                or control["course_source_sha256"] != course["file_sha256"]
                or control["recipe_sha256"] != car["file_sha256"]):
                raise ValueError(f"{course_id}/{car_id}: measurement source or content changed")
            entries[f"{course_id}/{car_id}"] = {
                "revision": f"roadstorm.rush.development.{revision[:7]}",
                "provenance": f"Pinned stock control matrix {revision}; course/car attempt SHA-256 {sha256(raw.read_bytes()).hexdigest()}",
                "course_sha256": course["file_sha256"],
                "recipe_sha256": car["file_sha256"],
                "engine_revision": measured["engine"],
                "driver_revision": measured["policy"],
                "drift_phase_revision": measured.get("drift_phase_revision", 0),
                "sector_us": series["reference_sector_us"],
                "margins_us": {
                    "rookie": series["measured_rookie_mistake_margin_us"],
                    "racer": series["measured_rookie_mistake_margin_us"],
                    "expert": series["measured_expert_variation_us"],
                },
            }
    return {
        "schema": "roadstorm.arcade_rush_reference_catalog.v1",
        "status": "development",
        "source_revision": revision,
        "source_archive_sha256": archive_hash,
        "entries": entries,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("matrix", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    catalog = build(args.matrix, Path(__file__).resolve().parents[2])
    args.output.write_text(json.dumps(catalog, indent=2, sort_keys=True) + "\n")
    print(f"Arcade Rush timing entries written: {len(catalog['entries'])}")
