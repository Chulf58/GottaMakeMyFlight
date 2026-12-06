# gdlint:disable = max-public-methods
class_name GameMenu
extends Node
## The game menu (decision daily-incidents-technical-design-incidentdirector-
## shared-clo): Esc outside build mode opens it with the clock held. It holds
## Resume, Save, Load and Settings, whose one switch turns the daily incidents
## on or off for this game (the flag is saved with the game, in
## IncidentDirector). Esc again, or Resume, closes it. Save and Load came with
## the title screen (decision title-menu-with-continue-new-airport-load-and-
## quit-autosave): Save writes the manual save, the F5 file; Load opens a page
## listing the saves (SaveList) and loads the one picked through
## SaveGame.load_from_file. A load that goes through closes the menu (the load
## drops every hold); a refused one keeps it open with the reason in the status
## line under the pages, where Save also reports.
##
## Esc belongs to build mode first (decision build-mode-pauses-the-game-while-a-
## build-tray-is-open-closin): while a tray or the Staff card is open, a tool is
## picked, a template paste or room move is running, or the room panel is up,
## the menu leaves the key alone and BuildMode, which handles Esc later in the
## same input pass, closes the tray as before. The Offers sheet and the runway card
## sit later in the tree and take their own Esc ahead of this node.
##
## The menu takes the clock's exclusive turn (clock.holds.take_turn) like the
## Offers sheet and the major incident panel: it shows at once when nobody has
## the turn, and otherwise when the dialog ahead of it closes, the clock held
## meanwhile. A major incident that arrives while the menu is open waits behind
## it the same way. Its hold does not give way to the player.
##
## The same node asks the new-game question: ask_incidents() puts the terminal
## manager's offer dialogue (IntroDialogue in offer mode) up on its own turn,
## and Accept or Decline sets the flag. PassengerHud asks it as the intro
## welcome page closes.

## The menu or the question opened or closed. PassengerHud holds the camera
## still meanwhile.
signal dialog_changed(open: bool)

enum ExitTarget { NONE, MAIN_MENU, QUIT_TO_DESKTOP }

## With the intro and the other dialogs, over the HUD.
const LAYER := 10
const MENU_SIZE := Vector2(520.0, 0.0)
const QUESTION_HEIGHT := 360.0
## The menu key's name, a placeholder in the Resume button and the question.
const ESC_KEY := "Esc"

@export var director: IncidentDirector
@export var clock: SimClock
@export var build_menu: BuildMenu
@export var build_mode: BuildMode
## Optional: a load ends an open menu or question. Without one the menu has no
## Save or Load.
@export var save_game: SaveGame
## Optional: the quit log (decision quit-point-log-d7-opt-in-local-event-log-
## file-only-off-by-de). With one, the Settings page holds its switch and the
## Open log folder button; without one it holds neither.
@export var quit_log: QuitLogRecorder
## Optional: the frame-hitch log (decision hitchlog-lag-spike-telemetry-ships-
## under-game-telemetry-defa). With one, the Settings page holds its switch
## beside Quit log.
@export var hitch_log: HitchLogRecorder
## Optional: the play camera whose angle preset the Settings selector drives.
## Falls back to sibling `../TycoonCamera` when left unset.
@export var camera: TycoonCamera
## Optional: the HUD's Hints controller for the Settings Reset hints button.
## Falls back to `../PassengerHud/Hints` when left unset.
@export var hints: Hints
## Optional: the DayNightCycle controller toggled by the Settings switch.
## Falls back to sibling `../DayNightCycle` when left unset.
@export var day_night_cycle: DayNightCycle
## Optional: the WeatherCycle controller toggled by the Settings switch.
## Falls back to sibling `../WeatherCycle` when left unset.
@export var weather_cycle: WeatherCycle
## Settings file used when persisting the Day/Night toggle without a wired
## DayNightCycle node (overridden in tests).
var day_night_settings_path := UserSettings.DEFAULT_PATH
## Settings file used when persisting the Weather toggle without a wired
## WeatherCycle node (overridden in tests).
var weather_settings_path := UserSettings.DEFAULT_PATH
## Opens a folder in the system's file browser; tests swap in a recorder.
var open_folder := Callable()
## Changes to a scene file; tests swap in a recorder. Defaults to the tree's
## change_scene_to_file.
var change_scene := Callable()
## Quits the game; tests swap in a recorder.
var quit_game := Callable()
## Opens an external URL; tests swap in a recorder.
var open_url := Callable()
## Feedback URL shown by the Send Feedback button; hidden when empty.
var feedback_url: String = DemoMode.FEEDBACK_URL
## Optional: called by an Esc the menu would open on; true means it closed a card
## (a selected built item or a followed passenger or vehicle) and took the key.
## PassengerHud sets it, so the first Esc closes the card and the next opens the menu.
var esc_closes: Callable
## The Audio controls card on the Settings view, or null while the menu is closed.
var audio_card: AudioSettingsCard
var language_picker: LanguagePicker
var exit_confirm_page: Control
var camera_angle_picker: HBoxContainer
var camera_angle_option: OptionButton
var day_night_switch: CheckButton
var weather_switch: CheckButton

