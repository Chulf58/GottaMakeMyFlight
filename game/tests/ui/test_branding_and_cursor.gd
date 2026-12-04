extends GdUnitTestSuite

const GameCursorScript := preload("res://ui/game_cursor.gd")


func test_project_settings_wire_boot_splash_icon_and_cursor() -> void:
	assert_bool(bool(ProjectSettings.get_setting("application/boot_splash/show_image"))).is_true()
	assert_str(str(ProjectSettings.get_setting("application/boot_splash/image"))).is_equal(
		"res://assets/ui/boot_splash.png"
	)
	assert_int(int(ProjectSettings.get_setting("application/boot_splash/stretch_mode"))).is_equal(0)
	assert_bool(bool(ProjectSettings.get_setting("application/boot_splash/use_filter"))).is_true()
	var splash_bg: Color = ProjectSettings.get_setting("application/boot_splash/bg_color")
	assert_bool(splash_bg.is_equal_approx(Color(0.55, 0.8, 0.93, 1.0))).is_true()
	assert_str(str(ProjectSettings.get_setting("application/config/icon"))).is_equal(
		"res://assets/ui/app_icon.png"
	)
	assert_str(str(ProjectSettings.get_setting("display/mouse_cursor/custom_image"))).is_equal(
		"res://assets/ui/cursor_arrow.png"
	)
	var hotspot: Vector2 = ProjectSettings.get_setting("display/mouse_cursor/custom_image_hotspot")
	assert_bool(hotspot.is_equal_approx(GameCursorScript.ARROW_HOTSPOT)).is_true()
	assert_str(str(ProjectSettings.get_setting("autoload/GameCursor"))).is_equal(
		"*res://ui/game_cursor.gd"
	)


func test_branding_textures_exist_and_have_expected_dimensions() -> void:
	var splash := ResourceLoader.load("res://assets/ui/boot_splash.png") as Texture2D
	assert_object(splash).is_not_null()
	assert_int(splash.get_width()).is_equal(960)
	assert_int(splash.get_height()).is_equal(459)
	var splash_img := splash.get_image()
	assert_object(splash_img).is_not_null()
	assert_float(splash_img.get_pixel(0, 0).a).is_equal_approx(0.0, 0.01)

	var icon := ResourceLoader.load("res://assets/ui/app_icon.png") as Texture2D
	assert_object(icon).is_not_null()
	assert_int(icon.get_width()).is_equal(256)
	assert_int(icon.get_height()).is_equal(256)
	var icon_img := icon.get_image()
	assert_object(icon_img).is_not_null()
	assert_float(icon_img.get_pixel(0, 0).a).is_equal_approx(0.0, 0.01)


func test_cursor_textures_fit_hardware_limits_and_hotspots_are_opaque() -> void:
	var arrow := GameCursorScript.load_arrow_texture()
	assert_object(arrow).is_not_null()
	assert_int(arrow.get_width()).is_equal(40)
	assert_int(arrow.get_height()).is_equal(40)
	var arrow_img := arrow.get_image()
	assert_object(arrow_img).is_not_null()
	var arrow_px := Vector2i(GameCursorScript.ARROW_HOTSPOT)
	assert_float(arrow_img.get_pixelv(arrow_px).a).is_greater(0.5)

	var hand := GameCursorScript.load_hand_texture()
	assert_object(hand).is_not_null()
	assert_int(hand.get_width()).is_equal(40)
	assert_int(hand.get_height()).is_equal(40)
	var hand_img := hand.get_image()
	assert_object(hand_img).is_not_null()
	var hand_px := Vector2i(GameCursorScript.HAND_HOTSPOT)
	assert_float(hand_img.get_pixelv(hand_px).a).is_greater(0.5)


func test_game_cursor_autoload_handles_headless_safely() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	assert_object(tree).is_not_null()
	var autoload := tree.root.get_node_or_null("GameCursor")
	assert_object(autoload).is_not_null()
	var probe: GameCursorScript = auto_free(GameCursorScript.new())
	var result: bool = probe.apply_cursors()
	if DisplayServer.get_name() == "headless":
		assert_bool(result).is_false()
		assert_bool(probe.is_applied()).is_false()
	else:
		assert_bool(result).is_true()
		assert_bool(probe.is_applied()).is_true()
