extends SceneTree
## ci-timeout: 300
## The presentation-only horizon ground (and the Riviera and Metro Sunset
## seas) on every catalogued
## course, built as RaceWorld builds it: 8 m frames, the baked description,
## the course look and the authored landmarks.
##
## Headless, so nothing is rendered; docs/evidence/riviera-horizon-20261206.md
## has the windowed captures and the void measurement. The checks read the
## built meshes and compare them with the ribbon, road strip, canonical 2 m
## road frames and landmark meshes. Pass `-- inject-failure` to prove a failing
## check exits nonzero.

const Common := preload("res://tools/course_look_lab/course_look_lab_common.gd")
const Checks := preload("res://tools/course_landmarks_common/horizon_checks.gd")
const Landmarks := preload("res://src/course/course_landmark_builder.gd")
const CourseLook := preload("res://src/course/course_look.gd")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const RivieraGeometry := preload("res://src/course/riviera_landmark_geometry.gd")
const MetroGeometry := preload("res://src/course/metro_landmark_geometry.gd")

const HORIZON_PATH := "res://src/course/course_horizon.gd"
const SCENERY_DIR := "res://content/courses/scenery/"
const SEA_VISTA_ID := "riviera.lm.sea_vista"
const DOCKS_ID := "metro_sunset.lm.container_cranes"
## Margin beside the road for the driving-corridor samples (the landmark
## corridor rule's road half width plus 3 m).
const CORRIDOR_MARGIN_M := 3.0
## The corridor samples use the analytic 2 m road, the ribbon the 8 m chords:
## allow 0.1 m of chord sag below the 0.6 m ground drop.
const CORRIDOR_CLEARANCE_M := 0.5
const TOLERANCE_M := 0.001
const MAX_TRIANGLES := 16000
const MIN_CHECKS := 90

var _horizon: Script = load(HORIZON_PATH) if ResourceLoader.exists(HORIZON_PATH) else null
var _checks := 0
var _failures: Array[String] = []
var _report := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check(_horizon != null, "CourseHorizon exists at " + HORIZON_PATH)
	if _horizon != null:
		for course_id in Common.COURSE_IDS:
			_check_course(course_id)
		_check_refusals()
	if OS.get_cmdline_user_args().has("inject-failure"):
		_check(false, "deliberate failure probe")
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("COURSE_HORIZON ", JSON.stringify({"pass": passed, "checks": _checks, "failed": _failures.size(),
		"courses": _report, "failures": _failures.slice(0, 60)}))
	quit(0 if passed else 1)


func _check(p_condition: bool, p_message: String) -> void:
	_checks += 1
	if not p_condition:
		_failures.append(p_message)