var _layer: CanvasLayer
var _question_layer: CanvasLayer
var _question: IntroDialogue
## The menu's hold on the clock, from asking for the turn until it closes.
var _hold := ClockHolds.NONE
var _question_hold := ClockHolds.NONE
var _shown := false
var _exit_target := ExitTarget.NONE
var _main_page: Control
var _settings_page: Control
var _load_page: Control
var _save_list: SaveList
var _status: Label
var _status_spec := {}
var _incidents_switch: CheckButton
var _reset_hints_btn: Button
var _credits_btn: Button
var _credits_dialog: CreditsDialog
var _camera_angle_label: Label
var _quit_log_switch: CheckButton
var _quit_log_note: Label
var _hitch_log_switch: CheckButton
var _hitch_log_note: Label
var _open_log_btn: Button
var _settings_back: Button
var _load_back: Button
var _send_feedback_btn: Button
var _main_menu_btn: Button
var _quit_to_desktop_btn: Button
var _exit_confirm_body: Label
var _save_and_exit_btn: Button
var _exit_without_saving_btn: Button
var _exit_cancel_btn: Button
var _version: Label


func _ready() -> void:
	name = "GameMenu"
	if not open_folder.is_valid():
		open_folder = OS.shell_open
	if not change_scene.is_valid():
		change_scene = get_tree().change_scene_to_file
	if not quit_game.is_valid():
		quit_game = get_tree().quit
	if not open_url.is_valid():
		open_url = func(url: String) -> void: OS.shell_open(url)
	if save_game != null:
		save_game.loaded.connect(_on_loaded)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_retranslate()


## A menu that leaves the tree while open must not leave the game paused (the
## holds also end a hold whose owner leaves).
func _exit_tree() -> void:
	_release(_hold)
	_hold = ClockHolds.NONE
	_release(_question_hold)
	_question_hold = ClockHolds.NONE


## Esc outside build mode opens the menu, unless a card is open: then it closes
## the card first. Esc with the menu up closes it.
func _input(event: InputEvent) -> void:
	if not _shown:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	get_viewport().set_input_as_handled()
	if event.is_action_pressed("build_tool_none"):
		if _credits_dialog != null and _credits_dialog.is_open():
			_credits_dialog.close()
		elif exit_confirm_page != null and exit_confirm_page.visible:
			_on_exit_cancel_pressed()
		else:
			close()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("build_tool_none"):
		return
	if _shown or _in_build_mode() or has_hold():
		return
	if esc_closes.is_valid() and esc_closes.call():
		get_viewport().set_input_as_handled()
		return
	if open():
		get_viewport().set_input_as_handled()


## True while the menu is up or waiting for its turn.
func has_hold() -> bool:
	return is_instance_valid(clock) and clock.holds.has(_hold)


func is_open() -> bool:
	return _shown


## True while the new-game question is up.
func is_question_open() -> bool:
	return _question != null


## Asks the clock for the turn and shows the menu on it. False when it is
## already up or waiting, or there is no clock to hold.
func open() -> bool:
	if has_hold() or not is_instance_valid(clock):
		return false
	_hold = clock.holds.take_turn(self, _show)
	return _hold != ClockHolds.NONE


## Closes the menu, or drops its place in line, and gives the clock back.
func close() -> void:
	var was_shown := _shown
	_free_layer()
	_release(_hold)
	_hold = ClockHolds.NONE
	if was_shown:
		dialog_changed.emit(false)


## Resume: the same as Esc.
func press_resume() -> void:
	close()


func press_settings() -> void:
	if not _shown:
		return
	_main_page.visible = false
	audio_card.visible = true
	language_picker.visible = true
	camera_angle_picker.visible = true
	day_night_switch.visible = true
	weather_switch.visible = true
	_sync_camera_angle_picker()
	_sync_day_night_switch()
	_sync_weather_switch()
	_settings_page.visible = true


func press_back() -> void:
	if not _shown:
		return
	_set_status("")
	_exit_target = ExitTarget.NONE
	if _credits_dialog != null:
		_credits_dialog.close()
	audio_card.visible = false
	language_picker.visible = false
	camera_angle_picker.visible = false
	day_night_switch.visible = false
	weather_switch.visible = false
	_settings_page.visible = false
	_load_page.visible = false
	exit_confirm_page.visible = false
	_main_page.visible = true


