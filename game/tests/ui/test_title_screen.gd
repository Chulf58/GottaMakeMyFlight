class_name TestTitleScreen
extends GdUnitTestSuite
## The title screen (decision title-menu-with-continue-new-airport-load-and-quit-
## autosave): Continue (the latest save, greyed when none), New Airport, Load and
## Quit. The scene change and the quit are swapped for recorders, so no case
## leaves this test run's scene. The saves live in a folder of this run's own.

var _dir := SaveTestKit.run_dir("test_title_screen")
var _dir_before := ""
var _port: SubViewport
var _title: TitleScreen
var _scenes: Array[String] = []
var _quits := 0


func before_test() -> void:
	_dir_before = SaveSlots.dir
	SaveSlots.dir = _dir
	DirAccess.make_dir_recursive_absolute(_dir)
	GameBoot.load_path = ""
	GameBoot.new_airport = false
	GameBoot.refusal = ""
	GameBoot.pending_rules = null
	DemoMode.clear_override()
	_scenes.clear()
	_quits = 0
	_port = SubViewport.new()
	_port.size = Vector2i(1920, 1080)
	add_child(_port)


func after_test() -> void:
	PseudoLocale.disable()
	_port.free()
	for path in SaveSlots.all_paths():
		DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(_dir)
	SaveSlots.dir = _dir_before
	GameBoot.load_path = ""
	GameBoot.new_airport = false
	GameBoot.refusal = ""
	GameBoot.pending_rules = null
	DemoMode.clear_override()
	GameBoot.pending_rules = null
	DemoMode.clear_override()


func _write(path: String, version := SaveGame.SAVE_VERSION) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string('{"save_version": %d}' % version)
	file.close()


func _build() -> TitleScreen:
	_title = TitleScreen.new()
	_title.change_scene = func(scene: String) -> Error:
		_scenes.append(scene)
		return OK
	_title.quit_game = func() -> void: _quits += 1
	_port.add_child(_title)
	return _title


func test_the_project_boots_into_the_title_scene() -> void:
	assert_str(ProjectSettings.get_setting("application/run/main_scene")).is_equal(
		GameBoot.TITLE_SCENE
	)
	var scene: Node = (load(GameBoot.TITLE_SCENE) as PackedScene).instantiate()
	assert_object(scene).is_instanceof(TitleScreen)
	scene.free()


func test_the_main_page_holds_continue_new_airport_load_and_quit_in_order() -> void:
	_build()
	var names: Array[String] = []
	for child in _title.main_page().get_children():
		if child.visible:
			names.append(child.name)
	assert_array(names).is_equal(["Continue", "NewAirport", "Load", "Quit"])


func test_with_no_save_continue_and_load_are_greyed() -> void:
	_build()
	assert_bool(_title.button("Continue").disabled).is_true()
	assert_bool(_title.button("Load").disabled).is_true()
	assert_bool(_title.button("NewAirport").disabled).is_false()
	_title.press_continue()
	assert_array(_scenes).is_empty()


func test_continue_loads_the_latest_save_through_main() -> void:
	_write(SaveSlots.autosave_paths()[0])
	_build()
	assert_bool(_title.button("Continue").disabled).is_false()
	_title.button("Continue").pressed.emit()
	print("continue: scenes=%s load_path=%s" % [_scenes, GameBoot.load_path])
	assert_array(_scenes).is_equal([GameBoot.MAIN_SCENE])
	assert_str(GameBoot.load_path).is_equal(SaveSlots.autosave_paths()[0])


func test_new_airport_starts_main_with_nothing_to_load() -> void:
	GameBoot.load_path = "left over"
	_build()
	_title.button("NewAirport").pressed.emit()
	assert_bool(_title.mode_page().visible).is_true()
	assert_bool(_title.main_page().visible).is_false()
	assert_bool(_title.selected_rules().is_career_mode()).is_true()
	_title.button("StartAirport").pressed.emit()
	assert_array(_scenes).is_equal([GameBoot.MAIN_SCENE])
	assert_str(GameBoot.load_path).is_equal("")
	assert_bool(GameBoot.pending_rules.is_career_mode()).is_true()


