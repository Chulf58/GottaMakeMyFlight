class_name FlightPlanner
extends CanvasLayer
## The flight planner (decision flight-planner-a-full-screen-day-planner-with-
## one-row-per-ga, slice 1: view, then Move or End). A "Planner (P)" button on
## the left column's Departures row, and the P key, open a full-screen cream
## sheet over the game: one row per gate (FlightPlannerModel) with the gate's
## colour on its header, 24 hour columns, and a bar in the gate's colour for each
## flight, spanning its gate hold from the first state to DEPARTED, with a navy
## tick where the flight leaves. A coral line marks the clock on today's day.
## The bar is cut at midnight where the hold crosses it.
##
## Clicking a bar of a running contract selects it and opens, under the grid,
## the Move to / End choices the Departures list has: the same gates, the same
## words, the same FlightSim calls (DeparturesBoard.move_choices, move_outcome,
## end_outcome). Slice 2: a bar can also be dragged (PlannerBar) onto another
## gate row (PlannerTrack). A PlannerDrag child greys the rows FlightSim refuses
## and puts the reasons in the message line while it is dragged; a drop goes
## through move_outcome like a Move to choice. Departure times never change here. A bar
## of a one-off flight or an ended contract cannot be selected or dragged.
##
## Opening or closing the sheet leaves the sim clock alone (ruling
## player-owns-clock-and-persistent-build-undo-no-auto-pause-on-trays-offers-planner-direct-delete).
## It joins TopRow.SHEET_GROUP, so opening the Offers or Runway sheet closes it
## and the reverse. It closes on Esc, on P, on its Close button, on a build tool
## pick and when a save loads. While open it follows FlightSim.planning_changed
## (checked every frame), occurrence_added, contract_ended and the day turning
## over.

## The input action for the toggle key, bound to P in project.godot.
const ACTION := &"toggle_flight_planner"
const HOTKEY := "P"
## One above the Offers and Runway sheets (TopRow.SHEET_LAYER), so their buttons
## do not draw over the full-screen sheet; dialogs (layer 10) stay above it.
const LAYER := TopRow.SHEET_LAYER + 1
## The gate header's width, in layout pixels.
const HEAD_W := 80.0
const ROW_H := 44.0
## Pixels kept clear between a bar's label and its departure tick.
const LABEL_GAP := 6.0
## Meta keys on a bar button: its "HH:MM  Destination" text, and the destination
## alone that replaces it when the room before the departure tick is too tight.
const FULL_TEXT := &"full_text"
const SHORT_TEXT := &"short_text"
## The child Label that draws the text of a bar with a departure tick.
const BAR_LABEL := "BarLabel"
## The Label variation a disabled bar's label takes: the gate buttons' disabled text.
const DISABLED_LABEL := &"HudBarLabelDisabled"
const HOURS := 24
const PEAK_BAND_COLOR := Color(0.96, 0.72, 0.22, 0.16)
const PEAK_TAG_BG := Color(0.96, 0.72, 0.22, 0.24)
const PEAK_TAG_TEXT := Color(0.55, 0.33, 0.05, 1.0)
## The toggle's x while the Departures toggle fits its grid slot; a wider one
## pushes it right (LeftColumn.right_of).
const TOGGLE_LEFT := float(HudLayout.MARGIN + HudLayout.TOGGLE_W + HudLayout.GAP)

@export var flights: FlightSim
## Used for today's day and the clock line; FlightPlanner leaves clock pause/speed alone.
@export var clock: SimClock
## Its tool changes close the sheet; null leaves the sheet to Esc and the button.
@export var build_mode: BuildMode

var _toggle := Button.new()
var _sheet := PanelContainer.new()
var _day_label := Label.new()
var _today_btn := Button.new()
var _tomorrow_btn := Button.new()
var _day_offset := 0
var _hours := Control.new()
var _rows := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _summary := Label.new()
var _overlay := Control.new()
var _popover := PanelContainer.new()
var _popover_title := Label.new()
var _actions := VBoxContainer.new()
var _message := Label.new()
var _tracks: Array[PlannerTrack] = []
## What the grid shows now, so it is rebuilt only when it changes.
var _shown: Array[Dictionary] = []
var _shown_day := -1
var _dirty := true
## The selected bar: its contract id and departure day, "" for none.
var _selected := ""
var _selected_day := -1
var _confirming := false
## Clicked disabled bar (ended contract or one-off flight): its bar key, day, and kind.
var _note_key := ""
var _note_day := -1
var _note_kind := 0
var _rebuilds := 0
## Greys the rows while a bar is dragged and carries out the drop.
var _drag := PlannerDrag.new()


