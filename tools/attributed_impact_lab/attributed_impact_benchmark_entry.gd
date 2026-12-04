extends SceneTree

const BenchmarkScript := preload("res://tools/attributed_impact_lab/attributed_impact_benchmark.gd")

func _initialize() -> void:
	var benchmark := Node.new()
	benchmark.name = "AttributedImpactBenchmark"
	benchmark.set_script(BenchmarkScript)
	root.add_child.call_deferred(benchmark)
