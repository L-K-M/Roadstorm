extends RefCounted
## Shared course building, camera stations and image metrics for the course
## look laboratory. This file deliberately does not preload
## `src/course/course_look.gd`, so the capture entry point still parses on a
## pre-look source tree and can serve as the old-build negative control.

const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const CourseBaker := preload("res://src/course/course_scene_baker.gd")

const CATALOG_PATH := "res://content/courses/catalog.json"
const COURSE_LOOK_PATH := "res://src/course/course_look.gd"
const COURSE_SCENE_INSTANCE_PATH := "res://src/course/course_scene_instance.gd"

## The six catalogued courses, in catalog order.
const COURSE_IDS: Array[String] = [
	"course.riviera_run",
	"course.alpine_switchback",
	"course.emerald_rally",
	"course.canyon_voltage",
	"course.metro_sunset",
	"course.stormpeak_finale",
]

## RaceWorld's sampling spacing; captures show the course RaceWorld builds.
const SAMPLE_SPACING_M := 8.0

## Three pre-declared stations per course. `start` looks across the
## start/finish band from behind the grid; the others are fixed lap fractions
## chosen before any capture was inspected.
const STATIONS: Array[Dictionary] = [
	{"name": "start", "lap_fraction": 0.0, "camera_offset_m": -14.0, "target_offset_m": 12.0},
	{"name": "third", "lap_fraction": 1.0 / 3.0, "camera_offset_m": -9.0, "target_offset_m": 24.0},
	{"name": "two_thirds", "lap_fraction": 2.0 / 3.0, "camera_offset_m": -9.0, "target_offset_m": 24.0},
]
const CAMERA_HEIGHT_M := 3.0
const TARGET_HEIGHT_M := 1.0
const CAMERA_FOV_DEG := 70.0

## Gate thresholds. See README.md for the rationale of each value.
const BRIGHT_LUMA := 0.97
const MAX_BRIGHT_FRACTION := 0.10
const ROAD_LUMA_CEILING := 0.6
const MIN_DEUTERANOPIA_CONTRAST := 3.0
const MIN_PALETTE_DISTANCE := 0.06
const MIN_ROAD_PIXELS := 2000
const MIN_SHOULDER_PIXELS := 200

## Machado, Oliveira and Fernandes (2009) deuteranopia simulation, severity
## 1.0, applied to linear RGB rows.
const DEUTERANOPIA := [
	[0.367322, 0.860646, -0.227968],
	[0.280085, 0.672501, 0.047413],
	[-0.011820, 0.042940, 0.968881],
]

## Palette signature roles compared between courses: [group, key]. Surface
## roles resolve through the base palette; environment roles are hex values.
const SIGNATURE_SURFACES: Array = [
	["road", "asphalt"], ["shoulder", "verge"], ["shoulder", "kerb_a"],
	["terrain", "terrain"], ["tree", "tree_canopy"], ["barrier_wall", "barrier_top"],
	["barrier_wall", "barrier_outer"], ["cliff", "cliff_face"],
]
const SIGNATURE_ENVIRONMENT: Array[String] = ["sky_top", "sky_horizon", "fog_color", "sun_color"]


static func catalog_entry(p_course_id: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	for entry in (parsed as Dictionary).get("entries", []):
		if typeof(entry) == TYPE_DICTIONARY and str(entry.get("course_id", "")) == p_course_id:
			return entry
	return {}


## Builds the course exactly as RaceWorld does today: catalog source, 8 m
## sampling, closed transport frames, RaceWorld's authored gate stations.
static func build_course(p_course_id: String) -> Dictionary:
	var entry := catalog_entry(p_course_id)
	if entry.is_empty():
		return {"ok": false, "error": "catalog has no entry for " + p_course_id}
	var parsed: Dictionary = RoadSource.parse_json(
		FileAccess.get_file_as_string("res://" + str(entry["source_path"]))
	)
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "source parse failed for " + p_course_id}
	var sampled: Dictionary = RoadSampler.build_uniform_table(parsed["document"], SAMPLE_SPACING_M)
	if not bool(sampled.get("ok", false)):
		return {"ok": false, "error": "sampling failed for " + p_course_id}
	var frames: Dictionary = RoadFrames.build_closed_frame_table(sampled["table"])
	if not bool(frames.get("ok", false)):
		return {"ok": false, "error": "transport failed for " + p_course_id}
	var table: RoadFrames.FrameTable = frames["frame_table"]
	var baked: Dictionary = CourseBaker.bake(table, {"progress": gate_station_options(table)})
	if not bool(baked.get("ok", false)):
		return {"ok": false, "error": "bake failed for %s: %s" % [p_course_id, str(baked.get("error", ""))]}
	return {
		"ok": true,
		"scene": baked["scene"],
		"table": table,
		"display_name": str(entry.get("display_name", p_course_id)),
		"length_m": float(table.total_length_m),
	}