func _ready() -> void:
	name = "FlightPlanner"
	layer = LAYER
	add_to_group(TopRow.SHEET_GROUP)
	_build()
	_drag.name = "PlannerDrag"
	_drag.flights = flights
	_drag.message = _message
	_drag.sheet = _sheet
	_drag.tracks = _tracks
	_drag.on_drop = _on_move_pressed
	_drag.on_drag_begin = _on_drag_began
	add_child(_drag)
	if flights != null:
		flights.planning_changed.connect(_mark_dirty)
		flights.flights_changed.connect(_mark_dirty)
		flights.occurrence_added.connect(_on_flight_event)
		flights.contract_ended.connect(_on_flight_event)
		flights.snapshot_loaded.connect(_on_snapshot_loaded)
	if build_mode != null:
		build_mode.tool_changed.connect(_on_tool_changed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_retranslate()


func _retranslate() -> void:
	_toggle.text = tr("Planner ({key})").format({"key": HOTKEY})
	var title := _sheet.find_child("PlannerTitle", true, false) as Label
	if title != null:
		title.text = tr("Flight planner")
	var close_btn := _sheet.find_child("PlannerClose", true, false) as Button
	if close_btn != null:
		close_btn.text = tr("Close")
	_today_btn.text = tr("Today")
	_tomorrow_btn.text = tr("Tomorrow")
	for band in peak_bands():
		var peak_lbl := _sheet.find_child("PeakLabel_%s" % band["wave"], true, false) as Label
		if peak_lbl != null:
			peak_lbl.text = tr("Peak")
	if _selected == "":
		_summary.text = _hint_text()
	refresh()


func _process(_delta: float) -> void:
	_toggle.position.x = LeftColumn.right_of(
		get_tree(), LeftColumn.DEPARTURES_TOGGLE_GROUP, TOGGLE_LEFT
	)
	if not _sheet.visible or flights == null:
		return
	flights.check_planning_changed()
	_refresh()
	if _popover.visible:
		_place_popover()


## Outside click closes an open popover; clicks inside it or on a bar stay theirs.
func _input(event: InputEvent) -> void:
	if not _sheet.visible or not _popover.visible:
		return
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	if _global_rect(_popover).has_point(click.position):
		return
	if _bar_at(click.position) != null:
		return
	_dismiss_popover()


## Esc closes an open popover first, then the sheet ahead of _unhandled_input
## (GameMenu sits after PassengerHud in main.tscn, and BuildMode/selections sit
## behind it). P toggles; a held key's repeats and modified presses are left alone.
func _shortcut_input(event: InputEvent) -> void:
	if _sheet.visible and event.is_action_pressed("build_tool_none"):
		if _popover.visible:
			_dismiss_popover()
		else:
			close()
		get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or not event.is_action_pressed(ACTION):
		return
	if key.ctrl_pressed or key.alt_pressed or key.meta_pressed or key.shift_pressed:
		return
	if not key.echo:
		_on_toggle()
	get_viewport().set_input_as_handled()


func is_open() -> bool:
	return _sheet.visible


func sheet() -> Control:
	return _sheet


func toggle_button() -> Button:
	return _toggle


## Shows the sheet without touching the sim clock.
func open() -> void:
	if _sheet.visible:
		return
	TopRow.close_others(self)
	_sheet.visible = true
	_toggle.set_pressed_no_signal(true)
	if flights != null:
		flights.check_planning_changed()
	refresh()


## Hides the sheet.
func close() -> void:
	_toggle.set_pressed_no_signal(false)
	if not _sheet.visible:
		return
	_sheet.visible = false
	_day_offset = 0
	_sync_day_buttons()
	_deselect()


## The gates drawn, top to bottom.
func row_gates() -> Array[String]:
	var gates: Array[String] = []
	for row in _shown:
		gates.append(row["gate"])
	return gates


## The bar of `contract_id` leaving on `day`, or null.
func bar_button(contract_id: String, day: int) -> Button:
	return _sheet.find_child("Bar_%s_%d" % [contract_id, day], true, false) as Button


## Every bar drawn, in row order.
func bar_buttons() -> Array[Button]:
	var bars: Array[Button] = []
	for track in _tracks:
		for child in track.get_children():
			if child is Button:
				bars.append(child)
	return bars


## The named part of the sheet (GateHead_A, Track_A, Move_C, EndContract,
## EndPrompt, ConfirmEnd, KeepContract, PlannerClose), or null.
func part(part_name: String) -> Control:
	return _sheet.find_child(part_name, true, false) as Control


## Peak rush bands rendered behind the gate tracks (07:00-10:00 and 17:00-20:00).
static func peak_bands() -> Array[Dictionary]:
	return [
		{
			"wave": OfferBoard.PEAK_WAVE_MORNING,
			"start_minute": OfferBoard.MORNING_PEAK_START,
			"end_minute": OfferBoard.MORNING_PEAK_END,
		},
		{
			"wave": OfferBoard.PEAK_WAVE_EVENING,
			"start_minute": OfferBoard.EVENING_PEAK_START,
			"end_minute": OfferBoard.EVENING_PEAK_END,
		},
	]


func summary_text() -> String:
	return _summary.text


func message_text() -> String:
	return _message.text


func selected_contract() -> String:
	return _selected


## The day the grid shows: today or tomorrow.
func shown_day() -> int:
	return _shown_day


## 0 when viewing Today, 1 when viewing Tomorrow.
func day_offset() -> int:
	return _day_offset


## How many times the grid was rebuilt, for tests.
func rebuild_count() -> int:
	return _rebuilds


## Draws the grid again now.
func refresh() -> void:
	_dirty = true
	_refresh()


func _build() -> void:
	_toggle.name = "PlannerToggle"
	_toggle.text = tr("Planner ({key})").format({"key": HOTKEY})
	_toggle.toggle_mode = true
	_toggle.focus_mode = Control.FOCUS_NONE
	_toggle.theme = BuildMenu.HUD_THEME
	_toggle.position = Vector2(TOGGLE_LEFT, LeftColumn.slot_top(LeftColumn.SLOT_DEPARTURES))
	_toggle.add_to_group(LeftColumn.PLANNER_TOGGLE_GROUP)
	_toggle.custom_minimum_size = Vector2(
		HudLayout.LIST_W - HudLayout.TOGGLE_W - HudLayout.GAP, HudLayout.BUTTON_H
	)
	_toggle.size = _toggle.custom_minimum_size
	_toggle.pressed.connect(_on_toggle)
	add_child(_toggle)
	_sheet.name = "PlannerSheet"
	_sheet.theme = BuildMenu.HUD_THEME
	_sheet.visible = false
	_sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	_sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		_sheet.set_offset(side, HudLayout.MARGIN if side < 2 else -HudLayout.MARGIN)
	add_child(_sheet)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_sheet.add_child(column)
	column.add_child(_build_header())
	column.add_child(_build_peak_row())
	var hour_row := HBoxContainer.new()
	hour_row.add_theme_constant_override("separation", 4)
	var pad := Control.new()
	pad.custom_minimum_size = Vector2(HEAD_W, 0.0)
	hour_row.add_child(pad)
	_hours.name = "Hours"
	_hours.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hours.custom_minimum_size = Vector2(0.0, 18.0)
	for hour in range(HOURS):
		var label := Label.new()
		label.text = "%02d" % hour
		label.theme_type_variation = &"HudHint"
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_anchor_at(label, float(hour) / HOURS, 3.0)
		_hours.add_child(label)
	hour_row.add_child(_hours)
	column.add_child(hour_row)
	_scroll.name = "PlannerScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rows.name = "GateRows"
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 4)
	_scroll.add_child(_rows)
	column.add_child(_scroll)
	_summary.name = "PlannerSummary"
	_summary.text = _hint_text()
	_summary.theme_type_variation = &"HudSmall"
	# A longer translation wraps instead of widening the sheet past the window.
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_summary)
	_message.name = "PlannerMessage"
	_message.theme_type_variation = &"HudHint"
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_message)
	_overlay.name = "PlannerOverlay"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.resized.connect(_place_popover)
	_sheet.add_child(_overlay)
	_popover.name = "PlannerPopover"
	_popover.visible = false
	_popover.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.add_child(_popover)
	var pop_box := VBoxContainer.new()
	pop_box.add_theme_constant_override("separation", 6)
	_popover.add_child(pop_box)
	_popover_title.name = "PopoverTitle"
	_popover_title.theme_type_variation = &"HudSmall"
	_popover_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pop_box.add_child(_popover_title)
	_actions.name = "PlannerActions"
	_actions.add_theme_constant_override("separation", 6)
	pop_box.add_child(_actions)


