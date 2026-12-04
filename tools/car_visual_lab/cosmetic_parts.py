#!/usr/bin/env python3
"""Generate opt-in cosmetic-part candidates without changing intact car assets."""

from __future__ import annotations

import argparse
import json
import math
import os
import shutil
import sys
import tempfile
from collections import Counter
from pathlib import Path
from typing import Iterable

import generate as base

SCHEMA_VERSION = "roadstorm.cosmetic_part_prep.v2"
DETACHED_TRIANGLE_LIMIT = 200


class CosmeticGenerationError(Exception):
    pass


def read_bytes(path: Path) -> bytes:
    try:
        return path.read_bytes()
    except (OSError, UnicodeError) as exc:
        raise CosmeticGenerationError(f"cannot read {path}: {exc}") from exc


def read_text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8")
    except (OSError, UnicodeError) as exc:
        raise CosmeticGenerationError(f"cannot read {path}: {exc}") from exc


def sha256_file(path: Path) -> str:
    return base.sha256_bytes(read_bytes(path))


def face_key(face: tuple[int, int, int, str], mesh: base.MeshBuilder) -> tuple:
    a, b, c, material = face
    return (mesh.vertices[a], mesh.vertices[b], mesh.vertices[c], material)


def subtract_mesh(mesh: base.MeshBuilder, removed: base.MeshBuilder) -> base.MeshBuilder:
    remaining = Counter(face_key(face, mesh) for face in mesh.faces)
    extracted = Counter(face_key(face, removed) for face in removed.faces)
    for key, count in extracted.items():
        if remaining[key] < count:
            raise CosmeticGenerationError("requested triangle extraction exceeds source geometry")
        remaining[key] -= count
    result = base.MeshBuilder()
    for face in mesh.faces:
        key = face_key(face, mesh)
        if remaining[key] <= 0:
            continue
        a, b, c, material = face
        result.add_triangle(mesh.vertices[a], mesh.vertices[b], mesh.vertices[c], material)
        remaining[key] -= 1
    return result


def append_mesh(target: base.MeshBuilder, source: base.MeshBuilder) -> None:
    for a, b, c, material in source.faces:
        target.add_triangle(source.vertices[a], source.vertices[b], source.vertices[c], material)


def recentered(mesh: base.MeshBuilder, center: tuple[float, float, float]) -> base.MeshBuilder:
    result = base.MeshBuilder()
    for a, b, c, material in mesh.faces:
        points = []
        for index in (a, b, c):
            points.append(tuple(mesh.vertices[index][axis] - center[axis] for axis in range(3)))
        result.add_triangle(points[0], points[1], points[2], material)
    return result


def bumper_shell(recipe: dict, handling: dict, lod: int, side: str) -> base.MeshBuilder:
    dims = handling["dimensions"]
    length, width, height = dims["length_m"], dims["width_m"], dims["height_m"]
    style = recipe["style"]
    profile = style["body_sections"][0 if side == "front" else -1]
    half_width = width * float(style["body_width_ratio"]) * float(profile["half_width_ratio"]) * 0.5
    bottom = height * float(profile["bottom_ratio"])
    top = height * float(profile["top_ratio"])
    bevel = min((top - bottom) * 0.22, half_width * 0.12)
    outer = -length * 0.5 - 0.035 if side == "front" else length * 0.5 + 0.035
    inner = -length * 0.5 + 0.075 if side == "front" else length * 0.5 - 0.075
    if lod < 2:
        points = [
            (-half_width, bottom),
            (half_width, bottom),
            (half_width, top - bevel),
            (half_width - bevel, top),
            (-half_width + bevel, top),
            (-half_width, top - bevel),
        ]
        count = 6
    else:
        points = [(-half_width, bottom), (half_width, bottom), (0.0, top)]
        count = 3
    rings = [[(x, y, z) for x, y in points] for z in (outer, inner)]
    if side == "rear":
        rings = [list(reversed(ring)) for ring in rings]
    mesh = base.MeshBuilder()
    base.add_loft(mesh, rings, cap_material="body")
    if len(points) != count:
        raise CosmeticGenerationError("bumper perimeter allocation failed")
    return mesh


def wing_blade(recipe: dict, handling: dict) -> base.MeshBuilder:
    wing = recipe["style"].get("wing")
    if not wing or not wing.get("enabled", False):
        return base.MeshBuilder()
    dims = handling["dimensions"]
    thickness = dims["height_m"] * float(wing["thickness_ratio"])
    if thickness <= 0.0 or float(wing["width_ratio"]) <= 0.0 or float(wing["depth_ratio"]) <= 0.0:
        raise CosmeticGenerationError("wing blade dimensions must be positive")
    mesh = base.MeshBuilder()
    mesh.add_box((0.0, dims["height_m"] - thickness * 0.5, dims["length_m"] * float(wing["z_ratio"])), (dims["width_m"] * float(wing["width_ratio"]), thickness, dims["length_m"] * float(wing["depth_ratio"])), "body")
    return mesh


