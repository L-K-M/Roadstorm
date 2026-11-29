class_name CarCarImpactLabChecks
extends RefCounted
## Assertion collectors and explicit synthetic fixtures for the M1.8 car-car
## impact publication laboratory.
##
## This helper never re-implements producer, adapter or builder math. It
## constructs explicit `CarCarImpactProducer.Witness` records, calls the real
## `CarCarImpactProducer`, the real `ImpactEvent.Builder` and the real
## `ImpactEvent.Ledger`, and compares measured invariants against independently
## authored expectations. Failures are collected so the driver can emit
## machine-readable results and control its exit code.
##
## Every witness here is synthetic. It proves the producer's publication
## contract; it is not proof that a witness came from a real multi-car physics
## resolver.

const ProducerScript = preload("res://src/simulation/car_car_impact_producer.gd")
const AdapterScript = preload("res://src/simulation/motor_body_adapter.gd")
const CarStateScript = preload("res://src/simulation/car_state.gd")

## Laboratory hull, identical to the wall/body laboratory default.
const HULL_SIZE_M := Vector3(1.8, 1.0, 3.8)
const HALF_EXTENTS_M := HULL_SIZE_M * 0.5

const CAR_ID_A := "car-alpha"
const CAR_ID_B := "car-bravo"
const EVENT_ID_A := "evt-carcar-a-0001"
const EVENT_ID_B := "evt-carcar-b-0001"
const OTHER_EVENT_ID_A := "evt-carcar-a-0002"
const OTHER_EVENT_ID_B := "evt-carcar-b-0002"
const CONTACT_ID := "contact-carcar-0001"
const TICK_INDEX := 42

## Vector tolerance for reconstructed transforms and published vectors.
const VECTOR_TOLERANCE := 1e-6
## Stable-norm comparisons for oblique severity values.
const NORM_TOLERANCE := 1e-6
## Round-trip tolerance for an affine inverse after a multi-metre translation.
## Engine `Vector3` is float32; the pinned wall laboratory measured about 2e-6 m.
const FRAME_ROUND_TRIP_TOLERANCE := 5e-6

var checks := 0
var failures: Array[String] = []


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func check_close(
	actual: float, expected: float, tolerance: float, message: String
) -> void:
	checks += 1
	if is_nan(actual) or is_inf(actual) or absf(actual - expected) > tolerance:
		failures.append(
			"%s (actual=%s expected=%s tol=%s)"
				% [message, actual, expected, tolerance]
		)


func check_exact_float(actual: float, expected: float, message: String) -> void:
	checks += 1
	if actual != expected:
		failures.append(
			"%s (actual=%s expected=%s)" % [message, actual, expected]
		)


func check_vector_close(
	actual: Vector3,
	expected: Vector3,
	tolerance: float,
	message: String
) -> void:
	checks += 1
	if actual.distance_to(expected) > tolerance:
		failures.append(
			"%s (actual=%s expected=%s tol=%s)"
				% [message, actual, expected, tolerance]
		)


func check_vector_exact(
	actual: Vector3, expected: Vector3, message: String
) -> void:
	checks += 1
	if actual != expected:
		failures.append(
			"%s (actual=%s expected=%s)" % [message, actual, expected]
		)


func check_vector_finite(value: Vector3, message: String) -> void:
	checks += 1
	if not (is_finite(value.x) and is_finite(value.y) and is_finite(value.z)):
		failures.append("%s (%s)" % [message, value])


func check_string(actual: String, expected: String, message: String) -> void:
	checks += 1
	if actual != expected:
		failures.append(
			"%s (actual=%s expected=%s)" % [message, actual, expected]
		)


func check_reason_contains(
	reason: String, fragment: String, message: String
) -> void:
	checks += 1
	if not reason.contains(fragment):
		failures.append(
			"%s (reason=%s expected fragment=%s)"
				% [message, reason, fragment]
		)


# --- Fixtures -------------------------------------------------------------


func make_state(
	position_m: Vector2,
	velocity_road_m_s: Vector2,
	heading_rad: float,
	grounded := true
) -> CarState:
	var state := CarStateScript.new()
	state.position_m = position_m
	state.velocity_m_s = velocity_road_m_s
	state.heading_rad = heading_rad
	state.grounded = grounded
	return state


