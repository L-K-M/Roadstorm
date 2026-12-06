extends SceneTree
## ci-timeout: 180
## PLAN M6.6 interruption checks for "save cup progress after every completed
## race, resume at the next grid, and apply the race reward exactly once"
## (docs/GAME_DESIGN.md "Career and rewards").
##
## Every profile lives in real files under a private user:// scratch directory
## and is published through ProfileSession. A simulated quit drops every
## in-memory profile, service result and session; the next step reopens the
## files with a new ProfileSession, exactly as a relaunch would. Covered:
##
## - quit after an acknowledged Career result and before the next grid;
## - replaying the acknowledged result after reopening pays nothing;
## - quit after a result was computed but before it was published: the round
##   is still pending, the replay pays once, and the interrupted writer cannot
##   publish its stale candidate over the replay;
## - quit after the final round: credits and car awards survive once, the
##   next cup opens and its first grid binds;
## - a solo Quick Race between Career rounds pays once across a reopen and the
##   next Career grid rebinds without changing points or credits;
## - a human DNF leaves the round pending and pays nothing.
##
## Write failures during publication are covered by tests/save/test_pending_result.gd.
## `--intentional-failure` adds one failed check and must exit 1.

const Model := preload("res://tools/economy_pacing_lab/economy_model.gd")
const Session := preload("res://src/save/profile_session.gd")
const Rewards := preload("res://src/progression/reward_rules.gd")
const Catalog := preload("res://src/progression/cup_catalog.gd")
const Cup := preload("res://src/progression/career_cup.gd")
const Launch := preload("res://src/progression/career_launch.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")

const MIN_CHECKS := 45
const COASTAL := "cup.coastal"
const HIGHLANDS := "cup.highlands"
const STYLE := 50
const CAR := Model.REFERENCE_CAR_ID

var _checks := 0
var _failures: Array[String] = []
var _root := ""
var _catalog: Dictionary = {}
var _sessions := 0


func _initialize() -> void:
	var intentional := false
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			intentional = true
		else:
			printerr("unknown reward interruption test argument: " + argument)
			quit(2)
			return
	_root = "user://reward-interruption-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_root)) != OK:
		printerr("REWARD_INTERRUPTION cannot create " + _root)
		quit(2)
		return
	var loaded := Catalog.load_default()
	_check(bool(loaded["ok"]), "production cup catalog loads")
	if bool(loaded["ok"]):
		_catalog = loaded["catalog"]
		_career_interruptions()
		_quick_race_between_rounds()
	if intentional:
		_check(false, "deliberate failure probe")
	_remove_tree(ProjectSettings.globalize_path(_root))
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("REWARD_INTERRUPTION_TEST ", JSON.stringify({"pass": passed, "checks": _checks, "min_checks": MIN_CHECKS,
		"failed": _failures.size(), "failures": _failures}))
	quit(0 if passed else 1)