func _build_header() -> HBoxContainer:
	var header := HBoxContainer.new()
	var title := Label.new()
	title.name = "PlannerTitle"
	title.text = tr("Flight planner")
	title.theme_type_variation = &"HudTitle"
	header.add_child(title)
	_day_label.name = "PlannerDay"
	_day_label.theme_type_variation = &"HudHint"
	_day_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_day_label)
	var day_tabs := HBoxContainer.new()
	day_tabs.name = "PlannerDayTabs"
	day_tabs.add_theme_constant_override("separation", 4)
	_today_btn.name = "PlannerToday"
	_today_btn.text = tr("Today")
	_today_btn.toggle_mode = true
	_today_btn.focus_mode = Control.FOCUS_NONE
	_today_btn.pressed.connect(_set_day_offset.bind(0))
	day_tabs.add_child(_today_btn)
	_tomorrow_btn.name = "PlannerTomorrow"
	_tomorrow_btn.text = tr("Tomorrow")
	_tomorrow_btn.toggle_mode = true
	_tomorrow_btn.focus_mode = Control.FOCUS_NONE
	_tomorrow_btn.pressed.connect(_set_day_offset.bind(1))
	day_tabs.add_child(_tomorrow_btn)
	header.add_child(day_tabs)
	_sync_day_buttons()
	var close_btn := Button.new()
	close_btn.name = "PlannerClose"
	close_btn.text = tr("Close")
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(close)
	header.add_child(close_btn)
	return header


func _sync_day_buttons() -> void:
	var on_today := _day_offset == 0
	_today_btn.set_pressed_no_signal(on_today)
	_tomorrow_btn.set_pressed_no_signal(not on_today)
	_today_btn.theme_type_variation = &"HudButtonTeal" if on_today else &"HudButtonCompact"
	_tomorrow_btn.theme_type_variation = &"HudButtonCompact" if on_today else &"HudButtonTeal"


func _set_day_offset(offset: int) -> void:
	var clamped := clampi(offset, 0, 1)
	if clamped == _day_offset:
		_sync_day_buttons()
		return
	_day_offset = clamped
	_sync_day_buttons()
	_deselect()
	_message.text = ""
	_dirty = true
	_refresh()


