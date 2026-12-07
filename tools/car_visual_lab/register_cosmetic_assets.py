#!/usr/bin/env python3
"""Register or verify the preparatory cosmetic-part asset family."""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

CAR_SPECS = (
    ("comet", "car.comet_starter_visual"),
    ("slidewinder", "car.slidewinder_starter_visual"),
    ("sparrow", "car.sparrow_starter_visual"),
    ("trailbox", "car.trailbox_visual"),
    ("longshot", "car.longshot_visual"),
    ("meridian", "car.meridian_visual"),
    ("rook", "car.rook_visual"),
    ("sandhammer", "car.sandhammer_visual"),
    ("prism", "car.prism_visual"),
    ("vortex", "car.vortex_visual"),
    ("arrowhead", "car.arrowhead_visual"),
    ("thunderbrick", "car.thunderbrick_visual"),
)
PREFIX = "car.cosmetic_prep."
FAMILY_ID = "car.cosmetic_prep_family"
EVIDENCE = "docs/evidence/cosmetic-part-prep-integration-90ee1ae.md"
REGENERATE = "tools/car_visual_lab/run_cosmetic_acceptance.sh --godot /path/to/pinned/Godot"
# Owner decision of 2026-12-07: release inclusion on the owner's approval, not
# on a review (tools/asset_manifest/README.md, review.release_basis).
OWNER_RECORD = "docs/evidence/owner-decisions-20261207.md"


def digest(path: Path) -> str:
    return "sha256:" + hashlib.sha256(path.read_bytes()).hexdigest()


def canonical(value: object) -> bytes:
    return (json.dumps(value, indent=2) + "\n").encode("utf-8")


def authoring() -> dict:
    return {
        "task": "roadstorm-release-resume-assets",
        "prompt_ref": EVIDENCE,
        "agent": "opencode-main-session",
        "provider": "opencode-stepfun",
        "model": "stepfun-ai-step-plan/step-5-preview",
        "date": "2026-12-04",
        "route": "opencode",
    }


def limitations() -> list[str]:
    return [
        "Preparatory geometry only; no M5.9 or M7.8 acceptance is claimed.",
        "Existing car visuals remain development candidates; these outputs do not approve or replace them.",
        "Production impact publication, an authoritative cosmetic consumer, presentation direction, pooled debris/sparks, reset integration and four-view performance remain prerequisites.",
        "New bumper shells, wing-blade-only detachment and LOD2 simplifications require visual approval.",
        "Impact regions are conservative local bounds, not calibrated contact regions.",
        "The opencode-stepfun route is COMPATIBLE-WITH-CONDITIONS under the 2026-12-04 owner direction; account facts and final release-rights clearance remain unverified.",
        f"Release inclusion rests on the owner approval of 2026-12-07 ({OWNER_RECORD}), not on a review: review.status stays pending, and the listening, visual or play reviews recorded here as not done remain not done.",
    ]


def review(technical: str) -> dict:
    return {
        "status": "pending",
        "reviewer": "unknown",
        "technical_check": technical,
        "perceptual_review": "Software proof sheets only; independent windowed visual approval remains open.",
        "limitations": limitations(),
        "release_inclusion": True,
        "release_basis": {
            "kind": "owner_approval",
            "date": "2026-12-07",
            "record": OWNER_RECORD,
            "statement": "Anything an LLM made is fine to use.",
            "scope": "The owner approves use and release inclusion of project assets made by LLMs or by LLM-written generators. This is not a listening, visual or play review.",
        },
    }


def rights() -> dict:
    return {
        "license_spdx": "CC0-1.0",
        "rights_holder_record": "provenance/OWNER_AUTHORITY.md",
        "rights_basis": "Original project-authored recipes and deterministic mesh/material output. No external creative inputs. Intended CC0-1.0 dedication; generator code remains under the repository Unlicense.",
        "service_terms_ref": "not_applicable",
    }


def generation(recipe_path: str) -> dict:
    return {
        "generator": "tools/car_visual_lab/cosmetic_parts.py",
        "generator_version": "0.2.0",
        "recipe_path": recipe_path,
        "seed": 0,
        "input_asset_ids": [],
        "regeneration_command": REGENERATE,
        "tool_versions": {"python": "3.15.2 standard library", "godot": "4.7.2.stable.official.ed1daf0bf"},
    }