def lod2_wheel_trim(recipe: dict, handling: dict) -> base.MeshBuilder:
    dims = handling["dimensions"]
    wheels = recipe["style"]["wheels"]
    radius = dims["height_m"] * float(wheels["radius_ratio"])
    wheel_width = dims["width_m"] * float(wheels["width_ratio"])
    center_x = dims["width_m"] * 0.5 - wheel_width * 0.5
    generated = base.MeshBuilder()
    for side in (-1.0, 1.0):
        for axle in (-1.0, 1.0):
            base.add_wheel(generated, side * center_x, axle * dims["wheelbase_m"] * 0.5, radius, wheel_width, int(recipe["lod"]["2"]["wheel_segments"]), 2)
    trim = base.MeshBuilder()
    for face in generated.faces:
        a, b, c, material = face
        if material == "trim":
            trim.add_triangle(*(generated.vertices[index] for index in (a, b, c)), material)
    return trim


def assembly_counter(meshes: Iterable[base.MeshBuilder]) -> Counter:
    result: Counter = Counter()
    for mesh in meshes:
        result.update(face_key(face, mesh) for face in mesh.faces)
    return result


def canonical_geometry_hash(meshes: Iterable[base.MeshBuilder]) -> str:
    records = sorted(repr(key) for key in assembly_counter(meshes).elements())
    return base.sha256_bytes("\n".join(records).encode("utf-8"))


def material_counts(mesh: base.MeshBuilder) -> dict:
    return {name: count for name, count in mesh.material_triangles.items() if count}


def validate_assembly(meshes: list[base.MeshBuilder], expected: Counter, total_limit: tuple[int, int]) -> dict:
    actual = assembly_counter(meshes)
    if actual != expected:
        raise CosmeticGenerationError("part assembly triangle/material multiset differs from additive reference")
    count = sum(actual.values())
    low, high = total_limit
    if not low <= count <= high:
        raise CosmeticGenerationError(f"assembly triangle count {count} outside target {low}-{high}")
    counts_by_material: Counter = Counter()
    for mesh in meshes:
        counts_by_material.update(mesh.material_triangles)
    if sum(counts_by_material.values()) != count:
        raise CosmeticGenerationError("assembly material accounting mismatch")
    return {"triangle_count": count, "material_triangle_counts": {name: count for name, count in sorted(counts_by_material.items()) if count}}


def generate(output_root: Path, repo_root: Path) -> dict:
    output_root = validate_output_location(output_root, repo_root)
    output_root.parent.mkdir(parents=True, exist_ok=True)
    staging = Path(tempfile.mkdtemp(prefix=f".{output_root.name}.staging-", dir=output_root.parent))
    backup = None
    try:
        manifest = _generate_staging(staging, repo_root)
        validate_output(staging, repo_root)
        if output_root.exists():
            backup = Path(tempfile.mkdtemp(prefix=f".{output_root.name}.backup-", dir=output_root.parent))
            backup.rmdir()
            os.replace(output_root, backup)
        try:
            os.replace(staging, output_root)
        except OSError:
            if backup is not None and not output_root.exists():
                os.replace(backup, output_root)
                backup = None
            raise
        if backup is not None:
            shutil.rmtree(backup)
        return manifest
    except (base.GenerationError, CosmeticGenerationError, OSError, ValueError, TypeError, KeyError, IndexError) as exc:
        if staging.exists():
            shutil.rmtree(staging)
        if backup is not None and backup.exists() and not output_root.exists():
            os.replace(backup, output_root)
            backup = None
        if isinstance(exc, CosmeticGenerationError):
            raise
        raise CosmeticGenerationError(f"generation failed: {exc}") from exc


def validate_output_location(output_root: Path, repo_root: Path) -> Path:
    repo_root = repo_root.resolve()
    if output_root.is_symlink():
        raise CosmeticGenerationError("output root must not be a symlink")
    output_root = output_root.resolve()
    starter = (repo_root / "assets/cars/starter").resolve()
    if output_root == repo_root or output_root in repo_root.parents:
        raise CosmeticGenerationError("output root must not be the repository or its ancestor")
    if output_root == starter or output_root in starter.parents or starter in output_root.parents:
        raise CosmeticGenerationError("output root must not overlap assets/cars/starter")
    if output_root.exists() and not output_root.is_dir():
        raise CosmeticGenerationError("output root exists and is not a directory")
    return output_root