## Save: the manual save (SaveGame.quick_save_path), now or after the next tick
## when a save must wait; the status line says which.
func press_save() -> void:
	if not _shown or save_game == null:
		return
	save_game.request_save(save_game.quick_save_path)
	_set_status(save_game.message_text())
	load_button().disabled = SaveSlots.existing(_save_paths()).is_empty()


## Load: the page listing the saves that exist.
func press_load() -> void:
	if not _shown or save_game == null:
		return
	_save_list.fill(_save_paths(), save_game.quick_save_path)
	_main_page.visible = false
	_load_page.visible = true


## The status line under the pages, "" when it is empty or the menu is closed.
func status_text() -> String:
	return _status.text if _status != null else ""


## The Incidents switch, or null while the menu is closed.
func incidents_switch() -> CheckButton:
	return _incidents_switch


## The Reset hints button on the Settings page, or null while closed.
func reset_hints_button() -> Button:
	return _reset_hints_btn


func credits_button() -> Button:
	return _credits_btn


func credits_dialog() -> CreditsDialog:
	return _credits_dialog


## The version in Project Settings (application/config/version), "" when unset.
static func version_text() -> String:
	return str(ProjectSettings.get_setting("application/config/version", ""))


## The corner version label, or null while the menu is closed.
func version_label() -> Label:
	return _layer.get_node_or_null("Root/Version") if _layer != null else null


func resume_button() -> Button:
	return _main_page.get_node("Resume") if _main_page != null else null


func settings_button() -> Button:
	return _main_page.get_node("Settings") if _main_page != null else null


func save_button() -> Button:
	return _main_page.get_node_or_null("Save") if _main_page != null else null


func load_button() -> Button:
	return _main_page.get_node_or_null("Load") if _main_page != null else null


## The Load page's list, or null while the menu is closed.
func save_list() -> SaveList:
	return _save_list


## The new-game question, on its own turn: when nobody has it, at once, and
## otherwise when the dialog ahead of it (the intro, taken first) closes. False
## when it is already asked or there is nothing to set.
func ask_incidents() -> bool:
	if _question_hold != ClockHolds.NONE or director == null or not is_instance_valid(clock):
		return false
	_question_hold = clock.holds.take_turn(self, _show_question)
	return _question_hold != ClockHolds.NONE


## The open question, or null.
func question() -> IntroDialogue:
	return _question


func _in_build_mode() -> bool:
	if build_menu != null:
		if (
			build_menu.is_tray_open()
			or build_menu.staff_open
			or build_menu.build_session.active
			or build_menu.room_panel().visible
		):
			return true
	return build_mode != null and BuiltSelection.clicks_taken(build_mode)