def build_entries(repo_root: Path) -> list[dict]:
    cosmetic_root = repo_root / "assets/cars/cosmetic_prep"
    family = json.loads((cosmetic_root / "manifest.json").read_text(encoding="utf-8"))
    entries = []
    for slug, upstream_id in CAR_SPECS:
        car = next(car for car in family["cars"] if Path(car["visual_recipe"]["path"]).parent.name == slug)
        output_dir = cosmetic_root / slug
        output_paths = [f"assets/cars/cosmetic_prep/{slug}/visual_recipe.json", f"assets/cars/cosmetic_prep/{slug}/{slug}.mtl"]
        for lod in car["lods"]:
            output_paths.append(f"assets/cars/cosmetic_prep/{lod['body_path']}")
            output_paths.extend(f"assets/cars/cosmetic_prep/{part['path']}" for part in lod["parts"])
        record_generation = generation(car["visual_recipe"]["path"])
        record_generation["input_asset_ids"] = [upstream_id]
        entries.append({
            "id": f"{PREFIX}{slug}",
            "display_name": f"{car['display_name']} cosmetic-part preparation",
            "category": "cosmetic_car_part_prep",
            "origin": "llm_script_generated",
            "authoring": authoring(),
            "identity": {
                "source_paths": [car["visual_recipe"]["path"], car["handling_recipe"]["path"]],
                "output_paths": output_paths,
                "schema": family["schema_version"],
                "revision": "0.2.0",
            },
            "hashes": {path: digest(repo_root / path) for path in output_paths},
            "generation": record_generation,
            "reproducibility_class": "canonical_deterministic",
            "technical": {
                "output_count": len(output_paths),
                "mesh_count": sum(1 + len(lod["parts"]) for lod in car["lods"]),
                "part_slots": car["part_slots"],
                "assembly_triangles_by_lod": [lod["assembly"]["triangle_count"] for lod in car["lods"]],
                "published_triangle_ranges": {"0": [1500, 3000], "1": [600, 1000], "2": [150, 300]},
                "max_detached_part_triangles": max(part["triangle_count"] for lod in car["lods"] for part in lod["parts"]),
                "detached_triangle_limit": 200,
                "coordinate_frame": car["coordinate_frame"],
                "evidence": EVIDENCE,
            },
            "rights": rights(),
            "review": review(f"Generator v2 and pinned-Godot import checks recorded in {EVIDENCE}."),
            "lineage": {
                "upstream_inputs": [{"asset_id": upstream_id, "path": car["visual_recipe"]["path"], "license": "CC0-1.0", "evidence": "provenance/OWNER_AUTHORITY.md"}],
                "modifications": ["Partitioned the convex wing blade from the existing visual; retained lamps and wing supports on the body; added closed bumper shells and per-LOD attachment records."],
                "superseded_outputs": [],
                "depends_on": [upstream_id],
            },
        })
    all_outputs = [path for entry in entries for path in entry["identity"]["output_paths"]]
    all_outputs.append("assets/cars/cosmetic_prep/manifest.json")
    family_generation = generation("assets/cars/starter/manifest.json")
    family_generation["input_asset_ids"] = [upstream for _, upstream in CAR_SPECS]
    entries.append({
        "id": FAMILY_ID,
        "display_name": "Cosmetic-part preparation family manifest",
        "category": "cosmetic_part_prep_manifest",
        "origin": "llm_script_generated",
        "authoring": authoring(),
        "identity": {
            "source_paths": [f"assets/cars/starter/{slug}/visual_recipe.json" for slug, _ in CAR_SPECS],
            "output_paths": ["assets/cars/cosmetic_prep/manifest.json"],
            "schema": family["schema_version"],
            "revision": "0.2.0",
        },
        "hashes": {"assets/cars/cosmetic_prep/manifest.json": digest(cosmetic_root / "manifest.json")},
        "generation": family_generation,
        "reproducibility_class": "canonical_deterministic",
        "technical": {"registered_output_count": len(all_outputs), "mesh_count": 114, "car_count": 12, "lod_count": 36, "evidence": EVIDENCE},
        "rights": rights(),
        "review": review(f"Family output/hash inventory recorded in {EVIDENCE}."),
        "lineage": {
            "upstream_inputs": [{"asset_id": upstream, "path": f"assets/cars/starter/{slug}/visual_recipe.json", "license": "CC0-1.0", "evidence": "provenance/OWNER_AUTHORITY.md"} for slug, upstream in CAR_SPECS],
            "modifications": ["Added the v2 output-root-relative cosmetic-part manifest and deterministic acceptance entry."],
            "superseded_outputs": [],
            "depends_on": [upstream for _, upstream in CAR_SPECS],
        },
    })
    if len(all_outputs) != 139 or len(set(all_outputs)) != 139:
        raise ValueError("cosmetic output inventory must contain exactly 139 unique paths")
    return entries


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--write", action="store_true")
    mode.add_argument("--check", action="store_true")
    args = parser.parse_args()
    root = args.repo_root.resolve()
    manifest_path = root / "assets/manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    expected = build_entries(root)
    current = [entry for entry in manifest["assets"] if entry["id"].startswith(PREFIX) or entry["id"] == FAMILY_ID]
    if args.write:
        manifest["assets"] = [entry for entry in manifest["assets"] if entry not in current] + expected
        manifest_path.write_bytes(canonical(manifest))
        print(f"Registered {len(expected)} entries covering 139 outputs")
        return 0
    if current != expected:
        print("cosmetic asset records differ from generated inventory", file=sys.stderr)
        return 1
    print("Cosmetic asset records match 13 entries and 139 outputs")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