func _check_course(p_course_id: String) -> void:
	var built := _build(p_course_id)
	_check(bool(built["ok"]), "%s horizon builds: %s" % [p_course_id, str(built.get("error", ""))])
	if not bool(built["ok"]):
		return
	var horizon: Dictionary = built["horizon"]
	var root: Node3D = horizon["root"]
	var description: CourseSceneBaker.SceneDescription = built["scene"]
	var summary: Dictionary = horizon["summary"]
	var record := {"triangles": summary.get("triangles"), "surfaces": summary.get("surfaces")}
	_check(str(description.digest) == str(built["digest_before"]), "%s: scene description digest unchanged by the horizon" % p_course_id)
	_check(root.name == "CourseHorizon" and bool(root.get_meta(&"visual_only", false)), "%s: visual-only CourseHorizon root" % p_course_id)
	_check(root.find_children("*", "CollisionObject3D", true, false).is_empty()
		and root.find_children("*", "CollisionShape3D", true, false).is_empty()
		and int(summary.get("collision_bodies", -1)) == 0, "%s: no collision bodies or shapes" % p_course_id)
	var meshes := root.find_children("*", "MeshInstance3D", true, false)
	var culled_never := not meshes.is_empty()
	for node in meshes:
		var mesh := node as MeshInstance3D
		culled_never = culled_never and mesh.visibility_range_begin == 0.0 and mesh.visibility_range_end == 0.0 \
			and mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and mesh.mesh.get_surface_count() == 1
	_check(culled_never, "%s: every horizon mesh is one surface with no visibility range and no shadow casting" % p_course_id)
	_check(meshes.size() <= 2 and int(summary.get("triangles", INF)) <= MAX_TRIANGLES,
		"%s: at most two draws and %d triangles (%s)" % [p_course_id, MAX_TRIANGLES, str(summary.get("triangles"))])

	var again := _build(p_course_id)
	_check(bool(again["ok"]) and Checks.digest(root) == Checks.digest(again["horizon"]["root"]),
		"%s: two independent builds are identical" % p_course_id)
	if bool(again["ok"]):
		(again["horizon"]["root"] as Node).free()
		(again["landmarks"] as Node).free()

	var land := Checks.HeightField.new(root.get_node_or_null("Land") as MeshInstance3D)
	_check(not land.xs.is_empty(), "%s: land mesh exists" % p_course_id)
	# Land fully under the sea is not emitted; there the sea is the surface.
	var ground: Array = [land]
	if root.get_node_or_null("Sea") != null:
		ground.append(Checks.HeightField.new(root.get_node("Sea") as MeshInstance3D))
	var far := Camera3D.new()
	var reach := far.far
	far.free()
	var road_bounds := _plan_bounds(built["canonical_frames"])
	_check(land.bounds.encloses(road_bounds.grow(reach)),
		"%s: ground reaches the %.0f m default far plane from every road sample" % [p_course_id, reach])
	var drop := float(_constant("TERRAIN_DROP_M"))
	var ribbon := Checks.clearance_below(ground, Checks.ribbon_points(description))
	_check(int(ribbon["covered"]) == int(ribbon["points"]) and float(ribbon["min_clearance_m"]) >= drop - TOLERANCE_M,
		"%s: ground at least %.2f m below every ribbon sample (min %.3f m at %s)" % [p_course_id, drop, float(ribbon["min_clearance_m"]), str(ribbon["worst"])])
	var road := Checks.clearance_below(ground, Checks.road_points(description))
	_check(int(road["covered"]) == int(road["points"]) and float(road["min_clearance_m"]) >= drop - TOLERANCE_M,
		"%s: ground at least %.2f m below every road strip sample (min %.3f m)" % [p_course_id, drop, float(road["min_clearance_m"])])
	var corridor := Checks.clearance_below(ground, Checks.corridor_points(built["canonical_frames"], CORRIDOR_MARGIN_M))
	_check(int(corridor["covered"]) == int(corridor["points"]) and float(corridor["min_clearance_m"]) >= CORRIDOR_CLEARANCE_M,
		"%s: ground stays %.1f m under the driving corridor plus %.0f m (min %.3f m at %s)" % [
			p_course_id, CORRIDOR_CLEARANCE_M, CORRIDOR_MARGIN_M, float(corridor["min_clearance_m"]), str(corridor["worst"])])
	var clearance := float(_constant("LANDMARK_CLEARANCE_M"))
	var upward := Checks.landmark_upward_points(built["landmarks"], float(_constant("UPWARD_NORMAL_Y")))
	var landmark := Checks.clearance_below([land], upward)
	_check(upward.is_empty() or float(landmark["min_clearance_m"]) >= clearance - TOLERANCE_M,
		"%s: ground at least %.2f m below every upward landmark face (min %.3f m)" % [p_course_id, clearance, float(landmark["min_clearance_m"])])
	record["ribbon_min_clearance_m"] = snappedf(float(ribbon["min_clearance_m"]), 0.001)
	record["road_min_clearance_m"] = snappedf(float(road["min_clearance_m"]), 0.001)
	record["corridor_min_clearance_m"] = snappedf(float(corridor["min_clearance_m"]), 0.001)
	record["corridor_samples"] = corridor["points"]
	record["landmark_min_clearance_m"] = snappedf(float(landmark["min_clearance_m"]), 0.001)
	record["landmark_samples_covered"] = landmark["covered"]
	if p_course_id == "course.riviera_run":
		_check_riviera_sea(root, land, built["landmarks"], built["canonical_frames"], record)
	elif p_course_id == "course.metro_sunset":
		_check_metro_sea(root, built["landmarks"], record)
	else:
		_check(root.get_node_or_null("Sea") == null, "%s: no sea" % p_course_id)
	_report[p_course_id] = record
	root.free()
	(built["landmarks"] as Node).free()


