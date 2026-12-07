extends SceneTree
## Real-Jolt wall scenario sweep for re-measuring the lab's pinned rows.
##
## A data producer, not a check: it runs the lab's own steering scenario
## (`_run_steering_scenario`, the laboratory tuning, the shared start before a
## straight wall) over a parameter grid and prints one
## `WALL_SCENARIO_SWEEP <json>` line per scenario with every committed witness:
## published region, point-only region, local point and response normal,
## severity, side/end plane insets and normalized plane distances. The rows of
## `real_jolt_nonzero_heading_corner`, `real_jolt_narrow_wall_end` and
## `real_jolt_1_2_wall_end_envelope` were selected from its output on 0d73387
## (docs/evidence/quarantine-handling-20261206.md).
##
##   godot --headless --fixed-fps 60 --path <scratch> \
##       --script res://tools/wall_impact_lab/scenario_sweep.gd -- \
##       --widths=0.6,1.2,60 --speeds=8,20,35 --headings=0.3,0.785398 \
##       --steers=-1,0,1 --throttles=0,1 [--velocity=straight|nose|nose_cos] \
##       [--offsets=x:y,x:y]
##
## `--velocity=straight` (default) starts every run at (0, speed), the lab's
## convention; `nose` starts the velocity along the nose at `speed`;
## `nose_cos` starts it along the nose at `speed * cos(heading)`. These are the
## three conventions of the 0d73387 sweep. `--offsets` adds road-plane start
## offsets in metres to the shared start.


const VELOCITY_CONVENTIONS: Array = ["straight", "nose", "nose_cos"]


class SweepDriver extends "res://tools/wall_impact_lab/wall_impact_lab_driver.gd":
	var grid: Dictionary = {}

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		_sweep()

	func _sweep() -> void:
		var body_checks := BodyLabChecksScript.new()
		var combos: Array = []
		for offset in grid["offsets"]:
			for width in grid["widths"]:
				for speed in grid["speeds"]:
					for heading in grid["headings"]:
						for steer in grid["steers"]:
							for throttle in grid["throttles"]:
								combos.append([offset, width, speed, heading, steer, throttle])
		for combo in combos:
			var offset: Vector2 = combo[0]
			var heading: float = combo[3]
			var speed: float = combo[2]
			var velocity := Vector2(0.0, speed)
			if grid["velocity"] == "nose":
				velocity = Vector2(sin(heading), cos(heading)) * speed
			elif grid["velocity"] == "nose_cos":
				velocity = Vector2(sin(heading), cos(heading)) * speed * cos(heading)
			var report: Dictionary = await _run_steering_scenario(
				"sweep", _nonzero_heading_probe_start(heading) + offset,
				velocity, heading,
				body_checks.make_steer_command(combo[4], combo[5]),
				NONZERO_HEADING_CORNER_TICKS, combo[1]
			)
			print("WALL_SCENARIO_SWEEP ", JSON.stringify({
				"velocity": grid["velocity"], "offset": [offset.x, offset.y],
				"width": combo[1], "speed": speed, "heading": heading,
				"steer": combo[4], "throttle": combo[5],
				"witnesses": _rows(report),
			}))
		print("WALL_SCENARIO_SWEEP_DONE scenarios=%d" % combos.size())
		get_tree().quit(0)

	func _rows(report: Dictionary) -> Array:
		var config: MotorBodyAdapter.Config = report["config"]
		var half := config.hull_size_m * 0.5
		var rows: Array = []
		for witness in report["witnesses"]:
			var result: MotorBodyAdapter.Result = witness["result"]
			var tick: int = witness["index"]
			var outcome := ProducerScript.produce(
				result, config, "car-sweep", "evt-sweep-%d" % tick, "", tick
			)
			if not outcome.is_ok():
				rows.append({"tick": tick, "produced": false})
				continue
			var event := outcome.event
			var point := event.contact_point_local_m
			var normal := _local_response_normal(result)
			var point_region := _baseline_point_only_region(point, config.hull_size_m)
			rows.append({
				"tick": tick, "produced": true, "valid": event.is_valid(),
				"region": ImpactEvent.REGION_NAMES[event.region],
				"point_rule_region": ImpactEvent.REGION_NAMES[point_region],
				"local_point": [point.x, point.z], "local_normal": [normal.x, normal.z],
				"severity_m_s": event.severity_m_s,
				"inset_x_m": half.x - absf(point.x), "inset_z_m": half.z - absf(point.z),
				"plane_distance_x": _normalized_plane_distance(point.x, half.x),
				"plane_distance_z": _normalized_plane_distance(point.z, half.z),
			})
		return rows


func _initialize() -> void:
	var grid := {
		"widths": [0.6, 1.2, 60.0],
		"speeds": [8.0, 20.0, 35.0],
		"headings": [0.785398],
		"steers": [-1.0, 0.0, 1.0],
		"throttles": [0.0, 1.0],
		"velocity": "straight",
		"offsets": [Vector2.ZERO],
	}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		if parts.size() != 2:
			continue
		var key := parts[0]
		if key == "velocity":
			grid["velocity"] = parts[1]
		elif key == "offsets":
			var offsets: Array = []
			for pair in parts[1].split(","):
				var xy := pair.split(":")
				offsets.append(Vector2(float(xy[0]), float(xy[1])))
			grid["offsets"] = offsets
		elif grid.has(key):
			var values: Array = []
			for value in parts[1].split(","):
				values.append(float(value))
			grid[key] = values
	if not VELOCITY_CONVENTIONS.has(grid["velocity"]):
		push_error("scenario_sweep: unknown --velocity=%s" % grid["velocity"])
		quit(2)
		return
	var driver := SweepDriver.new()
	driver.name = "WallScenarioSweep"
	driver.grid = grid
	root.add_child.call_deferred(driver)
