class_name TestAirfieldGroundShader
extends GdUnitTestSuite
## Regression tests for airfield_ground_toon.gdshader compilation, uniform
## contract, TitleBackdrop surround isolation, south highway verge pad masking,
## and SE Toon City urban zoning and connecting road-spur bounds.

const SHADER_PATH := "res://shaders/airfield_ground_toon.gdshader"
const TAXI_SHADER_PATH := "res://shaders/taxi_paving_toon.gdshader"
const APRON_SHADER_PATH := "res://shaders/apron_concrete_toon.gdshader"
const RAIN_SHADER_PATH := "res://shaders/weather_rain_streak.gdshader"
const MATERIAL_PATH := "res://assets/airside/materials/airfield_ground_toon.tres"
const TAXI_MATERIAL_PATH := "res://assets/airside/materials/taxi_paving_toon.tres"
const APRON_MATERIAL_PATH := "res://assets/airside/materials/apron_concrete_toon.tres"
const STARTER := preload("res://landside/starter_landside.tres")

var _shader: Shader
var _material: ShaderMaterial
var _title_backdrop: TitleBackdrop


func before() -> void:
	_shader = load(SHADER_PATH) as Shader
	_material = load(MATERIAL_PATH) as ShaderMaterial
	_title_backdrop = TitleBackdrop.new()
	add_child(_title_backdrop)


func after() -> void:
	if _title_backdrop != null:
		_title_backdrop.free()


func test_shader_loads_and_binds_to_material_without_parse_errors() -> void:
	assert_object(_shader).is_not_null()
	assert_int(_shader.code.length()).is_greater(0)
	assert_bool(_shader.get_rid().is_valid()).is_true()

	var fresh_mat := ShaderMaterial.new()
	fresh_mat.shader = _shader
	assert_object(fresh_mat.shader).is_same(_shader)

	assert_object(_material).is_not_null()
	assert_object(_material.shader).is_same(_shader)
	var ramp := _material.get_shader_parameter("ramp_texture") as Texture2D
	assert_object(ramp).is_not_null()


