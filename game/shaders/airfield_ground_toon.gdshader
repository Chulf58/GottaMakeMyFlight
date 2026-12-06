// Stylized Toon airfield ground shader for the 2400x2400 m ground plane.
// Keeps the exact 3-step Toon lighting ramp of toon_common.gdshaderinc so
// cast shadows from planes, terminal, hangars and tower match the Toon Series
// look, while breaking up the flat green plane with mowed-grass airfield bands,
// graded turf shoulders around the runway/operations apron, and soft meadow
// tonal patches at medium/far distance.
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform sampler2D ramp_texture : filter_nearest, repeat_disable;
uniform float light_gain = 1.0;
uniform float runway_half_length = 192.0;
uniform float show_landside_surround : hint_range(0.0, 1.0) = 1.0;
uniform float weather_wetness : hint_range(0.0, 1.0) = 0.0;
uniform float weather_cloud_shadow : hint_range(0.0, 1.0) = 0.0;
uniform vec2 weather_cloud_offset = vec2(0.0, 0.0);

uniform vec3 grass_light : source_color = vec3(0.38, 0.56, 0.30);
uniform vec3 grass_dark : source_color = vec3(0.33, 0.50, 0.26);
uniform vec3 meadow_olive : source_color = vec3(0.36, 0.49, 0.25);
uniform vec3 meadow_deep : source_color = vec3(0.28, 0.44, 0.23);
uniform vec3 shoulder_turf : source_color = vec3(0.41, 0.48, 0.27);
uniform vec3 border_earth : source_color = vec3(0.36, 0.37, 0.24);
uniform vec3 verge_gravel : source_color = vec3(0.45, 0.42, 0.31);
uniform vec3 urban_paving : source_color = vec3(0.55, 0.53, 0.49);
uniform vec3 urban_plaza : source_color = vec3(0.61, 0.59, 0.54);
uniform vec3 urban_lawn : source_color = vec3(0.37, 0.51, 0.28);
uniform vec3 urban_grid_line : source_color = vec3(0.45, 0.44, 0.40);
uniform vec3 urban_road_asphalt : source_color = vec3(0.26, 0.27, 0.28);
uniform vec3 urban_road_edge : source_color = vec3(0.58, 0.56, 0.51);
uniform vec3 urban_road_dash : source_color = vec3(0.84, 0.80, 0.44);

const float SOUTH_VERGE_Z_MIN = -40.5;
const float SOUTH_VERGE_Z_MAX = -35.5;
const float SOUTH_VERGE_HALF_X = 610.0;
const float PAD_HALF_WIDTH = 12.0;
const float PAD_CLEAR_MARGIN = 0.6;

const vec2 SE_URBAN_MIN = vec2(147.0, -2.0);
const vec2 SE_URBAN_MAX = vec2(455.0, 206.0);
const float SE_URBAN_FEATHER = 6.0;

const float SPUR_CENTER_X = 172.0;
const float SPUR_HALF_WIDTH = 4.5;
const float SPUR_Z_MIN = -40.5;
const float SPUR_Z_MAX = 168.0;
const float AVE_X_2 = 246.0;
const float AVE_X_3 = 320.0;
const float AVE_X_4 = 394.0;
const float AVE_HALF_WIDTH = 3.75;
const float AVE_Z_MIN = 12.0;
const float AVE_Z_MAX = 164.0;
const float CROSS_X_MIN = 152.0;
const float CROSS_X_MAX = 436.0;
const float CROSS_Z_1 = 12.0;
const float CROSS_Z_2 = 50.0;
const float CROSS_Z_3 = 88.0;
const float CROSS_Z_4 = 126.0;
const float CROSS_Z_5 = 164.0;
const float CROSS_HALF_WIDTH = 4.0;
const float ROAD_CURB_WIDTH = 1.4;

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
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

float rect_sdf(vec2 p, vec2 bmin, vec2 bmax) {
	vec2 center = 0.5 * (bmin + bmax);
	vec2 half_ext = 0.5 * (bmax - bmin);
	vec2 d = abs(p - center) - half_ext;
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);
}

