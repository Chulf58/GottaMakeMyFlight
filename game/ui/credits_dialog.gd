class_name CreditsDialog
extends Control
## Two-tab modal dialog displaying game credits (CH PROJECTS, SICS Games,
## audio, fonts, Godot Engine) and live third-party licenses.

signal closed

const DIALOG_WIDTH := 660.0
const DIALOG_HEIGHT := 520.0
const VIEWPORT_MARGIN := 32.0
const TAB_CREDITS := "credits"
const TAB_LICENSES := "licenses"
const NUNITO_OFL_PATH := "res://ui/fonts/OFL.txt"
const NOTO_CJK_OFL_PATH := "res://ui/fonts/OFL-NotoCJK.txt"
const BODY_COLOR := Color(0.1, 0.13, 0.26, 1.0)
const BODY_FONT_SIZE := 14

var _dim := ColorRect.new()
var _panel := PanelContainer.new()
var _title := Label.new()
var _close_btn := Button.new()
var _credits_tab := Button.new()
var _licenses_tab := Button.new()
var _credits_scroll := ScrollContainer.new()
var _credits_box := VBoxContainer.new()
var _licenses_scroll := ScrollContainer.new()
var _licenses_box := VBoxContainer.new()
var _active_tab := TAB_CREDITS
var _licenses_built := false
var _credits_entries: Array[Dictionary] = []
var _licenses_entries: Array[Dictionary] = []


func _init() -> void:
	name = "CreditsDialog"
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	theme = BuildMenu.HUD_THEME
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_build()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_update_layout):
		vp.size_changed.connect(_update_layout)
	_update_layout()


func _exit_tree() -> void:
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_update_layout):
		vp.size_changed.disconnect(_update_layout)


func _input(event: InputEvent) -> void:
	if not is_open():
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var is_esc := (
		event.is_action_pressed("build_tool_none")
		or key.keycode == KEY_ESCAPE
		or key.physical_keycode == KEY_ESCAPE
	)
	if is_esc:
		close()
		get_viewport().set_input_as_handled()


func open() -> void:
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_update_layout()
	show_tab(_active_tab)


func close() -> void:
	if not visible:
		return
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	closed.emit()


func is_open() -> bool:
	return visible


func show_tab(tab_name: String) -> void:
	var normalized := tab_name.to_lower()
	_active_tab = TAB_LICENSES if normalized == TAB_LICENSES else TAB_CREDITS
	if _active_tab == TAB_LICENSES and not _licenses_built:
		_populate_licenses_tab()
	var on_credits := _active_tab == TAB_CREDITS
	_credits_scroll.visible = on_credits
	_licenses_scroll.visible = not on_credits
	_credits_scroll.scroll_vertical = 0
	_licenses_scroll.scroll_vertical = 0
	_sync_tab_buttons()


func active_tab() -> String:
	return _active_tab


func credits_text() -> String:
	return _join_entries(_credits_entries)


func licenses_text() -> String:
	_ensure_licenses_entries()
	return _join_entries(_licenses_entries)


func panel() -> PanelContainer:
	return _panel


func credits_tab_button() -> Button:
	return _credits_tab


func licenses_tab_button() -> Button:
	return _licenses_tab


func close_button() -> Button:
	return _close_btn