func _show() -> void:
	_shown = true
	_layer = CanvasLayer.new()
	_layer.name = "GameMenuLayer"
	_layer.layer = LAYER
	var root := Control.new()
	root.name = "Root"
	root.theme = BuildMenu.HUD_THEME
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(root)
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = IntroDialogue.DIM_COLOR
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = MENU_SIZE
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(panel)
	_version = _version_label()
	root.add_child(_version)
	var pages := VBoxContainer.new()
	pages.add_theme_constant_override("separation", 12)
	panel.add_child(pages)
	_main_page = _page("MainPage", tr("Game menu"))
	pages.add_child(_main_page)
	_button(_main_page, "Resume", tr("Resume ({key})").format({"key": ESC_KEY}), press_resume)
	if save_game != null:
		_button(_main_page, "Save", tr("Save", "menu"), press_save)
		_button(_main_page, "Load", tr("Load", "menu"), press_load)
		load_button().disabled = SaveSlots.existing(_save_paths()).is_empty()
	_button(_main_page, "Settings", tr("Settings"), press_settings)
	_send_feedback_btn = _button(
		_main_page, "SendFeedback", tr("Send Feedback"), _on_feedback_pressed
	)
	_send_feedback_btn.visible = not feedback_url.is_empty()
	_main_menu_btn = _button(_main_page, "MainMenu", tr("Main Menu", "menu"), _on_main_menu_pressed)
	_quit_to_desktop_btn = _button(
		_main_page, "QuitToDesktop", tr("Quit to Desktop", "menu"), _on_quit_to_desktop_pressed
	)
	audio_card = AudioSettingsCard.new()
	audio_card.name = "AudioSettings"
	audio_card.visible = false
	pages.add_child(audio_card)
	language_picker = LanguagePicker.new()
	language_picker.name = "LanguagePicker"
	language_picker.visible = false
	pages.add_child(language_picker)
	_build_camera_angle_picker(pages)
	_build_day_night_switch(pages)
	_build_weather_switch(pages)
	_settings_page = _page("SettingsPage", tr("Settings"))
	_settings_page.visible = false
	pages.add_child(_settings_page)
	_incidents_switch = CheckButton.new()
	_incidents_switch.name = "Incidents"
	_incidents_switch.text = tr("Incidents")
	_incidents_switch.focus_mode = Control.FOCUS_NONE
	_incidents_switch.button_pressed = director != null and director.is_enabled()
	_incidents_switch.toggled.connect(_on_incidents_toggled)
	_settings_page.add_child(_incidents_switch)
	_reset_hints_btn = _button(
		_settings_page, "ResetHints", tr("Reset hints"), _on_reset_hints_pressed
	)
	_credits_btn = _button(_settings_page, "Credits", "Credits", _on_credits_pressed)
	if quit_log != null:
		_add_quit_log_controls()
	if hitch_log != null:
		_add_hitch_log_controls()
	if quit_log != null or hitch_log != null:
		_open_log_btn = _button(
			_settings_page, "OpenLogFolder", tr("Open log folder"), _on_open_log_folder
		)
	_settings_back = _button(_settings_page, "Back", tr("Back"), press_back)
	_load_page = _page("LoadPage", tr("Load", "menu"))
	_load_page.visible = false
	pages.add_child(_load_page)
	_save_list = SaveList.new()
	_save_list.name = "SaveList"
	_save_list.chosen.connect(_on_save_chosen)
	_load_page.add_child(_save_list)
	_load_back = _button(_load_page, "Back", tr("Back"), press_back)
	exit_confirm_page = _page("ExitConfirmPage", "")
	exit_confirm_page.visible = false
	pages.add_child(exit_confirm_page)
	_exit_confirm_body = Label.new()
	_exit_confirm_body.name = "Body"
	_exit_confirm_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_exit_confirm_body.custom_minimum_size = Vector2(MENU_SIZE.x - 40.0, 0.0)
	exit_confirm_page.add_child(_exit_confirm_body)
	_save_and_exit_btn = _button(
		exit_confirm_page, "SaveAndExit", tr("Save & Exit", "menu"), _on_save_and_exit_pressed
	)
	_save_and_exit_btn.visible = save_game != null
	_exit_without_saving_btn = _button(
		exit_confirm_page,
		"ExitWithoutSaving",
		tr("Exit without Saving", "menu"),
		_on_exit_without_saving_pressed
	)
	_exit_cancel_btn = _button(
		exit_confirm_page, "Cancel", tr("Cancel", "menu"), _on_exit_cancel_pressed
	)
	_status = Label.new()
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.visible = false
	pages.add_child(_status)
	_credits_dialog = CreditsDialog.new()
	_credits_dialog.name = "CreditsDialog"
	root.add_child(_credits_dialog)
	add_child(_layer)
	QuitLog.note("game_menu_open")
	dialog_changed.emit(true)


## The quit log's switch and the one line saying what it records.
func _add_quit_log_controls() -> void:
	_quit_log_switch = CheckButton.new()
	_quit_log_switch.name = "QuitLog"
	_quit_log_switch.text = tr("Quit log")
	_quit_log_switch.focus_mode = Control.FOCUS_NONE
	_quit_log_switch.button_pressed = quit_log.is_enabled()
	_quit_log_switch.toggled.connect(_on_quit_log_toggled)
	_settings_page.add_child(_quit_log_switch)
	_quit_log_note = Label.new()
	_quit_log_note.name = "QuitLogNote"
	_quit_log_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quit_log_note.custom_minimum_size = Vector2(MENU_SIZE.x - 40.0, 0.0)
	_quit_log_note.text = tr(
		# gdlint:ignore = max-line-length
		"Records where you stop playing: the day, money, stars, builds, flights and alerts, never what you click or type. The file stays on this computer and nothing is sent."
	)
	_settings_page.add_child(_quit_log_note)


## The hitch log's switch and the one line saying what it records.
func _add_hitch_log_controls() -> void:
	_hitch_log_switch = CheckButton.new()
	_hitch_log_switch.name = "HitchLog"
	_hitch_log_switch.text = tr("Hitch log")
	_hitch_log_switch.focus_mode = Control.FOCUS_NONE
	_hitch_log_switch.button_pressed = hitch_log.is_enabled()
	_hitch_log_switch.toggled.connect(_on_hitch_log_toggled)
	_settings_page.add_child(_hitch_log_switch)
	_hitch_log_note = Label.new()
	_hitch_log_note.name = "HitchLogNote"
	_hitch_log_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hitch_log_note.custom_minimum_size = Vector2(MENU_SIZE.x - 40.0, 0.0)
	_hitch_log_note.text = tr(
		# gdlint:ignore = max-line-length
		"Records subsystem timings whenever a frame takes longer than 33 ms, never what you click or type. The file stays on this computer and nothing is sent."
	)
	_settings_page.add_child(_hitch_log_note)


