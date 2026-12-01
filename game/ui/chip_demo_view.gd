class_name ChipDemoView
extends Control
## Animated 2D mini-demo shown inside IntroDialogue's chip callout underneath
## the help text (decisions dialog-help-chip-animated-mini-demos-and-non-
## duplicate-hover and dialog-help-chips-split-into-click-to-act-and-cursor-
## free-wa). Splits all 16 chips into Click-to-act (real HUD buttons/tabs with
## cursor ONLY on clickable steps) and Watch-for (zero mouse cursor, actual
## recognizable in-game visual cues).

enum Mode { CLICK_TO_ACT, WATCH_FOR }

const DEFAULT_HEIGHT := 132.0
const MIN_HEIGHT := 88.0
const CYCLE_SECONDS := 3.6

const INK := Color(0.10, 0.13, 0.26, 1.0)
const PAPER := Color(0.95, 0.91, 0.83, 1.0)
const HUD_CREAM := Color(0.96, 0.93, 0.86, 1.0)
const CARD_BG := Color(0.99, 0.97, 0.92, 1.0)
const FLOOR_BG := Color(0.87, 0.91, 0.89, 1.0)
const GOLD := Color(1.00, 0.80, 0.30, 1.0)
const NEW_GLOW := Color(1.00, 0.88, 0.45, 1.0)
const GREEN := Color(0.22, 0.62, 0.36, 1.0)
const BTN_GREEN := Color(0.50, 0.80, 0.45, 1.0)
const BTN_GREEN_HI := Color(0.60, 0.86, 0.56, 1.0)
const CORAL := Color(0.80, 0.30, 0.25, 1.0)
const BTN_CORAL := Color(0.92, 0.45, 0.40, 1.0)
const TEAL := Color(0.24, 0.56, 0.72, 1.0)
const BTN_TEAL := Color(0.25, 0.68, 0.68, 1.0)
const BTN_TEAL_HI := Color(0.55, 0.81, 0.81, 1.0)
const AMBER := Color(0.86, 0.56, 0.16, 1.0)
const QUEUE_HONEY := Color(0.98, 0.80, 0.47, 1.0)
const GATE_A_CORAL := Color(0.93, 0.52, 0.45, 1.0)
const ASPHALT := Color(0.24, 0.27, 0.34, 1.0)

const TOPIC_IDS := [
	"checkin",
	"security_intro",
	"staff",
	"first_flight",
	"offers",
	"runway_planes",
	"runway_offers",
	"major_event",
	"unlock_food",
	"unlock_security",
	"unlock_baggage",
	"unlock_comfort",
	"unlock_runway",
	"unlock_more",
	"incident_reward",
	"incident_risk",
]

const ICON_CHECKIN := preload("res://assets/ui/icons/check_in.svg")
const ICON_SECURITY := preload("res://assets/ui/icons/security.svg")
const ICON_STAFF := preload("res://assets/ui/icons/staff.svg")
const ICON_GATES := preload("res://assets/ui/icons/gates.svg")
const ICON_COIN := preload("res://assets/ui/icons/coin.svg")
const ICON_SERVICES := preload("res://assets/ui/icons/services.svg")
const ICON_FOOD := preload("res://assets/ui/icons/food.svg")
const ICON_BAGGAGE := preload("res://assets/ui/icons/baggage.svg")
const ICON_LEISURE := preload("res://assets/ui/icons/leisure.svg")
const ICON_SHOPS := preload("res://assets/ui/icons/shops.svg")
const ICON_LANE := preload("res://assets/ui/icons/lane.svg")
const ICON_STRUCTURE := preload("res://assets/ui/icons/structure.svg")
const ICON_TOILETS := preload("res://assets/ui/icons/toilets.svg")
const ICON_DECOR := preload("res://assets/ui/icons/decor.svg")
const ICON_LANDSIDE := preload("res://assets/ui/icons/landside.svg")

const THUMB_DESK := preload("res://assets/ui/thumbnails/desk.png")
const THUMB_SCANNER := preload("res://assets/ui/thumbnails/scanner.png")
const THUMB_SECURITY_LANE := preload("res://assets/ui/thumbnails/security_lane.png")
const THUMB_GATE_DESK := preload("res://assets/ui/thumbnails/gate_desk.png")
const THUMB_CAFE_ROOM := preload("res://assets/ui/thumbnails/cafe_room.png")
const THUMB_BAG_ROOM := preload("res://assets/ui/thumbnails/bag_room.png")
const THUMB_BELT := preload("res://assets/ui/thumbnails/belt.png")
const THUMB_CART := preload("res://assets/ui/thumbnails/cart.png")
const THUMB_SEATS := preload("res://assets/ui/thumbnails/seats.png")
const THUMB_LOUNGE_SOFA := preload("res://assets/ui/thumbnails/lounge_sofa.png")
const THUMB_KIOSK_ROOM := preload("res://assets/ui/thumbnails/kiosk_room.png")
const THUMB_CURB_BAY := preload("res://assets/ui/thumbnails/curb_bay.png")

static var _cached_locale := ""
static var _cached_specs := {}

var _topic_id := "checkin"
var _tint := TEAL
var _phase := 0.0
var _manual_phase := false


func _init() -> void:
	name = "ChipDemoView"
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	theme = BuildMenu.HUD_THEME
	custom_minimum_size = Vector2(240.0, DEFAULT_HEIGHT)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_cached_specs.clear()
		_cached_locale = ""
		queue_redraw()


func _process(delta: float) -> void:
	if not visible or _manual_phase:
		return
	_phase = fposmod(_phase + delta / CYCLE_SECONDS, 1.0)
	queue_redraw()


func _draw() -> void:
	if size.x < 40.0 or size.y < 32.0:
		return
	var spec := topic_spec(_topic_id)
	var stage_rect := Rect2(Vector2.ZERO, size)
	var border_col := Color(_tint.r, _tint.g, _tint.b, 0.78)
	_draw_box(stage_rect, PAPER, border_col, 2, 10)
	_draw_stage_stripes(stage_rect, spec)

	var pad_x := clampf(size.x * 0.016, 8.0, 14.0)
	var pad_y := clampf(size.y * 0.065, 5.0, 9.0)
	var arrow_w := clampf(size.x * 0.044, 22.0, 40.0)
	var card_w := (size.x - pad_x * 2.0 - arrow_w * 2.0) / 3.0
	var card_h := size.y - pad_y * 2.0
	var rects: Array[Rect2] = [
		Rect2(pad_x, pad_y, card_w, card_h),
		Rect2(pad_x + card_w + arrow_w, pad_y, card_w, card_h),
		Rect2(pad_x + (card_w + arrow_w) * 2.0, pad_y, card_w, card_h),
	]
	var active := step_index()
	for i in 2:
		var gap_x := rects[i].end.x
		var mid_y := size.y * 0.5
		_draw_flow_arrow(Vector2(gap_x + 4.0, mid_y), arrow_w - 8.0, i == active, spec)
	for i in 3:
		_draw_beat_frame(rects[i], i, i == active, spec)
		_draw_beat_content(rects[i], i, spec)
	_draw_cursor_overlay(rects, spec)


## Sets the active mini-demo topic and accent tint, resetting live playback.
func set_topic(id: String, tint := TEAL) -> void:
	_topic_id = id if id != "" else "default"
	_tint = tint
	_manual_phase = false
	_phase = 0.0
	queue_redraw()


## Sets animation phase deterministically in [0, 1) for tests and plate strips.
func set_phase(p: float, lock_manual := true) -> void:
	_phase = fposmod(p, 1.0)
	_manual_phase = lock_manual
	queue_redraw()


func topic_id() -> String:
	return _topic_id


func phase() -> float:
	return _phase


func step_index() -> int:
	if _phase < 0.333:
		return 0
	if _phase < 0.667:
		return 1
	return 2


static func all_topic_ids() -> PackedStringArray:
	return PackedStringArray(TOPIC_IDS)


static func demo_mode(id: String) -> Mode:
	var spec := topic_spec(id)
	return int(spec.get("demo_mode", Mode.CLICK_TO_ACT)) as Mode


static func step_has_cursor(id: String, idx: int) -> bool:
	if demo_mode(id) == Mode.WATCH_FOR:
		return false
	var spec := topic_spec(id)
	var clicks: Array = spec.get("click_steps", [])
	return clicks.has(idx)


static func step_captions(id: String) -> PackedStringArray:
	var spec := topic_spec(id)
	return PackedStringArray(
		[
			str(spec.get("tab", "")),
			str(spec.get("item", "")),
			str(spec.get("outcome", "")),
		]
	)


