class_name PassengerInspect
extends PanelContainer
## The inspect card of the followed passenger (HUD 4/7, decision passenger-
## inspect-thoughts-recorded-at-sim-outcomes-saved-pin-marks-where), docked
## bottom-right via BottomDocks (RIGHT_FLOOR_GROUP). Live status (stage, flight, mood, hunger,
## toilet need, boredom, and on their own line whether it runs late and what
## holds it up right now, both when both hold) is kept apart from its thoughts
## (PassengerThoughts), newest first, one button each, coral for a bad thought
## and green for a good one.
##
## Under the name come the trip line (how they arrived and what they hope to
## buy, PassengerTrip) and the bag line (carry-on, liquids and the checked bag,
## PassengerBags). The name is PassengerNames.name_of(), made from the id and
## never saved (decision follow-invitation-and-passenger-card-a-click-a-
## passenger-fir).
##
## Clicking a thought glides the camera to the cell where the passenger was,
## which stops the follow, and pins it (ThoughtMarker) until another thought
## is clicked, the passenger is deselected or a game is loaded; a line under
## the thoughts says the pin shows where the passenger was. The passenger's
## name follows the passenger again. A thought with no cell pins nothing.

enum Need { MOOD, FOOD, TOILET, FUN }

## FollowCard width cap kept here for PassengerHud compatibility.
const MAX_W := 420.0
## Bottom clearance above the centred CategoryBar; kept for test compatibility.
const BOTTOM := BuildMenu.MARGIN + BuildMenu.BAR_H + BuildMenu.GAP

const NEED_GOOD_MIN := 0.60
const NEED_AMBER_MIN := 0.35
const NEED_BAR_HEIGHT := 12.0
const NEED_BAR_RADIUS := 5
const NEED_BAR_BORDER := 2
const NEED_INK := Color(0.1, 0.13, 0.26, 1.0)
const NEED_TRACK_COLOR := Color(0.87, 0.85, 0.81, 1.0)
const NEED_GOOD_COLOR := Color(0.35, 0.78, 0.45, 1.0)
const NEED_AMBER_COLOR := Color(0.95, 0.72, 0.2, 1.0)
const NEED_URGENT_COLOR := Color(0.92, 0.42, 0.38, 1.0)
const NEED_ORDER: Array[Need] = [Need.MOOD, Need.FOOD, Need.TOILET, Need.FUN]
const NEED_NODE_NAMES := {
	Need.MOOD: ["MoodNeed", "MoodLabel", "MoodBar"],
	Need.FOOD: ["FoodNeed", "FoodLabel", "FoodBar"],
	Need.TOILET: ["ToiletNeed", "ToiletLabel", "ToiletBar"],
	Need.FUN: ["FunNeed", "FunLabel", "FunBar"],
}

var sim: PassengerSim
var views: PassengerViews
var camera: TycoonCamera
var flights: FlightSim
var clock: SimClock
## Where the checked bag is; null leaves the checked bag out of the bag line.
var baggage: BaggageSim
## The pin; PassengerHud puts it in the world.
var marker := ThoughtMarker.new()
## The selected built item's rows, shown in place of the passenger's while an
## item is selected (BuiltItemCard); PassengerHud wires its selection.
var built_card := BuiltItemCard.new()
## Move and Delete under the item card (BuiltItemActions).
var actions := BuiltItemActions.new()

var _scroll := ScrollContainer.new()
var _root := VBoxContainer.new()
var _passenger_rows := VBoxContainer.new()
var _name := Button.new()
var _vip := Label.new()
var _annoyed := Label.new()
var _trip := Label.new()
var _bags := Label.new()
var _stage := Label.new()
var _flight := Label.new()
var _needs_grid := GridContainer.new()
var _need_cells: Dictionary = {}
var _need_labels: Dictionary = {}
var _need_bars: Dictionary = {}
var _need_fills: Dictionary = {}
var _now := Label.new()
var _heading := Label.new()
var _rows: Array[Button] = []
var _marked := Label.new()
## The passenger the pin belongs to, 0 for none.
var _marked_id := 0
var _marked_text := ""
var _fitting := false
var _hidden_by_fit := false