func _build_peak_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "PeakRow"
	row.add_theme_constant_override("separation", 4)
	var pad := Control.new()
	pad.custom_minimum_size = Vector2(HEAD_W, 0.0)
	row.add_child(pad)
	var header := Control.new()
	header.name = "PeakHeader"
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.custom_minimum_size = Vector2(0.0, 16.0)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for band in peak_bands():
		var tag := ColorRect.new()
		tag.name = "PeakTag_%s" % band["wave"]
		tag.color = PEAK_TAG_BG
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.anchor_left = float(band["start_minute"]) / GameCalendar.MINUTES_PER_DAY
		tag.anchor_right = float(band["end_minute"]) / GameCalendar.MINUTES_PER_DAY
		tag.anchor_top = 0.0
		tag.anchor_bottom = 1.0
		tag.set_meta(&"wave", band["wave"])
		tag.set_meta(&"start_minute", band["start_minute"])
		tag.set_meta(&"end_minute", band["end_minute"])
		var label := Label.new()
		label.name = "PeakLabel_%s" % band["wave"]
		label.text = tr("Peak")
		label.theme_type_variation = &"HudHint"
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", PEAK_TAG_TEXT)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.set_anchors_preset(Control.PRESET_FULL_RECT)
		tag.add_child(label)
		header.add_child(tag)
	row.add_child(header)
	return row


## Puts `control` at `fraction` of its parent's width, `inset` px to the right.
static func _anchor_at(control: Control, fraction: float, inset: float) -> void:
	control.anchor_left = fraction
	control.anchor_right = fraction
	control.offset_left = inset
	control.offset_right = inset + 40.0


func _on_toggle() -> void:
	if _sheet.visible:
		close()
	else:
		open()


func _mark_dirty() -> void:
	_dirty = true


func _on_flight_event(_id: String) -> void:
	_dirty = true


## A load replaces the world the sheet was opened over, so it closes.
func _on_snapshot_loaded() -> void:
	close()
	_dirty = true


func _on_tool_changed(_tool: BuildMode.Tool) -> void:
	close()


## Redraws the grid when something it shows changed; moves the clock line.
func _refresh() -> void:
	if flights == null or clock == null:
		return
	var day := GameCalendar.day_of(clock.tick, clock.epoch) + _day_offset
	var rows := FlightPlannerModel.rows_for_day(flights, day)
	if _dirty or day != _shown_day or rows != _shown:
		_dirty = false
		_shown = rows
		_shown_day = day
		_rebuild()
	var now := (
		float(GameCalendar.tick_of_day(clock.tick, clock.epoch)) / GameCalendar.TICKS_PER_DAY
		if _day_offset == 0
		else -1.0
	)
	for each in _tracks:
		each.now = now


func _rebuild() -> void:
	_rebuilds += 1
	_day_label.text = tr("Day {day}", "calendar day").format({"day": _shown_day + 1})
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_tracks.clear()
	if _shown.is_empty():
		var empty := Label.new()
		empty.name = "PlannerEmpty"
		empty.text = tr("No gate has a stand yet, so there is nothing to plan.")
		_rows.add_child(empty)
	for row in _shown:
		_add_row(row)
	_drag.show_rows()
	if _selected != "" and _selected_bar().is_empty():
		_deselect()
	if _note_key != "" and _note_bar().is_empty():
		_deselect()
	_show_actions()


func _add_row(row: Dictionary) -> void:
	var gate_id: String = row["gate"]
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 4)
	var head := PanelContainer.new()
	head.name = "GateHead_%s" % gate_id
	head.custom_minimum_size = Vector2(HEAD_W, ROW_H)
	var is_remote := bool(row.get("is_remote", false))
	var box := StyleBoxFlat.new()
	box.bg_color = (
		Color(row["colour"]).lerp(Color(0.95, 0.93, 0.88), 0.18) if is_remote else row["colour"]
	)
	box.set_corner_radius_all(6)
	box.set_border_width_all(2)
	box.border_color = GateColours.TEXT
	head.add_theme_stylebox_override("panel", box)
	var label := Label.new()
	if is_remote:
		head.tooltip_text = tr("Remote stand {stand} (bus-paired)", "remote stand tooltip").format(
			{"stand": gate_id}
		)
		label.text = tr("Remote {stand}", "remote stand name").format({"stand": gate_id})
	else:
		label.text = tr("Gate {gate}", "gate name").format({"gate": gate_id})
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", GateColours.TEXT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(label)
	line.add_child(head)
	var lane := PlannerTrack.new()
	lane.name = "Track_%s" % gate_id
	lane.gate = gate_id
	_drag.watch(lane)
	lane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lane.custom_minimum_size = Vector2(0.0, ROW_H)
	line.add_child(lane)
	_tracks.append(lane)
	for band in peak_bands():
		var band_rect := ColorRect.new()
		band_rect.name = "PeakBand_%s_%s" % [gate_id, band["wave"]]
		band_rect.color = PEAK_BAND_COLOR
		band_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		band_rect.anchor_left = float(band["start_minute"]) / GameCalendar.MINUTES_PER_DAY
		band_rect.anchor_right = float(band["end_minute"]) / GameCalendar.MINUTES_PER_DAY
		band_rect.anchor_top = 0.0
		band_rect.anchor_bottom = 1.0
		band_rect.set_meta(&"wave", band["wave"])
		band_rect.set_meta(&"start_minute", band["start_minute"])
		band_rect.set_meta(&"end_minute", band["end_minute"])
		lane.add_child(band_rect)
	for bar: Dictionary in row["bars"]:
		lane.add_child(_make_bar(bar))
	_rows.add_child(line)