func _build() -> void:
	_dim.name = "Dim"
	_dim.color = IntroDialogue.DIM_COLOR
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)

	_panel.name = "CreditsPanel"
	_panel.theme = BuildMenu.HUD_THEME
	_panel.theme_type_variation = &"HudTopCard"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_panel)

	var margin := MarginContainer.new()
	margin.name = "ContentMargin"
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_panel.add_child(margin)

	var col := VBoxContainer.new()
	col.name = "Column"
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)

	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation", 8)
	col.add_child(header)

	_title.name = "Title"
	_title.text = tr("Credits & Licenses")
	_title.theme_type_variation = &"HudTitle"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_title)

	_close_btn.name = "Close"
	_close_btn.text = tr("Close")
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.theme_type_variation = &"HudButtonCompact"
	_close_btn.pressed.connect(close)
	header.add_child(_close_btn)

	var tabs := HBoxContainer.new()
	tabs.name = "Tabs"
	tabs.add_theme_constant_override("separation", 8)
	col.add_child(tabs)

	_credits_tab.name = "CreditsTab"
	_credits_tab.text = tr("Credits")
	_credits_tab.toggle_mode = true
	_credits_tab.focus_mode = Control.FOCUS_NONE
	_credits_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_credits_tab.pressed.connect(show_tab.bind(TAB_CREDITS))
	tabs.add_child(_credits_tab)

	_licenses_tab.name = "LicensesTab"
	_licenses_tab.text = tr("Licenses")
	_licenses_tab.toggle_mode = true
	_licenses_tab.focus_mode = Control.FOCUS_NONE
	_licenses_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_licenses_tab.pressed.connect(show_tab.bind(TAB_LICENSES))
	tabs.add_child(_licenses_tab)

	_credits_scroll.name = "CreditsScroll"
	_credits_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_credits_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_credits_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_credits_scroll)

	_credits_box.name = "CreditsCards"
	_credits_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_credits_box.add_theme_constant_override("separation", 8)
	_credits_scroll.add_child(_credits_box)

	_licenses_scroll.name = "LicensesScroll"
	_licenses_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_licenses_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_licenses_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_licenses_scroll.visible = false
	col.add_child(_licenses_scroll)

	_licenses_box.name = "LicensesCards"
	_licenses_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_licenses_box.add_theme_constant_override("separation", 8)
	_licenses_scroll.add_child(_licenses_box)

	_populate_credits_tab()
	_sync_tab_buttons()


func _populate_credits_tab() -> void:
	var ver := str(ProjectSettings.get_setting("application/config/version", "1.0.0"))
	if ver == "":
		ver = "1.0.0"
	var engine_ver := str(Engine.get_version_info().get("string", "4.7"))
	_credits_entries = [
		{
			"title": "Gotta Make My Flight",
			"body": "Version v%s" % ver,
		},
		{
			"title": "Studio",
			"body": "Created by CH PROJECTS (2026)",
		},
		{
			"title": "3D Art Assets",
			"body":
			(
				"Toon Series packs by SICS Games (Toon Planes Pack, Toon City, "
				+ "Toon City People, Toon Industries, Toon Farm Pack)\n"
				+ "Additional airport models by CH PROJECTS"
			),
		},
		{
			"title": "Audio & Music",
			"body": "Original soundtrack and sound effects by CH PROJECTS",
		},
		{
			"title": "Fonts",
			"body":
			(
				"Nunito (The Nunito Project Authors) — SIL Open Font License 1.1\n"
				+ "Noto Sans CJK (Adobe / Google) — SIL Open Font License 1.1"
			),
		},
		{
			"title": "Engine",
			"body": "Built with Godot Engine %s" % engine_ver,
		},
	]
	for entry in _credits_entries:
		_credits_box.add_child(_make_card(entry["title"], entry["body"], false))


func _ensure_licenses_entries() -> void:
	if not _licenses_entries.is_empty():
		return
	var godot_license := Engine.get_license_text().strip_edges()
	var components := _format_copyright_info()
	var nunito_ofl := _read_text_file(NUNITO_OFL_PATH)
	var noto_ofl := _read_text_file(NOTO_CJK_OFL_PATH)
	_licenses_entries = [
		{
			"title": "Godot Engine License",
			"body": godot_license,
		},
		{
			"title": "Godot Third-Party Components",
			"body": components,
		},
		{
			"title": "Nunito Font — SIL Open Font License 1.1",
			"body": nunito_ofl,
		},
		{
			"title": "Noto Sans CJK Fonts — SIL Open Font License 1.1",
			"body": noto_ofl,
		},
	]


