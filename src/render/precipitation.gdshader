// Analytic trajectories in world metres. Moving the eye only selects a
// different copy beyond the fade radius. Depth testing hides sheltered flakes.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, depth_draw_never, skip_vertex_transform;

#include "res://src/render/circuit_weather.gdshaderinc"
uniform int effect;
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
	if (effect == PETALS) velocity = vec3(-8.4, -1.8, 4.5);
	if (effect == LEAVES) velocity = vec3(6.1, -2.3, -1.7);
	if (effect == SPINDRIFT) velocity = vec3(15.0, 2.2, -5.0);
	if (effect == GOLD) velocity = vec3(2.5, 4.1, -3.1);
	if (effect == SALT) velocity = vec3(-12.0, -0.4, 0.0);
	if (effect == BUBBLES) velocity = vec3(0.3, 3.6, -0.4);
	if (effect == EMBERS) velocity = vec3(-2.0, 7.4, 1.0);
	if (effect == CLOUD) velocity = vec3(-31.0, -0.5, 5.0);
	if (effect == SPORES) velocity = vec3(1.2, 0.85, 0.1);
	if (effect == METEORS) velocity = vec3(-26.0, -15.0, 8.0);
	velocity *= 0.78 + seed.w * 0.45;
	vec3 p = (seed.xyz - 0.5) * (2.0 * radius) + velocity * seconds;
	p.x += 2.5 * sin(seconds * 0.94) + snow * sin(gust);
	p.yz += vec2(sin(gust), cos(gust * 0.72)) * (snow * 0.58 + sand * 1.65);
	if (effect == PETALS || effect == LEAVES || effect == GOLD) {
		p.xz += vec2(cos(gust), sin(gust)) * (1.7 + seed.z * 2.8);
		p.y += sin(2.0 * gust) * 1.4;
	}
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
	vec4 pigment;
	pigment.rgb = vec3(0.70, 0.88, 1.0) * rain + vec3(0.98, 1.0, 1.0) * snow
		+ mix(vec3(0.91, 0.51, 0.21), vec3(1.0, 0.88, 0.54), seed.w) * sand;
	pigment.a = fade * dot(kind, vec3(0.52, 0.96, 0.62));
	// The gust field shares the portal and wrapping calculations above.
	// Individual flakes roll edge-on while rising bubbles keep a circular rim.
	if (effect != NONE) {
		float spin = phase + seconds * (1.7 + seed.z * 3.5);
		float tumble = abs(cos(spin));
		vec3 hue = vec3(1.0);
		float opacity = 0.93;
		width = 0.063;
		extent = 0.105;
		if (effect == PETALS || effect == LEAVES) {
			width = (0.021 + 0.055 * tumble);
			hue = mix(vec3(1.0, 0.29, 0.49), vec3(1.0, 0.91, 0.96), seed.z);
			if (effect == LEAVES) {
				width *= 1.35;
				extent *= 1.55;
				hue = mix(vec3(0.94, 0.26, 0.035), vec3(1.0, 0.87, 0.12), seed.w);
			}
		} else if (effect == SPINDRIFT || effect == CLOUD) {
			width = 0.025;
			extent = 0.22;
			axis = normalize(projected + vec2(0.0001));
			opacity = 0.56;
			if (effect == SPINDRIFT) {
				opacity *= 1.0 - smoothstep(0.7, 6.0, height);
			} else {
				width = 0.074;
				extent = 0.72;
				opacity = 0.19;
			}
		} else if (effect == SALT || effect == GOLD) {
			opacity = 0.28 + 0.72 * pow(tumble, 9.0);
			hue = effect == SALT ? vec3(0.81, 1.0, 1.0) : vec3(1.0, 0.85, 0.27);
		} else if (effect == BUBBLES) {
			hue = mix(vec3(0.16, 0.88, 1.0), vec3(1.0), seed.x);
			width = 0.055 + seed.z * 0.10;
			extent = width;
			axis = vec2(0.0, 1.0);
		} else if (effect == METEORS) {
			axis = normalize(projected + vec2(0.0001));
			hue = mix(vec3(0.47, 0.65, 1.0), vec3(1.0, 0.64, 0.3), seed.w);
			width = 0.021;
			extent = 0.38;
			opacity *= smoothstep(1.0, 7.0, height);
		} else {
			width = 0.039 + 0.046 * tumble;
			hue = effect == EMBERS ? mix(vec3(1.0, 0.2, 0.02), vec3(1.0, 0.93, 0.27), seed.z)
				: mix(vec3(0.1, 1.0, 0.82), vec3(1.0, 0.38, 0.93), seed.x);
			opacity = 0.55 + 0.45 * tumble;
		}
		pigment = vec4(hue, opacity * fade);
	}
	corner = VERTEX.xy;
	view.xy += (axis * extent * corner.y + vec2(-axis.y, axis.x) * width * corner.x) * size;
	VERTEX = view.xyz;
	flake = snow;
	tint = pigment;

}

void fragment() {
	ALBEDO = tint.rgb;
	float mask = step(abs(corner.x) + abs(corner.y), 2.0 - flake * 0.62);
	if (effect == BUBBLES) {
		float r = dot(corner, corner);
		mask = step(r, 1.0) * mix(0.12, 0.84, step(0.64, r));
		mask = max(mask, step(length(corner - vec2(-0.39, 0.46)), 0.21));
	} else if (effect == PETALS) {
		mask *= step(dot(corner, corner), 1.0) * step(corner.y, 0.65 + abs(corner.x));
	} else if (effect == SALT || effect == GOLD) {
		mask = step(abs(corner.x * corner.y), 0.13);
	}
	ALPHA = tint.a * mask;
}
