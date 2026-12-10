class_name AlertStack
extends VBoxContainer
## The right rail (HUD 3/7, decision hud-grid-and-rails-one-spacing-grid-
## centred-top-row-right-ra, parts 3 and 5): under the clock panel (`above`),
## GROUP_GAP down and RAIL_W wide on the right margin, an Alerts header row,
## then the rail's cards, newest first. At most MAX_CARDS are drawn, and fewer
## when they would run into the build tray; a '+N more' button counts the
## rest and opens the history tray.
##
## Two kinds of card share the rail. Alert cards (HUD 1/7, decision hud-steal-
## list-self-clearing-alert-cards-money-hover-departu) are one per problem that
## is true right now, each clearing itself when its cause is solved
## (AlertBoard). The causes are a full check-in or security queue, passengers
## with no walkable route, passengers waiting for a gate place, stations closed
## with nobody on duty or with a staff spot staff cannot use (AlertSources)
## and a dirty terminal (DirtyAlert). Clicking one glides the camera to the
## problem; the next click goes to the next place with the same problem.
## Notices are cards another part of the HUD posts (post_notice()): the flight
## result card (green) and the Offers panel's rating warning and ended-contract
## notices (coral, HUD 6/7). A notice leaves after its
## seconds of real time (counted every rendered frame, also while the game is
## paused, and at any game speed), on a click, or when its poster drops it, and
## its words stay in the history.
##
## The camera puts its focus in the middle of the screen share the open panels
## leave free (PanelRoom, decision panel-room-as-built-camera-frames-the-
## terminal-in-the-screen), and the rail's drawn cards and open tray count as
## such a panel (room_rect()), so a jump lands beside the rail, not under it.
## They are not one of PanelRoom's open-or-closed panels: a card coming or
## going shifts the view a little and never zooms it.
##
## The "Alerts" button opens the history tray in the cards' place: every card
## that came up and every notice, newest first, and the on/off switch for the
## alert cards (decision optional-hud-pieces-keep-their-on-off-setting-in-user-
## hud-se, key SETTING_KEY, on by default). Off hides the alert cards but not
## the notices; the history still fills. Alerts are never saved: a load or a
## new world starts the rail again (reset()).
##
## The airport-closed banner (StaffPanel's hint card) is not on the rail: it
## guides the opening rather than reporting a problem that comes and goes, and
## sits in its own place away from the right edge.

## A card was clicked and the camera sent to `target`.
signal jumped(target: Vector3)
## The self-clearing late-runner card was clicked; carries the tightest flight id.
signal late_card_pressed(flight_id: String)
## The subtle charter-gap chip was clicked; opens OfferPanel.
signal charter_card_pressed
## The subtle airline-offers opportunity card was clicked; opens OfferPanel.
signal offers_card_pressed
## A ramp-agent shortage alert was clicked; opens StaffPanel on Role.RAMP.
signal staff_card_pressed(role: StaffMember.Role)
## A cause transitioned from inactive to active on the board.
signal alert_raised(key: StringName)
## reset() has dropped every card and notice; a poster of notices posts again.
signal reset_done
## The alert history tray opened or closed.
signal tray_toggled(open: bool)

const SETTING_KEY := "alert_cards"
## The group the rail joins, so the Offers panel (a sibling layer) can find it.
const GROUP := &"alert_stack"
## The distance a jump zooms in to; a camera already closer keeps its distance.
const JUMP_DISTANCE := 30.0
## The most history lines the tray shows; AlertBoard keeps HISTORY_CAP.
const TRAY_LINES := 12
## The most cards the rail draws; the rest count into '+N more'.
const MAX_CARDS := 4
## Container sorts per measurement: a wrapped label's height follows the width
## the last sort gave it, which can change the card's own minimum size.
const LAYOUT_PASSES := 3
## A card's rail key and its arrival number (newest is highest), kept on the card.
const META_KEY := &"rail_key"
const META_SEQ := &"rail_seq"

## The passenger sim the causes are read from. A different sim is a different
## world, so the stack starts again.
var sim: PassengerSim:
	set(value):
		sim = value
		_dirty.sim = value
		reset()