func _make_bar(bar: Dictionary) -> Button:
	var button := PlannerBar.new()
	button.contract = bar["contract"]
	button.day = bar["day"]
	button.gate = bar["gate"]
	var key: String = bar["contract"] if bar["contract"] != "" else bar["flight"]
	button.name = "Bar_%s_%d" % [key, bar["day"]]
	var bus_gate := String(bar.get("bus_gate", ""))
	var next_gate := String(bar.get("next_gate", ""))
	var next_bus := String(bar.get("next_bus_gate", ""))
	var full_label := (
		tr("{label} · Bus {gate}").format({"label": bar["label"], "gate": bus_gate})
		if bus_gate != ""
		else String(bar["label"])
	)
	var short_label := (
		tr("{place} · Bus {gate}").format({"place": bar["place"], "gate": bus_gate})
		if bus_gate != ""
		else String(bar["place"])
	)
	if next_gate != "":
		full_label = "%s · %s" % [full_label, _next_gate_suffix(next_gate, next_bus)]
		short_label = "%s %s" % [short_label, tr("→ {gate}").format({"gate": next_gate})]
		button.set_meta(&"next_gate", next_gate)
	button.text = full_label
	button.set_meta(FULL_TEXT, full_label)
	button.set_meta(SHORT_TEXT, short_label)
	if bus_gate != "":
		button.set_meta(&"bus_gate", bus_gate)
	button.clip_text = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.focus_mode = Control.FOCUS_NONE
	var selected: bool = bar["contract"] == _selected and bar["day"] == _selected_day
	button.theme_type_variation = GateColours.variation_of(bar["gate"], selected)
	button.disabled = not bar["active"]
	button.anchor_left = bar["from"]
	button.anchor_right = bar["to"]
	button.anchor_top = 0.0
	button.anchor_bottom = 1.0
	button.offset_top = 4.0
	button.offset_bottom = -4.0
	button.tooltip_text = _bar_tooltip(bar)
	if bar["active"]:
		button.pressed.connect(_on_bar_pressed.bind(bar["contract"], bar["day"]))
	else:
		var kind := 1 if bar["contract"] == "" else (2 if bar.get("charter", false) else 0)
		button.disabled_clicked.connect(_on_disabled_bar_pressed.bind(key, bar["day"], kind))
		button.pressed.connect(_on_disabled_bar_pressed.bind(key, bar["day"], kind))
	_add_departure_tick(button, bar)
	if _is_hub_bar(bar):
		_add_hub_tag(button)
	return button


func _is_hub_bar(bar: Dictionary) -> bool:
	if flights == null or bar["contract"] == "":
		return false
	return FlightContract.is_hub(flights.contract_of(bar["contract"]))


func _add_hub_tag(button: Button) -> void:
	var tag := PanelContainer.new()
	tag.name = "HubTag"
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = OfferPanel.HUB_CHIP_FILL
	style.border_color = OfferPanel.HUB_CHIP_BORDER
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	tag.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.name = "HubTagLabel"
	label.text = tr("Hub")
	label.theme_type_variation = &"HudHint"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", GateColours.TEXT)
	tag.add_child(label)
	button.add_child(tag)
	button.resized.connect(_place_hub_tag.bind(button, tag))
	_place_hub_tag.call_deferred(button, tag)


static func _hub_tag_fits(button: Button, tag: Control) -> bool:
	var min_size := tag.get_combined_minimum_size()
	var tick := button.find_child("DepartureTick", false, false) as Control
	var left_bound := (button.size.x * tick.anchor_right) if tick != null else 0.0
	return button.size.x - left_bound >= min_size.x + 8.0


static func _place_hub_tag(button: Button, tag: PanelContainer) -> void:
	if not is_instance_valid(button) or not is_instance_valid(tag):
		return
	var min_size := tag.get_combined_minimum_size()
	tag.size = min_size
	var fits := _hub_tag_fits(button, tag)
	tag.visible = fits
	if fits:
		tag.position = Vector2(button.size.x - min_size.x - 4.0, (button.size.y - min_size.y) * 0.5)


## "Oslo  Gotta Air: gate A 07:47 to 11:02". The hold runs from the first state to
## DEPARTED; the tick on the bar is the departure.
func _bar_tooltip(bar: Dictionary) -> String:
	var airline := "" if bar["airline"] == "" else "  %s" % bar["airline"]
	var bus_gate := String(bar.get("bus_gate", ""))
	var where_args := {
		"label": bar["label"],
		"airline": airline,
		"gate": bar["gate"],
		"bus": bus_gate,
		"from": GameCalendar.clock_text(bar["start"], clock.epoch),
		"to": GameCalendar.clock_text(bar["end"], clock.epoch),
	}
	var base := (
		tr("{label}{airline}\nRemote {gate} (Bus {bus}), held {from} to {to}").format(where_args)
		if bus_gate != ""
		else tr("{label}{airline}\nGate {gate}, held {from} to {to}").format(where_args)
	)
	var next_gate := String(bar.get("next_gate", ""))
	if next_gate != "":
		var next_bus := String(bar.get("next_bus_gate", ""))
		base = "%s\n%s" % [base, _tomorrow_move_line(next_gate, next_bus)]
	if _is_hub_bar(bar):
		base = "%s\n%s" % [base, tr("Hub Contract (+10% fee, +1 low-rating grace day)")]
	if bar["active"]:
		return (
			"%s\n%s"
			% [
				base,
				tr("Click to move gate or end contract, or drag onto another gate row."),
			]
		)
	var why := tr("Contract ended — cannot move")
	if bar["contract"] == "":
		why = tr("One-off flight — cannot move")
	elif bar.get("charter", false):
		why = tr("One-off charter — cannot move")
	return "%s\n%s" % [base, why]


