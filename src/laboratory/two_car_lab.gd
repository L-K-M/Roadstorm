class_name TwoCarLab
extends RefCounted
## Headless two-car contact laboratory on the committed asphalt straight.
##
## The laboratory instantiates two real `scenes/laboratory/drive_lab.tscn`
## cars, configures both with the same stock motor tuning and adapter config,
## places them through the authored handling-lab spawn origin, and steps each
## real `DriveLab.step_once()` exactly once per physics frame. A car-car
## contact therefore passes through the committed `MotorBodyAdapter` swept
## prediction/commit path, not a synthetic multi-car resolver.
##
## Collision setup: both cars are moved to collision layer 2 and given mask
## `1 | 2`, so each still sees the layer-1 handling-lab world and also sees the
## other car. The one-car drafting fixture deliberately keeps the cars apart;
## this laboratory deliberately puts them in contact.
##
## Witness authority: each participant's `MotorBodyAdapter.Result` carries the
## authoritative wall-style response witness (pre/post world velocities around
## its own contact response, the selected contact point and normal, and the
## collision-time frame). The laboratory requires both cars to report a
## response witness on the same committed tick, checks the two normals are
## opposite in the road plane and oppose each car's own pre-response velocity,
## then rebuilds one `CarCarImpactProducer.Witness` and feeds the committed
## producer. `imparted_motion_m` is published as exactly zero for both
## perspectives: the committed adapter changes velocity after the sweep and
## performs no further body movement during the response, matching the
## documented wall-producer rule. A mutual-impulse resolver remains later work.
##
## Scope and limits: this proves the two-car integration and publication
## contract only. It does not implement a real momentum-exchange resolver,
## sustained-contact coalescing, cosmetic consumption, race rules, respawn
## immunity, wrong-way warnings or shortcut protection, and it makes no M1.8
## or M1 acceptance claim. Every published contact is one real committed tick
## with two real adapter witnesses.

const DRIVE_LAB_SCENE := preload("res://scenes/laboratory/drive_lab.tscn")

## Frames allowed for the two laboratory `_ready` paths to build their cars.
const READY_WAIT_FRAMES := 10
## Physics frames allowed for a directly written body transform to reach the
## physics server before the first stepped tick. Without this settle the first
## contact sweep can observe a stale broadphase pose.
const SETTLE_PHYSICS_FRAMES := 5
## Hard cap on one scenario run. Every authored scenario contacts well inside
## this bound; the cap only turns a runaway run into a reported failure.
const MAX_TICKS := 240
## Collision layer for both laboratory cars. The static handling-lab world
## stays on layer 1 and both cars mask `1 | 2`.
const CAR_COLLISION_LAYER := 2
const CAR_COLLISION_MASK := 1 | 2
## Gap between the hull bottom and the road top at placement. Matches the
## one-car DriveLab spawn clearance.
const HULL_REST_CLEARANCE_M := 0.02
## Slack allowed when checking that a shared contact point lies inside both
## hull envelopes in their own frames. Covers engine float32 round-off and
## Jolt's reported contact-point slop without admitting a distant point.
const HULL_POINT_TOLERANCE_M := 0.03
## A participant's selected response normal may not point away from its own
## pre-response velocity by more than this dot product. A genuine response
## removes the inward component; a separating contact is not publishable.
const NORMAL_OPPOSITION_MAX_DOT := 1.0e-3
## The two participants' road-plane response normals must be opposite to at
## least this degree. Anything else is not one shared contact interface.
const NORMAL_PAIR_MIN_OPPOSITION := 0.99
## Smallest usable road-plane projection of a contact normal.
const MIN_ROAD_PLANE_NORMAL_LENGTH := 1.0e-6

## Stable semantic identities of the two laboratory cars.
const CAR_ID_A := "two_car_lab.car_a"
const CAR_ID_B := "two_car_lab.car_b"


## One authored two-car scenario. Distances are metres in the authored road
## plane relative to the handling-lab straight spawn, headings are radians in
## the `CarState` convention (positive rotates the nose toward road +x),
## initial velocities are committed rolling-start road-plane samples, and
## commands are ordinary normalized `DriverCommand`s reused every tick.
class Scenario extends RefCounted:
	var label := ""
	var description := ""
	var lateral_a := 0.0
	var station_a := 0.0
	var heading_a := 0.0
	var velocity_a := Vector2.ZERO
	var command_a: DriverCommand = null
	var lateral_b := 0.0
	var station_b := 0.0
	var heading_b := 0.0
	var velocity_b := Vector2.ZERO
	var command_b: DriverCommand = null
	var expected_region_a: int = ImpactEvent.ContactRegion.FRONT
	var expected_region_b: int = ImpactEvent.ContactRegion.FRONT
	## False for the no-contact control, which must observe no witness at all.
	var expect_contact := true
	## Ticks the control runs; contact scenarios stop at first publication.
	var max_ticks := MAX_TICKS