## Copy of RaceWorld._progress_options (owned by another job): gates every
## 80 m, kept out of the eight-car grid approach.
static func gate_station_options(p_table: RoadFrames.FrameTable) -> Dictionary:
	var stations: Array[float] = [0.0]
	var station := 80.0
	var total := float(p_table.total_length_m)
	while station < total - 80.0:
		stations.append(station)
		station += 80.0
	if total - stations[-1] > 100.0:
		stations.append((stations[-1] + total) * 0.5)
	stations.append(total)
	return {CourseProgress.OPTION_GATE_STATIONS_M: stations}


## Interpolated pose on a closed table at station `p_s` (wrapped).
static func pose_at(p_table: RoadFrames.FrameTable, p_s: float) -> Dictionary:
	var total := float(p_table.total_length_m)
	var s := fposmod(p_s, total)
	var low := 0
	var high := p_table.frame_count - 1
	while high - low > 1:
		var middle := (low + high) >> 1
		if float(p_table.frame(middle)["s"]) <= s:
			low = middle
		else:
			high = middle
	var a: Dictionary = p_table.frame(low)
	var b: Dictionary = p_table.frame(high)
	var span := float(b["s"]) - float(a["s"])
	var t := 0.0 if span <= 0.0 else clampf((s - float(a["s"])) / span, 0.0, 1.0)
	return {
		"position": (a["position"] as Vector3).lerp(b["position"], t),
		"up": (a["up"] as Vector3).lerp(b["up"], t).normalized(),
	}


static func camera_transform(p_table: RoadFrames.FrameTable, p_station: Dictionary) -> Transform3D:
	var base := float(p_station["lap_fraction"]) * float(p_table.total_length_m)
	var eye_pose := pose_at(p_table, base + float(p_station["camera_offset_m"]))
	var target_pose := pose_at(p_table, base + float(p_station["target_offset_m"]))
	var eye: Vector3 = eye_pose["position"] + (eye_pose["up"] as Vector3) * CAMERA_HEIGHT_M
	var target: Vector3 = target_pose["position"] + (target_pose["up"] as Vector3) * TARGET_HEIGHT_M
	return Transform3D(Basis(), eye).looking_at(target, eye_pose["up"])


static func srgb_to_linear(p_value: float) -> float:
	if p_value <= 0.04045:
		return p_value / 12.92
	return pow((p_value + 0.055) / 1.055, 2.4)


## OKLab of an sRGB colour.
static func oklab(p_color: Color) -> Vector3:
	var r := srgb_to_linear(p_color.r)
	var g := srgb_to_linear(p_color.g)
	var b := srgb_to_linear(p_color.b)
	return oklab_linear(Vector3(r, g, b))


static func oklab_linear(p_rgb: Vector3) -> Vector3:
	var l := pow(maxf(0.4122214708 * p_rgb.x + 0.5363325363 * p_rgb.y + 0.0514459929 * p_rgb.z, 0.0), 1.0 / 3.0)
	var m := pow(maxf(0.2119034982 * p_rgb.x + 0.6806995451 * p_rgb.y + 0.1073969566 * p_rgb.z, 0.0), 1.0 / 3.0)
	var s := pow(maxf(0.0883024619 * p_rgb.x + 0.2817188376 * p_rgb.y + 0.6299787005 * p_rgb.z, 0.0), 1.0 / 3.0)
	return Vector3(
		0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
		1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
		0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
	)


## Signature colours of one resolved look dictionary (CourseLook.Look
## .to_dictionary()), as sRGB hex strings keyed by role.
static func palette_signature(p_look: Dictionary) -> Dictionary:
	var out := {}
	var surfaces: Dictionary = p_look["surfaces"]
	var colors: Dictionary = p_look["base_colors"]
	for role in SIGNATURE_SURFACES:
		var name := str(surfaces[role[0]][role[1]])
		out["%s.%s" % [role[0], role[1]]] = str(colors[name])
	var environment: Dictionary = p_look["environment"]
	for key in SIGNATURE_ENVIRONMENT:
		out["environment." + key] = str(environment[key])
	return out


## Mean OKLab distance over the shared signature roles.
static func palette_distance(p_a: Dictionary, p_b: Dictionary) -> float:
	var total := 0.0
	var count := 0
	for role in p_a:
		if not p_b.has(role):
			continue
		total += oklab(Color.html(str(p_a[role]))).distance_to(oklab(Color.html(str(p_b[role]))))
		count += 1
	return total / float(count) if count > 0 else 0.0


