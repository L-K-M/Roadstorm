class_name EightCarStressLabChecks
extends RefCounted
## Assertion collectors and authored scenarios for the M3.4 eight-car physics
## stress laboratory.
##
## This helper never re-implements adapter, producer or classification math.
## It builds explicit placements and normalized commands, runs the real
## `EightCarStressLab` (eight real DriveLab cars through the committed
## adapter), and compares measured invariants against independently authored
## expectations.

const EightCarStressLabScript = preload(
	"res://tools/eight_car_stress_lab/eight_car_stress_lab.gd"
)

## Scenario labels, stable across runs so record identities are reproducible.
const STRAIGHT_CONTACT := "straight_grid_contact"
const STRAIGHT_CONTROL := "straight_free_control"
const SWEEPER_CONTROL := "sweeper_bend_control"

## Authored lateral grid columns. The handling-lab road is 12 m wide; two
## 1.8 m hulls at +/-2.0 m leave 2.2 m between hulls and 3.1 m to each edge.
const LEFT_LATERAL_M := -2.0
const RIGHT_LATERAL_M := 2.0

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


func check_int(actual: int, expected: int, message: String) -> void:
	checks += 1
	if actual != expected:
		failures.append("%s (actual=%s expected=%s)" % [message, actual, expected])


func check_string(actual: String, expected: String, message: String) -> void:
	checks += 1
	if actual != expected:
		failures.append("%s (actual=%s expected=%s)" % [message, actual, expected])


func check_vector_finite(value: Vector3, message: String) -> void:
	checks += 1
	if not (is_finite(value.x) and is_finite(value.y) and is_finite(value.z)):
		failures.append("%s (%s)" % [message, value])


# --- Authored scenarios -----------------------------------------------------


func make_scenarios() -> Array[EightCarStressLab.Scenario]:
	var scenarios: Array[EightCarStressLab.Scenario] = []
	scenarios.append(_straight_contact_scenario())
	scenarios.append(_straight_control_scenario())
	scenarios.append(_sweeper_control_scenario())
	return scenarios


func find_scenario(
	scenarios: Array[EightCarStressLab.Scenario], label: String
) -> EightCarStressLab.Scenario:
	for scenario in scenarios:
		if scenario.label == label:
			return scenario
	return null


## A closing 2x4 grid on the committed 500 m straight. Station increases in
## the travel direction, so rows 0 and 1 are the rear of the pack. The two
## rear rows run full throttle into the two light-throttle front rows, so the
## pack genuinely contacts through the committed adapter. The grid starts 10 m
## from the authored spawn so a contact cannot be a placement artifact.
func _straight_contact_scenario() -> EightCarStressLab.Scenario:
	var scenario := EightCarStressLab.Scenario.new()
	scenario.label = STRAIGHT_CONTACT
	scenario.description = (
		"2x4 grid on the committed straight; rear rows close into front rows"
	)
	scenario.bay_id = "straight"
	scenario.max_ticks = 240
	scenario.expect_contact = true
	for row in range(4):
		var throttle := 1.0 if row < 2 else 0.2
		for column in range(2):
			var lateral := LEFT_LATERAL_M if column == 0 else RIGHT_LATERAL_M
			scenario.placements.append({
				"lateral": lateral,
				"station": 10.0 + 6.0 * float(row),
				"heading": 0.0,
				"velocity": Vector2(0.0, 0.0),
			})
			scenario.throttle.append(throttle)
			scenario.brake.append(0.0)
			scenario.steer.append(0.0)
			scenario.steer_schedule.append([])
	return scenario


## The same 2x4 grid with 20 m longitudinal gaps and equal throttle. Every car
## runs the identical provisional command, so the control must observe no
## contact while still exercising eight real adapter ticks per frame.
func _straight_control_scenario() -> EightCarStressLab.Scenario:
	var scenario := EightCarStressLab.Scenario.new()
	scenario.label = STRAIGHT_CONTROL
	scenario.description = (
		"2x4 grid on the committed straight; equal throttle, 20 m gaps, no contact"
	)
	scenario.bay_id = "straight"
	scenario.max_ticks = 240
	scenario.expect_contact = false
	for row in range(4):
		for column in range(2):
			var lateral := LEFT_LATERAL_M if column == 0 else RIGHT_LATERAL_M
			scenario.placements.append({
				"lateral": lateral,
				"station": 10.0 + 20.0 * float(row),
				"heading": 0.0,
				"velocity": Vector2(0.0, 0.0),
			})
			scenario.throttle.append(0.5)
			scenario.brake.append(0.0)
			scenario.steer.append(0.0)
			scenario.steer_schedule.append([])
	return scenario


## A 2x4 grid on the committed sweeper's 50 m approach straight that follows
## the authored 90-degree left bend. Every car holds the same provisional
## command; the schedule switches to the bend's constant curvature steer at
## the authored 50 m approach end. The control must observe no contact while
## the eight cars are genuinely cornering.
func _sweeper_control_scenario() -> EightCarStressLab.Scenario:
	var scenario := EightCarStressLab.Scenario.new()
	scenario.label = SWEEPER_CONTROL
	scenario.description = (
		"2x4 grid on the committed sweeper approach following the 90-degree bend"
	)
	scenario.bay_id = "sweeper"
	scenario.max_ticks = 600
	scenario.expect_contact = false
	# Constant-curvature steer for the authored 120 m radius:
	# yaw_rate = steer * yaw_gain_grip * v = v / radius, so
	# steer = 1 / (radius * yaw_gain_grip) = 1 / (120 * 0.05) = 1/6.
	# The builder's left arc maps to a negative CarState steer.
	var bend_steer := -1.0 / (120.0 * 0.05)
	for row in range(4):
		for column in range(2):
			var lateral := LEFT_LATERAL_M if column == 0 else RIGHT_LATERAL_M
			scenario.placements.append({
				"lateral": lateral,
				"station": 5.0 + 5.0 * float(row),
				"heading": 0.0,
				"velocity": Vector2(0.0, 0.0),
			})
			scenario.throttle.append(0.4)
			scenario.brake.append(0.0)
			scenario.steer.append(0.0)
			scenario.steer_schedule.append([
				[0.0, 0.0],
				[50.0, bend_steer],
			])
	return scenario