func test_load_lists_every_save_and_a_pick_loads_it_through_main() -> void:
	_write(SaveSlots.manual_path())
	_write(SaveSlots.autosave_paths()[1])
	_build()
	_title.button("Load").pressed.emit()
	assert_bool(_title.main_page().visible).is_false()
	var list := _title.save_list()
	assert_bool(list.is_visible_in_tree()).is_true()
	var paths := list.paths()
	print("listed: %s" % [paths])
	assert_int(paths.size()).is_equal(2)
	assert_array(paths).contains([SaveSlots.manual_path(), SaveSlots.autosave_paths()[1]])
	list.button_for(SaveSlots.manual_path()).pressed.emit()
	assert_array(_scenes).is_equal([GameBoot.MAIN_SCENE])
	assert_str(GameBoot.load_path).is_equal(SaveSlots.manual_path())


func test_back_from_the_load_page_shows_the_main_page() -> void:
	_write(SaveSlots.manual_path())
	_build()
	_title.press_load()
	_title.press_back()
	assert_bool(_title.main_page().visible).is_true()
	assert_bool(_title.save_list().is_visible_in_tree()).is_false()


func test_quit_quits() -> void:
	_build()
	_title.button("Quit").pressed.emit()
	assert_int(_quits).is_equal(1)


func test_a_refused_boot_load_shows_its_message_once() -> void:
	GameBoot.refusal = "Load failed: the save is version 1"
	_build()
	print("message: '%s'" % _title.message_text())
	assert_str(_title.message_text()).is_equal("Load failed: the save is version 1")
	assert_str(GameBoot.refusal).is_equal("")


func test_without_a_refusal_no_message_shows() -> void:
	_build()
	assert_str(_title.message_text()).is_equal("")


## The wishlist link has no store page yet: its button stays hidden while the
## URL is the empty placeholder.
func test_the_wishlist_button_hides_while_the_url_is_a_placeholder() -> void:
	_build()
	assert_str(TitleScreen.WISHLIST_URL).is_equal("")
	assert_bool(_title.button("Wishlist").visible).is_false()


func test_every_label_and_button_is_routed_through_tr() -> void:
	_write(SaveSlots.manual_path())
	PseudoLocale.enable(0.4)
	_build()
	var texts: Array[String] = []
	for name in [
		"Continue",
		"NewAirport",
		"Load",
		"SendFeedback",
		"Quit",
		"Back",
		"CareerMode",
		"SandboxMode",
		"StartAirport",
		"ModeBack",
	]:
		texts.append(_title.button(name).text)
	texts.append(_title.save_list().button_for(SaveSlots.manual_path()).text)
	print("title texts: %s" % [texts])
	PseudoLocale.disable()
	for text in texts:
		assert_str(text).starts_with("[")


func test_only_incompatible_saves_disables_continue_keeps_load_and_labels_older_version() -> void:
	_write(SaveSlots.manual_path(), SaveGame.SAVE_VERSION - 1)
	PseudoLocale.enable(0.4)
	_build()
	assert_bool(_title.button("Continue").disabled).is_true()
	assert_bool(_title.button("Load").disabled).is_false()
	_title.button("Load").pressed.emit()
	var old_btn := _title.save_list().button_for(SaveSlots.manual_path())
	assert_object(old_btn).is_not_null()
	assert_str(old_btn.text).starts_with("[")
	assert_str(old_btn.text).contains("(Older version)")
	old_btn.pressed.emit()
	assert_array(_scenes).is_empty()
	assert_str(_title.message_text()).starts_with("[")
	assert_str(_title.message_text()).contains("older version")
	PseudoLocale.disable()
	# The older save file remains untouched.
	assert_bool(FileAccess.file_exists(SaveSlots.manual_path())).is_true()


