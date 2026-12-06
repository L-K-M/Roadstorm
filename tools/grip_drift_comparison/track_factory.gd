extends RefCounted
## Builds J39 tracks from the committed handling fixture contracts.
##
## Every corner fixture (`sweeper`, `hairpin`, `esses`, `gravel`) is read from
## `fixtures/handling/<id>.json`: its authored segment list, widths, surfaces
## and the rolling entry speed of its runs (identical for both runs of every
## fixture). The esses fixture has no DriveLab bay and no lab geometry builder;
## this lab samples it from the same contract as the others and records that it
## is driven on open flat ground.
##
## The mixed chain concatenates the four authored segment lists in the order
## sweeper, esses, gravel, hairpin. That order is the only start-with-sweeper
## order whose path does not cross itself (closest approach between
## non-adjacent parts 58 m); a closed loop is impossible with exactly these
## segments, because in every order the concatenated lists end away from their
## start. The chain starts with the sweeper's 30 m/s rolling entry.

const TrackScript := preload("res://tools/grip_drift_comparison/fixture_track.gd")

const FIXTURE_DIR := "res://fixtures/handling/"
const FIXTURE_ORDER: Array = ["sweeper", "hairpin", "esses", "gravel"]
const MIXED_ORDER: Array = ["sweeper", "esses", "gravel", "hairpin"]
const MIXED_ID := "mixed_chain"
## DriveLab bay spawn markers exist for these fixtures; their road-plane
## origin is `world_vector_to_road(spawn)`.
const DRIVE_LAB_BAYS := {"sweeper": "sweeper", "hairpin": "hairpin", "gravel": "gravel"}
const DRIVE_LAB_SPAWNS := {
	"sweeper": Vector3(0.0, 0.0, 60.0),
	"hairpin": Vector3(240.0, 0.0, 60.0),
	"gravel": Vector3(700.0, 0.0, 60.0),
}
## Open flat ground far from every HandlingLab bay (bays span about
## x -400..1100 m and z -450..600 m).
const OPEN_GROUND_ORIGINS := {
	"esses": Vector2(3000.0, -3000.0),
	MIXED_ID: Vector2(5000.0, -5000.0),
}


static func load_fixture(fixture_id: String) -> Dictionary:
	var path := FIXTURE_DIR + fixture_id + ".json"
	var text := FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary:
		return {}
	return data


static func entry_speed(fixture: Dictionary) -> float:
	var speeds := {}
	for run in fixture.get("runs", []):
		speeds[float(run["initial_state"]["velocity_m_s"])] = true
	if speeds.size() != 1:
		return NAN
	return float(speeds.keys()[0])


## Returns `{ok, track, error}`.
static func build(track_id: String) -> Dictionary:
	var ids: Array = MIXED_ORDER if track_id == MIXED_ID else [track_id]
	var segments: Array = []
	var paths: Array = []
	var corner_tags: Array = []
	var speed := NAN
	for fixture_id in ids:
		var fixture := load_fixture(fixture_id)
		if fixture.is_empty():
			return {"ok": false, "error": "fixture did not load: " + fixture_id}
		var fixture_speed := entry_speed(fixture)
		if not is_finite(fixture_speed):
			return {"ok": false, "error": "fixture runs disagree on entry speed: " + fixture_id}
		if is_nan(speed):
			speed = fixture_speed
		paths.append(FIXTURE_DIR.trim_prefix("res://") + fixture_id + ".json")
		var previous_arc_sign := 0
		for seg in fixture["geometry"]["segments"]:
			segments.append(seg)
			if String(seg["type"]) == "arc":
				var sign := 1 if String(seg["direction"]) == "right" else -1
				if sign != previous_arc_sign:
					corner_tags.append(fixture_id)
				previous_arc_sign = sign
			else:
				previous_arc_sign = 0
	var track := TrackScript.new()
	var error: String = track.build(track_id, segments, speed, ids, paths, corner_tags)
	if not error.is_empty():
		return {"ok": false, "error": error}
	return {"ok": true, "track": track}


static func drive_lab_origin(track_id: String) -> Vector2:
	if DRIVE_LAB_SPAWNS.has(track_id):
		var spawn: Vector3 = DRIVE_LAB_SPAWNS[track_id]
		return Vector2(spawn.x, -spawn.z)
	return OPEN_GROUND_ORIGINS.get(track_id, Vector2(7000.0, -7000.0))
