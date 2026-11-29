extends SceneTree
## Headless diagnostic for the M2.1 road-strip seam support gap.
##
## Builds real fixtures through
## RoadSourceDocument -> RoadArcSampler -> RoadTransportFrame -> RoadStripBaker,
## instantiates each chunk's real ConcavePolygonShape3D under separate
## Node3D containers, and calls the real GroundSupportProbe.probe() with real
## Jolt rays. The measured support outcomes are gated, not merely reported.
##
## Scenario families:
##   * banked_bend_fixed: the original fixed-pose gate on the committed
##     banked-bend fixture, world-upright and car-rolled, at one segment per
##     chunk and a single-chunk control;
##   * swept_driving: the probe body really translated along the banked bend at
##     a constant 10 m/s, one support sample per 60 Hz tick, at one segment
##     per chunk and a single-chunk control;
##   * tight_curvature: an authored 16 m radius arc with approach and exit,
##     exact shared rows at centre and lateral fractions;
##   * rapid_grade: the committed near-vertical grade fixture, exact shared
##     rows, where the probe's legal-normal envelope excludes the wall;
##   * closed_loop: the committed sharp-cornered closed fixture (real-path
##     refusals) plus an authored constant-radius closed loop for the
##     loop-closure row and interior shared rows.
##
## The measured outcomes are support evidence only. They are not M2.1
## acceptance, not a car-dynamics result and not a drivability claim.

const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const RoadStripBaker := preload("res://src/course/road_strip_baker.gd")
const GroundSupportProbe := preload("res://src/simulation/ground_support_probe.gd")

const BANKED_BEND_FIXTURE := "res://tools/road_frame_lab/fixtures/road_frame_open_banked_bend.json"
const RAPID_GRADE_FIXTURE := "res://tools/road_frame_lab/fixtures/road_frame_open_rapid_grade.json"
const GIVEN_CLOSED_LOOP_FIXTURE := "res://tools/road_frame_lab/fixtures/road_frame_closed_loop.json"
const TIGHT_ARC_FIXTURE := "res://tools/road_strip_seam_lab/fixtures/road_strip_seam_tight_arc.json"
const ROUNDED_CLOSED_LOOP_FIXTURE := "res://tools/road_strip_seam_lab/fixtures/road_strip_seam_closed_loop.json"
## The committed rounded non-planar closed source, used for the true
## closed-chunk closure-seam measurement.
const ROUNDED_CLOSED_FRAME_FIXTURE := "res://tools/road_frame_lab/fixtures/road_frame_closed_loop_rounded.json"

const SPACING_M := 2.0
const K_VALUES := [1, 1024]
## A car on a banked section is rolled with the road, and the footprint
## spread that can refuse a pose depends on that attitude, so the
## per-segment configuration is also measured with the hull rolled onto the
## authored bank. The single-chunk control keeps the world-upright pose set.
const ROLLED_K_VALUES := [1]
const LATERAL_FRACTIONS := [-0.4, -0.2, 0.0, 0.2, 0.4]
const FORWARD_OFFSETS := [0.0, 0.001]
const HEIGHT_ABOVE_M := 0.5
const SETTLE_FRAMES := 10
const DESTROY_FRAMES := 8

const SWEPT_K_VALUES := [1, 1024]
const SWEPT_SPEED_MPS := 10.0
const SWEPT_FPS := 60.0
const SWEPT_ROW_TOLERANCE_M := 0.001

const MAX_POSES := 10000
const MAX_RAYS := 50000

const MODE_WORLD := "world_upright"
const MODE_ROAD := "road_frame"


class Probe extends RefCounted:
	var cases := 0
	var checks := 0
	var failures: Array[String] = []

	func check(condition: bool, message: String) -> bool:
		checks += 1
		if condition:
			return true
		failures.append(message)
		return false

	func equal(actual: Variant, expected: Variant, message: String) -> bool:
		return check(
			actual == expected,
			"%s (got %s expected %s)" % [message, str(actual), str(expected)]
		)

	func snapshot() -> Dictionary:
		return {"cases": cases, "checks": checks, "failed": failures.size()}

	func summary() -> Dictionary:
		return {
			"cases": cases,
			"checks": checks,
			"failed": failures.size(),
			"pass": failures.is_empty(),
		}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var probe := Probe.new()
	var config := GroundSupportProbe.Config.new()
	var box := BoxShape3D.new()
	box.size = config.hull_size_m

	var body := CharacterBody3D.new()
	body.name = "SeamProbeBody"
	body.collision_layer = 1
	body.collision_mask = 1
	var body_shape_node := CollisionShape3D.new()
	body_shape_node.shape = box
	body.add_child(body_shape_node)
	body.position = Vector3.ZERO
	root.add_child(body)

	var global_before := probe.snapshot()
	probe.check(config.is_valid(), "default GroundSupportProbe.Config is valid")
	probe.check(
		box.size.distance_to(config.hull_size_m) <= 1e-6,
		"BoxShape3D matches the default config hull"
	)
	probe.check(
		ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics",
		"physics backend is Jolt"
	)
	var scenario_summaries: Array = [
		_summary_for("global", probe, global_before),
	]
	var metrics_list: Array = []

	var banked_table := _load_frame_table(BANKED_BEND_FIXTURE, probe, "banked-bend")
	if banked_table != null:
		var banked := await _scenario_banked_bend_fixed(probe, body, box, config, banked_table)
		scenario_summaries.append(banked.summary)
		metrics_list.append_array(banked.metrics)
		var swept := await _scenario_swept_driving(probe, body, box, config, banked_table)
		scenario_summaries.append(swept.summary)
		metrics_list.append_array(swept.metrics)

	var tight_table := _load_frame_table(TIGHT_ARC_FIXTURE, probe, "tight-arc")
	if tight_table != null:
		var tight := await _scenario_tight_curvature(probe, body, box, config, tight_table)
		scenario_summaries.append(tight.summary)
		metrics_list.append_array(tight.metrics)

	var grade_table := _load_frame_table(RAPID_GRADE_FIXTURE, probe, "rapid-grade")
	if grade_table != null:
		var grade := await _scenario_rapid_grade(probe, body, box, config, grade_table)
		scenario_summaries.append(grade.summary)
		metrics_list.append_array(grade.metrics)

	var closed := await _scenario_closed_loop(probe, body, box, config)
	scenario_summaries.append(closed.summary)
	metrics_list.append_array(closed.metrics)

	var closed_chunk := await _scenario_closed_chunk_closure(probe, body, box, config)
	scenario_summaries.append(closed_chunk.summary)
	metrics_list.append_array(closed_chunk.metrics)

	var total_poses := 0
	var total_rays := 0
	for m in metrics_list:
		if m.has("pose_count"):
			total_poses += int(m["pose_count"])
		if m.has("ray_count"):
			total_rays += int(m["ray_count"])
	probe.check(total_poses <= MAX_POSES, "total poses <= %d (got %d)" % [MAX_POSES, total_poses])
	probe.check(total_rays <= MAX_RAYS, "total rays <= %d (got %d)" % [MAX_RAYS, total_rays])

	# The fixture-pipeline checks and the work-cap checks sit outside any one
	# scenario; report them as their own line so the scenario counts sum to the
	# total.
	var attributed_checks := 0
	var attributed_failed := 0
	for s in scenario_summaries:
		attributed_checks += int(s["checks"])
		attributed_failed += int(s["failed"])
	scenario_summaries.append({
		"name": "harness",
		"cases": 0,
		"checks": probe.checks - attributed_checks,
		"failed": probe.failures.size() - attributed_failed,
		"pass": probe.failures.size() == attributed_failed,
	})

	root.remove_child(body)
	body.free()

	_finish(probe, scenario_summaries, metrics_list, total_poses, total_rays)


