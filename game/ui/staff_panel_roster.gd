class_name StaffPanelRoster
extends VBoxContainer
## Direction A fixed-size StaffPanel interior: shared header (total staff,
## daily payroll, close), 6-role overview strip with uniform stripes and
## compact +/- actions, and a fixed-height 3-column (2-column narrow) tabbed
## member roster.

const CARD_W := 820.0
const CARD_H := 360.0
const STRIPE_H := 4.0
const ACTIVE_STRIPE_H := 6.0
const INACTIVE_STRIPE_ALPHA := 0.55
const HOVER_STRIPE_ALPHA := 0.85
const STRIP_SEPARATION := 4
const ROSTER_COLUMNS_WIDE := 3
const ROSTER_COLUMNS_NARROW := 2
const WIDE_COLUMNS_MIN_W := 680.0
const ROSTER_H_SEP := 6
const ROSTER_V_SEP := 5
const ACTIVE_BORDER_COLOR := Color(0.1, 0.13, 0.26, 1.0)
const INACTIVE_BORDER_COLOR := Color(0.1, 0.13, 0.26, 0.45)
const HOVER_BORDER_COLOR := Color(0.1, 0.13, 0.26, 0.78)
const ACTIVE_BG_COLOR := Color(0.99, 0.97, 0.92, 1.0)
const INACTIVE_BG_COLOR := Color(0.89, 0.86, 0.80, 1.0)
const HOVER_BG_COLOR := Color(0.94, 0.91, 0.85, 1.0)
const UNIFORM_COLORS := {
	StaffMember.Role.CHECKIN: Color(0.18, 0.30, 0.58),
	StaffMember.Role.SECURITY: Color(0.30, 0.56, 0.84),
	StaffMember.Role.GATE: Color(0.18, 0.64, 0.68),
	StaffMember.Role.SHOP: Color(0.62, 0.20, 0.30),
	StaffMember.Role.CLEANER: Color(0.82, 0.25, 0.22),
	StaffMember.Role.RAMP: Color(0.92, 0.42, 0.08),
}

var _panel: StaffPanel
var _header := HBoxContainer.new()
var _title := Label.new()
var _summary := Label.new()
var _close := Button.new()
var _tab_group := VBoxContainer.new()
var _strip := HBoxContainer.new()
var _roster_frame := PanelContainer.new()
var _role_chip := ColorRect.new()
var _role_sub := Label.new()
var _roster_scroll := ScrollContainer.new()
var _roster_stack := VBoxContainer.new()
var _empty_box := CenterContainer.new()
var _empty_label := Label.new()

var _role_cards: Dictionary = {}
var _stripes: Dictionary = {}
var _tab_buttons: Dictionary = {}
var _counts: Dictionary = {}
var _wages: Dictionary = {}
var _hire: Dictionary = {}
var _fire: Dictionary = {}
var _roster_grids: Dictionary = {}
var _hover_counts: Dictionary = {}
var _roster_columns := ROSTER_COLUMNS_WIDE
var _retired_nodes: Array[Node] = []


func _init(owner_panel: StaffPanel) -> void:
	_panel = owner_panel
	name = "StaffCardRoot"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 4)
	_build_header()
	_tab_group.name = "StaffTabGroup"
	_tab_group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_group.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tab_group.add_theme_constant_override("separation", 0)
	add_child(_tab_group)
	_build_strip()
	_build_roster()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_flush_retired()


func role_card(role: StaffMember.Role) -> Control:
	return _role_cards.get(role) as Control


func role_tab_button(role: StaffMember.Role) -> Button:
	return _tab_buttons.get(role) as Button


func hire_button(role: StaffMember.Role) -> Button:
	return _hire.get(role) as Button


func fire_button(role: StaffMember.Role) -> Button:
	return _fire.get(role) as Button


func close_button() -> Button:
	return _close


func header_summary_text() -> String:
	return _summary.text


func role_wage_text(role: StaffMember.Role) -> String:
	var lbl := _wages.get(role) as Label
	return lbl.text if lbl != null else ""


func role_coverage_text(role: StaffMember.Role) -> String:
	var lbl := _counts.get(role) as Label
	return lbl.text if lbl != null else ""


