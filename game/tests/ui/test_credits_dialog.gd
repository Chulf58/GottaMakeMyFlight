class_name TestCreditsDialog
extends GdUnitTestSuite
## Unit and integration tests for CreditsDialog, TitleScreen and GameMenu
## wiring, Esc closing order, export preset .txt inclusion, and shipped
## THIRD_PARTY_LICENSES.txt.

var _dir := SaveTestKit.run_dir("test_credits_dialog")
var _dir_before := ""


func before() -> void:
	_dir_before = SaveSlots.dir
	SaveSlots.dir = _dir
	DirAccess.make_dir_recursive_absolute(_dir)


func after() -> void:
	for path in SaveSlots.all_paths():
		DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(_dir)
	SaveSlots.dir = _dir_before


func _esc() -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.physical_keycode = KEY_ESCAPE
	event.pressed = true
	return event


func _card_body_text(cards_box: Control, index: int) -> String:
	var card := cards_box.get_child(index)
	var body := card.find_child("CardBody", true, false)
	if body is RichTextLabel:
		return (body as RichTextLabel).text
	if body is Label:
		return (body as Label).text
	return ""


func test_credits_tab_contents_and_lazy_licenses_tab() -> void:
	var port := auto_free(SubViewport.new()) as SubViewport
	port.size = Vector2i(1280, 720)
	add_child(port)

	var dialog := CreditsDialog.new()
	port.add_child(dialog)
	await get_tree().process_frame

	assert_bool(dialog.is_open()).is_false()
	assert_str(dialog.active_tab()).is_equal("credits")

	var licenses_cards := dialog.find_child("LicensesCards", true, false) as Control
	assert_object(licenses_cards).is_not_null()
	assert_int(licenses_cards.get_child_count()).is_equal(0)

	dialog.open()
	assert_bool(dialog.is_open()).is_true()
	assert_str(dialog.active_tab()).is_equal("credits")
	assert_int(licenses_cards.get_child_count()).is_equal(0)

	var ver := str(ProjectSettings.get_setting("application/config/version", "1.0.0"))
	var credits := dialog.credits_text()
	assert_str(credits).contains("CH PROJECTS")
	assert_str(credits).contains("SICS Games")
	assert_str(credits).contains("Godot")
	assert_str(credits).contains("Nunito")
	assert_str(credits).contains("Noto Sans CJK")
	assert_str(credits).contains("v" + ver)

	dialog.licenses_tab_button().pressed.emit()
	assert_str(dialog.active_tab()).is_equal("licenses")
	assert_int(licenses_cards.get_child_count()).is_equal(4)
	assert_bool(dialog.find_child("LicensesScroll", true, false).visible).is_true()
	assert_bool(dialog.find_child("CreditsScroll", true, false).visible).is_false()

	var godot_body := _card_body_text(licenses_cards, 0)
	var engine_license := Engine.get_license_text().strip_edges()
	assert_str(engine_license).is_not_empty()
	assert_str(godot_body).contains("Permission is hereby granted")
	assert_str(godot_body).contains(engine_license)

	var components_body := _card_body_text(licenses_cards, 1)
	assert_str(components_body).is_not_empty()
	assert_bool(Engine.get_copyright_info().size() > 0).is_true()
	assert_str(components_body).contains("FreeType")
	assert_str(components_body).contains("ENet")

	var nunito_body := _card_body_text(licenses_cards, 2)
	assert_str(nunito_body).contains("The Nunito Project Authors")
	assert_str(nunito_body).contains("SIL OPEN FONT LICENSE Version 1.1")

	var noto_body := _card_body_text(licenses_cards, 3)
	assert_str(noto_body).contains("This Font Software is licensed under the SIL Open Font License")
	assert_str(noto_body).contains("SIL OPEN FONT LICENSE Version 1.1")

	dialog.credits_tab_button().pressed.emit()
	assert_str(dialog.active_tab()).is_equal("credits")
	assert_bool(dialog.find_child("CreditsScroll", true, false).visible).is_true()
	assert_bool(dialog.find_child("LicensesScroll", true, false).visible).is_false()

	var closed_events: Array[bool] = []
	dialog.closed.connect(func() -> void: closed_events.append(true))
	dialog.close_button().pressed.emit()
	assert_bool(dialog.is_open()).is_false()
	assert_array(closed_events).is_equal([true])


func test_credits_dialog_clamps_to_small_viewport() -> void:
	var port := auto_free(SubViewport.new()) as SubViewport
	port.size = Vector2i(480, 360)
	add_child(port)

	var dialog := CreditsDialog.new()
	port.add_child(dialog)
	dialog.open()
	await get_tree().process_frame

	var vp_rect := Rect2(Vector2.ZERO, Vector2(port.size))
	var panel_rect := dialog.panel().get_global_rect()
	assert_bool(vp_rect.encloses(panel_rect)).is_true()
	assert_float(panel_rect.size.x).is_less_equal(
		float(port.size.x) - CreditsDialog.VIEWPORT_MARGIN
	)
	assert_float(panel_rect.size.y).is_less_equal(
		float(port.size.y) - CreditsDialog.VIEWPORT_MARGIN
	)