func _career_interruptions() -> void:
	var path := _root.path_join("career.json")
	var first := _session(path)
	var created := first.save(Model.fresh_profile())
	_check(created.ok, "career: fresh profile saved")
	if not created.ok:
		return
	var cup := Catalog.cup_by_id(_catalog, COASTAL)
	var seed_value := Launch.cup_seed(Model.PROFILE_ID, COASTAL, int(created.profile["generation"]))
	var roster := Launch.build_roster(cup, Model.HUMAN_ID, CAR, seed_value)
	var started = Cup.start(created.profile, _catalog, COASTAL, Model.HUMAN_ID, roster["roster"], "rookie", seed_value)
	var published := first.save(started.profile) if started.ok else null
	_check(published != null and published.ok, "career: started cup published as the menu does")
	var ids := _ids(roster["roster"])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	# Quit at the first grid, then relaunch.
	var reopened := _reopen(path)
	var bound := Launch.bind(reopened, _catalog, COASTAL, CAR)
	_check(bound.ok and int(bound.context["round_index"]) == 0 and bound.context["course_id"] == cup["course_ids"][0],
		"career: relaunch binds the first grid")
	if not bound.ok:
		return
	var token_one: String = bound.context["pending_token"]
	var dnf_class := Model.classification(ids, 1, rng)
	(dnf_class["finish_order"] as Array).erase(Model.HUMAN_ID)
	(dnf_class["dnf"] as Array).append(Model.HUMAN_ID)
	var dnf = Cup.complete(reopened, _catalog, COASTAL, token_one, cup["course_ids"][0], dnf_class,
		Model.career_result(reopened, CAR, 8), 3, Model.SYNTHETIC_BEST_LAP_US, 0.0)
	_check(not dnf.ok and dnf.code == "human-dnf-event-pending" and dnf.credits == 0, "career: a human DNF pays nothing and stays pending")

	var session_one := _session(path)
	var loaded_one := session_one.load()
	var class_one := Model.classification(ids, 2, rng)
	var round_one = Cup.complete(loaded_one.profile, _catalog, COASTAL, token_one, cup["course_ids"][0], class_one,
		Model.career_result(loaded_one.profile, CAR, 2), 3, Model.SYNTHETIC_BEST_LAP_US, float(STYLE * 10))
	var pay_one := Model.payout(Rewards.Mode.CAREER_SOLO, 2, 3, STYLE)
	_check(round_one.ok and round_one.credits == pay_one, "career: round one pays %d" % pay_one)
	if not round_one.ok:
		return
	var acked := _publish(session_one, round_one.profile)
	_check(acked.ok, "career: round one result acknowledged by ProfileSession")

	# Quit between the results screen and the next grid.
	var after_one := _reopen(path)
	var event_one := String(token_one.get_slice(":", 1))
	_check(int(after_one.get("credits", -1)) == pay_one, "career: reopened wallet holds round one exactly once")
	_check((after_one.get("applied_transaction_ids", []) as Array).has(event_one), "career: reopened receipts hold the round one event")
	var resumed = Cup.resume(after_one, _catalog, COASTAL)
	_check(resumed.ok and resumed.code == "cup-active" and (after_one["cups"][COASTAL]["event_results"] as Array).size() == 1,
		"career: reopened cup resumes with one completed round")
	var next_grid := Launch.bind(after_one, _catalog, COASTAL, CAR)
	_check(next_grid.ok and int(next_grid.context["round_index"]) == 1 and next_grid.context["course_id"] == cup["course_ids"][1],
		"career: relaunch binds the second grid, not the first")
	var replay = Cup.complete(after_one, _catalog, COASTAL, token_one, cup["course_ids"][0], class_one,
		Model.career_result(after_one, CAR, 2), 3, Model.SYNTHETIC_BEST_LAP_US, float(STYLE * 10))
	_check(replay.ok and replay.already_applied and replay.credits == 0 and not replay.changed,
		"career: the acknowledged result replayed after reopen pays nothing")
	var conflicting = Cup.complete(after_one, _catalog, COASTAL, token_one, cup["course_ids"][0], Model.classification(ids, 1, rng),
		Model.career_result(after_one, CAR, 1), 3, Model.SYNTHETIC_BEST_LAP_US, float(STYLE * 10))
	_check(not conflicting.ok and conflicting.code == "conflicting-result-id", "career: a different result for the acknowledged event is refused")
	var progress_again := Model.Progress.complete(after_one, Model.career_result(after_one, CAR, 2), event_one, 3,
		Model.SYNTHETIC_BEST_LAP_US, float(STYLE * 10))
	_check(bool(progress_again.get("ok", false)) and bool(progress_again.get("already_applied", false)) and int(progress_again.get("credits", -1)) == 0,
		"career: RaceProgress sees the acknowledged event as already applied")
	if not next_grid.ok:
		return
	var token_two: String = next_grid.context["pending_token"]

	# Quit after the round two result was computed but before publication.
	var interrupted_session := _session(path)
	var interrupted_base := interrupted_session.load()
	var interrupted = Cup.complete(interrupted_base.profile, _catalog, COASTAL, token_two, cup["course_ids"][1],
		Model.classification(ids, 8, rng), Model.career_result(interrupted_base.profile, CAR, 8), 3,
		Model.SYNTHETIC_BEST_LAP_US, float(STYLE * 10))
	_check(interrupted.ok and interrupted.code == "cup-completed", "career: interrupted round two computed a completed-cup candidate")
	var before_ack := _reopen(path)
	_check(int(before_ack.get("credits", -1)) == pay_one and before_ack["cups"][COASTAL]["status"] == "active"
		and (before_ack["unlocked_car_ids"] as Array).size() == Schema.STARTER_CAR_IDS.size(),
		"career: an unpublished result leaves credits, cup and garage unchanged")
	var rebound := Launch.bind(before_ack, _catalog, COASTAL, CAR)
	_check(rebound.ok and int(rebound.context["round_index"]) == 1 and rebound.context["pending_token"] == token_two,
		"career: the interrupted round is offered again with the same pending event")

	var replay_session := _session(path)
	var replay_base := replay_session.load()
	var class_two := Model.classification(ids, 1, rng)
	var round_two = Cup.complete(replay_base.profile, _catalog, COASTAL, token_two, cup["course_ids"][1], class_two,
		Model.career_result(replay_base.profile, CAR, 1), 3, Model.SYNTHETIC_BEST_LAP_US, float(STYLE * 10))
	var pay_two := Model.payout(Rewards.Mode.CAREER_SOLO, 1, 3, STYLE)
	_check(round_two.ok and round_two.code == "cup-completed" and round_two.credits == pay_two, "career: the replayed final round pays %d" % pay_two)
	if not round_two.ok:
		return
	var final_ack := _publish(replay_session, round_two.profile)
	_check(final_ack.ok, "career: replayed final round acknowledged")
	var zombie := _publish(interrupted_session, interrupted.profile)
	_check(not zombie.ok and zombie.code == Session.STALE_WRITER, "career: the interrupted writer cannot publish its stale result (%s)" % zombie.code)

	# Quit after the final round, before the next cup.
	var done := _reopen(path)
	var track: Dictionary = done.get("cups", {}).get(COASTAL, {})
	var place := int(track.get("award_place", 0))
	var tiers := Catalog.apply_cup_awards(_catalog, COASTAL, place, Schema.STARTER_CAR_IDS.duplicate())
	_check(int(done.get("credits", -1)) == pay_one + pay_two, "career: reopened wallet holds both rounds once (%d)" % int(done.get("credits", -1)))
	_check(track.get("status", "") == "completed" and Array(round_two.awarded_cars) == Array(tiers["granted"])
		and (round_two.awarded_cars as Array).has("car.trailbox"), "career: completion awards match the stored cup place %d" % place)
	_check((done["unlocked_car_ids"] as Array).size() == Schema.STARTER_CAR_IDS.size() + (tiers["granted"] as Array).size(),
		"career: reopened garage holds each awarded car once")
	var repeat_final = Cup.complete(done, _catalog, COASTAL, token_two, cup["course_ids"][1], class_two,
		Model.career_result(done, CAR, 1), 3, Model.SYNTHETIC_BEST_LAP_US, float(STYLE * 10))
	_check(repeat_final.ok and repeat_final.already_applied and repeat_final.credits == 0 and (repeat_final.awarded_cars as Array).is_empty(),
		"career: replaying the final round after reopen pays and awards nothing")
	var available := Catalog.career_available_cup_ids(_catalog, Cup._completed_cups(done))
	_check(available.has(HIGHLANDS), "career: the completed cup opens Highlands after reopen")
	var highlands := Catalog.cup_by_id(_catalog, HIGHLANDS)
	var next_seed := Launch.cup_seed(Model.PROFILE_ID, HIGHLANDS, int(done["generation"]))
	var next_roster := Launch.build_roster(highlands, Model.HUMAN_ID, CAR, next_seed)
	var next_cup = Cup.start(done, _catalog, HIGHLANDS, Model.HUMAN_ID, next_roster["roster"], "rookie", next_seed)
	var next_session := _session(path)
	next_session.load()
	var next_saved := next_session.save(next_cup.profile) if next_cup.ok else null
	_check(next_saved != null and next_saved.ok, "career: Highlands starts and is published")
	var highlands_grid := Launch.bind(_reopen(path), _catalog, HIGHLANDS, CAR)
	_check(highlands_grid.ok and int(highlands_grid.context["round_index"]) == 0, "career: the Highlands first grid binds after reopen")


