#!/usr/bin/env python3
"""Generate original starter-car visual mesh candidates from editable recipes.

The generator is deterministic and uses only Python's standard library. It
writes visual-only OBJ/MTL LODs and a provenance manifest. It never reads or
writes handling resources, collision data, physics code, or project scenes.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import sys
from pathlib import Path
from typing import Iterable

GENERATOR_VERSION = "1.2.0"
SCHEMA_VERSION = "roadstorm.starter_car_visual_manifest.v1"
RECIPE_SCHEMA = "roadstorm.starter_car_visual_recipe.v1"
GENERATED_DATE = "2026-12-03"
TASK_ID = "roadstorm-race-car-candidates"
BOUNDS_TOLERANCE_M = 0.01
MATERIAL_ORDER = ("body", "glass", "tire", "trim")
TARGETS = {
    0: (1500, 3000),
    1: (600, 1000),
    2: (150, 300),
}


class GenerationError(Exception):
    pass


def sha256_bytes(data: bytes) -> str:
    return "sha256:" + hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    return sha256_bytes(path.read_bytes())


def canonical_json(value: object) -> bytes:
    return (json.dumps(value, indent=2, sort_keys=True) + "\n").encode("utf-8")


def read_json(path: Path) -> dict:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise GenerationError(f"cannot read JSON {path}: {exc}") from exc
    if not isinstance(value, dict):
        raise GenerationError(f"JSON root is not an object: {path}")
    return value


def finite_number(value: object, label: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise GenerationError(f"{label} must be a number")
    result = float(value)
    if not math.isfinite(result):
        raise GenerationError(f"{label} must be finite")
    return result


def require_ratio(value: object, label: str) -> float:
    result = finite_number(value, label)
    if result <= 0.0:
        raise GenerationError(f"{label} must be positive")
    return result


class MeshBuilder:
    """Flat-shaded triangle soup with stable material groups."""

    def __init__(self) -> None:
        self.vertices: list[tuple[float, float, float]] = []
        self.normals: list[tuple[float, float, float]] = []
        self.faces: list[tuple[int, int, int, str]] = []
        self.material_triangles = {name: 0 for name in MATERIAL_ORDER}

    def add_triangle(
        self,
        a: tuple[float, float, float],
        b: tuple[float, float, float],
        c: tuple[float, float, float],
        material: str,
    ) -> None:
        if material not in self.material_triangles:
            raise GenerationError(f"unknown material {material}")
        ab = tuple(b[i] - a[i] for i in range(3))
        ac = tuple(c[i] - a[i] for i in range(3))
        cross = (
            ab[1] * ac[2] - ab[2] * ac[1],
            ab[2] * ac[0] - ab[0] * ac[2],
            ab[0] * ac[1] - ab[1] * ac[0],
        )
        length = math.sqrt(sum(component * component for component in cross))
        if length <= 1e-10:
            raise GenerationError(f"degenerate triangle generated: {a} {b} {c} material={material}")
        normal = tuple(component / length for component in cross)
        base = len(self.vertices)
        for point in (a, b, c):
            if not all(math.isfinite(component) for component in point):
                raise GenerationError("nonfinite vertex generated")
            self.vertices.append(point)
            self.normals.append(normal)
        self.faces.append((base, base + 1, base + 2, material))
        self.material_triangles[material] += 1

    def add_quad(
        self,
        a: tuple[float, float, float],
        b: tuple[float, float, float],
        c: tuple[float, float, float],
        d: tuple[float, float, float],
        material: str,
    ) -> None:
        self.add_triangle(a, b, c, material)
        self.add_triangle(a, c, d, material)

    def add_box(
        self,
        center: tuple[float, float, float],
        size: tuple[float, float, float],
        material: str,
    ) -> None:
        cx, cy, cz = center
        hx, hy, hz = (component * 0.5 for component in size)
        x0, x1 = cx - hx, cx + hx
        y0, y1 = cy - hy, cy + hy
        z0, z1 = cz - hz, cz + hz
        # CCW when viewed from outside, matching OBJ's conventional winding.
        self.add_quad((x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1), material)
        self.add_quad((x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0), material)
        self.add_quad((x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1), material)
        self.add_quad((x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0), material)
        self.add_quad((x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0), material)
        self.add_quad((x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1), material)

    @property
    def triangle_count(self) -> int:
        return len(self.faces)

    def bounds(self) -> dict:
        xs = [point[0] for point in self.vertices]
        ys = [point[1] for point in self.vertices]
        zs = [point[2] for point in self.vertices]
        return {
            "min": [min(xs), min(ys), min(zs)],
            "max": [max(xs), max(ys), max(zs)],
            "size": [max(xs) - min(xs), max(ys) - min(ys), max(zs) - min(zs)],
        }


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def interpolate_profile(profiles: list[dict], z_ratio: float) -> dict:
    if z_ratio <= profiles[0]["z_ratio"]:
        return profiles[0]
    if z_ratio >= profiles[-1]["z_ratio"]:
        return profiles[-1]
    for left, right in zip(profiles, profiles[1:]):
        if left["z_ratio"] <= z_ratio <= right["z_ratio"]:
            span = right["z_ratio"] - left["z_ratio"]
            t = (z_ratio - left["z_ratio"]) / span
            return {
                key: lerp(float(left[key]), float(right[key]), t)
                for key in ("half_width_ratio", "bottom_ratio", "shoulder_ratio", "top_ratio")
            }
    raise GenerationError("profile interpolation failed")


def perimeter_points(
    half_width: float,
    bottom: float,
    shoulder: float,
    top: float,
    count: int,
    roundness: float,
) -> list[tuple[float, float]]:
    if count < 8:
        raise GenerationError("body perimeter must have at least eight points")
    bevel_x = max(0.001, half_width * roundness)
    bevel_y = max(0.001, min((shoulder - bottom) * 0.45, (top - shoulder) * 0.45))
    anchors = [
        (-half_width, bottom),
        (half_width, bottom),
        (half_width, shoulder - bevel_y),
        (half_width - bevel_x, shoulder),
        (half_width - bevel_x, top),
        (-half_width + bevel_x, top),
        (-half_width + bevel_x, shoulder),
        (-half_width, shoulder - bevel_y),
    ]
    # Give the long top/bottom edges slightly more samples while retaining all
    # eight silhouette anchors. The result always includes exact extrema.
    counts = [1] * 8
    for index in range(count - 8):
        counts[index % 8] += 1
    points: list[tuple[float, float]] = []
    for index in range(8):
        start = anchors[index]
        end = anchors[(index + 1) % 8]
        for sample in range(counts[index]):
            t = sample / counts[index]
            points.append((lerp(start[0], end[0], t), lerp(start[1], end[1], t)))
    if len(points) != count:
        raise GenerationError("perimeter allocation failed")
    return points


def add_loft(
    mesh: MeshBuilder,
    rings: list[list[tuple[float, float, float]]],
    material_for_edge: dict[int, str] | None = None,
    cap_material: str = "body",
) -> None:
    ring_size = len(rings[0])
    for ring in rings[1:]:
        if len(ring) != ring_size:
            raise GenerationError("loft ring size mismatch")
    for ring_index in range(len(rings) - 1):
        current = rings[ring_index]
        following = rings[ring_index + 1]
        for edge in range(ring_size):
            next_edge = (edge + 1) % ring_size
            material = material_for_edge.get(edge, cap_material) if material_for_edge else cap_material
            mesh.add_quad(current[edge], current[next_edge], following[next_edge], following[edge], material)
    # Ring points are CCW in XY. Front (-Z) needs reversal; rear (+Z) does not.
    # Triangle fans around each ring centre remain valid for collinear bevel
    # samples, unlike a vertex fan on the concave eight-anchor perimeter.
    front_center = (
        sum(point[0] for point in rings[0]) / ring_size,
        sum(point[1] for point in rings[0]) / ring_size,
        rings[0][0][2],
    )
    rear_center = (
        sum(point[0] for point in rings[-1]) / ring_size,
        sum(point[1] for point in rings[-1]) / ring_size,
        rings[-1][0][2],
    )
    for index in range(ring_size):
        following = (index + 1) % ring_size
        mesh.add_triangle(front_center, rings[0][following], rings[0][index], cap_material)
        mesh.add_triangle(rear_center, rings[-1][index], rings[-1][following], cap_material)


def cabin_ring(
    z: float,
    bottom: float,
    top: float,
    half_width: float,
    roof_half_width: float,
    point_count: int,
    boxiness: float,
) -> list[tuple[float, float, float]]:
    if point_count == 4:
        return [
            (-half_width, bottom, z),
            (half_width, bottom, z),
            (roof_half_width, top, z),
            (-roof_half_width, top, z),
        ]
    shoulder = lerp(bottom, top, 0.34)
    shoulder_width = lerp(half_width, roof_half_width, 0.18 + 0.12 * boxiness)
    return [
        (-half_width, bottom, z),
        (half_width, bottom, z),
        (half_width, lerp(bottom, shoulder, 0.55), z),
        (half_width, shoulder, z),
        (shoulder_width, top, z),
        (-shoulder_width, top, z),
        (-half_width, shoulder, z),
        (-half_width, lerp(bottom, shoulder, 0.55), z),
    ]


def add_cabin(mesh: MeshBuilder, recipe: dict, dims: dict, lod: int) -> None:
    cabin = recipe["style"]["cabin"]
    length = dims["length_m"]
    height = dims["height_m"]
    width = dims["width_m"]
    station_count = int(recipe["lod"][str(lod)]["cabin_station_count"])
    ring_count = 8 if lod < 2 else 4
    front_z = length * float(cabin["front_z_ratio"])
    rear_z = length * float(cabin["rear_z_ratio"])
    bottom = height * float(cabin["bottom_ratio"])
    top = height * float(cabin["roof_ratio"])
    boxiness = float(cabin["boxiness"])
    rings: list[list[tuple[float, float, float]]] = []
    for station in range(station_count):
        t = station / (station_count - 1)
        z = lerp(front_z, rear_z, t)
        # Rounded hatches taper both ends more strongly than the rally cabin.
        end_taper = 1.0 - (1.0 - float(cabin["end_taper"])) * (abs(2.0 * t - 1.0) ** 2)
        roof_lift = float(cabin["roof_lift"]) * math.sin(math.pi * t)
        front_drop = float(cabin.get("front_roof_drop_ratio", 0.0)) * max(1.0 - 3.0 * t, 0.0)
        rear_drop = float(cabin.get("rear_roof_drop_ratio", 0.0)) * max(3.0 * t - 2.0, 0.0)
        roof_lift -= height * (front_drop + rear_drop)
        half_width = width * float(cabin["half_width_ratio"]) * end_taper * 0.5
        roof_width = width * float(cabin["roof_half_width_ratio"]) * lerp(1.0, end_taper, 0.45) * 0.5
        rings.append(
            cabin_ring(
                z,
                bottom,
                min(top + roof_lift, height),
                half_width,
                roof_width,
                ring_count,
                boxiness,
            )
        )
    if ring_count == 4:
        edge_materials = {0: "body", 1: "glass", 2: "body", 3: "glass"}
    else:
        edge_materials = {
            0: "body",
            1: "body",
            2: "body",
            3: "glass",
            4: "body",
            5: "glass",
            6: "body",
            7: "body",
        }
    add_loft(mesh, rings, edge_materials, "glass")


def add_wheel(
    mesh: MeshBuilder,
    center_x: float,
    center_z: float,
    radius: float,
    wheel_width: float,
    segments: int,
    lod: int,
) -> None:
    cy = radius
    if lod == 0:
        ring_offsets = (-0.5, -0.34, 0.34, 0.5)
        ring_radii = (0.84, 1.0, 1.0, 0.84)
    elif lod == 1:
        ring_offsets = (-0.5, 0.0, 0.5)
        ring_radii = (0.90, 1.0, 0.90)
    else:
        ring_offsets = (-0.5, 0.5)
        ring_radii = (1.0, 1.0)
    rings: list[list[tuple[float, float, float]]] = []
    for x_offset, radius_ratio in zip(ring_offsets, ring_radii):
        x = center_x + wheel_width * x_offset
        ring = []
        for segment in range(segments):
            angle = math.tau * segment / segments
            ring.append((x, cy + radius * radius_ratio * math.cos(angle), center_z + radius * radius_ratio * math.sin(angle)))
        rings.append(ring)
    for ring_index in range(len(rings) - 1):
        for segment in range(segments):
            following = (segment + 1) % segments
            mesh.add_quad(
                rings[ring_index][segment],
                rings[ring_index][following],
                rings[ring_index + 1][following],
                rings[ring_index + 1][segment],
                "tire",
            )
    hub_radius = radius * 0.46
    for side, ring_index in ((-1, 0), (1, len(rings) - 1)):
        x = rings[ring_index][0][0]
        outer = rings[ring_index]
        for segment in range(segments):
            following = (segment + 1) % segments
            angle = math.tau * segment / segments
            next_angle = math.tau * following / segments
            inner_a = (x, cy + hub_radius * math.cos(angle), center_z + hub_radius * math.sin(angle))
            inner_b = (x, cy + hub_radius * math.cos(next_angle), center_z + hub_radius * math.sin(next_angle))
            if lod == 2:
                # Distance LOD uses a filled tire disc; the hub is implied by
                # the lighter trim triangle rather than extra side-wall rings.
                center = (x, cy, center_z)
                if side > 0:
                    mesh.add_triangle(center, outer[segment], outer[following], "tire")
                else:
                    mesh.add_triangle(center, outer[following], outer[segment], "tire")
                if side > 0:
                    mesh.add_triangle(center, inner_a, inner_b, "trim")
                else:
                    mesh.add_triangle(center, inner_b, inner_a, "trim")
            else:
                if side > 0:
                    mesh.add_quad(outer[segment], outer[following], inner_b, inner_a, "tire")
                    mesh.add_triangle((x, cy, center_z), inner_a, inner_b, "trim")
                else:
                    mesh.add_quad(outer[following], outer[segment], inner_a, inner_b, "tire")
                    mesh.add_triangle((x, cy, center_z), inner_b, inner_a, "trim")


def add_lights_and_trim(mesh: MeshBuilder, recipe: dict, dims: dict, lod: int) -> None:
    style = recipe["style"]
    length = dims["length_m"]
    width = dims["width_m"]
    height = dims["height_m"]
    body_half_width = width * float(style["body_width_ratio"]) * 0.5
    front_z = -length * 0.5 + 0.012
    rear_z = length * 0.5 - 0.012
    light_y = height * float(style["light_height_ratio"])
    if lod == 0:
        light_size = (width * 0.14, height * 0.075, 0.028)
        for side in (-1.0, 1.0):
            mesh.add_box((side * body_half_width * 0.62, light_y, front_z), light_size, "trim")
            mesh.add_box((side * body_half_width * 0.66, light_y, rear_z), light_size, "trim")
        mesh.add_box((0.0, light_y - height * 0.055, front_z), (width * 0.24, height * 0.045, 0.024), "trim")
        cabin = style["cabin"]
        mirror_z = length * float(cabin["front_z_ratio"]) + length * 0.055
        mirror_y = height * float(cabin["bottom_ratio"]) + height * 0.055
        mirror_x = width * 0.43
        for side in (-1.0, 1.0):
            mesh.add_box((side * mirror_x, mirror_y, mirror_z), (width * 0.075, height * 0.045, length * 0.045), "body")
    elif lod == 1:
        for side in (-1.0, 1.0):
            x0 = side * body_half_width * 0.62 - width * 0.055
            x1 = side * body_half_width * 0.62 + width * 0.055
            y0 = light_y - height * 0.025
            y1 = light_y + height * 0.025
            mesh.add_quad((x0, y0, front_z), (x1, y0, front_z), (x1, y1, front_z), (x0, y1, front_z), "trim")
            mesh.add_quad((x1, y0, rear_z), (x0, y0, rear_z), (x0, y1, rear_z), (x1, y1, rear_z), "trim")
    else:
        for side in (-1.0, 1.0):
            x0 = side * body_half_width * 0.62 - width * 0.05
            x1 = side * body_half_width * 0.62 + width * 0.05
            y0 = light_y - height * 0.02
            y1 = light_y + height * 0.02
            mesh.add_quad((x0, y0, front_z), (x1, y0, front_z), (x1, y1, front_z), (x0, y1, front_z), "trim")


def add_wing(mesh: MeshBuilder, recipe: dict, dims: dict, lod: int) -> None:
    wing = recipe["style"].get("wing")
    if not wing or not wing.get("enabled", False):
        return
    length = dims["length_m"]
    width = dims["width_m"]
    height = dims["height_m"]
    z = length * float(wing["z_ratio"])
    thickness = height * float(wing["thickness_ratio"])
    mesh.add_box(
        (0.0, height - thickness * 0.5, z),
        (width * float(wing["width_ratio"]), thickness, length * float(wing["depth_ratio"])),
        "body",
    )
    if lod < 2 or wing.get("supports_at_lod2", False):
        support_height = height * float(wing["support_height_ratio"])
        support_y = height - thickness - support_height * 0.5
        for side in (-1.0, 1.0):
            mesh.add_box(
                (side * width * float(wing["support_x_ratio"]), support_y, z),
                (width * 0.035, support_height, length * 0.035),
                "trim",
            )


def add_signature_details(mesh: MeshBuilder, recipe: dict, dims: dict, lod: int) -> None:
    """Original composed detail blocks, kept separate from starter generation."""
    kind = recipe["style"]["silhouette"]
    length, width, height = dims["length_m"], dims["width_m"], dims["height_m"]
    half_width = width * float(recipe["style"]["body_width_ratio"]) * 0.5
    front, rear = -length * 0.5 + 0.014, length * 0.5 - 0.014
    def detail_box(center: tuple[float, float, float], size: tuple[float, float, float], material: str) -> None:
        if lod < 2:
            mesh.add_box(center, size, material)
            return
        x, y, z = center
        hx, hy, hz = (component * 0.5 for component in size)
        mesh.add_quad((x - hx, y - hy, z + hz), (x + hx, y - hy, z + hz), (x + hx, y + hy, z + hz), (x - hx, y + hy, z + hz), material)
    if kind == "upright_rally_hatch":
        # Four square rally lamps, upright tail lamps, rails and a front skid.
        for side in (-1.0, 1.0):
            x = side * width * 0.19
            detail_box((x, height * 0.64, front), (width * 0.14, height * 0.11, 0.035), "trim")
            detail_box((side * half_width * 0.88, height * 0.48, rear - 0.012), (0.035, height * 0.22, 0.030), "trim")
            detail_box((side * width * 0.29, height - 0.0175, 0.0), (0.035, 0.035, length * 0.43), "trim")
        detail_box((0.0, height * 0.21, front), (width * 0.48, height * 0.09, 0.035), "trim")
        detail_box((0.0, height * 0.34, rear), (width * 0.32, height * 0.075, 0.035), "body")
    elif kind == "broad_muscle_coupe":
        # Low hood scoop, broad recessed grille, split rear bar and small lip.
        detail_box((0.0, height * 0.72, -length * 0.30), (width * 0.28, height * 0.075, length * 0.09), "body")
        detail_box((0.0, height * 0.36, front), (width * 0.66, height * 0.11, 0.035), "trim")
        for side in (-1.0, 1.0):
            detail_box((side * half_width * 0.82, height * 0.54, front), (width * 0.22, height * 0.075, 0.04), "trim")
            detail_box((side * half_width * 0.80, height * 0.46, rear - 0.012), (width * 0.22, height * 0.075, 0.030), "trim")
            if lod < 2:
                mesh.add_box((side * width * 0.26, height * 0.18, rear - length * 0.02), (width * 0.075, 0.055, length * 0.02), "trim")
        if lod < 2:
            mesh.add_box((0.0, height * 0.79, rear - length * 0.0325), (width * 0.80, 0.035, length * 0.065), "body")


def generate_mesh(recipe: dict, handling: dict, lod: int) -> MeshBuilder:
    dims = handling["dimensions"]
    length = dims["length_m"]
    width = dims["width_m"]
    height = dims["height_m"]
    wheelbase = dims["wheelbase_m"]
    style = recipe["style"]
    lod_recipe = recipe["lod"][str(lod)]
    profiles = style["body_sections"]
    station_count = int(lod_recipe["body_station_count"])
    perimeter_count = int(lod_recipe["body_perimeter"])
    rings: list[list[tuple[float, float, float]]] = []
    for station in range(station_count):
        z_ratio = -1.0 + 2.0 * station / (station_count - 1)
        profile = interpolate_profile(profiles, z_ratio)
        half_width = width * float(style["body_width_ratio"]) * float(profile["half_width_ratio"]) * 0.5
        bottom = height * float(profile["bottom_ratio"])
        shoulder = height * float(profile["shoulder_ratio"])
        top = height * float(profile["top_ratio"])
        points = perimeter_points(half_width, bottom, shoulder, top, perimeter_count, float(style["body_roundness"]))
        rings.append([(x, y, length * z_ratio * 0.5) for x, y in points])
    mesh = MeshBuilder()
    add_loft(mesh, rings, cap_material="body")
    add_cabin(mesh, recipe, dims, lod)
    wheels = style["wheels"]
    radius = height * float(wheels["radius_ratio"])
    wheel_width = width * float(wheels["width_ratio"])
    wheel_center_x = width * 0.5 - wheel_width * 0.5
    for side in (-1.0, 1.0):
        for axle in (-1.0, 1.0):
            add_wheel(
                mesh,
                side * wheel_center_x,
                axle * wheelbase * 0.5,
                radius,
                wheel_width,
                int(lod_recipe["wheel_segments"]),
                lod,
            )
    add_lights_and_trim(mesh, recipe, dims, lod)
    add_wing(mesh, recipe, dims, lod)
    if handling["car_id"] in ("car.trailbox", "car.longshot"):
        add_signature_details(mesh, recipe, dims, lod)
    if lod < 2:
        axes = (width, height, length)
        for accent in style.get("accents", []):
            center = tuple(scale * ratio for scale, ratio in zip(axes, accent["center"]))
            size = tuple(scale * ratio for scale, ratio in zip(axes, accent["size"]))
            mesh.add_box(center, size, accent["material"])
    return mesh


def obj_text(mesh: MeshBuilder, name: str, material_file: str) -> str:
    lines = [
        "# Original Roadstorm Racer! visual-only candidate",
        "# CC0-1.0: https://creativecommons.org/publicdomain/zero/1.0/",
        f"mtllib {material_file}",
        f"o {name}",
    ]
    lines.extend("v %.6f %.6f %.6f" % point for point in mesh.vertices)
    lines.extend("vn %.8f %.8f %.8f" % normal for normal in mesh.normals)
    for material in MATERIAL_ORDER:
        faces = [face for face in mesh.faces if face[3] == material]
        if not faces:
            continue
        lines.append(f"usemtl {material}")
        lines.extend(f"f {a + 1}//{a + 1} {b + 1}//{b + 1} {c + 1}//{c + 1}" for a, b, c, _ in faces)
    return "\n".join(lines) + "\n"


def mtl_text(recipe: dict) -> str:
    lines = [
        "# Original Roadstorm Racer! visual-only candidate materials",
        "# CC0-1.0: https://creativecommons.org/publicdomain/zero/1.0/",
    ]
    for material in recipe["materials"]:
        name = material["name"]
        color = material["color_linear"]
        lines.extend(
            [
                f"newmtl {name}",
                "Kd %.6f %.6f %.6f" % tuple(color),
                "Ks 0.120000 0.120000 0.120000",
                f"Ns {int(material.get('shininess', 24))}",
                "d 1.000000",
                "illum 2",
                "",
            ]
        )
    return "\n".join(lines)


def validate_recipe(recipe: dict, handling: dict, recipe_path: Path, handling_rel: Path) -> None:
    if recipe.get("schema_version") != RECIPE_SCHEMA:
        raise GenerationError(f"unsupported recipe schema: {recipe_path}")
    if recipe.get("car_id") != handling.get("car_id"):
        raise GenerationError(f"car id mismatch: {recipe_path}")
    if recipe.get("handling_recipe") != str(handling_rel):
        raise GenerationError(f"handling recipe path mismatch: {recipe_path}")
    expected_frame = {
        "forward": "-Z",
        "up": "+Y",
        "origin": "ground_projection_of_axle_midpoint",
    }
    if handling.get("coordinate_frame") != expected_frame or recipe.get("coordinate_frame") != expected_frame:
        raise GenerationError(f"coordinate frame mismatch: {recipe_path}")
    expected_dimensions = {
        key: handling["dimensions"][key]
        for key in ("length_m", "width_m", "height_m", "wheelbase_m")
    }
    if recipe.get("dimensions") != expected_dimensions:
        raise GenerationError(f"declared dimensions mismatch: {recipe_path}")
    if [material.get("name") for material in recipe.get("materials", [])] != list(MATERIAL_ORDER):
        raise GenerationError(f"materials must use the four-slot order: {recipe_path}")
    for lod in range(3):
        if str(lod) not in recipe.get("lod", {}):
            raise GenerationError(f"missing LOD {lod}: {recipe_path}")


def generate(output_root: Path, repo_root: Path) -> dict:
    generator_path = Path(__file__).resolve()
    generator_hash = sha256_file(generator_path)
    source_root = repo_root / "assets" / "cars" / "starter"
    car_records: list[dict] = []
    written_files: list[Path] = []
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
    for slug, handling_rel in car_specs:
        recipe_rel = Path("assets/cars/starter") / slug / "visual_recipe.json"
        recipe_path = repo_root / recipe_rel
        handling_path = repo_root / handling_rel
        recipe = read_json(recipe_path)
        handling = read_json(handling_path)
        validate_recipe(recipe, handling, recipe_path, handling_rel)
        car_dir = output_root / slug
        car_dir.mkdir(parents=True, exist_ok=True)
        (car_dir / "visual_recipe.json").write_bytes(recipe_path.read_bytes())
        written_files.append(car_dir / "visual_recipe.json")
        mtl_name = f"{slug}.mtl"
        (car_dir / mtl_name).write_text(mtl_text(recipe), encoding="utf-8")
        written_files.append(car_dir / mtl_name)
        lod_records = []
        for lod in range(3):
            mesh = generate_mesh(recipe, handling, lod)
            low, high = TARGETS[lod]
            if not low <= mesh.triangle_count <= high:
                raise GenerationError(
                    f"{slug} LOD{lod} triangle count {mesh.triangle_count} outside target {low}-{high}"
                )
            bounds = mesh.bounds()
            expected_size = [
                handling["dimensions"]["width_m"],
                handling["dimensions"]["height_m"],
                handling["dimensions"]["length_m"],
            ]
            if any(abs(bounds["size"][axis] - expected_size[axis]) > BOUNDS_TOLERANCE_M for axis in range(3)):
                raise GenerationError(f"{slug} LOD{lod} bounds mismatch: {bounds}")
            if abs(bounds["min"][1]) > BOUNDS_TOLERANCE_M or abs(bounds["min"][2] + handling["dimensions"]["length_m"] * 0.5) > BOUNDS_TOLERANCE_M:
                raise GenerationError(f"{slug} LOD{lod} origin mismatch: {bounds}")
            filename = f"{slug}_lod{lod}.obj"
            output_path = car_dir / filename
            output_path.write_text(obj_text(mesh, f"{handling['display_name']}_LOD{lod}", mtl_name), encoding="utf-8")
            written_files.append(output_path)
            lod_records.append(
                {
                    "lod": lod,
                    "path": str(Path("assets/cars/starter") / slug / filename),
                    "sha256": sha256_file(output_path),
                    "byte_count": output_path.stat().st_size,
                    "triangle_count": mesh.triangle_count,
                    "vertex_count": len(mesh.vertices),
                    "material_count": sum(1 for count in mesh.material_triangles.values() if count > 0),
                    "material_triangle_counts": {
                        name: mesh.material_triangles[name]
                        for name in MATERIAL_ORDER
                        if mesh.material_triangles[name] > 0
                    },
                    "bounds": bounds,
                    "target_triangle_range": [low, high],
                    "target_met": True,
                }
            )
        car_records.append(
            {
                "asset_id": handling["car_id"],
                "display_name": handling["display_name"],
                "status": "visual_candidate",
                "handling_recipe": {
                    "path": str(handling_rel),
                    "sha256": sha256_file(handling_path),
                    "revision": handling["revision"],
                },
                "visual_recipe": {
                    "path": str(recipe_rel),
                    "sha256": sha256_file(recipe_path),
                },
                "material_file": {
                    "path": str(Path("assets/cars/starter") / slug / mtl_name),
                    "sha256": sha256_file(car_dir / mtl_name),
                },
                "coordinate_frame": recipe["coordinate_frame"],
                "declared_dimensions": {
                    key: handling["dimensions"][key]
                    for key in ("length_m", "width_m", "height_m", "wheelbase_m")
                },
                "bounds_tolerance_m": BOUNDS_TOLERANCE_M,
                "axle_geometry": {
                    "front_axle_z_m": -handling["dimensions"]["wheelbase_m"] * 0.5,
                    "rear_axle_z_m": handling["dimensions"]["wheelbase_m"] * 0.5,
                    "wheel_center_y_m": handling["dimensions"]["height_m"] * float(recipe["style"]["wheels"]["radius_ratio"]),
                    "wheel_outer_x_m": handling["dimensions"]["width_m"] * 0.5,
                    "ground_contact_y_m": 0.0,
                },
                "lods": lod_records,
            }
        )
    manifest = {
        "schema_version": SCHEMA_VERSION,
        "generator": {
            "name": "roadstorm_starter_car_visual_generator",
            "version": GENERATOR_VERSION,
            "path": "tools/car_visual_lab/generate.py",
            "sha256": generator_hash,
            "command": "python3 tools/car_visual_lab/generate.py --repo-root . --output assets/cars/starter",
            "language": "Python 3 standard library",
            "seed": 0,
        },
        "generated_date_utc": GENERATED_DATE,
        "origin": "llm_script_generated",
        "provenance": {
            "task_id": TASK_ID,
            "authoring_route": "See the per-car authoring routes in assets/manifest.json",
            "task_reference": "docs/evidence/j42-fleet-visuals-20261204.md",
            "inputs": "Committed provisional handling recipes plus original editable visual recipes",
            "external_creative_inputs": [],
            "rights": "CC0-1.0 for original visual recipes and mesh/material outputs; Unlicense for generator code",
            "rights_evidence": "docs/ASSET_PRODUCTION.md and repository standing owner/contributor policy",
            "reproducibility": "canonical_deterministic",
        },
        "review": {
            "technical": "Pinned-engine measurements are recorded in the car visual evidence",
            "visual": "pending_coordinator_review",
            "reviewer": None,
            "approval_revision": None,
            "release_inclusion": False,
        },
        "limitations": [
            "The stock race path consumes these visual meshes. Collision shapes and handling have separate sources.",
            "Four flat-color material slots. Textures, decals, detachable parts and damage states remain pending.",
            "No visual approval, release inclusion or M5 acceptance is claimed.",
        ],
        "cars": car_records,
    }
    output_root.mkdir(parents=True, exist_ok=True)
    manifest_path = output_root / "manifest.json"
    manifest_path.write_bytes(canonical_json(manifest))
    written_files.append(manifest_path)
    return manifest


def main(argv: Iterable[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--output", type=Path, default=None)
    args = parser.parse_args(argv)
    repo_root = args.repo_root.resolve()
    output = args.output.resolve() if args.output else repo_root / "assets" / "cars" / "starter"
    try:
        manifest = generate(output, repo_root)
    except GenerationError as exc:
        print(f"car-visual-generator: {exc}", file=sys.stderr)
        return 2
    for car in manifest["cars"]:
        counts = ", ".join(f"LOD{lod['lod']}={lod['triangle_count']}" for lod in car["lods"])
        print(f"{car['display_name']}: {counts}")
    print(f"Wrote {output / 'manifest.json'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