## The camera a click sends; without one a click only emits `jumped`.
var camera: TycoonCamera
## The clock panel the rail hangs under; without one the rail starts on the
## top margin.
var above: Control
## Where the on/off choice is kept; tests use their own file.
var settings_path := HudFlagSetting.PATH
## How many times the passengers were scanned for the no-route cause. It is read
## once per sim tick and kept (refresh() runs every rendered frame, also while
## paused); tests count it. The queue-full cause is read on every refresh: it
## is cheap, and a paused build session changes it without a tick.
var scans := 0
## How many times a card was measured (_card_height()); a steady rail measures
## none. Tests count it.
var measures := 0
## True while something covers the stack's place (the open offer sheet); the
## stack stays down then and comes back when it is false.
var covered := Callable()
## True while the build item tray is open; the rail then stops above the tray
## stack instead of the category bar. PassengerHud sets it from BuildMenu.
var build_tray_open := Callable()
## Returns the open build tray stack's current height from the bottom edge
## (BuildMenu.stack_top()); without it the stack's usual height is used.
var build_stack_top := Callable()
var baggage: BaggageSim
var ramp_dispatch: RampDispatch
var flights: FlightSim
var offer_desk: OfferDesk
## When valid and returning true (e.g. DeparturesPanel visible), suppresses the
## self-clearing late-runner card so it clears immediately.
var late_suppressed := Callable()
## When valid, returns true while unreviewed daily/refill airline offers await.
var offers_unseen := Callable()

var _board := AlertBoard.new()
var _dirty := DirtyAlert.new()
var _cards_on := true
var _header := HBoxContainer.new()
var _cards := VBoxContainer.new()
var _more := Button.new()
var _tray := PanelContainer.new()
var _tray_title := Label.new()
var _tray_scroll := ScrollContainer.new()
var _tray_lines := VBoxContainer.new()
var _tray_button := Button.new()
var _toggle := CheckButton.new()
var _shown_revision := -1
## The no-route cause read at _scanned_tick; -1 means none kept.
var _route_causes: Array[Dictionary] = []
var _gate_causes: Array[Dictionary] = []
var _gate_seat_causes: Array[Dictionary] = []
var _gate_seating_key: Array = []
var _staff_causes: Array[Dictionary] = []
var _ramp_causes: Array[Dictionary] = []
var _security_causes: Array[Dictionary] = []
var _security_key: Array = []
var _late_key := []
var _late_causes: Array[Dictionary] = []
var _late_flight := ""
var _scanned_tick := -1
## Key -> how many clicks its card has had, to step through its targets.
var _clicks: Dictionary = {}
## Key -> {card, left}: each notice up and the real seconds it has left (INF
## for one that stays until clicked).
var _notices: Dictionary = {}
var _next_seq := 0
var _hidden := 0
## Card instance id -> its measured height at the rail's width.
var _heights: Dictionary = {}
## True when the cards changed since the last layout; _layout_key holds what
## else that layout was decided from.
var _layout_dirty := true
var _layout_key: Array = []


func _ready() -> void:
	name = "AlertStack"
	add_to_group(GROUP)
	theme = BuildMenu.HUD_THEME
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 1.0
	anchor_right = 1.0
	offset_right = -HudLayout.MARGIN
	offset_left = -HudLayout.MARGIN - HudLayout.RAIL_W
	offset_top = HudLayout.MARGIN
	grow_vertical = Control.GROW_DIRECTION_END
	_cards_on = HudFlagSetting.load_boot_flag(settings_path, SETTING_KEY, true, "AlertStack")
	if baggage == null:
		baggage = get_node_or_null("../../BaggageSim") as BaggageSim
	if ramp_dispatch == null:
		ramp_dispatch = get_node_or_null("../../RampDispatch") as RampDispatch
	_build()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_retranslate()


func _process(delta: float) -> void:
	if not is_inside_tree():
		return
	advance(delta)


## The DirtyAlert cause, for tests and probes.
func dirty_source() -> DirtyAlert:
	return _dirty


## The rule holding the cards and the history, for tests and probes.
func board() -> AlertBoard:
	return _board


## Drops every card, notice and the history, as for a new world.
func reset() -> void:
	_dirty.reset()
	_board.reset()
	_clicks.clear()
	for key: StringName in _notices.keys():
		drop_notice(key)
	_late_key = []
	_late_causes.clear()
	_late_flight = ""
	_gate_seat_causes.clear()
	_gate_seating_key = []
	_security_causes.clear()
	_security_key = []
	_scanned_tick = -1
	_shown_revision = _board.revision
	_sync_cards()
	_sync_tray()
	reset_done.emit()


