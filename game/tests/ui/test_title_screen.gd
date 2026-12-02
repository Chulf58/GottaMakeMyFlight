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
