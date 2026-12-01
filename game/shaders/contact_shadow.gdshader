// Soft rounded-rectangle / circular floor contact shadow for indoor entities.
// Runs in a single MultiMesh batch per view using INSTANCE_CUSTOM = (w, d, feather, alpha_mul).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded, specular_disabled;

uniform vec3 shadow_color : source_color = vec3(0.10, 0.12, 0.17);
uniform float max_opacity : hint_range(0.0, 1.0) = 0.24;

varying vec4 cs_params;

void vertex() {
	cs_params = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 size = max(cs_params.xy, vec2(0.001));
	float feather = max(cs_params.z, 0.001);
	float alpha_mul = cs_params.w;

	vec2 pos = (UV - vec2(0.5)) * size;
	vec2 half_ext = size * 0.5;
	vec2 inner_half = max(half_ext - vec2(feather), vec2(0.0));
	float dist = length(max(abs(pos) - inner_half, vec2(0.0)));
	float t = clamp(1.0 - dist / feather, 0.0, 1.0);
	float s = t * t * (3.0 - 2.0 * t);
	float falloff = s * (0.65 + 0.35 * s);

	ALBEDO = shadow_color;
	ALPHA = max_opacity * alpha_mul * falloff;
}
