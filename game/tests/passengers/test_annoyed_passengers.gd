class_name TestAnnoyedPassengers
extends GdUnitTestSuite
## Cozy Annoyed threshold (< 35 mood): thoughts, snapshot round-trip, inspect
## badge, mood overlay & views cues, refused optional cafe/shop browse, and
## airport rating drag (decision f40c9158).

var _world: PassengerTestWorld
var _views: PassengerViews
var _hud: PassengerHud
var _camera: TycoonCamera
var _inspect: PassengerInspect
var _board_path: String
var _overlay_path: String


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	if _hud != null:
		_hud.free()
		_hud = null
	if _camera != null:
		_camera.free()
		_camera = null
	if _views != null:
		_views.free()
		_views = null
	if _world != null:
		_world.free_all()
		_world = null
	if _board_path != "":
		DirAccess.remove_absolute(_board_path)
		_board_path = ""
	if _overlay_path != "":
		DirAccess.remove_absolute(_overlay_path)
		_overlay_path = ""


func test_threshold_and_new_thought_kinds_round_trip_through_snapshot() -> void:
	_world = PassengerTestWorld.reference_world()
	var p := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	_world.run_to(40)
	p.mood = 35
	assert_bool(PassengerSim.is_annoyed(p)).is_false()
	p.mood = 34
	assert_bool(PassengerSim.is_annoyed(p)).is_true()

	assert_int(PassengerThoughts.Kind.BAG_LOST).is_equal(16)
	assert_int(PassengerThoughts.Kind.SLOW_CHECKIN).is_equal(17)
	assert_int(PassengerThoughts.MARK_COUNT).is_equal(7)

	PassengerThoughts.no_seats(p, 40)
	PassengerThoughts.annoyed(p, 40)
	# Repeat suppression within cooldown does not duplicate.
	PassengerThoughts.no_seats(p, 45)
	PassengerThoughts.annoyed(p, 45)
	assert_int(PassengerThoughts.count(p)).is_equal(2)
	var entries := PassengerThoughts.entries(p)
	assert_int(int(entries[0]["kind"])).is_equal(PassengerThoughts.Kind.ANNOYED)
	assert_bool(entries[0]["positive"]).is_false()
	assert_int(int(entries[1]["kind"])).is_equal(PassengerThoughts.Kind.NO_SEATS)
	assert_bool(entries[1]["positive"]).is_false()

	var snap: Dictionary = JSON.parse_string(JSON.stringify(_world.sim.to_snapshot()))
	assert_bool(_world.sim.from_snapshot(snap)).is_true()
	var loaded := _world.passenger(p.id)
	assert_array(PassengerThoughts.entries(loaded)).is_equal(entries)

	# Evicting NO_SEATS and ANNOYED from p.thoughts preserves repeat suppression across save/load.
	_world.run_to(60)
	var reloaded_base := _world.passenger(p.id)
	for i in PassengerThoughts.CAP:
		PassengerThoughts.record(
			reloaded_base, PassengerThoughts.Kind.MEAL, 50 + i, reloaded_base.at, 1
		)
	var eviction_snap: Dictionary = JSON.parse_string(JSON.stringify(_world.sim.to_snapshot()))
	assert_bool(_world.sim.from_snapshot(eviction_snap)).is_true()
	var reloaded := _world.passenger(p.id)
	PassengerThoughts.no_seats(reloaded, 40 + PassengerThoughts.NO_SEATS_REPEAT_TICKS - 1)
	PassengerThoughts.annoyed(reloaded, 40 + PassengerThoughts.ANNOYED_REPEAT_TICKS - 1)
	for entry in PassengerThoughts.entries(reloaded):
		assert_int(int(entry["kind"])).is_equal(PassengerThoughts.Kind.MEAL)
	PassengerThoughts.no_seats(reloaded, 40 + PassengerThoughts.NO_SEATS_REPEAT_TICKS)
	PassengerThoughts.annoyed(reloaded, 40 + PassengerThoughts.ANNOYED_REPEAT_TICKS)
	assert_int(int(PassengerThoughts.entries(reloaded)[0]["kind"])).is_equal(
		PassengerThoughts.Kind.ANNOYED
	)
	assert_int(int(PassengerThoughts.entries(reloaded)[1]["kind"])).is_equal(
		PassengerThoughts.Kind.NO_SEATS
	)