## Reads every cause, updates the cards and the tray. Does nothing without a sim.
func refresh() -> void:
	if sim == null or not is_inside_tree():
		return
	_dirty.refresh()
	var tick_advanced := sim.tick != _scanned_tick
	var seat_key := [
		sim.get_instance_id(),
		sim.env_revision,
		TranslationServer.get_locale(),
	]
	if tick_advanced:
		_scanned_tick = sim.tick
		scans += 1
		_route_causes = AlertSources.no_route(sim)
		_gate_causes = AlertSources.gate_full(sim)
		_gate_seat_causes = AlertSources.gate_seating(sim)
		_gate_seating_key = seat_key
		_staff_causes = AlertSources.closed_stations(sim)
		_ramp_causes = AlertSources.ramp(sim, baggage, ramp_dispatch)
	elif seat_key != _gate_seating_key:
		_gate_seating_key = seat_key
		_gate_seat_causes = AlertSources.gate_seating(sim)
	var resolved_flights := flights if flights != null else sim.flights
	var sec_key := [
		sim.get_instance_id(),
		sim.grid.grid_id() if sim.grid != null else 0,
		sim.env_revision,
		resolved_flights != null and resolved_flights.opened_tick >= 0,
		TranslationServer.get_locale(),
	]
	if sec_key != _security_key:
		_security_key = sec_key
		_security_causes = AlertSources.security_and_exit(sim, resolved_flights)
	elif tick_advanced:
		for cause: Dictionary in _security_causes:
			if cause.get("key") == AlertSources.NO_AIRSIDE_EXIT:
				cause["targets"] = AlertSources.airside_exit_targets(sim)
	var causes: Array[Dictionary] = []
	causes.append_array(AlertSources.queue_full(sim))
	causes.append_array(_route_causes)
	causes.append_array(_gate_causes)
	causes.append_array(_gate_seat_causes)
	causes.append_array(_staff_causes)
	causes.append_array(_ramp_causes)
	causes.append_array(_security_causes)
	causes.append_array(_dirty.cause())
	causes.append_array(_current_late_causes())
	causes.append_array(AlertSources.charter_gap(offer_desk, resolved_flights))
	var show_offers := not offers_unseen.is_valid() or bool(offers_unseen.call())
	causes.append_array(AlertSources.offers_available(offer_desk, resolved_flights, show_offers))
	var prev_active := {}
	for alert in _board.active():
		prev_active[alert["key"]] = true
	_board.update(causes, sim.tick)
	for alert in _board.active():
		var key: StringName = alert["key"]
		if not prev_active.has(key):
			alert_raised.emit(key)
	if _board.revision != _shown_revision:
		_shown_revision = _board.revision
		_sync_cards()
		_sync_tray()
	visible = not (covered.is_valid() and covered.call())
	_place()
	_layout_cards()


func _current_late_causes() -> Array[Dictionary]:
	if late_suppressed.is_valid() and bool(late_suppressed.call()):
		_late_flight = ""
		return []
	if sim._passengers.is_empty():
		_late_flight = ""
		_late_causes = []
		_late_key = []
		return _late_causes
	var resolved_flights := flights if flights != null else sim.flights
	var flight_key := resolved_flights.get_instance_id() if resolved_flights != null else 0
	var f_rev := int(resolved_flights._revision) if resolved_flights != null else 0
	var key := [
		sim.get_instance_id(),
		sim.tick,
		sim.revision,
		sim.env_revision,
		sim._staff_duty_rev,
		flight_key,
		f_rev,
		SecurityForecast.every_tick,
	]
	if key != _late_key:
		_late_key = key
		var info := sim.cached_tightest_late()
		if info.is_empty():
			_late_causes = []
		else:
			var pid: int = info["id"]
			var flight_id: String = info["flight"]
			var total: int = info["total"]
			var p := sim.get_passenger(pid)
			var targets: Array[Vector3] = []
			if p != null and sim.grid != null:
				var at := sim.world_position(p)
				targets.append(Vector3(at.x, 0.0, at.z))
			_late_causes = [
				{
					"key": LateCount.ALERT_KEY,
					"title": LateCount.text_for(total),
					"detail": LateCount._late_detail(resolved_flights, flight_id),
					"targets": targets,
					"flight": flight_id,
					"show_after": 0,
					"clear_after": 0,
				}
			]
	_late_flight = String(_late_causes[0].get("flight", "")) if not _late_causes.is_empty() else ""
	return _late_causes