func test_shader_uniform_contract_and_title_backdrop_isolation() -> void:
	var uniform_types := {}
	for entry in _shader.get_shader_uniform_list():
		uniform_types[String(entry["name"])] = int(entry["type"])

	var expected_types := {
		"ramp_texture": TYPE_OBJECT,
		"light_gain": TYPE_FLOAT,
		"runway_half_length": TYPE_FLOAT,
		"show_landside_surround": TYPE_FLOAT,
		"grass_light": TYPE_COLOR,
		"grass_dark": TYPE_COLOR,
		"meadow_olive": TYPE_COLOR,
		"meadow_deep": TYPE_COLOR,
		"shoulder_turf": TYPE_COLOR,
		"border_earth": TYPE_COLOR,
		"verge_gravel": TYPE_COLOR,
		"urban_paving": TYPE_COLOR,
		"urban_plaza": TYPE_COLOR,
		"urban_lawn": TYPE_COLOR,
		"urban_grid_line": TYPE_COLOR,
		"urban_road_asphalt": TYPE_COLOR,
		"urban_road_edge": TYPE_COLOR,
		"urban_road_dash": TYPE_COLOR,
		"weather_wetness": TYPE_FLOAT,
		"weather_cloud_shadow": TYPE_FLOAT,
		"weather_cloud_offset": TYPE_VECTOR2,
	}
	for uname: String in expected_types.keys():
		(
			assert_bool(uniform_types.has(uname))
			. override_failure_message("missing shader uniform: %s" % uname)
			. is_true()
		)
		(
			assert_int(int(uniform_types[uname]))
			. override_failure_message("unexpected type for uniform %s" % uname)
			. is_equal(int(expected_types[uname]))
		)

	var code := _shader.code
	assert_float(_parse_uniform_float_default(code, "show_landside_surround")).is_equal_approx(
		1.0, 0.001
	)
	var main_surround: Variant = _material.get_shader_parameter("show_landside_surround")
	if main_surround != null:
		assert_float(float(main_surround)).is_equal_approx(1.0, 0.001)

	for mask_name: String in [
		"verge_mask",
		"se_urban_mask",
		"road_curb_mask",
		"road_asphalt_mask",
	]:
		var expr := _parse_float_assignment(code, mask_name)
		(
			assert_bool(expr.contains("show_landside_surround"))
			. override_failure_message("%s must be gated by show_landside_surround" % mask_name)
			. is_true()
		)

	var ground := _title_backdrop.diorama_root().get_node("Ground") as MeshInstance3D
	assert_object(ground).is_not_null()
	var backdrop_mat := (ground.mesh as PlaneMesh).material as ShaderMaterial
	assert_object(backdrop_mat).is_not_null()
	assert_object(backdrop_mat).is_not_same(_material)
	assert_object(backdrop_mat.shader).is_same(_shader)
	var backdrop_surround: Variant = backdrop_mat.get_shader_parameter("show_landside_surround")
	assert_that(backdrop_surround).is_not_null()
	assert_float(float(backdrop_surround)).is_equal_approx(0.0, 0.001)
	assert_float(float(backdrop_mat.get_shader_parameter("weather_wetness"))).is_equal_approx(
		0.0, 0.001
	)
	assert_float(float(backdrop_mat.get_shader_parameter("weather_cloud_shadow"))).is_equal_approx(
		0.0, 0.001
	)

	var taxi_tres := load(TAXI_MATERIAL_PATH) as ShaderMaterial
	var aprons := _title_backdrop.diorama_root().get_node("ApronsAndTaxiways") as MeshInstance3D
	assert_object(aprons).is_not_null()
	var paving_mat := aprons.mesh.surface_get_material(0) as ShaderMaterial
	assert_object(paving_mat).is_not_null()
	assert_object(paving_mat).is_not_same(taxi_tres)
	assert_float(float(paving_mat.get_shader_parameter("weather_wetness"))).is_equal_approx(
		0.0, 0.001
	)
	assert_float(float(paving_mat.get_shader_parameter("weather_cloud_shadow"))).is_equal_approx(
		0.0, 0.001
	)

	var runway := _title_backdrop.diorama_root().get_node("RunwayMedium") as MeshInstance3D
	assert_object(runway).is_not_null()
	var runway_mat := runway.mesh.surface_get_material(0) as ShaderMaterial
	assert_object(runway_mat).is_not_null()
	assert_object(runway_mat).is_not_same(taxi_tres)
	assert_float(float(runway_mat.get_shader_parameter("weather_wetness"))).is_equal_approx(
		0.0, 0.001
	)
	assert_float(float(runway_mat.get_shader_parameter("weather_cloud_shadow"))).is_equal_approx(
		0.0, 0.001
	)

	var prev_ground_wet: Variant = _material.get_shader_parameter("weather_wetness")
	var prev_taxi_wet: Variant = taxi_tres.get_shader_parameter("weather_wetness")
	_material.set_shader_parameter("weather_wetness", 0.85)
	taxi_tres.set_shader_parameter("weather_wetness", 0.85)
	assert_float(float(backdrop_mat.get_shader_parameter("weather_wetness"))).is_equal_approx(
		0.0, 0.001
	)
	assert_float(float(paving_mat.get_shader_parameter("weather_wetness"))).is_equal_approx(
		0.0, 0.001
	)
	_material.set_shader_parameter("weather_wetness", prev_ground_wet)
	taxi_tres.set_shader_parameter("weather_wetness", prev_taxi_wet)