func _init() -> void:
	name = "PassengerInspect"
	visible = false
	theme = BuildMenu.HUD_THEME
	# Docks bottom-right; AlertStack stops GROUP_GAP above visible RIGHT_FLOOR_GROUP cards.
	add_to_group(BottomDocks.RIGHT_FLOOR_GROUP)
	_scroll.name = "InspectScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_scroll)
	_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root.minimum_size_changed.connect(_on_root_min_size_changed)
	_scroll.add_child(_root)
	_root.add_child(built_card)
	actions.card = built_card
	_root.add_child(actions)
	var column := _passenger_rows
	column.add_theme_constant_override("separation", 2)
	_root.add_child(column)
	_name.name = "PassengerName"
	_name.focus_mode = Control.FOCUS_NONE
	_name.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_name.theme_type_variation = &"HudButtonTeal"
	_name.tooltip_text = tr("Follow this passenger")
	_name.pressed.connect(press_name)
	column.add_child(_name)
	_annoyed.name = "AnnoyedBadge"
	_annoyed.text = tr("Annoyed")
	_annoyed.theme_type_variation = &"HudProblemText"
	_annoyed.visible = false
	_trip.name = "PassengerTrip"
	_bags.name = "PassengerBags"
	for label in [_vip, _annoyed, _trip, _bags, _stage, _flight]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		column.add_child(label)
	_init_needs_grid(column)
	_now.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_now.theme_type_variation = &"HudProblemText"
	column.add_child(_now)
	_heading.text = tr("Thoughts")
	_heading.theme_type_variation = &"HudSmall"
	column.add_child(_heading)
	for i in PassengerThoughts.CAP:
		var row := Button.new()
		row.name = "Thought%d" % i
		row.focus_mode = Control.FOCUS_NONE
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.tooltip_text = tr("Show where this happened")
		row.pressed.connect(press_thought.bind(i))
		column.add_child(row)
		_rows.append(row)
	_marked.theme_type_variation = &"HudHint"
	_marked.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_marked)


func _init_needs_grid(column: Control) -> void:
	_needs_grid.name = "NeedsGrid"
	_needs_grid.columns = 2
	_needs_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_needs_grid.add_theme_constant_override("h_separation", 10)
	_needs_grid.add_theme_constant_override("v_separation", 4)
	column.add_child(_needs_grid)
	var track_style := _make_need_style(NEED_TRACK_COLOR)
	for need in NEED_ORDER:
		var names: Array = NEED_NODE_NAMES[need]
		var cell := VBoxContainer.new()
		cell.name = names[0]
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.mouse_filter = Control.MOUSE_FILTER_PASS
		cell.add_theme_constant_override("separation", 1)
		var lbl := Label.new()
		lbl.name = names[1]
		lbl.theme_type_variation = &"HudSmall"
		lbl.add_theme_font_size_override("font_size", HudLayout.CAPTION)
		lbl.text = _need_label_text(need)
		cell.add_child(lbl)
		var bar := ProgressBar.new()
		bar.name = names[2]
		bar.show_percentage = false
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.step = 0.01
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.custom_minimum_size = Vector2(0.0, NEED_BAR_HEIGHT)
		bar.mouse_filter = Control.MOUSE_FILTER_PASS
		var fill := _make_need_style(NEED_GOOD_COLOR)
		bar.add_theme_stylebox_override("background", track_style)
		bar.add_theme_stylebox_override("fill", fill)
		cell.add_child(bar)
		_needs_grid.add_child(cell)
		_need_cells[need] = cell
		_need_labels[need] = lbl
		_need_bars[need] = bar
		_need_fills[need] = fill


static func _make_need_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_width_left = NEED_BAR_BORDER
	style.border_width_top = NEED_BAR_BORDER
	style.border_width_right = NEED_BAR_BORDER
	style.border_width_bottom = NEED_BAR_BORDER
	style.border_color = NEED_INK
	style.corner_radius_top_left = NEED_BAR_RADIUS
	style.corner_radius_top_right = NEED_BAR_RADIUS
	style.corner_radius_bottom_right = NEED_BAR_RADIUS
	style.corner_radius_bottom_left = NEED_BAR_RADIUS
	return style


func _ready() -> void:
	fit()
	get_viewport().size_changed.connect(fit)
	var menu := get_node_or_null("../../BuildMenu") as BuildMenu
	if menu != null and menu.is_node_ready():
		menu.bar().minimum_size_changed.connect(fit)
		if menu.tray() != null:
			menu.tray().visibility_changed.connect(fit)
		if menu.status_card() != null:
			menu.status_card().visibility_changed.connect(fit)
		menu.staff_toggled.connect(_on_staff_toggled)
	var panel := get_node_or_null("../../StaffPanel") as StaffPanel
	if panel != null and panel.card() != null:
		panel.card().resized.connect(fit)
	var alerts := get_node_or_null("../AlertStack") as AlertStack
	if alerts != null:
		alerts.tray_toggled.connect(fit.unbind(1))


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_retranslate()