# --- Scenario: banked bend fixed poses (original gate) ------------------------


func _scenario_banked_bend_fixed(
	probe: Probe,
	body: CharacterBody3D,
	box: BoxShape3D,
	config: GroundSupportProbe.Config,
	frame_table: RoadTransportFrame.FrameTable
) -> Dictionary:
	var before := probe.snapshot()
	var frames: Array = frame_table.frames
	var segment_count := frames.size() - 1
	var interior_indices: Array[int] = []
	for i in range(1, frames.size() - 1):
		interior_indices.append(i)

	var metrics_list: Array = []
	for k in K_VALUES:
		probe.cases += 1
		var bake_result := RoadStripBaker.bake_open_strip(
			frame_table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: k}
		)
		probe.check(bool(bake_result.get("ok", false)), "banked-bend bake ok for k=%d" % k)
		if not bool(bake_result.get("ok", false)):
			metrics_list.append({
				"scenario": "banked_bend_fixed",
				"k": k,
				"error": str(bake_result.get("error", "")),
			})
			continue
		var chunks: Array = bake_result["chunks"]
		var expected_chunks := segment_count if k == 1 else 1
		probe.equal(chunks.size(), expected_chunks, "banked-bend chunk count for k=%d" % k)

		var stage := _build_stage(k, chunks)
		await _await_frames(SETTLE_FRAMES)

		for rolled in [false, true]:
			if rolled and not ROLLED_K_VALUES.has(k):
				continue
			probe.cases += 1
			var pose_metrics := _run_probes(
				probe, body, box, config, frames, interior_indices, chunks, k, rolled
			)
			pose_metrics["scenario"] = "banked_bend_fixed"
			pose_metrics["chunk_count"] = chunks.size()
			metrics_list.append(pose_metrics)

		_destroy_stage(stage)
		await _await_frames(DESTROY_FRAMES)

	# Asserted remeasurement. The collision-only seam slivers must leave no
	# centre miss and no ungrounded pose at the exact shared rows, both in the
	# world-upright pose set and in the car-rolled set on the banked section,
	# and the single-chunk control must stay clean as well. These gates are what
	# turn the earlier reported baseline into a regression test: the pre-remedy
	# candidate reported 26 centre misses and 11 ungrounded poses at k=1.
	for m in metrics_list:
		if not m.has("center_miss_count"):
			continue
		var label := "banked_bend_fixed k=%d%s" % [
			int(m["k"]), " car-rolled" if bool(m.get("rolled", false)) else ""
		]
		probe.equal(
			int(m["center_miss_count"]),
			0,
			label + " centre ray misses at exact shared rows"
		)
		probe.equal(
			int(m["ungrounded_count"]),
			0,
			label + " ungrounded poses at exact shared rows"
		)

	return {"summary": _summary_for("banked_bend_fixed", probe, before), "metrics": metrics_list}


# --- Scenario: swept driving -------------------------------------------------


func _scenario_swept_driving(
	probe: Probe,
	body: CharacterBody3D,
	box: BoxShape3D,
	config: GroundSupportProbe.Config,
	frame_table: RoadTransportFrame.FrameTable
) -> Dictionary:
	var before := probe.snapshot()
	var frames: Array = frame_table.frames
	var segment_count := frames.size() - 1
	var metrics_list: Array = []

	for k in SWEPT_K_VALUES:
		probe.cases += 1
		var bake_result := RoadStripBaker.bake_open_strip(
			frame_table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: k}
		)
		probe.check(bool(bake_result.get("ok", false)), "swept bake ok for k=%d" % k)
		if not bool(bake_result.get("ok", false)):
			metrics_list.append({
				"scenario": "swept_driving",
				"k": k,
				"error": str(bake_result.get("error", "")),
			})
			continue
		var chunks: Array = bake_result["chunks"]
		var expected_chunks := segment_count if k == 1 else 1
		probe.equal(chunks.size(), expected_chunks, "swept chunk count for k=%d" % k)
		var m := await _measure_swept(body, box, config, frames, k, chunks)
		m["scenario"] = "swept_driving"
		m["chunk_count"] = chunks.size()
		metrics_list.append(m)

	for m in metrics_list:
		if not m.has("center_miss_count"):
			continue
		var label := "swept_driving k=%d" % int(m["k"])
		probe.equal(int(m["center_miss_count"]), 0, label + " centre misses over swept poses")
		probe.equal(int(m["ungrounded_count"]), 0, label + " ungrounded swept poses")
		probe.equal(int(m["rejected_count"]), 0, label + " rejected swept probes")
		probe.check(
			int(m["straddle_pose_count"]) > 0,
			label + " includes a hull-straddling shared-row pose"
		)
		probe.check(
			float(m["min_shared_row_distance_m"]) <= SWEPT_ROW_TOLERANCE_M,
			label + " samples a pose on a shared row"
		)
		probe.check(float(m["translation_m"]) > 0.0, label + " body translated along the road")

	return {"summary": _summary_for("swept_driving", probe, before), "metrics": metrics_list}