func test_title_screen_credits_button_hides_audio_card_and_closes_on_transitions_or_esc() -> void:
	var port := auto_free(SubViewport.new()) as SubViewport
	port.size = Vector2i(1280, 720)
	add_child(port)

	var title := TitleScreen.new()
	title.change_scene = func(_scene: String) -> Error: return OK
	title.quit_game = func() -> void: pass
	port.add_child(title)
	await get_tree().process_frame

	var main_names: Array[String] = []
	for child in title.main_page().get_children():
		if child.visible:
			main_names.append(child.name)
	assert_array(main_names).is_equal(["Continue", "NewAirport", "Load", "Quit"])

	var bar_panel := title.audio_bar_panel()
	var bar_rect := bar_panel.get_global_rect()
	var audio_rect := title.button("Audio").get_global_rect()
	var credits_rect := title.button("Credits").get_global_rect()
	var picker_rect := title.language_picker.get_global_rect()
	assert_bool(bar_rect.encloses(audio_rect)).is_true()
	assert_bool(bar_rect.encloses(credits_rect)).is_true()
	assert_bool(bar_rect.encloses(picker_rect)).is_true()
	assert_bool(audio_rect.intersects(credits_rect)).is_false()
	assert_bool(credits_rect.intersects(picker_rect)).is_false()

	title.button("Audio").pressed.emit()
	assert_bool(title.audio_card.visible).is_true()

	var closed_events: Array[bool] = []
	title.credits_dialog.closed.connect(func() -> void: closed_events.append(true))

	title.button("Credits").pressed.emit()
	assert_bool(title.audio_card.visible).is_false()
	assert_bool(title.credits_dialog.is_open()).is_true()

	port.push_input(_esc())
	assert_bool(title.credits_dialog.is_open()).is_false()
	assert_array(closed_events).is_equal([true])

	title.press_credits()
	assert_bool(title.credits_dialog.is_open()).is_true()
	title.press_audio()
	assert_bool(title.credits_dialog.is_open()).is_false()
	assert_bool(title.audio_card.visible).is_true()

	title.press_credits()
	assert_bool(title.credits_dialog.is_open()).is_true()
	title.press_new_airport()
	assert_bool(title.credits_dialog.is_open()).is_false()
	title.press_back()

	title.press_credits()
	assert_bool(title.credits_dialog.is_open()).is_true()
	title.press_load()
	assert_bool(title.credits_dialog.is_open()).is_false()


func test_game_menu_settings_credits_closes_dialog_first_on_esc_and_back() -> void:
	var kit := IncidentPanelKit.new()
	kit.build(self)
	auto_free(kit.port)
	var menu := GameMenu.new()
	menu.director = kit.director
	menu.clock = kit.clock
	menu.save_game = kit.save
	kit.port.add_child(menu)

	assert_bool(menu.open()).is_true()
	menu.settings_button().pressed.emit()
	assert_object(menu.credits_button()).is_not_null()
	assert_str(menu.credits_button().text).is_equal("Credits")

	menu.credits_button().pressed.emit()
	assert_object(menu.credits_dialog()).is_not_null()
	assert_bool(menu.credits_dialog().is_open()).is_true()
	assert_bool(menu.is_open()).is_true()
	assert_bool(kit.clock.holds.is_holding()).is_true()

	kit.port.push_input(_esc())
	assert_bool(menu.credits_dialog().is_open()).is_false()
	assert_bool(menu.is_open()).is_true()
	assert_bool(kit.clock.holds.is_holding()).is_true()

	menu.credits_button().pressed.emit()
	assert_bool(menu.credits_dialog().is_open()).is_true()
	menu.press_back()
	assert_bool(menu.credits_dialog().is_open()).is_false()
	assert_bool(menu.is_open()).is_true()

	kit.port.push_input(_esc())
	assert_bool(menu.is_open()).is_false()
	assert_bool(kit.clock.holds.is_holding()).is_false()


func test_repo_third_party_licenses_and_export_presets_include_ofl_texts() -> void:
	var path := ProjectSettings.globalize_path("res://../THIRD_PARTY_LICENSES.txt")
	assert_bool(FileAccess.file_exists(path)).is_true()
	var text := FileAccess.get_file_as_string(path)
	assert_str(text).contains("CH PROJECTS")
	assert_str(text).contains("Godot Engine")
	assert_str(text).contains("SIL OPEN FONT LICENSE")
	assert_str(text).contains("Nunito")
	assert_str(text).contains("SICS Games")

	var cfg := ConfigFile.new()
	assert_int(cfg.load("res://export_presets.cfg")).is_equal(OK)
	for sec in ["preset.0", "preset.1"]:
		var inc := str(cfg.get_value(sec, "include_filter", ""))
		assert_str(inc).contains("ui/fonts/OFL.txt")
		assert_str(inc).contains("ui/fonts/OFL-NotoCJK.txt")