func _quick_race_between_rounds() -> void:
	var path := _root.path_join("interleave.json")
	var first := _session(path)
	var created := first.save(Model.fresh_profile())
	var cup := Catalog.cup_by_id(_catalog, COASTAL)
	var roster := Launch.build_roster(cup, Model.HUMAN_ID, CAR, 9)
	var started = Cup.start(created.profile, _catalog, COASTAL, Model.HUMAN_ID, roster["roster"], "rookie", 9) if created.ok else null
	var cup_saved := first.save(started.profile) if started != null and started.ok else null
	_check(cup_saved != null and cup_saved.ok, "interleave: cup started and saved")
	if cup_saved == null or not cup_saved.ok:
		return
	var stale_token: String = cup_saved.profile["cups"][COASTAL]["pending_token"]

	# A three-lap Quick Race consumes the event ID the saved cup token names.
	var quick_session := _session(path)
	var quick_base := quick_session.load()
	var quick := Model.apply_quick_race(quick_base.profile, CAR, 4, 3, STYLE)
	var quick_pay := Model.payout(Rewards.Mode.QUICK_RACE_SOLO, 4, 3, STYLE)
	_check(bool(quick.get("ok", false)) and int(quick.get("credits", -1)) == quick_pay, "interleave: Quick Race pays %d" % quick_pay)
	if not bool(quick.get("ok", false)):
		return
	var quick_ack := _publish(quick_session, quick["profile"])
	_check(quick_ack.ok, "interleave: Quick Race result acknowledged")
	var quick_event := "event-%012d" % int(quick_base.profile["next_event_sequence"])

	var reopened := _reopen(path)
	_check(int(reopened.get("credits", -1)) == quick_pay, "interleave: reopened wallet holds the Quick Race once")
	var again := Model.Progress.complete(reopened, Model.quick_race_result(reopened, CAR, 4), quick_event, 3,
		Model.SYNTHETIC_BEST_LAP_US, float(STYLE * 10))
	_check(bool(again.get("already_applied", false)) and int(again.get("credits", -1)) == 0, "interleave: the Quick Race replayed after reopen pays nothing")
	var stale = Cup.complete(reopened, _catalog, COASTAL, stale_token, cup["course_ids"][0],
		Model.classification(_ids(roster["roster"]), 1, RandomNumberGenerator.new()), Model.career_result(reopened, CAR, 1),
		3, Model.SYNTHETIC_BEST_LAP_US, 0.0)
	_check(not stale.ok and stale.credits == 0, "interleave: the stale cup token cannot pay (%s)" % stale.code)

	# The next Career grid rebinds through the menu's publish-then-bind path.
	var rebind := Launch.bind(reopened, _catalog, COASTAL, CAR)
	_check(not rebind.ok and rebind.code == "pending-rebind-required" and rebind.changed, "interleave: the next grid asks for a rebind")
	if rebind.code != "pending-rebind-required":
		return
	var rebind_session := _session(path)
	rebind_session.load()
	var rebind_saved := rebind_session.save(rebind.candidate)
	_check(rebind_saved.ok, "interleave: rebound candidate published")
	var after := _reopen(path)
	var bound := Launch.bind(after, _catalog, COASTAL, CAR)
	_check(bound.ok and int(bound.context["round_index"]) == 0 and bound.context["pending_token"] != stale_token,
		"interleave: the first grid binds with a fresh pending event")
	_check(int(after.get("credits", -1)) == quick_pay and int(after["cups"][COASTAL]["points"]) == 0,
		"interleave: rebinding changes neither credits nor cup points")
	if not bound.ok:
		return
	var race_session := _session(path)
	var race_base := race_session.load()
	var round_one = Cup.complete(race_base.profile, _catalog, COASTAL, bound.context["pending_token"], cup["course_ids"][0],
		Model.classification(_ids(roster["roster"]), 3, RandomNumberGenerator.new()), Model.career_result(race_base.profile, CAR, 3),
		3, Model.SYNTHETIC_BEST_LAP_US, float(STYLE * 10))
	var career_pay := Model.payout(Rewards.Mode.CAREER_SOLO, 3, 3, STYLE)
	var ack := _publish(race_session, round_one.profile) if round_one.ok else null
	_check(ack != null and ack.ok and round_one.credits == career_pay, "interleave: the rebound round pays %d and is acknowledged" % career_pay)
	_check(int(_reopen(path).get("credits", -1)) == quick_pay + career_pay, "interleave: reopened wallet holds each event exactly once")