func _measure_swept(
	body: CharacterBody3D,
	box: BoxShape3D,
	config: GroundSupportProbe.Config,
	frames: Array,
	k: int,
	chunks: Array
) -> Dictionary:
	var stage := _build_stage(k, chunks)
	await _await_frames(SETTLE_FRAMES)

	var tick_m := SWEPT_SPEED_MPS / SWEPT_FPS
	var total_length := float(frames[frames.size() - 1]["s"])
	var tick_count := int(total_length / tick_m)
	var center_miss_count := 0
	var ungrounded_count := 0
	var rejected_count := 0
	var legal_support_count := 0
	var min_row_distance := 1e9
	var straddle_count := 0
	var half_length := 0.5 * float(config.hull_size_m.z)

	for tick in range(tick_count):
		var s := float(tick) * tick_m
		body.global_transform = _pose_at(frames, s)
		await physics_frame
		var result := GroundSupportProbe.probe(body, box, config, body.global_transform)
		if result.status != GroundSupportProbe.Status.OK:
			rejected_count += 1
		else:
			if not result.center_supported:
				center_miss_count += 1
			if not result.grounded:
				ungrounded_count += 1
			if result.support_count > 0:
				legal_support_count += 1
		var row_distance := _nearest_shared_row_distance(frames, s)
		min_row_distance = minf(min_row_distance, row_distance)
		if row_distance <= half_length:
			straddle_count += 1

	_destroy_stage(stage)
	await _await_frames(DESTROY_FRAMES)

	if min_row_distance > 1e8:
		min_row_distance = 0.0
	return {
		"kind": "swept",
		"k": k,
		"speed_mps": SWEPT_SPEED_MPS,
		"fixed_fps": SWEPT_FPS,
		"tick_count": tick_count,
		"pose_count": tick_count,
		"ray_count": tick_count * 5,
		"translation_m": float(tick_count) * tick_m,
		"center_miss_count": center_miss_count,
		"ungrounded_count": ungrounded_count,
		"rejected_count": rejected_count,
		"legal_support_count": legal_support_count,
		"min_shared_row_distance_m": min_row_distance,
		"straddle_pose_count": straddle_count,
	}


func _pose_at(frames: Array, s: float) -> Transform3D:
	var index := 0
	for i in range(frames.size() - 1):
		if float(frames[i]["s"]) <= s and s <= float(frames[i + 1]["s"]):
			index = i
			break
	var a: Dictionary = frames[index]
	var b: Dictionary = frames[index + 1]
	var sa := float(a["s"])
	var sb := float(b["s"])
	var t := 0.0
	if sb > sa:
		t = clampf((s - sa) / (sb - sa), 0.0, 1.0)
	var position: Vector3 = (a["position"] as Vector3).lerp(b["position"], t)
	var right: Vector3 = (a["right"] as Vector3).lerp(b["right"], t)
	var forward: Vector3 = (a["forward"] as Vector3).lerp(b["forward"], t)
	forward = forward.normalized()
	right = (right - forward * right.dot(forward)).normalized()
	var up: Vector3 = right.cross(forward)
	var basis := Basis(right, up, -forward)
	return Transform3D(basis, position + up * HEIGHT_ABOVE_M)


func _nearest_shared_row_distance(frames: Array, s: float) -> float:
	var best := 1e9
	for i in range(1, frames.size() - 1):
		best = minf(best, absf(float(frames[i]["s"]) - s))
	return best


# --- Scenario: tight curvature ------------------------------------------------


func _scenario_tight_curvature(
	probe: Probe,
	body: CharacterBody3D,
	box: BoxShape3D,
	config: GroundSupportProbe.Config,
	frame_table: RoadTransportFrame.FrameTable
) -> Dictionary:
	var before := probe.snapshot()
	var frames: Array = frame_table.frames
	var segment_count := frames.size() - 1
	var interior_indices: Array[int] = []
	for i in range(1, frames.size() - 1):
		interior_indices.append(i)

	var metrics_list: Array = []
	for k in K_VALUES:
		probe.cases += 1
		var bake_result := RoadStripBaker.bake_open_strip(
			frame_table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: k}
		)
		probe.check(bool(bake_result.get("ok", false)), "tight-arc bake ok for k=%d" % k)
		if not bool(bake_result.get("ok", false)):
			metrics_list.append({
				"scenario": "tight_curvature",
				"k": k,
				"error": str(bake_result.get("error", "")),
			})
			continue
		var chunks: Array = bake_result["chunks"]
		var expected_chunks := segment_count if k == 1 else 1
		probe.equal(chunks.size(), expected_chunks, "tight-arc chunk count for k=%d" % k)

		var stage := _build_stage(k, chunks)
		await _await_frames(SETTLE_FRAMES)
		for mode in [MODE_WORLD, MODE_ROAD]:
			probe.cases += 1
			var m := _measure_exact_rows(
				body, box, config, frames, interior_indices, k, mode
			)
			m["scenario"] = "tight_curvature"
			m["chunk_count"] = chunks.size()
			metrics_list.append(m)
		_destroy_stage(stage)
		await _await_frames(DESTROY_FRAMES)

	for m in metrics_list:
		if not m.has("center_miss_count"):
			continue
		var label := "tight_curvature k=%d %s" % [int(m["k"]), str(m["mode"])]
		probe.equal(int(m["center_miss_count"]), 0, label + " centre misses at exact shared rows")
		probe.equal(int(m["ungrounded_count"]), 0, label + " ungrounded poses at exact shared rows")
		probe.equal(
			int(m["center_ray_hit_count"]),
			int(m["pose_count"]),
			label + " every exact-row centre ray hits the collision surface"
		)

	return {"summary": _summary_for("tight_curvature", probe, before), "metrics": metrics_list}


# --- Scenario: rapid grade ----------------------------------------------------