def _generate_staging(output_root: Path, repo_root: Path) -> dict:
    car_specs = (
        ("comet", Path("content/cars/starter/comet.json")),
        ("slidewinder", Path("content/cars/starter/slidewinder.json")),
        ("sparrow", Path("content/cars/starter/sparrow.json")),
        ("trailbox", Path("content/cars/rewards_a/trailbox.json")),
        ("longshot", Path("content/cars/rewards_a/longshot.json")),
        ("meridian", Path("content/cars/rewards_a/meridian.json")),
        ("rook", Path("content/cars/rewards_b/rook.json")),
        ("sandhammer", Path("content/cars/rewards_b/sandhammer.json")),
        ("prism", Path("content/cars/rewards_b/prism.json")),
        ("vortex", Path("content/cars/rewards_c/vortex.json")),
        ("arrowhead", Path("content/cars/rewards_c/arrowhead.json")),
        ("thunderbrick", Path("content/cars/rewards_c/thunderbrick.json")),
    )
    cars = []
    written = []
    for slug, handling_rel in car_specs:
        recipe_rel = Path("assets/cars/starter") / slug / "visual_recipe.json"
        recipe_path, handling_path = repo_root / recipe_rel, repo_root / handling_rel
        recipe, handling = base.read_json(recipe_path), base.read_json(handling_path)
        base.validate_recipe(recipe, handling, recipe_path, handling_rel)
        car_dir = output_root / slug
        car_dir.mkdir(parents=True, exist_ok=True)
        (car_dir / "visual_recipe.json").write_bytes(recipe_path.read_bytes())
        mtl_name = f"{slug}.mtl"
        (car_dir / mtl_name).write_text(base.mtl_text(recipe), encoding="utf-8")
        written.extend((car_dir / "visual_recipe.json", car_dir / mtl_name))
        lod_records = []
        parts_by_lod = {}
        for lod in range(3):
            intact = base.generate_mesh(recipe, handling, lod)
            intact_obj = base.obj_text(intact, f"{handling['display_name']}_LOD{lod}", mtl_name)
            intact_hash = base.sha256_bytes(intact_obj.encode("utf-8"))
            committed = repo_root / "assets/cars/starter" / slug / f"{slug}_lod{lod}.obj"
            if not committed.is_file():
                raise CosmeticGenerationError(f"intact source missing for {slug} LOD{lod}: {committed}")
            if sha256_file(committed) != intact_hash:
                raise CosmeticGenerationError(f"intact source changed for {slug} LOD{lod}: {committed}")
            blade = wing_blade(recipe, handling)
            lights = base.MeshBuilder()
            base.add_lights_and_trim(lights, recipe, handling["dimensions"], lod)
            lamp_trim = base.MeshBuilder()
            for face in lights.faces:
                a, b, c, material = face
                if material == "trim":
                    lamp_trim.add_triangle(*(lights.vertices[index] for index in (a, b, c)), material)
            body = subtract_mesh(intact, blade)
            if lod == 2:
                body = subtract_mesh(body, lamp_trim)
            wheel_trim = lod2_wheel_trim(recipe, handling) if lod == 2 else base.MeshBuilder()
            body = subtract_mesh(body, wheel_trim)
            body_path = car_dir / f"{slug}_body_lod{lod}.obj"
            body_path.write_text(base.obj_text(body, f"{handling['display_name']}_Body_LOD{lod}", mtl_name), encoding="utf-8")
            written.append(body_path)
            parts = []
            part_meshes = [body]
            for slot, side in (("front_bumper", "front"), ("rear_bumper", "rear")):
                part = bumper_shell(recipe, handling, lod, side)
                bounds = part.bounds()
                pivot = tuple((bounds["min"][axis] + bounds["max"][axis]) * 0.5 for axis in range(3))
                local = recentered(part, pivot)
                local_path = car_dir / f"{slug}_{slot}_lod{lod}.obj"
                local_path.write_text(base.obj_text(local, f"{handling['display_name']}_{slot}_LOD{lod}", mtl_name), encoding="utf-8")
                written.append(local_path)
                parts.append({
                    "part_id": f"{handling['car_id']}.{slot}",
                    "slot": slot,
                    "path": (Path(slug) / local_path.name).as_posix(),
                    "sha256": sha256_file(local_path),
                    "triangle_count": local.triangle_count,
                    "material_triangle_counts": material_counts(local),
                    "local_bounds": local.bounds(),
                    "impact_region_local": local.bounds(),
                    "attachment": {"translation_m": list(pivot), "rotation_degrees": [0.0, 0.0, 0.0], "scale": [1.0, 1.0, 1.0]},
                    "mounting_surface": "closed_rear_cap" if side == "front" else "closed_front_cap",
                    "loose_offset_m": [0.0, 0.0, -0.012 if side == "front" else 0.012],
                    "debris_mesh": (Path(slug) / f"{slug}_{slot}_lod0.obj").as_posix(),
                    "release_inclusion": False,
                })
                part_meshes.append(part)
            if blade.triangle_count:
                bounds = blade.bounds()
                pivot = tuple((bounds["min"][axis] + bounds["max"][axis]) * 0.5 for axis in range(3))
                local = recentered(blade, pivot)
                local_path = car_dir / f"{slug}_rear_wing_lod{lod}.obj"
                local_path.write_text(base.obj_text(local, f"{handling['display_name']}_RearWing_LOD{lod}", mtl_name), encoding="utf-8")
                written.append(local_path)
                parts.append({
                    "part_id": f"{handling['car_id']}.rear_wing",
                    "slot": "rear_wing",
                    "path": (Path(slug) / local_path.name).as_posix(),
                    "sha256": sha256_file(local_path),
                    "triangle_count": local.triangle_count,
                    "material_triangle_counts": material_counts(local),
                    "local_bounds": local.bounds(),
                    "impact_region_local": local.bounds(),
                    "attachment": {"translation_m": list(pivot), "rotation_degrees": [0.0, 0.0, 0.0], "scale": [1.0, 1.0, 1.0]},
                    "mounting_surface": "body_retained_closed_supports",
                    "loose_offset_m": [0.0, 0.006, 0.0],
                    "debris_mesh": (Path(slug) / f"{slug}_rear_wing_lod0.obj").as_posix(),
                    "release_inclusion": False,
                })
                part_meshes.append(blade)
            additive = base.MeshBuilder()
            for mesh in part_meshes:
                append_mesh(additive, mesh)
            shell_count = sum(bumper_shell(recipe, handling, lod, side).triangle_count for side in ("front", "rear"))
            expected = assembly_counter([intact])
            expected.update(assembly_counter(bumper_shell(recipe, handling, lod, side) for side in ("front", "rear")))
            if lod == 2:
                expected.subtract(assembly_counter([lamp_trim, wheel_trim]))
            if assembly_counter(part_meshes) != expected:
                raise CosmeticGenerationError(f"additive reconstruction failed for {slug} LOD{lod}")
            proof = validate_assembly(part_meshes, expected, base.TARGETS[lod])
            if shell_count != sum(bumper_shell(recipe, handling, lod, side).triangle_count for side in ("front", "rear")):
                raise CosmeticGenerationError("unstable bumper shell generation")
            if any(part["triangle_count"] > DETACHED_TRIANGLE_LIMIT for part in parts):
                raise CosmeticGenerationError("detached part exceeds triangle limit")
            previous = lod_records[-1]["assembly"]["triangle_count"] if lod_records else None
            if previous is not None and previous <= proof["triangle_count"]:
                raise CosmeticGenerationError(f"non-monotonic assembly LODs for {slug}")
            lod_records.append({
                "lod": lod,
                "body_path": (Path(slug) / body_path.name).as_posix(),
                "body_sha256": sha256_file(body_path),
                "intact_reference_path": str(Path("assets/cars/starter") / slug / f"{slug}_lod{lod}.obj"),
                "intact_reference_sha256": intact_hash,
                "intact_triangle_count": intact.triangle_count,
                "new_shell_triangle_count": shell_count,
                "assembly": proof,
                "published_target_triangle_range": list(base.TARGETS[lod]),
                "lod2_simplifications": {"lamp_triangles_omitted": lamp_trim.triangle_count if lod == 2 else 0, "wheel_hub_triangles_omitted": wheel_trim.triangle_count},
                "assembly_geometry_sha256": canonical_geometry_hash(part_meshes),
                "parts": parts,
            })
            parts_by_lod[lod] = {part["slot"]: part for part in parts}
        expected_slots = ["front_bumper", "rear_bumper"]
        if recipe["style"].get("wing", {}).get("enabled", False):
            expected_slots.append("rear_wing")
        for lod in range(3):
            if list(parts_by_lod[lod]) != expected_slots:
                raise CosmeticGenerationError(f"inconsistent part slots for {slug} LOD{lod}")
        cars.append({
            "asset_id": handling["car_id"],
            "display_name": handling["display_name"],
            "handling_recipe": {"path": str(handling_rel), "sha256": sha256_file(handling_path)},
            "visual_recipe": {"path": str(recipe_rel), "sha256": sha256_file(recipe_path)},
            "coordinate_frame": recipe["coordinate_frame"],
            "part_slots": expected_slots,
            "lods": lod_records,
            "status": "preparatory_geometry_candidate",
            "release_inclusion": False,
        })
    manifest = {
        "schema_version": SCHEMA_VERSION,
        "generator": {
            "name": "roadstorm_cosmetic_part_prep_generator",
            "version": "0.2.0",
            "path": "tools/car_visual_lab/cosmetic_parts.py",
            "sha256": sha256_file(Path(__file__).resolve()),
            "base_generator_sha256": sha256_file(Path(base.__file__).resolve()),
            "command": "python3 tools/car_visual_lab/cosmetic_parts.py --repo-root . --output assets/cars/cosmetic_prep",
        },
        "input_revision": "1265fc598d7e331a67cd2f1abf19f71b678456f8",
        "input_revision_verification": "declared_source_export_revision_not_git_verified",
        "path_base": "output_root",
        "origin": "llm_script_generated",
        "provenance": {
            "external_creative_inputs": [],
            "rights": "CC0-1.0 original recipes/meshes; Unlicense generator code",
            "authoring_route": "StepFun 5 Preview, release-resume-assets bounded preparation task",
            "task_id": "roadstorm-release-resume-assets",
        },
        "review": {"technical": "see validation.json and result.md", "visual": "software_proof_only_pending_review", "release_inclusion": False},
        "reconstruction_contract": {
            "intact_reference": "unchanged existing monolithic OBJ",
            "additive_reference": "intact triangle/material multiset plus two new closed bumper shells",
            "wing_and_end_lamps": "only the convex wing blade transfers; lamps and wing supports stay on the body; LOD2 omits lamps and wheel-hub trim and uses triangular-prism shells to preserve the published ranges",
            "attachment_round_trip": "local vertices plus attachment translation equal emitted source-space part vertices",
            "damage_lods": "matching attached-part LOD0/LOD1/LOD2; debris uses attached LOD0, no deformed damage mesh",
        },
        "limitations": [
            "No impact-event consumption, presentation director, debris physics, runtime nodes or gameplay integration.",
            "New bumper shells require visual approval; they are not present in the intact reference cars.",
            "Detachable parts are single convex components; lamps and wing supports remain on the body. No arbitrary-mesh triangle-intersection proof is claimed.",
            "Impact regions are conservative local part bounds, not calibrated physical contact regions.",
            "Software proofs are not engine screenshots, dynamic LOD tests, performance evidence or visual approval.",
            "No simulation or handling source is modified; M5.9 and M7.8 remain open.",
        ],
        "cars": cars,
    }
    output_root.mkdir(parents=True, exist_ok=True)
    manifest_path = output_root / "manifest.json"
    manifest_path.write_bytes(base.canonical_json(manifest))
    written.append(manifest_path)
    return manifest