func _on_quit_log_toggled(on: bool) -> void:
	if quit_log == null or quit_log.set_enabled(on):
		return
	# The file would not open: the switch goes back off and the line says why.
	var switch: CheckButton = _settings_page.get_node("QuitLog")
	switch.set_pressed_no_signal(false)
	_set_status_spec({"kind": &"quit_log_error", "args": {"path": quit_log.log_dir}})


func _on_hitch_log_toggled(on: bool) -> void:
	if hitch_log == null or hitch_log.set_enabled(on):
		return
	var switch: CheckButton = _settings_page.get_node("HitchLog")
	switch.set_pressed_no_signal(false)
	_set_status_spec({"kind": &"hitch_log_error", "args": {"path": hitch_log.log_dir}})


## Opens the telemetry log folder in the system's file browser, making it first
## so a player who has never switched a log on still gets a folder.
func _on_open_log_folder() -> void:
	var dir := ""
	if quit_log != null:
		dir = quit_log.log_dir
	elif hitch_log != null:
		dir = hitch_log.log_dir
	else:
		return
	var folder := QuitLog.folder(dir)
	DirAccess.make_dir_recursive_absolute(folder)
	var err: Variant = open_folder.call(folder)
	if err is int and err != OK:
		_set_status_spec({"kind": &"log_folder_error", "args": {"path": folder}})


## The game's version in the bottom-right corner, small, read from the project
## setting the exported .exe and the quit log use too.
func _version_label() -> Label:
	var label := Label.new()
	label.name = "Version"
	label.text = tr("v{version}").format({"version": version_text()})
	label.theme_type_variation = &"HudHint"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.set_anchors_and_offsets_preset(
		Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 12
	)
	label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	return label


func _page(page_name: String, title: String) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.name = page_name
	var label := Label.new()
	label.name = "Title"
	label.text = title
	label.theme_type_variation = &"HudLarge"
	page.add_child(label)
	return page


func _button(page: Control, button_name: String, text: String, handler: Callable) -> Button:
	var button := Button.new()
	button.name = button_name
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(handler)
	page.add_child(button)
	return button


## The manual save first, then the autosaves.
func _save_paths() -> Array[String]:
	var paths: Array[String] = [save_game.quick_save_path]
	paths.append_array(SaveSlots.autosave_paths())
	return paths


## A pick from the Load page. A load that goes through closes the menu through
## _on_loaded; a refused one leaves it open and shows why.
func _on_save_chosen(path: String) -> void:
	if not save_game.load_from_file(path):
		_set_status(save_game.message_text())


func _set_status(text: String) -> void:
	_status_spec = {} if text == "" else {"raw": text}
	_render_status()


func _set_status_spec(spec: Dictionary) -> void:
	_status_spec = spec
	_render_status()


func _render_status() -> void:
	if _status == null:
		return
	if _status_spec.is_empty():
		_status.text = ""
		_status.visible = false
		return
	var text := ""
	match _status_spec.get("kind", &""):
		&"quit_log_error":
			text = tr("Could not start the quit log in {path}").format(_status_spec.get("args", {}))
		&"hitch_log_error":
			text = tr("Could not start the hitch log in {path}").format(
				_status_spec.get("args", {})
			)
		&"log_folder_error":
			text = tr("Could not open the log folder: {path}").format(_status_spec.get("args", {}))
		&"save_refused":
			text = tr("Cannot save right now: {reason}").format(_status_spec.get("args", {}))
		&"save_failed":
			text = tr("Could not save the game.")
		_:
			if _status_spec.has("msgid"):
				var ctx := str(_status_spec.get("context", ""))
				var msgid := str(_status_spec["msgid"])
				text = tr(msgid, ctx) if ctx != "" else tr(msgid)
				var args: Dictionary = _status_spec.get("args", {})
				if not args.is_empty():
					text = text.format(args)
			else:
				text = str(_status_spec.get("raw", ""))
	_status.text = text
	_status.visible = text != ""


func _on_incidents_toggled(on: bool) -> void:
	if director != null:
		director.set_enabled(on)


func _resolve_hints() -> Hints:
	if is_instance_valid(hints):
		return hints
	var sibling := get_node_or_null("../PassengerHud/Hints") as Hints
	if sibling != null:
		hints = sibling
		return hints
	var tree := get_tree()
	if tree != null and tree.root != null:
		return tree.root.find_child("Hints", true, false) as Hints
	return null


func _on_reset_hints_pressed() -> void:
	var resolved := _resolve_hints()
	if resolved != null:
		resolved.reset_hints()
	else:
		HudFlagSetting.save_flag(HudFlagSetting.PATH, Hints.SETTING_KEY, true, Hints.WHO)
		for id in HintRules.IDS:
			HudFlagSetting.save_flag(HudFlagSetting.PATH, Hints.SEEN_PREFIX + id, false, Hints.WHO)


func _on_credits_pressed() -> void:
	if _credits_dialog != null:
		_credits_dialog.open()