func _scenario_rapid_grade(
	probe: Probe,
	body: CharacterBody3D,
	box: BoxShape3D,
	config: GroundSupportProbe.Config,
	frame_table: RoadTransportFrame.FrameTable
) -> Dictionary:
	var before := probe.snapshot()
	var frames: Array = frame_table.frames
	var segment_count := frames.size() - 1
	var interior_indices: Array[int] = []
	for i in range(1, frames.size() - 1):
		interior_indices.append(i)

	var metrics_list: Array = []
	for k in K_VALUES:
		probe.cases += 1
		var bake_result := RoadStripBaker.bake_open_strip(
			frame_table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: k}
		)
		probe.check(bool(bake_result.get("ok", false)), "rapid-grade bake ok for k=%d" % k)
		if not bool(bake_result.get("ok", false)):
			metrics_list.append({
				"scenario": "rapid_grade",
				"k": k,
				"error": str(bake_result.get("error", "")),
			})
			continue
		var chunks: Array = bake_result["chunks"]
		var expected_chunks := segment_count if k == 1 else 1
		probe.equal(chunks.size(), expected_chunks, "rapid-grade chunk count for k=%d" % k)

		var stage := _build_stage(k, chunks)
		await _await_frames(SETTLE_FRAMES)
		for mode in [MODE_WORLD, MODE_ROAD]:
			probe.cases += 1
			var m := _measure_exact_rows(
				body, box, config, frames, interior_indices, k, mode
			)
			m["scenario"] = "rapid_grade"
			m["chunk_count"] = chunks.size()
			metrics_list.append(m)
		_destroy_stage(stage)
		await _await_frames(DESTROY_FRAMES)

	# The grade is a near-vertical wall: the probe's legal-normal envelope
	# (world-up dot >= min_up_dot) excludes it, so a centre miss here is not a
	# seam-support failure. The geometric seam is still measured by the raw
	# rays, which must all hit the collision surface at the exact shared rows.
	var max_up_dot := 0.0
	for fi in interior_indices:
		max_up_dot = maxf(max_up_dot, float((frames[fi]["up"] as Vector3).dot(Vector3.UP)))
	probe.check(
		max_up_dot < config.min_up_dot,
		"rapid-grade road normal is outside the probe legal-normal envelope"
	)

	for m in metrics_list:
		if not m.has("center_miss_count"):
			continue
		var label := "rapid_grade k=%d %s" % [int(m["k"]), str(m["mode"])]
		if str(m["mode"]) == MODE_WORLD:
			probe.equal(
				int(m["center_ray_hit_count"]),
				int(m["pose_count"]),
				label + " every exact-row centre ray hits the collision surface"
			)
			probe.equal(
				int(m["legal_support_count"]),
				0,
				label + " no legal ground support on the near-vertical grade"
			)
		else:
			probe.equal(
				int(m["rejected_count"]),
				int(m["pose_count"]),
				label + " road-frame probes refused by the upright gate"
			)

	return {"summary": _summary_for("rapid_grade", probe, before), "metrics": metrics_list}


# --- Scenario: closed loop ----------------------------------------------------


func _scenario_closed_loop(
	probe: Probe,
	body: CharacterBody3D,
	box: BoxShape3D,
	config: GroundSupportProbe.Config
) -> Dictionary:
	var before := probe.snapshot()
	var metrics_list: Array = []

	# The committed closed fixture is sharp-cornered. Record what the real
	# path does with it: the open frame transport refuses closed tables, and
	# the derived open view is refused by the baker at the corner winding.
	probe.cases += 1
	var given_doc := _parse_document(GIVEN_CLOSED_LOOP_FIXTURE, probe, "given closed-loop")
	if given_doc != null:
		var given_table := _sample_document(given_doc, probe, "given closed-loop")
		if given_table != null:
			probe.check(given_table.closed, "given closed-loop fixture is closed")
			var given_frame := RoadTransportFrame.build_open_frame_table(given_table)
			probe.check(
				not bool(given_frame.get("ok", false))
				and str(given_frame.get("code_name", "")) == "closed_loop_unsupported",
				"given closed-loop fixture is refused by the open frame transport"
			)
			var given_derived := _derive_open_table(given_table)
			var given_derived_frame := RoadTransportFrame.build_open_frame_table(given_derived)
			if probe.check(
				bool(given_derived_frame.get("ok", false)),
				"derived open view of the given closed-loop fixture builds frames"
			):
				var given_bake := RoadStripBaker.bake_open_strip(
					given_derived_frame["frame_table"],
					{RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: 1}
				)
				probe.check(
					not bool(given_bake.get("ok", false))
					and str(given_bake.get("code_name", "")) == "flipped_triangle",
					"given closed-loop sharp corners are refused by the baker"
				)
				metrics_list.append({
					"scenario": "closed_loop_given",
					"given_frame_refusal": str(given_frame.get("code_name", "")),
					"derived_bake_refusal": str(given_bake.get("code_name", "")),
				})

	# The authored constant-radius closed loop closes cleanly and is baked as
	# a derived open strip, so the loop-closure row and the interior shared
	# rows can be measured with the real probe.
	probe.cases += 1
	var rounded_doc := _parse_document(ROUNDED_CLOSED_LOOP_FIXTURE, probe, "rounded closed-loop")
	if rounded_doc != null:
		var rounded_table := _sample_document(rounded_doc, probe, "rounded closed-loop")
		if rounded_table != null:
			probe.check(rounded_table.closed, "rounded closed-loop fixture is closed")
			var derived := _derive_open_table(rounded_table)
			var frame_result := RoadTransportFrame.build_open_frame_table(derived)
			if probe.check(
				bool(frame_result.get("ok", false)),
				"derived open view of the rounded closed-loop fixture builds frames"
			):
				var frame_table: RoadTransportFrame.FrameTable = frame_result["frame_table"]
				var frames: Array = frame_table.frames
				var segment_count := frames.size() - 1
				var interior_indices: Array[int] = []
				for i in range(1, frames.size() - 1):
					interior_indices.append(i)
				var first: Dictionary = frames[0]
				var last: Dictionary = frames[frames.size() - 1]
				probe.check(
					(last["position"] as Vector3).distance_to(first["position"]) <= 0.01,
					"rounded closed-loop closure position matches"
				)
				probe.check(
					(last["forward"] as Vector3).dot(first["forward"] as Vector3) >= 0.999,
					"rounded closed-loop closure tangent matches"
				)

				for k in K_VALUES:
					probe.cases += 1
					var bake_result := RoadStripBaker.bake_open_strip(
						frame_table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: k}
					)
					probe.check(
						bool(bake_result.get("ok", false)),
						"rounded closed-loop bake ok for k=%d" % k
					)
					if not bool(bake_result.get("ok", false)):
						metrics_list.append({
							"scenario": "closed_loop_rounded",
							"k": k,
							"error": str(bake_result.get("error", "")),
						})
						continue
					var chunks: Array = bake_result["chunks"]
					var expected_chunks := segment_count if k == 1 else 1
					probe.equal(
						chunks.size(), expected_chunks,
						"rounded closed-loop chunk count for k=%d" % k
					)
					var stage := _build_stage(k, chunks)
					await _await_frames(SETTLE_FRAMES)
					for mode in [MODE_WORLD, MODE_ROAD]:
						probe.cases += 1
						var m := _measure_exact_rows(
							body, box, config, frames, interior_indices, k, mode
						)
						m["scenario"] = "closed_loop_rounded"
						m["chunk_count"] = chunks.size()
						metrics_list.append(m)
					probe.cases += 1
					var closure := _measure_closure_rows(
						body, box, config, frames, k
					)
					closure["scenario"] = "closed_loop_closure"
					closure["chunk_count"] = chunks.size()
					metrics_list.append(closure)
					_destroy_stage(stage)
					await _await_frames(DESTROY_FRAMES)

	for m in metrics_list:
		if not m.has("center_miss_count"):
			continue
		if str(m.get("scenario", "")) == "closed_loop_closure":
			var closure_label := "closed_loop_closure k=%d" % int(m["k"])
			probe.equal(
				int(m["center_miss_count"]),
				0,
				closure_label + " centre misses at the loop-closure row"
			)
			probe.equal(
				int(m["ungrounded_count"]),
				0,
				closure_label + " ungrounded poses at the loop-closure row"
			)
			continue
		var label := "closed_loop_rounded k=%d %s" % [int(m["k"]), str(m["mode"])]
		probe.equal(int(m["center_miss_count"]), 0, label + " centre misses at exact shared rows")
		probe.equal(int(m["ungrounded_count"]), 0, label + " ungrounded poses at exact shared rows")
		probe.equal(
			int(m["center_ray_hit_count"]),
			int(m["pose_count"]),
			label + " every exact-row centre ray hits the collision surface"
		)

	return {"summary": _summary_for("closed_loop", probe, before), "metrics": metrics_list}