static func topic_spec(id: String) -> Dictionary:
	var cache_key := (
		"%s|%s"
		% [
			TranslationServer.get_locale(),
			str(TranslationServer.pseudolocalization_enabled),
		]
	)
	if _cached_locale != cache_key or _cached_specs.is_empty():
		_cached_specs = _build_specs(RefCounted.new())
		_cached_locale = cache_key
	if _cached_specs.has(id):
		return _cached_specs[id]
	return _cached_specs["default"]


static func _build_specs(t: RefCounted) -> Dictionary:
	return {
		"checkin":
		{
			"mode": "hud_place_staff",
			"demo_mode": Mode.CLICK_TO_ACT,
			"click_steps": [0, 1],
			"bar_slot": 1,
			"icon": ICON_CHECKIN,
			"tab": t.tr("Open Operations"),
			"thumb": THUMB_DESK,
			"item": t.tr("Place Check-in desk"),
			"outcome": t.tr("Agent staffs desk"),
			"accent": TEAL,
		},
		"security_intro":
		{
			"mode": "hud_place_staff",
			"demo_mode": Mode.CLICK_TO_ACT,
			"click_steps": [0, 1],
			"bar_slot": 1,
			"icon": ICON_SECURITY,
			"tab": t.tr("Open Operations"),
			"thumb": THUMB_SCANNER,
			"item": t.tr("Place Scanner"),
			"outcome": t.tr("Officer screens bags"),
			"accent": AMBER,
		},
		"staff":
		{
			"mode": "staff_hire",
			"demo_mode": Mode.CLICK_TO_ACT,
			"click_steps": [0, 1],
			"bar_slot": 7,
			"icon": ICON_STAFF,
			"tab": t.tr("Open Staff bar"),
			"item": t.tr("Click Hire"),
			"thumbs": [THUMB_DESK, THUMB_SCANNER, THUMB_GATE_DESK],
			"outcome": t.tr("Staff walk to desks"),
			"accent": GREEN,
		},
		"first_flight":
		{
			"mode": "top_bar_action",
			"demo_mode": Mode.CLICK_TO_ACT,
			"click_steps": [0],
			"variant": "planner",
			"icon": ICON_GATES,
			"tab": t.tr("Click Planner (P)"),
			"thumb": THUMB_GATE_DESK,
			"item": t.tr("Check gate & time"),
			"outcome": t.tr("Board at Gate A"),
			"accent": TEAL,
		},
		"offers":
		{
			"mode": "top_bar_action",
			"demo_mode": Mode.CLICK_TO_ACT,
			"click_steps": [0, 1],
			"variant": "offers",
			"icon": ICON_COIN,
			"tab": t.tr("Top bar: Offers"),
			"thumb": THUMB_GATE_DESK,
			"item": t.tr("Accept a flight"),
			"outcome": t.tr("Daily flights added"),
			"plane_label": t.tr("Small plane"),
			"badge": "GA",
			"accent": AMBER,
		},
		"runway_planes":
		{
			"mode": "runway_planes",
			"demo_mode": Mode.WATCH_FOR,
			"click_steps": [],
			"icon": ICON_GATES,
			"tab": t.tr("576 m runway ready"),
			"item": t.tr("Bigger planes land"),
			"outcome": t.tr("More flyers & fares"),
			"accent": TEAL,
		},
		"runway_offers":
		{
			"mode": "top_bar_action",
			"demo_mode": Mode.CLICK_TO_ACT,
			"click_steps": [0, 1],
			"variant": "runway_offers",
			"icon": ICON_COIN,
			"tab": t.tr("Top bar: Offers"),
			"thumb": THUMB_GATE_DESK,
			"item": t.tr("Accept bigger plane"),
			"outcome": t.tr("Larger flights land"),
			"plane_label": t.tr("Medium plane"),
			"badge": "NW",
			"accent": AMBER,
		},
		"major_event":
		{
			"mode": "incident_notice",
			"demo_mode": Mode.WATCH_FOR,
			"click_steps": [],
			"variant": "event",
			"icon": ICON_SERVICES,
			"tab": t.tr("Notice arrives"),
			"thumb": THUMB_SECURITY_LANE,
			"item": t.tr("Watch floor & queues"),
			"outcome": t.tr("Keep terminal clear"),
			"accent": CORAL,
		},
		"unlock_food":
		{
			"mode": "unlock_build",
			"demo_mode": Mode.CLICK_TO_ACT,
			"click_steps": [0, 1],
			"bar_slot": 3,
			"variant": "food",
			"icon": ICON_FOOD,
			"tab": t.tr("Open Food & Drink"),
			"thumb": THUMB_CAFE_ROOM,
			"item": t.tr("Build a Cafe"),
			"outcome": t.tr("Food boosts mood"),
			"accent": AMBER,
		},
		"unlock_security":
		{
			"mode": "unlock_build",
			"demo_mode": Mode.CLICK_TO_ACT,
			"click_steps": [0, 1],
			"bar_slot": 1,
			"variant": "security",
			"icon": ICON_LANE,
			"tab": t.tr("Open Operations"),
			"thumb": THUMB_SECURITY_LANE,
			"item": t.tr("Place Security lane"),
			"outcome": t.tr("Faster queue flow"),
			"accent": TEAL,
		},
		"unlock_baggage":
		{
			"mode": "baggage_flow",
			"demo_mode": Mode.CLICK_TO_ACT,
			"click_steps": [0],
			"bar_slot": 1,
			"icon": ICON_BAGGAGE,
			"tab": t.tr("Open Operations"),
			"thumb": THUMB_BELT,
			"thumb_b": THUMB_BAG_ROOM,
			"item": t.tr("Belt to Bag room"),
			"outcome": t.tr("Cart loads plane"),
			"accent": AMBER,
		},
		"unlock_comfort":
		{
			"mode": "unlock_build",
			"demo_mode": Mode.CLICK_TO_ACT,
			"click_steps": [0, 1],
			"bar_slot": 2,
			"bar_slot_b": 5,
			"variant": "comfort",
			"icon": ICON_LEISURE,
			"tab": t.tr("Facilities & Decor"),
			"thumb": THUMB_SEATS,
			"thumb_b": THUMB_LOUNGE_SOFA,
			"item": t.tr("Add seats or lounge"),
			"outcome": t.tr("Calmer passengers"),
			"accent": GREEN,
		},
		"unlock_runway":
		{
			"mode": "runway_upgrade",
			"demo_mode": Mode.CLICK_TO_ACT,
			"click_steps": [0, 1],
			"icon": ICON_GATES,
			"tab": t.tr("Top bar: Runway"),
			"item": t.tr("Upgrade runway"),
			"outcome": t.tr("Bigger planes"),
			"accent": TEAL,
		},
		"unlock_more":
		{
			"mode": "unlock_build",
			"demo_mode": Mode.CLICK_TO_ACT,
			"click_steps": [0, 1],
			"bar_slot": 4,
			"bar_slot_b": 6,
			"variant": "more",
			"icon": ICON_SHOPS,
			"tab": t.tr("Shops & Landside"),
			"thumb": THUMB_KIOSK_ROOM,
			"thumb_b": THUMB_CURB_BAY,
			"item": t.tr("Place Kiosk or Curb"),
			"outcome": t.tr("Extra shop income"),
			"accent": TEAL,
		},
		"incident_reward":
		{
			"mode": "incident_notice",
			"demo_mode": Mode.WATCH_FOR,
			"click_steps": [],
			"variant": "reward",
			"icon": ICON_COIN,
			"tab": t.tr("Smooth boarding"),
			"thumb": THUMB_GATE_DESK,
			"item": t.tr("Green bonus card"),
			"outcome": t.tr("Bonus cash paid"),
			"accent": GREEN,
		},
		"incident_risk":
		{
			"mode": "incident_notice",
			"demo_mode": Mode.WATCH_FOR,
			"click_steps": [],
			"variant": "risk",
			"icon": ICON_SERVICES,
			"tab": t.tr("Queues back up"),
			"thumb": THUMB_DESK,
			"item": t.tr("Flyers run late"),
			"outcome": t.tr("Rating drops"),
			"late_bubble": t.tr("I'm late!", "speech bubble"),
			"accent": CORAL,
		},
		"default":
		{
			"mode": "hud_place_staff",
			"demo_mode": Mode.CLICK_TO_ACT,
			"click_steps": [0, 1],
			"bar_slot": 1,
			"icon": ICON_CHECKIN,
			"tab": t.tr("Open Operations"),
			"thumb": THUMB_DESK,
			"item": t.tr("Place Check-in desk"),
			"outcome": t.tr("Agent staffs desk"),
			"accent": TEAL,
		},
	}