## Full-control witness constructor. The committed planar velocities are set
## from the supplied post-contact world velocities through the fixed
## road-plane mapping, exactly as a real adapter commits them, so the
## producer's bit-exact agreement rule holds unless a case deliberately
## overwrites a state afterwards.
func make_witness(
	state_a: CarState,
	state_b: CarState,
	frame_a: Transform3D,
	frame_b: Transform3D,
	contact_point_world_m: Vector3,
	contact_normal_world_m: Vector3,
	pre_velocity_a_world_m_s: Vector3,
	pre_velocity_b_world_m_s: Vector3,
	post_velocity_a_world_m_s: Vector3,
	post_velocity_b_world_m_s: Vector3,
	imparted_motion_a_m := Vector3.ZERO,
	imparted_motion_b_m := Vector3.ZERO,
	hull_size_a_m := HULL_SIZE_M,
	hull_size_b_m := HULL_SIZE_M
) -> CarCarImpactProducer.Witness:
	var witness := CarCarImpactProducer.Witness.new()
	witness.car_a = state_a
	witness.car_b = state_b
	witness.frame_a = frame_a
	witness.frame_b = frame_b
	witness.hull_size_a_m = hull_size_a_m
	witness.hull_size_b_m = hull_size_b_m
	witness.contact_point_world_m = contact_point_world_m
	witness.contact_normal_world_m = contact_normal_world_m
	witness.pre_response_velocity_a_world_m_s = pre_velocity_a_world_m_s
	witness.pre_response_velocity_b_world_m_s = pre_velocity_b_world_m_s
	witness.post_contact_velocity_a_world_m_s = post_velocity_a_world_m_s
	witness.post_contact_velocity_b_world_m_s = post_velocity_b_world_m_s
	witness.imparted_motion_a_m = imparted_motion_a_m
	witness.imparted_motion_b_m = imparted_motion_b_m
	return witness


## Convenience witness on the flat support plane. Frames are built from the
## road-plane positions and headings with the fixed mapping, and committed
## planar velocities follow from the post samples.
func make_simple_witness(
	position_a := Vector2(0.0, 0.0),
	heading_a := 0.0,
	position_b := Vector2(0.0, 0.0),
	heading_b := 0.0,
	contact_point := Vector3(0.0, 0.0, -HALF_EXTENTS_M.z),
	normal := Vector3(0.0, 0.0, 1.0),
	pre_a := Vector3(0.0, 0.0, -20.0),
	pre_b := Vector3(0.0, 0.0, 20.0),
	post_a := Vector3.ZERO,
	post_b := Vector3.ZERO,
	imparted_a := Vector3.ZERO,
	imparted_b := Vector3.ZERO,
	hull_a := HULL_SIZE_M,
	hull_b := HULL_SIZE_M
) -> CarCarImpactProducer.Witness:
	var frame_a := Transform3D(
		AdapterScript.basis_from_heading(heading_a),
		AdapterScript.road_vector_to_world(position_a)
	)
	var frame_b := Transform3D(
		AdapterScript.basis_from_heading(heading_b),
		AdapterScript.road_vector_to_world(position_b)
	)
	var state_a := make_state(
		position_a, AdapterScript.world_vector_to_road(post_a), heading_a
	)
	var state_b := make_state(
		position_b, AdapterScript.world_vector_to_road(post_b), heading_b
	)
	return make_witness(
		state_a, state_b, frame_a, frame_b, contact_point, normal,
		pre_a, pre_b, post_a, post_b, imparted_a, imparted_b, hull_a, hull_b
	)


# --- Snapshots ------------------------------------------------------------


func snapshot_state(state: CarState) -> Dictionary:
	if state == null:
		return {}
	return {
		"position_m": state.position_m,
		"velocity_m_s": state.velocity_m_s,
		"heading_rad": state.heading_rad,
		"grounded": state.grounded,
		"surface_id": state.surface_id,
		"reverse_engaged": state.reverse_engaged,
		"reverse_hold_s": state.reverse_hold_s,
		"gear_index": state.gear_index,
		"drift_active": state.drift_active,
		"drift_timer_s": state.drift_timer_s,
		"drift_slip_deg": state.drift_slip_deg,
		"surge_cooldown_s": state.surge_cooldown_s,
		"drafting_active": state.drafting_active,
		"contact_immunity_s": state.contact_immunity_s,
		"valid_progress_m": state.valid_progress_m,
	}


func snapshot_transform(transform: Transform3D) -> Dictionary:
	var basis := transform.basis
	return {
		"origin": transform.origin,
		"basis_x": basis.x,
		"basis_y": basis.y,
		"basis_z": basis.z,
	}


## Every producer-read witness field, so a purity check can detect an
## unexpected write anywhere.
func snapshot_witness(witness: CarCarImpactProducer.Witness) -> Dictionary:
	if witness == null:
		return {}
	return {
		"car_a": snapshot_state(witness.car_a),
		"car_b": snapshot_state(witness.car_b),
		"frame_a": snapshot_transform(witness.frame_a),
		"frame_b": snapshot_transform(witness.frame_b),
		"hull_size_a_m": witness.hull_size_a_m,
		"hull_size_b_m": witness.hull_size_b_m,
		"contact_point_world_m": witness.contact_point_world_m,
		"contact_normal_world_m": witness.contact_normal_world_m,
		"pre_response_velocity_a_world_m_s": (
			witness.pre_response_velocity_a_world_m_s
		),
		"pre_response_velocity_b_world_m_s": (
			witness.pre_response_velocity_b_world_m_s
		),
		"post_contact_velocity_a_world_m_s": (
			witness.post_contact_velocity_a_world_m_s
		),
		"post_contact_velocity_b_world_m_s": (
			witness.post_contact_velocity_b_world_m_s
		),
		"imparted_motion_a_m": witness.imparted_motion_a_m,
		"imparted_motion_b_m": witness.imparted_motion_b_m,
	}