func test_all_exterior_weather_shaders_and_rain_streak_compile_cleanly() -> void:
	var exterior_paths := [SHADER_PATH, TAXI_SHADER_PATH, APRON_SHADER_PATH]
	for path: String in exterior_paths:
		var sh := load(path) as Shader
		assert_object(sh).override_failure_message("failed load: %s" % path).is_not_null()
		assert_bool(sh.get_rid().is_valid()).is_true()
		var u_types := {}
		for entry in sh.get_shader_uniform_list():
			u_types[String(entry["name"])] = int(entry["type"])
		assert_int(int(u_types.get("weather_wetness", -1))).is_equal(TYPE_FLOAT)
		assert_int(int(u_types.get("weather_cloud_shadow", -1))).is_equal(TYPE_FLOAT)
		assert_int(int(u_types.get("weather_cloud_offset", -1))).is_equal(TYPE_VECTOR2)
		assert_float(_parse_uniform_float_default(sh.code, "weather_wetness")).is_equal_approx(
			0.0, 0.001
		)
		assert_float(_parse_uniform_float_default(sh.code, "weather_cloud_shadow")).is_equal_approx(
			0.0, 0.001
		)
		assert_bool(sh.code.contains("render_mode diffuse_lambert, specular_disabled;")).is_true()
		assert_bool(sh.code.contains("SPECULAR = 0.0;")).is_true()
		assert_bool(sh.code.contains("ATTENUATION")).is_true()
		assert_bool(sh.code.contains("LIGHT_COLOR")).is_true()
		assert_bool(sh.code.contains("weather_puddle_mask")).is_true()
		assert_bool(sh.code.contains("weather_cloud_mask")).is_true()

	var apron_mat := load(APRON_MATERIAL_PATH) as ShaderMaterial
	assert_object(apron_mat).is_not_null()
	assert_object(apron_mat.shader).is_not_null()

	var rain_shader := load(RAIN_SHADER_PATH) as Shader
	assert_object(rain_shader).is_not_null()
	assert_bool(rain_shader.get_rid().is_valid()).is_true()
	(
		assert_bool(
			rain_shader.code.contains("render_mode unshaded, cull_disabled, depth_draw_never;")
		)
		. is_true()
	)
	assert_bool(rain_shader.code.contains("discard;")).is_true()
	var rain_types := {}
	for entry in rain_shader.get_shader_uniform_list():
		rain_types[String(entry["name"])] = int(entry["type"])
	var expected_rain := {
		"indoor_mask": TYPE_OBJECT,
		"grid_origin": TYPE_VECTOR2,
		"grid_inv_size": TYPE_VECTOR2,
		"mask_enabled": TYPE_FLOAT,
		"rain_alpha": TYPE_FLOAT,
		"streak_color": TYPE_COLOR,
		"indoor_cutoff_y": TYPE_FLOAT,
	}
	for rname: String in expected_rain.keys():
		assert_bool(rain_types.has(rname)).is_true()
		assert_int(int(rain_types[rname])).is_equal(int(expected_rain[rname]))


func test_south_verge_trim_masks_all_nine_parking_pads_and_keeps_airfield_intact() -> void:
	var code := _shader.code
	for token: String in [
		"airfield_mask",
		"infield_mask",
		"rwy_shoulder",
		"ops_shoulder",
		"lane_shoulder",
		"fence_trim",
		"is_paved_lot",
	]:
		assert_bool(code.contains(token)).override_failure_message("missing %s" % token).is_true()
	assert_bool(code.contains("is_park_lot")).is_false()

	var z_min := _parse_float_const(code, "SOUTH_VERGE_Z_MIN")
	var z_max := _parse_float_const(code, "SOUTH_VERGE_Z_MAX")
	var half_x := _parse_float_const(code, "SOUTH_VERGE_HALF_X")
	var pad_hw := _parse_float_const(code, "PAD_HALF_WIDTH")
	var pad_margin := _parse_float_const(code, "PAD_CLEAR_MARGIN")

	assert_float(z_min).is_equal_approx(-40.5, 0.001)
	assert_float(z_max).is_equal_approx(-35.5, 0.001)
	assert_float(half_x).is_equal_approx(610.0, 0.001)
	assert_float(pad_hw).is_equal_approx(12.0, 0.001)
	assert_float(pad_margin).is_greater(0.0)

	var verge_north_expr := _parse_float_assignment(code, "verge_north")
	assert_bool(verge_north_expr.contains("SOUTH_VERGE_Z_MIN")).is_true()
	var verge_mask_expr := _parse_float_assignment(code, "verge_mask")
	for term: String in ["verge_north", "verge_x", "pad_clear", "detail_fade"]:
		(
			assert_bool(verge_mask_expr.contains(term))
			. override_failure_message("verge_mask missing %s" % term)
			. is_true()
		)

	var shader_centers := _parse_south_pad_centers(code)
	assert_int(STARTER.lots.size()).is_equal(9)
	assert_int(shader_centers.size()).is_equal(9)

	var starter_centers: Array[float] = []
	for lot: LandsideLotSpot in STARTER.lots:
		assert_float(lot.footprint.x * 0.5).is_equal_approx(pad_hw, 0.01)
		starter_centers.append(lot.centre.x)
	shader_centers.sort()
	starter_centers.sort()
	for i in starter_centers.size():
		assert_float(shader_centers[i]).is_equal_approx(starter_centers[i], 0.001)


