class_name TwoCarLabChecks
extends RefCounted
## Assertion collectors and authored two-car scenarios for the M1.8 two-car
## integration laboratory.
##
## This helper never re-implements producer, adapter or classification math.
## It builds explicit placements and normalized commands, runs the real
## `TwoCarLab` (two real DriveLab cars through the committed adapter), calls
## the real `CarCarImpactProducer` and the real `ImpactEvent.Ledger`, and
## compares measured invariants against independently authored expectations.

const TwoCarLabScript = preload("res://src/laboratory/two_car_lab.gd")
const DriverCommandScript = preload("res://src/simulation/driver_command.gd")

## Scenario labels, stable across runs so record identities are reproducible.
const HEAD_ON := "head_on"
const REAR_END := "rear_end"
const SIDE := "side"
const NO_CONTACT := "no_contact_control"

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
		failures.append("%s (actual=%s expected=%s)" % [message, actual, expected])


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
		failures.append("%s (actual=%s expected=%s)" % [message, actual, expected])


func check_vector_finite(value: Vector3, message: String) -> void:
	checks += 1
	if not (is_finite(value.x) and is_finite(value.y) and is_finite(value.z)):
		failures.append("%s (%s)" % [message, value])


func check_string(actual: String, expected: String, message: String) -> void:
	checks += 1
	if actual != expected:
		failures.append("%s (actual=%s expected=%s)" % [message, actual, expected])


func check_region(actual: String, expected: String, message: String) -> void:
	checks += 1
	if actual != expected:
		failures.append("%s (actual=%s expected=%s)" % [message, actual, expected])


# --- Authored scenarios -----------------------------------------------------


func make_scenarios() -> Array[TwoCarLab.Scenario]:
	var scenarios: Array[TwoCarLab.Scenario] = []
	scenarios.append(_scenario(
		HEAD_ON,
		"both cars drive at each other on the authored centreline",
		0.0, 200.0, 0.0, Vector2.ZERO,
		DriverCommandScript.create(0.0, 1.0, 0.0, 0.0),
		0.0, 212.0, PI, Vector2.ZERO,
		DriverCommandScript.create(0.0, 1.0, 0.0, 0.0),
		ImpactEvent.ContactRegion.FRONT,
		ImpactEvent.ContactRegion.FRONT,
		true
	))
	scenarios.append(_scenario(
		REAR_END,
		"a closing front-to-rear pair: follower rolls forward, lead rolls back",
		0.0, 200.0, 0.0, Vector2(0.0, 4.0),
		DriverCommandScript.create(0.0, 0.0, 0.0, 0.0),
		0.0, 208.0, 0.0, Vector2(0.0, -4.0),
		DriverCommandScript.create(0.0, 0.0, 0.0, 0.0),
		ImpactEvent.ContactRegion.FRONT,
		ImpactEvent.ContactRegion.REAR,
		true
	))
	scenarios.append(_scenario(
		SIDE,
		"two cars roll laterally into each other's sides",
		-1.2, 200.0, 0.0, Vector2(5.0, 0.0),
		DriverCommandScript.create(0.0, 0.0, 0.0, 0.0),
		1.2, 200.0, 0.0, Vector2(-5.0, 0.0),
		DriverCommandScript.create(0.0, 0.0, 0.0, 0.0),
		ImpactEvent.ContactRegion.RIGHT,
		ImpactEvent.ContactRegion.LEFT,
		true
	))
	scenarios.append(_scenario(
		NO_CONTACT,
		"parallel lanes with a gap: the control must observe no contact",
		-2.5, 200.0, 0.0, Vector2.ZERO,
		DriverCommandScript.create(0.0, 0.6, 0.0, 0.0),
		2.5, 200.0, 0.0, Vector2.ZERO,
		DriverCommandScript.create(0.0, 0.6, 0.0, 0.0),
		ImpactEvent.ContactRegion.FRONT,
		ImpactEvent.ContactRegion.FRONT,
		false
	))
	return scenarios


func find_scenario(
	scenarios: Array[TwoCarLab.Scenario], label: String
) -> TwoCarLab.Scenario:
	for scenario in scenarios:
		if scenario.label == label:
			return scenario
	return null


func _scenario(
	label: String,
	description: String,
	lat_a: float,
	sta_a: float,
	head_a: float,
	vel_a: Vector2,
	cmd_a: DriverCommand,
	lat_b: float,
	sta_b: float,
	head_b: float,
	vel_b: Vector2,
	cmd_b: DriverCommand,
	region_a: int,
	region_b: int,
	expect_contact: bool
) -> TwoCarLab.Scenario:
	var scenario := TwoCarLab.Scenario.new()
	scenario.label = label
	scenario.description = description
	scenario.lateral_a = lat_a
	scenario.station_a = sta_a
	scenario.heading_a = head_a
	scenario.velocity_a = vel_a
	scenario.command_a = cmd_a
	scenario.lateral_b = lat_b
	scenario.station_b = sta_b
	scenario.heading_b = head_b
	scenario.velocity_b = vel_b
	scenario.command_b = cmd_b
	scenario.expected_region_a = region_a
	scenario.expected_region_b = region_b
	scenario.expect_contact = expect_contact
	return scenario