def read_obj(path: Path) -> dict:
    vertices = []
    normals = []
    faces = []
    material = None
    material_names = set()
    for line_number, line in enumerate(read_text(path).splitlines(), 1):
        fields = line.split()
        if not fields:
            continue
        if fields[0] == "v":
            if len(fields) != 4:
                raise CosmeticGenerationError(f"invalid vertex field count {path}:{line_number}")
            try:
                point = tuple(float(value) for value in fields[1:])
            except ValueError as exc:
                raise CosmeticGenerationError(f"invalid vertex number {path}:{line_number}") from exc
            if not all(math.isfinite(value) for value in point):
                raise CosmeticGenerationError(f"nonfinite vertex {path}:{line_number}")
            vertices.append(point)
        elif fields[0] == "vn":
            if len(fields) != 4:
                raise CosmeticGenerationError(f"invalid normal field count {path}:{line_number}")
            try:
                normal = tuple(float(value) for value in fields[1:])
            except ValueError as exc:
                raise CosmeticGenerationError(f"invalid normal number {path}:{line_number}") from exc
            if not all(math.isfinite(value) for value in normal) or abs(sum(value * value for value in normal) - 1.0) > 1e-6:
                raise CosmeticGenerationError(f"invalid unit normal {path}:{line_number}")
            normals.append(normal)
        elif fields[0] == "usemtl":
            if len(fields) != 2:
                raise CosmeticGenerationError(f"invalid material field count {path}:{line_number}")
            material = fields[1]
            material_names.add(material)
        elif fields[0] == "f":
            if material is None or len(fields) != 4:
                raise CosmeticGenerationError(f"invalid face {path}:{line_number}")
            indices = []
            normal_indices = []
            for field in fields[1:]:
                parts = field.split("//")
                if len(parts) != 2 or not parts[0].isascii() or not parts[1].isascii() or not parts[0].isdigit() or not parts[1].isdigit():
                    raise CosmeticGenerationError(f"invalid face index {path}:{line_number}")
                try:
                    index = int(parts[0]) - 1
                    normal_index = int(parts[1]) - 1
                except ValueError as exc:
                    raise CosmeticGenerationError(f"invalid face index {path}:{line_number}") from exc
                if not 0 <= index < len(vertices) or not 0 <= normal_index < len(normals):
                    raise CosmeticGenerationError(f"face index out of range {path}:{line_number}")
                indices.append(index)
                normal_indices.append(normal_index)
            points = tuple(vertices[index] for index in indices)
            ab = tuple(points[1][axis] - points[0][axis] for axis in range(3))
            ac = tuple(points[2][axis] - points[0][axis] for axis in range(3))
            cross = (ab[1] * ac[2] - ab[2] * ac[1], ab[2] * ac[0] - ab[0] * ac[2], ab[0] * ac[1] - ab[1] * ac[0])
            cross_length = math.sqrt(sum(value * value for value in cross))
            if cross_length <= 1e-10:
                raise CosmeticGenerationError(f"degenerate face {path}:{line_number}")
            geometric_normal = tuple(value / cross_length for value in cross)
            for normal_index in normal_indices:
                alignment = sum(geometric_normal[axis] * normals[normal_index][axis] for axis in range(3))
                if alignment < 1.0 - 1e-6:
                    raise CosmeticGenerationError(f"normal/winding mismatch {path}:{line_number}")
            faces.append((points, material))
    if not vertices or not faces:
        raise CosmeticGenerationError(f"empty OBJ {path}")
    return {"vertices": vertices, "normals": normals, "faces": faces, "materials": material_names}