## Puts `card` on the rail under `key`, newest first, replacing a notice up
## under the same key. The rail owns the card from here and frees it when it
## leaves: after `seconds` of real time (0 keeps it until clicked), on a left
## click, or on drop_notice(). `title` and `detail` go in the history now.
func post_notice(
	key: StringName, card: Control, seconds: float, title: String, detail: String
) -> void:
	drop_notice(key)
	card.set_meta(META_KEY, key)
	card.set_meta(META_SEQ, _take_seq())
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(_on_notice_input.bind(key))
	card.minimum_size_changed.connect(_on_card_resized.bind(card.get_instance_id()))
	card.tree_exiting.connect(_on_notice_exiting.bind(key, card.get_instance_id()))
	# Hidden until _layout_cards() has measured it and found it fits.
	card.visible = false
	_cards.add_child(card)
	var left := seconds if seconds > 0.0 else INF
	_notices[key] = {"card": card, "id": card.get_instance_id(), "left": left}
	_layout_dirty = true
	_board.note(key, title, detail, sim.tick if sim != null else 0)
	_sync_tray()
	_layout_cards()


## Takes the notice under `key` off the rail; its history line stays.
func drop_notice(key: StringName) -> void:
	if not _notices.has(key):
		return
	var card: Control = _notices[key]["card"]
	_notices.erase(key)
	# Hidden and freed at the end of the frame: this may run inside the card's
	# own input callback.
	card.visible = false
	card.queue_free()
	_heights.erase(card.get_instance_id())
	_layout_dirty = true
	_layout_cards()


## A posted card is leaving the tree: freed by the rail (drop_notice() has
## already let it go, so nothing matches) or from outside, which drops its
## notice here so nothing later touches a freed card. Only the dictionaries are
## touched; the next refresh lays the rail out again. A later card posted under
## the same key has another id and is kept.
func _on_notice_exiting(key: StringName, id: int) -> void:
	if _notices.has(key) and _notices[key]["id"] == id:
		_notices.erase(key)
	_heights.erase(id)
	_layout_dirty = true


## The card of the notice up under `key`, or null when none is up.
func notice_card(key: StringName) -> Control:
	return _notices[key]["card"] if _notices.has(key) else null


## Counts `seconds` of real time off every timed notice and takes down those
## whose time is up. _process calls it each frame; tests call it by hand.
func advance(seconds: float) -> void:
	for key: StringName in _notices.keys():
		var notice: Dictionary = _notices[key]
		notice["left"] -= seconds
		if notice["left"] <= 0.0:
			drop_notice(key)


## The rail keys of the cards drawn now, top to bottom (an alert card's cause
## key, a notice's key).
func shown_keys() -> Array[StringName]:
	var keys: Array[StringName] = []
	for card in _live_cards():
		if card.visible:
			keys.append(card.get_meta(META_KEY))
	return keys


## How many cards are on the rail but not drawn, as '+N more' shows.
func more_count() -> int:
	return _hidden


## The screen rectangle of the drawn cards, '+N more' and the open history
## tray, which the camera keeps its focus clear of (PanelRoom); empty while
## none is drawn. The header row is left out: it is always there and small.
func room_rect() -> Rect2:
	var rect := Rect2()
	if not is_visible_in_tree():
		return rect
	var parts: Array[Control] = [_tray, _more]
	parts.append_array(_live_cards())
	for part in parts:
		if part.is_visible_in_tree():
			var r := part.get_global_rect()
			rect = r if not rect.has_area() else rect.merge(r)
	return rect


## The keys of the alert cards up, in the order they came up (also while the
## cards are switched off).
func card_keys() -> Array[StringName]:
	var keys: Array[StringName] = []
	for alert in _board.active():
		keys.append(alert["key"])
	return keys


## The drawn card for `key`, or null.
func card_node(key: StringName) -> Control:
	return _cards.get_node_or_null(NodePath(_card_name(key))) as Control