func roster_grid(role: StaffMember.Role) -> GridContainer:
	return _roster_grids.get(role) as GridContainer


func roster_columns() -> int:
	return _roster_columns


func update_columns(card_w: float) -> void:
	var wanted := ROSTER_COLUMNS_WIDE if card_w >= WIDE_COLUMNS_MIN_W else ROSTER_COLUMNS_NARROW
	if wanted == _roster_columns:
		return
	_roster_columns = wanted
	for role in StaffPanel.ROLES:
		var grid := _roster_grids.get(role) as GridContainer
		if grid != null:
			grid.columns = _roster_columns
	if _panel != null and _panel.staff != null:
		for role in StaffPanel.ROLES:
			_rebuild_role_roster(role)


func find_member_button(node_name: String) -> Button:
	for role in _roster_grids:
		var grid := _roster_grids[role] as Node
		var btn := grid.find_child(node_name, true, false) as Button
		if btn != null:
			return btn
	return null


func reset_scroll() -> void:
	_roster_scroll.scroll_vertical = 0


func sync_role_visibility(
	selected_role: StaffMember.Role, ramp_ok: bool, shop_ok: bool
) -> StaffMember.Role:
	for role in StaffPanel.ROLES:
		var card := _role_cards.get(role) as Control
		if card == null:
			continue
		if role == StaffMember.Role.RAMP:
			card.visible = ramp_ok
		elif role == StaffMember.Role.SHOP:
			card.visible = shop_ok
		else:
			card.visible = true
	var active := selected_role
	var active_card := _role_cards.get(active) as Control
	if active_card == null or not active_card.visible:
		active = StaffMember.Role.CHECKIN
		for role in StaffPanel.ROLES:
			var c := _role_cards.get(role) as Control
			if c != null and c.visible:
				active = role
				break
	_apply_tab_styles(active)
	return active


func refresh(selected_role: StaffMember.Role) -> void:
	if _panel.staff == null:
		return
	var total := 0
	var payroll := 0
	for role in StaffPanel.ROLES:
		var hired := _panel.staff.count(role)
		total += hired
		payroll += hired * PriceTable.wage_of(role)
	_summary.text = tr("{count} staff · Payroll: ${payroll}/day").format(
		{"count": total, "payroll": payroll}
	)
	for role in StaffPanel.ROLES:
		var counts_lbl := _counts[role] as Label
		counts_lbl.text = _coverage_text(role)
		var wage_lbl := _wages[role] as Label
		wage_lbl.text = tr("${wage}/day").format({"wage": PriceTable.wage_of(role)})
		(_fire[role] as Button).disabled = _panel.staying_count(role) == 0
		_rebuild_role_roster(role)
	_apply_tab_styles(selected_role)
	var role_str := _panel.role_title(selected_role)
	var summary_str := _panel.counts_text(selected_role)
	_role_sub.text = tr("{role} · {summary}").format({"role": role_str, "summary": summary_str})
	var selected_grid := _roster_grids.get(selected_role) as GridContainer
	var has_members := selected_grid != null and _member_card_count(selected_grid) > 0
	_empty_box.visible = not has_members


func refresh_member_details(selected_role: StaffMember.Role) -> void:
	if _panel.staff == null:
		return
	for role in StaffPanel.ROLES:
		_rebuild_role_roster(role)
	var selected_grid := _roster_grids.get(selected_role) as GridContainer
	_empty_box.visible = selected_grid == null or _member_card_count(selected_grid) == 0


func retranslate(selected_role: StaffMember.Role) -> void:
	_title.text = tr("Staff")
	_close.text = tr("×")
	_close.tooltip_text = tr("Close")
	_empty_label.text = tr("No staff hired for this role yet. Use + above to hire.")
	for role in StaffPanel.ROLES:
		var card_tip := _card_tooltip(role)
		if _role_cards.has(role):
			(_role_cards[role] as Control).tooltip_text = card_tip
		if _tab_buttons.has(role):
			var tab_btn := _tab_buttons[role] as Button
			tab_btn.text = _tab_role_name(role)
			tab_btn.tooltip_text = card_tip
		if _counts.has(role):
			(_counts[role] as Control).tooltip_text = card_tip
		if _hire.has(role):
			var hire_btn := _hire[role] as Button
			hire_btn.text = tr("+")
			hire_btn.tooltip_text = _panel.hire_tooltip(role)
		if _fire.has(role):
			var fire_btn := _fire[role] as Button
			fire_btn.text = tr("-")
			fire_btn.tooltip_text = tr("Fire one {role}").format({"role": _tab_role_name(role)})
	refresh(selected_role)