func test_se_urban_parcels_and_road_spur_stay_inside_strict_bounds() -> void:
	var code := _shader.code
	var urb_min := _parse_vec2_const(code, "SE_URBAN_MIN")
	var urb_max := _parse_vec2_const(code, "SE_URBAN_MAX")
	var urb_feather := _parse_float_const(code, "SE_URBAN_FEATHER")

	assert_float(urb_min.x - urb_feather).is_greater(140.0)
	assert_float(urb_max.x + urb_feather).is_greater_equal(450.0)
	assert_float(urb_max.x + urb_feather).is_less(465.0)
	assert_float(urb_min.y - urb_feather).is_greater(-15.0)
	assert_float(urb_min.y - urb_feather).is_greater_equal(-8.0)
	assert_float(urb_max.y + urb_feather).is_greater_equal(205.0)
	assert_float(urb_max.y + urb_feather).is_less(215.0)

	var spur_x := _parse_float_const(code, "SPUR_CENTER_X")
	var spur_hw := _parse_float_const(code, "SPUR_HALF_WIDTH")
	var spur_z_min := _parse_float_const(code, "SPUR_Z_MIN")
	var spur_z_max := _parse_float_const(code, "SPUR_Z_MAX")
	var ave_x2 := _parse_float_const(code, "AVE_X_2")
	var ave_x3 := _parse_float_const(code, "AVE_X_3")
	var ave_x4 := _parse_float_const(code, "AVE_X_4")
	var ave_hw := _parse_float_const(code, "AVE_HALF_WIDTH")
	var curb_w := _parse_float_const(code, "ROAD_CURB_WIDTH")
	var cross_x_min := _parse_float_const(code, "CROSS_X_MIN")
	var cross_x_max := _parse_float_const(code, "CROSS_X_MAX")
	var cross_z1 := _parse_float_const(code, "CROSS_Z_1")
	var cross_z2 := _parse_float_const(code, "CROSS_Z_2")
	var cross_z3 := _parse_float_const(code, "CROSS_Z_3")
	var cross_z4 := _parse_float_const(code, "CROSS_Z_4")
	var cross_z5 := _parse_float_const(code, "CROSS_Z_5")
	var cross_hw := _parse_float_const(code, "CROSS_HALF_WIDTH")

	assert_float(spur_x).is_equal_approx(172.0, 1.0)
	assert_float(spur_hw * 2.0).is_equal_approx(9.0, 0.5)
	assert_float(spur_z_min).is_greater_equal(-40.5)
	assert_float(spur_z_max).is_equal_approx(168.0, 0.5)
	assert_float(spur_z_max + curb_w).is_less_equal(170.0)

	assert_float(ave_x2).is_equal_approx(246.0, 0.5)
	assert_float(ave_x3).is_equal_approx(320.0, 0.5)
	assert_float(ave_x4).is_equal_approx(394.0, 0.5)
	assert_float(ave_hw).is_equal_approx(3.75, 0.1)

	assert_float(cross_x_min - curb_w).is_greater_equal(150.0)
	assert_float(cross_x_max).is_equal_approx(436.0, 1.0)
	assert_float(cross_x_max + curb_w).is_less_equal(440.0)
	assert_float(cross_z1 - cross_hw - curb_w).is_greater_equal(5.0)
	assert_float(cross_z2).is_greater(cross_z1)
	assert_float(cross_z3).is_greater(cross_z2)
	assert_float(cross_z4).is_equal_approx(126.0, 0.5)
	assert_float(cross_z5).is_equal_approx(164.0, 0.5)
	assert_float(cross_z5 + cross_hw + curb_w).is_less_equal(170.0)
	assert_bool(code.contains("main_intersection_crosswalks")).is_true()

	var gate_expr := _parse_float_assignment(code, "spur_north_gate")
	assert_bool(gate_expr.contains("SPUR_Z_MIN")).is_true()
	for road_mask: String in ["road_curb_mask", "road_asphalt_mask"]:
		var mask_expr := _parse_float_assignment(code, road_mask)
		(
			assert_bool(mask_expr.contains("spur_north_gate"))
			. override_failure_message("%s missing spur_north_gate" % road_mask)
			. is_true()
		)