## The card's title and detail as drawn, one per line; "" without a card.
func card_text(key: StringName) -> String:
	var card := card_node(key)
	if card == null:
		return ""
	var title := card.find_child("Title", true, false) as Label
	var detail := card.find_child("Detail", true, false) as Label
	return "%s\n%s" % [title.text, detail.text]


## A click on the card for `key`: follows the tightest late passenger for
## LATE_RUNNERS when connected, else glides the camera to its next target and
## emits `jumped`. False when no card is up for it or it has no action/place.
func press_card(key: StringName) -> bool:
	var alert := _board.alert(key)
	if alert.is_empty():
		return false
	var targets: Array = alert["targets"]
	if key == AlertSources.CHARTER_GAP or key == AlertSources.OFFERS_AVAILABLE:
		var sig := charter_card_pressed if key == AlertSources.CHARTER_GAP else offers_card_pressed
		if sig.get_connections().size() > 0:
			sig.emit()
			return true
		return false
	if _try_panel_card(key, alert, targets):
		return true
	if targets.is_empty():
		return false
	var clicks: int = _clicks.get(key, 0)
	_clicks[key] = clicks + 1
	var target: Vector3 = targets[clicks % targets.size()]
	if camera != null:
		camera.glide_to(target, minf(camera.distance, JUMP_DISTANCE))
	jumped.emit(target)
	return true


func _try_panel_card(key: StringName, alert: Dictionary, targets: Array) -> bool:
	if key == AlertSources.RAMP_BAGGAGE or key == AlertSources.RAMP_PUSHBACK:
		if staff_card_pressed.get_connections().size() > 0:
			staff_card_pressed.emit(StaffMember.Role.RAMP)
			if not targets.is_empty():
				jumped.emit(targets[0])
			return true
	if key == LateCount.ALERT_KEY:
		var flight_id := _late_flight if _late_flight != "" else String(alert.get("flight", ""))
		if flight_id != "" and late_card_pressed.get_connections().size() > 0:
			late_card_pressed.emit(flight_id)
			if not targets.is_empty():
				jumped.emit(targets[0])
			return true
	return false


func cards_on() -> bool:
	return _cards_on


## Shows or hides the alert cards and saves the choice. The history fills
## either way, and notices show either way.
func set_cards_on(value: bool) -> void:
	_cards_on = value
	_toggle.set_pressed_no_signal(value)
	HudFlagSetting.save_flag(settings_path, SETTING_KEY, value, "AlertStack")
	_layout_cards()


func is_tray_open() -> bool:
	return _tray.visible


## Opens or closes the history tray, which takes the cards' place while open.
func set_tray_open(value: bool) -> void:
	_tray.visible = value
	_tray_button.set_pressed_no_signal(value)
	_layout_dirty = true
	tray_toggled.emit(value)
	_layout_cards()


## The history as the tray words it, newest first: when the card came up, its
## title and when it cleared ("still up" while it is); a notice's title and
## its words. Ticks from before the airport opened (`t < sim.clock.epoch`) use
## their own tick as the epoch, so they keep the `Day 1 06:00` clock they had
## while the calendar was held.
func history_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	var clock_epoch: int = sim.clock.epoch if sim != null and sim.clock != null else 0
	for entry in _board.history():
		var raised: int = entry["raised_tick"]
		var cleared: int = entry["cleared_tick"]
		var raised_epoch := mini(raised, clock_epoch)
		var when := tr("Day {day} {time}").format(
			{
				"day": GameCalendar.day_of(raised, raised_epoch) + 1,
				"time": GameCalendar.clock_text(raised, raised_epoch)
			}
		)
		if entry.get("notice", false):
			lines.append(
				tr("{when}  {title}\n{detail}").format(
					{"when": when, "title": entry["title"], "detail": entry["detail"]}
				)
			)
			continue
		var end := tr("still up")
		if cleared >= 0:
			var cleared_epoch := mini(cleared, clock_epoch)
			end = tr("cleared {time}").format(
				{"time": GameCalendar.clock_text(cleared, cleared_epoch)}
			)
		lines.append(
			tr("{when}  {title}, {end}").format({"when": when, "title": entry["title"], "end": end})
		)
	return lines


