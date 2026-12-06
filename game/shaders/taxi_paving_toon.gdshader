// Upgraded seamless Toon shader for Runway, TaxiPaving asphalt, OperationsApron concrete,
// and painted taxiway markings. Keeps the exact uniform interface (albedo_texture,
// albedo_tint, ramp_texture, light_gain) expected by toon shader tests while applying
// smooth world-space multi-octave grain without rectangular grid lines or pour-bay tiles.
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform sampler2D ramp_texture : filter_nearest, repeat_disable;
uniform float light_gain = 1.0;
uniform float weather_wetness : hint_range(0.0, 1.0) = 0.0;
uniform float weather_cloud_shadow : hint_range(0.0, 1.0) = 0.0;
uniform vec2 weather_cloud_offset = vec2(0.0, 0.0);

varying vec3 world_pos;
varying vec3 world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float weather_hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float weather_value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = weather_hash21(i);
	float b = weather_hash21(i + vec2(1.0, 0.0));
	float c = weather_hash21(i + vec2(0.0, 1.0));
	float d = weather_hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float weather_puddle_mask(vec2 xz) {
	float n_main = weather_value_noise(xz * 0.14 + vec2(4.7, 11.3));
	float n_fine = weather_value_noise(xz * 0.31 + vec2(19.1, 2.9));
	return smoothstep(0.56, 0.74, n_main * 0.72 + n_fine * 0.28);
}

float weather_cloud_mask(vec2 xz) {
	float c_main = weather_value_noise(xz * 0.011);
	float c_harm = weather_value_noise(xz * 0.023 + vec2(7.3, 19.1));
	return smoothstep(0.42, 0.72, c_main * 0.72 + c_harm * 0.28);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 tex_col = texture(albedo_texture, UV).rgb * albedo_tint.rgb;
	// Asphalt strips/pads/runway sample column ASPHALT_U (~0.5047); shoulders sample ~0.5147;
	// markings sample MARKING_UV (~0.6083).
	bool is_shoulder = abs(UV.x - 0.5147) < 0.004;
	bool is_asphalt = !is_shoulder && abs(UV.x - 0.5047) < 0.03;
	bool is_concrete = length(UV - vec2(0.078125, 0.95625)) < 0.015;
	vec3 col = tex_col;
	if (is_shoulder) {
		vec3 flat_asphalt = texture(albedo_texture, vec2(0.5047, 0.028)).rgb * albedo_tint.rgb;
		col = flat_asphalt * 0.72;
		float sn_broad = value_noise(world_pos.xz * 0.045 + vec2(5.7, 9.2));
		float sn_fine = value_noise(world_pos.xz * 0.24 + vec2(2.3, 14.1));
		float s_grain = (sn_broad * 0.65 + sn_fine * 0.35 - 0.5) * 0.05;
		col *= (1.0 + s_grain);
	} else if (is_asphalt) {
		// Smooth out the harsh pyramid-like center-to-edge ramp in the vendor swatch
		// while preserving subtle shoulder edge shading.
		vec3 flat_asphalt = texture(albedo_texture, vec2(UV.x, 0.028)).rgb * albedo_tint.rgb;
		col = mix(flat_asphalt, tex_col, 0.22);

		// Smooth low-contrast world-space multi-octave asphalt grain (<= 2.5%, zero grid seams).
		float n_broad = value_noise(world_pos.xz * 0.035 + vec2(3.1, 7.4));
		float n_fine = value_noise(world_pos.xz * 0.19 + vec2(11.7, 2.9));
		float grain = (n_broad * 0.65 + n_fine * 0.35 - 0.5) * 0.05;
		col *= (1.0 + grain);

		// Subtle wheel-track rubber wear centered along each taxiway/runway band.
		float band_t = clamp((UV.y - 0.0010) / (0.0614 - 0.0010), 0.0, 1.0);
		float gear_l = exp(-pow((band_t - 0.42) * 14.0, 2.0));
		float gear_r = exp(-pow((band_t - 0.58) * 14.0, 2.0));
		float wear = clamp(gear_l + gear_r, 0.0, 1.0) * 0.11;
		col *= (1.0 - wear);
	} else if (is_concrete) {
		float cn_broad = value_noise(world_pos.xz * 0.04 + vec2(8.3, 4.1));
		float cn_fine = value_noise(world_pos.xz * 0.22 + vec2(1.9, 13.5));
		float c_grain = (cn_broad * 0.65 + cn_fine * 0.35 - 0.5) * 0.045;
		col *= (1.0 + c_grain);
	}
	if (weather_wetness > 0.001) {
		float cam_dist = length(CAMERA_POSITION_WORLD.xz - world_pos.xz);
		float puddle_fade = 1.0 - smoothstep(220.0, 520.0, cam_dist);
		float up_mask = step(0.5, world_normal.y);
		float puddle = weather_puddle_mask(world_pos.xz) * puddle_fade * up_mask;
		bool is_pavement = is_shoulder || is_asphalt || is_concrete;
		float wet_base = is_pavement ? 0.84 : 0.92;
		float wet_puddle = is_pavement ? 0.75 : 0.85;
		col *= mix(1.0, mix(wet_base, wet_puddle, puddle), weather_wetness);
		col = mix(col, col * vec3(0.95, 0.98, 1.03), puddle * weather_wetness * 0.45);
	}
	if (weather_cloud_shadow > 0.001) {
		float cloud_patch = weather_cloud_mask(world_pos.xz + weather_cloud_offset);
		col *= mix(1.0, 0.84, cloud_patch * weather_cloud_shadow);
	}
	ALBEDO = col;
	METALLIC = 0.0;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	float half_lambert = dot(NORMAL, LIGHT) * 0.495 + 0.5;
	float lit = clamp(half_lambert * ATTENUATION, 0.0, 1.0);
	vec3 band = texture(ramp_texture, vec2(lit, 0.5)).rgb;
	vec3 diffuse_term = LIGHT_COLOR / PI * band * light_gain;
	if (weather_wetness > 0.001) {
		float up_mask = step(0.5, world_normal.y);
		float puddle = weather_puddle_mask(world_pos.xz) * up_mask;
		float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
		float fresnel = pow(1.0 - ndotv, 2.2);
		float ndotl_lit = clamp(dot(normalize(NORMAL), LIGHT), 0.0, 1.0);
		float sheen = mix(0.06, 0.30, puddle) * mix(0.35, 1.0, fresnel) * up_mask;
		vec3 glaze = (LIGHT_COLOR / PI) * vec3(0.86, 0.94, 1.0) * (sheen * ndotl_lit * ATTENUATION * weather_wetness);
		diffuse_term += glaze;
	}
	DIFFUSE_LIGHT += diffuse_term;
}