func _parse_float_const(code: String, const_name: String) -> float:
	var rx := RegEx.new()
	rx.compile("const\\s+float\\s+" + const_name + "\\s*=\\s*([-+]?[0-9]+(?:\\.[0-9]+)?);")
	var m := rx.search(code)
	assert_object(m).override_failure_message("const %s not found" % const_name).is_not_null()
	return float(m.get_string(1))


func _parse_vec2_const(code: String, const_name: String) -> Vector2:
	var rx := RegEx.new()
	(
		rx
		. compile(
			(
				"const\\s+vec2\\s+"
				+ const_name
				+ "\\s*=\\s*vec2\\(\\s*([-+]?[0-9]+(?:\\.[0-9]+)?)\\s*,\\s*([-+]?[0-9]+(?:\\.[0-9]+)?)\\s*\\);"
			)
		)
	)
	var m := rx.search(code)
	assert_object(m).override_failure_message("const vec2 %s not found" % const_name).is_not_null()
	return Vector2(float(m.get_string(1)), float(m.get_string(2)))


func _parse_uniform_float_default(code: String, uniform_name: String) -> float:
	var rx := RegEx.new()
	rx.compile("uniform\\s+float\\s+" + uniform_name + "[^=;]*=\\s*([-+]?[0-9]+(?:\\.[0-9]+)?);")
	var m := rx.search(code)
	assert_object(m).override_failure_message("uniform %s not found" % uniform_name).is_not_null()
	return float(m.get_string(1))


func _parse_float_assignment(code: String, var_name: String) -> String:
	var rx := RegEx.new()
	rx.compile("float\\s+" + var_name + "\\s*=\\s*([^;]+);")
	var m := rx.search(code)
	assert_object(m).override_failure_message("assignment %s not found" % var_name).is_not_null()
	return m.get_string(1)


func _parse_south_pad_centers(code: String) -> Array[float]:
	var body_rx := RegEx.new()
	body_rx.compile("float\\s+south_pads_sdf\\s*\\([^)]*\\)\\s*\\{([^}]*)\\}")
	var body_m := body_rx.search(code)
	assert_object(body_m).override_failure_message("south_pads_sdf body not found").is_not_null()
	var body := body_m.get_string(1)

	var rect_rx := RegEx.new()
	var pat := (
		"rect_sdf\\s*\\(\\s*xz\\s*,\\s*vec2\\(\\s*"
		+ "([-+]?[0-9]+(?:\\.[0-9]+)?)\\s*-\\s*PAD_HALF_WIDTH\\s*,\\s*SOUTH_VERGE_Z_MIN"
		+ "\\s*\\)\\s*,\\s*vec2\\(\\s*([-+]?[0-9]+(?:\\.[0-9]+)?)\\s*\\+\\s*PAD_HALF_WIDTH"
	)
	rect_rx.compile(pat)
	var centers: Array[float] = []
	for m in rect_rx.search_all(body):
		var c_min := float(m.get_string(1))
		var c_max := float(m.get_string(2))
		assert_float(c_min).is_equal_approx(c_max, 0.001)
		centers.append(c_min)
	return centers