def parsed_geometry(mesh: dict) -> Counter:
    return Counter((points, material) for points, material in mesh["faces"])


def mesh_geometry(mesh: base.MeshBuilder) -> Counter:
    return Counter((tuple(mesh.vertices[index] for index in face[:3]), face[3]) for face in mesh.faces)


def parsed_bounds(mesh: dict) -> dict:
    xs, ys, zs = zip(*mesh["vertices"])
    return {"min": [min(xs), min(ys), min(zs)], "max": [max(xs), max(ys), max(zs)], "size": [max(xs) - min(xs), max(ys) - min(ys), max(zs) - min(zs)]}


def geometry_matches(actual: Counter, expected: Counter, tolerance: float = 1e-5) -> bool:
    if any(count < 0 for count in actual.values()) or any(count < 0 for count in expected.values()):
        return False
    if sum(actual.values()) != sum(expected.values()):
        return False
    cell = tolerance * 10.0
    buckets: dict = {}
    for key, count in actual.items():
        if count <= 0:
            continue
        points, material = key
        origin = tuple(math.floor(value / cell) for value in points[0])
        for _ in range(count):
            buckets.setdefault((material, origin), []).append(key)
    for key, count in expected.items():
        if count <= 0:
            continue
        points, material = key
        origin = tuple(math.floor(value / cell) for value in points[0])
        for _ in range(count):
            matched = False
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    for dz in (-1, 0, 1):
                        bucket = buckets.get((material, (origin[0] + dx, origin[1] + dy, origin[2] + dz)), [])
                        for index, candidate in enumerate(bucket):
                            candidate_points = candidate[0]
                            if all(abs(candidate_points[point][axis] - points[point][axis]) <= tolerance for point in range(3) for axis in range(3)):
                                bucket.pop(index)
                                matched = True
                                break
                        if matched:
                            break
                    if matched:
                        break
                if matched:
                    break
            if not matched:
                return False
    return True


