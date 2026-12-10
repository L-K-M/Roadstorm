// Shared material for every world and car mesh.
//
// Lighting is evaluated per vertex. MeshBuilder gives every triangle its own
// vertices and a face normal, so per-vertex lighting is per-face lighting:
// the faceted look of early polygon arcade hardware, at almost no cost.
//
// Faces are drawn two-sided. The face normal points to the side where the
// triangle winds clockwise (Godot's front face), so back faces are lit with
// the flipped normal and every face is lit from its visible side.
//
// Colours stay in sRGB throughout: the Compatibility renderer writes unshaded
// ALBEDO to the screen without a linear-to-sRGB step, so lighting here is
// gamma-space lighting, as on the original hardware. Uniforms therefore carry
// no source_color hint. Vertex alpha is a flag: 1 = lit, 0 = emissive.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, fog_disabled;

uniform vec3 sun_direction = vec3(0.35, 0.82, 0.45);
uniform vec3 sun_color = vec3(1.0, 0.95, 0.86);
uniform float sun_strength = 0.78;
uniform vec3 sky_ambient = vec3(0.62, 0.70, 0.86);
uniform vec3 ground_ambient = vec3(0.40, 0.34, 0.30);
uniform float ambient_strength = 0.52;
uniform vec3 fog_color = vec3(0.76, 0.84, 0.94);
uniform float fog_near = 260.0;
uniform float fog_far = 1500.0;
uniform float emissive_boost = 1.15;
// 0 disables. Quantises lighting into steps, a nod to 15-bit palettes.
uniform float light_steps = 0.0;

varying vec3 v_light_front;
varying vec3 v_light_back;
varying float v_emissive;

vec3 light_for(vec3 n) {
	float ndl = max(dot(n, normalize(sun_direction)), 0.0);
	if (light_steps > 0.0) {
		ndl = floor(ndl * light_steps + 0.5) / light_steps;
	}
	float hemi = 0.5 + 0.5 * n.y;
	vec3 ambient = mix(ground_ambient, sky_ambient, hemi) * ambient_strength;
	return ambient + sun_color * (sun_strength * ndl);
}

void vertex() {
	vec3 n = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_light_front = light_for(n);
	v_light_back = light_for(-n);
	v_emissive = 1.0 - COLOR.a;
}

void fragment() {
	vec3 base = COLOR.rgb;
	vec3 light = FRONT_FACING ? v_light_front : v_light_back;
	vec3 lit = mix(base * light, base * emissive_boost, v_emissive);
	float dist = length(VERTEX);
	float f = clamp((dist - fog_near) / max(fog_far - fog_near, 1.0), 0.0, 1.0);
	f = f * (2.0 - f);
	f *= mix(1.0, 0.55, v_emissive);
	ALBEDO = mix(lit, fog_color, f);
}