func test_inspect_card_mood_overlay_and_views_show_annoyed_state_without_clutter() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(10, 8))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 7), 3)
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(200, 400))
	_views = PassengerTestWorld.views()
	_views.clock = _world.clock
	_views.sim = _world.sim
	_overlay_path = SaveTestKit.run_path("annoyed_overlay")
	var overlay := auto_free(MoodOverlay.new()) as MoodOverlay
	overlay.settings_path = _overlay_path
	overlay.sim = _world.sim
	add_child(overlay)
	_views.mood_overlay = overlay
	add_child(_views)

	_camera = TycoonCamera.new()
	var eye := Camera3D.new()
	eye.name = "Camera3D"
	_camera.add_child(eye)
	add_child(_camera)

	_hud = PassengerHud.new()
	_hud.clock = _world.clock
	_hud.flights = _world.flights
	_hud.sim = _world.sim
	_hud.views = _views
	_hud.camera = _camera
	_board_path = SaveTestKit.run_path("annoyed_board")
	_hud.departures_settings_path = _board_path
	add_child(_hud)
	_inspect = _hud.find_child("PassengerInspect", true, false) as PassengerInspect

	var p := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.at = Vector2i(4, 4)
	p.stage = Passenger.Stage.STANDING
	p.stuck = Passenger.Stuck.NONE
	p.late = false
	p.mood = 35
	_views.selected_id = p.id
	_hud.refresh()

	var badge := _inspect.find_child("AnnoyedBadge", true, false) as Label
	assert_object(badge).is_not_null()
	assert_bool(badge.visible).is_false()
	assert_str(_inspect.need_bar(PassengerInspect.Need.MOOD).tooltip_text).is_equal("Mood: 35%")
	assert_str(_world.sim.bubble_text(p)).is_empty()

	p.mood = 25
	_hud.refresh()
	assert_bool(badge.visible).is_true()
	assert_str(badge.text).is_equal("Annoyed")
	assert_str(_inspect.need_bar(PassengerInspect.Need.MOOD).tooltip_text).is_equal(
		"Mood: 25% (Annoyed)"
	)
	assert_str(_world.sim.bubble_text(p)).is_equal("Annoyed")

	# Default view (overlay off, passenger unfocused) shows no bubble clutter.
	_views.selected_id = 0
	_views.sync()
	_views.draw()
	var node := _views.node_for(p.id)
	assert_bool(node.get_meta(&"annoyed", false)).is_true()
	var bubble := node.get_node("Bubble") as Label3D
	assert_bool(bubble.visible).is_false()
	var marks := (_views.get_node("AnnoyedMarks") as MultiMeshInstance3D).multimesh
	assert_int(marks.visible_instance_count).is_equal(0)

	# Mood overlay ON in Mood mode highlights annoyed count and ground disc.
	overlay.set_shown(true)
	_views.draw()
	assert_int(marks.visible_instance_count).is_equal(1)
	var summary := overlay.find_child("MoodAnnoyedCount", true, false) as Label
	assert_bool(summary.visible).is_true()
	assert_str(summary.text).is_equal("1 passenger annoyed")


func test_annoyed_passengers_skip_optional_cafe_and_shop_browse() -> void:
	var starts := PassengerTestWorld.starts_with(1500, 3000)
	var cafe_grid := BuildGrid.new()
	CafeTestLayout.build(cafe_grid)
	_world = PassengerTestWorld.make(cafe_grid, starts)
	_world.sim.cafes.hunger_enabled = true
	_world.run_to(400)
	var cp := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	ToiletTestLayout.calm(cp)
	cp.cafe_cooldown = 0
	cp.cleared = true
	cp.stage = Passenger.Stage.TO_GATE
	cp.at = ShopTestLayout.AIRSIDE_CELL
	cp.set_path([cp.at, cp.at + Vector2i(1, 0)])

	# Control at mood = 35: optional cafe browse is allowed.
	cp.mood = 35
	assert_bool(_world.sim.cafes.wants_browse(cp)).is_true()
	assert_bool(_world.sim.cafes.plan_visit(cp, true).is_empty()).is_false()

	# Annoyed at mood = 34: optional cafe browse is refused.
	cp.mood = 34
	assert_bool(_world.sim.cafes.wants_browse(cp)).is_false()
	assert_bool(_world.sim.cafes.plan_visit(cp, true).is_empty()).is_true()
	assert_int(NeedsPolicy.arbitrate(_world.sim, cp)).is_equal(NeedsPolicy.Need.NONE)

	# Hungry annoyed passenger still eats when hunger crosses HUNGRY_AT.
	cp.hunger = CafeSim.HUNGRY_AT
	assert_bool(_world.sim.cafes.wants_food(cp)).is_true()
	_world.free_all()
	_world = null

	var shop_grid := BuildGrid.new()
	ShopTestLayout.build(shop_grid, ["air"])
	_world = PassengerTestWorld.make(shop_grid, starts)
	_world.run_to(400)
	var sp := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	ToiletTestLayout.calm(sp)
	sp.shop_cooldown = 0
	sp.cleared = true
	sp.stage = Passenger.Stage.TO_GATE
	sp.at = ShopTestLayout.AIRSIDE_CELL
	sp.set_path([sp.at, sp.at + Vector2i(1, 0)])

	sp.mood = 35
	assert_bool(_world.sim.shops.wants_browse(sp)).is_true()
	assert_bool(_world.sim.shops.plan_visit(sp, true).is_empty()).is_false()

	sp.mood = 34
	assert_bool(_world.sim.shops.wants_browse(sp)).is_false()
	assert_bool(_world.sim.shops.plan_visit(sp, true).is_empty()).is_true()
	assert_int(NeedsPolicy.arbitrate(_world.sim, sp)).is_equal(NeedsPolicy.Need.NONE)


func test_annoyed_passengers_carry_gentle_extra_rating_drag() -> void:
	_world = PassengerTestWorld.reference_world()
	var rating := auto_free(AirportRating.new()) as AirportRating
	rating.bind(_world.clock, _world.flights, _world.sim)
	var calm_p := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	calm_p.mood = 35
	_world.sim._finish(calm_p, true)
	assert_int(rating.day_totals(0)["mood_sum"]).is_equal(35)

	var annoyed_p := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	annoyed_p.mood = 30
	_world.sim._finish(annoyed_p, true)
	var expected_dragged := maxi(30 - AirportRating.ANNOYED_RATING_PENALTY, 0)
	assert_int(rating.day_totals(0)["mood_sum"]).is_equal(35 + expected_dragged)