def assert_bounds_equal(actual: dict, expected: dict, label: str) -> None:
    for group in ("min", "max", "size"):
        for value, target in zip(actual[group], expected[group]):
            if abs(value - target) > 1e-5:
                raise CosmeticGenerationError(f"{label} bounds mismatch: {actual} != {expected}")


def coordinate_welded_manifold(mesh: dict) -> bool:
    vertex_ids = {}
    triangles = []
    links: dict = {}
    directed_edges = Counter()
    for points, _ in mesh["faces"]:
        ids = []
        for point in points:
            if point not in vertex_ids:
                vertex_ids[point] = len(vertex_ids)
            ids.append(vertex_ids[point])
        triangles.append(tuple(ids))
        for corner in range(3):
            vertex = ids[corner]
            left, right = ids[(corner + 1) % 3], ids[(corner + 2) % 3]
            directed_edges[(vertex, left)] += 1
            links.setdefault(vertex, {}).setdefault(left, set()).add(right)
            links[vertex].setdefault(right, set()).add(left)
    if not triangles or any(count != 1 for count in directed_edges.values()):
        return False
    for (start, end), count in directed_edges.items():
        if count != 1 or directed_edges[(end, start)] != 1:
            return False
    for link in links.values():
        if not link or any(len(neighbors) != 2 for neighbors in link.values()):
            return False
        start = next(iter(link))
        seen = {start}
        pending = [start]
        while pending:
            current = pending.pop()
            for neighbor in link[current]:
                if neighbor not in seen:
                    seen.add(neighbor)
                    pending.append(neighbor)
        if len(seen) != len(link):
            return False
    return True


def welded_component_count(mesh: dict) -> int:
    vertex_ids = {}
    triangles = []
    for points, _ in mesh["faces"]:
        ids = []
        for point in points:
            if point not in vertex_ids:
                vertex_ids[point] = len(vertex_ids)
            ids.append(vertex_ids[point])
        triangles.append(tuple(ids))
    if not triangles:
        return 0
    edge_faces: dict = {}
    for index, ids in enumerate(triangles):
        for start, end in ((0, 1), (1, 2), (2, 0)):
            edge_faces.setdefault(tuple(sorted((ids[start], ids[end]))), []).append(index)
    adjacency = [set() for _ in triangles]
    for incident in edge_faces.values():
        for left in incident:
            adjacency[left].update(right for right in incident if right != left)
    seen = set()
    components = 0
    for index in range(len(triangles)):
        if index in seen:
            continue
        components += 1
        pending = [index]
        seen.add(index)
        while pending:
            current = pending.pop()
            for neighbor in adjacency[current]:
                if neighbor not in seen:
                    seen.add(neighbor)
                    pending.append(neighbor)
    return components


def single_convex_component(mesh: dict) -> bool:
    if not coordinate_welded_manifold(mesh) or welded_component_count(mesh) != 1:
        return False
    vertices = mesh["vertices"]
    for points, _ in mesh["faces"]:
        a, b, c = points
        ab = tuple(b[axis] - a[axis] for axis in range(3))
        ac = tuple(c[axis] - a[axis] for axis in range(3))
        normal = (ab[1] * ac[2] - ab[2] * ac[1], ab[2] * ac[0] - ab[0] * ac[2], ab[0] * ac[1] - ab[1] * ac[0])
        length = math.sqrt(sum(value * value for value in normal))
        if length <= 1e-10:
            return False
        normal = tuple(value / length for value in normal)
        if any(sum(normal[axis] * (point[axis] - a[axis]) for axis in range(3)) > 1e-6 for point in vertices):
            return False
    return True


def output_path(output_root: Path, value: object) -> Path:
    if isinstance(value, Path):
        value = str(value)
    if not isinstance(value, str):
        raise CosmeticGenerationError("output path must be a string")
    relative = Path(value)
    if relative.is_absolute() or ".." in relative.parts or not relative.parts:
        raise CosmeticGenerationError(f"unsafe output-relative path: {value}")
    path = output_root / relative
    if path.is_symlink() or not path.is_file():
        raise CosmeticGenerationError(f"missing or non-regular output file: {value}")
    return path


def counter_geometry_hash(counter: Counter) -> str:
    records = sorted(repr((key[0][0], key[0][1], key[0][2], key[1])) if len(key) == 2 and len(key[0]) == 3 else repr(key) for key in counter.elements())
    return base.sha256_bytes("\n".join(records).encode("utf-8"))


