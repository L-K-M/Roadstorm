extends SceneTree
## ci-timeout: 120
## Regression for DriveLab surge qualification outside the controlled test mode.
##
## `DriveLab._surge_sample()` fed `SurgePolicy` the `CarState` slip convention
## (positive when the velocity is right of the nose). `SurgePolicy` requires
## nose-rotation-positive slip (`slip * zone_sign >= MIN_SLIP` with the zone
## sign equal to the drift sign), so a clean, in-band DriveLab drift into the
## turn could never qualify and never earned its exit surge.
##
## The case drives the committed `scenes/laboratory/drive_lab.tscn` through the
## J39 sweeper fixture with the J39 drift controller (Comet stock, centerline,
## fixed profile parameter 9 m/s^2) and a route-supplied qualification
## context, with `controlled_surge_test` off, so DriveLab's real `SurgePolicy`
## decides the grant. The same drift in controlled mode is the control.
##
## Run headless from an isolated project copy:
##   godot --headless --path <copy> --script res://tests/handling/drive_lab_surge_qualification.gd
##
## Exit code 0 = every check passed, 1 = at least one check failed.

const Factory := preload("res://tools/grip_drift_comparison/track_factory.gd")
const LineScript := preload("res://tools/grip_drift_comparison/limit_line.gd")
const Runner := preload("res://tools/grip_drift_comparison/fixture_runner.gd")
const Cars := preload("res://tools/grip_drift_comparison/car_setup.gd")
const Ctl := preload("res://tools/grip_drift_comparison/style_controller.gd")

const TRACK_ID := "sweeper"
const CAR_ID := "car.balanced_starter"
const LINE_USAGE := 0.0
const DRIFT_PROFILE_A_M_S2 := 9.0
const SURGE_DELTA_M_S := 1.0

var checks := 0
var failures: Array[String] = []
var _holder: Node3D = null


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		print("FAIL: ", label)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_holder = Node3D.new()
	root.add_child(_holder)
	var cars: Dictionary = Cars.load_cars()
	var built: Dictionary = Factory.build(TRACK_ID)
	check(bool(cars.get("ok", false)) and bool(built.get("ok", false)), "fixture and car inputs load")
	if not failures.is_empty():
		await _finish()
		return
	var policy: Dictionary = await Runner.run_jolt(_spec(cars["cars"][CAR_ID]["stock"], built["track"], true), _holder)
	var controlled: Dictionary = await Runner.run_jolt(_spec(cars["cars"][CAR_ID]["stock"], built["track"], false), _holder)
	print("SURGE_QUALIFICATION ", JSON.stringify({
		"policy_clean": policy["clean"], "policy_triggers": policy["surge_triggers"],
		"policy_shadow_corrected": policy["shadow_policy_grants_corrected_sign"],
		"controlled_clean": controlled["clean"], "controlled_triggers": controlled["surge_triggers"],
	}))
	check(bool(controlled["clean"]) and int(controlled["surge_triggers"]) == 1, "control: the clean drift exit grants once in controlled mode")
	check(bool(policy["clean"]), "the policy-mode drift is clean")
	check(int(policy["shadow_policy_grants_corrected_sign"]) == 1, "the drift is in band and qualifies under SurgePolicy with nose-rotation-positive slip")
	check(int(policy["surge_triggers"]) == 1, "DriveLab's own SurgePolicy grants the clean in-band drift exactly once")
	await _finish()


func _spec(tuning, track, qualification: bool) -> Runner.RunSpec:
	var line := LineScript.new()
	line.build(track, LINE_USAGE)
	var spec := Runner.RunSpec.new()
	spec.track = track
	spec.line = line
	spec.style = Ctl.Style.DRIFT
	spec.a_param = DRIFT_PROFILE_A_M_S2
	spec.tuning = tuning
	spec.drift_tuning = Cars.drift_tuning_for(tuning)
	spec.surface_table = Cars.SURFACE_TABLE
	spec.surge_delta_m_s = SURGE_DELTA_M_S
	spec.backend = Runner.Backend.JOLT
	spec.origin_m = Factory.drive_lab_origin(TRACK_ID)
	spec.jolt_qualification_context = qualification
	return spec


func _finish() -> void:
	# Let the DriveLab instances queued for deletion free before quitting. The
	# audio server's mixing thread releases their stopped WAV playbacks in real
	# time, not per frame, so a short wall-clock wait avoids an ObjectDB leak
	# warning at exit (observed: two AudioStreamWAV and two playbacks).
	_holder.queue_free()
	for _i in 8:
		await physics_frame
	OS.delay_msec(300)
	await process_frame
	print("DRIVE_LAB_SURGE_QUALIFICATION {\"checks\":%d,\"failed\":%d}" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)