func _build_header() -> void:
	_header.name = "StaffHeader"
	_header.add_theme_constant_override("separation", 8)
	add_child(_header)
	_title.name = "StaffHeaderTitle"
	_title.text = tr("Staff")
	_title.theme_type_variation = &"HudTitle"
	_title.add_theme_font_size_override("font_size", HudLayout.TITLE)
	_header.add_child(_title)
	_summary.name = "StaffSummary"
	_summary.theme_type_variation = &"HudSmall"
	_summary.add_theme_font_size_override("font_size", HudLayout.CAPTION)
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary.autowrap_mode = TextServer.AUTOWRAP_OFF
	_summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_header.add_child(_summary)
	_close.name = "StaffCloseButton"
	_close.text = tr("×")
	_close.focus_mode = Control.FOCUS_NONE
	_close.theme_type_variation = &"HudButtonCompact"
	_close.tooltip_text = tr("Close")
	_close.pressed.connect(func() -> void: _panel.close_panel())
	_header.add_child(_close)


func _build_strip() -> void:
	_strip.name = "StaffOverviewStrip"
	_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_strip.add_theme_constant_override("separation", STRIP_SEPARATION)
	_tab_group.add_child(_strip)
	for role in StaffPanel.ROLES:
		var key: String = StaffPanel.ROLE_KEYS[role]
		var card_tip := _card_tooltip(role)
		var card := PanelContainer.new()
		card.name = "%sCard" % key
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.tooltip_text = card_tip
		card.gui_input.connect(func(ev: InputEvent) -> void: _on_card_gui_input(ev, role))
		card.mouse_entered.connect(func() -> void: _on_role_hover(role, true))
		card.mouse_exited.connect(func() -> void: _on_role_hover(role, false))
		_role_cards[role] = card
		_strip.add_child(card)

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 1)
		vbox.mouse_filter = Control.MOUSE_FILTER_PASS
		vbox.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.add_child(vbox)

		var stripe := ColorRect.new()
		stripe.name = "%sStripe" % key
		stripe.custom_minimum_size = Vector2(0.0, STRIPE_H)
		stripe.color = UNIFORM_COLORS.get(role, Color(0.3, 0.4, 0.6))
		stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_stripes[role] = stripe
		vbox.add_child(stripe)

		var tab := Button.new()
		tab.name = "Tab%s" % key
		tab.text = _tab_role_name(role)
		tab.focus_mode = Control.FOCUS_NONE
		tab.clip_text = true
		tab.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tab.tooltip_text = card_tip
		tab.add_theme_font_size_override("font_size", HudLayout.CAPTION)
		if BuildMenu.HUD_THEME != null:
			var bold_font := BuildMenu.HUD_THEME.get_font(&"font", &"HudCardName")
			if bold_font != null:
				tab.add_theme_font_override("font", bold_font)
		_style_tab_button(tab, false, false)
		tab.pressed.connect(func() -> void: _panel.select_role(role))
		tab.mouse_entered.connect(func() -> void: _on_role_hover(role, true))
		tab.mouse_exited.connect(func() -> void: _on_role_hover(role, false))
		_tab_buttons[role] = tab
		vbox.add_child(tab)

		var counts := Label.new()
		counts.name = "%sCounts" % key
		counts.theme_type_variation = &"HudSmall"
		counts.add_theme_font_size_override("font_size", HudLayout.FIT_STEP)
		counts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		counts.autowrap_mode = TextServer.AUTOWRAP_OFF
		counts.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		counts.mouse_filter = Control.MOUSE_FILTER_IGNORE
		counts.tooltip_text = card_tip
		_counts[role] = counts
		vbox.add_child(counts)

		var wage := Label.new()
		wage.name = "%sWage" % key
		wage.theme_type_variation = &"HudHint"
		wage.add_theme_font_size_override("font_size", HudLayout.FIT_STEP)
		wage.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		wage.autowrap_mode = TextServer.AUTOWRAP_OFF
		wage.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		wage.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_wages[role] = wage
		vbox.add_child(wage)

		var actions := HBoxContainer.new()
		actions.name = "%sActions" % key
		actions.add_theme_constant_override("separation", 4)
		actions.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		vbox.add_child(actions)

		var fire_btn := _compact_button(
			actions,
			"Fire%s" % key,
			tr("-"),
			&"HudButtonCoral",
			tr("Fire one {role}").format({"role": _tab_role_name(role)}),
			HudLayout.CAPTION,
			22.0,
			6.0,
			1.0,
		)
		fire_btn.pressed.connect(func() -> void: _panel.fire_role(role))
		_fire[role] = fire_btn

		var hire_btn := _compact_button(
			actions,
			"Hire%s" % key,
			tr("+"),
			&"HudButtonTeal",
			_panel.hire_tooltip(role),
			HudLayout.CAPTION,
			22.0,
			6.0,
			1.0,
		)
		hire_btn.pressed.connect(func() -> void: _panel.hire_role(role))
		_hire[role] = hire_btn