def _validate_output(output_root: Path, repo_root: Path) -> dict:
    manifest_path = output_path(output_root, "manifest.json")
    manifest = base.read_json(manifest_path)
    if manifest.get("schema_version") != SCHEMA_VERSION or len(manifest.get("cars", [])) != 12:
        raise CosmeticGenerationError("unsupported cosmetic manifest")
    if manifest.get("path_base") != "output_root" or manifest.get("input_revision_verification") != "declared_source_export_revision_not_git_verified":
        raise CosmeticGenerationError("unsupported path or provenance declaration")
    if manifest.get("review", {}).get("release_inclusion") is not False:
        raise CosmeticGenerationError("release inclusion must remain false")
    if manifest["generator"]["sha256"] != sha256_file(Path(__file__).resolve()) or manifest["generator"]["base_generator_sha256"] != sha256_file(Path(base.__file__).resolve()):
        raise CosmeticGenerationError("generator hash mismatch")
    expected_files = {Path("manifest.json")}
    checks = 0
    published_overruns = []
    for car in manifest["cars"]:
        base.validate_recipe(base.read_json(repo_root / car["visual_recipe"]["path"]), base.read_json(repo_root / car["handling_recipe"]["path"]), repo_root / car["visual_recipe"]["path"], Path(car["handling_recipe"]["path"]))
        recipe = base.read_json(repo_root / car["visual_recipe"]["path"])
        handling = base.read_json(repo_root / car["handling_recipe"]["path"])
        if sha256_file(repo_root / car["visual_recipe"]["path"]) != car["visual_recipe"]["sha256"]:
            raise CosmeticGenerationError(f"recipe hash mismatch: {car['asset_id']}")
        if sha256_file(repo_root / car["handling_recipe"]["path"]) != car["handling_recipe"]["sha256"]:
            raise CosmeticGenerationError(f"handling hash mismatch: {car['asset_id']}")
        if car.get("status") != "preparatory_geometry_candidate" or car.get("release_inclusion") is not False:
            raise CosmeticGenerationError("car release status mismatch")
        slug = Path(car["visual_recipe"]["path"]).parent.name
        expected_files.update((Path(slug) / "visual_recipe.json", Path(slug) / f"{slug}.mtl"))
        if read_bytes(output_path(output_root, Path(slug) / "visual_recipe.json")) != read_bytes(repo_root / car["visual_recipe"]["path"]):
            raise CosmeticGenerationError("copied recipe bytes mismatch")
        mtl_path = output_path(output_root, Path(slug) / f"{slug}.mtl")
        if read_text(mtl_path) != base.mtl_text(recipe):
            raise CosmeticGenerationError("material file mismatch")
        mtl_materials = {line.split()[1] for line in read_text(mtl_path).splitlines() if line.startswith("newmtl ")}
        expected_slots = ["front_bumper", "rear_bumper"]
        if recipe["style"].get("wing", {}).get("enabled", False):
            expected_slots.append("rear_wing")
        if car["part_slots"] != expected_slots:
            raise CosmeticGenerationError(f"slot mismatch: {car['asset_id']}")
        previous = None
        for lod_record in car["lods"]:
            lod = lod_record["lod"]
            if lod_record["body_path"] != (Path(slug) / f"{slug}_body_lod{lod}.obj").as_posix():
                raise CosmeticGenerationError("body path mismatch")
            expected_files.add(Path(lod_record["body_path"]))
            body_path = output_path(output_root, lod_record["body_path"])
            body = read_obj(body_path)
            if body["materials"] - mtl_materials:
                raise CosmeticGenerationError("undefined body material")
            actual = parsed_geometry(body)
            intact_rel = Path("assets/cars/starter") / slug / f"{slug}_lod{lod}.obj"
            if lod_record["intact_reference_path"] != intact_rel.as_posix() or not (repo_root / intact_rel).is_file():
                raise CosmeticGenerationError("intact reference missing or mislabeled")
            intact = read_obj(repo_root / intact_rel)
            intact_hash = sha256_file(repo_root / intact_rel)
            if intact_hash != lod_record["intact_reference_sha256"] or lod_record["intact_triangle_count"] != len(intact["faces"]):
                raise CosmeticGenerationError("intact reference hash/count mismatch")
            if sha256_file(body_path) != lod_record["body_sha256"]:
                raise CosmeticGenerationError("body hash mismatch")
            expected = mesh_geometry(base.generate_mesh(recipe, handling, lod))
            lights = base.MeshBuilder()
            base.add_lights_and_trim(lights, recipe, handling["dimensions"], lod)
            wheel_trim = lod2_wheel_trim(recipe, handling) if lod == 2 else base.MeshBuilder()
            if lod == 2:
                expected.subtract(mesh_geometry(lights))
                expected.subtract(mesh_geometry(wheel_trim))
            shells = [bumper_shell(recipe, handling, lod, side) for side in ("front", "rear")]
            for shell in shells:
                expected.update(mesh_geometry(shell))
            if lod_record["new_shell_triangle_count"] != sum(shell.triangle_count for shell in shells):
                raise CosmeticGenerationError("shell triangle count mismatch")
            if lod_record["published_target_triangle_range"] != list(base.TARGETS[lod]):
                raise CosmeticGenerationError("published triangle range changed")
            if lod_record["lod2_simplifications"] != {"lamp_triangles_omitted": lights.triangle_count if lod == 2 else 0, "wheel_hub_triangles_omitted": wheel_trim.triangle_count}:
                raise CosmeticGenerationError("LOD2 simplification record mismatch")
            if [part["slot"] for part in lod_record["parts"]] != expected_slots:
                raise CosmeticGenerationError("LOD slot order mismatch")
            for part in lod_record["parts"]:
                part_path = output_path(output_root, part["path"])
                expected_files.add(Path(part["path"]))
                mesh = read_obj(part_path)
                if sha256_file(part_path) != part["sha256"]:
                    raise CosmeticGenerationError(f"part hash mismatch: {part['part_id']} LOD{lod}")
                if part["part_id"] != f"{handling['car_id']}.{part['slot']}" or part.get("release_inclusion") is not False:
                    raise CosmeticGenerationError("part identity/release status mismatch")
                if part["debris_mesh"] != (Path(slug) / f"{slug}_{part['slot']}_lod0.obj").as_posix():
                    raise CosmeticGenerationError("debris path mismatch")
                if mesh["materials"] - mtl_materials:
                    raise CosmeticGenerationError("undefined part material")
                if part["triangle_count"] != len(mesh["faces"]) or part["triangle_count"] > DETACHED_TRIANGLE_LIMIT:
                    raise CosmeticGenerationError("part triangle budget mismatch")
                if not single_convex_component(mesh):
                    raise CosmeticGenerationError(f"part is not a single closed convex 2-manifold: {part['part_id']} LOD{lod}")
                local_counts = Counter(material for _, material in mesh["faces"])
                if dict(local_counts) != part["material_triangle_counts"]:
                    raise CosmeticGenerationError("part material accounting mismatch")
                assert_bounds_equal(parsed_bounds(mesh), part["local_bounds"], part["part_id"])
                assert_bounds_equal(part["impact_region_local"], part["local_bounds"], "impact region")
                translation = part["attachment"]["translation_m"]
                if part["attachment"]["rotation_degrees"] != [0.0, 0.0, 0.0] or part["attachment"]["scale"] != [1.0, 1.0, 1.0]:
                    raise CosmeticGenerationError("unsupported attachment rotation/scale")
                if part["slot"] == "rear_wing":
                    expected_part = wing_blade(recipe, handling)
                    mounting = "body_retained_closed_supports"
                    loose = [0.0, 0.006, 0.0]
                else:
                    side = "front" if part["slot"] == "front_bumper" else "rear"
                    expected_part = bumper_shell(recipe, handling, lod, side)
                    mounting = "closed_rear_cap" if side == "front" else "closed_front_cap"
                    loose = [0.0, 0.0, -0.012 if side == "front" else 0.012]
                if part["mounting_surface"] != mounting or part["loose_offset_m"] != loose:
                    raise CosmeticGenerationError("mounting/loose descriptor mismatch")
                if not geometry_matches(parsed_geometry(mesh), mesh_geometry(recentered(expected_part, tuple(translation)))):
                    raise CosmeticGenerationError(f"per-part geometry mismatch: {part['part_id']} LOD{lod}")
                transformed = Counter()
                for points, material in mesh["faces"]:
                    translated = tuple(tuple(point[axis] + translation[axis] for axis in range(3)) for point in points)
                    transformed[(translated, material)] += 1
                actual.update(transformed)
                checks += 1
            if not geometry_matches(actual, expected):
                raise CosmeticGenerationError(f"assembly reconstruction mismatch: {car['asset_id']} LOD{lod}")
            count = sum(actual.values())
            assembly = lod_record["assembly"]
            if count != assembly["triangle_count"] or assembly["material_triangle_counts"] != dict(Counter(material for _, material in actual.elements())):
                raise CosmeticGenerationError("assembly triangle/material count mismatch")
            if counter_geometry_hash(expected) != lod_record["assembly_geometry_sha256"]:
                raise CosmeticGenerationError("assembly geometry hash mismatch")
            low, high = base.TARGETS[lod]
            if not low <= count <= high:
                raise CosmeticGenerationError("published triangle budget mismatch")
            if previous is not None and previous <= count:
                raise CosmeticGenerationError("assembly LODs are not strictly monotonic")
            previous = count
            if count > base.TARGETS[lod][1]:
                published_overruns.append({"asset_id": car["asset_id"], "lod": lod, "triangles": count, "published_max": base.TARGETS[lod][1]})
            checks += 1
    actual_files = {path.relative_to(output_root) for path in output_root.rglob("*") if path.is_file()}
    if actual_files != expected_files or any(path.is_symlink() for path in output_root.rglob("*")):
        raise CosmeticGenerationError(f"output file set mismatch: extra={sorted(map(str, actual_files - expected_files))} missing={sorted(map(str, expected_files - actual_files))}")
    return {"cars": 12, "lods": 36, "checks": checks, "published_target_overruns": published_overruns}