func _measure_closure_rows(
	body: CharacterBody3D,
	box: BoxShape3D,
	config: GroundSupportProbe.Config,
	frames: Array,
	k: int
) -> Dictionary:
	var indices: Array[int] = [0, frames.size() - 1]
	var center_miss_count := 0
	var ungrounded_count := 0
	var legal_support_count := 0
	var ray_hit_count := 0
	var center_ray_hit_count := 0
	var pose_count := 0
	for fi in indices:
		var frame: Dictionary = frames[fi]
		var position: Vector3 = frame["position"]
		var right: Vector3 = frame["right"]
		var width: float = float(frame["width_m"])
		for f in LATERAL_FRACTIONS:
			pose_count += 1
			var origin := position + right * (float(f) * width) + Vector3(0.0, HEIGHT_ABOVE_M, 0.0)
			var result := GroundSupportProbe.probe(
				body, box, config, Transform3D(Basis.IDENTITY, origin)
			)
			if result.status != GroundSupportProbe.Status.OK:
				continue
			if not result.center_supported:
				center_miss_count += 1
			if not result.grounded:
				ungrounded_count += 1
			if result.support_count > 0:
				legal_support_count += 1
			for detail in result.probes:
				if bool(detail["hit"]):
					ray_hit_count += 1
			if not result.probes.is_empty() and bool(result.probes[0]["hit"]):
				center_ray_hit_count += 1
	var first: Dictionary = frames[0]
	var last: Dictionary = frames[frames.size() - 1]
	return {
		"kind": "closure_rows",
		"k": k,
		"pose_count": pose_count,
		"ray_count": pose_count * 5,
		"center_miss_count": center_miss_count,
		"ungrounded_count": ungrounded_count,
		"legal_support_count": legal_support_count,
		"ray_hit_count": ray_hit_count,
		"center_ray_hit_count": center_ray_hit_count,
		"closure_position_delta_m": (last["position"] as Vector3).distance_to(
			first["position"] as Vector3
		),
		"closure_forward_dot": (last["forward"] as Vector3).dot(first["forward"] as Vector3),
	}


# --- Scenario: true closed-chunk closure seam --------------------------------