func _build_roster() -> void:
	_roster_frame.name = "RosterFrame"
	_roster_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_roster_frame.add_theme_stylebox_override(&"panel", _roster_frame_style())
	_tab_group.add_child(_roster_frame)

	var frame_body := VBoxContainer.new()
	frame_body.name = "RosterFrameBody"
	frame_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame_body.add_theme_constant_override("separation", 3)
	_roster_frame.add_child(frame_body)

	var role_header := HBoxContainer.new()
	role_header.name = "RosterRoleHeader"
	role_header.add_theme_constant_override("separation", 6)
	frame_body.add_child(role_header)

	_role_chip.name = "RosterRoleChip"
	_role_chip.custom_minimum_size = Vector2(10.0, 14.0)
	_role_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_role_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	role_header.add_child(_role_chip)

	_role_sub.name = "RosterRoleSummary"
	_role_sub.theme_type_variation = &"HudCardName"
	_role_sub.add_theme_font_size_override("font_size", HudLayout.CAPTION)
	_role_sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_role_sub.autowrap_mode = TextServer.AUTOWRAP_OFF
	_role_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	role_header.add_child(_role_sub)

	_roster_scroll.name = "RosterScroll"
	_roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_roster_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame_body.add_child(_roster_scroll)

	_roster_stack.name = "RosterStack"
	_roster_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_roster_stack.add_theme_constant_override("separation", 0)
	_roster_scroll.add_child(_roster_stack)

	_empty_box.name = "EmptyRosterState"
	_empty_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_roster_stack.add_child(_empty_box)

	_empty_label.name = "EmptyRosterLabel"
	_empty_label.theme_type_variation = &"HudHint"
	_empty_label.add_theme_font_size_override("font_size", HudLayout.CAPTION)
	_empty_label.text = tr("No staff hired for this role yet. Use + above to hire.")
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_box.add_child(_empty_label)

	for role in StaffPanel.ROLES:
		var grid := GridContainer.new()
		grid.name = "%sRosterGrid" % StaffPanel.ROLE_KEYS[role]
		grid.columns = _roster_columns
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", ROSTER_H_SEP)
		grid.add_theme_constant_override("v_separation", ROSTER_V_SEP)
		grid.visible = false
		_roster_grids[role] = grid
		_roster_stack.add_child(grid)


func _on_card_gui_input(event: InputEvent, role: StaffMember.Role) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
		_panel.select_role(role)


func _on_role_hover(role: StaffMember.Role, entered: bool) -> void:
	var prev := int(_hover_counts.get(role, 0))
	var next := (prev + 1) if entered else maxi(0, prev - 1)
	_hover_counts[role] = next
	if _panel != null:
		_apply_tab_styles(_panel.selected_role())


