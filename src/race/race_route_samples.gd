class_name RaceRouteSamples
extends RefCounted
## Packed copy of one immutable CourseProgress sample table for hot lookups.
##
## CourseProgress exposes every sample field through a script getter, so a
## binary search or interpolation that reads samples directly pays a script
## call per field. Race ticks perform several such lookups per car. This copy
## is taken once; the packed arrays hold the same 64-bit stations and widths
## and the same Vector3 components, so lookups that perform the same
## arithmetic on them return bit-identical results.

const CourseProgress := preload("res://src/course/course_progress.gd")

var source: CourseProgress.Progress
var count := 0
var closed := false
var lap_length_m := 0.0
var stations := PackedFloat64Array()
var widths := PackedFloat64Array()
var positions := PackedVector3Array()
var forwards := PackedVector3Array()
var rights := PackedVector3Array()
var ups := PackedVector3Array()


func _init(p_progress: CourseProgress.Progress) -> void:
	source = p_progress
	if p_progress == null:
		return
	closed = p_progress.closed
	lap_length_m = p_progress.lap_length_m
	count = p_progress.progress_sample_count
	stations.resize(count)
	widths.resize(count)
	positions.resize(count)
	forwards.resize(count)
	rights.resize(count)
	ups.resize(count)
	for index in range(count):
		var sample: CourseProgress.ProgressSample = p_progress.progress_sample(index)
		stations[index] = sample.station_s
		widths[index] = sample.width_m
		positions[index] = sample.position
		forwards[index] = sample.forward
		rights[index] = sample.right
		ups[index] = sample.up


## Index of the last sample whose station is at or below `p_station`, or 0
## when the station precedes the table. This is the upper-biased binary search
## the race lookups historically performed on the sample objects.
func floor_index(p_station: float) -> int:
	var lo := 0
	var hi := count - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if stations[mid] <= p_station:
			lo = mid
		else:
			hi = mid - 1
	return lo