func _draw_box(rect: Rect2, bg: Color, border: Color, border_w := 2, radius := 8) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_w)
	style.set_corner_radius_all(radius)
	draw_style_box(style, rect)


func _draw_stage_stripes(stage: Rect2, spec: Dictionary) -> void:
	var is_watch := int(spec.get("demo_mode", Mode.CLICK_TO_ACT)) == Mode.WATCH_FOR
	var band := Rect2(stage.position.x + 2.0, stage.position.y + 2.0, stage.size.x - 4.0, 5.0)
	draw_rect(band, Color(_tint.r, _tint.g, _tint.b, 0.28 if is_watch else 0.18))


func _draw_beat_frame(rect: Rect2, idx: int, active: bool, spec: Dictionary) -> void:
	var accent: Color = spec.get("accent", _tint)
	var is_watch := int(spec.get("demo_mode", Mode.CLICK_TO_ACT)) == Mode.WATCH_FOR
	var border := accent if active else Color(INK.r, INK.g, INK.b, 0.35)
	var bg := CARD_BG if active else Color(0.98, 0.96, 0.91, 0.88)
	_draw_box(rect, bg, border, 2 if active else 1, 8)
	var badge := Rect2(rect.position + Vector2(5.0, 5.0), Vector2(17.0, 17.0))
	var badge_bg := accent if active else Color(INK.r, INK.g, INK.b, 0.16)
	var radius := 4 if is_watch else 9
	_draw_box(badge, badge_bg, INK, 1, radius)
	_draw_centered_text(badge, str(idx + 1), 10, CARD_BG if active else INK)


func _draw_flow_arrow(start: Vector2, width: float, active: bool, spec: Dictionary) -> void:
	var is_watch := int(spec.get("demo_mode", Mode.CLICK_TO_ACT)) == Mode.WATCH_FOR
	var pulse := 0.5 + 0.5 * sin(_phase * TAU * 3.0)
	var col := Color(_tint.r, _tint.g, _tint.b, 0.95 if active else 0.45)
	var shift := (pulse * 3.0 - 1.5) if active else 0.0
	var cx := start.x + width * 0.5 + shift
	var cy := start.y
	if is_watch:
		draw_line(Vector2(start.x + 2.0, cy), Vector2(cx + 2.0, cy), col, 2.0)
	else:
		draw_line(
			Vector2(start.x + 2.0, cy), Vector2(cx + 3.0, cy), Color(INK.r, INK.g, INK.b, 0.4), 2.0
		)
	var head := PackedVector2Array(
		[
			Vector2(cx - 3.0, cy - 6.0),
			Vector2(cx + 5.0, cy),
			Vector2(cx - 3.0, cy + 6.0),
		]
	)
	draw_polyline(head, col, 2.6, true)