func _card_tooltip(role: StaffMember.Role) -> String:
	return _panel.role_tooltip(role) + "\n" + tr("Click to view roster.")


func _apply_tab_styles(selected_role: StaffMember.Role) -> void:
	_role_chip.color = UNIFORM_COLORS.get(selected_role, Color(0.3, 0.4, 0.6))
	for role in StaffPanel.ROLES:
		var card := _role_cards.get(role) as PanelContainer
		if card == null:
			continue
		var is_active := role == selected_role
		var is_hovered := not is_active and int(_hover_counts.get(role, 0)) > 0
		card.z_index = 1 if is_active else 0
		card.add_theme_stylebox_override(&"panel", _role_card_style(is_active, is_hovered))
		var stripe := _stripes.get(role) as ColorRect
		if stripe != null:
			stripe.custom_minimum_size = Vector2(0.0, ACTIVE_STRIPE_H if is_active else STRIPE_H)
			var base_color: Color = UNIFORM_COLORS.get(role, Color(0.3, 0.4, 0.6))
			var alpha := (
				1.0 if is_active else (HOVER_STRIPE_ALPHA if is_hovered else INACTIVE_STRIPE_ALPHA)
			)
			stripe.color = Color(base_color.r, base_color.g, base_color.b, alpha)
		var tab := _tab_buttons.get(role) as Button
		if tab != null:
			_style_tab_button(tab, is_active, is_hovered)
		var grid := _roster_grids.get(role) as GridContainer
		if grid != null:
			grid.visible = is_active


func _role_card_style(active: bool, hovered := false) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.content_margin_left = 4.0
	box.content_margin_top = 3.0 if active else 5.0
	box.content_margin_right = 4.0
	box.content_margin_bottom = 4.0
	box.bg_color = (
		ACTIVE_BG_COLOR if active else (HOVER_BG_COLOR if hovered else INACTIVE_BG_COLOR)
	)
	var bw := 3 if active else 2
	box.border_width_left = bw
	box.border_width_top = bw
	box.border_width_right = bw
	box.border_width_bottom = 0 if active else bw
	box.border_color = (
		ACTIVE_BORDER_COLOR
		if active
		else (HOVER_BORDER_COLOR if hovered else INACTIVE_BORDER_COLOR)
	)
	box.corner_radius_top_left = 10
	box.corner_radius_top_right = 10
	box.corner_radius_bottom_right = 0 if active else 6
	box.corner_radius_bottom_left = 0 if active else 6
	if active:
		box.expand_margin_bottom = 3.0
	return box


func _roster_frame_style() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.content_margin_left = 8.0
	box.content_margin_top = 5.0
	box.content_margin_right = 8.0
	box.content_margin_bottom = 5.0
	box.bg_color = ACTIVE_BG_COLOR
	box.border_width_left = 3
	box.border_width_top = 3
	box.border_width_right = 3
	box.border_width_bottom = 3
	box.border_color = ACTIVE_BORDER_COLOR
	box.corner_radius_top_left = 0
	box.corner_radius_top_right = 0
	box.corner_radius_bottom_right = 10
	box.corner_radius_bottom_left = 10
	return box


func _member_card_style() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.content_margin_left = 6.0
	box.content_margin_top = 4.0
	box.content_margin_right = 6.0
	box.content_margin_bottom = 4.0
	box.bg_color = Color(0.99, 0.97, 0.92, 1.0)
	box.border_width_left = 2
	box.border_width_top = 2
	box.border_width_right = 2
	box.border_width_bottom = 2
	box.border_color = Color(0.1, 0.13, 0.26, 0.35)
	box.corner_radius_top_left = 8
	box.corner_radius_top_right = 8
	box.corner_radius_bottom_right = 8
	box.corner_radius_bottom_left = 8
	return box