var holder: Node3D = null
var car_a: DriveLab = null
var car_b: DriveLab = null
var tuning: ArcadeMotor.MotorTuning = null
var config: MotorBodyAdapter.Config = null
## Fresh per scenario so a three-scenario report is not pruned by the
## ledger's eight-tick retained window.
var ledger: ImpactEvent.Ledger = null

var scenario_label := ""
var tick_index := 0
var ticks_evaluated := 0
var publishable_ticks := 0
var skipped_ticks := 0
var contact_id := ""
var event_id_a := ""
var event_id_b := ""
var published_a: ImpactEvent = null
var published_b: ImpactEvent = null
var last_witness: CarCarImpactProducer.Witness = null
## Local coordinates of the selected shared contact point in each primary's
## committed frame. Reported so validation can prove the classified region is
## grounded in the hull envelope rather than trusting the producer label.
var last_local_point_a := Vector3.ZERO
var last_local_point_b := Vector3.ZERO
var diagnostic := ""
var failed := false
var completed := false
var any_control_witness := false


## Instantiates the two real DriveLab scenes under `p_holder`. The caller owns
## the holder and frees it (with the laboratories) when the run is complete.
func setup(p_holder: Node3D) -> bool:
	holder = p_holder
	car_a = DRIVE_LAB_SCENE.instantiate() as DriveLab
	car_b = DRIVE_LAB_SCENE.instantiate() as DriveLab
	if car_a == null or car_b == null:
		diagnostic = "a DriveLab scene did not instantiate"
		failed = true
		return false
	car_a.name = "TwoCarLabA"
	car_b.name = "TwoCarLabB"
	holder.add_child(car_a)
	holder.add_child(car_b)
	return true


## Runs one scenario end to end and returns a machine-readable result. The
## caller must `await` this method: one tick is one physics frame so the
## committed adapter sweeps see the other car's synchronized body transform.
func run_scenario(scenario: TwoCarLab.Scenario) -> Dictionary:
	var result := {
		"label": scenario.label,
		"description": scenario.description,
		"pass": false,
		"ticks": 0,
		"contact_tick": -1,
		"contact_id": "",
		"event_id_a": "",
		"event_id_b": "",
		"events": [],
		"region_a": "",
		"region_b": "",
		"severity_a": 0.0,
		"severity_b": 0.0,
		"normal_a": Vector3.ZERO,
		"normal_b": Vector3.ZERO,
		"ledger_digest": "",
		"ledger_events": 0,
		"witness": {},
		"diagnostic": "",
		"failure_reason": "",
	}
	if car_a == null or car_b == null:
		result["failure_reason"] = "laboratory cars were not instantiated"
		return result
	await _await_ready()
	if car_a.body == null or car_b.body == null:
		result["failure_reason"] = "a laboratory car body was not built"
		return result

	scenario_label = scenario.label
	tick_index = 0
	ticks_evaluated = 0
	publishable_ticks = 0
	skipped_ticks = 0
	contact_id = ""
	event_id_a = ""
	event_id_b = ""
	published_a = null
	published_b = null
	last_witness = null
	last_local_point_a = Vector3.ZERO
	last_local_point_b = Vector3.ZERO
	diagnostic = ""
	failed = false
	completed = false
	any_control_witness = false

	tuning = car_a.make_laboratory_tuning()
	config = car_a.make_laboratory_config()
	if tuning == null or not tuning.is_valid():
		result["failure_reason"] = "laboratory motor tuning is invalid"
		return result
	if config == null or not config.is_valid():
		result["failure_reason"] = "laboratory adapter config is invalid"
		return result
	if not car_a.configure(tuning, config, []):
		result["failure_reason"] = "car A configuration refused"
		return result
	if not car_b.configure(tuning, config, []):
		result["failure_reason"] = "car B configuration refused"
		return result

	_apply_collision_layers()
	_place_car(
		car_a, scenario.lateral_a, scenario.station_a, scenario.heading_a,
		scenario.velocity_a
	)
	_place_car(
		car_b, scenario.lateral_b, scenario.station_b, scenario.heading_b,
		scenario.velocity_b
	)
	car_a.body.force_update_transform()
	car_b.body.force_update_transform()
	await _settle_frames()

	ledger = ImpactEvent.Ledger.new()
	var limit := mini(scenario.max_ticks, MAX_TICKS)
	for _tick in range(limit):
		if car_a.failed or car_a.halted or car_b.failed or car_b.halted:
			result["failure_reason"] = "a laboratory halted: %s%s" % [
				car_a.halt_reason if car_a.halted else "",
				car_b.halt_reason if car_b.halted else "",
			]
			break
		var step := step_tick(scenario.command_a, scenario.command_b)
		result["ticks"] = tick_index
		if not bool(step["committed"]):
			result["failure_reason"] = String(step["reason"])
			break
		if scenario.expect_contact:
			if contact_id.is_empty() and step["witness"] != null:
				publishable_ticks += 1
				var published := _publish_witness(step["witness"])
				if not bool(published["ok"]):
					skipped_ticks += 1
					diagnostic = String(published["reason"])
			elif contact_id.is_empty():
				skipped_ticks += 1
		else:
			if bool(step["any_witness"]):
				any_control_witness = true
		if scenario.expect_contact and published_a != null \
				and published_b != null:
			result["contact_tick"] = tick_index
			_fill_published_result(result)
			completed = true
			break
		await _physics_frame()

	if scenario.expect_contact and not completed \
			and result["failure_reason"].is_empty():
		result["failure_reason"] = (
			"no publishable same-tick two-car witness within %d ticks" % limit
		)
	result["pass"] = (
		completed if scenario.expect_contact else not any_control_witness
	) and result["failure_reason"].is_empty()
	result["diagnostic"] = diagnostic
	result["ticks_evaluated"] = ticks_evaluated
	result["publishable_ticks"] = publishable_ticks
	result["skipped_ticks"] = skipped_ticks
	result["ledger_digest"] = ledger.content_digest()
	result["ledger_events"] = ledger.event_count()
	return result