## Measures a true closed-chunk closure seam: the committed rounded
## non-planar closed source goes through the real
## RoadSourceDocument -> RoadArcSampler -> RoadTransportFrame.
## build_closed_frame_table() -> RoadStripBaker.bake_closed_strip() path, and
## the real probe measures centre and lateral support at the shared closure
## row and at the interior shared rows. A no-collision control repeats the
## closure-row poses with no stage and must miss.
func _scenario_closed_chunk_closure(
	probe: Probe,
	body: CharacterBody3D,
	box: BoxShape3D,
	config: GroundSupportProbe.Config
) -> Dictionary:
	var before := probe.snapshot()
	var metrics_list: Array = []

	probe.cases += 1
	var document := _parse_document(ROUNDED_CLOSED_FRAME_FIXTURE, probe, "rounded closed frame")
	if document == null:
		return {"summary": _summary_for("closed_chunk_closure", probe, before), "metrics": metrics_list}
	var table := _sample_document(document, probe, "rounded closed frame")
	if table == null:
		return {"summary": _summary_for("closed_chunk_closure", probe, before), "metrics": metrics_list}
	probe.check(table.closed, "rounded closed frame arc table is closed")
	var frame_result := RoadTransportFrame.build_closed_frame_table(table)
	if not probe.check(bool(frame_result.get("ok", false)), "rounded closed frame table builds"):
		return {"summary": _summary_for("closed_chunk_closure", probe, before), "metrics": metrics_list}
	var frame_table: RoadTransportFrame.FrameTable = frame_result["frame_table"]
	probe.check(frame_table.closed, "rounded closed frame table is closed")
	var frames: Array = frame_table.frames
	var row_count := frames.size() - 1
	probe.check(row_count >= 3, "rounded closed frame table has at least three unique rows")
	var seam: Dictionary = frame_table.closed_seam
	probe.equal(
		int(seam.get("start_index", -1)), 0,
		"closed chunk seam start index is the closure row"
	)
	probe.equal(
		int(seam.get("end_index", -1)), frames.size() - 1,
		"closed chunk seam end index is the duplicate seam row"
	)
	probe.check(
		float(seam.get("position_error_m", 1.0)) <= frame_table.closure_position_tolerance_m,
		"closed chunk seam position error is within tolerance"
	)

	var interior_indices: Array[int] = []
	for i in range(1, row_count):
		interior_indices.append(i)

	for k in K_VALUES:
		probe.cases += 1
		var bake_result := RoadStripBaker.bake_closed_strip(
			frame_table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: k}
		)
		probe.check(bool(bake_result.get("ok", false)), "closed chunk bake ok for k=%d" % k)
		if not bool(bake_result.get("ok", false)):
			metrics_list.append({
				"scenario": "closed_chunk_closure",
				"k": k,
				"error": str(bake_result.get("error", "")),
			})
			continue
		var chunks: Array = bake_result["chunks"]
		var expected_chunks := row_count if k == 1 else 1
		probe.equal(chunks.size(), expected_chunks, "closed chunk chunk count for k=%d" % k)
		var bake: RoadStripBaker.Bake = bake_result["bake"]
		probe.equal(int(bake.segment_count), row_count, "closed chunk segment count for k=%d" % k)

		var stage := _build_stage(k, chunks)
		await _await_frames(SETTLE_FRAMES)
		for mode in [MODE_WORLD, MODE_ROAD]:
			probe.cases += 1
			var interior := _measure_exact_rows(
				body, box, config, frames, interior_indices, k, mode
			)
			interior["scenario"] = "closed_chunk_interior"
			interior["chunk_count"] = chunks.size()
			metrics_list.append(interior)
			probe.cases += 1
			var closure := _measure_closed_closure_row(
				body, box, config, frame_table, k, mode
			)
			closure["scenario"] = "closed_chunk_closure"
			closure["chunk_count"] = chunks.size()
			metrics_list.append(closure)
		_destroy_stage(stage)
		await _await_frames(DESTROY_FRAMES)

		# No-collision control: the same closure-row poses with no stage must
		# miss, proving the zero-miss gates above are not vacuous.
		probe.cases += 1
		var bare := _measure_closed_closure_row(
			body, box, config, frame_table, k, MODE_WORLD
		)
		bare["scenario"] = "closed_chunk_closure_bare"
		bare["chunk_count"] = 0
		metrics_list.append(bare)

	for m in metrics_list:
		if not m.has("center_miss_count"):
			continue
		var scenario := str(m.get("scenario", ""))
		if scenario == "closed_chunk_closure_bare":
			probe.check(
				int(m["center_miss_count"]) > 0,
				"closed chunk no-collision control k=%d misses at the closure row" % int(m["k"])
			)
			continue
		if scenario == "closed_chunk_interior":
			var interior_label := "closed_chunk_interior k=%d %s" % [int(m["k"]), str(m["mode"])]
			probe.equal(int(m["center_miss_count"]), 0, interior_label + " centre misses at exact shared rows")
			probe.equal(int(m["ungrounded_count"]), 0, interior_label + " ungrounded poses at exact shared rows")
			continue
		var label := "closed_chunk_closure k=%d %s" % [int(m["k"]), str(m["mode"])]
		probe.equal(int(m["center_miss_count"]), 0, label + " centre misses at the closure row")
		probe.equal(int(m["ungrounded_count"]), 0, label + " ungrounded poses at the closure row")
		probe.equal(
			int(m["center_ray_hit_count"]), int(m["pose_count"]),
			label + " every closure-row centre ray hits the collision surface"
		)

	return {"summary": _summary_for("closed_chunk_closure", probe, before), "metrics": metrics_list}


func _measure_closed_closure_row(
	body: CharacterBody3D,
	box: BoxShape3D,
	config: GroundSupportProbe.Config,
	frame_table: RoadTransportFrame.FrameTable,
	k: int,
	mode: String
) -> Dictionary:
	var frames: Array = frame_table.frames
	var frame: Dictionary = frames[0]
	var position: Vector3 = frame["position"]
	var right: Vector3 = frame["right"]
	var width := float(frame["width_m"])
	var up := Vector3.UP
	var basis := Basis.IDENTITY
	if mode == MODE_ROAD:
		up = frame["up"]
		basis = frame["basis"]
	var center_miss_count := 0
	var ungrounded_count := 0
	var rejected_count := 0
	var legal_support_count := 0
	var ray_hit_count := 0
	var center_ray_hit_count := 0
	var pose_count := 0
	for f in LATERAL_FRACTIONS:
		pose_count += 1
		var origin := position + right * (float(f) * width) + up * HEIGHT_ABOVE_M
		var result := GroundSupportProbe.probe(body, box, config, Transform3D(basis, origin))
		if result.status != GroundSupportProbe.Status.OK:
			rejected_count += 1
			continue
		if not result.center_supported:
			center_miss_count += 1
		if not result.grounded:
			ungrounded_count += 1
		if result.support_count > 0:
			legal_support_count += 1
		for detail in result.probes:
			if bool(detail["hit"]):
				ray_hit_count += 1
		if not result.probes.is_empty() and bool(result.probes[0]["hit"]):
			center_ray_hit_count += 1
	var last: Dictionary = frames[frames.size() - 1]
	return {
		"kind": "closed_closure_row",
		"k": k,
		"mode": mode,
		"pose_count": pose_count,
		"ray_count": pose_count * 5,
		"center_miss_count": center_miss_count,
		"ungrounded_count": ungrounded_count,
		"rejected_count": rejected_count,
		"legal_support_count": legal_support_count,
		"ray_hit_count": ray_hit_count,
		"center_ray_hit_count": center_ray_hit_count,
		"closure_position_delta_m": (last["position"] as Vector3).distance_to(position),
		"closure_forward_dot": (last["forward"] as Vector3).dot(frame["forward"] as Vector3),
	}


# --- Shared measurement ------------------------------------------------------