func _style_tab_button(btn: Button, active := false, hovered := false) -> void:
	var normal := StyleBoxFlat.new()
	normal.content_margin_left = 4.0
	normal.content_margin_top = 1.0
	normal.content_margin_right = 4.0
	normal.content_margin_bottom = 1.0
	normal.corner_radius_top_left = 6
	normal.corner_radius_top_right = 6
	normal.corner_radius_bottom_right = 6
	normal.corner_radius_bottom_left = 6
	if active:
		normal.bg_color = Color(0.1, 0.13, 0.26, 0.06)
	else:
		normal.bg_color = Color(0.99, 0.97, 0.92, 0.90 if hovered else 0.55)
		normal.border_width_left = 1
		normal.border_width_top = 1
		normal.border_width_right = 1
		normal.border_width_bottom = 1
		normal.border_color = Color(0.1, 0.13, 0.26, 0.40 if hovered else 0.22)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.99, 0.97, 0.92, 0.95)
	hover.border_width_left = 1
	hover.border_width_top = 1
	hover.border_width_right = 1
	hover.border_width_bottom = 1
	hover.border_color = Color(0.1, 0.13, 0.26, 0.50)
	btn.add_theme_stylebox_override(&"normal", normal)
	btn.add_theme_stylebox_override(&"hover", hover)
	btn.add_theme_stylebox_override(&"pressed", hover)
	btn.add_theme_stylebox_override(&"hover_pressed", hover)
	btn.add_theme_stylebox_override(&"focus", normal)
	btn.add_theme_color_override(&"font_color", Color(0.1, 0.13, 0.26, 1.0))
	btn.add_theme_color_override(&"font_hover_color", Color(0.1, 0.13, 0.26, 1.0))
	btn.add_theme_color_override(&"font_pressed_color", Color(0.1, 0.13, 0.26, 1.0))


func _compact_button(
	parent: Control,
	node_name: String,
	label_text: String,
	variation: StringName,
	tip := "",
	font_size := HudLayout.CAPTION,
	min_h := 24.0,
	pad_x := 6.0,
	pad_y := 2.0,
) -> Button:
	var btn := Button.new()
	btn.name = node_name
	btn.text = label_text
	btn.focus_mode = Control.FOCUS_NONE
	btn.theme_type_variation = variation
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_size_override("font_size", font_size)
	btn.custom_minimum_size = Vector2(0.0, min_h)
	if tip != "":
		btn.tooltip_text = tip
	_apply_button_padding(btn, variation, pad_x, pad_y)
	parent.add_child(btn)
	return btn


func _apply_button_padding(btn: Button, variation: StringName, pad_x: float, pad_y: float) -> void:
	if BuildMenu.HUD_THEME == null:
		return
	for state_name in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
		var base := BuildMenu.HUD_THEME.get_stylebox(state_name, variation) as StyleBoxFlat
		if base != null:
			var sb := base.duplicate() as StyleBoxFlat
			sb.content_margin_top = pad_y
			sb.content_margin_bottom = pad_y
			sb.content_margin_left = pad_x
			sb.content_margin_right = pad_x
			btn.add_theme_stylebox_override(state_name, sb)


func _coverage_text(role: StaffMember.Role) -> String:
	var hired := _panel.staff.count(role)
	if role == StaffMember.Role.CLEANER or role == StaffMember.Role.RAMP:
		return tr("{hired} · {active} active").format(
			{"hired": hired, "active": _panel.staff.on_duty_count(role)}
		)
	var stations := _station_count(role)
	return tr("{hired}/{stations} stations").format({"hired": hired, "stations": stations})


func _station_count(role: StaffMember.Role) -> int:
	if _panel.staff == null:
		return 0
	var list := _panel.staff.stations_of(role)
	if role != StaffMember.Role.GATE or _panel.staff.sim == null:
		return list.size()
	var n := 0
	for station in list:
		if StaffPosts.usable(_panel.staff.sim.grid, _panel.staff.sim.layout, station):
			n += 1
	return n


func _tab_role_name(role: StaffMember.Role) -> String:
	match role:
		StaffMember.Role.CHECKIN:
			return tr("Check-in")
		StaffMember.Role.SECURITY:
			return tr("Security")
		StaffMember.Role.GATE:
			return tr("Gate")
		StaffMember.Role.SHOP:
			return tr("Shop")
		StaffMember.Role.RAMP:
			return tr("Ramp")
	return tr("Cleaners")


