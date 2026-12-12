// Analytic trajectories in world metres. Moving the eye only selects a
// different copy beyond the fade radius. Depth testing hides sheltered flakes.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, depth_draw_never, skip_vertex_transform;

uniform float seconds;
uniform float radius;
uniform vec3 mix_air;
uniform vec4 portal;
uniform vec4 road_plane;
varying vec4 tint;
varying vec2 corner;
varying float flake;

void vertex() {
	vec4 seed = INSTANCE_CUSTOM;
	float size = 0.55 + seed.w * 0.8;
	float phase = seed.x * TAU;
	float gust = seconds * 1.45 + phase;
	// Switch individual seeds as climates crossfade. Blending velocities
	// here would multiply the change by the entire elapsed race time.
	float choice = fract(seed.w * 113.0);
	float rain = 1.0 - step(mix_air.x, choice);
	float sand = step(1.0 - mix_air.z, choice);
	float snow = 1.0 - rain - sand;
	vec3 kind = vec3(rain, snow, sand);
	vec3 velocity = vec3(-5.0, -23.0, 1.6) * rain
		+ vec3(-3.2, -2.8, 1.3) * snow + vec3(-19.0, -0.65, 5.0) * sand;
	velocity *= 0.78 + seed.w * 0.45;
	vec3 p = (seed.xyz - 0.5) * (2.0 * radius) + velocity * seconds;
	p.x += 2.5 * sin(seconds * 0.94) + snow * sin(gust);
	p.yz += vec2(sin(gust), cos(gust * 0.72)) * (snow * 0.58 + sand * 1.65);
	vec3 offset = mod(p - CAMERA_POSITION_WORLD + radius, 2.0 * radius) - radius;
	vec3 center = CAMERA_POSITION_WORLD + offset;
	vec4 view = VIEW_MATRIX * vec4(center, 1.0);
	float height = dot(road_plane, vec4(center, 1.0));
	float distance_m = length(offset);
	float fade = smoothstep(0.85, 3.0, distance_m) * (1.0 - smoothstep(radius * 0.7, radius, distance_m));
	fade *= step(0.0, dot(portal, vec4(center, 1.0)));
	fade *= 1.0 - sand * smoothstep(1.2, 9.0, height) * 0.88;

	// The long axis is the projected direction of travel. Snow tumbles
	// slowly while the longer rain and sand streaks follow the crosswind.
	vec3 v = mat3(VIEW_MATRIX) * velocity;
	vec2 projected = v.xy + view.xy * v.z / max(-view.z, 0.2);
	vec2 axis = normalize(mix(projected, vec2(cos(gust), sin(gust)), snow) + vec2(0.0001));
	float width = dot(kind, vec3(0.016, 0.057, 0.036));
	float extent = dot(kind, vec3(0.31, 0.067, 0.26));
	corner = VERTEX.xy;
	view.xy += (axis * extent * corner.y + vec2(-axis.y, axis.x) * width * corner.x) * size;
	VERTEX = view.xyz;
	flake = snow;
	tint.rgb = vec3(0.70, 0.88, 1.0) * rain + vec3(0.98, 1.0, 1.0) * snow
		+ mix(vec3(0.91, 0.51, 0.21), vec3(1.0, 0.88, 0.54), seed.w) * sand;
	tint.a = fade * dot(kind, vec3(0.52, 0.96, 0.62));
}

void fragment() {
	ALBEDO = tint.rgb;
	ALPHA = tint.a * step(abs(corner.x) + abs(corner.y), 2.0 - flake * 0.62);
}