def validate_output(output_root: Path, repo_root: Path) -> dict:
    try:
        return _validate_output(output_root, repo_root)
    except (base.GenerationError, CosmeticGenerationError):
        raise
    except (OSError, UnicodeError, ValueError, TypeError, KeyError, IndexError) as exc:
        raise CosmeticGenerationError(f"invalid cosmetic output: {exc}") from exc


def main(argv: Iterable[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--output", type=Path, default=None)
    parser.add_argument("--validate", action="store_true")
    args = parser.parse_args(argv)
    repo_root = args.repo_root.resolve()
    output = args.output.absolute() if args.output else repo_root / "assets/cars/cosmetic_prep"
    try:
        output = validate_output_location(output, repo_root)
        if args.validate:
            result = validate_output(output, repo_root)
            print(json.dumps(result, indent=2, sort_keys=True))
            return 0
        manifest = generate(output, repo_root)
    except (base.GenerationError, CosmeticGenerationError, OSError, UnicodeError, ValueError, TypeError, KeyError, IndexError) as exc:
        print(f"cosmetic-part-generator: {exc}", file=sys.stderr)
        return 2
    for car in manifest["cars"]:
        counts = ", ".join(f"LOD{lod['lod']}={lod['assembly']['triangle_count']}" for lod in car["lods"])
        print(f"{car['display_name']}: {counts}; slots={','.join(car['part_slots'])}")
    print(f"Wrote {output / 'manifest.json'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
