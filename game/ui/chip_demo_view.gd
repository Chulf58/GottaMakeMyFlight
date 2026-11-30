class_name ChipDemoView
extends Control
## Animated 2D mini-demo shown inside IntroDialogue's chip callout underneath
## the help text (decision dialog-help-chip-animated-mini-demos-and-non-
## duplicate-hover). Reuses the project's 3D thumbnails and SVG HUD icons,
## animates during pause (PROCESS_MODE_ALWAYS), and supports deterministic
## phase stepping for tests and plate captures.

const DEFAULT_HEIGHT := 132.0
const MIN_HEIGHT := 88.0
const CYCLE_SECONDS := 3.6

const INK := Color(0.10, 0.13, 0.26, 1.0)
const PAPER := Color(0.95, 0.91, 0.83, 1.0)
const CARD_BG := Color(0.99, 0.98, 0.94, 1.0)
const FLOOR_BG := Color(0.87, 0.91, 0.89, 1.0)
const GOLD := Color(0.98, 0.80, 0.30, 1.0)
const GREEN := Color(0.22, 0.62, 0.36, 1.0)
const CORAL := Color(0.80, 0.30, 0.25, 1.0)
const TEAL := Color(0.24, 0.56, 0.72, 1.0)
const AMBER := Color(0.86, 0.56, 0.16, 1.0)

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

