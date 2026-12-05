extends SceneTree
## Focused bridge namespace contract; does not train a policy.
const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("NAMESPACE_FAIL ", label)


func _make(p_namespace: Variant) -> Dictionary:
	return Fixture.make_bridge(1000.0, {"observation_layout_revision": "ai_shared_v2", "episode_namespace": p_namespace})


func _run() -> void:
	var first := _make("jolt_1")
	_check(first.get("ok", false), "valid namespace is accepted")
	if not first.get("ok", false):
		_finish()
		return
	var second := _make("jolt_2")
	var replay := _make("jolt_1")
	_check(second.get("ok", false) and replay.get("ok", false), "independent namespaced bridges configure")
	if not second.get("ok", false) or not replay.get("ok", false):
		_finish()
		return
	var bridge_a: RaceTrainingBridge = first["bridge"]
	var bridge_b: RaceTrainingBridge = second["bridge"]
	var bridge_replay: RaceTrainingBridge = replay["bridge"]
	var reset_a := bridge_a.reset(1101, "racer")
	var reset_b := bridge_b.reset(1101, "racer")
	var reset_replay := bridge_replay.reset(1101, "racer")
	_check(reset_a.get("ok", false) and reset_b.get("ok", false) and reset_replay.get("ok", false), "named resets succeed")
	var id_a := str(reset_a.get("episode_id", ""))
	var id_b := str(reset_b.get("episode_id", ""))
	var id_replay := str(reset_replay.get("episode_id", ""))
	_check(not id_a.is_empty() and id_a != id_b, "different namespaces yield different IDs")
	_check(id_a == id_replay, "same namespace and reset sequence replay the ID")
	_check(bridge_a.reset_reward_details().get("episode_id", "") == id_a, "reset reward details use the namespaced ID")
	var again := bridge_a.reset(1101, "racer")
	_check(again.get("ok", false) and again.get("episode_id", "") != id_a, "repeated reset stays unique")
	_check(not bridge_a.initial_capture.get("options", {}).has("episode_namespace"), "namespace is not passed to simulation options")
	var legacy := Fixture.make_bridge(1000.0, {"observation_layout_revision": "ai_shared_v2"})
	_check(legacy.get("ok", false), "legacy bridge configures without namespace")
	if legacy.get("ok", false):
		var legacy_reset: Dictionary = legacy["bridge"].reset(1101, "racer")
		_check(legacy_reset.get("episode_id", "") == "sparrow.0:1101:racer:2", "legacy ID remains unchanged")
	for invalid in ["bad:namespace", "contains space", "a".repeat(65), 12]:
		var refused := _make(invalid)
		_check(not refused.get("ok", false) and refused.get("error", "") == "invalid_episode_namespace", "invalid namespace refused: " + str(invalid))
	_finish()


func _finish() -> void:
	print("NAMESPACE_SUMMARY ", JSON.stringify({"checks": checks, "failed": failures.size(), "failures": failures, "pass": failures.is_empty(), "training": false}))
	quit(0 if failures.is_empty() else 1)
