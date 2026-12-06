class_name TestWeatherIndoorMask
extends GdUnitTestSuite
## Regression tests for WeatherIndoorMask FORMAT_R8 BuildGrid occupancy mask
## generation, caching by enclosure_version, arbitrary L/U/courtyard layouts,
## live wall edit updates, and weather_rain_streak ShaderMaterial binding.

const RAIN_SHADER_PATH := "res://shaders/weather_rain_streak.gdshader"

var _rain_shader: Shader


func before() -> void:
	_rain_shader = load(RAIN_SHADER_PATH) as Shader


func _paint_rect(grid: BuildGrid, rect: Rect2i) -> void:
	var edits: Array[BuildEdit] = []
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	for res in grid.apply_batch(edits):
		assert_bool(res.ok).is_true()


func _assert_mask_matches_grid(mask: WeatherIndoorMask, grid: BuildGrid) -> void:
	var img := mask.image()
	assert_object(img).is_not_null()
	assert_int(img.get_format()).is_equal(Image.FORMAT_R8)
	assert_int(img.get_width()).is_equal(grid.size.x)
	assert_int(img.get_height()).is_equal(grid.size.y)
	assert_object(mask.texture()).is_not_null()

	var raw := img.get_data()
	assert_int(raw.size()).is_equal(grid.size.x * grid.size.y)
	var expected_count := 0
	for y in grid.size.y:
		for x in grid.size.x:
			var cell := Vector2i(x, y)
			var indoor := grid.is_indoor(cell)
			if indoor:
				expected_count += 1
			var byte_val := raw[x + y * grid.size.x]
			assert_int(byte_val).is_equal(255 if indoor else 0)
			var w := grid.cell_to_world(cell)
			assert_bool(mask.sample_indoor(Vector2(w.x, w.z))).is_equal(indoor)
	assert_int(mask.indoor_count()).is_equal(expected_count)


func test_l_shaped_terminal_marks_exact_indoor_cells_and_notches() -> void:
	var grid := BuildGrid.new(Vector2i(24, 20), Vector3(-12.0, 0.0, -10.0))
	# Vertical leg (5x12 = 60) + horizontal leg (10x4 = 40) = 100 cells.
	_paint_rect(grid, Rect2i(4, 3, 5, 12))
	_paint_rect(grid, Rect2i(9, 11, 10, 4))
	EnclosureKit.close_floor(grid)
	# Replace one south wall with an entrance door to confirm doors keep enclosure closed.
	var rm_res := grid.apply(BuildEdit.remove_wall(Vector2i(6, 14), BuildGrid.Side.SOUTH))
	assert_bool(rm_res.ok).is_true()
	var door_res := grid.apply(BuildEdit.place_object(&"entrance_door", Vector2i(6, 14), 2))
	assert_bool(door_res.ok).is_true()

	var mask := WeatherIndoorMask.new()
	assert_bool(mask.refresh(grid)).is_true()
	assert_bool(mask.refresh(grid)).is_false()
	assert_int(mask.indoor_count()).is_equal(100)
	_assert_mask_matches_grid(mask, grid)

	# Explicitly probe both L legs, outer notch pocket, and forecourt outside origin.
	var leg_v := grid.cell_to_world(Vector2i(6, 5))
	var leg_h := grid.cell_to_world(Vector2i(16, 13))
	var notch := grid.cell_to_world(Vector2i(12, 6))
	var apron := grid.cell_to_world(Vector2i(2, 1))
	assert_bool(mask.sample_indoor(Vector2(leg_v.x, leg_v.z))).is_true()
	assert_bool(mask.sample_indoor(Vector2(leg_h.x, leg_h.z))).is_true()
	assert_bool(mask.sample_indoor(Vector2(notch.x, notch.z))).is_false()
	assert_bool(mask.sample_indoor(Vector2(apron.x, apron.z))).is_false()
	assert_bool(mask.sample_indoor(Vector2(-100.0, -100.0))).is_false()