## Exactly one committed tick for each car. Returns the two adapter results,
## whether both committed, whether either produced an authoritative witness,
## and a rebuilt producer witness when both are usable on this tick.
func step_tick(command_a, command_b) -> Dictionary:
	tick_index += 1
	ticks_evaluated += 1
	# Step B first so its committed pose reaches the physics server before A's
	# sweep; a force update only synchronizes the transform, it advances no
	# simulation time. Within one logical tick each car therefore sees the
	# other car's current-tick committed pose instead of last tick's stale
	# broadphase entry, which is what lets both participants report a genuine
	# same-tick response.
	var result_b = car_b.step_once(command_b)
	car_b.body.force_update_transform()
	var result_a = car_a.step_once(command_a)
	car_a.body.force_update_transform()
	var step := {
		"committed": false,
		"reason": "",
		"witness": null,
		"any_witness": false,
		"result_a": result_a,
		"result_b": result_b,
	}
	if result_a == null or result_b == null:
		step["reason"] = "a laboratory returned no adapter result"
		return step
	if result_a.status != MotorBodyAdapter.Status.COMMITTED \
			or result_b.status != MotorBodyAdapter.Status.COMMITTED:
		step["reason"] = "adapter refused tick %d: a=%s b=%s" % [
			tick_index,
			result_a.rejection_reason if result_a != null else "",
			result_b.rejection_reason if result_b != null else "",
		]
		return step
	step["committed"] = true
	var witness_a := _result_witness(car_a, result_a)
	var witness_b := _result_witness(car_b, result_b)
	step["any_witness"] = bool(witness_a["valid"]) or bool(witness_b["valid"])
	if not bool(witness_a["valid"]) or not bool(witness_b["valid"]):
		return step
	var built := _build_witness(witness_a, witness_b)
	if built == null:
		return step
	step["witness"] = built
	last_witness = built
	return step


## Read-only telemetry of the current scenario for reports.
func get_telemetry() -> Dictionary:
	var a_telemetry := {}
	var b_telemetry := {}
	if car_a != null:
		a_telemetry = car_a.get_telemetry()
	if car_b != null:
		b_telemetry = car_b.get_telemetry()
	return {
		"scenario": scenario_label,
		"tick_index": tick_index,
		"ticks_evaluated": ticks_evaluated,
		"publishable_ticks": publishable_ticks,
		"skipped_ticks": skipped_ticks,
		"contact_id": contact_id,
		"event_id_a": event_id_a,
		"event_id_b": event_id_b,
		"published": published_a != null and published_b != null,
		"ledger_events": 0 if ledger == null else ledger.event_count(),
		"ledger_digest": "" if ledger == null else ledger.content_digest(),
		"diagnostic": diagnostic,
		"failed": failed,
		"completed": completed,
		"any_control_witness": any_control_witness,
		"car_a": a_telemetry,
		"car_b": b_telemetry,
	}


# --- Placement and lifecycle ------------------------------------------------


func _await_ready() -> void:
	for _index in range(READY_WAIT_FRAMES):
		await _physics_frame()


func _settle_frames() -> void:
	for _index in range(SETTLE_PHYSICS_FRAMES):
		await _physics_frame()


func _physics_frame() -> void:
	await holder.get_tree().physics_frame


func _apply_collision_layers() -> void:
	for car in [car_a, car_b]:
		car.body.collision_layer = CAR_COLLISION_LAYER
		car.body.collision_mask = CAR_COLLISION_MASK


## Places one car through the authored straight spawn origin. Both laboratories
## share the same spawn, so a station/lateral pair is directly comparable.
func _place_car(
	car: DriveLab,
	lateral: float,
	station: float,
	heading_rad: float,
	velocity: Vector2
) -> void:
	var origin: Vector2 = car_a.start_position_m
	var position := origin + Vector2(lateral, station)
	car.start_position_m = origin
	car.set_measurement_axis(Vector2(0.0, 1.0), origin)
	car.state.position_m = position
	car.state.velocity_m_s = velocity
	car.state.heading_rad = heading_rad
	car.state.reverse_engaged = false
	car.state.reverse_hold_s = 0.0
	car.state.gear_index = 1
	var support_y: float = car.hull_shape.size.y * 0.5 + HULL_REST_CLEARANCE_M
	car.body.global_transform = Transform3D(
		MotorBodyAdapter.basis_from_heading(heading_rad),
		Vector3(position.x, support_y, -position.y)
	)