## Mirrors RaceWorld._publish_solo_profile: lift the candidate generation past
## the session baseline and publish through ProfileSession.
func _publish(session: Session, candidate: Dictionary) -> Session.Result:
	var next := candidate.duplicate(true)
	next["generation"] = maxi(int(next["generation"]), session.baseline_generation + 1)
	return session.save(next)


## A relaunch: a brand-new ProfileSession reads the files. Returns the loaded
## profile or an empty Dictionary (recorded as a failed check).
func _reopen(path: String) -> Dictionary:
	var loaded := _session(path).load()
	_check(loaded.ok and loaded.writable and Schema.validate(loaded.profile).ok, "reopen %s loads a valid writable profile (%s)" % [path.get_file(), loaded.code])
	return loaded.profile if loaded.ok else {}


func _session(path: String) -> Session:
	_sessions += 1
	return Session.new(path, path + ".bak", Model.PROFILE_ID, "interruption-%d" % _sessions)


func _ids(roster: Array) -> Array:
	var ids: Array = []
	for participant: Dictionary in roster:
		ids.append(participant["participant_id"])
	return ids


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)


func _remove_tree(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return
	for file in directory.get_files():
		directory.remove(file)
	for child in directory.get_directories():
		_remove_tree(path.path_join(child))
	DirAccess.remove_absolute(path)