func _measure_exact_rows(
	body: CharacterBody3D,
	box: BoxShape3D,
	config: GroundSupportProbe.Config,
	frames: Array,
	interior_indices: Array[int],
	k: int,
	mode: String
) -> Dictionary:
	var center_miss_count := 0
	var ungrounded_count := 0
	var rejected_count := 0
	var legal_support_count := 0
	var ray_hit_count := 0
	var center_ray_hit_count := 0
	var reason_counts: Dictionary = {}
	var hist: Array[int] = [0, 0, 0, 0, 0, 0]
	var dist_min := 1e9
	var dist_max := -1e9
	var dist_sum := 0.0
	var height_min := 1e9
	var height_max := -1e9
	var pose_count := 0

	for fi in interior_indices:
		var frame: Dictionary = frames[fi]
		var position: Vector3 = frame["position"]
		var right: Vector3 = frame["right"]
		var width: float = float(frame["width_m"])
		var basis: Basis = frame["basis"] if mode == MODE_ROAD else Basis.IDENTITY
		for f in LATERAL_FRACTIONS:
			var origin := position + right * (float(f) * width) + Vector3(0.0, HEIGHT_ABOVE_M, 0.0)
			var result := GroundSupportProbe.probe(body, box, config, Transform3D(basis, origin))
			pose_count += 1
			if result.status != GroundSupportProbe.Status.OK:
				rejected_count += 1
				continue
			if not result.center_supported:
				center_miss_count += 1
			if not result.grounded:
				ungrounded_count += 1
			if result.support_count > 0:
				legal_support_count += 1
			var sc := clampi(result.support_count, 0, 5)
			hist[sc] += 1
			if result.has_support:
				var d := float(result.support_distance_m)
				dist_min = minf(dist_min, d)
				dist_max = maxf(dist_max, d)
				dist_sum += d
				var h := float(result.support_height_m)
				height_min = minf(height_min, h)
				height_max = maxf(height_max, h)
			for detail in result.probes:
				if bool(detail["hit"]):
					ray_hit_count += 1
					var reason := str(detail["reason"])
					reason_counts[reason] = int(reason_counts.get(reason, 0)) + 1
			if result.status == GroundSupportProbe.Status.OK and not result.probes.is_empty():
				if bool(result.probes[0]["hit"]):
					center_ray_hit_count += 1

	var supported_poses := pose_count - hist[0] - rejected_count
	var dist_mean := 0.0
	if supported_poses > 0:
		dist_mean = dist_sum / float(supported_poses)
	if dist_min > 1e8:
		dist_min = 0.0
	if dist_max < -1e8:
		dist_max = 0.0
	if height_min > 1e8:
		height_min = 0.0
	if height_max < -1e8:
		height_max = 0.0

	return {
		"kind": "exact_rows",
		"k": k,
		"mode": mode,
		"exact_row_count": interior_indices.size(),
		"pose_count": pose_count,
		"ray_count": pose_count * 5,
		"center_miss_count": center_miss_count,
		"ungrounded_count": ungrounded_count,
		"rejected_count": rejected_count,
		"legal_support_count": legal_support_count,
		"ray_hit_count": ray_hit_count,
		"center_ray_hit_count": center_ray_hit_count,
		"reason_counts": reason_counts,
		"support_count_histogram": {
			"0": hist[0],
			"1": hist[1],
			"2": hist[2],
			"3": hist[3],
			"4": hist[4],
			"5": hist[5],
		},
		"support_distance_m": {
			"min": dist_min,
			"max": dist_max,
			"mean": dist_mean,
		},
		"support_height_m": {
			"min": height_min,
			"max": height_max,
		},
	}


# --- Banked-bend fixed-pose measurement (original gate) -----------------------


func _run_probes(
	probe: Probe,
	body: CharacterBody3D,
	box: BoxShape3D,
	config: GroundSupportProbe.Config,
	frames: Array,
	interior_indices: Array[int],
	chunks: Array,
	k: int,
	p_rolled: bool
) -> Dictionary:
	var center_miss_count := 0
	var ungrounded_count := 0
	var hist: Array[int] = [0, 0, 0, 0, 0, 0]
	var dist_min := 1e9
	var dist_max := -1e9
	var dist_sum := 0.0
	var height_min := 1e9
	var height_max := -1e9
	var normal_outlier_count := 0
	var distance_outlier_count := 0
	var outlier_poses: Array[int] = []
	var pose_count := 0
	var all_status_ok := true
	var all_five_queries := true

	for fi in interior_indices:
		var frame: Dictionary = frames[fi]
		var pos: Vector3 = frame["position"]
		var right: Vector3 = frame["right"]
		var forward: Vector3 = frame["forward"]
		var bank_basis: Basis = frame["basis"]
		var width: float = float(frame["width_m"])
		for f in LATERAL_FRACTIONS:
			for off in FORWARD_OFFSETS:
				var lateral_point := pos + right * (float(f) * width)
				var origin := lateral_point + Vector3(0.0, HEIGHT_ABOVE_M, 0.0) + forward * float(off)
				# A car on a banked section is rolled with the road, so the
				# car-rolled set senses along the road normal instead of world
				# down. The probe still gates the frame's own attitude.
				var transform := Transform3D(
					bank_basis if p_rolled else Basis.IDENTITY, origin
				)
				var result := GroundSupportProbe.probe(body, box, config, transform)
				pose_count += 1
				if result.status != GroundSupportProbe.Status.OK:
					all_status_ok = false
					probe.check(false, "probe rejected at k=%d pose %d" % [k, pose_count])
					continue
				if result.queries_used != 5:
					all_five_queries = false
				if not result.center_supported:
					center_miss_count += 1
				if not result.grounded:
					ungrounded_count += 1
				var sc := clampi(result.support_count, 0, 5)
				hist[sc] += 1
				if result.has_support:
					var d := float(result.support_distance_m)
					dist_min = minf(dist_min, d)
					dist_max = maxf(dist_max, d)
					dist_sum += d
					var h := float(result.support_height_m)
					height_min = minf(height_min, h)
					height_max = maxf(height_max, h)
					var is_outlier := false
					if d > 0.7:
						distance_outlier_count += 1
						is_outlier = true
					if result.support_normal.length() > 0.0:
						var up_dot := float(result.support_normal.dot(Vector3.UP))
						if up_dot < 0.9:
							normal_outlier_count += 1
							is_outlier = true
					if is_outlier and outlier_poses.size() < 32:
						outlier_poses.append(pose_count - 1)

	probe.check(all_status_ok, "all probe statuses OK for k=%d" % k)
	probe.check(all_five_queries, "all probes used 5 queries for k=%d" % k)

	var supported_poses := pose_count - hist[0]
	var dist_mean := 0.0
	if supported_poses > 0:
		dist_mean = dist_sum / float(supported_poses)
	if dist_min > 1e8:
		dist_min = 0.0
	if dist_max < -1e8:
		dist_max = 0.0
	if height_min > 1e8:
		height_min = 0.0
	if height_max < -1e8:
		height_max = 0.0

	var ray_count := pose_count * 5
	return {
		"k": k,
		"rolled": p_rolled,
		"pose_count": pose_count,
		"ray_count": ray_count,
		"center_miss_count": center_miss_count,
		"ungrounded_count": ungrounded_count,
		"support_count_histogram": {
			"0": hist[0],
			"1": hist[1],
			"2": hist[2],
			"3": hist[3],
			"4": hist[4],
			"5": hist[5],
		},
		"support_distance_m": {
			"min": dist_min,
			"max": dist_max,
			"mean": dist_mean,
		},
		"support_height_m": {
			"min": height_min,
			"max": height_max,
		},
		"outliers": {
			"distance_gt_0_7_count": distance_outlier_count,
			"normal_up_dot_lt_0_9_count": normal_outlier_count,
			"pose_indices": outlier_poses,
		},
	}