// Signed distance to the 9 starter south-street parking pad footprints + aprons
// (Lot 9..6 west, Lot 2 center multi-storey, Lot 1, 3..5 east).
float south_pads_sdf(vec2 xz) {
	float d = rect_sdf(xz, vec2(-112.0 - PAD_HALF_WIDTH, SOUTH_VERGE_Z_MIN), vec2(-112.0 + PAD_HALF_WIDTH, -5.5));
	d = min(d, rect_sdf(xz, vec2(-84.0 - PAD_HALF_WIDTH, SOUTH_VERGE_Z_MIN), vec2(-84.0 + PAD_HALF_WIDTH, -5.5)));
	d = min(d, rect_sdf(xz, vec2(-56.0 - PAD_HALF_WIDTH, SOUTH_VERGE_Z_MIN), vec2(-56.0 + PAD_HALF_WIDTH, -5.5)));
	d = min(d, rect_sdf(xz, vec2(-28.0 - PAD_HALF_WIDTH, SOUTH_VERGE_Z_MIN), vec2(-28.0 + PAD_HALF_WIDTH, -5.5)));
	d = min(d, rect_sdf(xz, vec2(0.0 - PAD_HALF_WIDTH, SOUTH_VERGE_Z_MIN), vec2(0.0 + PAD_HALF_WIDTH, 18.0)));
	d = min(d, rect_sdf(xz, vec2(31.7 - PAD_HALF_WIDTH, SOUTH_VERGE_Z_MIN), vec2(31.7 + PAD_HALF_WIDTH, -5.5)));
	d = min(d, rect_sdf(xz, vec2(60.0 - PAD_HALF_WIDTH, SOUTH_VERGE_Z_MIN), vec2(60.0 + PAD_HALF_WIDTH, -5.5)));
	d = min(d, rect_sdf(xz, vec2(88.0 - PAD_HALF_WIDTH, SOUTH_VERGE_Z_MIN), vec2(88.0 + PAD_HALF_WIDTH, -5.5)));
	d = min(d, rect_sdf(xz, vec2(116.0 - PAD_HALF_WIDTH, SOUTH_VERGE_Z_MIN), vec2(116.0 + PAD_HALF_WIDTH, -5.5)));
	return d;
}

float crosswalk_bars(vec2 xz, vec2 center, float ave_hw) {
	float dx = abs(xz.x - center.x);
	float dz = abs(xz.y - center.y);
	float ns_band = step(4.3, dz) * step(dz, 6.9) * step(dx, ave_hw - 0.55);
	float ns_stripes = step(0.46, fract((xz.x - center.x) / 1.1));
	float ew_band = step(ave_hw + 0.55, dx) * step(dx, ave_hw + 3.15) * step(dz, CROSS_HALF_WIDTH - 0.55);
	float ew_stripes = step(0.46, fract((xz.y - center.y) / 1.1));
	return max(ns_band * ns_stripes, ew_band * ew_stripes);
}