func _on_feedback_pressed() -> void:
	if not feedback_url.is_empty() and open_url.is_valid():
		open_url.call(feedback_url)


func _on_main_menu_pressed() -> void:
	_open_exit_confirm(ExitTarget.MAIN_MENU)


func _on_quit_to_desktop_pressed() -> void:
	_open_exit_confirm(ExitTarget.QUIT_TO_DESKTOP)


func _on_exit_cancel_pressed() -> void:
	if not _shown:
		return
	_set_status("")
	_exit_target = ExitTarget.NONE
	exit_confirm_page.visible = false
	_main_page.visible = true


func _on_exit_without_saving_pressed() -> void:
	if not _shown or _exit_target == ExitTarget.NONE:
		return
	_perform_exit()


func _on_save_and_exit_pressed() -> void:
	if not _shown or _exit_target == ExitTarget.NONE or save_game == null:
		return
	var problem := save_game.save_problem()
	if problem != "":
		_set_status_spec({"kind": &"save_refused", "args": {"reason": problem}})
		return
	if not save_game.save_to_file(save_game.quick_save_path):
		var msg := save_game.message_text()
		if msg == "":
			_set_status_spec({"kind": &"save_failed"})
		else:
			_set_status(msg)
		return
	_perform_exit()


func _open_exit_confirm(target: ExitTarget) -> void:
	if not _shown:
		return
	_set_status("")
	_exit_target = target
	_update_exit_confirm_copy()
	_main_page.visible = false
	exit_confirm_page.visible = true


func _update_exit_confirm_copy() -> void:
	if exit_confirm_page == null:
		return
	var title := exit_confirm_page.get_node("Title") as Label
	if _exit_target == ExitTarget.MAIN_MENU:
		title.text = tr("Return to main menu?")
		_exit_confirm_body.text = tr("Unsaved progress will be lost.")
	elif _exit_target == ExitTarget.QUIT_TO_DESKTOP:
		title.text = tr("Quit to desktop?")
		_exit_confirm_body.text = tr("Unsaved progress will be lost.")
	else:
		title.text = ""
		_exit_confirm_body.text = ""


func _perform_exit() -> void:
	var target := _exit_target
	if quit_log != null:
		quit_log.stop(QuitLogRecorder.REASON_QUIT_MENU)
	if hitch_log != null:
		hitch_log.stop(HitchLogRecorder.REASON_QUIT_MENU)
	close()
	if target == ExitTarget.MAIN_MENU:
		if change_scene.is_valid():
			change_scene.call(GameBoot.TITLE_SCENE)
	elif target == ExitTarget.QUIT_TO_DESKTOP:
		if quit_game.is_valid():
			quit_game.call()


func _free_layer() -> void:
	_shown = false
	_exit_target = ExitTarget.NONE
	if is_instance_valid(camera) and camera.pitch_changed.is_connected(_on_camera_pitch_changed):
		camera.pitch_changed.disconnect(_on_camera_pitch_changed)
	var layer := _layer
	_layer = null
	_main_page = null
	audio_card = null
	language_picker = null
	exit_confirm_page = null
	camera_angle_picker = null
	camera_angle_option = null
	day_night_switch = null
	weather_switch = null
	_camera_angle_label = null
	_settings_page = null
	_load_page = null
	_save_list = null
	_status = null
	_status_spec = {}
	_incidents_switch = null
	_reset_hints_btn = null
	_credits_btn = null
	_credits_dialog = null
	_quit_log_switch = null
	_quit_log_note = null
	_hitch_log_switch = null
	_hitch_log_note = null
	_open_log_btn = null
	_settings_back = null
	_load_back = null
	_send_feedback_btn = null
	_main_menu_btn = null
	_quit_to_desktop_btn = null
	_exit_confirm_body = null
	_save_and_exit_btn = null
	_exit_without_saving_btn = null
	_exit_cancel_btn = null
	_version = null
	if is_instance_valid(layer) and not layer.is_queued_for_deletion():
		layer.queue_free()


func _build_camera_angle_picker(pages: Control) -> void:
	camera_angle_picker = HBoxContainer.new()
	camera_angle_picker.name = "CameraAnglePicker"
	camera_angle_picker.visible = false
	camera_angle_picker.add_theme_constant_override("separation", 10)
	_camera_angle_label = Label.new()
	_camera_angle_label.name = "Label"
	_camera_angle_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	camera_angle_picker.add_child(_camera_angle_label)
	camera_angle_option = OptionButton.new()
	camera_angle_option.name = "Option"
	camera_angle_option.focus_mode = Control.FOCUS_NONE
	camera_angle_option.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	camera_angle_option.get_popup().auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	camera_angle_option.custom_minimum_size = Vector2(LanguagePicker.OPTION_MIN_WIDTH, 0.0)
	camera_angle_option.item_selected.connect(_on_camera_angle_selected)
	camera_angle_picker.add_child(camera_angle_option)
	pages.add_child(camera_angle_picker)
	var cam := _resolve_camera()
	if cam != null and not cam.pitch_changed.is_connected(_on_camera_pitch_changed):
		cam.pitch_changed.connect(_on_camera_pitch_changed)
	_sync_camera_angle_picker()