## The open sea lies at the Riviera sea level, surrounds the sea vista's
## ends and far edge, and the land meets it between the ribbon edge and the
## vista's near edge along the sea-view straight.
func _check_riviera_sea(p_root: Node3D, p_land: Checks.HeightField, p_landmarks: Node3D, p_frames: Array, p_record: Dictionary) -> void:
	var sea := Checks.HeightField.new(p_root.get_node_or_null("Sea") as MeshInstance3D)
	_check(not sea.xs.is_empty(), "Riviera: sea mesh exists")
	var vista: Node3D = null
	for child in p_landmarks.get_children():
		if str(child.get_meta(&"authored_landmark_id", "")) == SEA_VISTA_ID:
			vista = child
	_check(vista != null, "Riviera: sea vista built")
	if sea.xs.is_empty() or vista == null:
		return
	var low := INF
	var high := -INF
	for vertex in sea.vertices:
		low = minf(low, vertex.y)
		high = maxf(high, vertex.y)
	var expected := RivieraGeometry.SEA_LEVEL_Y_M
	_check(high - low < TOLERANCE_M and absf(low - expected) < TOLERANCE_M,
		"Riviera: flat sea at the Riviera sea level (%.3f, expected %.3f)" % [low, expected])
	var footprint := _authored_footprint(SEA_VISTA_ID)
	var half_across := float(footprint.get("across_m", 0.0)) * 0.5
	var half_along := float(footprint.get("along_m", 0.0)) * 0.5
	_check(half_across > 0.0 and half_along > 0.0, "Riviera: sea vista footprint authored")
	var local := vista.transform.orthonormalized()
	var outside: Array[Vector2] = []
	for x in [half_across - 30.0, 0.0, -half_across + 30.0]:
		outside.append(Vector2(x, half_along + 40.0))
		outside.append(Vector2(x, -half_along - 40.0))
	for z in [-half_along * 0.5, 0.0, half_along * 0.5]:
		outside.append(Vector2(-half_across - 40.0, z))
	var open_water := 0
	for point in outside:
		var world := local * Vector3(point.x, 0.0, point.y)
		var ground := p_land.height(world.x, world.z)
		if not is_nan(sea.height(world.x, world.z)) and (is_nan(ground) or ground < low):
			open_water += 1
	_check(open_water == outside.size(), "Riviera: open sea beyond both vista ends and its far edge (%d of %d)" % [open_water, outside.size()])
	# Along the sea-view straight beside the vista, the land is above the sea
	# just past the ribbon edge and under it before the vista's near edge.
	var shore_hits := 0
	var straight := 0
	for frame: Dictionary in p_frames:
		if str(frame["section_id"]) != "riviera.16_sea_view_straight":
			continue
		var position: Vector3 = frame["position"]
		var left := -(frame["right"] as Vector3)
		var vista_local := local.affine_inverse() * position
		if absf(vista_local.z) > half_along:
			continue
		straight += 1
		var near := position + left * (float(frame["width_m"]) * 0.5 + 25.0)
		var before_vista := position + left * 74.0
		var near_ground := p_land.height(near.x, near.z)
		var before_ground := p_land.height(before_vista.x, before_vista.z)
		if near_ground > low and (is_nan(before_ground) or before_ground < low):
			shore_hits += 1
	_check(straight > 0 and shore_hits == straight,
		"Riviera: land meets the sea between the ribbon edge and the vista along the sea-view straight (%d of %d)" % [shore_hits, straight])
	p_record["sea_level_y"] = snappedf(low, 0.001)
	p_record["vista_open_water_samples"] = open_water
	p_record["shore_samples"] = shore_hits