float main_intersection_crosswalks(vec2 xz) {
	float ix = SPUR_CENTER_X;
	float ihw = SPUR_HALF_WIDTH;
	if (abs(xz.x - AVE_X_2) < abs(xz.x - ix)) {
		ix = AVE_X_2;
		ihw = AVE_HALF_WIDTH;
	}
	if (abs(xz.x - AVE_X_3) < abs(xz.x - ix)) {
		ix = AVE_X_3;
		ihw = AVE_HALF_WIDTH;
	}
	float iz = CROSS_Z_1;
	if (abs(xz.y - CROSS_Z_2) < abs(xz.y - iz)) {
		iz = CROSS_Z_2;
	}
	if (abs(xz.y - CROSS_Z_3) < abs(xz.y - iz)) {
		iz = CROSS_Z_3;
	}
	if (abs(xz.y - CROSS_Z_4) < abs(xz.y - iz)) {
		iz = CROSS_Z_4;
	}
	return crosswalk_bars(xz, vec2(ix, iz), ihw);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 xz = world_pos.xz;
	float cam_dist = length(CAMERA_POSITION_WORLD.xz - xz);
	float detail_fade = 1.0 - smoothstep(260.0, 620.0, cam_dist);

	// Broad rolling meadow patches across the whole 2400 m ground.
	float n_broad = value_noise(xz * 0.0085 + vec2(3.7, 9.1));
	float n_mid = value_noise(xz * 0.028 + vec2(17.2, 4.3));
	float patch_val = n_broad * 0.68 + n_mid * 0.32;
	float patch_band = smoothstep(0.40, 0.48, patch_val) * 0.55 + smoothstep(0.62, 0.70, patch_val) * 0.45;
	vec3 col = mix(meadow_deep, grass_dark, patch_band);
	col = mix(col, meadow_olive, smoothstep(0.64, 0.76, n_broad) * 0.45);

	// Crisp mowed-grass airfield bands across the active airfield & terminal grounds.
	float fence_x = max(240.0, runway_half_length + 46.0);
	float airfield_mask = 1.0 - smoothstep(0.0, 22.0, rect_sdf(xz, vec2(-fence_x, -468.0), vec2(fence_x, -30.0)));
	float stripe_wave = abs(fract(xz.y / 24.0) * 2.0 - 1.0);
	float mow_step = smoothstep(0.45, 0.55, stripe_wave);
	vec3 mowed = mix(grass_dark, grass_light, mow_step);
	col = mix(col, mowed, airfield_mask * (0.65 + 0.35 * detail_fade));

	// Subtle north-south mowing cross-cut in the terminal & apron infield.
	float infield_mask = 1.0 - smoothstep(0.0, 14.0, rect_sdf(xz, vec2(-225.0, -300.0), vec2(225.0, -60.0)));
	float cross_wave = abs(fract(xz.x / 20.0) * 2.0 - 1.0);
	float cross_step = smoothstep(0.45, 0.55, cross_wave);
	col = mix(col, mix(col, grass_light, 0.30), infield_mask * cross_step * 0.45 * detail_fade);

	// Graded turf shoulder hugging the active runway length and north operations apron,
	// keeping the narrow grass infield strip (z -306..-299) crisp mowed green.
	float rwy_d = rect_sdf(xz, vec2(-runway_half_length - 10.0, -371.5), vec2(runway_half_length + 10.0, -305.5));
	float infield_band = (
		smoothstep(-306.0, -304.2, xz.y)
		* (1.0 - smoothstep(-300.8, -299.0, xz.y))
		* (1.0 - smoothstep(138.0, 145.0, abs(xz.x)))
	);
	float rwy_shoulder = (1.0 - smoothstep(2.5, 11.0, rwy_d)) * airfield_mask * mix(1.0, 0.25, infield_band);
	float rwy_trim = (1.0 - smoothstep(0.4, 2.2, rwy_d)) * mix(1.0, 0.45, infield_band);
	col = mix(col, shoulder_turf, rwy_shoulder * 0.72);
	col = mix(col, border_earth, rwy_trim * 0.48);

	float ops_d = rect_sdf(xz, vec2(-148.0, -460.0), vec2(148.0, -382.0));
	float ops_shoulder = 1.0 - smoothstep(2.0, 10.0, ops_d);
	col = mix(col, shoulder_turf, ops_shoulder * 0.65);

	// Graded turf/earth shoulder hugging the parallel taxiway lane & side stub corridors
	// without dulling the green grass infield or outlining unbought grass plots.
	float lane_d = rect_sdf(xz, vec2(-141.5, -301.0), vec2(141.5, -267.0));
	float lane_shoulder = (1.0 - smoothstep(1.2, 6.5, lane_d)) * step(0.0, lane_d);
	float lane_trim = (1.0 - smoothstep(0.2, 2.0, lane_d)) * step(0.0, lane_d);
	col = mix(col, shoulder_turf, lane_shoulder * 0.50 * mix(1.0, 0.25, infield_band));
	col = mix(col, border_earth, lane_trim * 0.38 * mix(1.0, 0.45, infield_band));

	// Compacted earth/gravel patrol trim grounding the perimeter fences.
	float fl_w = rect_sdf(xz, vec2(-236.2, -296.0), vec2(-233.8, -61.0));
	float fl_e = rect_sdf(xz, vec2(233.8, -296.0), vec2(236.2, -61.0));
	float fn_w = rect_sdf(xz, vec2(-236.0, -381.2), vec2(-144.0, -378.8));
	float fn_e = rect_sdf(xz, vec2(144.0, -381.2), vec2(236.0, -378.8));
	float fence_d = min(min(fl_w, fl_e), min(fn_w, fn_e));
	float fence_trim = 1.0 - smoothstep(0.4, 1.8, fence_d);
	col = mix(col, border_earth, fence_trim * 0.60);

	// South highway verge shoulder trim (z = -40.5..-35.5, |x| <= 610.0),
	// masked clear of all 9 south-street parking pad footprints/aprons.
	float pad_clear = smoothstep(PAD_CLEAR_MARGIN, PAD_CLEAR_MARGIN + 1.2, south_pads_sdf(xz));
	float verge_x = 1.0 - smoothstep(SOUTH_VERGE_HALF_X - 8.0, SOUTH_VERGE_HALF_X, abs(xz.x));
	float verge_north = smoothstep(SOUTH_VERGE_Z_MIN, -40.1, xz.y);
	float verge_turf_z = 1.0 - smoothstep(-38.0, SOUTH_VERGE_Z_MAX, xz.y);
	float verge_gravel_z = 1.0 - smoothstep(-39.6, -37.8, xz.y);
	float verge_mask = verge_north * verge_x * pad_clear * detail_fade * show_landside_surround;
	float n_verge = value_noise(xz * 0.42 + vec2(6.1, 13.4));
	vec3 gravel_col = mix(border_earth, verge_gravel, 0.55 + 0.35 * n_verge);
	col = mix(col, shoulder_turf, verge_mask * verge_turf_z * 0.68);
	col = mix(col, gravel_col, verge_mask * verge_gravel_z * 0.52);

	// Distant SE Toon City urban parcel blocks strictly in x in (140, 462), z in (-15, 213),
	// completely clear of airfield_mask's z = -30..-8 feathering.
	float se_urban_d = rect_sdf(xz, SE_URBAN_MIN, SE_URBAN_MAX);
	float se_urban_mask = (1.0 - smoothstep(0.0, SE_URBAN_FEATHER, se_urban_d)) * show_landside_surround;
	vec2 parcel_size = vec2(18.5, 19.0);
	vec2 parcel_rel = xz - vec2(SPUR_CENTER_X, CROSS_Z_1);
	vec2 parcel_id = floor(parcel_rel / parcel_size);
	vec2 parcel_local = fract(parcel_rel / parcel_size) * parcel_size;
	vec2 parcel_edge = min(parcel_local, parcel_size - parcel_local);
	float lot_pick = hash21(parcel_id + vec2(11.3, 7.9));
	float lot_tone = hash21(parcel_id + vec2(3.1, 19.7));
	vec3 pad_col = mix(urban_paving, urban_plaza, smoothstep(0.15, 0.85, lot_tone));
	float urban_grain = (value_noise(xz * 0.045 + vec2(5.2, 8.7)) - 0.5) * 0.045;
	pad_col *= (1.0 + urban_grain);
	float is_paved_lot = step(0.24, lot_pick);
	float inner_lawn = 1.0 - smoothstep(1.0, 2.4, min(parcel_edge.x, parcel_edge.y));
	vec3 parcel_col = mix(urban_lawn, pad_col, is_paved_lot * (1.0 - inner_lawn * 0.85));
	vec2 urban_aa = max(fwidth(xz), vec2(0.02));
	float grid_aa = max(urban_aa.x, urban_aa.y) * 1.4;
	float parcel_grid = 1.0 - smoothstep(0.14, 0.14 + grid_aa, min(parcel_edge.x, parcel_edge.y));
	parcel_col = mix(parcel_col, urban_grid_line, parcel_grid * 0.45 * detail_fade);
	float outer_lawn_fade = smoothstep(-2.5, 2.0, se_urban_d);
	parcel_col = mix(parcel_col, urban_lawn, outer_lawn_fade * 0.85);
	col = mix(col, parcel_col, se_urban_mask);

	// SE connecting road-spur (x = 172.0, ~9 m wide, z = -40.5..168.0), 3 avenues (x = 246/320/394),
	// and 5 cross-streets inside x in [152.0, 436.0], leaving z < -40.5 untouched.
	float spur_north_gate = smoothstep(SPUR_Z_MIN, -40.15, xz.y);
	float spur_flare = (1.0 - smoothstep(SPUR_Z_MIN, -36.5, xz.y)) * 1.8;
	float spur_hw = SPUR_HALF_WIDTH + spur_flare;
	float d_spur = rect_sdf(xz, vec2(SPUR_CENTER_X - spur_hw, SPUR_Z_MIN), vec2(SPUR_CENTER_X + spur_hw, SPUR_Z_MAX));
	float d_cross1 = rect_sdf(xz, vec2(CROSS_X_MIN, CROSS_Z_1 - CROSS_HALF_WIDTH), vec2(CROSS_X_MAX, CROSS_Z_1 + CROSS_HALF_WIDTH));
	float d_cross2 = rect_sdf(xz, vec2(CROSS_X_MIN, CROSS_Z_2 - CROSS_HALF_WIDTH), vec2(CROSS_X_MAX, CROSS_Z_2 + CROSS_HALF_WIDTH));
	float d_cross3 = rect_sdf(xz, vec2(CROSS_X_MIN, CROSS_Z_3 - CROSS_HALF_WIDTH), vec2(CROSS_X_MAX, CROSS_Z_3 + CROSS_HALF_WIDTH));
	float d_cross4 = rect_sdf(xz, vec2(CROSS_X_MIN, CROSS_Z_4 - CROSS_HALF_WIDTH), vec2(CROSS_X_MAX, CROSS_Z_4 + CROSS_HALF_WIDTH));
	float d_cross5 = rect_sdf(xz, vec2(CROSS_X_MIN, CROSS_Z_5 - CROSS_HALF_WIDTH), vec2(CROSS_X_MAX, CROSS_Z_5 + CROSS_HALF_WIDTH));
	float d_ns2 = rect_sdf(xz, vec2(AVE_X_2 - AVE_HALF_WIDTH, AVE_Z_MIN), vec2(AVE_X_2 + AVE_HALF_WIDTH, AVE_Z_MAX));
	float d_ns3 = rect_sdf(xz, vec2(AVE_X_3 - AVE_HALF_WIDTH, AVE_Z_MIN), vec2(AVE_X_3 + AVE_HALF_WIDTH, AVE_Z_MAX));
	float d_ns4 = rect_sdf(xz, vec2(AVE_X_4 - AVE_HALF_WIDTH, AVE_Z_MIN), vec2(AVE_X_4 + AVE_HALF_WIDTH, AVE_Z_MAX));
	float d_cross_all = min(min(d_cross1, d_cross2), min(d_cross3, min(d_cross4, d_cross5)));
	float d_ave_all = min(d_ns2, min(d_ns3, d_ns4));
	float d_road = min(d_spur, min(d_cross_all, d_ave_all));

	float road_curb_mask = (1.0 - smoothstep(ROAD_CURB_WIDTH - 0.25, ROAD_CURB_WIDTH, d_road)) * spur_north_gate * show_landside_surround;
	float road_asphalt_mask = (1.0 - smoothstep(-0.15, 0.20, d_road)) * spur_north_gate * show_landside_surround;
	float road_grain = (value_noise(xz * 0.06 + vec2(9.4, 2.1)) - 0.5) * 0.04;
	vec3 road_col = urban_road_asphalt * (1.0 + road_grain);

	float spur_clear_jct = (
		smoothstep(7.0, 8.0, abs(xz.y - CROSS_Z_1))
		* smoothstep(7.0, 8.0, abs(xz.y - CROSS_Z_2))
		* smoothstep(7.0, 8.0, abs(xz.y - CROSS_Z_3))
		* smoothstep(7.0, 8.0, abs(xz.y - CROSS_Z_4))
		* smoothstep(4.2, 5.2, abs(xz.y - CROSS_Z_5))
	);
	float spur_dash_line = (
		(1.0 - smoothstep(0.10, 0.22, abs(xz.x - SPUR_CENTER_X)))
		* smoothstep(-38.0, -36.5, xz.y)
		* (1.0 - smoothstep(SPUR_Z_MAX - 3.0, SPUR_Z_MAX - 1.0, xz.y))
		* step(0.45, fract(xz.y / 6.0))
		* spur_clear_jct
	);
	float ave_x_min_dist = min(abs(xz.x - AVE_X_2), min(abs(xz.x - AVE_X_3), abs(xz.x - AVE_X_4)));
	float ave_dash_line = (
		(1.0 - smoothstep(0.10, 0.22, ave_x_min_dist))
		* smoothstep(AVE_Z_MIN + 2.0, AVE_Z_MIN + 4.0, xz.y)
		* (1.0 - smoothstep(AVE_Z_MAX - 4.0, AVE_Z_MAX - 2.0, xz.y))
		* step(0.45, fract(xz.y / 6.0))
		* spur_clear_jct
	);
	float cross_z_min_dist = min(
		min(abs(xz.y - CROSS_Z_1), abs(xz.y - CROSS_Z_2)),
		min(abs(xz.y - CROSS_Z_3), min(abs(xz.y - CROSS_Z_4), abs(xz.y - CROSS_Z_5)))
	);
	float cross_clear_jct = (
		smoothstep(7.8, 8.8, abs(xz.x - SPUR_CENTER_X))
		* smoothstep(7.0, 8.0, abs(xz.x - AVE_X_2))
		* smoothstep(7.0, 8.0, abs(xz.x - AVE_X_3))
		* smoothstep(4.0, 5.0, abs(xz.x - AVE_X_4))
	);
	float cross_dash_line = (
		(1.0 - smoothstep(0.10, 0.22, cross_z_min_dist))
		* smoothstep(CROSS_X_MIN + 2.0, CROSS_X_MIN + 4.0, xz.x)
		* (1.0 - smoothstep(CROSS_X_MAX - 4.0, CROSS_X_MAX - 2.0, xz.x))
		* step(0.45, fract(xz.x / 6.0))
		* cross_clear_jct
	);
	float road_dash = max(max(spur_dash_line, ave_dash_line), cross_dash_line) * detail_fade * 0.72;
	road_col = mix(road_col, urban_road_dash, road_dash);
	float road_crosswalk = main_intersection_crosswalks(xz) * detail_fade * 0.78;
	road_col = mix(road_col, vec3(0.86, 0.85, 0.81), road_crosswalk);

	col = mix(col, urban_road_edge, road_curb_mask * 0.85);
	col = mix(col, road_col, road_asphalt_mask);

	if (weather_wetness > 0.001) {
		float puddle_fade = 1.0 - smoothstep(220.0, 520.0, cam_dist);
		float puddle = weather_puddle_mask(xz) * puddle_fade;
		float paved_weight = max(road_asphalt_mask, se_urban_mask * 0.6);
		float wet_base = mix(0.90, 0.84, paved_weight);
		float wet_puddle = mix(0.82, 0.76, paved_weight);
		col *= mix(1.0, mix(wet_base, wet_puddle, puddle), weather_wetness);
		col = mix(col, col * vec3(0.96, 0.99, 1.03), puddle * weather_wetness * 0.45);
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
		float puddle = weather_puddle_mask(world_pos.xz);
		float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
		float fresnel = pow(1.0 - ndotv, 2.2);
		float ndotl_lit = clamp(dot(normalize(NORMAL), LIGHT), 0.0, 1.0);
		float sheen = mix(0.04, 0.24, puddle) * mix(0.35, 1.0, fresnel);
		vec3 glaze = (LIGHT_COLOR / PI) * vec3(0.86, 0.94, 1.0) * (sheen * ndotl_lit * ATTENUATION * weather_wetness);
		diffuse_term += glaze;
	}
	DIFFUSE_LIGHT += diffuse_term;
}