func _rebuild_role_roster(role: StaffMember.Role) -> void:
	var grid := _roster_grids.get(role) as GridContainer
	if grid == null or _panel.staff == null:
		return
	for child in grid.get_children():
		grid.remove_child(child)
		_retired_nodes.append(child)
	if not _retired_nodes.is_empty() and is_inside_tree():
		_flush_retired.call_deferred()
	var members: Array[StaffMember] = []
	for id in _panel.staff.member_ids():
		var m := _panel.staff.get_member(id)
		if m != null and m.role == role and m.state != StaffMember.State.WALKING_OUT:
			members.append(m)
	if members.is_empty():
		return
	var active_wallet := _panel.resolve_wallet()
	var show_energy := _panel.is_energy_shown()
	var pax_sim := _panel.staff.sim
	for m in members:
		grid.add_child(_build_member_card(m, role, pax_sim, active_wallet, show_energy))
	for i in range(maxi(0, grid.columns - members.size())):
		var spacer := Control.new()
		spacer.name = "RosterSpacer" if i == 0 else "RosterSpacer%d" % i
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		grid.add_child(spacer)


func _build_member_card(
	m: StaffMember,
	role: StaffMember.Role,
	pax_sim: PassengerSim,
	active_wallet: Wallet,
	show_energy: bool,
) -> PanelContainer:
	var member_id := m.id
	var card := PanelContainer.new()
	card.name = "MemberCard%d" % member_id
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override(&"panel", _member_card_style())

	var entry := VBoxContainer.new()
	entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entry.add_theme_constant_override("separation", 2)
	card.add_child(entry)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 3)
	entry.add_child(top)

	var name_btn := Button.new()
	name_btn.name = "Member%d" % member_id
	name_btn.text = _panel.member_name_text(member_id)
	name_btn.focus_mode = Control.FOCUS_NONE
	name_btn.theme_type_variation = &"HudButtonCompact"
	name_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_btn.clip_text = true
	name_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_btn.custom_minimum_size = Vector2(0.0, 22.0)
	name_btn.add_theme_font_size_override("font_size", HudLayout.CAPTION)
	name_btn.tooltip_text = tr("Inspect {name}").format({"name": name_btn.text})
	_apply_button_padding(name_btn, &"HudButtonCompact", 6.0, 1.0)
	name_btn.pressed.connect(func() -> void: _panel.select_member(member_id))
	top.add_child(name_btn)

	var locate_btn := _compact_button(
		top,
		"Locate%d" % member_id,
		tr("Locate"),
		&"HudButtonTeal",
		tr("Center camera on {name}").format({"name": name_btn.text}),
		HudLayout.FIT_STEP,
		20.0,
		5.0,
		1.0,
	)
	locate_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	locate_btn.pressed.connect(func() -> void: _panel.locate_member(member_id))

	var fire_btn := _compact_button(
		top,
		"FireMember%d" % member_id,
		tr("Fire", "staff button"),
		&"HudButtonCoral",
		tr("Fire {name}").format({"name": name_btn.text}),
		HudLayout.FIT_STEP,
		20.0,
		5.0,
		1.0,
	)
	fire_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	fire_btn.disabled = m.leaving or m.state == StaffMember.State.WALKING_OUT
	fire_btn.pressed.connect(func() -> void: _panel.fire_member_by_id(member_id))

	var quirk_lbl := Label.new()
	quirk_lbl.name = "Quirks%d" % member_id
	quirk_lbl.theme_type_variation = &"HudHint"
	quirk_lbl.add_theme_font_size_override("font_size", HudLayout.FIT_STEP)
	quirk_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	quirk_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	quirk_lbl.text = _quirks_line(m)
	entry.add_child(quirk_lbl)

	var act_lbl := Label.new()
	act_lbl.name = "Activity%d" % member_id
	act_lbl.theme_type_variation = (
		&"HudProblemText"
		if m.leaving
		else (&"HudAttentionText" if m.is_on_break() or m.is_tired() else &"HudSmall")
	)
	act_lbl.add_theme_font_size_override("font_size", HudLayout.FIT_STEP)
	act_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	act_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var act := StaffNames.activity_text(pax_sim, m)
	act_lbl.text = tr("Leaving · {activity}").format({"activity": act}) if m.leaving else act
	entry.add_child(act_lbl)

	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 4)
	if show_energy:
		bottom_row.name = "EnergyRow%d" % member_id
		var lbl := Label.new()
		lbl.name = "EnergyLabel%d" % member_id
		lbl.text = _panel.member_energy_text(member_id)
		lbl.theme_type_variation = &"HudSmall"
		lbl.add_theme_font_size_override("font_size", HudLayout.FIT_STEP)
		lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		bottom_row.add_child(lbl)

		var bar := ProgressBar.new()
		bar.name = "EnergyBar%d" % member_id
		bar.show_percentage = false
		bar.min_value = StaffMember.ENERGY_MIN
		bar.max_value = StaffMember.ENERGY_MAX
		bar.value = m.energy
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.custom_minimum_size = Vector2(20.0, StaffPanel.ENERGY_BAR_HEIGHT)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fill := StyleBoxFlat.new()
		fill.bg_color = (
			StaffPanel.ENERGY_BREAK_COLOR
			if m.is_on_break()
			else (StaffPanel.ENERGY_TIRED_COLOR if m.is_tired() else StaffPanel.ENERGY_RESTED_COLOR)
		)
		bar.add_theme_stylebox_override(&"fill", fill)
		bottom_row.add_child(bar)

	if StaffSim.is_role_trainable(role):
		var lv_lbl := Label.new()
		lv_lbl.name = "Level%d" % member_id
		lv_lbl.text = _panel.member_level_text(member_id)
		lv_lbl.theme_type_variation = &"HudSmall"
		lv_lbl.add_theme_font_size_override("font_size", HudLayout.FIT_STEP)
		lv_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		lv_lbl.size_flags_horizontal = (
			Control.SIZE_SHRINK_BEGIN if show_energy else Control.SIZE_EXPAND_FILL
		)
		bottom_row.add_child(lv_lbl)
		if m.level < StaffMember.LEVEL_MAX:
			var cost := PriceTable.staff_train_cost(m.level)
			var cannot_train := m.leaving or m.state == StaffMember.State.LEAVING_SHIFT
			var btn := _compact_button(
				bottom_row,
				"Train%d" % member_id,
				tr("Train ${cost}").format({"cost": cost}),
				&"HudButtonCompact",
				tr("Upgrade work speed to +{pct}%").format({"pct": m.level * 15}),
				HudLayout.FIT_STEP,
				20.0,
				5.0,
				1.0,
			)
			btn.size_flags_horizontal = Control.SIZE_SHRINK_END
			btn.disabled = (
				cannot_train or (active_wallet != null and not active_wallet.can_afford(cost))
			)
			btn.pressed.connect(func() -> void: _panel.train_member(member_id))
		else:
			var max_lbl := Label.new()
			max_lbl.name = "Max%d" % member_id
			max_lbl.text = tr("Max")
			max_lbl.theme_type_variation = &"HudSmall"
			max_lbl.add_theme_font_size_override("font_size", HudLayout.FIT_STEP)
			max_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
			bottom_row.add_child(max_lbl)
	else:
		var fixed_lbl := Label.new()
		fixed_lbl.name = "FixedSpeed%d" % member_id
		fixed_lbl.text = tr("Fixed speed")
		fixed_lbl.theme_type_variation = &"HudHint"
		fixed_lbl.add_theme_font_size_override("font_size", HudLayout.FIT_STEP)
		fixed_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		fixed_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if show_energy:
			fixed_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		bottom_row.add_child(fixed_lbl)

	entry.add_child(bottom_row)
	return card


func _quirks_line(m: StaffMember) -> String:
	var keys := m.quirks if not m.quirks.is_empty() else StaffNames.quirk_keys_for(m.id)
	var parts := PackedStringArray()
	for q in keys:
		parts.append(StaffNames.translate_quirk(q))
	return " · ".join(parts)


func _member_card_count(grid: GridContainer) -> int:
	var n := 0
	for child in grid.get_children():
		if child is PanelContainer:
			n += 1
	return n


func _flush_retired() -> void:
	for node in _retired_nodes:
		if is_instance_valid(node):
			node.free()
	_retired_nodes.clear()
