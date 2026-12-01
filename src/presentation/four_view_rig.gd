class_name FourViewRig
extends Node3D
## Shared-world one-to-four-panel presentation rig for the rendering budget lab.
##
## ViewportLayout owns the pixel rectangles. This node owns the corresponding
## SubViewports, panel TextureRects and CameraRigs. All viewports share this
## node's World3D. Three-player mode deliberately leaves slot 3 absent and
## records ViewportLayout's spare quadrant without rendering it.
##
## The rig is presentation-only: it never moves cars or advances simulation.
## Camera poses are supplied explicitly by the laboratory, which uses divergent
## positions on the committed sweeper rather than four copies of one view.

const LayoutScript := preload("res://src/presentation/viewport_layout.gd")
const CameraRigScript := preload("res://src/presentation/camera_rig.gd")
const DEFAULT_WINDOW_SIZE := Vector2(1920, 1080)
const PANEL_BACKGROUND := Color(0.03, 0.04, 0.06)

var plan: ViewportLayout.Plan = null
var viewports: Array[SubViewport] = []
var panels: Array[TextureRect] = []
var camera_rigs: Array[CameraRig] = []
var _overlay: CanvasLayer = null
var _screen: Control = null
var diagnostic := ""


func configure(p_window_size: Vector2, p_player_count: int, p_hud_scale: float = 1.0, p_scale_3d: float = 1.0) -> bool:
	diagnostic = ""
	plan = LayoutScript.new().layout(p_window_size, p_player_count, p_hud_scale)
	if not plan.is_ok():
		diagnostic = LayoutScript.refusal_name(plan.refusal)
		return false
	if not is_finite(p_scale_3d) or p_scale_3d <= 0.0:
		diagnostic = "invalid_3d_scale"
		return false
	_clear_panels()
	_overlay = CanvasLayer.new()
	_overlay.layer = 10
	add_child(_overlay)
	_screen = Control.new()
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_screen)
	for index in plan.viewports.size():
		var rect: Rect2 = plan.viewports[index]
		var viewport := SubViewport.new()
		viewport.name = "Panel%d" % index
		viewport.size = Vector2i(rect.size)
		viewport.disable_3d = false
		viewport.gui_disable_input = true
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		viewport.msaa_3d = Viewport.MSAA_DISABLED
		viewport.scaling_3d_scale = p_scale_3d
		add_child(viewport)
		var shared_world := get_tree().root.world_3d
		if shared_world != null:
			viewport.world_3d = shared_world
		var panel := TextureRect.new()
		panel.name = "PanelTexture%d" % index
		panel.position = rect.position
		panel.size = rect.size
		panel.texture = viewport.get_texture()
		panel.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		panel.stretch_mode = TextureRect.STRETCH_SCALE
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_screen.add_child(panel)
		var rig := CameraRigScript.new() as CameraRig
		rig.name = "Camera%d" % index
		viewport.add_child(rig)
		rig.attach_to_viewport(viewport)
		viewports.append(viewport)
		panels.append(panel)
		camera_rigs.append(rig)
	return true


## A car state heading uses +Z south in the road plane; the camera looks along
## the same route tangent. The pose origin is the camera, not the target.
func set_camera_pose(index: int, camera_position: Vector3, look_target: Vector3, fov_degrees: float = 70.0) -> bool:
	if index < 0 or index >= camera_rigs.size():
		return false
	var direction := look_target - camera_position
	if direction.length_squared() < 1e-8 or not camera_position.is_finite() or not look_target.is_finite():
		return false
	var basis := Basis.looking_at(direction.normalized(), Vector3.UP)
	var rig := camera_rigs[index]
	rig.set_fov_preference(CameraRig.Mode.CHASE, fov_degrees)
	return rig.set_target_pose(Transform3D(basis, camera_position))


## Sums each viewport's own final render statistics. Repeated submissions from
## different views count repeatedly, as required by docs/BENCHMARKS.md.
func render_stats() -> Dictionary:
	var draws := 0
	var triangles := 0
	var objects := 0
	var per_view: Array = []
	for viewport in viewports:
		var info := Viewport.RenderInfoType.RENDER_INFO_TYPE_VISIBLE
		var view_draws := viewport.get_render_info(info, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		var view_triangles := viewport.get_render_info(info, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		var view_objects := viewport.get_render_info(info, Viewport.RENDER_INFO_OBJECTS_IN_FRAME)
		draws += view_draws
		triangles += view_triangles
		objects += view_objects
		per_view.append({"draw_calls": view_draws, "triangles": view_triangles, "objects": view_objects})
	return {"draw_calls": draws, "triangles": triangles, "objects": objects, "per_view": per_view}


func snapshot() -> Dictionary:
	return {
		"refusal": plan.refusal if plan != null else -1,
		"window_size": [plan.window_size.x, plan.window_size.y] if plan != null else [],
		"player_count": plan.player_count if plan != null else 0,
		"viewports": plan.snapshot().get("viewports", []) if plan != null else [],
		"spare": plan.snapshot().get("spare", []) if plan != null else [],
		"has_spare": plan.has_spare if plan != null else false,
		"rendered_views": viewports.size(),
		"spare_rendered": false,
		"camera_positions": _camera_positions(),
	}


func _camera_positions() -> Array:
	var positions: Array = []
	for rig in camera_rigs:
		var camera := rig.get_node_or_null("CameraRig/Camera3D") as Camera3D
		if camera == null:
			for child in rig.get_children():
				if child is Camera3D:
					camera = child
					break
		positions.append([camera.global_position.x, camera.global_position.y, camera.global_position.z] if camera != null else [])
	return positions


func _clear_panels() -> void:
	for viewport in viewports:
		viewport.queue_free()
	viewports.clear()
	panels.clear()
	camera_rigs.clear()
	if _screen != null:
		_screen.queue_free()
	if _overlay != null:
		_overlay.queue_free()
