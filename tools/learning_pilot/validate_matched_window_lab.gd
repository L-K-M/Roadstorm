extends SceneTree
## Focused entry point for deterministic matched-window acceptance checks.
const Lab := preload("res://tools/learning_pilot/matched_window_lab.gd")

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var seed := 31337
	var seed_index := args.find("--seed")
	if seed_index >= 0 and seed_index + 1 < args.size():
		seed = int(args[seed_index + 1])
	var self_report: Dictionary = Lab.self_test()
	var classic_report: Dictionary = Lab.classic_prefix_probe(seed)
	var report := {"schema": "roadstorm.matched_window.validation.v1",
		"pass": bool(self_report.get("pass", false)) and bool(classic_report.get("ok", false)),
		"engine": Engine.get_version_info(), "self_test": self_report, "classic_prefix_probe": classic_report,
		"learned_pair_counts": "deferred: no trained ai_shared_v2 actor exists",
		"style_conclusion": "deferred: synthetic labels and one Classic probe cannot establish style",
		"files": {"style_tactics_sha256": FileAccess.get_sha256("res://tools/learning_pilot/style_tactics.gd"),
			"matched_window_lab_sha256": FileAccess.get_sha256("res://tools/learning_pilot/matched_window_lab.gd"),
			"validator_sha256": FileAccess.get_sha256("res://tools/learning_pilot/validate_matched_window_lab.gd")}}
	print("MATCHED_WINDOW_VALIDATION " + JSON.stringify(report))
	quit(0 if bool(report["pass"]) else 1)