# --- Fixture and stage helpers -----------------------------------------------


func _parse_document(p_fixture: String, p_probe: Probe, p_label: String) -> RoadSourceDocument:
	var text := FileAccess.get_file_as_string(p_fixture)
	if text.is_empty():
		p_probe.check(false, p_label + " fixture is readable")
		return null
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		p_probe.check(false, p_label + " fixture parses as JSON object")
		return null
	var doc_result := RoadSourceDocument.parse_document(parsed)
	if not bool(doc_result.get("ok", false)):
		p_probe.check(
			false,
			p_label + " RoadSourceDocument parses: " + str(doc_result.get("error", ""))
		)
		return null
	return doc_result["document"]


func _sample_document(p_document, p_probe: Probe, p_label: String) -> RoadArcSampler.Table:
	var arc_result := RoadArcSampler.build_uniform_table(p_document, SPACING_M)
	if not bool(arc_result.get("ok", false)):
		p_probe.check(
			false,
			p_label + " RoadArcSampler builds: " + str(arc_result.get("error", ""))
		)
		return null
	return arc_result["table"]


func _derive_open_table(p_table: RoadArcSampler.Table) -> RoadArcSampler.Table:
	# The real open frame transport refuses closed tables because residual-roll
	# closure and seam matching are a later slice. For a planar constant-radius
	# loop the residual roll is zero, so the ordered samples are re-labelled as
	# an open table to let the real open pipeline measure the closure row and
	# the interior shared rows. This is a measurement adapter, not a closed
	# bake: the loop-closure row stays a terminal row of the open strip.
	var samples: Array = p_table.samples.duplicate(true)
	samples[0]["sample_role"] = "open_start"
	samples[samples.size() - 1]["sample_role"] = "open_end"
	return RoadArcSampler.Table.make(
		p_table.course_id,
		p_table.revision,
		false,
		p_table.sample_spacing_m,
		p_table.total_length_m,
		p_table.length_error_estimate_m,
		p_table.max_inversion_error_estimate_m,
		p_table.max_inversion_residual_m,
		p_table.options,
		p_table.span_tables,
		samples
	)


func _load_frame_table(
	p_fixture: String,
	p_probe: Probe,
	p_label: String
) -> RoadTransportFrame.FrameTable:
	var document := _parse_document(p_fixture, p_probe, p_label)
	if document == null:
		return null
	var table := _sample_document(document, p_probe, p_label)
	if table == null:
		return null
	var frame_result := RoadTransportFrame.build_open_frame_table(table)
	if not bool(frame_result.get("ok", false)):
		p_probe.check(
			false,
			p_label + " RoadTransportFrame builds: " + str(frame_result.get("error", ""))
		)
		return null
	p_probe.check(true, p_label + " pipeline builds at 2 m spacing")
	return frame_result["frame_table"]


func _build_stage(k: int, chunks: Array) -> Node3D:
	var stage := Node3D.new()
	stage.name = "SeamLabStageK%d" % k
	root.add_child(stage)
	for chunk_index in range(chunks.size()):
		var chunk: RoadStripBaker.Chunk = chunks[chunk_index]
		var body := StaticBody3D.new()
		body.name = "RoadStripChunk%d" % chunk_index
		body.collision_layer = 1
		body.collision_mask = 0
		var collision := CollisionShape3D.new()
		collision.shape = chunk.shape
		body.add_child(collision)
		stage.add_child(body)
	return stage


func _destroy_stage(stage: Node3D) -> void:
	if stage == null or not is_instance_valid(stage):
		return
	var parent := stage.get_parent()
	if parent != null:
		parent.remove_child(stage)
	stage.free()


func _await_frames(count: int) -> void:
	for _i in range(count):
		await physics_frame


func _summary_for(p_name: String, p_probe: Probe, p_before: Dictionary) -> Dictionary:
	var failed := p_probe.failures.size() - int(p_before["failed"])
	return {
		"name": p_name,
		"cases": p_probe.cases - int(p_before["cases"]),
		"checks": p_probe.checks - int(p_before["checks"]),
		"failed": failed,
		"pass": failed == 0,
	}


func _finish(
	probe: Probe,
	scenario_summaries: Array,
	metrics_list: Array,
	total_poses: int,
	total_rays: int
) -> void:
	var summary := probe.summary()
	var pass_flag := bool(summary["pass"])
	var full := {
		"schema": "roadstorm.road_strip_seam_lab.summary.v2",
		"spacing_m": SPACING_M,
		"pass": pass_flag,
		"cases": summary["cases"],
		"checks": summary["checks"],
		"checks_total": summary["checks"],
		"checks_failed": summary["failed"],
		"failed": summary["failed"],
		"total_poses": total_poses,
		"total_rays": total_rays,
		"scenarios": scenario_summaries,
		"metrics": metrics_list,
	}
	print("ROAD_STRIP_SEAM_LAB_SUMMARY ", JSON.stringify(full))
	print(
		"CHECKS_TOTAL=", summary["checks"],
		" CHECKS_FAILED=", summary["failed"],
		" FAILED=", summary["failed"]
	)
	quit(0 if pass_flag else 1)