## Measures one shaded capture against its class mask. Mask red marks road
## pixels and green marks shoulder pixels. Luma is Rec. 709 weights over the
## display-encoded sRGB values; contrast uses relative luminance of linear RGB
## after the deuteranopia transform.
static func measure(p_shaded: Image, p_mask: Image) -> Dictionary:
	var shaded := p_shaded.duplicate() as Image
	var mask := p_mask.duplicate() as Image
	shaded.convert(Image.FORMAT_RGBA8)
	mask.convert(Image.FORMAT_RGBA8)
	var lut := PackedFloat32Array()
	lut.resize(256)
	for index in range(256):
		lut[index] = srgb_to_linear(float(index) / 255.0)
	var data := shaded.get_data()
	var mask_data := mask.get_data()
	var pixel_count := shaded.get_width() * shaded.get_height()
	var bright := 0
	var luma_sum := 0.0
	var road := 0
	var road_luma := 0.0
	var road_y := 0.0
	var road_deut := 0.0
	var shoulder := 0
	var shoulder_luma := 0.0
	var shoulder_y := 0.0
	var shoulder_deut := 0.0
	var linear_sum := Vector3.ZERO
	var m0: Array = DEUTERANOPIA[0]
	var m1: Array = DEUTERANOPIA[1]
	var m2: Array = DEUTERANOPIA[2]
	for pixel in range(pixel_count):
		var offset := pixel * 4
		var r8 := data[offset]
		var g8 := data[offset + 1]
		var b8 := data[offset + 2]
		var luma := (0.2126 * r8 + 0.7152 * g8 + 0.0722 * b8) / 255.0
		luma_sum += luma
		if luma >= BRIGHT_LUMA:
			bright += 1
		var r := lut[r8]
		var g := lut[g8]
		var b := lut[b8]
		linear_sum += Vector3(r, g, b)
		var mr := mask_data[offset]
		var mg := mask_data[offset + 1]
		var is_road := mr > 128 and mg < 128
		var is_shoulder := mg > 128 and mr < 128
		if not is_road and not is_shoulder:
			continue
		var y := 0.2126 * r + 0.7152 * g + 0.0722 * b
		var dr := clampf(m0[0] * r + m0[1] * g + m0[2] * b, 0.0, 1.0)
		var dg := clampf(m1[0] * r + m1[1] * g + m1[2] * b, 0.0, 1.0)
		var db := clampf(m2[0] * r + m2[1] * g + m2[2] * b, 0.0, 1.0)
		var dy := 0.2126 * dr + 0.7152 * dg + 0.0722 * db
		if is_road:
			road += 1
			road_luma += luma
			road_y += y
			road_deut += dy
		else:
			shoulder += 1
			shoulder_luma += luma
			shoulder_y += y
			shoulder_deut += dy
	var result := {
		"width": shaded.get_width(),
		"height": shaded.get_height(),
		"pixel_count": pixel_count,
		"bright_pixels": bright,
		"bright_fraction": float(bright) / float(maxi(pixel_count, 1)),
		"mean_luma": luma_sum / float(maxi(pixel_count, 1)),
		"road_pixels": road,
		"shoulder_pixels": shoulder,
		"road_mean_luma": road_luma / float(road) if road > 0 else -1.0,
		"shoulder_mean_luma": shoulder_luma / float(shoulder) if shoulder > 0 else -1.0,
		"road_mean_y": road_y / float(road) if road > 0 else -1.0,
		"shoulder_mean_y": shoulder_y / float(shoulder) if shoulder > 0 else -1.0,
		"road_mean_y_deuteranopia": road_deut / float(road) if road > 0 else -1.0,
		"shoulder_mean_y_deuteranopia": shoulder_deut / float(shoulder) if shoulder > 0 else -1.0,
	}
	result["contrast_ratio"] = contrast_ratio(result["road_mean_y"], result["shoulder_mean_y"])
	result["contrast_ratio_deuteranopia"] = contrast_ratio(
		result["road_mean_y_deuteranopia"], result["shoulder_mean_y_deuteranopia"]
	)
	var mean_linear := linear_sum / float(maxi(pixel_count, 1))
	var lab := oklab_linear(mean_linear)
	result["mean_oklab"] = [lab.x, lab.y, lab.z]
	return result


## WCAG-style ratio of two relative luminances; -1 when either is missing.
static func contrast_ratio(p_a: float, p_b: float) -> float:
	if p_a < 0.0 or p_b < 0.0:
		return -1.0
	return (maxf(p_a, p_b) + 0.05) / (minf(p_a, p_b) + 0.05)