func _build() -> void:
	var header := _header
	header.name = "AlertsHeader"
	header.alignment = BoxContainer.ALIGNMENT_END
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.custom_minimum_size = Vector2(0.0, HudLayout.BUTTON_H)
	add_child(header)
	_tray_button.name = "AlertHistoryButton"
	_tray_button.text = tr("Alerts")
	_tray_button.toggle_mode = true
	_tray_button.focus_mode = Control.FOCUS_NONE
	_tray_button.tooltip_text = tr("Alert history and the on/off switch for alert cards")
	_tray_button.toggled.connect(set_tray_open)
	header.add_child(_tray_button)
	_cards.name = "AlertCards"
	_cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cards)
	_more.name = "AlertsMore"
	_more.visible = false
	_more.focus_mode = Control.FOCUS_NONE
	_more.size_flags_horizontal = Control.SIZE_SHRINK_END
	_more.custom_minimum_size = Vector2(0.0, HudLayout.BUTTON_H)
	_more.tooltip_text = tr("Open the alert history")
	_more.pressed.connect(set_tray_open.bind(true))
	add_child(_more)
	_tray.name = "AlertHistory"
	_tray.visible = false
	add_child(_tray)
	var column := VBoxContainer.new()
	_tray.add_child(column)
	_tray_title.name = "AlertHistoryTitle"
	_tray_title.text = tr("Alert history")
	_tray_title.theme_type_variation = &"HudCardName"
	column.add_child(_tray_title)
	_toggle.name = "AlertCardsToggle"
	_toggle.text = tr("Show alert cards")
	_toggle.focus_mode = Control.FOCUS_NONE
	_toggle.set_pressed_no_signal(_cards_on)
	_toggle.toggled.connect(set_cards_on)
	column.add_child(_toggle)
	_tray_scroll.name = "AlertHistoryScroll"
	_tray_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_tray_scroll)
	_tray_lines.name = "AlertHistoryLines"
	_tray_lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tray_scroll.add_child(_tray_lines)
	_sync_tray()


## Makes the drawn alert cards match the board's: new ones added, gone ones
## removed at once, words updated. Notices are left alone.
func _sync_cards() -> void:
	var keep := {}
	for alert in _board.active():
		var key: StringName = alert["key"]
		keep[_card_name(key)] = true
		var card := card_node(key)
		if card == null:
			card = _new_card(key)
			if alert.get("coral", false):
				card.theme_type_variation = &"HudCardCoral"
			elif alert.get("subtle", false):
				card.theme_type_variation = &"HudTopCard"
			_cards.add_child(card)
		var title := card.find_child("Title", true, false) as Label
		var detail := card.find_child("Detail", true, false) as Label
		if alert.get("subtle", false):
			title.theme_type_variation = &"HudCardName"
		elif alert.get("amber", false):
			title.theme_type_variation = &"HudAttentionText"
		else:
			title.theme_type_variation = &"HudProblemText"
		if title.text != alert["title"] or detail.text != alert["detail"]:
			_heights.erase(card.get_instance_id())
		title.text = alert["title"]
		detail.text = alert["detail"]
	for child in _cards.get_children():
		if not keep.has(String(child.name)) and not _notices.has(child.get_meta(META_KEY)):
			_cards.remove_child(child)
			child.queue_free()
			_heights.erase(child.get_instance_id())
	for key: StringName in _clicks.keys():
		if _board.alert(key).is_empty():
			_clicks.erase(key)
	var count := _board.active().size()
	_tray_button.text = (
		tr("Alerts") if count == 0 else tr("Alerts ({count})").format({"count": count})
	)
	_layout_dirty = true
	_layout_cards()


func _new_card(key: StringName) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = _card_name(key)
	card.visible = false
	card.set_meta(META_KEY, key)
	card.set_meta(META_SEQ, _take_seq())
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if key == LateCount.ALERT_KEY:
		card.tooltip_text = tr("Click to follow the tightest running-late passenger")
	elif key == AlertSources.CHARTER_GAP or key == AlertSources.OFFERS_AVAILABLE:
		card.tooltip_text = tr("Click to open Airline Contracts")
	elif key == AlertSources.RAMP_BAGGAGE or key == AlertSources.RAMP_PUSHBACK:
		card.tooltip_text = tr("Click to hire a ramp agent")
	else:
		card.tooltip_text = tr("Click to look at it")
	card.gui_input.connect(_on_card_input.bind(key))
	card.minimum_size_changed.connect(_on_card_resized.bind(card.get_instance_id()))
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(column)
	var title := Label.new()
	title.name = "Title"
	title.theme_type_variation = &"HudProblemText"
	var detail := Label.new()
	detail.name = "Detail"
	detail.theme_type_variation = &"HudSmall"
	for label in [title, detail]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(label)
	return card