func _resolve_camera() -> TycoonCamera:
	if is_instance_valid(camera):
		return camera
	var sibling := get_node_or_null("../TycoonCamera") as TycoonCamera
	if sibling != null:
		camera = sibling
	return camera


func _sync_camera_angle_picker() -> void:
	if camera_angle_option == null:
		return
	var cam := _resolve_camera()
	_camera_angle_label.text = tr("Camera angle")
	camera_angle_option.clear()
	camera_angle_option.add_item(tr("Low (38°)"), TycoonCamera.AngleStep.LOW)
	camera_angle_option.add_item(tr("Medium (54°)"), TycoonCamera.AngleStep.MEDIUM)
	camera_angle_option.add_item(tr("Top-Down (70°)"), TycoonCamera.AngleStep.TOP_DOWN)
	camera_angle_option.disabled = cam == null
	if cam == null:
		camera_angle_option.select(TycoonCamera.AngleStep.TOP_DOWN)
		return
	if cam.is_custom_pitch():
		var rounded := int(round(cam.pitch_degrees()))
		camera_angle_option.add_item(tr("Custom ({angle}°)").format({"angle": rounded}), 3)
		camera_angle_option.select(3)
	else:
		camera_angle_option.select(cam.angle_step)


func _on_camera_angle_selected(index: int) -> void:
	var cam := _resolve_camera()
	if cam == null or index < 0 or index >= TycoonCamera.STEP_PITCH_DEGREES.size():
		return
	cam.set_angle_step(index)
	_sync_camera_angle_picker()


func _on_camera_pitch_changed(_degrees: float) -> void:
	if _shown:
		_sync_camera_angle_picker()


func _build_day_night_switch(pages: Control) -> void:
	day_night_switch = CheckButton.new()
	day_night_switch.name = "DayNightCycle"
	day_night_switch.text = tr("Day/Night cycle")
	day_night_switch.focus_mode = Control.FOCUS_NONE
	day_night_switch.visible = false
	day_night_switch.toggled.connect(_on_day_night_toggled)
	pages.add_child(day_night_switch)
	_sync_day_night_switch()


func _resolve_day_night_cycle() -> DayNightCycle:
	if is_instance_valid(day_night_cycle):
		return day_night_cycle
	var sibling := get_node_or_null("../DayNightCycle") as DayNightCycle
	if sibling != null:
		day_night_cycle = sibling
	return day_night_cycle


func _sync_day_night_switch() -> void:
	if day_night_switch == null:
		return
	var cycle := _resolve_day_night_cycle()
	var on := (
		cycle.is_enabled()
		if cycle != null
		else UserSettings.day_night_enabled(day_night_settings_path)
	)
	day_night_switch.set_pressed_no_signal(on)


func _on_day_night_toggled(on: bool) -> void:
	var cycle := _resolve_day_night_cycle()
	if cycle != null:
		cycle.set_enabled(on)
	else:
		UserSettings.set_day_night_enabled(on, day_night_settings_path)


func _build_weather_switch(pages: Control) -> void:
	weather_switch = CheckButton.new()
	weather_switch.name = "Weather"
	weather_switch.text = tr("Weather")
	weather_switch.focus_mode = Control.FOCUS_NONE
	weather_switch.visible = false
	weather_switch.toggled.connect(_on_weather_toggled)
	pages.add_child(weather_switch)
	_sync_weather_switch()


func _resolve_weather_cycle() -> WeatherCycle:
	if is_instance_valid(weather_cycle):
		return weather_cycle
	var sibling := get_node_or_null("../WeatherCycle") as WeatherCycle
	if sibling != null:
		weather_cycle = sibling
	return weather_cycle


func _sync_weather_switch() -> void:
	if weather_switch == null:
		return
	var weather := _resolve_weather_cycle()
	var on := (
		weather.is_visuals_enabled()
		if weather != null
		else UserSettings.weather_enabled(weather_settings_path)
	)
	weather_switch.set_pressed_no_signal(on)


func _on_weather_toggled(on: bool) -> void:
	var weather := _resolve_weather_cycle()
	if weather != null:
		weather.set_visuals_enabled(on)
	else:
		UserSettings.set_weather_enabled(on, weather_settings_path)


