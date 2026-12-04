extends "res://tools/attributed_impact_lab/validate_attributed_impact_lab.gd"

const TICKS := 1000
const WARMUP := 20
const VARIANTS := ["disabled", "capture_only", "capture_feed"]

func _ready() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var records := []
	for variant in VARIANTS:
		case_id = variant
		await _run_variant(variant, records)
		_clear_world()
	print("ATTRIBUTED_IMPACT_BENCHMARK " + JSON.stringify({
		"schema": "roadstorm.attributed_impact_benchmark.v1",
		"engine": Engine.get_version_info()["string"],
		"physics": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"ticks": TICKS,
		"warmup": WARMUP,
		"records": records,
		"performance_acceptance": false,
	}))
	get_tree().quit(0)

func _run_variant(variant: String, records: Array) -> void:
	var inputs := _multi_pair_inputs()
	var typed: Array[RaceMotionTick.CarInput] = []
	for input in inputs:
		typed.append(input as RaceMotionTick.CarInput)
	var config := CarCarResolver.Config.new()
	config.capture_response_witnesses = variant != "disabled"
	var coordinator := RaceMotionTick.new(_config(), config)
	var feed: Feed = _new_feed() if variant == "capture_feed" else null
	var starts := []
	for input in inputs:
		starts.append(input.body.global_transform)
	var tick_samples := PackedInt64Array()
	var feed_samples := PackedInt64Array()
	var digest := ""
	var witness_digest := ""
	var published := 0
	for iteration in range(TICKS + WARMUP):
		for index in range(inputs.size()):
			inputs[index].body.global_transform = starts[index]
			inputs[index].body.collision_mask = 0
		var tick_start := Time.get_ticks_usec()
		var tick_index := iteration + 1 if variant == "capture_feed" else 1
		var result := coordinator.tick(typed, tick_index)
		var tick_elapsed := Time.get_ticks_usec() - tick_start
		if not result.ok:
			printerr("benchmark tick refused: ", result.reason)
			get_tree().quit(1)
			return
		if feed != null:
			var feed_start := Time.get_ticks_usec()
			var report := feed.accept(result)
			var feed_elapsed := Time.get_ticks_usec() - feed_start
			var expected_published := 4 if iteration == 0 else 0
			var expected_coalesced := 0 if iteration == 0 else 4
			if not report.is_clean() or report.published.size() != expected_published \
					or report.coalesced != expected_coalesced:
				printerr("benchmark feed refused: ", report.refused)
				get_tree().quit(1)
				return
			published += report.published.size()
			if iteration >= WARMUP:
				feed_samples.append(feed_elapsed)
		if iteration == WARMUP:
			digest = result.resolver_result.digest()
			witness_digest = result.response_witness_digest
		elif iteration > WARMUP:
			if result.resolver_result.digest() != digest:
				printerr("benchmark physics digest changed")
				get_tree().quit(1)
				return
			if variant != "capture_feed" and result.response_witness_digest != witness_digest:
				printerr("benchmark witness digest changed")
				get_tree().quit(1)
				return
		if iteration >= WARMUP:
			tick_samples.append(tick_elapsed)
	records.append({
		"variant": variant,
		"digest": digest,
		"witness_digest": witness_digest,
		"published": published,
		"ledger_events": feed.ledger.event_count() if feed != null else 0,
		"tick_us": _summary(tick_samples),
		"feed_us": _summary(feed_samples),
	})

func _summary(samples: PackedInt64Array) -> Dictionary:
	if samples.is_empty():
		return {"count": 0}
	var total := 0
	var minimum := samples[0]
	var maximum := samples[0]
	for sample in samples:
		total += sample
		minimum = mini(minimum, sample)
		maximum = maxi(maximum, sample)
	return {
		"count": samples.size(),
		"mean": float(total) / float(samples.size()),
		"p50": _percentile(samples, 0.50),
		"p95": _percentile(samples, 0.95),
		"p99": _percentile(samples, 0.99),
		"min": minimum,
		"max": maximum,
		"samples_us": samples,
	}

func _percentile(samples: PackedInt64Array, fraction: float) -> int:
	var sorted := samples.duplicate()
	sorted.sort()
	var rank := int(ceil(fraction * float(sorted.size()))) - 1
	return sorted[clampi(rank, 0, sorted.size() - 1)]