func _retranslate() -> void:
	_name.tooltip_text = tr("Follow this passenger")
	_annoyed.text = tr("Annoyed")
	for need in NEED_ORDER:
		(_need_labels[need] as Label).text = _need_label_text(need)
	for row in _rows:
		row.tooltip_text = tr("Show where this happened")
	refresh()


func _on_staff_toggled(_open: bool) -> void:
	fit()


func _on_root_min_size_changed() -> void:
	if visible and not _fitting:
		fit()


## Bottom-right, clear of CategoryBar, BuildTray, StaffCard, and DebugCorner/DebugPanel,
## growing upward via BottomDocks' right-floor coordinator and scrolling cleanly
## below the top-right rail when constrained.
func fit() -> void:
	if _fitting or not is_inside_tree():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	_fitting = true
	var layer := viewport.get_visible_rect().size
	var menu := get_node_or_null("../../BuildMenu") as BuildMenu
	var clearance := BottomDocks.menu_clearance(menu, layer)
	var width := float(HudLayout.RAIL_W)
	var bottom := BottomDocks.right_floor_bottom(
		get_tree(),
		layer,
		width,
		clearance["bar_w"],
		clearance["tray_open"],
		clearance["stack_top"],
		self
	)
	var prev_bottom := offset_bottom
	custom_minimum_size = Vector2(width, 0.0)
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	var floor_y := layer.y - bottom
	var ceiling := BottomDocks.right_ceiling(get_tree())
	var avail := floor_y - ceiling
	var panel_style := get_theme_stylebox("panel")
	var chrome_y := panel_style.get_minimum_size().y if panel_style != null else 0.0
	var min_usable := chrome_y + float(HudLayout.BUTTON_H)
	if avail < min_usable:
		if visible:
			_hidden_by_fit = true
			visible = false
		_scroll.custom_minimum_size.y = 0.0
		offset_right = -float(HudLayout.MARGIN)
		offset_left = -float(HudLayout.MARGIN) - width
		offset_bottom = -bottom
		offset_top = -bottom
		_fitting = false
		return
	if _hidden_by_fit:
		_hidden_by_fit = false
		visible = _selected() != null or built_card.visible
	var scroll_changed := _sync_scroll(avail, chrome_y)
	if scroll_changed or not is_equal_approx(prev_bottom, -bottom):
		reset_size()
	var card_h := minf(get_combined_minimum_size().y, avail)
	offset_right = -float(HudLayout.MARGIN)
	offset_left = -float(HudLayout.MARGIN) - width
	offset_bottom = -bottom
	offset_top = -bottom - card_h
	_fitting = false


func _sync_scroll(avail: float, chrome_y: float) -> bool:
	var content_h := _root.get_combined_minimum_size().y
	var wanted := minf(content_h, maxf(0.0, avail - chrome_y))
	if is_equal_approx(_scroll.custom_minimum_size.y, wanted):
		return false
	_scroll.custom_minimum_size.y = wanted
	return true


## Shows the selected passenger, or the selected built item (BuiltItemCard), or
## hides the card with neither (a car or taxi followed on the landside clears
## the passenger selection). A pin of a
## passenger no longer selected is cleared.
func refresh() -> void:
	var p := _selected()
	if _marked_id != 0 and (p == null or p.id != _marked_id):
		clear_marker()
	built_card.refresh()
	actions.refresh()
	_passenger_rows.visible = p != null
	_hidden_by_fit = false
	visible = p != null or built_card.visible
	if p == null:
		fit()
		return
	_name.text = PassengerNames.name_of(p.id)
	_vip.text = _vip_line(p)
	_vip.visible = _vip.text != ""
	var annoyed := not p.is_done() and PassengerSim.is_annoyed(p)
	_annoyed.text = tr("Annoyed")
	_annoyed.visible = annoyed
	_trip.text = PassengerTrip.line(p)
	_bags.text = PassengerBags.line(p, baggage)
	_stage.text = PassengerHud.stage_text(sim, p)
	_flight.text = _flight_line(p)
	_refresh_needs(p)
	_now.text = now_line(sim, p)
	_now.visible = _now.text != ""
	var entries := PassengerThoughts.entries(p)
	_heading.text = tr("Thoughts") if not entries.is_empty() else tr("Thoughts: none yet")
	for i in _rows.size():
		var row := _rows[i]
		row.visible = i < entries.size()
		if not row.visible:
			continue
		var entry := entries[i]
		row.text = tr("{thought} · {age}").format(
			{"thought": entry["text"], "age": _age(entry["tick"])}
		)
		row.theme_type_variation = &"HudButtonGreen" if entry["positive"] else &"HudButtonCoral"
	_marked.text = _marked_text
	_marked.visible = _marked_text != ""
	fit()


