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

uniform vec3 deposit = vec3(0.94, 0.62, 0.30);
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

uniform vec3 weather_air;
uniform vec3 cover;
uniform vec3 mist;
uniform float seconds;
uniform sampler2D tracks : filter_nearest, repeat_enable;
// Rear axle position in xz, then a backwards vector scaled by lamp strength.
uniform vec4 tail_lamps[8];
uniform int lamp_count;
uniform int rain_count;
uniform float circuit_length;
uniform vec2 rain_zones[8];
uniform int power_count;
uniform vec3 power_pos[8];
uniform vec3 power_light[8];
varying vec3 world_pos;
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
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_light_front = light_for(n);
	v_light_back = light_for(-n);
	v_emissive = 1.0 - COLOR.a;
}

// Filter the freshness of adjacent stamps, never their timestamps.
// A new tyre mark can be immediately adjacent to untouched snow.
float freshness(vec2 uv) {
	return 1.0 - smoothstep(0.4, 1.5, seconds - texture(tracks, uv).r);
}

float wheel_tracks(vec2 uv) {
	vec2 texel = 1.0 / vec2(textureSize(tracks, 0));
	vec2 blend = fract(uv / texel - 0.5);
	vec2 a = uv - blend * texel;
	vec2 b = a + texel;
	return mix(mix(freshness(a), freshness(vec2(b.x, a.y)), blend.x),
			mix(freshness(vec2(a.x, b.y)), freshness(b), blend.x), blend.y);
}

// Uneven sheets follow bends, with heavier banks outside the edge lines.
vec3 pavement(vec3 lit, vec2 road, float dist, float paint) {
	float lateral = abs(road.x);
	float wave = sin(road.y * 0.31 + road.x * 8.0) + sin(road.y * 0.83 - road.x * 4.0);
	float drift = sin(road.y * 0.12 - road.x * 17.0 + wave) + sin(road.y * 0.37 + road.x * 23.0);
	float edge = smoothstep(0.53, 1.05, lateral + wave * 0.07);
	float bank = clamp(0.42 + edge * 0.56 + floor(drift * 1.5) * 0.051 + wave * 0.035, 0.0, 1.0);
	if (dist < 56.0 && cover.y + cover.z > 0.001) {
		vec2 uv = vec2(0.5 + road.x * 0.25, (road.y - 1.0) / 256.0);
		float rut = wheel_tracks(uv) * (1.0 - smoothstep(32.0, 56.0, dist));
		bank *= 1.0 - 0.85 * rut;
	}
	// Thin tongues of sand race across the surface under a gust.
	if (weather_air.z > 0.0) {
		vec2 wind = world_pos.xz + vec2(19.0, -5.0) * seconds;
		float sheet = sin(wind.x * 0.3 + wind.y + drift * 0.5) + sin(wind.x * 0.56);
		bank += 0.22 * weather_air.z * smoothstep(1.12, 1.6, sheet);
	}
	float marking = smoothstep(0.56, 0.81, paint);
	lit = mix(lit, vec3(0.81, 0.89, 0.97), cover.y * bank * (1.0 - 0.65 * marking));
	lit = mix(lit, deposit, cover.z * bank * (0.43 + 0.43 * edge) * (1.0 - marking));
	if (cover.x > 0.001) {
		float puddle = smoothstep(0.38, 0.51, bank);
		float grazing = smoothstep(4.0, 32.0, dist);
		vec3 wet = lit * 0.63 + mist * (0.08 + 0.19 * puddle + 0.20 * grazing);
		if (dist < 76.0) {
			float ripple = sin(floor(road.y * 12.0) * 9.7 + road.x * 13.0);
			for (int i = 0; i < lamp_count; i++) {
				vec4 lamp = tail_lamps[i];
				vec2 offset = world_pos.xz - lamp.xy;
				vec2 dir = normalize(lamp.zw);
				float along = dot(offset, dir);
				float crosswise = abs(dot(offset, vec2(-dir.y, dir.x)));
				float strip = 1.0 - smoothstep(0.07, 0.37, abs(crosswise - 0.64 + ripple * 0.08));
				float falloff = smoothstep(-0.6, 0.35, along) * (1.0 - smoothstep(0.4, 4.8, along));
				wet += vec3(1.0, 0.085, 0.07) * strip * falloff * length(lamp.zw) * (0.74 + 0.26 * ripple);
			}
			// Short-lived glints from impacts on standing water.
			vec2 cell = world_pos.xz * 1.62;
			float hash = fract(sin(dot(floor(cell), vec2(1.736, 2.377))) * 137.73);
			float phase = fract(hash + seconds * 2.6);
			float ring = abs(length(fract(cell) - 0.5 + (hash - 0.5) * 0.35) - phase * 0.28);
			wet += vec3(0.19, 0.24, 0.31) * (1.0 - smoothstep(0.01, 0.046, ring))
					* (1.0 - phase) * puddle * weather_air.x * (1.0 - smoothstep(5.0, 18.0, dist));
		}
		lit = mix(lit, wet, cover.x * (1.0 - marking * 0.76));
	}
	return lit;
}