func test_unreadable_and_newer_version_saves_label_and_refuse_without_scene_change() -> void:
	var corrupt := FileAccess.open(SaveSlots.manual_path(), FileAccess.WRITE)
	corrupt.store_string("{not json")
	corrupt.close()
	var newer := SaveSlots.autosave_paths()[0]
	_write(newer, SaveGame.SAVE_VERSION + 1)

	PseudoLocale.enable(0.4)
	_build()
	assert_bool(_title.button("Continue").disabled).is_true()
	assert_bool(_title.button("Load").disabled).is_false()
	_title.button("Load").pressed.emit()

	var bad_btn := _title.save_list().button_for(SaveSlots.manual_path())
	var new_btn := _title.save_list().button_for(newer)
	assert_str(bad_btn.text).starts_with("[")
	assert_str(bad_btn.text).contains("(Unreadable)")
	assert_str(new_btn.text).starts_with("[")
	assert_str(new_btn.text).contains("(Newer version)")

	bad_btn.pressed.emit()
	assert_array(_scenes).is_empty()
	assert_str(_title.message_text()).starts_with("[")
	assert_str(_title.message_text()).contains("cannot be read")

	new_btn.pressed.emit()
	assert_array(_scenes).is_empty()
	assert_str(_title.message_text()).starts_with("[")
	assert_str(_title.message_text()).contains("newer version")
	PseudoLocale.disable()


func test_the_send_feedback_button_hides_when_empty_and_opens_url_when_set() -> void:
	_build()
	assert_str(DemoMode.FEEDBACK_URL).is_equal("")
	assert_bool(_title.button("SendFeedback").visible).is_false()

	var opened: Array[String] = []
	_title.open_url = func(url: String) -> void: opened.append(url)
	_title.feedback_url = "https://example.com/feedback"
	_title.refresh()
	assert_bool(_title.button("SendFeedback").visible).is_true()
	_title.button("SendFeedback").pressed.emit()
	assert_array(opened).is_equal(["https://example.com/feedback"])


## The short labels carry the "menu" context, as the Save and Load labels of the
## game menu do, so a translator can tell them from the same words elsewhere.
## A translation with one entry per label under "menu" and a different one with
## no context: only the "menu" one may reach the buttons.
func test_the_short_labels_are_translated_with_the_menu_context() -> void:
	var labels := {
		"Continue": "Continue", "NewAirport": "New Airport", "Load": "Load", "Quit": "Quit"
	}
	labels["Wishlist"] = "Wishlist"
	labels["Back"] = "Back"
	var translation := Translation.new()
	translation.locale = "en"
	for source: String in labels.values():
		translation.add_message(source, "menu:" + source, "menu")
		translation.add_message(source, "plain:" + source)
	var locale_before := TranslationServer.get_locale()
	TranslationServer.add_translation(translation)
	TranslationServer.set_locale("en")
	_write(SaveSlots.manual_path())
	_build()
	var texts := {}
	for name: String in labels:
		texts[name] = _title.button(name).text
	TranslationServer.remove_translation(translation)
	TranslationServer.set_locale(locale_before)
	print("title texts: %s" % [texts])
	for name: String in labels:
		assert_str(texts[name]).is_equal("menu:" + labels[name])


func _assert_audio_bar_panel(title: TitleScreen) -> void:
	var bar_panel := title.audio_bar_panel()
	assert_object(bar_panel).is_not_null()
	assert_bool(bar_panel.is_visible_in_tree()).is_true()

	var main_panel := title.get_node_or_null("Column/Panel") as PanelContainer
	assert_object(main_panel).is_not_null()
	var bar_style := bar_panel.get_theme_stylebox(&"panel") as StyleBoxFlat
	var main_style := main_panel.get_theme_stylebox(&"panel") as StyleBoxFlat
	assert_object(bar_style).is_not_null()
	assert_object(main_style).is_not_null()
	assert_float(bar_style.bg_color.a).is_equal(1.0)
	assert_object(bar_style.bg_color).is_equal(main_style.bg_color)
	assert_int(bar_style.border_width_left).is_greater(0)
	assert_object(bar_style.border_color).is_equal(main_style.border_color)

	var lang_label := title.language_picker.label()
	var fg := lang_label.get_theme_color(&"font_color")
	assert_float(bar_style.bg_color.get_luminance() - fg.get_luminance()).is_greater(0.6)

	var bar_rect := bar_panel.get_global_rect()
	var audio_rect := title.button("Audio").get_global_rect()
	var credits_rect := title.button("Credits").get_global_rect()
	var label_rect := lang_label.get_global_rect()
	var option_rect := title.language_picker.option_button().get_global_rect()
	assert_bool(bar_rect.encloses(audio_rect)).is_true()
	assert_bool(bar_rect.encloses(credits_rect)).is_true()
	assert_bool(bar_rect.encloses(label_rect)).is_true()
	assert_bool(bar_rect.encloses(option_rect)).is_true()
	assert_bool(bar_rect.intersects(main_panel.get_global_rect())).is_false()
	assert_bool(audio_rect.intersects(credits_rect)).is_false()
	assert_bool(credits_rect.intersects(label_rect)).is_false()
	assert_bool(audio_rect.intersects(label_rect)).is_false()
	assert_bool(label_rect.intersects(option_rect)).is_false()

	title.press_new_airport()
	assert_bool(bar_panel.visible).is_false()
	assert_bool(title.language_picker.is_visible_in_tree()).is_false()
	title.press_back()
	assert_bool(bar_panel.visible).is_true()
	assert_bool(title.language_picker.is_visible_in_tree()).is_true()
	title.press_load()
	assert_bool(bar_panel.visible).is_false()
	assert_bool(title.language_picker.is_visible_in_tree()).is_false()
	title.press_back()
	assert_bool(bar_panel.visible).is_true()


