// Seamless world-space concrete expansion-joint slab shader for OwnedPaving Lot_* plots.
// Uses world_pos.xz exclusively so touching owned plots render with zero seam at plot cuts,
// while vertical outer plot skirts (world_normal.y < 0.5) shade in dark kerb tone.
// Preserves the exact 3-step Toon lighting ramp of toon_common.gdshaderinc.
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform sampler2D ramp_texture : filter_nearest, repeat_disable;
uniform float light_gain = 1.0;

uniform vec3 concrete_base : source_color = vec3(0.63, 0.65, 0.68);
uniform vec3 concrete_alt : source_color = vec3(0.59, 0.61, 0.64);
uniform vec3 joint_color : source_color = vec3(0.43, 0.45, 0.48);
uniform vec3 skirt_color : source_color = vec3(0.24, 0.255, 0.275);
uniform float slab_size_m = 6.0;
uniform float joint_width_m = 0.09;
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
	vec3 col = skirt_color;
	vec2 xz = world_pos.xz;
	float cam_dist = length(CAMERA_POSITION_WORLD.xz - xz);
	if (world_normal.y >= 0.5) {
		float joint_fade = 1.0 - smoothstep(220.0, 520.0, cam_dist);

		vec2 cell = floor(xz / slab_size_m);
		float panel_rand = hash21(cell + vec2(5.7, 11.3));
		col = mix(concrete_alt, concrete_base, smoothstep(0.15, 0.85, panel_rand));

		float n_broad = value_noise(xz * 0.045 + vec2(4.2, 9.8));
		float n_fine = value_noise(xz * 0.26 + vec2(13.1, 2.7));
		float grain = (n_broad * 0.60 + n_fine * 0.40 - 0.5) * 0.045;
		col *= (1.0 + grain);

		vec2 local = fract(xz / slab_size_m) * slab_size_m;
		vec2 edge_dist = min(local, slab_size_m - local);
		vec2 aa = max(fwidth(xz), vec2(0.02));
		float jx = 1.0 - smoothstep(joint_width_m * 0.5, joint_width_m * 0.5 + aa.x * 1.4, edge_dist.x);
		float jz = 1.0 - smoothstep(joint_width_m * 0.5, joint_width_m * 0.5 + aa.y * 1.4, edge_dist.y);
		float joint = max(jx, jz) * joint_fade;
		col = mix(col, joint_color, joint * 0.72);
	}
	if (weather_wetness > 0.001) {
		float up_mask = step(0.5, world_normal.y);
		float puddle_fade = 1.0 - smoothstep(220.0, 520.0, cam_dist);
		float puddle = weather_puddle_mask(xz) * puddle_fade * up_mask;
		float wet_dark = mix(0.85, 0.76, puddle);
		col *= mix(1.0, mix(0.86, wet_dark, up_mask), weather_wetness);
		col = mix(col, col * vec3(0.95, 0.98, 1.03), puddle * weather_wetness * 0.45);
	}
	if (weather_cloud_shadow > 0.001) {
		float cloud_patch = weather_cloud_mask(xz + weather_cloud_offset);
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