## A navy line across the bar where the flight leaves, when that is on the day.
func _add_departure_tick(button: Button, bar: Dictionary) -> void:
	var span := float(bar["end"] - bar["start"])
	var at := float(bar["departure"] - bar["start"]) / span
	var visible_from := float(maxi(bar["start"], _day_start()) - bar["start"]) / span
	var visible_to := (
		float(mini(bar["end"], _day_start() + GameCalendar.TICKS_PER_DAY) - bar["start"]) / span
	)
	if at < visible_from or at > visible_to:
		return
	var local := (at - visible_from) / (visible_to - visible_from)
	var tick := ColorRect.new()
	tick.name = "DepartureTick"
	tick.color = GateColours.TEXT
	tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tick.anchor_left = local
	tick.anchor_right = local
	tick.anchor_top = 0.0
	tick.anchor_bottom = 1.0
	tick.offset_left = -2.0
	tick.offset_right = 0.0
	button.add_child(tick)
	var label := Label.new()
	label.name = BAR_LABEL
	label.text = button.text
	button.accessibility_name = button.text
	button.text = ""
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if button.disabled:
		label.theme_type_variation = DISABLED_LABEL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.anchor_left = 0.0
	label.anchor_right = local
	label.anchor_top = 0.0
	label.anchor_bottom = 1.0
	label.offset_right = -LABEL_GAP
	button.add_child(label)
	button.resized.connect(_keep_label_clear.bind(button, label))
	_keep_label_clear.call_deferred(button, label)


## The label child of a bar that carries a departure tick, or null for a bar
## without one (its text is the button's own).
static func bar_label(bar: Button) -> Label:
	return bar.find_child(BAR_LABEL, false, false) as Label


## The text a bar shows: its label's when it has one, else the button's.
static func bar_text(bar: Button) -> String:
	var label := bar_label(bar)
	return bar.text if label == null else label.text