func _sync_tray() -> void:
	for child in _tray_lines.get_children():
		_tray_lines.remove_child(child)
		child.queue_free()
	var lines := history_lines()
	if lines.is_empty():
		lines.append(tr("No alerts yet"))
	for line in lines.slice(0, TRAY_LINES):
		var label := Label.new()
		label.text = line
		label.theme_type_variation = &"HudHint"
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_tray_lines.add_child(label)


func _on_card_input(event: InputEvent, key: StringName) -> void:
	if _is_left_press(event):
		press_card(key)


func _on_notice_input(event: InputEvent, key: StringName) -> void:
	if _is_left_press(event):
		drop_notice(key)


static func _is_left_press(event: InputEvent) -> bool:
	var click := event as InputEventMouseButton
	return click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT


static func _card_name(key: StringName) -> String:
	return "AlertCard_%s" % key


## A card's height at the rail's width, drawn or not, kept until the card's
## minimum size changes. A hidden card is never laid out, and a wrapped label
## measures at its own current width, so the card is laid out for real: made
## visible for this call only (nothing is drawn before it is hidden again),
## sized RAIL_W wide and its containers sorted LAYOUT_PASSES times, each pass
## taking the minimum sizes the last one's widths gave. Any container works
## this way, a row of wrapped labels included.
func _card_height(card: Control) -> float:
	var id := card.get_instance_id()
	if _heights.has(id):
		return _heights[id]
	measures += 1
	var was := card.visible
	# Cards posted to the rail must not act on visibility_changed: this shows them.
	card.visible = true
	var parts: Array[Control] = [card]
	for node in card.find_children("*", "Control", true, false):
		parts.append(node as Control)
	for i in LAYOUT_PASSES:
		for part in parts:
			part.update_minimum_size()
		card.size = Vector2(HudLayout.RAIL_W, card.get_combined_minimum_size().y)
		for part in parts:
			if part is Container:
				part.notification(Container.NOTIFICATION_SORT_CHILDREN)
	for part in parts:
		part.update_minimum_size()
	var height := card.get_combined_minimum_size().y
	card.visible = was
	_heights[id] = height
	return height


## A card's minimum size changed (its words, or a real layout): measure it
## again on the next layout.
func _on_card_resized(id: int) -> void:
	_heights.erase(id)
	_layout_dirty = true


static func _newer(a: Control, b: Control) -> bool:
	return int(a.get_meta(META_SEQ)) > int(b.get_meta(META_SEQ))


func _take_seq() -> int:
	_next_seq += 1
	return _next_seq


## The rail's cards still up, alert cards and notices.
func _live_cards() -> Array[Control]:
	var cards: Array[Control] = []
	for child: Control in _cards.get_children():
		if not child.is_queued_for_deletion():
			cards.append(child)
	return cards


## Hangs the rail GROUP_GAP under the clock panel's laid-out bottom, so a
## panel that grows with the day's flights pushes it down.
func _place() -> void:
	var top := float(HudLayout.MARGIN)
	if (
		above != null
		and is_instance_valid(above)
		and above.is_inside_tree()
		and above.is_visible_in_tree()
	):
		top = above.get_global_rect().end.y + HudLayout.GROUP_GAP
	if not is_equal_approx(top, offset_top):
		offset_top = top


## The lowest screen y the rail may reach, via BottomDocks' unified clearance
## coordinator: GROUP_GAP above the category bar (or the open build tray stack)
## and above any visible bottom-right dock or DebugPanel.
func _stop_y() -> float:
	if not is_inside_tree():
		return 0.0
	var viewport := get_viewport()
	var tree := get_tree()
	if viewport == null or tree == null:
		return 0.0
	var view := viewport.get_visible_rect().size
	var tray_open: bool = build_tray_open.is_valid() and bool(build_tray_open.call())
	var stack_top := (
		float(build_stack_top.call())
		if tray_open and build_stack_top.is_valid()
		else BuildMenu.tray_stack_top()
	)
	return BottomDocks.right_stop_y(tree, view, tray_open, stack_top)