# --- Witness reconstruction -------------------------------------------------


## Authoritative adapter witness of one committed tick, or an invalid record
## explaining why this participant cannot supply a physical contact record.
func _result_witness(car: DriveLab, result: MotorBodyAdapter.Result) -> Dictionary:
	var witness := {
		"valid": false,
		"reason": "",
		"pre": Vector3.ZERO,
		"post": Vector3.ZERO,
		"point": Vector3.ZERO,
		"normal": Vector3.ZERO,
		"frame": Transform3D(),
		"hull": Vector3.ZERO,
	}
	if result == null:
		witness["reason"] = "null adapter result"
		return witness
	if result.status != MotorBodyAdapter.Status.COMMITTED:
		witness["reason"] = "adapter did not commit"
		return witness
	if not result.has_wall_response_witness or not result.has_wall_contact_point:
		witness["reason"] = "no response/contact-point witness"
		return witness
	if car.state == null or not car.state.is_finite() or not car.state.grounded:
		witness["reason"] = "committed car state is absent, nonfinite or airborne"
		return witness
	var post := result.wall_post_response_velocity_world_m_s
	var committed := MotorBodyAdapter.road_vector_to_world(car.state.velocity_m_s)
	# The producer enforces this bit-exactly; refusing here keeps a diagnostic
	# instead of letting a mismatched witness disappear inside the producer.
	if post != committed:
		witness["reason"] = "post-response velocity disagrees with committed state"
		return witness
	var pre := result.wall_pre_response_velocity_world_m_s
	var point: Vector3 = result.wall_contact_point
	var normal: Vector3 = result.wall_contact_normal
	if not _finite_vector(pre) or not _finite_vector(post) \
			or not _finite_vector(point) or not _finite_vector(normal):
		witness["reason"] = "nonfinite witness field"
		return witness
	if _road_plane_normal(normal).length() <= MIN_ROAD_PLANE_NORMAL_LENGTH:
		witness["reason"] = "degenerate contact normal road-plane projection"
		return witness
	if normal.dot(pre) > NORMAL_OPPOSITION_MAX_DOT:
		witness["reason"] = "selected normal does not oppose the pre-response velocity"
		return witness
	witness["valid"] = true
	witness["pre"] = pre
	witness["post"] = post
	witness["point"] = point
	witness["normal"] = normal
	witness["frame"] = car.body.global_transform
	witness["hull"] = car.adapter_config.hull_size_m
	return witness


## Rebuilds the producer witness from two authoritative same-tick adapter
## witnesses. The shared contact point is the first candidate (midpoint, then
## each participant's own reported point) that lies inside both hull envelopes
## in their own committed frames; a point outside both envelopes cannot ground
## a region classification.
func _build_witness(witness_a: Dictionary, witness_b: Dictionary) -> CarCarImpactProducer.Witness:
	var normal_a := _road_plane_normal(Vector3(witness_a["normal"]))
	var normal_b := _road_plane_normal(Vector3(witness_b["normal"]))
	if normal_a.length() <= MIN_ROAD_PLANE_NORMAL_LENGTH \
			or normal_b.length() <= MIN_ROAD_PLANE_NORMAL_LENGTH:
		return null
	if normal_a.normalized().dot(normal_b.normalized()) > -NORMAL_PAIR_MIN_OPPOSITION:
		return null
	var point_info := _select_shared_point(witness_a, witness_b)
	if point_info.is_empty():
		return null
	last_local_point_a = point_info["local_a"]
	last_local_point_b = point_info["local_b"]
	var witness := CarCarImpactProducer.Witness.new()
	witness.car_a = car_a.state.copy()
	witness.car_b = car_b.state.copy()
	witness.frame_a = witness_a["frame"]
	witness.frame_b = witness_b["frame"]
	witness.hull_size_a_m = witness_a["hull"]
	witness.hull_size_b_m = witness_b["hull"]
	witness.contact_point_world_m = point_info["point"]
	witness.contact_normal_world_m = witness_a["normal"]
	witness.pre_response_velocity_a_world_m_s = witness_a["pre"]
	witness.pre_response_velocity_b_world_m_s = witness_b["pre"]
	witness.post_contact_velocity_a_world_m_s = witness_a["post"]
	witness.post_contact_velocity_b_world_m_s = witness_b["post"]
	# The committed adapter's response alters velocity after the sweep and
	# performs no further body movement, so the contact-induced displacement
	# during the response is exactly zero on both sides.
	witness.imparted_motion_a_m = Vector3.ZERO
	witness.imparted_motion_b_m = Vector3.ZERO
	return witness


func _local_point(frame: Transform3D, point: Vector3) -> Vector3:
	return frame.affine_inverse() * point