## Ends the label's room a few pixels before the departure tick (the label's right
## anchor sits at the tick and LABEL_GAP stops it short), so the text never runs
## through the tick. When pre-tick room cannot even fit the short destination
## name, expands across the full bar width (staying clear of HubTag if shown) so
## destination names do not collapse to a single letter. The label takes its look
## from the theme, with no per-node override.
static func _keep_label_clear(button: Button, label: Label) -> void:
	if not is_instance_valid(button) or not is_instance_valid(label) or button.size.x <= 0.0:
		return
	var style := button.get_theme_stylebox("normal")
	var left := style.get_content_margin(SIDE_LEFT) if style != null else 0.0
	var right_margin := style.get_content_margin(SIDE_RIGHT) if style != null else 0.0
	label.offset_left = left
	var tick := button.find_child("DepartureTick", false, false) as Control
	var tick_anchor := tick.anchor_right if tick != null else 1.0
	var font := label.get_theme_font("font")
	var font_size := label.get_theme_font_size("font_size")
	var pre_tick_room := button.size.x * tick_anchor - LABEL_GAP - left
	var full: String = button.get_meta(FULL_TEXT)
	var short_text: String = button.get_meta(SHORT_TEXT)
	var full_w := font.get_string_size(full, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var short_w := font.get_string_size(short_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var text := short_text
	if full_w <= pre_tick_room:
		label.anchor_right = tick_anchor
		label.offset_right = -LABEL_GAP
		text = full
	elif short_w <= pre_tick_room:
		label.anchor_right = tick_anchor
		label.offset_right = -LABEL_GAP
	else:
		var right_pad := maxf(right_margin, LABEL_GAP)
		var tag := button.find_child("HubTag", false, false) as Control
		if tag != null and _hub_tag_fits(button, tag):
			right_pad = maxf(right_pad, tag.get_combined_minimum_size().x + 8.0)
		label.anchor_right = 1.0
		label.offset_right = -right_pad
	if label.text != text:
		label.text = text


func _day_start() -> int:
	return GameCalendar.day_start(_shown_day, clock.epoch)


func _on_bar_pressed(contract_id: String, day: int) -> void:
	var was_open := _selected == contract_id and _selected_day == day
	_deselect()
	_message.text = ""
	if not was_open:
		_selected = contract_id
		_selected_day = day
	_dirty = true
	_refresh()


func _on_disabled_bar_pressed(key: String, day: int, kind: int) -> void:
	var had_selected := _selected != ""
	var was_open := _note_key == key and _note_day == day
	_deselect()
	_message.text = ""
	if not was_open:
		_note_key = key
		_note_day = day
		_note_kind = kind
	if had_selected:
		_dirty = true
		_refresh()
	else:
		_show_actions()


func _dismiss_popover() -> void:
	var had_selected := _selected != ""
	_deselect()
	if had_selected:
		_dirty = true
		_refresh()
	else:
		_show_actions()


func _on_drag_began() -> void:
	if _selected == "" and _note_key == "":
		return
	_dismiss_popover()


func _deselect() -> void:
	_selected = ""
	_selected_day = -1
	_confirming = false
	_note_key = ""
	_note_day = -1
	_note_kind = 0


## The selected bar's dictionary, or {} when it is not drawn any more.
func _selected_bar() -> Dictionary:
	for row in _shown:
		for bar: Dictionary in row["bars"]:
			if bar["contract"] == _selected and bar["day"] == _selected_day and bar["active"]:
				return bar
	return {}


func _note_bar() -> Dictionary:
	for row in _shown:
		for bar: Dictionary in row["bars"]:
			var key: String = bar["contract"] if bar["contract"] != "" else bar["flight"]
			if key == _note_key and bar["day"] == _note_day and not bar["active"]:
				return bar
	return {}


## The line under the sheet while no flight is selected.
func _hint_text() -> String:
	return tr(
		# gdlint:ignore = max-line-length
		"Click a flight to move it or end its contract, or drag it to another gate. Active flights move from tomorrow."
	)


## The summary line and the inline popover for the selected or clicked bar.
func _show_actions() -> void:
	for child in _actions.get_children():
		_actions.remove_child(child)
		child.queue_free()
	var note_bar := _note_bar() if _note_key != "" else {}
	if not note_bar.is_empty():
		_show_disabled_popover(note_bar)
		return
	var bar := _selected_bar() if _selected != "" else {}
	if bar.is_empty():
		_popover.visible = false
		_summary.text = _hint_text()
		return
	var head := _bar_head_text(bar)
	_summary.text = head
	_popover_title.text = head
	if _confirming:
		_add_end_confirm()
	else:
		_add_move_choices(bar)
		var end := Button.new()
		end.name = "EndContract"
		end.text = tr("End", "button: end the contract")
		end.tooltip_text = tr("End this airline contract")
		end.focus_mode = Control.FOCUS_NONE
		end.pressed.connect(_on_end_pressed)
		_actions.add_child(end)
	_open_popover()


func _show_disabled_popover(bar: Dictionary) -> void:
	_summary.text = _hint_text()
	_popover_title.text = _bar_head_text(bar)
	var note := Label.new()
	note.name = "DisabledBarNote"
	if _note_kind == 1:
		note.text = tr("One-off flight — cannot move")
	elif _note_kind == 2:
		note.text = tr("One-off charter — cannot move")
	else:
		note.text = tr("Contract ended — cannot move")
	note.theme_type_variation = &"HudHint"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_actions.add_child(note)
	_open_popover()


func _open_popover() -> void:
	_popover.visible = true
	_place_popover()
	_place_popover.call_deferred()


func _target_bar() -> Button:
	if _note_key != "":
		return bar_button(_note_key, _note_day)
	if _selected != "":
		return bar_button(_selected, _selected_day)
	return null


func _place_popover() -> void:
	var bar := _target_bar()
	if bar == null or not _popover.visible:
		return
	var room_w := _overlay.size.x
	var card_w := minf(360.0, maxf(240.0, room_w - float(HudLayout.GAP) * 2.0))
	_popover.custom_minimum_size = Vector2(card_w, 0.0)
	var card := _popover.get_combined_minimum_size()
	_popover.size = card
	if room_w <= 0.0 or _overlay.size.y <= 0.0:
		return
	var overlay_inv := _overlay.get_global_transform_with_canvas().affine_inverse()
	var anchor := overlay_inv * _global_rect(bar)
	var room := Rect2(Vector2.ZERO, _overlay.size)
	var gap := float(HudLayout.GAP)
	var candidates: Array[Vector2] = [
		Vector2(anchor.position.x, anchor.end.y + gap),
		Vector2(anchor.position.x, anchor.position.y - gap - card.y),
		Vector2(anchor.end.x + gap, anchor.position.y),
		Vector2(anchor.position.x - gap - card.x, anchor.position.y),
	]
	for pos in candidates:
		if room.encloses(Rect2(pos, card)):
			_popover.position = pos
			return
	var low := room.position
	var high := (room.end - card).max(low)
	var preferred := (
		candidates[0]
		if anchor.end.y + gap + card.y <= room.end.y or anchor.position.y - gap - card.y < 0.0
		else candidates[1]
	)
	_popover.position = preferred.clamp(low, high)


static func _global_rect(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)


func _bar_at(pos: Vector2) -> Button:
	for bar in bar_buttons():
		if _global_rect(bar).has_point(pos):
			return bar
	return null


func _bar_head_text(bar: Dictionary) -> String:
	var bus_gate := String(bar.get("bus_gate", ""))
	var head := ""
	if bus_gate != "":
		head = tr("{label}  Remote {gate} · Bus {bus}", "remote stand name").format(
			{"label": bar["label"], "gate": bar["gate"], "bus": bus_gate}
		)
	else:
		head = tr("{label}  Gate {gate}", "gate name").format(
			{"label": bar["label"], "gate": bar["gate"]}
		)
	var next_gate := String(bar.get("next_gate", ""))
	if next_gate != "":
		var next_bus := String(bar.get("next_bus_gate", ""))
		return "%s · %s" % [head, _tomorrow_move_line(next_gate, next_bus)]
	return head


func _next_gate_suffix(next_gate: String, next_bus: String) -> String:
	if next_bus != "":
		return tr("→ Remote {stand} (Bus {bus}) tomorrow").format(
			{"stand": next_gate, "bus": next_bus}
		)
	if BusGatePairing.is_remote_stand_id(next_gate):
		return tr("→ Remote {stand} tomorrow").format({"stand": next_gate})
	return tr("→ Gate {gate} tomorrow").format({"gate": next_gate})


func _tomorrow_move_line(next_gate: String, next_bus: String) -> String:
	if next_bus != "":
		return tr("Tomorrow → Remote {stand} (Bus {bus})").format(
			{"stand": next_gate, "bus": next_bus}
		)
	if BusGatePairing.is_remote_stand_id(next_gate):
		return tr("Tomorrow → Remote {stand}").format({"stand": next_gate})
	return tr("Tomorrow → Gate {gate}").format({"gate": next_gate})


func _gate_display_name(gate_id: String) -> String:
	if BusGatePairing.is_remote_stand_id(gate_id):
		return tr("Remote {gate}", "remote stand name").format({"gate": gate_id})
	return tr("Gate {gate}", "gate name").format({"gate": gate_id})


func _add_move_choices(bar: Dictionary) -> void:
	var contract_id: String = bar["contract"]
	var current := BusGatePairing.stand_id_of(flights.contract_of(contract_id))
	var bar_gate := String(bar["gate"])
	var split := bar_gate != current
	var today := GameCalendar.day_of(clock.tick, clock.epoch)
	var occ := FlightTimetable.occurrence_id(contract_id, today)
	var today_active := flights.state_of(occ) > FlightSim.State.SCHEDULED
	if split:
		var status := Label.new()
		status.name = "MoveStatus"
		status.text = tr("Today's flight is active at {today}; future days use {future}.").format(
			{"today": _gate_display_name(bar_gate), "future": _gate_display_name(current)}
		)
		status.theme_type_variation = &"HudHint"
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_actions.add_child(status)
	var all_stands := flights.all_stand_ids()
	var note := Label.new()
	note.name = "MoveNote"
	if all_stands.size() <= 1 and not split:
		note.text = tr("No other gate exists")
		note.theme_type_variation = &"HudHint"
		_actions.add_child(note)
		return
	note.text = tr("Move future days to:") if (split or today_active) else tr("Move to:")
	_actions.add_child(note)
	for gate_id in all_stands:
		if gate_id == current and not split:
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var choice := Button.new()
		choice.name = "Move_%s" % gate_id
		choice.text = gate_id
		choice.focus_mode = Control.FOCUS_NONE
		if gate_id == current:
			var reason := tr("Current future gate (tomorrow+)")
			choice.disabled = true
			choice.tooltip_text = reason
			row.add_child(choice)
			var why := Label.new()
			why.name = "MoveReason_%s" % gate_id
			why.text = reason
			why.theme_type_variation = &"HudHint"
			why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			why.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(why)
		else:
			var problem := flights.reassign_problem(contract_id, gate_id)
			if problem == "":
				choice.pressed.connect(_on_move_pressed.bind(contract_id, gate_id))
				row.add_child(choice)
			else:
				var reason := PlannerDrag.refusal_text(flights, gate_id, problem)
				choice.disabled = true
				choice.tooltip_text = reason
				row.add_child(choice)
				var why := Label.new()
				why.name = "MoveReason_%s" % gate_id
				why.text = reason
				why.theme_type_variation = &"HudHint"
				why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				why.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				row.add_child(why)
		choice.theme_type_variation = GateColours.variation_of(gate_id)
		_actions.add_child(row)


func _add_end_confirm() -> void:
	var prompt := Label.new()
	prompt.name = "EndPrompt"
	prompt.text = DeparturesBoard.end_prompt(flights, _selected)
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_actions.add_child(prompt)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 6)
	var confirm := Button.new()
	confirm.name = "ConfirmEnd"
	confirm.text = tr("End contract")
	confirm.focus_mode = Control.FOCUS_NONE
	confirm.pressed.connect(_on_end_confirmed)
	buttons.add_child(confirm)
	var keep := Button.new()
	keep.name = "KeepContract"
	keep.text = tr("Keep", "button: keep the contract")
	keep.focus_mode = Control.FOCUS_NONE
	keep.pressed.connect(_on_end_kept)
	buttons.add_child(keep)
	_actions.add_child(buttons)


## Moves the contract, or says why not. A refusal keeps the choices open.
func _on_move_pressed(contract_id: String, gate_id: String) -> void:
	var outcome := DeparturesBoard.move_outcome(flights, contract_id, gate_id)
	_message.text = outcome["text"]
	if outcome["moved"]:
		_deselect()
	_dirty = true
	_refresh()


## Asks "End this contract?", or shows why FlightSim refuses to end it.
func _on_end_pressed() -> void:
	var refusal := DeparturesBoard.end_refusal_words(flights, _selected)
	_message.text = refusal
	_confirming = refusal == ""
	_dirty = true
	_refresh()


func _on_end_confirmed() -> void:
	_message.text = DeparturesBoard.end_outcome(flights, _selected)
	_deselect()
	_dirty = true
	_refresh()


func _on_end_kept() -> void:
	_confirming = false
	_message.text = ""
	_dirty = true
	_refresh()