void fragment() {
	vec3 base = COLOR.rgb;
	vec3 light = FRONT_FACING ? v_light_front : v_light_back;
	vec3 lit = mix(base * light, base * emissive_boost, v_emissive);
	float dist = length(VERTEX);
	float storm = dot(weather_air, vec3(1.0));
	lit *= 1.0 - storm * (1.0 - v_emissive) * 0.19;
	if (dot(cover, vec3(1.0)) > 0.001) {
		if (UV.y > 0.5) {
			lit = pavement(lit, UV, dist, base.r);
		} else if (UV.y < -0.5) {
			float slope = abs((mat3(INV_VIEW_MATRIX) * NORMAL).y);
			lit = mix(lit, vec3(0.75, 0.84, 0.95), smoothstep(0.45, 0.96, slope) * cover.y * 0.90);
			lit *= 1.0 - cover.x * 0.22;
		}
	}
	// The same road coordinate as tyre tracks. Sheltered faces have no
	// road UVs, and the two ends of the start straight share a shower.
	if (rain_count > 0 && UV.y > 0.5) {
		float wet = 0.0;
		for (int i = 0; i < rain_count; i++) {
			float gap = abs(UV.y - 1.0 - rain_zones[i].x);
			gap = min(gap, circuit_length - gap);
			wet = max(wet, (1.0 - smoothstep(32.0, 40.0, gap)) * rain_zones[i].y);
		}
		float ripple = sin(floor(UV.y * 6.0) * 7.2 + UV.x * 8.0 + seconds * 6.0);
		lit = mix(lit, lit * 0.54 + vec3(0.06, 0.12, 0.23) * (0.7 + ripple * 0.3), wet);
	}
	// Local pool of light on the road with a longer reflection on wet tarmac.
	if (power_count > 0 && UV.y > 0.5 && dist < 76.0) {
		for (int i = 0; i < power_count; i++) {
			vec3 p = world_pos - power_pos[i];
			float d = dot(p, p);
			float pool = 1.0 - smoothstep(1.5, 14.0, d);
			vec2 eye = CAMERA_POSITION_WORLD.xz - power_pos[i].xz;
			eye /= max(length(eye), 0.01);
			float along = clamp(dot(eye, p.xz), 0.0, 5.5);
			float strip = length(p.xz - eye * along);
			float reflection = (1.0 - smoothstep(0.25, 1.4, strip)) * cover.x;
			lit += power_light[i] * (pool * 0.35 + reflection * 0.3);
		}
	}
	float near_m = mix(fog_near, 18.0, storm);
	float far_m = mix(fog_far, 240.0, storm);
	float f = clamp((dist - near_m) / max(far_m - near_m, 1.0), 0.0, 1.0);
	f = f * (2.0 - f);
	f *= mix(1.0, 0.55, v_emissive);
	ALBEDO = mix(lit, mix(fog_color, mist, storm), f);
}
