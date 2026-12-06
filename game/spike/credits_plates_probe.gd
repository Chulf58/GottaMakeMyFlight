extends SceneTree
## Windowed Vulkan probe capturing 3 plates of TitleScreen + CreditsDialog:
##   01_title_bar_with_credits.png
##   02_credits_tab.png
##   03_licenses_tab.png

const TITLE_SCENE := "res://main/title.tscn"

var _title: TitleScreen
var _out_dir := ""
var _step := 0
var _settle := 0
var _failed := false


func _initialize() -> void:
	_out_dir = ProjectSettings.globalize_path("res://../tools/blender/out/credits_plates")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr(6)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	var scene := load(TITLE_SCENE) as PackedScene
	if scene == null:
		_fail("could not load %s" % TITLE_SCENE)
		return
	_title = scene.instantiate() as TitleScreen
	if _title == null:
		_fail("root is not TitleScreen")
		return
	_title.change_scene = func(_s: String) -> Error: return OK
	_title.quit_game = func() -> void: pass
	get_root().add_child(_title)


func _process(_delta: float) -> bool:
	if _failed:
		return true
	if _settle > 0:
		_settle -= 1
		return false
	return _advance_step()


func _advance_step() -> bool:
	var finished := false
	match _step:
		0:
			_settle = 4
			_step = 1
		1:
			if not _check_title_bar():
				finished = true
			else:
				_save_plate("01_title_bar_with_credits.png")
				_title.button("Credits").pressed.emit()
				_settle = 3
				_step = 2
		2:
			if not _check_dialog("credits", _title.credits_dialog.credits_text()):
				finished = true
			else:
				_save_plate("02_credits_tab.png")
				_title.credits_dialog.licenses_tab_button().pressed.emit()
				_settle = 3
				_step = 3
		3:
			if _check_dialog("licenses", _title.credits_dialog.licenses_text()):
				_save_plate("03_licenses_tab.png")
				print("PROBE_OK out_dir=%s" % _out_dir)
			finished = true
	return finished


func _check_title_bar() -> bool:
	var vp_rect := get_root().get_visible_rect()
	var bar_panel := _title.audio_bar_panel()
	var bar_rect := bar_panel.get_global_rect()
	var audio_rect := _title.button("Audio").get_global_rect()
	var credits_rect := _title.button("Credits").get_global_rect()
	var picker_rect := _title.language_picker.get_global_rect()
	print(
		(
			"TITLE_BAR vp=%s bar=%s audio=%s credits=%s picker=%s"
			% [vp_rect, bar_rect, audio_rect, credits_rect, picker_rect]
		)
	)
	if not vp_rect.encloses(bar_rect):
		_fail("AudioBarPanel out of viewport")
		return false
	if not bar_rect.encloses(audio_rect) or not bar_rect.encloses(credits_rect):
		_fail("Audio or Credits outside AudioBarPanel")
		return false
	if not bar_rect.encloses(picker_rect):
		_fail("LanguagePicker outside AudioBarPanel")
		return false
	if audio_rect.intersects(credits_rect) or credits_rect.intersects(picker_rect):
		_fail("AudioBarPanel items overlap")
		return false
	return true


func _check_dialog(expected_tab: String, body_text: String) -> bool:
	var dlg := _title.credits_dialog
	if dlg == null or not dlg.is_open():
		_fail("CreditsDialog not open for tab %s" % expected_tab)
		return false
	if dlg.active_tab() != expected_tab:
		_fail("expected tab %s got %s" % [expected_tab, dlg.active_tab()])
		return false
	if body_text.strip_edges() == "":
		_fail("empty text on tab %s" % expected_tab)
		return false
	var vp_rect := get_root().get_visible_rect()
	var panel_rect := dlg.panel().get_global_rect()
	print(
		(
			"DIALOG tab=%s vp=%s panel=%s text_len=%d"
			% [expected_tab, vp_rect, panel_rect, body_text.length()]
		)
	)
	if panel_rect.size.x <= 0.0 or panel_rect.size.y <= 0.0:
		_fail("CreditsDialog panel has zero size")
		return false
	if not vp_rect.encloses(panel_rect):
		_fail("CreditsDialog panel %s exceeds viewport %s" % [panel_rect, vp_rect])
		return false
	return true


func _save_plate(filename: String) -> void:
	var path := _out_dir.path_join(filename)
	var img := get_root().get_texture().get_image()
	var err := img.save_png(path)
	if err != OK:
		_fail("failed saving %s (err=%d)" % [path, err])
		return
	print("SAVED %s (%dx%d)" % [path, img.get_width(), img.get_height()])


func _fail(reason: String) -> void:
	_failed = true
	printerr("PROBE_INVALID: %s" % reason)
	quit(1)
