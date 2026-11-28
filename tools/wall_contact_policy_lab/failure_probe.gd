extends SceneTree
## Deliberate failing-check proof for the wall-contact policy laboratory.
##
## Exit code 3 is deliberately distinctive: a passing run of this probe would
## mean the lab cannot detect a failing check. The passing controls also pin the
## provisional sustained-slide surface (the `publish_slide` decision name and the
## slide telemetry counters), so a regression that drops them fails here too.

const Policy := preload("res://src/simulation/wall_contact_policy.gd")
const ChecksScript := preload(
	"res://tools/wall_contact_policy_lab/wall_contact_policy_checks.gd"
)


func _initialize() -> void:
	var probe_case := ChecksScript.Case.new()
	probe_case.name = "deliberate_failure"
	probe_case.check(true, "control check passes")
	probe_case.equal(
		Policy.decision_name(Policy.Decision.PUBLISH_SLIDE),
		"publish_slide",
		"the provisional slide decision round trips through its stable name"
	)
	probe_case.check(
		Policy.COUNTER_KEYS.has("slide_events")
		and Policy.COUNTER_KEYS.has("suppressed_slide"),
		"the slide telemetry counters are registered"
	)
	probe_case.check(false, "deliberate failure: a failing assertion must fail the run")
	var report := probe_case.result()

	print("WALL_CONTACT_POLICY_LAB_FAILURE_PROBE ", JSON.stringify(report))
	print("CHECKS_TOTAL=", report["checks"], " CHECKS_FAILED=", report["checks_failed"])

	quit(3)