## A click on the `index`th thought, newest first: glides the camera to the
## cell where the passenger was, ending the follow, and pins it. False when
## there is no such thought or it has no cell.
func press_thought(index: int) -> bool:
	var p := _selected()
	if p == null:
		return false
	var entries := PassengerThoughts.entries(p)
	if index < 0 or index >= entries.size():
		return false
	var entry := entries[index]
	var cell: Vector2i = entry["cell"]
	if cell == Passenger.NO_CELL:
		return false
	var point := sim.grid.cell_to_world(cell)
	marker.show_at(point, entry["positive"])
	_marked_id = p.id
	_marked_text = tr("The pin shows where they were at {time}").format(
		{"time": GameCalendar.clock_text(entry["tick"], clock.epoch)}
	)
	if camera != null:
		camera.glide_to(point, minf(camera.distance, AlertStack.JUMP_DISTANCE))
	refresh()
	return true


## A click on the passenger's name: the camera follows the passenger again.
func press_name() -> void:
	if camera != null and _selected() != null:
		camera.follow(views.follow_anchor)


func clear_marker() -> void:
	marker.clear()
	_marked_id = 0
	_marked_text = ""


## A finished load (SaveGame.loaded): a pin from before it is cleared.
func on_loaded(ok: bool) -> void:
	if ok:
		clear_marker()


## Lateness and the current obstruction, each on its own: "Running late",
## 'Stuck: "Queue full"' or both, "" for neither or once the journey ended.
## The obstruction's words are the speech bubble's (PassengerSim.bubble_text(),
## which shows the obstruction alone when both hold).
static func now_line(passenger_sim: PassengerSim, p: Passenger) -> String:
	if p.is_done():
		return ""
	var parts := PackedStringArray()
	if p.late:
		parts.append(TranslationServer.translate("Running late"))
	if p.stuck != Passenger.Stuck.NONE:
		var stuck := TranslationServer.translate('Stuck: "{reason}"')
		parts.append(stuck.format({"reason": BubbleWords.say(passenger_sim.bubble_text(p))}))
	elif SecuritySearchReasons.is_active(p):
		var search := TranslationServer.translate('Security search: "{reason}"')
		parts.append(search.format({"reason": BubbleWords.say(SecuritySearchReasons.bubble_of(p))}))
	return "   ".join(parts)


func now_text() -> String:
	return _now.text if _now.visible else ""


func name_text() -> String:
	return _name.text


## "VIP for today's 15:15 flight" while an accepted VIP incident marked the
## passenger, else "" (the crown over their head, VipMarker).
func vip_text() -> String:
	return _vip.text if _vip.visible else ""


## The trip line: how the passenger arrived and what they hope to buy.
func trip_text() -> String:
	return _trip.text


## The bag line: carry-on, liquids and the checked bag.
func bags_text() -> String:
	return _bags.text


func needs_grid() -> GridContainer:
	return _needs_grid


func need_cell(need: Need) -> Control:
	return _need_cells[need] as Control


func need_label(need: Need) -> Label:
	return _need_labels[need] as Label


func need_bar(need: Need) -> ProgressBar:
	return _need_bars[need] as ProgressBar


func need_fill_color(need: Need) -> Color:
	return (_need_fills[need] as StyleBoxFlat).bg_color


## Normalized 0..1 satisfaction value for `need`: 1.0 = happy/satisfied, 0.0 = urgent.
static func need_fill(need: Need, p: Passenger) -> float:
	match need:
		Need.MOOD:
			return clampf(float(p.mood) / 100.0, 0.0, 1.0)
		Need.FOOD:
			return clampf(1.0 - float(p.hunger) / 100.0, 0.0, 1.0)
		Need.TOILET:
			return clampf(1.0 - float(p.toilet_need) / 100.0, 0.0, 1.0)
		Need.FUN:
			return clampf(1.0 - float(p.boredom) / 100.0, 0.0, 1.0)
	return 0.0