func _draw_beat_content(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var mode := str(spec.get("mode", "hud_place_staff"))
	match mode:
		"hud_place_staff":
			_draw_hud_place_staff(rect, idx, spec)
		"staff_hire":
			_draw_staff_hire(rect, idx, spec)
		"top_bar_action":
			_draw_top_bar_action(rect, idx, spec)
		"runway_planes":
			_draw_watch_runway_planes(rect, idx, spec)
		"runway_upgrade":
			_draw_runway_upgrade(rect, idx, spec)
		"baggage_flow":
			_draw_baggage_flow(rect, idx, spec)
		"incident_notice":
			_draw_watch_incident(rect, idx, spec)
		_:
			_draw_unlock_build(rect, idx, spec)


func _draw_hud_place_staff(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var accent: Color = spec.get("accent", TEAL)
	var local_t := _step_t(idx)
	var area := _content_area(rect)
	if idx == 0:
		var pressed := step_index() == 0 and local_t > 0.35 and local_t < 0.72
		var bar_y_shift := clampf(area.size.y * 0.14, 5.0, 9.0)
		_draw_mini_build_bar(area, 1, -1, false, pressed, bar_y_shift)
		var slot_r := _build_bar_slot_rect(area, 1, bar_y_shift)
		var pop_sz := clampf(area.size.y * 0.28, 13.0, 19.0)
		var sub_r := Rect2(
			slot_r.get_center().x - pop_sz * 0.5,
			maxf(area.position.y + 1.0, slot_r.position.y - pop_sz - 6.0),
			pop_sz,
			pop_sz
		)
		draw_line(
			Vector2(slot_r.get_center().x, sub_r.end.y),
			Vector2(slot_r.get_center().x, slot_r.position.y - 1.0),
			INK,
			1.5
		)
		_draw_box(sub_r, CARD_BG, INK, 1, 4)
		_draw_icon_in_rect(sub_r.grow(-2.0), spec.get("icon") as Texture2D)
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		_draw_mini_card_to_grid(area, spec.get("thumb") as Texture2D, null, accent, local_t, false)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var thumb := spec.get("thumb") as Texture2D
		var side := minf(area.size.y * 0.84, 46.0)
		var station_r := _center_rect(area, Vector2(side, side), 0.0)
		station_r.position.x -= 14.0
		_draw_icon_in_rect(station_r, thumb)
		var badge_r := Rect2(station_r.end - Vector2(18.0, 18.0), Vector2(21.0, 21.0))
		_draw_box(badge_r, BTN_GREEN, INK, 1, 11)
		_draw_icon_in_rect(badge_r.grow(-3.0), ICON_STAFF)
		var pax_x := lerpf(area.position.x + 12.0, station_r.position.x + 4.0, local_t)
		var pax_y := station_r.get_center().y + 4.0
		_draw_pax_dot(Vector2(pax_x, pax_y), GREEN if local_t > 0.65 else GOLD)
		_draw_check_badge(Vector2(area.end.x - 16.0, station_r.get_center().y), local_t > 0.65)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_staff_hire(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var local_t := _step_t(idx)
	var area := _content_area(rect)
	if idx == 0:
		var pressed := step_index() == 0 and local_t > 0.35 and local_t < 0.72
		_draw_mini_build_bar(area, 7, -1, false, pressed)
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		var pressed := step_index() == 1 and local_t > 0.35 and local_t < 0.75
		_draw_mini_staff_card(area, tr("Hire"), pressed)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var thumbs: Array = spec.get("thumbs", [])
		var count := mini(thumbs.size(), 3)
		var slot_sz := minf(area.size.y * 0.74, 38.0)
		var start_x := area.get_center().x - (float(count) * (slot_sz + 8.0) - 8.0) * 0.5
		var top_y := area.get_center().y - slot_sz * 0.5
		for i in count:
			var r := Rect2(start_x + float(i) * (slot_sz + 8.0), top_y, slot_sz, slot_sz)
			_draw_icon_in_rect(r, thumbs[i] as Texture2D)
			var lit := step_index() == 2 and local_t >= float(i) * 0.28
			var dot_col := GREEN if lit else AMBER
			draw_circle(Vector2(r.end.x - 4.0, r.position.y + 4.0), 5.5, INK)
			draw_circle(Vector2(r.end.x - 4.0, r.position.y + 4.0), 4.0, dot_col)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_top_bar_action(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var variant := str(spec.get("variant", "offers"))
	var local_t := _step_t(idx)
	var area := _content_area(rect)
	if idx == 0:
		var pressed := step_index() == 0 and local_t > 0.35 and local_t < 0.72
		if variant == "planner":
			var btn_r := _planner_btn_rect(area)
			if pressed:
				btn_r.position.y += 2.0
			var bg := BTN_TEAL_HI if pressed else CARD_BG
			_draw_box(btn_r, bg, INK, 2, 10)
			var icon_sz := minf(btn_r.size.y - 8.0, 18.0)
			var icon_r := Rect2(
				btn_r.position + Vector2(8.0, (btn_r.size.y - icon_sz) * 0.5),
				Vector2(icon_sz, icon_sz)
			)
			_draw_icon_in_rect(icon_r, ICON_GATES)
			var txt_r := Rect2(
				icon_r.end.x + 3.0, btn_r.position.y, btn_r.end.x - icon_r.end.x - 6.0, btn_r.size.y
			)
			_draw_fit_centered_text(txt_r, tr("Planner ({key})").format({"key": "P"}), 11, INK, 7)
		else:
			_draw_mini_top_row(area, 2, pressed)
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		if variant == "planner":
			var bar_r := _center_rect(area, Vector2(area.size.x * 0.88, area.size.y * 0.78), 0.0)
			_draw_box(bar_r, HUD_CREAM, INK, 1, 6)
			var head_r := Rect2(
				bar_r.position + Vector2(4.0, 5.0), Vector2(22.0, bar_r.size.y - 10.0)
			)
			_draw_box(head_r, GATE_A_CORAL, INK, 1, 5)
			_draw_fit_centered_text(head_r, "A", 10, INK, 7)
			var track_x := head_r.end.x + 4.0
			var track_w := bar_r.end.x - track_x - 6.0
			var slot := Rect2(
				track_x + 6.0, bar_r.position.y + 8.0, track_w * 0.58, bar_r.size.y - 16.0
			)
			var marker_x := lerpf(track_x + 4.0, bar_r.end.x - 6.0, local_t)
			draw_line(
				Vector2(marker_x, bar_r.position.y + 3.0),
				Vector2(marker_x, slot.position.y),
				CORAL,
				2.0
			)
			draw_line(
				Vector2(marker_x, slot.end.y), Vector2(marker_x, bar_r.end.y - 3.0), CORAL, 2.0
			)
			draw_colored_polygon(
				PackedVector2Array(
					[
						Vector2(marker_x - 3.5, bar_r.position.y + 2.0),
						Vector2(marker_x + 3.5, bar_r.position.y + 2.0),
						Vector2(marker_x, bar_r.position.y + 7.0),
					]
				),
				CORAL
			)
			_draw_box(slot, GATE_A_CORAL, INK, 1, 5)
			_draw_fit_centered_text(slot, "Oslo", 10, INK, 7)
		else:
			var clicked := step_index() == 1 and local_t > 0.35 and local_t < 0.75
			_draw_mini_offer_card(
				area,
				str(spec.get("badge", "GA")),
				str(spec.get("plane_label", "")),
				tr("Accept"),
				clicked
			)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var thumb := spec.get("thumb") as Texture2D
		var gate_sz := minf(area.size.y * 0.80, 44.0)
		var gate_r := _center_rect(area, Vector2(gate_sz, gate_sz), 0.0)
		gate_r.position.x -= 22.0
		_draw_icon_in_rect(gate_r, thumb)
		if variant == "planner":
			for p in 3:
				var pt := fposmod(local_t + float(p) * 0.28, 1.0)
				var px := lerpf(gate_r.end.x + 4.0, area.end.x - 10.0, pt)
				_draw_pax_dot(Vector2(px, gate_r.get_center().y), TEAL)
		elif variant == "runway_offers":
			var plane_x := lerpf(gate_r.end.x + 14.0, area.end.x - 18.0, local_t * 0.65)
			_draw_plane_silhouette(Vector2(plane_x, gate_r.get_center().y - 4.0), 15.0, TEAL)
			var coin_r := Rect2(area.end.x - 24.0, area.position.y + 4.0, 18.0, 18.0)
			_draw_icon_in_rect(coin_r, ICON_COIN)
			_draw_check_badge(Vector2(area.end.x - 14.0, area.end.y - 12.0), local_t > 0.35)
		else:
			var lift := -8.0 * local_t
			var coin_r := Rect2(gate_r.end + Vector2(6.0, -24.0 + lift), Vector2(20.0, 20.0))
			_draw_icon_in_rect(coin_r, ICON_COIN)
			_draw_check_badge(
				Vector2(area.end.x - 16.0, gate_r.get_center().y + 4.0), local_t > 0.35
			)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_runway_upgrade(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var local_t := _step_t(idx)
	var area := _content_area(rect)
	if idx == 0:
		var pressed := step_index() == 0 and local_t > 0.35 and local_t < 0.72
		_draw_mini_top_row(area, 1, pressed)
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		var clicked := step_index() == 1 and local_t > 0.35 and local_t < 0.75
		_draw_mini_runway_sheet(area, "384 m -> 576 m", tr("Upgrade runway"), clicked)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		_draw_runway_asphalt(area, 1.0, local_t, 15.0, "")
		var badge_r := Rect2(area.end.x - 24.0, area.position.y + 2.0, 20.0, 20.0)
		_draw_box(badge_r, GOLD, INK, 1, 10)
		_draw_icon_in_rect(badge_r.grow(-3.0), ICON_COIN)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_baggage_flow(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var local_t := _step_t(idx)
	var area := _content_area(rect)
	if idx == 0:
		var pressed := step_index() == 0 and local_t > 0.35 and local_t < 0.72
		var bar_y_shift := clampf(area.size.y * 0.14, 5.0, 9.0)
		_draw_mini_build_bar(area, 1, -1, true, pressed, bar_y_shift)
		var slot_r := _build_bar_slot_rect(area, 1, bar_y_shift)
		var pop_sz := clampf(area.size.y * 0.28, 13.0, 19.0)
		var badge := Rect2(
			slot_r.get_center().x - pop_sz * 0.5,
			maxf(area.position.y + 1.0, slot_r.position.y - pop_sz - 6.0),
			pop_sz,
			pop_sz
		)
		draw_line(
			Vector2(slot_r.get_center().x, badge.end.y),
			Vector2(slot_r.get_center().x, slot_r.position.y - 1.0),
			INK,
			1.5
		)
		_draw_box(badge, CARD_BG, INK, 1, 4)
		_draw_icon_in_rect(badge.grow(-2.0), ICON_BAGGAGE)
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		var belt_r := _center_rect(area, Vector2(area.size.x * 0.84, 13.0), 4.0)
		_draw_box(belt_r, Color(0.30, 0.34, 0.42, 1.0), INK, 1, 5)
		var bag_r := Rect2(belt_r.end.x - 34.0, belt_r.position.y - 24.0, 34.0, 34.0)
		_draw_icon_in_rect(bag_r, THUMB_BAG_ROOM)
		for i in 2:
			var bt := fposmod(local_t + float(i) * 0.5, 1.0)
			var bx := lerpf(belt_r.position.x + 8.0, bag_r.position.x + 4.0, bt)
			var case_r := Rect2(bx - 7.0, belt_r.position.y - 10.0, 14.0, 11.0)
			_draw_box(case_r, AMBER, INK, 1, 2)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var side := minf(area.size.y * 0.78, 42.0)
		var cart_r := _center_rect(area, Vector2(side, side), 0.0)
		cart_r.position.x = lerpf(area.position.x + 8.0, area.get_center().x - 6.0, local_t)
		_draw_icon_in_rect(cart_r, THUMB_CART)
		_draw_plane_silhouette(Vector2(area.end.x - 24.0, cart_r.get_center().y), 12.0, TEAL)
		_draw_check_badge(Vector2(area.end.x - 14.0, cart_r.position.y + 4.0), local_t > 0.65)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_unlock_build(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var variant := str(spec.get("variant", "food"))
	var accent: Color = spec.get("accent", TEAL)
	var local_t := _step_t(idx)
	var area := _content_area(rect)
	if idx == 0:
		var pressed := step_index() == 0 and local_t > 0.35 and local_t < 0.72
		var slot_a := int(spec.get("bar_slot", 1))
		var slot_b := int(spec.get("bar_slot_b", -1))
		_draw_mini_build_bar(area, slot_a, slot_b, true, pressed)
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		_draw_mini_card_to_grid(
			area,
			spec.get("thumb") as Texture2D,
			spec.get("thumb_b", null) as Texture2D,
			accent,
			local_t,
			true
		)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var side := minf(area.size.y * 0.80, 42.0)
		var target_r := _center_rect(area, Vector2(side, side), 0.0)
		_draw_icon_in_rect(target_r, spec.get("thumb") as Texture2D)
		if variant == "security":
			for lane in 2:
				var lt := fposmod(local_t + float(lane) * 0.4, 1.0)
				var lx := lerpf(area.position.x + 8.0, area.end.x - 8.0, lt)
				var ly := target_r.get_center().y + (-9.0 if lane == 0 else 9.0)
				_draw_pax_dot(Vector2(lx, ly), GREEN)
		elif variant == "comfort":
			var pulse := 1.0 + 0.2 * sin(local_t * TAU)
			draw_circle(target_r.get_center(), 16.0 * pulse, Color(0.22, 0.62, 0.36, 0.16))
			_draw_pax_dot(target_r.get_center() + Vector2(-14.0, 6.0), TEAL)
			_draw_pax_dot(target_r.get_center() + Vector2(14.0, 6.0), GREEN)
		else:
			var px := lerpf(area.position.x + 8.0, target_r.get_center().x - 4.0, local_t)
			_draw_pax_dot(Vector2(px, target_r.get_center().y), GREEN if local_t > 0.5 else AMBER)
			var coin_r := Rect2(area.end.x - 24.0, target_r.position.y, 19.0, 19.0)
			_draw_icon_in_rect(coin_r, ICON_COIN)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_watch_runway_planes(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var local_t := _step_t(idx)
	var area := _content_area(rect)
	if idx == 0:
		var len_box := Rect2(area.position.x, area.position.y + 2.0, area.size.x - 24.0, 16.0)
		_draw_centered_text(len_box, "384 m -> 576 m", 11, INK)
		_draw_check_badge(Vector2(area.end.x - 12.0, area.position.y + 10.0), true)
		var strip_area := Rect2(
			area.position.x, area.position.y + 20.0, area.size.x, area.size.y - 20.0
		)
		_draw_runway_asphalt(strip_area, clampf(local_t * 1.4, 0.25, 1.0), -1.0, 0.0, "")
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		_draw_runway_asphalt(area, 1.0, local_t, 16.0, "")
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var plane_pos := Vector2(area.position.x + 24.0, area.get_center().y - 4.0)
		_draw_plane_silhouette(plane_pos, 17.0, TEAL)
		for i in 4:
			var pt := fposmod(local_t + float(i) * 0.22, 1.0)
			var px := lerpf(plane_pos.x + 20.0, area.end.x - 26.0, pt)
			var py := plane_pos.y - 7.0 + float(i) * 5.0
			_draw_pax_dot(Vector2(px, py), TEAL if i % 2 == 0 else AMBER)
		var coin_r := Rect2(area.end.x - 24.0, area.get_center().y - 12.0, 20.0, 20.0)
		_draw_icon_in_rect(coin_r, ICON_COIN)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_watch_incident(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var variant := str(spec.get("variant", "reward"))
	var local_t := _step_t(idx)
	var area := _content_area(rect)
	if variant == "risk":
		_draw_watch_risk(rect, area, idx, local_t, spec)
	elif variant == "event":
		_draw_watch_major_event(rect, area, idx, local_t, spec)
	else:
		_draw_watch_reward(rect, area, idx, local_t, spec)


func _draw_watch_risk(rect: Rect2, area: Rect2, idx: int, local_t: float, spec: Dictionary) -> void:
	if idx == 0:
		var st_sz := minf(area.size.y * 0.72, 38.0)
		var st_r := Rect2(
			area.end.x - st_sz - 6.0, area.get_center().y - st_sz * 0.45, st_sz, st_sz
		)
		_draw_icon_in_rect(st_r, spec.get("thumb") as Texture2D)
		_draw_queue_full_disc(Vector2(st_r.get_center().x, area.position.y + 11.0), 10.5)
		for q in 4:
			var wobble := sin((local_t * 2.0 + float(q) * 0.4) * PI) * 1.5
			var px := area.position.x + 12.0 + float(q) * 14.0 + wobble
			_draw_pax_dot(Vector2(px, st_r.get_center().y + 6.0), CORAL if q < 2 else AMBER)
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		var bubble_text := str(spec.get("late_bubble", "I'm late!"))
		var font := get_theme_font(&"font", &"HudSmall")
		var b_fsize := 10 if area.size.y >= 60.0 else 8
		var measured_w := (
			font.get_string_size(bubble_text, HORIZONTAL_ALIGNMENT_LEFT, -1, b_fsize).x
			if font != null
			else 54.0
		)
		var bubble_w := clampf(measured_w + 18.0, 56.0, area.size.x * 0.56)
		var bubble_h := clampf(area.size.y * 0.36, 17.0, 22.0)
		var pax_pos := Vector2(area.position.x + 12.0 + bubble_w * 0.42, area.end.y - 11.0)
		_draw_pax_dot(pax_pos, CORAL)
		var bubble_r := Rect2(area.position.x + 10.0, area.position.y + 4.0, bubble_w, bubble_h)
		_draw_late_bubble(bubble_r, pax_pos, bubble_text)
		var clock_r := clampf(area.size.y * 0.20, 9.5, 13.0)
		var clock_c := Vector2(area.end.x - clock_r - 10.0, area.get_center().y + 2.0)
		_draw_clock_badge(clock_c, clock_r, CORAL)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		_draw_rating_drop_card(area, local_t)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_watch_reward(
	rect: Rect2, area: Rect2, idx: int, local_t: float, spec: Dictionary
) -> void:
	if idx == 0:
		var gate_sz := minf(area.size.y * 0.76, 40.0)
		var gate_r := _center_rect(area, Vector2(gate_sz, gate_sz), 0.0)
		gate_r.position.x -= 16.0
		_draw_icon_in_rect(gate_r, spec.get("thumb") as Texture2D)
		for i in 2:
			var y_off := float(i) * 8.0 - 2.0
			var px := lerpf(
				area.position.x + 10.0,
				gate_r.position.x + 2.0,
				fposmod(local_t + float(i) * 0.35, 1.0)
			)
			_draw_pax_dot(Vector2(px, gate_r.get_center().y + y_off), GREEN)
		_draw_check_badge(Vector2(area.end.x - 16.0, gate_r.get_center().y), true)
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		var card_w := minf(area.size.x * 0.86, 146.0)
		var card_r := _center_rect(area, Vector2(card_w, area.size.y * 0.78), 0.0)
		_draw_box(card_r, BTN_GREEN, INK, 2, 8)
		_draw_check_badge(Vector2(card_r.position.x + 16.0, card_r.get_center().y), true)
		var bar1 := Rect2(
			card_r.position.x + 32.0, card_r.position.y + 10.0, card_r.size.x - 42.0, 6.0
		)
		var bar2 := Rect2(
			card_r.position.x + 32.0, card_r.position.y + 22.0, card_r.size.x - 56.0, 5.0
		)
		draw_rect(bar1, INK)
		draw_rect(bar2, Color(INK.r, INK.g, INK.b, 0.55))
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		for c in 3:
			var ct := fposmod(local_t + float(c) * 0.25, 1.0)
			var cx := lerpf(area.position.x + 18.0, area.get_center().x + 6.0, ct)
			var cy := area.get_center().y - sin(ct * PI) * 12.0
			_draw_icon_in_rect(Rect2(cx - 9.0, cy - 9.0, 18.0, 18.0), ICON_COIN)
		var badge_r := Rect2(area.end.x - 52.0, area.get_center().y - 14.0, 48.0, 28.0)
		_draw_box(badge_r, Color(0.80, 0.89, 0.76, 1.0), GREEN, 2, 8)
		_draw_centered_text(badge_r, "+$$", 14, GREEN.darkened(0.28))
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_watch_major_event(
	rect: Rect2, area: Rect2, idx: int, local_t: float, spec: Dictionary
) -> void:
	if idx == 0:
		var card_w := minf(area.size.x * 0.84, 140.0)
		var card_r := _center_rect(area, Vector2(card_w, area.size.y * 0.78), 0.0)
		_draw_box(card_r, Color(0.95, 0.80, 0.76, 1.0), INK, 2, 8)
		var tri_c := Vector2(card_r.position.x + 18.0, card_r.get_center().y)
		var tri := PackedVector2Array(
			[tri_c + Vector2(0.0, -10.0), tri_c + Vector2(10.0, 8.0), tri_c + Vector2(-10.0, 8.0)]
		)
		draw_colored_polygon(tri, GOLD)
		draw_polyline(tri + PackedVector2Array([tri[0]]), INK, 1.6, true)
		_draw_centered_text(Rect2(tri_c - Vector2(6.0, 6.0), Vector2(12.0, 14.0)), "!", 11, INK)
		draw_rect(
			Rect2(card_r.position.x + 36.0, card_r.position.y + 11.0, card_r.size.x - 46.0, 6.0),
			CORAL
		)
		draw_rect(
			Rect2(card_r.position.x + 36.0, card_r.position.y + 23.0, card_r.size.x - 58.0, 5.0),
			Color(INK.r, INK.g, INK.b, 0.5)
		)
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		var st_sz := minf(area.size.y * 0.72, 36.0)
		var st_r := Rect2(
			area.end.x - st_sz - 6.0, area.get_center().y - st_sz * 0.42, st_sz, st_sz
		)
		_draw_icon_in_rect(st_r, spec.get("thumb") as Texture2D)
		_draw_queue_full_disc(Vector2(st_r.get_center().x, area.position.y + 10.0), 9.5)
		for q in 3:
			var wobble := sin((local_t * 2.0 + float(q) * 0.5) * PI) * 1.4
			var qx := area.position.x + 14.0 + float(q) * 15.0 + wobble
			_draw_pax_dot(Vector2(qx, st_r.get_center().y + 4.0), CORAL if q == 0 else AMBER)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var prep_r := _center_rect(area, Vector2.ONE * minf(area.size.y * 0.80, 40.0), 0.0)
		prep_r.position.x -= 14.0
		_draw_icon_in_rect(prep_r, spec.get("thumb") as Texture2D)
		var staff_r := Rect2(prep_r.end - Vector2(16.0, 16.0), Vector2(20.0, 20.0))
		_draw_box(staff_r, BTN_GREEN, INK, 1, 10)
		_draw_icon_in_rect(staff_r.grow(-3.0), ICON_STAFF)
		_draw_check_badge(Vector2(area.end.x - 16.0, prep_r.get_center().y), local_t > 0.25)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_mini_top_row(area: Rect2, active_slot: int, clicked: bool) -> void:
	var bar_w := minf(area.size.x * 0.96, 214.0)
	var bar_h := minf(area.size.y * 0.58, 30.0)
	var bar_r := _center_rect(area, Vector2(bar_w, bar_h), 0.0)
	_draw_box(bar_r, HUD_CREAM, Color(INK.r, INK.g, INK.b, 0.35), 1, 8)
	var labels := [tr("Build"), tr("Runway"), tr("Offers")]
	var fills := [GOLD, BTN_TEAL, GOLD]
	for s in 3:
		var slot_r := _top_row_slot_rect(area, s)
		var is_target := s == active_slot
		if is_target and clicked:
			slot_r.position.y += 2.0
		var bg: Color = fills[s]
		if is_target and clicked:
			bg = BTN_TEAL_HI if s == 1 else NEW_GLOW
		var border := GOLD if is_target and not clicked else INK
		_draw_box(slot_r, bg, border, 2 if is_target else 1, 8)
		_draw_fit_centered_text(slot_r, labels[s], 10, INK, 6)


func _draw_mini_build_bar(
	area: Rect2, target_slot: int, second_slot: int, new_glow: bool, clicked: bool, y_shift := 0.0
) -> void:
	var bar_w := minf(area.size.x * 0.96, 224.0)
	var bar_h := clampf(area.size.y * 0.56, 22.0, 34.0)
	var bar_r := _center_rect(area, Vector2(bar_w, bar_h), y_shift)
	_draw_box(bar_r, HUD_CREAM, INK, 2, 8)
	var icons := [
		ICON_STRUCTURE,
		ICON_CHECKIN,
		ICON_TOILETS,
		ICON_FOOD,
		ICON_SHOPS,
		ICON_DECOR,
		ICON_LANDSIDE,
		ICON_STAFF,
	]
	for s in icons.size():
		var slot_r := _build_bar_slot_rect(area, s, y_shift)
		var is_target := s == target_slot or s == second_slot
		if is_target and clicked:
			slot_r.position.y += 2.0
		var bg := NEW_GLOW if (is_target and new_glow) else (BTN_TEAL_HI if is_target else CARD_BG)
		if not is_target:
			bg = Color(0.95, 0.93, 0.88, 0.72)
		_draw_box(slot_r, bg, INK, 2 if is_target else 1, 5)
		_draw_icon_in_rect(slot_r.grow(-2.5), icons[s])


func _draw_mini_card_to_grid(
	area: Rect2, thumb_a: Texture2D, thumb_b: Texture2D, accent: Color, local_t: float, is_new: bool
) -> void:
	var card_w := minf(area.size.x * 0.34, 48.0)
	var card_r := Rect2(
		area.position.x + 6.0, area.get_center().y - card_w * 0.56, card_w, card_w * 1.12
	)
	_draw_box(card_r, NEW_GLOW if is_new else CARD_BG, INK, 1, 6)
	_draw_icon_in_rect(card_r.grow(-6.0), thumb_a)
	var grid_r := Rect2(
		card_r.end.x + 8.0,
		area.position.y + 4.0,
		area.end.x - card_r.end.x - 14.0,
		area.size.y - 8.0
	)
	_draw_mini_grid(grid_r, accent, local_t)
	var sz := minf(grid_r.size.y * 0.76, 34.0)
	var slide := clampf(local_t * 1.4, 0.0, 1.0)
	var pos := grid_r.get_center() + Vector2(-12.0 * (1.0 - slide), -6.0 * (1.0 - slide))
	if thumb_b != null:
		var r_a := Rect2(pos - Vector2(sz * 0.85, sz * 0.45), Vector2(sz * 0.8, sz * 0.8))
		var r_b := Rect2(pos + Vector2(2.0, -sz * 0.45), Vector2(sz * 0.8, sz * 0.8))
		_draw_icon_in_rect(r_a, thumb_a)
		_draw_icon_in_rect(r_b, thumb_b)
	else:
		_draw_icon_in_rect(Rect2(pos - Vector2.ONE * (sz * 0.5), Vector2.ONE * sz), thumb_a)


func _draw_mini_runway_sheet(
	area: Rect2, len_text: String, btn_text: String, clicked: bool
) -> void:
	var card_r := _center_rect(
		area, Vector2(minf(area.size.x * 0.92, 186.0), area.size.y * 0.92), 0.0
	)
	_draw_box(card_r, HUD_CREAM, INK, 2, 8)
	var len_r := Rect2(
		card_r.position + Vector2(6.0, 2.0), Vector2(card_r.size.x - 12.0, card_r.size.y * 0.36)
	)
	_draw_fit_centered_text(len_r, len_text, 10, INK, 7)
	var btn_r := _runway_upgrade_btn_rect(area)
	if clicked:
		btn_r.position.y += 2.0
	_draw_box(btn_r, BTN_GREEN_HI if clicked else BTN_GREEN, INK, 1, 6)
	_draw_fit_centered_text(btn_r.grow_individual(-4.0, 0.0, -4.0, 0.0), btn_text, 10, INK, 7)


func _draw_mini_offer_card(
	area: Rect2, badge_code: String, plane_label: String, btn_text: String, clicked: bool
) -> void:
	var card_r := _center_rect(
		area, Vector2(minf(area.size.x * 0.94, 192.0), area.size.y * 0.90), 0.0
	)
	_draw_box(card_r, CARD_BG, INK, 2, 8)
	var top_h := clampf(card_r.size.y * 0.34, 13.0, 18.0)
	var badge_r := Rect2(card_r.position + Vector2(6.0, 4.0), Vector2(24.0, top_h))
	_draw_box(badge_r, GOLD, INK, 1, 5)
	_draw_fit_centered_text(badge_r, badge_code, 9, INK, 6)
	var plane_r := Rect2(
		badge_r.end.x + 5.0,
		badge_r.position.y,
		maxf(24.0, card_r.end.x - badge_r.end.x - 10.0),
		top_h
	)
	_draw_fit_centered_text(plane_r, plane_label, 10, INK, 6)
	var accept_r := _offer_accept_btn_rect(area)
	if clicked:
		accept_r.position.y += 2.0
	var coin_sz := clampf(accept_r.size.y, 13.0, 18.0)
	var coin_r := Rect2(
		card_r.position.x + 8.0, accept_r.get_center().y - coin_sz * 0.5, coin_sz, coin_sz
	)
	_draw_icon_in_rect(coin_r, ICON_COIN)
	_draw_box(accept_r, BTN_GREEN_HI if clicked else BTN_GREEN, INK, 1, 6)
	_draw_fit_centered_text(accept_r.grow_individual(-3.0, 0.0, -3.0, 0.0), btn_text, 10, INK, 7)


func _draw_mini_staff_card(area: Rect2, btn_text: String, clicked: bool) -> void:
	var card_r := _center_rect(
		area, Vector2(minf(area.size.x * 0.86, 158.0), area.size.y * 0.90), 0.0
	)
	_draw_box(card_r, HUD_CREAM, INK, 2, 8)
	var icon_sz := clampf(card_r.size.y * 0.32, 13.0, 18.0)
	var icon_r := Rect2(card_r.position + Vector2(8.0, 5.0), Vector2(icon_sz, icon_sz))
	_draw_icon_in_rect(icon_r, ICON_STAFF)
	draw_rect(
		Rect2(icon_r.end.x + 6.0, icon_r.get_center().y - 2.5, card_r.size.x - icon_sz - 22.0, 5.0),
		Color(INK.r, INK.g, INK.b, 0.45)
	)
	var hire_r := _staff_hire_btn_rect(area)
	if clicked:
		hire_r.position.y += 2.0
	_draw_box(hire_r, BTN_TEAL_HI if clicked else BTN_TEAL, INK, 1, 6)
	_draw_fit_centered_text(hire_r, "+1  " + btn_text, 11, CARD_BG, 7)


func _draw_runway_asphalt(
	area: Rect2, ext_ratio: float, plane_t: float, plane_span: float, label: String
) -> void:
	var strip := _center_rect(area, Vector2(area.size.x * 0.88, 17.0), 4.0)
	var base_w := strip.size.x * 0.52
	_draw_box(Rect2(strip.position, Vector2(base_w, strip.size.y)), ASPHALT, INK, 1, 3)
	var ext_w := strip.size.x * 0.48 * clampf(ext_ratio, 0.15, 1.0)
	var ext_r := Rect2(strip.position.x + base_w, strip.position.y, ext_w, strip.size.y)
	_draw_box(ext_r, Color(0.32, 0.36, 0.44, 1.0), TEAL, 2 if ext_ratio < 0.99 else 1, 3)
	var mid_y := strip.get_center().y
	for d in 4:
		var dx := strip.position.x + 10.0 + float(d) * (strip.size.x * 0.22)
		if dx + 8.0 < strip.position.x + base_w + ext_w - 4.0:
			draw_line(Vector2(dx, mid_y), Vector2(dx + 8.0, mid_y), GOLD, 2.0)
	if plane_t >= 0.0:
		var px := lerpf(strip.position.x + 12.0, strip.end.x - 16.0, plane_t)
		var py := strip.position.y - 10.0 * (1.0 - clampf(plane_t * 1.5, 0.0, 1.0)) - 2.0
		_draw_plane_silhouette(Vector2(px, py), plane_span, CARD_BG)
	if label != "":
		_draw_centered_text(Rect2(area.position, Vector2(area.size.x, 16.0)), label, 10, INK)


func _draw_queue_full_disc(center: Vector2, radius: float) -> void:
	draw_circle(center, radius, INK)
	draw_circle(center, radius - 2.0, QUEUE_HONEY)
	for x_off in [-radius * 0.42, 0.0, radius * 0.42]:
		var head := center + Vector2(x_off, -radius * 0.25)
		draw_circle(head, radius * 0.16, INK)
		draw_line(head + Vector2(0.0, radius * 0.22), head + Vector2(0.0, radius * 0.56), INK, 2.2)


func _draw_late_bubble(bubble_r: Rect2, pax_pos: Vector2, text: String) -> void:
	_draw_box(bubble_r, CARD_BG, INK, 2, 10)
	var tip_x := clampf(pax_pos.x, bubble_r.position.x + 8.0, bubble_r.end.x - 10.0)
	var tip := PackedVector2Array(
		[
			Vector2(tip_x - 3.0, bubble_r.end.y - 1.0),
			Vector2(tip_x + 5.0, bubble_r.end.y - 1.0),
			Vector2(tip_x + 1.0, bubble_r.end.y + 5.0),
		]
	)
	draw_colored_polygon(tip, CARD_BG)
	draw_line(tip[0], tip[2], INK, 1.6)
	draw_line(tip[2], tip[1], INK, 1.6)
	_draw_fit_centered_text(
		bubble_r.grow_individual(-4.0, 0.0, -4.0, 0.0), text, 10, CORAL.darkened(0.15), 7
	)


func _draw_clock_badge(center: Vector2, radius: float, ring_col: Color) -> void:
	draw_circle(center, radius, INK)
	draw_circle(center, radius - 2.0, CARD_BG)
	draw_arc(center, radius - 2.0, -PI * 0.5, PI * 0.85, 18, ring_col, 2.2)
	draw_line(center, center + Vector2(0.0, -radius * 0.52), INK, 2.0)
	draw_line(center, center + Vector2(radius * 0.42, radius * 0.18), CORAL, 2.0)


func _draw_rating_drop_card(area: Rect2, local_t: float) -> void:
	var card_r := _center_rect(
		area, Vector2(minf(area.size.x * 0.88, 170.0), area.size.y * 0.86), 0.0
	)
	_draw_box(card_r, HUD_CREAM, INK, 2, 8)
	var meter_h := clampf(card_r.size.y * 0.25, 8.0, 12.0)
	var meter_r := Rect2(
		card_r.position + Vector2(10.0, card_r.size.y * 0.18),
		Vector2(card_r.size.x * 0.54, meter_h)
	)
	_draw_box(meter_r, Color(0.87, 0.85, 0.81, 1.0), INK, 1, 3)
	var ratio := lerpf(0.68, 0.24, clampf(local_t * 1.2, 0.0, 1.0))
	var fill_col := AMBER if ratio > 0.4 else BTN_CORAL
	draw_rect(
		Rect2(
			meter_r.position + Vector2(2.0, 2.0),
			Vector2(maxf(2.0, (meter_r.size.x - 4.0) * ratio), maxf(2.0, meter_h - 4.0))
		),
		fill_col
	)
	var star_top := meter_r.end.y + 2.0
	var star_h := maxf(10.0, card_r.end.y - star_top - 4.0)
	var star_r := Rect2(card_r.position.x + 10.0, star_top, card_r.size.x * 0.54, star_h)
	_draw_fit_centered_text(star_r, "-★", 13, CORAL.darkened(0.2), 8)
	var arr_x := card_r.end.x - 20.0
	var top_y := card_r.position.y + clampf(card_r.size.y * 0.18, 7.0, 11.0)
	var bot_y := card_r.end.y - clampf(card_r.size.y * 0.18, 7.0, 11.0)
	draw_line(Vector2(arr_x, top_y), Vector2(arr_x, bot_y), CORAL, 2.8)
	draw_polyline(
		PackedVector2Array(
			[
				Vector2(arr_x - 5.5, bot_y - 5.5),
				Vector2(arr_x, bot_y),
				Vector2(arr_x + 5.5, bot_y - 5.5),
			]
		),
		CORAL,
		2.4,
		true
	)


func _cursor_target(rects: Array[Rect2], idx: int, spec: Dictionary) -> Vector2:
	var area := _content_area(rects[idx])
	var pt := area.get_center()
	var mode := str(spec.get("mode", ""))
	if idx == 0:
		if mode == "top_bar_action":
			var is_planner := str(spec.get("variant", "")) == "planner"
			var target_r := _planner_btn_rect(area) if is_planner else _top_row_slot_rect(area, 2)
			pt = _pill_click_point(target_r, 0.84 if is_planner else 0.78, 0.72)
		elif mode == "runway_upgrade":
			pt = _pill_click_point(_top_row_slot_rect(area, 1), 0.78, 0.72)
		elif spec.has("bar_slot"):
			var bar_y := (
				clampf(area.size.y * 0.14, 5.0, 9.0)
				if mode == "hud_place_staff" or mode == "baggage_flow"
				else 0.0
			)
			pt = _build_bar_slot_rect(area, int(spec["bar_slot"]), bar_y).get_center()
	elif idx == 1:
		if mode == "top_bar_action":
			pt = _pill_click_point(_offer_accept_btn_rect(area), 0.84, 0.72)
		elif mode == "runway_upgrade":
			pt = _pill_click_point(_runway_upgrade_btn_rect(area), 0.88, 0.72)
		elif mode == "staff_hire":
			pt = _pill_click_point(_staff_hire_btn_rect(area), 0.84, 0.72)
		else:
			pt = area.get_center() + Vector2(18.0, 2.0)
	return pt


func _draw_cursor_overlay(rects: Array[Rect2], spec: Dictionary) -> void:
	var active := step_index()
	if not step_has_cursor(_topic_id, active):
		return
	var local_t := _step_t(active)
	var target := _cursor_target(rects, active, spec)
	var from := target + Vector2(-22.0, 12.0)
	if active > 0 and step_has_cursor(_topic_id, active - 1):
		from = _cursor_target(rects, active - 1, spec)
	var move_t := clampf(local_t / 0.35, 0.0, 1.0)
	var pos := from.lerp(target, move_t)
	if local_t >= 0.35 and local_t <= 0.82:
		var ripple_t := (local_t - 0.35) / 0.47
		var radius := 5.0 + ripple_t * 13.0
		var r_col := Color(_tint.r, _tint.g, _tint.b, 1.0 - ripple_t)
		draw_arc(pos, radius, 0.0, TAU, 24, r_col, 2.2)
	var arrow := PackedVector2Array(
		[
			pos,
			pos + Vector2(0.0, 14.0),
			pos + Vector2(4.0, 10.5),
			pos + Vector2(7.5, 16.0),
			pos + Vector2(10.0, 14.8),
			pos + Vector2(6.5, 9.2),
			pos + Vector2(11.0, 8.8),
			pos,
		]
	)
	draw_colored_polygon(arrow, CARD_BG)
	draw_polyline(arrow, INK, 1.6, true)


func _draw_mini_grid(rect: Rect2, accent: Color, local_t: float) -> void:
	_draw_box(rect, FLOOR_BG, INK, 1, 6)
	var line_col := Color(INK.r, INK.g, INK.b, 0.14)
	for c in range(1, 3):
		var x := rect.position.x + rect.size.x * float(c) / 3.0
		draw_line(Vector2(x, rect.position.y + 2.0), Vector2(x, rect.end.y - 2.0), line_col, 1.0)
	for r in range(1, 2):
		var y := rect.position.y + rect.size.y * float(r) / 2.0
		draw_line(Vector2(rect.position.x + 2.0, y), Vector2(rect.end.x - 2.0, y), line_col, 1.0)
	var glow_alpha := 0.25 + 0.25 * sin(local_t * TAU)
	var center_cell := Rect2(rect.get_center() - Vector2(16.0, 12.0), Vector2(32.0, 24.0))
	draw_rect(center_cell, Color(accent.r, accent.g, accent.b, glow_alpha))


func _draw_icon_in_rect(rect: Rect2, tex: Texture2D) -> void:
	if tex == null:
		return
	var side := minf(rect.size.x, rect.size.y)
	var pos := rect.get_center() - Vector2.ONE * (side * 0.5)
	draw_texture_rect(tex, Rect2(pos, Vector2.ONE * side), false)


func _draw_pax_dot(pos: Vector2, col: Color) -> void:
	draw_circle(pos, 6.2, INK)
	draw_circle(pos, 4.6, col)


func _draw_check_badge(pos: Vector2, lit: bool) -> void:
	var bg := GREEN if lit else Color(0.92, 0.93, 0.95, 1.0)
	draw_circle(pos, 8.5, INK)
	draw_circle(pos, 7.0, bg)
	var tick := PackedVector2Array(
		[pos + Vector2(-3.5, 0.0), pos + Vector2(-1.0, 3.0), pos + Vector2(4.0, -3.0)]
	)
	draw_polyline(tick, CARD_BG if lit else INK, 1.8, true)


func _draw_plane_silhouette(center: Vector2, span: float, col: Color) -> void:
	var body := PackedVector2Array(
		[
			center + Vector2(-span, 0.0),
			center + Vector2(-span * 0.2, -span * 0.18),
			center + Vector2(-span * 0.35, -span * 0.72),
			center + Vector2(0.0, -span * 0.18),
			center + Vector2(span * 0.85, -span * 0.14),
			center + Vector2(span, 0.0),
			center + Vector2(span * 0.85, span * 0.14),
			center + Vector2(0.0, span * 0.18),
			center + Vector2(-span * 0.35, span * 0.72),
			center + Vector2(-span * 0.2, span * 0.18),
		]
	)
	draw_colored_polygon(body, col)
	draw_polyline(body, INK, 1.4, true)


func _draw_footer_label(card_rect: Rect2, text: String) -> void:
	if text == "":
		return
	var fsize := clampi(roundi(size.y * 0.098), 10, 13)
	var label_rect := Rect2(
		card_rect.position.x + 6.0,
		card_rect.end.y - float(fsize) - 7.0,
		card_rect.size.x - 12.0,
		float(fsize) + 4.0
	)
	_draw_fit_centered_text(label_rect, text, fsize, INK, 7)


func _draw_centered_text(rect: Rect2, text: String, fsize: int, col: Color) -> void:
	var font := get_theme_font(&"font", &"HudSmall")
	if font == null:
		return
	var half_span := (font.get_ascent(fsize) - font.get_descent(fsize)) * 0.5
	var baseline := rect.position.y + rect.size.y * 0.5 + half_span
	draw_string(
		font,
		Vector2(rect.position.x, baseline),
		text,
		HORIZONTAL_ALIGNMENT_CENTER,
		rect.size.x,
		fsize,
		col
	)


func _draw_fit_centered_text(
	rect: Rect2, text: String, max_fsize: int, col: Color, min_fsize := 6
) -> void:
	var font := get_theme_font(&"font", &"HudSmall")
	if font == null:
		return
	var fsize := max_fsize
	while fsize > min_fsize:
		if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x <= rect.size.x:
			break
		fsize -= 1
	_draw_centered_text(rect, text, fsize, col)


func _step_t(idx: int) -> float:
	if idx == 0:
		return clampf(_phase / 0.333, 0.0, 1.0)
	if idx == 1:
		return clampf((_phase - 0.333) / 0.334, 0.0, 1.0)
	return clampf((_phase - 0.667) / 0.333, 0.0, 1.0)


static func _content_area(card_rect: Rect2) -> Rect2:
	return Rect2(
		card_rect.position.x + 8.0,
		card_rect.position.y + 18.0,
		maxf(24.0, card_rect.size.x - 16.0),
		maxf(24.0, card_rect.size.y - 42.0)
	)


static func _pill_click_point(rect: Rect2, rx: float, ry: float) -> Vector2:
	return rect.position + Vector2(rect.size.x * rx, rect.size.y * ry)


static func _top_row_slot_rect(area: Rect2, slot: int) -> Rect2:
	var bar_w := minf(area.size.x * 0.96, 214.0)
	var bar_h := minf(area.size.y * 0.58, 30.0)
	var bar_r := _center_rect(area, Vector2(bar_w, bar_h), 0.0)
	var pad := 4.0
	var gap := 4.0
	var slot_w := (bar_r.size.x - pad * 2.0 - gap * 2.0) / 3.0
	return Rect2(
		bar_r.position.x + pad + float(slot) * (slot_w + gap),
		bar_r.position.y + pad,
		slot_w,
		bar_r.size.y - pad * 2.0
	)


static func _build_bar_slot_rect(area: Rect2, slot: int, y_shift := 0.0) -> Rect2:
	var bar_w := minf(area.size.x * 0.96, 224.0)
	var bar_h := clampf(area.size.y * 0.56, 22.0, 34.0)
	var bar_r := _center_rect(area, Vector2(bar_w, bar_h), y_shift)
	var pad := 4.0
	var gap := 2.5
	var slot_w := (bar_r.size.x - pad * 2.0 - gap * 7.0) / 8.0
	var slot_h := minf(bar_r.size.y - pad * 2.0, slot_w)
	var top_y := bar_r.get_center().y - slot_h * 0.5
	return Rect2(bar_r.position.x + pad + float(slot) * (slot_w + gap), top_y, slot_w, slot_h)


static func _planner_btn_rect(area: Rect2) -> Rect2:
	var w := minf(area.size.x * 0.84, 148.0)
	var h := minf(area.size.y * 0.58, 30.0)
	return _center_rect(area, Vector2(w, h), 0.0)


static func _offer_accept_btn_rect(area: Rect2) -> Rect2:
	var card_r := _center_rect(
		area, Vector2(minf(area.size.x * 0.94, 192.0), area.size.y * 0.90), 0.0
	)
	var btn_w := minf(card_r.size.x * 0.44, 68.0)
	var btn_h := clampf(card_r.size.y * 0.36, 14.0, 22.0)
	return Rect2(card_r.end - Vector2(btn_w + 7.0, btn_h + 4.0), Vector2(btn_w, btn_h))


static func _runway_upgrade_btn_rect(area: Rect2) -> Rect2:
	var card_r := _center_rect(
		area, Vector2(minf(area.size.x * 0.92, 186.0), area.size.y * 0.92), 0.0
	)
	var btn_h := clampf(card_r.size.y * 0.44, 15.0, 22.0)
	return Rect2(
		Vector2(card_r.position.x + 8.0, card_r.end.y - btn_h - 4.0),
		Vector2(card_r.size.x - 16.0, btn_h)
	)


static func _staff_hire_btn_rect(area: Rect2) -> Rect2:
	var card_r := _center_rect(
		area, Vector2(minf(area.size.x * 0.86, 158.0), area.size.y * 0.90), 0.0
	)
	var btn_h := clampf(card_r.size.y * 0.44, 15.0, 22.0)
	return Rect2(
		Vector2(card_r.position.x + 8.0, card_r.end.y - btn_h - 5.0),
		Vector2(card_r.size.x - 16.0, btn_h)
	)


static func _center_rect(outer: Rect2, sz: Vector2, y_shift := 0.0) -> Rect2:
	var c := outer.get_center() + Vector2(0.0, y_shift)
	return Rect2(c - sz * 0.5, sz)
