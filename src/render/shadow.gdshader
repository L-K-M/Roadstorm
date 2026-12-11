// Ground shadows and the helicopter searchlight. Vertex colour alpha carries the falloff.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform vec3 tint = vec3(0.0);
uniform float strength = 0.42;

void fragment() {
	ALBEDO = tint;
	ALPHA = COLOR.a * strength;
}