const THUMB_DESK := preload("res://assets/ui/thumbnails/desk.png")
const THUMB_SCANNER := preload("res://assets/ui/thumbnails/scanner.png")
const THUMB_SECURITY_LANE := preload("res://assets/ui/thumbnails/security_lane.png")
const THUMB_GATE_DESK := preload("res://assets/ui/thumbnails/gate_desk.png")
const THUMB_REMOTE_STAND := preload("res://assets/ui/thumbnails/remote_stand.png")
const THUMB_CAFE_ROOM := preload("res://assets/ui/thumbnails/cafe_room.png")
const THUMB_BAG_ROOM := preload("res://assets/ui/thumbnails/bag_room.png")
const THUMB_BELT := preload("res://assets/ui/thumbnails/belt.png")
const THUMB_CART := preload("res://assets/ui/thumbnails/cart.png")
const THUMB_SEATS := preload("res://assets/ui/thumbnails/seats.png")
const THUMB_LOUNGE_SOFA := preload("res://assets/ui/thumbnails/lounge_sofa.png")
const THUMB_KIOSK_ROOM := preload("res://assets/ui/thumbnails/kiosk_room.png")
const THUMB_DUTY_FREE_ROOM := preload("res://assets/ui/thumbnails/duty_free_room.png")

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
	_draw_box(stage_rect, PAPER, Color(_tint.r, _tint.g, _tint.b, 0.72), 2, 10)
	_draw_stage_stripes(stage_rect)

	var pad_x := clampf(size.x * 0.016, 8.0, 14.0)
	var pad_y := clampf(size.y * 0.07, 6.0, 10.0)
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
		_draw_flow_arrow(Vector2(gap_x + 4.0, mid_y), arrow_w - 8.0, i == active)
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
			"icon": ICON_CHECKIN,
			"tab": t.tr("Operations", "build menu"),
			"thumb": THUMB_DESK,
			"item": t.tr("Check-in desk", "build menu"),
			"outcome": t.tr("Staff", "build menu"),
			"accent": TEAL,
		},
		"security_intro":
		{
			"mode": "hud_place_staff",
			"icon": ICON_SECURITY,
			"tab": t.tr("Operations", "build menu"),
			"thumb": THUMB_SCANNER,
			"item": t.tr("Security scanner", "item name"),
			"outcome": t.tr("Staff", "build menu"),
			"accent": AMBER,
		},
		"staff":
		{
			"mode": "staff_hire",
			"icon": ICON_STAFF,
			"tab": t.tr("Staff", "build menu"),
			"item": t.tr("Hire"),
			"thumbs": [THUMB_DESK, THUMB_SCANNER, THUMB_GATE_DESK],
			"outcome": t.tr("Check-in"),
			"accent": GREEN,
		},
		"first_flight":
		{
			"mode": "top_bar_action",
			"variant": "planner",
			"icon": ICON_GATES,
			"tab": t.tr("Planner ({key})").format({"key": "P"}),
			"thumb": THUMB_GATE_DESK,
			"item": t.tr("Gate desk", "build menu"),
			"outcome": "Oslo · A",
			"accent": TEAL,
		},
		"offers":
		{
			"mode": "top_bar_action",
			"variant": "offers",
			"icon": ICON_COIN,
			"tab": t.tr("Offers"),
			"thumb": THUMB_GATE_DESK,
			"item": t.tr("Accept"),
			"outcome": t.tr("New flight"),
			"accent": AMBER,
		},
		"runway_planes":
		{
			"mode": "runway_planes",
			"icon": ICON_GATES,
			"tab": t.tr("Longer runway"),
			"item": t.tr("Bigger planes"),
			"outcome": t.tr("Higher fares"),
			"accent": TEAL,
		},
		"runway_offers":
		{
			"mode": "top_bar_action",
			"variant": "offers",
			"icon": ICON_COIN,
			"tab": t.tr("Offers"),
			"thumb": THUMB_REMOTE_STAND,
			"item": t.tr("Accept"),
			"outcome": t.tr("Remote stand", "build menu"),
			"accent": AMBER,
		},
		"major_event":
		{
			"mode": "incident_notice",
			"variant": "event",
			"icon": ICON_SERVICES,
			"tab": t.tr("Notice"),
			"thumb": THUMB_SECURITY_LANE,
			"item": t.tr("Prepare staff"),
			"outcome": t.tr("Ready"),
			"accent": CORAL,
		},
		"unlock_food":
		{
			"mode": "unlock_build",
			"variant": "food",
			"icon": ICON_FOOD,
			"tab": t.tr("Food & Drink", "build menu"),
			"thumb": THUMB_CAFE_ROOM,
			"item": t.tr("Cafe", "build menu"),
			"outcome": t.tr("Happy pax"),
			"accent": AMBER,
		},
		"unlock_security":
		{
			"mode": "unlock_build",
			"variant": "security",
			"icon": ICON_LANE,
			"tab": t.tr("Operations", "build menu"),
			"thumb": THUMB_SECURITY_LANE,
			"item": t.tr("Security lane", "build menu"),
			"outcome": t.tr("Security"),
			"accent": TEAL,
		},
		"unlock_baggage":
		{
			"mode": "baggage_flow",
			"icon": ICON_BAGGAGE,
			"tab": t.tr("Baggage"),
			"thumb": THUMB_BELT,
			"thumb_b": THUMB_BAG_ROOM,
			"item": t.tr("Baggage belt", "item name"),
			"outcome": t.tr("Bags loaded"),
			"accent": AMBER,
		},
		"unlock_comfort":
		{
			"mode": "unlock_build",
			"variant": "comfort",
			"icon": ICON_LEISURE,
			"tab": t.tr("Facilities", "build menu"),
			"thumb": THUMB_SEATS,
			"thumb_b": THUMB_LOUNGE_SOFA,
			"item": t.tr("Seats", "build menu"),
			"outcome": t.tr("Comfort"),
			"accent": GREEN,
		},
		"unlock_runway":
		{
			"mode": "runway_upgrade",
			"icon": ICON_GATES,
			"tab": t.tr("Top bar: Runway"),
			"item": t.tr("Upgrade runway"),
			"outcome": t.tr("Bigger planes"),
			"accent": TEAL,
		},
		"unlock_more":
		{
			"mode": "unlock_build",
			"variant": "more",
			"icon": ICON_SHOPS,
			"tab": t.tr("Shops", "build menu"),
			"thumb": THUMB_KIOSK_ROOM,
			"thumb_b": THUMB_DUTY_FREE_ROOM,
			"item": t.tr("Kiosk", "build menu"),
			"outcome": t.tr("Shop & earn"),
			"accent": TEAL,
		},
		"incident_reward":
		{
			"mode": "incident_notice",
			"variant": "reward",
			"icon": ICON_COIN,
			"tab": t.tr("Reward"),
			"thumb": THUMB_GATE_DESK,
			"item": t.tr("Bonus coins"),
			"outcome": "+$$",
			"accent": GREEN,
		},
		"incident_risk":
		{
			"mode": "incident_notice",
			"variant": "risk",
			"icon": ICON_SERVICES,
			"tab": t.tr("Risk"),
			"thumb": THUMB_SECURITY_LANE,
			"item": t.tr("If it fails"),
			"outcome": "-★",
			"accent": CORAL,
		},
		"default":
		{
			"mode": "hud_place_staff",
			"icon": ICON_CHECKIN,
			"tab": t.tr("Operations", "build menu"),
			"thumb": THUMB_DESK,
			"item": t.tr("Check-in desk", "build menu"),
			"outcome": t.tr("Staff", "build menu"),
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


func _draw_stage_stripes(stage: Rect2) -> void:
	var band := Rect2(stage.position.x + 2.0, stage.position.y + 2.0, stage.size.x - 4.0, 5.0)
	draw_rect(band, Color(_tint.r, _tint.g, _tint.b, 0.20))


func _draw_beat_frame(rect: Rect2, idx: int, active: bool, spec: Dictionary) -> void:
	var accent: Color = spec.get("accent", _tint)
	var border := accent if active else Color(INK.r, INK.g, INK.b, 0.35)
	var bg := CARD_BG if active else Color(0.98, 0.96, 0.91, 0.88)
	_draw_box(rect, bg, border, 2 if active else 1, 8)
	var badge := Rect2(rect.position + Vector2(6.0, 6.0), Vector2(18.0, 18.0))
	_draw_box(badge, accent if active else Color(INK.r, INK.g, INK.b, 0.16), INK, 1, 9)
	var num_col := CARD_BG if active else INK
	_draw_centered_text(badge, str(idx + 1), 11, num_col)


func _draw_flow_arrow(start: Vector2, width: float, active: bool) -> void:
	var pulse := 0.5 + 0.5 * sin(_phase * TAU * 3.0)
	var col := Color(_tint.r, _tint.g, _tint.b, 0.95 if active else 0.45)
	var shift := (pulse * 4.0 - 2.0) if active else 0.0
	var cx := start.x + width * 0.5 + shift
	var cy := start.y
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
			_draw_runway_planes(rect, idx, spec)
		"runway_upgrade":
			_draw_runway_upgrade(rect, idx, spec)
		"baggage_flow":
			_draw_baggage_flow(rect, idx, spec)
		"incident_notice":
			_draw_incident_notice(rect, idx, spec)
		_:
			_draw_unlock_build(rect, idx, spec)


func _draw_hud_place_staff(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var accent: Color = spec.get("accent", TEAL)
	var local_t := _step_t(idx)
	if idx == 0:
		var btn_w := minf(rect.size.x * 0.62, 136.0)
		var btn_rect := _center_rect(rect, Vector2(btn_w, rect.size.y * 0.44), -6.0)
		var press_y := 2.0 if local_t > 0.35 and local_t < 0.72 else 0.0
		btn_rect.position.y += press_y
		var btn_bg := Color(0.55, 0.81, 0.81, 1.0) if step_index() == 0 else CARD_BG
		_draw_box(btn_rect, btn_bg, INK, 2, 8)
		_draw_icon_in_rect(_icon_area(btn_rect, 0.62), spec.get("icon") as Texture2D)
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		var floor_r := _center_rect(rect, Vector2(rect.size.x * 0.72, rect.size.y * 0.56), -7.0)
		_draw_mini_grid(floor_r, accent, local_t)
		var thumb := spec.get("thumb") as Texture2D
		var icon_sz := minf(floor_r.size.y * 0.78, 46.0)
		var slide := clampf(local_t * 1.4, 0.0, 1.0)
		var offset := Vector2(-18.0 * (1.0 - slide), -10.0 * (1.0 - slide))
		var pos := floor_r.get_center() + offset
		var thumb_r := Rect2(pos - Vector2.ONE * (icon_sz * 0.5), Vector2.ONE * icon_sz)
		_draw_icon_in_rect(thumb_r, thumb)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var thumb := spec.get("thumb") as Texture2D
		var side := rect.size.y * 0.48
		var station_r := _center_rect(rect, Vector2(side, side), -6.0)
		station_r.position.x -= 16.0
		_draw_icon_in_rect(station_r, thumb)
		var badge_r := Rect2(station_r.end - Vector2(18.0, 18.0), Vector2(22.0, 22.0))
		_draw_box(badge_r, GREEN, INK, 1, 11)
		_draw_icon_in_rect(badge_r.grow(-3.0), ICON_STAFF)
		var pax_x := lerpf(rect.position.x + 22.0, station_r.position.x + 6.0, local_t)
		var pax_y := station_r.get_center().y + 4.0
		_draw_pax_dot(Vector2(pax_x, pax_y), GREEN if local_t > 0.65 else GOLD)
		_draw_check_badge(Vector2(rect.end.x - 24.0, station_r.get_center().y), local_t > 0.65)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_staff_hire(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var local_t := _step_t(idx)
	if idx == 0:
		var btn_r := _center_rect(rect, Vector2(rect.size.y * 0.46, rect.size.y * 0.44), -6.0)
		if step_index() == 0 and local_t > 0.35 and local_t < 0.72:
			btn_r.position.y += 2.0
		var btn_bg := Color(0.80, 0.89, 0.76, 1.0) if step_index() == 0 else CARD_BG
		_draw_box(btn_r, btn_bg, INK, 2, 8)
		_draw_icon_in_rect(btn_r.grow(-7.0), ICON_STAFF)
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		var hire_w := minf(rect.size.x * 0.66, 138.0)
		var hire_r := _center_rect(rect, Vector2(hire_w, rect.size.y * 0.38), -6.0)
		var pressed := step_index() == 1 and local_t > 0.35 and local_t < 0.75
		if pressed:
			hire_r.position.y += 2.0
		var h_bg := Color(0.58, 0.82, 0.56, 1.0) if pressed else Color(0.80, 0.89, 0.76, 1.0)
		_draw_box(hire_r, h_bg, INK, 2, 8)
		_draw_centered_text(hire_r, "+1  " + str(spec.get("item", "")), 12, INK)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var thumbs: Array = spec.get("thumbs", [])
		var count := mini(thumbs.size(), 3)
		var slot_sz := minf(rect.size.y * 0.40, 38.0)
		var start_x := rect.get_center().x - (float(count) * (slot_sz + 8.0) - 8.0) * 0.5
		var top_y := rect.get_center().y - slot_sz * 0.62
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
	if idx == 0:
		var bg := Color(0.98, 0.86, 0.52, 1.0)
		if variant != "offers":
			bg = Color(0.55, 0.81, 0.81, 1.0)
		var tab_text := str(spec.get("tab", ""))
		_draw_top_bar_pill_beat(rect, spec.get("icon") as Texture2D, tab_text, tab_text, bg)
	elif idx == 1:
		if variant == "planner":
			var bar_r := _center_rect(rect, Vector2(rect.size.x * 0.76, rect.size.y * 0.44), -6.0)
			_draw_box(bar_r, FLOOR_BG, INK, 1, 6)
			var slot_sz := Vector2(bar_r.size.x * 0.55, bar_r.size.y - 16.0)
			var slot := Rect2(bar_r.position + Vector2(10.0, 8.0), slot_sz)
			_draw_box(slot, Color(0.55, 0.81, 0.81, 1.0), TEAL, 2, 5)
			var marker_x := lerpf(bar_r.position.x + 8.0, bar_r.end.x - 8.0, local_t)
			var top_pt := Vector2(marker_x, bar_r.position.y + 2.0)
			var bot_pt := Vector2(marker_x, bar_r.end.y - 2.0)
			draw_line(top_pt, bot_pt, CORAL, 2.0)
		else:
			var card_r := _center_rect(rect, Vector2(rect.size.x * 0.74, rect.size.y * 0.48), -6.0)
			_draw_box(card_r, CARD_BG, INK, 1, 6)
			var accept_pos := card_r.end - Vector2(68.0, card_r.size.y * 0.72)
			var accept_r := Rect2(accept_pos, Vector2(60.0, card_r.size.y * 0.52))
			var hi := step_index() == 1 and local_t > 0.35
			var col := Color(0.58, 0.82, 0.56, 1.0) if hi else Color(0.80, 0.89, 0.76, 1.0)
			_draw_box(accept_r, col, INK, 1, 6)
			_draw_centered_text(accept_r, str(spec.get("item", "")), 10, INK)
			var coin_r := Rect2(card_r.position + Vector2(8.0, 6.0), Vector2(22.0, 22.0))
			_draw_icon_in_rect(coin_r, ICON_COIN)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var thumb := spec.get("thumb") as Texture2D
		var gate_sz := rect.size.y * 0.46
		var gate_r := _center_rect(rect, Vector2(gate_sz, gate_sz), -6.0)
		gate_r.position.x -= 16.0
		_draw_icon_in_rect(gate_r, thumb)
		if variant == "planner":
			for p in 3:
				var pt := fposmod(local_t + float(p) * 0.28, 1.0)
				var px := lerpf(gate_r.end.x + 4.0, rect.end.x - 16.0, pt)
				_draw_pax_dot(Vector2(px, gate_r.get_center().y), TEAL)
		else:
			var lift := -10.0 * local_t
			var coin_r := Rect2(gate_r.end + Vector2(6.0, -24.0 + lift), Vector2(20.0, 20.0))
			_draw_icon_in_rect(coin_r, ICON_COIN)
			_draw_check_badge(
				Vector2(rect.end.x - 22.0, gate_r.get_center().y + 6.0), local_t > 0.35
			)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_runway_planes(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var local_t := _step_t(idx)
	if idx == 0:
		var strip := _center_rect(rect, Vector2(rect.size.x * 0.82, 22.0), -6.0)
		var base_w := strip.size.x * 0.52
		var base_r := Rect2(strip.position, Vector2(base_w, strip.size.y))
		_draw_box(base_r, Color(0.24, 0.27, 0.34, 1.0), INK, 1, 4)
		var ext_w := strip.size.x * 0.48 * clampf(local_t * 1.4, 0.15, 1.0)
		var ext := Rect2(strip.position.x + base_w, strip.position.y, ext_w, strip.size.y)
		_draw_box(ext, Color(0.32, 0.36, 0.44, 1.0), TEAL, 2, 4)
		var mid_y := strip.get_center().y
		for d in 4:
			var dx := strip.position.x + 12.0 + float(d) * (strip.size.x * 0.21)
			if dx + 8.0 < strip.position.x + base_w + ext_w:
				draw_line(Vector2(dx, mid_y), Vector2(dx + 8.0, mid_y), CARD_BG, 2.0)
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		var strip := _center_rect(rect, Vector2(rect.size.x * 0.84, 18.0), 4.0)
		_draw_box(strip, Color(0.24, 0.27, 0.34, 1.0), INK, 1, 4)
		var plane_x := lerpf(rect.position.x + 24.0, rect.end.x - 28.0, local_t)
		var descend := 1.0 - clampf(local_t * 1.6, 0.0, 1.0)
		var plane_y := strip.position.y - 16.0 * descend - 2.0
		_draw_plane_silhouette(Vector2(plane_x, plane_y), 14.0, CARD_BG)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var plane_pos := Vector2(rect.position.x + 34.0, rect.get_center().y - 6.0)
		_draw_plane_silhouette(plane_pos, 18.0, TEAL)
		for i in 4:
			var offset := float(i) * 10.0
			var pt := fposmod(local_t + float(i) * 0.2, 1.0)
			var px := lerpf(plane_pos.x + 22.0, rect.end.x - 24.0, pt)
			_draw_pax_dot(Vector2(px, plane_pos.y - 8.0 + offset * 0.4), TEAL)
		var coin_r := Rect2(rect.end.x - 32.0, rect.get_center().y - 18.0, 20.0, 20.0)
		_draw_icon_in_rect(coin_r, ICON_COIN)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_runway_upgrade(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var local_t := _step_t(idx)
	if idx == 0:
		_draw_top_bar_pill_beat(
			rect,
			spec.get("icon") as Texture2D,
			tr("Runway"),
			str(spec.get("tab", "")),
			Color(0.55, 0.81, 0.81, 1.0)
		)
	elif idx == 1:
		var card_r := _center_rect(rect, Vector2(rect.size.x * 0.82, rect.size.y * 0.58), -7.0)
		_draw_box(card_r, CARD_BG, INK, 1, 6)
		var size_r := Rect2(
			card_r.position + Vector2(6.0, 4.0), Vector2(card_r.size.x - 12.0, card_r.size.y * 0.34)
		)
		_draw_centered_text(size_r, "384 m -> 640 m", 10, INK)
		var btn_h := maxf(18.0, card_r.size.y * 0.44)
		var btn_r := Rect2(
			Vector2(card_r.position.x + 8.0, card_r.end.y - btn_h - 5.0),
			Vector2(card_r.size.x - 16.0, btn_h)
		)
		var clicked := step_index() == 1 and local_t > 0.35
		if clicked and local_t < 0.75:
			btn_r.position.y += 2.0
		var btn_bg := Color(0.58, 0.82, 0.56, 1.0) if clicked else Color(0.80, 0.89, 0.76, 1.0)
		_draw_box(btn_r, btn_bg, INK, 1, 6)
		_draw_centered_text(btn_r, str(spec.get("item", "")), 10, INK)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var strip := _center_rect(rect, Vector2(rect.size.x * 0.82, 16.0), 4.0)
		_draw_box(strip, Color(0.24, 0.27, 0.34, 1.0), INK, 1, 4)
		var mid_y := strip.get_center().y
		for d in 4:
			var dx := strip.position.x + 10.0 + float(d) * (strip.size.x * 0.22)
			draw_line(Vector2(dx, mid_y), Vector2(dx + 8.0, mid_y), CARD_BG, 2.0)
		var plane_x := lerpf(rect.position.x + 26.0, rect.end.x - 42.0, local_t)
		_draw_plane_silhouette(Vector2(plane_x, strip.position.y - 12.0), 16.0, CARD_BG)
		var badge_r := Rect2(rect.end.x - 32.0, rect.position.y + 10.0, 22.0, 22.0)
		_draw_box(badge_r, Color(0.98, 0.86, 0.52, 1.0), INK, 1, 11)
		_draw_icon_in_rect(badge_r.grow(-3.0), ICON_COIN)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_baggage_flow(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var local_t := _step_t(idx)
	if idx == 0:
		_draw_build_tab_beat(rect, spec.get("icon") as Texture2D, str(spec.get("tab", "")))
	elif idx == 1:
		var belt_r := _center_rect(rect, Vector2(rect.size.x * 0.80, 14.0), -2.0)
		_draw_box(belt_r, Color(0.30, 0.34, 0.42, 1.0), INK, 1, 5)
		var bag_r := Rect2(belt_r.end.x - 34.0, belt_r.position.y - 24.0, 34.0, 34.0)
		_draw_icon_in_rect(bag_r, THUMB_BAG_ROOM)
		for i in 2:
			var bt := fposmod(local_t + float(i) * 0.5, 1.0)
			var bx := lerpf(belt_r.position.x + 8.0, bag_r.position.x + 6.0, bt)
			var case_r := Rect2(bx - 7.0, belt_r.position.y - 10.0, 14.0, 11.0)
			_draw_box(case_r, AMBER, INK, 1, 2)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var side := rect.size.y * 0.44
		var cart_r := _center_rect(rect, Vector2(side, side), -6.0)
		cart_r.position.x = lerpf(rect.position.x + 18.0, rect.get_center().x - 6.0, local_t)
		_draw_icon_in_rect(cart_r, THUMB_CART)
		_draw_plane_silhouette(Vector2(rect.end.x - 28.0, cart_r.get_center().y), 12.0, TEAL)
		_draw_check_badge(Vector2(rect.end.x - 18.0, cart_r.position.y + 2.0), local_t > 0.65)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_unlock_build(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var variant := str(spec.get("variant", "food"))
	var accent: Color = spec.get("accent", TEAL)
	var local_t := _step_t(idx)
	if idx == 0:
		_draw_build_tab_beat(rect, spec.get("icon") as Texture2D, str(spec.get("tab", "")))
	elif idx == 1:
		var grid_r := _center_rect(rect, Vector2(rect.size.x * 0.76, rect.size.y * 0.54), -6.0)
		_draw_mini_grid(grid_r, accent, local_t)
		var t_a := spec.get("thumb") as Texture2D
		var t_b := spec.get("thumb_b", null) as Texture2D
		var sz := minf(grid_r.size.y * 0.76, 40.0)
		if t_b != null:
			var r_a := Rect2(grid_r.get_center() - Vector2(sz + 3.0, sz * 0.5), Vector2(sz, sz))
			var r_b := Rect2(grid_r.get_center() + Vector2(3.0, -sz * 0.5), Vector2(sz, sz))
			_draw_icon_in_rect(r_a, t_a)
			_draw_icon_in_rect(r_b, t_b)
		else:
			var r_one := Rect2(grid_r.get_center() - Vector2(sz * 0.5, sz * 0.5), Vector2(sz, sz))
			_draw_icon_in_rect(r_one, t_a)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var side := rect.size.y * 0.46
		var target_r := _center_rect(rect, Vector2(side, side), -6.0)
		_draw_icon_in_rect(target_r, spec.get("thumb") as Texture2D)
		if variant == "security":
			for lane in 2:
				var lt := fposmod(local_t + float(lane) * 0.4, 1.0)
				var lx := lerpf(rect.position.x + 18.0, rect.end.x - 18.0, lt)
				var ly := target_r.get_center().y + (-9.0 if lane == 0 else 9.0)
				_draw_pax_dot(Vector2(lx, ly), GREEN)
		elif variant == "comfort":
			var pulse := 1.0 + 0.2 * sin(local_t * TAU)
			draw_circle(target_r.get_center(), 16.0 * pulse, Color(0.22, 0.62, 0.36, 0.16))
			_draw_pax_dot(target_r.get_center() + Vector2(-12.0, 6.0), TEAL)
			_draw_pax_dot(target_r.get_center() + Vector2(12.0, 6.0), GREEN)
		else:
			var px := lerpf(rect.position.x + 18.0, target_r.get_center().x, local_t)
			_draw_pax_dot(Vector2(px, target_r.get_center().y), GREEN if local_t > 0.5 else AMBER)
			var coin_r := Rect2(rect.end.x - 32.0, target_r.position.y, 20.0, 20.0)
			_draw_icon_in_rect(coin_r, ICON_COIN)
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _draw_incident_notice(rect: Rect2, idx: int, spec: Dictionary) -> void:
	var variant := str(spec.get("variant", "reward"))
	var local_t := _step_t(idx)
	if idx == 0:
		var side := rect.size.y * 0.46
		var badge_r := _center_rect(rect, Vector2(side, side), -6.0)
		var bg := Color(0.95, 0.80, 0.76, 1.0)
		if variant == "reward":
			bg = Color(0.80, 0.89, 0.76, 1.0)
		_draw_box(badge_r, bg, INK, 2, 10)
		_draw_icon_in_rect(badge_r.grow(-7.0), spec.get("icon") as Texture2D)
		_draw_footer_label(rect, str(spec.get("tab", "")))
	elif idx == 1:
		if variant == "risk":
			var bar_r := _center_rect(rect, Vector2(rect.size.x * 0.76, 16.0), -8.0)
			_draw_box(bar_r, PAPER, INK, 1, 6)
			var fill_w := maxf(8.0, (bar_r.size.x - 4.0) * local_t)
			var fill_r := Rect2(
				bar_r.position + Vector2(2.0, 2.0), Vector2(fill_w, bar_r.size.y - 4.0)
			)
			draw_rect(fill_r, CORAL)
			for i in 3:
				var px := bar_r.position.x + 18.0 + float(i) * 18.0
				_draw_pax_dot(Vector2(px, bar_r.end.y + 12.0), CORAL)
		elif variant == "event":
			var side := rect.size.y * 0.46
			var prep_r := _center_rect(rect, Vector2(side, side), -6.0)
			_draw_icon_in_rect(prep_r, spec.get("thumb") as Texture2D)
			var staff_r := Rect2(prep_r.end - Vector2(18.0, 18.0), Vector2(20.0, 20.0))
			_draw_icon_in_rect(staff_r, ICON_STAFF)
		else:
			for c in 3:
				var ct := fposmod(local_t + float(c) * 0.25, 1.0)
				var cx := lerpf(rect.position.x + 26.0, rect.end.x - 28.0, ct)
				var cy := rect.get_center().y - 6.0 - sin(ct * PI) * 18.0
				_draw_icon_in_rect(Rect2(cx - 10.0, cy - 10.0, 20.0, 20.0), ICON_COIN)
		_draw_footer_label(rect, str(spec.get("item", "")))
	else:
		var out_w := minf(rect.size.x * 0.62, 116.0)
		var out_r := _center_rect(rect, Vector2(out_w, rect.size.y * 0.42), -6.0)
		var out_bg := Color(0.80, 0.89, 0.76, 1.0)
		if variant == "risk":
			out_bg = Color(0.95, 0.80, 0.76, 1.0)
		var out_col := CORAL if variant == "risk" else GREEN
		_draw_box(out_r, out_bg, out_col, 2, 10)
		_draw_centered_text(out_r, str(spec.get("outcome", "")), 15, out_col.darkened(0.25))
		_draw_footer_label(rect, str(spec.get("outcome", "")))


func _cursor_target(rects: Array[Rect2], idx: int, spec: Dictionary) -> Vector2:
	var c := rects[idx].get_center()
	var mode := str(spec.get("mode", ""))
	if mode == "top_bar_action" and idx == 1 and str(spec.get("variant", "")) == "offers":
		return c + Vector2(36.0, 2.0)
	if mode == "staff_hire" and idx == 1:
		return c + Vector2(34.0, 4.0)
	if mode == "runway_upgrade" and idx == 1:
		return c + Vector2(20.0, 4.0)
	return c + Vector2(18.0, 6.0)


func _draw_cursor_overlay(rects: Array[Rect2], spec: Dictionary) -> void:
	var active := step_index()
	var local_t := _step_t(active)
	var target := _cursor_target(rects, active, spec)
	var prev_idx := maxi(0, active - 1)
	var from := target + Vector2(-24.0, 12.0)
	if active > 0:
		from = _cursor_target(rects, prev_idx, spec)
	var move_t := clampf(local_t / 0.35, 0.0, 1.0)
	var pos := from.lerp(target, move_t)
	if local_t >= 0.35 and local_t <= 0.82:
		var ripple_t := (local_t - 0.35) / 0.47
		var radius := 5.0 + ripple_t * 14.0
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
	var cols := 3
	var rows := 2
	var line_col := Color(INK.r, INK.g, INK.b, 0.14)
	for c in range(1, cols):
		var x := rect.position.x + rect.size.x * float(c) / float(cols)
		draw_line(Vector2(x, rect.position.y + 2.0), Vector2(x, rect.end.y - 2.0), line_col, 1.0)
	for r in range(1, rows):
		var y := rect.position.y + rect.size.y * float(r) / float(rows)
		draw_line(Vector2(rect.position.x + 2.0, y), Vector2(rect.end.x - 2.0, y), line_col, 1.0)
	var glow_alpha := 0.25 + 0.25 * sin(local_t * TAU)
	var center_cell := Rect2(rect.get_center() - Vector2(18.0, 14.0), Vector2(36.0, 28.0))
	draw_rect(center_cell, Color(accent.r, accent.g, accent.b, glow_alpha))


func _draw_icon_in_rect(rect: Rect2, tex: Texture2D) -> void:
	if tex == null:
		return
	var side := minf(rect.size.x, rect.size.y)
	var pos := rect.get_center() - Vector2.ONE * (side * 0.5)
	draw_texture_rect(tex, Rect2(pos, Vector2.ONE * side), false)


func _draw_pax_dot(pos: Vector2, col: Color) -> void:
	draw_circle(pos, 6.5, INK)
	draw_circle(pos, 4.8, col)


func _draw_check_badge(pos: Vector2, lit: bool) -> void:
	var bg := GREEN if lit else Color(0.92, 0.93, 0.95, 1.0)
	draw_circle(pos, 8.5, INK)
	draw_circle(pos, 7.0, bg)
	var tick := PackedVector2Array(
		[
			pos + Vector2(-3.5, 0.0),
			pos + Vector2(-1.0, 3.0),
			pos + Vector2(4.0, -3.0),
		]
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
	_draw_centered_text(label_rect, text, fsize, INK)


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


func _step_t(idx: int) -> float:
	if idx == 0:
		return clampf(_phase / 0.333, 0.0, 1.0)
	if idx == 1:
		return clampf((_phase - 0.333) / 0.334, 0.0, 1.0)
	return clampf((_phase - 0.667) / 0.333, 0.0, 1.0)


func _draw_top_bar_pill_beat(
	rect: Rect2, icon: Texture2D, pill_text: String, footer_text: String, bg: Color
) -> void:
	var local_t := _step_t(0)
	var pill_w := minf(rect.size.x * 0.76, 156.0)
	var pill_r := _center_rect(rect, Vector2(pill_w, rect.size.y * 0.36), -6.0)
	if step_index() == 0 and local_t > 0.35 and local_t < 0.72:
		pill_r.position.y += 2.0
	_draw_box(pill_r, bg, INK, 2, 10)
	var icon_sz := pill_r.size.y - 10.0
	var icon_r := Rect2(pill_r.position + Vector2(8.0, 5.0), Vector2(icon_sz, icon_sz))
	_draw_icon_in_rect(icon_r, icon)
	var txt_w := pill_r.end.x - icon_r.end.x - 10.0
	var txt_r := Rect2(icon_r.end.x + 4.0, pill_r.position.y, txt_w, pill_r.size.y)
	_draw_centered_text(txt_r, pill_text, 11, INK)
	_draw_footer_label(rect, footer_text)


func _draw_build_tab_beat(rect: Rect2, icon: Texture2D, footer_text: String) -> void:
	var local_t := _step_t(0)
	var btn_r := _center_rect(rect, Vector2(rect.size.y * 0.46, rect.size.y * 0.44), -6.0)
	if step_index() == 0 and local_t > 0.35 and local_t < 0.72:
		btn_r.position.y += 2.0
	_draw_box(btn_r, Color(1.0, 0.91, 0.55, 1.0), INK, 2, 8)
	_draw_icon_in_rect(btn_r.grow(-7.0), icon)
	_draw_footer_label(rect, footer_text)


static func _center_rect(outer: Rect2, sz: Vector2, y_shift := 0.0) -> Rect2:
	var c := outer.get_center() + Vector2(0.0, y_shift)
	return Rect2(c - sz * 0.5, sz)


static func _icon_area(rect: Rect2, ratio: float) -> Rect2:
	var side := minf(rect.size.x, rect.size.y) * ratio
	return Rect2(rect.get_center() - Vector2.ONE * (side * 0.5), Vector2.ONE * side)
