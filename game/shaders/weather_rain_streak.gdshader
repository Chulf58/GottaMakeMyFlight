// Lightweight translucent rain-streak shader sampling BuildGrid's R8 indoor
// occupancy mask so raindrops inside cutaway player-built terminals discard cleanly.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform sampler2D indoor_mask : filter_nearest, repeat_disable;
uniform vec2 grid_origin = vec2(0.0, 0.0);
uniform vec2 grid_inv_size = vec2(0.0, 0.0);
uniform float mask_enabled = 0.0;
uniform float rain_alpha : hint_range(0.0, 1.0) = 0.45;
uniform vec3 streak_color : source_color = vec3(0.78, 0.86, 0.94);
uniform float indoor_cutoff_y = 6.5;

const float INDOOR_BUFFER_M = 0.3;

varying vec3 world_pos;

bool is_uv_indoor(vec2 uv) {
	if (uv.x < 0.0 || uv.x >= 1.0 || uv.y < 0.0 || uv.y >= 1.0) {
		return false;
	}
	return texture(indoor_mask, uv).r > 0.5;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (
		mask_enabled > 0.5
		&& grid_inv_size.x > 0.0
		&& grid_inv_size.y > 0.0
		&& world_pos.y < indoor_cutoff_y
	) {
		vec2 mask_uv = (world_pos.xz - grid_origin) * grid_inv_size;
		vec2 buf_uv = vec2(INDOOR_BUFFER_M) * grid_inv_size;
		vec2 diag_uv = buf_uv * 0.7071;
		if (
			is_uv_indoor(mask_uv)
			|| is_uv_indoor(mask_uv + vec2(buf_uv.x, 0.0))
			|| is_uv_indoor(mask_uv - vec2(buf_uv.x, 0.0))
			|| is_uv_indoor(mask_uv + vec2(0.0, buf_uv.y))
			|| is_uv_indoor(mask_uv - vec2(0.0, buf_uv.y))
			|| is_uv_indoor(mask_uv + vec2(diag_uv.x, diag_uv.y))
			|| is_uv_indoor(mask_uv + vec2(-diag_uv.x, diag_uv.y))
			|| is_uv_indoor(mask_uv + vec2(diag_uv.x, -diag_uv.y))
			|| is_uv_indoor(mask_uv + vec2(-diag_uv.x, -diag_uv.y))
		) {
			discard;
		}
	}

	float h_fade = 1.0 - smoothstep(0.15, 0.5, abs(UV.x - 0.5));
	float v_fade = smoothstep(0.0, 0.25, UV.y) * (1.0 - smoothstep(0.65, 1.0, UV.y));
	ALBEDO = streak_color * COLOR.rgb;
	ALPHA = clamp(rain_alpha * h_fade * v_fade * COLOR.a, 0.0, 1.0);
}
