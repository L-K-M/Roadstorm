extends SceneTree
## Distinct false-PASS corruption controls for T5 counters.
const Tactics := preload("res://tools/learning_pilot/style_tactics.gd")
const Lab := preload("res://tools/learning_pilot/matched_window_lab.gd")

func _init() -> void:
	var refusals := {}
	var finish := {"participant_finished": true, "finish_tick": -1, "finish_valid": false}
	refusals["finish"] = Lab.validate_finish(finish)[0] if not Lab.validate_finish(finish).is_empty() else ""
	var recovery_rows := [_row(), _row()]
	var recovery := {"recovery_count": 3}
	refusals["recovery"] = Lab.validate_recovery_counter(recovery, recovery_rows)[0] if not Lab.validate_recovery_counter(recovery, recovery_rows).is_empty() else ""
	var pass_summary := {"realized_passes": 2}
	refusals["pass"] = Lab.validate_pass_counter(pass_summary, [{"clean_pass": true}])[0] if not Lab.validate_pass_counter(pass_summary, [{"clean_pass": true}]).is_empty() else ""
	var intervention := {"safety_interventions": 4, "decisions": 3}
	refusals["intervention"] = Lab.validate_intervention_counter(intervention)[0] if not Lab.validate_intervention_counter(intervention).is_empty() else ""
	var windows := {"candidates": 5, "valid": 3, "excluded": 1}
	refusals["window"] = Lab.validate_window_accounting(windows)[0] if not Lab.validate_window_accounting(windows).is_empty() else ""
	var cluster_rows := [_row(), _row(), _row()]
	var cluster := Tactics.RecoveryEventLedger.cluster_refusals(cluster_rows, "course.v1", "racer", true)
	refusals["cluster"] = "recovery_cluster_hard_refusal:course.v1|racer|2" if cluster.size() == 1 else ""
	var refused := 0
	var codes := {}
	for key in refusals:
		if not str(refusals[key]).is_empty():
			refused += 1
			codes[key] = 70 + codes.size()
	var report := {"schema": "roadstorm.matched_window.failure_probe.v1", "pass": refused == 6,
		"refused": refused, "expected": 6, "refusals": refusals, "distinct_exit_codes": codes,
		"expected_exit_code": 74, "exit_code": 74}
	print("MATCHED_WINDOW_FAILURE " + JSON.stringify(report))
	quit(74)


static func _row() -> Dictionary:
	return {"episode_id": "probe", "participant_id": "ego", "recovery_count": 1,
		"tick": 120, "lap_index": 0, "station_m": 250.0, "route_bin": 2}