func test_title_screen_mounts_and_frees_animated_3d_diorama_behind_menu() -> void:
	_build()
	var backdrop := _title.backdrop()
	assert_object(backdrop).is_not_null()
	assert_object(backdrop).is_instanceof(TitleBackdrop)
	assert_int(backdrop.get_index()).is_equal(0)
	assert_int(backdrop.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)

	var vp_container := backdrop.get_node_or_null("ViewportContainer") as Control
	var scrim := backdrop.get_node_or_null("CenterScrim") as Control
	assert_object(vp_container).is_not_null()
	assert_object(scrim).is_not_null()
	assert_int(vp_container.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	assert_int(scrim.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)

	var vp := backdrop.subviewport()
	assert_object(vp).is_not_null()
	assert_bool(vp.own_world_3d).is_true()
	assert_bool(vp.audio_listener_enable_2d).is_false()
	assert_bool(vp.audio_listener_enable_3d).is_false()

	var root := backdrop.diorama_root()
	assert_object(root).is_not_null()
	assert_object(backdrop.camera()).is_not_null()
	assert_object(root.get_node_or_null("WorldEnvironment")).is_not_null()
	assert_object(root.get_node_or_null("Sun")).is_not_null()
	assert_object(root.get_node_or_null("AnimatedActors/HeroRunwayPlane")).is_not_null()
	assert_object(root.get_node_or_null("AnimatedActors/SkyPropPlane")).is_not_null()

	# Menu buttons remain interactive in front of the backdrop.
	_title.button("NewAirport").pressed.emit()
	assert_bool(_title.mode_page().visible).is_true()

	# Standalone lifecycle frees cleanly with zero orphans, and mounting inside a
	# 1280x720 parent resolves TitleScreen, backdrop, container, scrim, and
	# SubViewport to the full parent rect with an active World3D environment.
	var vp_parent := SubViewport.new()
	vp_parent.size = Vector2i(1280, 720)
	add_child(vp_parent)
	var mounted := TitleScreen.new()
	mounted.change_scene = func(_scene: String) -> Error: return OK
	mounted.quit_game = func() -> void: pass
	vp_parent.add_child(mounted)
	await get_tree().process_frame
	var m_backdrop := mounted.backdrop()
	var m_container := m_backdrop.get_node_or_null("ViewportContainer") as Control
	var m_scrim := m_backdrop.get_node_or_null("CenterScrim") as Control
	var m_vp := m_backdrop.subviewport()
	assert_vector(mounted.size).is_equal(Vector2(1280, 720))
	assert_vector(m_backdrop.size).is_equal(Vector2(1280, 720))
	assert_vector(m_container.size).is_equal(Vector2(1280, 720))
	assert_vector(m_scrim.size).is_equal(Vector2(1280, 720))
	assert_vector(m_vp.size).is_equal(Vector2i(1280, 720))
	assert_object(m_vp.find_world_3d()).is_not_null()
	assert_object(m_vp.find_world_3d().environment).is_not_null()
	_assert_audio_bar_panel(mounted)
	vp_parent.free()

	var lone := TitleBackdrop.new()
	_port.add_child(lone)
	lone.advance(1.5)
	_port.remove_child(lone)
	lone.free()


func test_title_backdrop_animates_planes_vehicles_and_camera_over_time() -> void:
	_build()
	var backdrop := _title.backdrop()
	var root := backdrop.diorama_root()
	var cam := backdrop.camera()
	var hero := root.get_node("AnimatedActors/HeroRunwayPlane") as Node3D
	var sky_plane := root.get_node("AnimatedActors/SkyPropPlane") as Node3D
	var car := root.get_node("AnimatedActors/RoadVehicle_0") as Node3D

	var cam_before := cam.position
	var hero_before := hero.position
	var sky_before := sky_plane.position
	var car_before := car.position

	backdrop.advance(2.5)
	assert_bool(backdrop.elapsed_time() > 2.0).is_true()
	assert_bool(cam.position.distance_to(cam_before) > 0.05).is_true()
	assert_bool(hero.position.distance_to(hero_before) > 1.0).is_true()
	assert_bool(sky_plane.position.distance_to(sky_before) > 1.0).is_true()
	assert_bool(car.position.distance_to(car_before) > 1.0).is_true()

	backdrop._process(1.0)
	assert_bool(backdrop.elapsed_time() > 3.4).is_true()

	# Sweep SkyPropPlane across a full SKY_CYCLE_S (including t = 2.4..2.9 s):
	# bounded pitch, steady horizontal speed, and smooth frame-to-frame yaw.
	var sweep := TitleBackdrop.new()
	_port.add_child(sweep)
	var sweep_plane := sweep.diorama_root().get_node("AnimatedActors/SkyPropPlane") as Node3D
	var prev_pos := sweep_plane.position
	var prev_yaw := sweep_plane.rotation.y
	for _i in 125:
		sweep.advance(0.2)
		assert_bool(absf(sweep_plane.rotation.x) < 0.6).is_true()
		assert_bool(absf(angle_difference(prev_yaw, sweep_plane.rotation.y)) < 0.35).is_true()
		assert_bool(sweep_plane.position.distance_to(prev_pos) > 0.1).is_true()
		prev_pos = sweep_plane.position
		prev_yaw = sweep_plane.rotation.y
	_port.remove_child(sweep)
	sweep.free()

	var diorama := TitleBackdrop.new()
	_port.add_child(diorama)
	_assert_rotors_and_hero_climb(diorama)
	_port.remove_child(diorama)
	diorama.free()

	var layout := TitleBackdrop.new()
	_port.add_child(layout)
	_assert_no_backdrop_overlaps(layout)
	_port.remove_child(layout)
	layout.free()


func _assert_rotors_and_hero_climb(backdrop: TitleBackdrop) -> void:
	var root := backdrop.diorama_root()
	var west_plane := root.get_node("AirportLandmarks/WestParkedPlane") as Node3D
	var rotor_l := west_plane.find_child("TP_Plane_04A_Rotor_L", true, false) as Node3D
	var rotor_r := west_plane.find_child("TP_Plane_04A_Rotor_R", true, false) as Node3D
	assert_object(rotor_l).is_not_null()
	assert_object(rotor_r).is_not_null()

	var init_lx := rotor_l.global_transform.basis.x.normalized()
	var init_rx := rotor_r.global_transform.basis.x.normalized()
	var moved_l := false
	var moved_r := false
	for _i in 6:
		backdrop.advance(0.07)
		for rotor: Node3D in [rotor_l, rotor_r]:
			var z_axis := rotor.global_transform.basis.z.normalized()
			var x_axis := rotor.global_transform.basis.x.normalized()
			assert_bool(absf(z_axis.dot(Vector3.UP)) > 0.99).is_true()
			assert_bool(absf(x_axis.y) < 0.05).is_true()
		if rotor_l.global_transform.basis.x.normalized().distance_to(init_lx) > 0.1:
			moved_l = true
		if rotor_r.global_transform.basis.x.normalized().distance_to(init_rx) > 0.1:
			moved_r = true
	assert_bool(moved_l).is_true()
	assert_bool(moved_r).is_true()

	var hero := root.get_node("AnimatedActors/HeroRunwayPlane") as Node3D
	var sky_plane := root.get_node("AnimatedActors/SkyPropPlane") as Node3D
	var sky_prop := sky_plane.find_child("TP_Plane_03A_Propeller", true, false) as Node3D
	var hero_fans: Array[Node3D] = []
	for fname: String in ["TP_Plane_06A_Fan_L", "TP_Plane_06A_Fan_M", "TP_Plane_06A_Fan_R"]:
		var fan := hero.find_child(fname, true, false) as Node3D
		assert_object(fan).is_not_null()
		hero_fans.append(fan)
	assert_object(sky_prop).is_not_null()
	var prop_init_x := sky_prop.basis.x.normalized()
	var fan_init_x: Array[Vector3] = []
	for fan in hero_fans:
		fan_init_x.append(fan.basis.x.normalized())
	var prop_moved := false
	var fans_moved := [false, false, false]
	for _i in 6:
		backdrop.advance(0.013)
		assert_bool(absf(sky_prop.basis.y.normalized().dot(Vector3.BACK)) > 0.99).is_true()
		if sky_prop.basis.x.normalized().distance_to(prop_init_x) > 0.1:
			prop_moved = true
		for fi in hero_fans.size():
			var fan := hero_fans[fi]
			assert_bool(absf(fan.basis.y.normalized().dot(Vector3.BACK)) > 0.99).is_true()
			if fan.basis.x.normalized().distance_to(fan_init_x[fi]) > 0.1:
				fans_moved[fi] = true
	assert_bool(prop_moved).is_true()
	for moved: bool in fans_moved:
		assert_bool(moved).is_true()

	var prev_pos := hero.position
	var prev_yaw := hero.rotation.y
	var saw_climb := false
	for _i in 265:
		backdrop.advance(0.1)
		var cycle_t := fposmod(
			backdrop.elapsed_time() + TitleBackdrop.HERO_START_OFFSET_S, TitleBackdrop.HERO_CYCLE_S
		)
		if cycle_t >= 11.5 and cycle_t < 18.0:
			saw_climb = true
			assert_float(hero.rotation.z).is_equal_approx(0.0, 0.001)
			assert_float(hero.rotation.y).is_equal_approx(PI * 0.5, 0.001)
			assert_float(hero.position.z).is_equal_approx(TitleBackdrop.RUNWAY_Z, 0.01)
		assert_bool(hero.position.distance_to(prev_pos) < 10.0).is_true()
		assert_bool(absf(angle_difference(prev_yaw, hero.rotation.y)) < 0.35).is_true()
		prev_pos = hero.position
		prev_yaw = hero.rotation.y
	assert_bool(saw_climb).is_true()


func _assert_no_backdrop_overlaps(backdrop: TitleBackdrop) -> void:
	var root := backdrop.diorama_root()
	var landmarks := root.get_node("AirportLandmarks") as Node3D
	var actors := root.get_node("AnimatedActors") as Node3D
	var landside := root.get_node("LandsideBoulevard") as Node3D

	var west_plane := landmarks.get_node("WestParkedPlane") as Node3D
	var east_plane := landmarks.get_node("EastParkedPlane") as Node3D
	var west_tug := west_plane.get_node("WestPushbackTug") as Node3D
	var west_cart := west_plane.get_node("WestBaggageCart") as Node3D
	var east_fuel := east_plane.get_node("EastFuelTruck") as Node3D
	var east_cart := east_plane.get_node("EastBaggageCart") as Node3D

	var west_plane_m := _meshes(west_plane, ["WestPushbackTug", "WestBaggageCart"])
	var east_plane_m := _meshes(east_plane, ["EastAirstairs", "EastFuelTruck", "EastBaggageCart"])
	var west_tug_m := _meshes(west_tug)
	var west_cart_m := _meshes(west_cart)
	var east_fuel_m := _meshes(east_fuel)
	var east_cart_m := _meshes(east_cart)

	assert_bool(_groups_overlap(west_tug_m, west_plane_m)).is_false()
	assert_bool(_groups_overlap(west_cart_m, west_plane_m)).is_false()
	assert_bool(_groups_overlap(west_tug_m, west_cart_m)).is_false()
	assert_bool(_groups_overlap(east_fuel_m, east_plane_m)).is_false()
	assert_bool(_groups_overlap(east_cart_m, east_plane_m)).is_false()
	assert_bool(_groups_overlap(east_cart_m, east_fuel_m)).is_false()
	var fuel_box := _union_aabb(east_fuel_m).grow(1.5)
	assert_bool(_box_hits_meshes(fuel_box, east_plane_m)).is_false()

	var terminal := landmarks.get_node("TerminalBuilding") as Node3D
	var tower := landmarks.get_node("ControlTower") as Node3D
	var radar := landmarks.get_node("RadarMast") as Node3D
	var windsock := landmarks.get_node("Windsock") as Node3D
	var west_hangar := landmarks.get_node("WestHangar") as Node3D
	var east_hangar := landmarks.get_node("EastHangar") as Node3D

	var landmark_groups: Array[Array] = [
		_meshes(terminal),
		_meshes(tower),
		_meshes(radar),
		_meshes(windsock),
		west_plane_m,
		east_plane_m,
	]
	for i in landmark_groups.size():
		for j in range(i + 1, landmark_groups.size()):
			assert_bool(_groups_overlap(landmark_groups[i], landmark_groups[j])).is_false()

	var west_hangar_m := _meshes(west_hangar)
	var east_hangar_m := _meshes(east_hangar)
	for child in landmarks.get_children():
		if child == west_hangar or child == east_hangar:
			continue
		var child_m := _meshes(child as Node3D)
		assert_bool(_groups_overlap(west_hangar_m, child_m)).is_false()
		assert_bool(_groups_overlap(east_hangar_m, child_m)).is_false()

	var rotor_l := west_plane.find_child("TP_Plane_04A_Rotor_L", true, false) as Node3D
	var rotor_r := west_plane.find_child("TP_Plane_04A_Rotor_R", true, false) as Node3D
	for _i in 8:
		backdrop.advance(0.05)
		for rotor: Node3D in [rotor_l, rotor_r]:
			for rm: Dictionary in _meshes(rotor):
				var grown := (rm["aabb"] as AABB).grow(1.5)
				assert_bool(_box_hits_meshes(grown, west_hangar_m)).is_false()

	var static_obstacles: Array = []
	for child in landmarks.get_children():
		static_obstacles.append_array(_meshes(child as Node3D))
	var runway_m := _meshes(root.get_node("RunwayMedium") as Node3D)
	var runway_lights_m := _meshes(root.get_node("RunwayLights") as Node3D)
	assert_bool(_groups_overlap(static_obstacles, runway_m)).is_false()
	assert_bool(_groups_overlap(static_obstacles, runway_lights_m)).is_false()
	for child in landside.get_children():
		var cname := String(child.name)
		if cname.begins_with("Boulevard") or cname.contains("Curb") or cname.contains("Crosswalk"):
			continue
		static_obstacles.append_array(_meshes(child as Node3D))

	var west_pickup := actors.get_node("WestApronPickup") as Node3D
	var east_truck := actors.get_node("EastServiceTruck") as Node3D
	var west_apron := Rect2(-74.0, -112.0, 40.0, 48.0)
	var east_apron := Rect2(34.0, -112.0, 40.0, 48.0)
	for _i in 65:
		backdrop.advance(0.3)
		var wp_m := _meshes(west_pickup)
		var et_m := _meshes(east_truck)
		var wp_box := _union_aabb(wp_m)
		var et_box := _union_aabb(et_m)
		var wp_xz := Rect2(wp_box.position.x, wp_box.position.z, wp_box.size.x, wp_box.size.z)
		var et_xz := Rect2(et_box.position.x, et_box.position.z, et_box.size.x, et_box.size.z)
		assert_bool(_groups_overlap(wp_m, static_obstacles)).is_false()
		assert_bool(_groups_overlap(et_m, static_obstacles)).is_false()
		assert_bool(west_apron.encloses(wp_xz)).is_true()
		assert_bool(east_apron.encloses(et_xz)).is_true()

	var cars: Array[Node3D] = []
	for i in 5:
		cars.append(actors.get_node("RoadVehicle_%d" % i) as Node3D)
	for _i in 120:
		backdrop.advance(0.5)
		for i in cars.size():
			var a_m := _meshes(cars[i])
			for j in range(i + 1, cars.size()):
				assert_bool(_groups_overlap(a_m, _meshes(cars[j]))).is_false()


static func _meshes(root: Node3D, exclude_names: Array[String] = []) -> Array:
	var out: Array = []
	if root == null or String(root.name) in exclude_names:
		return out
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur != root and String(cur.name) in exclude_names:
			continue
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null:
				(
					out
					. append(
						{
							"aabb": _world_aabb(mi.global_transform, mi.mesh.get_aabb()),
							"local_aabb": mi.mesh.get_aabb(),
							"xf": mi.global_transform,
							"faces": mi.mesh.get_faces(),
							"tri": mi.mesh.generate_triangle_mesh(),
						}
					)
				)
		for child in cur.get_children():
			stack.append(child)
	return out


static func _world_aabb(xf: Transform3D, local: AABB) -> AABB:
	var min_v := Vector3(INF, INF, INF)
	var max_v := Vector3(-INF, -INF, -INF)
	for ix in 2:
		for iy in 2:
			for iz in 2:
				var off := Vector3(
					local.size.x * float(ix), local.size.y * float(iy), local.size.z * float(iz)
				)
				var w := xf * (local.position + off)
				min_v = min_v.min(w)
				max_v = max_v.max(w)
	return AABB(min_v, max_v - min_v)


static func _groups_overlap(a_list: Array, b_list: Array) -> bool:
	for ma: Dictionary in a_list:
		for mb: Dictionary in b_list:
			if not (ma["aabb"] as AABB).intersects(mb["aabb"] as AABB):
				continue
			if _meshes_intersect(ma, mb):
				return true
	return false


static func _meshes_intersect(ma: Dictionary, mb: Dictionary) -> bool:
	var xfa: Transform3D = ma["xf"]
	var xfb: Transform3D = mb["xf"]
	var a_to_b := xfb.affine_inverse() * xfa
	var b_to_a := xfa.affine_inverse() * xfb
	return (
		_edges_hit_trimesh(ma["faces"], a_to_b, mb["tri"], mb["local_aabb"])
		or _edges_hit_trimesh(mb["faces"], b_to_a, ma["tri"], ma["local_aabb"])
	)


static func _edges_hit_trimesh(
	faces: PackedVector3Array, xform: Transform3D, tri: TriangleMesh, box: AABB
) -> bool:
	var n := faces.size()
	var i := 0
	while i + 2 < n:
		var p0 := xform * faces[i]
		var p1 := xform * faces[i + 1]
		var p2 := xform * faces[i + 2]
		var tri_box := AABB(p0, Vector3.ZERO).expand(p1).expand(p2)
		if tri_box.intersects(box):
			if (
				not tri.intersect_segment(p0, p1).is_empty()
				or not tri.intersect_segment(p1, p2).is_empty()
				or not tri.intersect_segment(p2, p0).is_empty()
			):
				return true
		i += 3
	return false


static func _union_aabb(mesh_list: Array) -> AABB:
	var u: AABB = mesh_list[0]["aabb"]
	for i in range(1, mesh_list.size()):
		u = u.merge(mesh_list[i]["aabb"] as AABB)
	return u


static func _box_hits_meshes(world_box: AABB, mesh_list: Array) -> bool:
	for m: Dictionary in mesh_list:
		if not world_box.intersects(m["aabb"] as AABB):
			continue
		var xf: Transform3D = m["xf"]
		var faces: PackedVector3Array = m["faces"]
		var i := 0
		while i + 2 < faces.size():
			var p0 := xf * faces[i]
			var p1 := xf * faces[i + 1]
			var p2 := xf * faces[i + 2]
			var tri_box := AABB(p0, Vector3.ZERO).expand(p1).expand(p2)
			if tri_box.intersects(world_box):
				return true
			i += 3
	return false