func _select_shared_point(witness_a: Dictionary, witness_b: Dictionary) -> Dictionary:
	var point_a: Vector3 = witness_a["point"]
	var point_b: Vector3 = witness_b["point"]
	var candidates: Array[Vector3] = [
		(point_a + point_b) * 0.5,
		point_a,
		point_b,
	]
	for candidate in candidates:
		var local_a := _local_point(witness_a["frame"], candidate)
		var local_b := _local_point(witness_b["frame"], candidate)
		if _within_hull(local_a, witness_a["hull"]) \
				and _within_hull(local_b, witness_b["hull"]):
			return {"point": candidate, "local_a": local_a, "local_b": local_b}
	return {}


func _within_hull(local_point: Vector3, hull_size: Vector3) -> bool:
	var half := hull_size * 0.5
	return (
		absf(local_point.x) <= half.x + HULL_POINT_TOLERANCE_M
		and absf(local_point.y) <= half.y + HULL_POINT_TOLERANCE_M
		and absf(local_point.z) <= half.z + HULL_POINT_TOLERANCE_M
	)


# --- Publication ------------------------------------------------------------


func _publish_witness(witness: CarCarImpactProducer.Witness) -> Dictionary:
	# Allocate the identities into locals first: a producer or ledger refusal
	# must leave every member untouched so the tick is retried as unpublished.
	var next_contact_id := "two_car_lab.%s.contact" % scenario_label
	var next_event_id_a := next_contact_id + ".a"
	var next_event_id_b := next_contact_id + ".b"
	var outcome := CarCarImpactProducer.produce(
		witness, CAR_ID_A, CAR_ID_B, next_event_id_a, next_event_id_b,
		next_contact_id, tick_index
	)
	if outcome.is_refused():
		return {"ok": false, "reason": outcome.reason, "outcomes": []}
	var outcomes := CarCarImpactProducer.publish(outcome.events, ledger)
	var published: Array[ImpactEvent] = []
	for entry in outcomes:
		if not entry.is_published():
			return {
				"ok": false,
				"reason": "ledger refused: %s" % entry.reason,
				"outcomes": outcomes,
			}
		published.append(entry.event.copy())
	if published.size() != 2:
		return {"ok": false, "reason": "expected two published records", "outcomes": outcomes}
	published_a = published[0]
	published_b = published[1]
	contact_id = next_contact_id
	event_id_a = next_event_id_a
	event_id_b = next_event_id_b
	diagnostic = ""
	return {"ok": true, "reason": "", "outcomes": outcomes}


func _fill_published_result(result: Dictionary) -> void:
	result["contact_id"] = contact_id
	result["event_id_a"] = event_id_a
	result["event_id_b"] = event_id_b
	result["events"] = [published_a.to_dict(), published_b.to_dict()]
	result["region_a"] = published_a.region_name()
	result["region_b"] = published_b.region_name()
	result["severity_a"] = published_a.severity_m_s
	result["severity_b"] = published_b.severity_m_s
	result["normal_a"] = published_a.contact_normal_world_m
	result["normal_b"] = published_b.contact_normal_world_m
	result["witness"] = {
		"contact_point_world_m": last_witness.contact_point_world_m,
		"contact_point_local_a": last_local_point_a,
		"contact_point_local_b": last_local_point_b,
		"contact_normal_world_m": last_witness.contact_normal_world_m,
		"pre_a": last_witness.pre_response_velocity_a_world_m_s,
		"pre_b": last_witness.pre_response_velocity_b_world_m_s,
		"post_a": last_witness.post_contact_velocity_a_world_m_s,
		"post_b": last_witness.post_contact_velocity_b_world_m_s,
		"imparted_a": last_witness.imparted_motion_a_m,
		"imparted_b": last_witness.imparted_motion_b_m,
	}


func _road_plane_normal(normal: Vector3) -> Vector3:
	return Vector3(normal.x, 0.0, normal.z)


func _finite_vector(value: Vector3) -> bool:
	return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)


