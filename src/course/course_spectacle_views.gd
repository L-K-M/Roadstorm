class_name CourseSpectacleViews
extends RefCounted

## Course-agnostic entry point for RaceWorld: builds a course's one
## CourseSpectacleView from its landmark build, and names the roadside tree
## clearings a view needs before the course is baked. Nothing here is per
## camera or per player.

## Builds the view for a course from `CourseLandmarkBuilder.build_for_course`
## output (resolution, frame table, recipe spectacles, landmark root and the
## landmark-built animation owner) and the baked tree positions. Returns
## {ok, root, error}; root is a CourseSpectacleView, not yet bound or in the
## tree. A course without a view is refused, never left silently unanimated.
static func build(p_course_id: String, p_landmarks: Dictionary, p_trees: Array[Vector4]) -> Dictionary:
	var resolution: Variant = p_landmarks.get("resolution")
	var frames: Variant = p_landmarks.get("frame_table")
	var landmark_root: Variant = p_landmarks.get("root")
	var owner: Variant = p_landmarks.get("animation_owner")
	var built: Dictionary
	match p_course_id:
		RivieraSpectacles.COURSE_ID:
			built = RivieraSpectacles.build(resolution, frames, p_landmarks.get("recipe_spectacles", []), p_trees)
		AlpineSpectacles.COURSE_ID:
			built = AlpineSpectacles.build(resolution, frames, landmark_root, owner)
		CanyonSpectacles.COURSE_ID:
			built = CanyonSpectacles.build(resolution, frames, landmark_root, owner)
		EmeraldSpectacles.COURSE_ID:
			built = EmeraldSpectacles.build(resolution, frames, landmark_root)
		MetroSpectacles.COURSE_ID:
			built = MetroSpectacles.build(resolution, frames, landmark_root)
		StormpeakSpectacles.COURSE_ID:
			built = StormpeakSpectacles.build(resolution, frames, landmark_root, owner)
		_:
			return {"ok": false, "root": null, "error": "no spectacle view for " + p_course_id}
	if not bool(built.get("ok", false)):
		return {"ok": false, "root": null, "error": str(built.get("error", "view build failed"))}
	return {"ok": true, "root": built["root"], "error": ""}


## Roadside tree clearings (CourseTreeGenerator option `tree_clearings`) the
## course's view needs, from its scenery resolution. Returns
## {ok, clearings, error}; an empty list means bake the trees unchanged.
static func tree_clearings(p_course_id: String, p_resolution: Variant) -> Dictionary:
	if p_course_id == RivieraSpectacles.COURSE_ID:
		return RivieraSpectacles.tree_clearings(p_resolution)
	return {"ok": true, "clearings": [], "error": ""}