## The harbour water lies flat under the container docks' road datum.
func _check_metro_sea(p_root: Node3D, p_landmarks: Node3D, p_record: Dictionary) -> void:
	var sea := Checks.HeightField.new(p_root.get_node_or_null("Sea") as MeshInstance3D)
	_check(not sea.xs.is_empty(), "Metro: harbour sea mesh exists")
	var docks: Node3D = null
	for child in p_landmarks.get_children():
		if str(child.get_meta(&"authored_landmark_id", "")) == DOCKS_ID:
			docks = child
	_check(docks != null, "Metro: container docks built")
	if sea.xs.is_empty() or docks == null:
		return
	var low := INF
	var high := -INF
	for vertex in sea.vertices:
		low = minf(low, vertex.y)
		high = maxf(high, vertex.y)
	var expected := docks.transform.origin.y - MetroGeometry.HARBOUR_WATER_BELOW_DATUM_M
	_check(high - low < TOLERANCE_M and absf(low - expected) < TOLERANCE_M,
		"Metro: flat harbour sea %.1f m under the docks datum (%.3f, expected %.3f)" % [
			MetroGeometry.HARBOUR_WATER_BELOW_DATUM_M, low, expected])
	p_record["sea_level_y"] = snappedf(low, 0.001)


func _check_refusals() -> void:
	var refused: Dictionary = _horizon.call("build", null, null, null, null)
	_check(not bool(refused["ok"]) and refused["root"] == null, "non-table input is refused without a root")
	var built := _build("course.metro_sunset", false)
	_check(bool(built["ok"]) == false and str(built.get("error", "")).contains(DOCKS_ID),
		"Metro without its landmarks is refused for want of the docks: " + str(built.get("error", "")))
	# Riviera's sea is a world level, so it needs no landmark.
	var riviera := _build("course.riviera_run", false)
	var level := float(((riviera.get("horizon", {}) as Dictionary).get("summary", {}) as Dictionary).get("sea", {}).get("level_y", NAN))
	_check(bool(riviera["ok"]) and absf(level - RivieraGeometry.SEA_LEVEL_Y_M) < TOLERANCE_M,
		"Riviera without its landmarks builds its sea at the Riviera sea level: " + str(riviera.get("error", level)))
	if bool(riviera["ok"]):
		(riviera["horizon"]["root"] as Node).free()


## RaceWorld's pipeline: 8 m frames, the baked description, the look and the
## landmarks, plus the canonical 2 m frames for the corridor samples.
func _build(p_course_id: String, p_with_landmarks := true) -> Dictionary:
	var course := Common.build_course(p_course_id)
	if not bool(course["ok"]):
		return {"ok": false, "error": str(course["error"])}
	var entry := Common.catalog_entry(p_course_id)
	var parsed := RoadSource.parse_json(FileAccess.get_file_as_string("res://" + str(entry["source_path"])))
	var landmarks: Node3D = null
	if p_with_landmarks:
		var text := FileAccess.get_file_as_string(SCENERY_DIR + p_course_id.trim_prefix("course.") + ".json")
		var built := Landmarks.build_for_course(text, parsed["document"])
		if not bool(built["ok"]):
			return {"ok": false, "error": "landmarks: " + str(built["error"])}
		landmarks = built["root"]
	var look := CourseLook.load_look(p_course_id)
	var digest_before := str(course["scene"].digest)
	var horizon: Dictionary = _horizon.call("build", course["table"], course["scene"], look["look"], landmarks)
	if not bool(horizon["ok"]):
		if landmarks != null:
			landmarks.free()
		return {"ok": false, "error": str(horizon["error"])}
	var sampled := Sampler.build_uniform_table(parsed["document"], Scenery.DEFAULT_CORRIDOR_SAMPLE_SPACING_M)
	var canonical: Frames.FrameTable = Frames.build_closed_frame_table(sampled["table"])["frame_table"]
	return {"ok": true, "scene": course["scene"], "horizon": horizon, "landmarks": landmarks,
		"digest_before": digest_before, "canonical_frames": canonical.frames}


func _constant(p_name: String) -> Variant:
	return _horizon.get_script_constant_map().get(p_name)


func _authored_footprint(p_id: String) -> Dictionary:
	var parsed := Scenery.parse_json(FileAccess.get_file_as_string(SCENERY_DIR + "riviera_run.json"))
	for record: Dictionary in parsed["recipe"].to_dictionary()["landmarks"]:
		if str(record["landmark_id"]) == p_id:
			return record["footprint_m"]
	return {}


func _plan_bounds(p_frames: Array) -> Rect2:
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for frame: Dictionary in p_frames:
		var position: Vector3 = frame["position"]
		low = low.min(Vector2(position.x, position.z))
		high = high.max(Vector2(position.x, position.z))
	return Rect2(low, high - low)