static func need_color(fill: float) -> Color:
	if fill >= NEED_GOOD_MIN:
		return NEED_GOOD_COLOR
	if fill >= NEED_AMBER_MIN:
		return NEED_AMBER_COLOR
	return NEED_URGENT_COLOR


func _is_need_visible(need: Need) -> bool:
	if need == Need.FOOD:
		return sim != null and sim.cafes != null and sim.cafes.hunger_enabled
	return true


func _need_label_text(need: Need) -> String:
	match need:
		Need.MOOD:
			return tr("Mood")
		Need.FOOD:
			return tr("Food")
		Need.TOILET:
			return tr("Toilet")
		Need.FUN:
			return tr("Fun")
	return ""


func _need_tooltip(need: Need, p: Passenger, fill: float) -> String:
	var tip := ""
	match need:
		Need.MOOD:
			var pct := clampi(p.mood, 0, 100)
			tip = (
				tr("Mood: {mood}% (Annoyed)").format({"mood": pct})
				if PassengerSim.is_annoyed(p)
				else tr("Mood: {mood}%").format({"mood": pct})
			)
		Need.FOOD:
			tip = (
				tr("Food: satisfied")
				if fill >= NEED_GOOD_MIN
				else (tr("Food: getting hungry") if fill >= NEED_AMBER_MIN else tr("Food: hungry"))
			)
		Need.TOILET:
			tip = (
				tr("Toilet: fine")
				if fill >= NEED_GOOD_MIN
				else (
					tr("Toilet: getting full") if fill >= NEED_AMBER_MIN else tr("Toilet: urgent")
				)
			)
		Need.FUN:
			tip = (
				tr("Fun: entertained")
				if fill >= NEED_GOOD_MIN
				else (tr("Fun: getting bored") if fill >= NEED_AMBER_MIN else tr("Fun: bored"))
			)
	return tip


func _refresh_needs(p: Passenger) -> void:
	for need in NEED_ORDER:
		var cell := _need_cells[need] as Control
		var shown := _is_need_visible(need)
		cell.visible = shown
		if not shown:
			continue
		var lbl := _need_labels[need] as Label
		lbl.text = _need_label_text(need)
		var fill := need_fill(need, p)
		var bar := _need_bars[need] as ProgressBar
		bar.value = fill
		var style := _need_fills[need] as StyleBoxFlat
		style.bg_color = need_color(fill)
		var tip := _need_tooltip(need, p, fill)
		bar.tooltip_text = tip
		cell.tooltip_text = tip


func flight_text() -> String:
	return _flight.text


## The thought buttons' texts, newest first, for the shown thoughts only.
func row_texts() -> PackedStringArray:
	var out := PackedStringArray()
	for row in _rows:
		if row.visible:
			out.append(row.text)
	return out


## What the pin is, while one is shown, else "".
func marked_text() -> String:
	return _marked_text


## True while a passenger (not a built item) is selected: the card that makes
## the departures list step aside.
func shows_passenger() -> bool:
	return _selected() != null


func _selected() -> Passenger:
	if sim == null or views == null or views.selected_id == 0:
		return null
	return sim.get_passenger(views.selected_id)


func _vip_line(p: Passenger) -> String:
	if views == null or views.incidents == null or clock == null:
		return ""
	var plan := views.incidents.vip_plan_of(p.id)
	return IncidentCopy.vip_line(plan, clock.tick, clock.epoch) if not plan.is_empty() else ""


## "Flight Sunhop Lisbon, doors close 10:40": the time the Departures list shows
## (user ruling 2026-11-13). Once the flight is gone from the schedule there is
## no time to give, so only the flight shows.
func _flight_line(p: Passenger) -> String:
	var title := FlightResultPanel.title_for(flights, p.flight_id)
	if p.is_arriving():
		return tr("Arrived on {title}").format({"title": title})
	var doors := flights.doors_close_tick(p.flight_id) if flights != null else -1
	if doors < 0:
		return tr("Flight {title}").format({"title": title})
	return tr("Flight {title}, doors close {time}").format(
		{"title": title, "time": GameCalendar.clock_text(doors, clock.epoch)}
	)


func _age(tick: int) -> String:
	if clock == null:
		return ""
	@warning_ignore("integer_division")
	var minutes := maxi(clock.tick - tick, 0) / GameCalendar.TICKS_PER_MINUTE
	if minutes == 0:
		return tr("just now")
	return tr_n("{minutes} min ago", "{minutes} min ago", minutes).format({"minutes": minutes})
