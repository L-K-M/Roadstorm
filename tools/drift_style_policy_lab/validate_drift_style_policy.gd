extends SceneTree
const Style := preload("res://src/simulation/drift_style_policy.gd")
const Surge := preload("res://src/simulation/surge_policy.gd")
const Drift := preload("res://src/simulation/drift_phase_model.gd")

var checks := 0
var failures := 0

func check(ok: bool, name: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", name)

func sample(heading: float, overrides: Dictionary = {}) -> Dictionary:
	var row := {"lap": 0, "turn_key": "coast.right", "zone_sign": 1,
		"grounded": true, "speed": 20.0, "slip_deg": 25.0, "drift_sign": 1,
		"phase": Drift.Phase.SUSTAINED, "event": Drift.Event.NONE,
		"forward_travel": 0.5, "valid_travel": true, "course_heading": heading,
		"contact": false, "reset": false, "immunity": false}
	row.merge(overrides, true)
	return row

func run(row_state: Style.State, rows: Array) -> Dictionary:
	var decision: Dictionary = {}
	for row in rows:
		decision = Style.evaluate(row_state, row)
		if not bool(decision.get("ok", false)):
			break
		row_state = decision.state
	return decision

func rows(count: int, start_heading: float = 0.0, overrides: Dictionary = {}) -> Array:
	var result: Array = []
	for i in range(count):
		result.append(sample(start_heading + float(i), overrides))
	return result

func ready() -> Style.State:
	var state := Style.State.new()
	state.eligibility.suppressed = false
	return state

func _initialize() -> void:
	if "--deliberate-failure" in OS.get_cmdline_user_args():
		check(false, "deliberate failure control")
		_finish()
		return
	var positive := ready()
	var decision := run(positive, rows(96))
	check(bool(decision.ok) and Style.total_points(decision.state) == 20, "96-tick qualified trace earns exactly 20/s")
	check(int(decision.state.points_by_turn_lap["0:coast.right"]) == 20, "integer points stored per turn/lap")
	check(str(decision.rule_revision) == Style.RULE_REVISION, "explicit style rule revision")
	# Qualification occurs at tick 36; ticks 37..39 earn the first point.
	var boundary := ready()
	for i in range(36):
		boundary = Style.evaluate(boundary, sample(float(i))).state
	check(bool(Style.evaluate(boundary, sample(36.0)).qualified), "qualification at 0.6 s/18 m/36 degrees")
	boundary = Style.evaluate(boundary, sample(36.0)).state
	check(Style.total_points(boundary) == 0, "qualification tick is not retroactively scored")
	boundary = Style.evaluate(boundary, sample(37.0)).state
	check(Style.total_points(boundary) == 0, "first post-qualification tick does not score")
	boundary = Style.evaluate(boundary, sample(38.0)).state
	check(Style.total_points(boundary) == 1, "third qualifying tick scores one")
	# Reverse, invalid travel, straight weave and sign mismatch never qualify.
	for case_name in ["reverse", "invalid-travel", "weave", "opposite-sign", "airborne", "upper-slip"]:
		var overrides := {}
		match case_name:
			"reverse": overrides = {"forward_travel": -0.5}
			"invalid-travel": overrides = {"valid_travel": false}
			"weave": overrides = {"turn_key": "", "zone_sign": 0, "drift_sign": 0, "slip_deg": 0.0}
			"opposite-sign": overrides = {"zone_sign": -1}
			"airborne": overrides = {"grounded": false, "phase": Drift.Phase.AIRBORNE}
			"upper-slip": overrides = {"slip_deg": 40.01}
		var rejected := ready()
		decision = run(rejected, rows(100, 0.0, overrides))
		check(bool(decision.ok) and Style.total_points(decision.state) == 0, case_name + " earns zero")
	# Inclusive design bounds and high speed do not change tick tempo.
	for speed in [12.0, 80.0]:
		var bounded := ready()
		decision = run(bounded, rows(96, 0.0, {"speed": speed, "slip_deg": 40.0}))
		check(Style.total_points(decision.state) == 20, "speed %s at 40-degree bound keeps 20/s" % speed)
	var low_slip := ready()
	decision = run(low_slip, rows(96, 0.0, {"slip_deg": 11.99}))
	check(Style.total_points(decision.state) == 0, "below lower slip bound earns zero")
	var low_speed := ready()
	decision = run(low_speed, rows(96, 0.0, {"speed": 11.99}))
	check(Style.total_points(decision.state) == 0, "below speed bound earns zero")
	# Short travel and short heading fail even with enough elapsed time.
	for case_name in ["short-travel", "short-heading", "short-time"]:
		var overrides := {"forward_travel": 0.05} if case_name == "short-travel" else {}
		var count := 35 if case_name == "short-time" else 96
		var rejected := ready()
		var trace: Array = []
		for i in range(count):
			trace.append(sample(0.0 if case_name == "short-heading" else float(i), overrides))
		decision = run(rejected, trace)
		check(Style.total_points(decision.state) == 0, case_name + " earns zero")
	# Contact preserves earned points, cancels accrual and requires full recovery.
	var interrupted := ready()
	interrupted = run(interrupted, rows(50)).state
	var earned := Style.total_points(interrupted)
	check(earned == 4, "interrupted trace has independently known earned total")
	var contact := sample(50.0, {"contact": true})
	interrupted = Style.evaluate(interrupted, contact).state
	check(Style.total_points(interrupted) == earned and interrupted.eligibility.suppressed, "contact cancels attempt but preserves points")
	for i in range(29):
		interrupted = Style.evaluate(interrupted, sample(50.0, {"phase": Drift.Phase.GRIP, "slip_deg": 0.0, "drift_sign": 0})).state
	check(Style.total_points(interrupted) == earned and interrupted.eligibility.suppressed, "recovery below both thresholds still suppresses")
	interrupted = Style.evaluate(interrupted, sample(50.0, {"phase": Drift.Phase.GRIP, "slip_deg": 0.0, "drift_sign": 0})).state
	check(not interrupted.eligibility.suppressed, "10 m and 0.5 s contact-free rearms")
	for i in range(50):
		interrupted = Style.evaluate(interrupted, sample(50.0 + float(i))).state
	check(Style.total_points(interrupted) == earned + 4, "reentry requires requalification and resumes at 20/s")
	# Loss of eligibility also rearms without erasing points.
	var loss := ready()
	loss = run(loss, rows(50)).state
	loss = Style.evaluate(loss, sample(50.0, {"slip_deg": 50.0})).state
	check(not loss.eligibility.attempt_active and Style.total_points(loss) == earned, "eligibility loss stops and preserves")
	loss = Style.evaluate(loss, sample(51.0)).state
	check(Style.total_points(loss) == earned, "one reentry tick cannot double-accumulate")
	# One cap per distinct turn ID per lap, reset only on lap change.
	var capped := ready()
	decision = run(capped, rows(276))
	check(Style.total_points(decision.state) == Style.TURN_LAP_CAP, "per-turn/lap cap is 80")
	capped = decision.state
	capped = Style.evaluate(capped, sample(276.0)).state
	check(Style.total_points(capped) == 80, "capped turn cannot accumulate again")
	capped = Style.evaluate(capped, sample(277.0, {"turn_key": "coast.left", "zone_sign": -1, "drift_sign": -1, "slip_deg": -25.0})).state
	check(Style.total_points(capped) == 80, "distinct turn has an independent cap")
	var left_trace: Array = []
	for i in range(276):
		left_trace.append(sample(277.0 - float(i), {"turn_key": "coast.left", "zone_sign": -1, "drift_sign": -1, "slip_deg": -25.0}))
	capped = run(capped, left_trace).state
	check(Style.total_points(capped) == 160, "two distinct turns can each earn 80")
	capped = Style.evaluate(capped, sample(3.0, {"lap": 1, "turn_key": "coast.right"})).state
	capped = run(capped, rows(276, 3.0, {"lap": 1})).state
	check(Style.total_points(capped) == 240, "new lap resets same-turn cap and old points remain")
	# Invalid/non-60 Hz input refuses without mutating the prior state.
	var frozen := ready()
	frozen = run(frozen, rows(50)).state
	var before_total := Style.total_points(frozen)
	for bad in [{}, sample(NAN), sample(0.0, {"speed": INF}), sample(0.0, {"grounded": 1})]:
		var refused := Style.evaluate(frozen, bad)
		check(not bool(refused.ok) and refused.state == frozen and Style.total_points(frozen) == before_total, "malformed sample refused atomically")
	var bad_dt := Style.evaluate(frozen, sample(50.0), 1.0 / 30.0)
	check(not bool(bad_dt.ok) and Style.total_points(frozen) == before_total, "non-60 Hz accrual refused")
	# Replaying the same committed trace from copied state is byte-for-byte stable.
	var trace := rows(600)
	var replay_a := ready()
	var replay_b := replay_a.duplicate_state()
	var digest_a := ""
	var digest_b := ""
	for row in trace:
		var a := Style.evaluate(replay_a, row)
		var b := Style.evaluate(replay_b, row)
		replay_a = a.state
		replay_b = b.state
		digest_a += str(a.points_delta)
		digest_b += str(b.points_delta)
	check(digest_a == digest_b and replay_a.points_by_turn_lap == replay_b.points_by_turn_lap, "deterministic replay deltas and totals")
	check(replay_a.eligibility.qualifying_time == replay_b.eligibility.qualifying_time, "deterministic replay eligibility state")
	# Heading seam uses wrapped delta, not an artificial 352-degree turn.
	var seam := ready()
	decision = run(seam, rows(96, 176.0))
	check(Style.total_points(decision.state) == 20, "wrapped authored heading change qualifies")
	_finish()

func _finish() -> void:
	print("drift_style_policy checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