func _populate_licenses_tab() -> void:
	_licenses_built = true
	_ensure_licenses_entries()
	for entry in _licenses_entries:
		_licenses_box.add_child(_make_card(entry["title"], entry["body"], true))


func _make_card(title_text: String, body_text: String, selectable: bool) -> PanelContainer:
	var card := PanelContainer.new()
	card.theme = BuildMenu.HUD_THEME
	card.theme_type_variation = &"HudSubCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)

	var heading := Label.new()
	heading.name = "CardTitle"
	heading.text = title_text
	heading.theme_type_variation = &"HudCardName"
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(heading)

	if selectable:
		var rich := RichTextLabel.new()
		rich.name = "CardBody"
		rich.bbcode_enabled = false
		rich.fit_content = true
		rich.scroll_active = false
		rich.selection_enabled = true
		rich.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rich.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rich.add_theme_color_override("default_color", BODY_COLOR)
		rich.add_theme_font_size_override("normal_font_size", BODY_FONT_SIZE)
		rich.text = body_text
		box.add_child(rich)
	else:
		var body := Label.new()
		body.name = "CardBody"
		body.text = body_text
		body.theme_type_variation = &"HudSmall"
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(body)
	return card


func _sync_tab_buttons() -> void:
	var on_credits := _active_tab == TAB_CREDITS
	_credits_tab.set_pressed_no_signal(on_credits)
	_licenses_tab.set_pressed_no_signal(not on_credits)
	_credits_tab.theme_type_variation = &"HudButtonTeal" if on_credits else &"HudButtonCompact"
	_licenses_tab.theme_type_variation = &"HudButtonCompact" if on_credits else &"HudButtonTeal"


func _update_layout() -> void:
	var vp := get_viewport()
	var vp_size := vp.get_visible_rect().size if vp != null else Vector2(1280.0, 720.0)
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return
	var max_w := maxf(320.0, vp_size.x - VIEWPORT_MARGIN)
	var max_h := maxf(240.0, vp_size.y - VIEWPORT_MARGIN)
	var target := Vector2(minf(DIALOG_WIDTH, max_w), minf(DIALOG_HEIGHT, max_h))
	_panel.custom_minimum_size = target
	_panel.size = target
	_panel.anchor_left = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -target.x * 0.5
	_panel.offset_top = -target.y * 0.5
	_panel.offset_right = target.x * 0.5
	_panel.offset_bottom = target.y * 0.5


static func _format_copyright_info() -> String:
	var blocks := PackedStringArray()
	for entry in Engine.get_copyright_info():
		var comp_name := str(entry.get("name", "")).strip_edges()
		if comp_name == "":
			continue
		var copyrights := PackedStringArray()
		var licenses := PackedStringArray()
		for part in entry.get("parts", []):
			for cr in part.get("copyright", []):
				var cr_text := str(cr).strip_edges()
				if cr_text != "" and not cr_text in copyrights:
					copyrights.append(cr_text)
			var lic_text := str(part.get("license", "")).strip_edges()
			if lic_text != "" and not lic_text in licenses:
				licenses.append(lic_text)
		var block := comp_name
		if not licenses.is_empty():
			block += " (%s)" % ", ".join(licenses)
		if not copyrights.is_empty():
			block += "\n  " + "\n  ".join(copyrights)
		blocks.append(block)
	return "\n\n".join(blocks)


static func _read_text_file(path: String) -> String:
	if not FileAccess.file_exists(path):
		push_error("CreditsDialog: missing license file %s" % path)
		return ""
	return FileAccess.get_file_as_string(path).strip_edges()


static func _join_entries(entries: Array[Dictionary]) -> String:
	var parts := PackedStringArray()
	for entry in entries:
		parts.append("%s\n%s" % [entry["title"], entry["body"]])
	return "\n\n".join(parts)