## Orders the cards newest first and draws as many as fit: at most MAX_CARDS,
## and only while the next one, the newest too, ends above _stop_y() with room
## left for '+N more'. Each card is measured at the rail's width before it is
## shown (_card_height()), so a card that does not fit is never drawn, not even
## for a frame. None are drawn while the history tray is open in their place.
## It does nothing while what it decides from is unchanged: the cards, their
## sizes, the rail's top, the stop line, the viewport, the switch and the tray.
## A hidden rail (covered) cannot lay a card out, so it waits until shown.
func _layout_cards() -> void:
	if not is_inside_tree() or not is_visible_in_tree():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var key := [
		global_position.y,
		_stop_y(),
		viewport.get_visible_rect().size,
		_cards_on,
		_tray.visible,
	]
	if not _layout_dirty and key == _layout_key:
		return
	_layout_dirty = false
	_layout_key = key
	var cards := _live_cards()
	cards.sort_custom(_newer)
	for i in cards.size():
		_cards.move_child(cards[i], i)
	var drawable: Array[Control] = []
	for card in cards:
		if _notices.has(card.get_meta(META_KEY)) or _cards_on:
			drawable.append(card)
		else:
			card.visible = false
	var tray_open := _tray.visible
	# The cards' top from the rail's own top, not from the column's laid-out
	# position, which lags a frame behind a move.
	var stack_sep := float(get_theme_constant("separation"))
	var top := global_position.y + _header.get_combined_minimum_size().y + stack_sep
	var room := _stop_y() - top
	var sep := float(_cards.get_theme_constant("separation"))
	var heights: Array[float] = []
	var used := 0.0
	for card in drawable:
		if tray_open or heights.size() >= MAX_CARDS:
			break
		var height := _card_height(card)
		if used + height > room:
			break
		heights.append(height + sep)
		used += height + sep
	while (
		not heights.is_empty()
		and heights.size() < drawable.size()
		and used + HudLayout.BUTTON_H > room
	):
		used -= heights.pop_back()
	for i in drawable.size():
		drawable[i].visible = i < heights.size()
	_hidden = 0 if tray_open else drawable.size() - heights.size()
	_more.text = tr("+{count} more").format({"count": _hidden})
	_more.visible = _hidden > 0
	if tray_open:
		var content := _tray_lines.get_combined_minimum_size().y
		var tray_top := global_position.y + _header.get_combined_minimum_size().y + 2.0 * stack_sep
		var tray_chrome := maxf(
			0.0, _tray.get_combined_minimum_size().y - _tray_scroll.custom_minimum_size.y
		)
		var tray_room := maxf(_stop_y() - tray_top - tray_chrome, 0.0)
		_tray_scroll.custom_minimum_size.y = minf(content, tray_room)


func _retranslate() -> void:
	if not is_inside_tree():
		return
	_tray_button.tooltip_text = tr("Alert history and the on/off switch for alert cards")
	_more.tooltip_text = tr("Open the alert history")
	_tray_title.text = tr("Alert history")
	_toggle.text = tr("Show alert cards")
	for child in _cards.get_children():
		var meta_key: Variant = child.get_meta(META_KEY)
		if not _notices.has(meta_key):
			if meta_key == LateCount.ALERT_KEY:
				(child as Control).tooltip_text = tr(
					"Click to follow the tightest running-late passenger"
				)
			elif meta_key == AlertSources.CHARTER_GAP or meta_key == AlertSources.OFFERS_AVAILABLE:
				(child as Control).tooltip_text = tr("Click to open Airline Contracts")
			elif meta_key == AlertSources.RAMP_BAGGAGE or meta_key == AlertSources.RAMP_PUSHBACK:
				(child as Control).tooltip_text = tr("Click to hire a ramp agent")
			else:
				(child as Control).tooltip_text = tr("Click to look at it")
	_heights.clear()
	_security_key = []
	_gate_seating_key = []
	_layout_dirty = true
	if sim != null:
		_scanned_tick = -1
		refresh()
	else:
		var count := _board.active().size()
		_tray_button.text = (
			tr("Alerts") if count == 0 else tr("Alerts ({count})").format({"count": count})
		)
	_sync_tray()
	_layout_cards()