## Bounded real-Jolt paired-contact laboratory used by
## `tools/car_car_impact_lab/validate_jolt_paired_contact_lab.gd`.
##
## Unlike the first-onset integration laboratory above, this slice deliberately
## has one physics world and exactly two `CharacterBody3D` hulls. It owns no
## motor or adapter. Bounded road-plane velocities feed real Jolt swept
## `move_and_collide()` calls; the selected car-car collision supplies the
## response normal, point and collision-time frame. This isolates the paired
## contact seam without claiming a mutual-impulse product resolver.
class JoltPairedContactLab extends RefCounted:
	const DT := 1.0 / 60.0
	const HULL := Vector3(1.8, 1.0, 3.8)
	const GROUND_SIZE := Vector3(120.0, 1.0, 120.0)
	const SUBSTEP_MAX_M := 0.25
	const MAX_TICKS := 90
	const SEPARATION_TICKS := 4
	const CONTACT_GAP_TICKS := 4
	const PENETRATION_LIMIT_M := 0.04
	const POINT_TOLERANCE_M := 0.06
	const CAR_A := "jolt_paired.car_a"
	const CAR_B := "jolt_paired.car_b"

	class Scenario extends RefCounted:
		var id := ""
		var origin_a := Vector2.ZERO
		var origin_b := Vector2.ZERO
		var velocity_a := Vector2.ZERO
		var velocity_b := Vector2.ZERO
		var region_a: int = ImpactEvent.ContactRegion.FRONT
		var region_b: int = ImpactEvent.ContactRegion.FRONT
		var ticks := 36
		var expect_contact := true
		var collision_enabled := true
		## Optional authored release and second approach for identity separation.
		var release_tick := 0
		var release_ticks := 0
		var release_velocity_a := Vector2.ZERO
		var release_velocity_b := Vector2.ZERO

	var root: Node3D
	var bodies: Array[CharacterBody3D] = []
	var states: Array[CarState] = []
	var velocities: Array[Vector3] = []
	## Velocity at the selected response, before the normal component is removed.
	var pre_response: Array[Vector3] = []
	var frames: Array[Transform3D] = []
	var points: Array[Vector3] = []
	var normals: Array[Vector3] = []
	var ledger: ImpactEvent.Ledger
	var contact_epoch := 0
	var active_epoch := -1
	var missing_ticks := 0
	var contact_ticks := 0
	var tick := 0
	var events: Array[ImpactEvent] = []
	var samples: Array[Dictionary] = []
	var failure := ""
	var contacts: Array[Dictionary] = []
	var last_witness: CarCarImpactProducer.Witness = null


	static func build(tree: SceneTree) -> JoltPairedContactLab:
		var lab := JoltPairedContactLab.new()
		lab.root = Node3D.new()
		lab.root.name = "JoltPairedContactWorld"
		tree.root.add_child(lab.root)
		var ground := StaticBody3D.new()
		ground.name = "Ground"
		ground.collision_layer = 1
		ground.collision_mask = 0
		var ground_shape := CollisionShape3D.new()
		var ground_box := BoxShape3D.new()
		ground_box.size = GROUND_SIZE
		ground_shape.shape = ground_box
		ground.add_child(ground_shape)
		ground.position.y = -0.5
		lab.root.add_child(ground)
		for index in range(2):
			var body := CharacterBody3D.new()
			body.name = "PairedCar%d" % index
			body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
			body.collision_layer = 2
			body.collision_mask = 1 | 2
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = HULL
			shape.shape = box
			body.add_child(shape)
			lab.root.add_child(body)
			lab.bodies.append(body)
			var state := CarState.new()
			state.grounded = true
			lab.states.append(state)
			lab.velocities.append(Vector3.ZERO)
			lab.pre_response.append(Vector3.ZERO)
			lab.frames.append(Transform3D())
			lab.points.append(Vector3.ZERO)
			lab.normals.append(Vector3.ZERO)
		lab.ledger = ImpactEvent.Ledger.new()
		return lab


	func place(scenario: Scenario) -> void:
		tick = 0
		contact_epoch = 0
		active_epoch = -1
		missing_ticks = 0
		contact_ticks = 0
		events.clear()
		samples.clear()
		contacts.clear()
		last_witness = null
		failure = ""
		for index in range(2):
			var origin: Vector2 = scenario.origin_a if index == 0 else scenario.origin_b
			var velocity: Vector2 = scenario.velocity_a if index == 0 else scenario.velocity_b
			states[index].position_m = origin
			states[index].heading_rad = 0.0
			states[index].velocity_m_s = velocity
			states[index].grounded = true
			velocities[index] = MotorBodyAdapter.road_vector_to_world(velocity)
			bodies[index].global_transform = Transform3D(
				Basis.IDENTITY, Vector3(origin.x, HULL.y * 0.5, -origin.y)
			)
			bodies[index].collision_mask = 1 | 2 if scenario.collision_enabled else 1
			bodies[index].force_update_transform()


	## One logical tick. B commits before A so A queries B's synchronized pose.
	## No frame is awaited between these two bounded sweeps.
	func step(scenario: Scenario) -> bool:
		tick += 1
		var releasing := scenario.release_tick > 0 and tick > scenario.release_tick \
			and tick <= scenario.release_tick + scenario.release_ticks
		for index in range(2):
			var commanded: Vector2 = scenario.velocity_a if index == 0 else scenario.velocity_b
			if releasing:
				commanded = scenario.release_velocity_a if index == 0 else scenario.release_velocity_b
			states[index].velocity_m_s = commanded
			velocities[index] = MotorBodyAdapter.road_vector_to_world(commanded)
			pre_response[index] = velocities[index]
			points[index] = Vector3.ZERO
			normals[index] = Vector3.ZERO
		# Both witnesses see the same logical tick-start poses. Query B first,
		# restore that start pose for A's independent swept query, then commit
		# B's already captured Jolt result. No second body/world is created.
		var start_b: Transform3D = bodies[1].global_transform
		_move_body(1, 0)
		var accepted_b: Transform3D = bodies[1].global_transform
		bodies[1].global_transform = start_b
		bodies[1].force_update_transform()
		_move_body(0, 1)
		bodies[0].force_update_transform()
		bodies[1].global_transform = accepted_b
		bodies[1].force_update_transform()
		var pair := _pair_witness()
		if pair.is_empty():
			missing_ticks += 1
			if missing_ticks >= SEPARATION_TICKS:
				active_epoch = -1
		else:
			missing_ticks = 0
			contact_ticks += 1
			if active_epoch < 0:
				contact_epoch += 1
				active_epoch = contact_epoch
				_publish(pair, active_epoch)
		var sample := {
			"tick": tick,
			"a": _pose_sample(0),
			"b": _pose_sample(1),
			"contact": not pair.is_empty(),
			"epoch": active_epoch,
		}
		if samples.size() < 64:
			samples.append(sample)
		return pair.is_empty() if not scenario.expect_contact else true


	func _move_body(index: int, other: int) -> void:
		var start: Transform3D = bodies[index].global_transform
		var motion := velocities[index] * DT
		var remaining := motion
		var substeps := maxi(1, ceili(remaining.length() / SUBSTEP_MAX_M))
		if substeps > 24:
			failure = "travel envelope exceeded"
			return
		for substep in range(substeps):
			var before: Transform3D = bodies[index].global_transform
			var segment := remaining / float(substeps - substep)
			var collision := bodies[index].move_and_collide(segment, false, 0.0, false, 8)
			remaining -= segment
			if collision == null or collision.get_collider() != bodies[other]:
				continue
			var best_normal := Vector3.ZERO
			var best_point := Vector3.ZERO
			var best_dot := INF
			for contact_index in range(collision.get_collision_count()):
				if collision.get_collider(contact_index) != bodies[other]:
					continue
				var normal := collision.get_normal(contact_index)
				var dot := normal.dot(velocities[index])
				if dot < best_dot:
					best_dot = dot
					best_normal = normal
					best_point = collision.get_position(contact_index)
			if not _finite(best_normal) or not _finite(best_point):
				failure = "nonfinite Jolt collision witness"
				continue
			points[index] = best_point
			normals[index] = best_normal
			pre_response[index] = velocities[index]
			frames[index] = before
			var planar := Vector3(best_normal.x, 0.0, best_normal.z)
			if planar.length_squared() > 1.0e-12:
				var inward := velocities[index].dot(planar.normalized())
				if inward < 0.0:
					velocities[index] -= planar.normalized() * inward
				remaining = velocities[index] * (DT / float(substeps)) * float(substeps - substep - 1)
			states[index].velocity_m_s = Vector2(velocities[index].x, -velocities[index].z)
			break
		if not _finite(start.origin):
			failure = "nonfinite committed transform"


	func _pair_witness() -> Dictionary:
		if points[0] == Vector3.ZERO or points[1] == Vector3.ZERO:
			return {}
		if not _finite(points[0]) or not _finite(points[1]):
			failure = "nonfinite paired point"
			return {}
		var midpoint := (points[0] + points[1]) * 0.5
		if not _shared_point_valid(midpoint):
			return {}
		var planar_a := Vector3(normals[0].x, 0.0, normals[0].z)
		var planar_b := Vector3(normals[1].x, 0.0, normals[1].z)
		if planar_a.length_squared() < 1.0e-12 or planar_b.length_squared() < 1.0e-12:
			return {}
		if planar_a.normalized().dot(planar_b.normalized()) > -0.98:
			return {}
		return {"point": midpoint, "normal": normals[0]}


	func _shared_point_valid(point: Vector3) -> bool:
		for index in range(2):
			var local := frames[index].affine_inverse() * point
			if not _finite(local):
				return false
			var half := HULL * 0.5 + Vector3.ONE * POINT_TOLERANCE_M
			if absf(local.x) > half.x or absf(local.y) > half.y or absf(local.z) > half.z:
				return false
		return true


	func _publish(pair: Dictionary, epoch: int) -> void:
		var witness := CarCarImpactProducer.Witness.new()
		witness.car_a = states[0].copy()
		witness.car_b = states[1].copy()
		witness.frame_a = frames[0]
		witness.frame_b = frames[1]
		last_witness = witness
		witness.hull_size_a_m = HULL
		witness.hull_size_b_m = HULL
		witness.contact_point_world_m = pair["point"]
		witness.contact_normal_world_m = pair["normal"]
		for index in range(2):
			var pre := pre_response[index]
			var post := MotorBodyAdapter.road_vector_to_world(states[index].velocity_m_s)
			if index == 0:
				witness.pre_response_velocity_a_world_m_s = pre
				witness.post_contact_velocity_a_world_m_s = post
			else:
				witness.pre_response_velocity_b_world_m_s = pre
				witness.post_contact_velocity_b_world_m_s = post
		var contact_id := "jolt_paired.%s.contact.%d" % [String(_active_scenario_id), epoch]
		var outcome := CarCarImpactProducer.produce(
			witness, CAR_A, CAR_B, contact_id + ".a", contact_id + ".b",
			contact_id, tick
		)
		if outcome.is_refused():
			failure = "producer refused: " + outcome.reason
			return
		var published := CarCarImpactProducer.publish(outcome.events, ledger)
		for entry in published:
			if not entry.is_published():
				failure = "ledger refused: " + entry.reason
				return
			events.append(entry.event.copy())
		contacts.append({"tick": tick, "contact_id": contact_id, "pair": pair.duplicate()})


	var _active_scenario_id := ""


	func run(tree: SceneTree, scenario: Scenario) -> Dictionary:
		_active_scenario_id = scenario.id
		place(scenario)
		for settle in range(4):
			await tree.physics_frame
		for index in range(mini(scenario.ticks, MAX_TICKS)):
			await step(scenario)
			if not failure.is_empty():
				break
			await tree.physics_frame
		return {
			"scenario": scenario.id,
			"pass": failure.is_empty() and (
				events.size() >= 2 if scenario.expect_contact else events.is_empty()
			),
			"failure": failure,
			"ticks": tick,
			"contact_ticks": contact_ticks,
			"contact_epochs": contact_epoch,
			"events": _event_dicts(),
			"samples": samples.duplicate(true),
			"ledger_digest": ledger.content_digest(),
		}


	## Independent witness used by refusal/purity controls, never by publication.
	func control_witness() -> CarCarImpactProducer.Witness:
		if last_witness == null:
			return null
		var witness := CarCarImpactProducer.Witness.new()
		witness.car_a = last_witness.car_a.copy()
		witness.car_b = last_witness.car_b.copy()
		witness.frame_a = last_witness.frame_a
		witness.frame_b = last_witness.frame_b
		witness.hull_size_a_m = last_witness.hull_size_a_m
		witness.hull_size_b_m = last_witness.hull_size_b_m
		witness.contact_point_world_m = last_witness.contact_point_world_m
		witness.contact_normal_world_m = last_witness.contact_normal_world_m
		witness.pre_response_velocity_a_world_m_s = last_witness.pre_response_velocity_a_world_m_s
		witness.pre_response_velocity_b_world_m_s = last_witness.pre_response_velocity_b_world_m_s
		witness.post_contact_velocity_a_world_m_s = last_witness.post_contact_velocity_a_world_m_s
		witness.post_contact_velocity_b_world_m_s = last_witness.post_contact_velocity_b_world_m_s
		witness.imparted_motion_a_m = last_witness.imparted_motion_a_m
		witness.imparted_motion_b_m = last_witness.imparted_motion_b_m
		return witness


	func _event_dicts() -> Array[Dictionary]:
		var result: Array[Dictionary] = []
		for event in events:
			result.append(event.to_dict())
		return result


	func _pose_sample(index: int) -> Dictionary:
		var position := bodies[index].global_transform.origin
		return {
			"position": [position.x, position.y, position.z],
			"velocity": [
				states[index].velocity_m_s.x, states[index].velocity_m_s.y
			],
		}


	func _finite(value: Vector3) -> bool:
		return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)


	## Independent fail-closed negative-control seam. It validates the actual
	## shared witness rather than trusting producer classification. Swapping the
	## authored offset frames puts the point outside one hull and is rejected.
	static func witness_control_error(
		witness: CarCarImpactProducer.Witness, swapped_bodies := false,
		expected_region_a: int = ImpactEvent.REGION_UNSET,
		expected_region_b: int = ImpactEvent.REGION_UNSET
	) -> String:
		if witness == null:
			return "missing witness"
		if witness.car_a == null or witness.car_b == null:
			return "missing body"
		if not is_finite(witness.frame_a.origin.x) \
				or not is_finite(witness.frame_a.origin.y) \
				or not is_finite(witness.frame_a.origin.z) \
				or not is_finite(witness.frame_b.origin.x) \
				or not is_finite(witness.frame_b.origin.y) \
				or not is_finite(witness.frame_b.origin.z):
			return "nonfinite transform"
		var frame_a := witness.frame_b if swapped_bodies else witness.frame_a
		var frame_b := witness.frame_a if swapped_bodies else witness.frame_b
		var local_a := frame_a.affine_inverse() * witness.contact_point_world_m
		var local_b := frame_b.affine_inverse() * witness.contact_point_world_m
		for local in [local_a, local_b]:
			var half := HULL * 0.5 + Vector3.ONE * POINT_TOLERANCE_M
			if absf(local.x) > half.x or absf(local.y) > half.y or absf(local.z) > half.z:
				return "point outside hull"
		if swapped_bodies:
			# Authored offset contact must remain A-front/B-rear. Swapping the
			# frames reverses those signs even when the midpoint still fits both
			# equal-sized hull envelopes.
			if expected_region_a == ImpactEvent.ContactRegion.FRONT and local_a.z >= 0.0:
				return "swapped bodies: expected A front"
			if expected_region_b == ImpactEvent.ContactRegion.REAR and local_b.z <= 0.0:
				return "swapped bodies: expected B rear"
		return ""