func test_u_shaped_terminal_keeps_open_courtyard_outdoor_zero() -> void:
	var grid := BuildGrid.new(Vector2i(24, 20), Vector3(-10.0, 0.0, -8.0))
	# West wing (4x12 = 48) + East wing (4x12 = 48) + South connector (8x4 = 32) = 128 cells.
	_paint_rect(grid, Rect2i(3, 3, 4, 12))
	_paint_rect(grid, Rect2i(15, 3, 4, 12))
	_paint_rect(grid, Rect2i(7, 11, 8, 4))
	EnclosureKit.close_floor(grid)

	# Add unwalled patio floor inside the courtyard to prove floored != indoor.
	_paint_rect(grid, Rect2i(8, 5, 6, 4))

	var mask := WeatherIndoorMask.new()
	assert_bool(mask.refresh(grid)).is_true()
	assert_int(mask.indoor_count()).is_equal(128)
	_assert_mask_matches_grid(mask, grid)

	for cy in range(3, 11):
		for cx in range(7, 15):
			var c := Vector2i(cx, cy)
			var w := grid.cell_to_world(c)
			assert_bool(grid.is_indoor(c)).is_false()
			assert_bool(mask.sample_indoor(Vector2(w.x, w.z))).is_false()


func test_wall_edit_updates_mask_and_non_enclosure_edit_is_cached() -> void:
	var grid := BuildGrid.new(Vector2i(14, 12))
	_paint_rect(grid, Rect2i(3, 3, 6, 5))
	EnclosureKit.close_floor(grid)

	var mask := WeatherIndoorMask.new()
	assert_bool(mask.refresh(grid)).is_true()
	assert_int(mask.indoor_count()).is_equal(30)

	# Re-zoning floored cells or swapping plain<->glass wall kind keeps enclosure_version constant.
	var zone_res := grid.apply(BuildEdit.paint_floor(Vector2i(4, 4), BuildGrid.FLOOR_TILE, 2))
	assert_bool(zone_res.ok).is_true()
	assert_bool(mask.refresh(grid)).is_false()
	var glass_res := grid.apply(
		BuildEdit.place_wall(Vector2i(8, 5), BuildGrid.Side.EAST, BuildGrid.WallKind.GLASS)
	)
	assert_bool(glass_res.ok).is_true()
	assert_bool(mask.refresh(grid)).is_false()

	# Breaching one outer wall opens the terminal; mask updates to 0 indoor cells.
	var open_res := grid.apply(BuildEdit.remove_wall(Vector2i(8, 5), BuildGrid.Side.EAST))
	assert_bool(open_res.ok).is_true()
	assert_bool(mask.refresh(grid)).is_true()
	assert_int(mask.indoor_count()).is_equal(0)
	_assert_mask_matches_grid(mask, grid)

	# Re-closing the wall restores all 30 indoor cells.
	var close_res := grid.apply(BuildEdit.place_wall(Vector2i(8, 5), BuildGrid.Side.EAST))
	assert_bool(close_res.ok).is_true()
	assert_bool(mask.refresh(grid)).is_true()
	assert_int(mask.indoor_count()).is_equal(30)
	_assert_mask_matches_grid(mask, grid)


func test_apply_to_material_binds_uv_params_and_clears_on_null() -> void:
	assert_object(_rain_shader).is_not_null()
	var mat := ShaderMaterial.new()
	mat.shader = _rain_shader

	var mask := WeatherIndoorMask.new()
	mask.apply_to_material(mat)
	assert_float(float(mat.get_shader_parameter("mask_enabled"))).is_equal_approx(0.0, 0.001)
	assert_vector(mat.get_shader_parameter("grid_inv_size") as Vector2).is_equal_approx(
		Vector2.ZERO, Vector2(0.0001, 0.0001)
	)

	var grid := BuildGrid.new(Vector2i(20, 16), Vector3(-15.0, 0.0, -24.0))
	_paint_rect(grid, Rect2i(2, 2, 4, 4))
	EnclosureKit.close_floor(grid)
	assert_bool(mask.refresh(grid)).is_true()

	mask.apply_to_material(mat)
	assert_object(mat.get_shader_parameter("indoor_mask")).is_same(mask.texture())
	assert_float(float(mat.get_shader_parameter("mask_enabled"))).is_equal_approx(1.0, 0.001)
	assert_vector(mat.get_shader_parameter("grid_origin") as Vector2).is_equal_approx(
		Vector2(-15.0, -24.0), Vector2(0.0001, 0.0001)
	)
	assert_vector(mat.get_shader_parameter("grid_inv_size") as Vector2).is_equal_approx(
		Vector2(1.0 / 20.0, 1.0 / 16.0), Vector2(0.0001, 0.0001)
	)

	assert_bool(mask.refresh(null)).is_true()
	assert_bool(mask.refresh(null)).is_false()
	mask.apply_to_material(mat)
	assert_float(float(mat.get_shader_parameter("mask_enabled"))).is_equal_approx(0.0, 0.001)
	assert_vector(mat.get_shader_parameter("grid_inv_size") as Vector2).is_equal_approx(
		Vector2.ZERO, Vector2(0.0001, 0.0001)
	)