func _retranslate() -> void:
	if not _shown or not is_instance_valid(_layer):
		return
	(_main_page.get_node("Title") as Label).text = tr("Game menu")
	resume_button().text = tr("Resume ({key})").format({"key": ESC_KEY})
	if save_game != null:
		save_button().text = tr("Save", "menu")
		load_button().text = tr("Load", "menu")
		if _save_list != null:
			_save_list.fill(_save_paths(), save_game.quick_save_path)
	settings_button().text = tr("Settings")
	if _send_feedback_btn != null:
		_send_feedback_btn.text = tr("Send Feedback")
	if _main_menu_btn != null:
		_main_menu_btn.text = tr("Main Menu", "menu")
	if _quit_to_desktop_btn != null:
		_quit_to_desktop_btn.text = tr("Quit to Desktop", "menu")
	if exit_confirm_page != null:
		_update_exit_confirm_copy()
		if _save_and_exit_btn != null:
			_save_and_exit_btn.text = tr("Save & Exit", "menu")
		if _exit_without_saving_btn != null:
			_exit_without_saving_btn.text = tr("Exit without Saving", "menu")
		if _exit_cancel_btn != null:
			_exit_cancel_btn.text = tr("Cancel", "menu")
	(_settings_page.get_node("Title") as Label).text = tr("Settings")
	_sync_camera_angle_picker()
	if day_night_switch != null:
		day_night_switch.text = tr("Day/Night cycle")
	if weather_switch != null:
		weather_switch.text = tr("Weather")
	_incidents_switch.text = tr("Incidents")
	if _reset_hints_btn != null:
		_reset_hints_btn.text = tr("Reset hints")
	if _quit_log_switch != null:
		_quit_log_switch.text = tr("Quit log")
	if _quit_log_note != null:
		_quit_log_note.text = tr(
			# gdlint:ignore = max-line-length
			"Records where you stop playing: the day, money, stars, builds, flights and alerts, never what you click or type. The file stays on this computer and nothing is sent."
		)
	if _hitch_log_switch != null:
		_hitch_log_switch.text = tr("Hitch log")
	if _hitch_log_note != null:
		_hitch_log_note.text = tr(
			# gdlint:ignore = max-line-length
			"Records subsystem timings whenever a frame takes longer than 33 ms, never what you click or type. The file stays on this computer and nothing is sent."
		)
	if _open_log_btn != null:
		_open_log_btn.text = tr("Open log folder")
	if _settings_back != null:
		_settings_back.text = tr("Back")
	(_load_page.get_node("Title") as Label).text = tr("Load", "menu")
	if _load_back != null:
		_load_back.text = tr("Back")
	if _version != null:
		_version.text = tr("v{version}").format({"version": version_text()})
	_render_status()


func _show_question() -> void:
	_question_layer = CanvasLayer.new()
	_question_layer.name = "IncidentQuestionLayer"
	_question_layer.layer = LAYER
	_question = IntroDialogue.new(tr("Daily incidents"), _question_body(), QUESTION_HEIGHT, true)
	_question_layer.add_child(_question)
	add_child(_question_layer)
	_question.chosen.connect(_on_chosen)
	var close_question := _close_question.bind(_question_layer)
	_question.dismissed.connect(close_question)
	_question.tree_exiting.connect(close_question)
	_question_layer.tree_exiting.connect(close_question)
	dialog_changed.emit(true)


## The question's four paragraphs, each one msgid, joined by line breaks.
func _question_body() -> String:
	var ask := tr(
		# gdlint:ignore = max-line-length
		"Now that the airport is open, some days bring trouble: a spill on the floor, an inspector, a holiday rush. Shall I send those your way?"
	)
	var choice := tr(
		# gdlint:ignore = max-line-length
		"Accept turns daily incidents on, Decline leaves them off. You can change this any time: press {key}, then Settings."
	)
	var hold := tr("The clock stays paused until you choose.")
	return "\n".join(PackedStringArray([ask, choice.format({"key": ESC_KEY}), hold]))


func _on_chosen(accepted: bool) -> void:
	director.set_enabled(accepted)


func _close_question(layer: CanvasLayer) -> void:
	if _question == null or layer != _question_layer:
		return
	_free_question()
	var token := _question_hold
	_question_hold = ClockHolds.NONE
	_release(token)
	dialog_changed.emit(false)


func _free_question() -> void:
	var layer := _question_layer
	_question_layer = null
	_question = null
	if is_instance_valid(layer) and not layer.is_queued_for_deletion():
		layer.queue_free()


## A load replaced the world and dropped every hold: the menu and the question
## end without setting anything.
func _on_loaded(ok: bool) -> void:
	if not ok:
		return
	var had_question := _question != null
	_free_question()
	_question_hold = ClockHolds.NONE
	if had_question:
		dialog_changed.emit(false)
	close()


func _release(token: int) -> void:
	if is_instance_valid(clock):
		clock.holds.release(token)
