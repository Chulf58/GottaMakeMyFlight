class_name TestBuildMenuBayDoor
extends GdUnitTestSuite
## Roll-Up Bay Door in the Building main tab alongside other doors, kept in the
## Bag room contextual tray, Tier-2 gated, and placing cleanly on exterior
## apron-facing glass walls (decision
## bay-door-buildable-from-building-tab-and-replaces-glass-walls).

const NORTH := BuildGrid.Side.NORTH

var _port: SubViewport
var _finances: Finances
var _mode: BuildMode
var _menu: BuildMenu


func before_test() -> void:
	_port = SubViewport.new()
	_port.size = Vector2i(1536, 864)
	add_child(_port)
	_finances = Finances.new()
	_finances.wallet.credit(100000, Wallet.Category.FEES)
	_port.add_child(_finances)
	_mode = BuildMode.new()
	_mode.grid_size = Vector2i(20, 20)
	_mode.initial_tool = BuildMode.Tool.NONE
	_mode.finances = _finances
	_port.add_child(_mode)
	_mode.set_process(false)
	_menu = BuildMenu.new()
	_menu.build_mode = _mode
	_port.add_child(_menu)


func after_test() -> void:
	_port.free()


func test_bay_door_in_building_tab_tier2_gated_out_of_operations_and_in_bag_room_tray() -> void:
	var building := BuildMenu.category_index("building")
	var ops := BuildMenu.category_index("operations")
	var building_tools: Array = BuildMenu.CATEGORIES[building]["tools"]
	var ops_tools: Array = BuildMenu.CATEGORIES[ops]["tools"]
	for door_tool in [
		BuildMode.Tool.DOOR,
		BuildMode.Tool.AIRSIDE_EXIT,
		BuildMode.Tool.ENTRANCE,
		BuildMode.Tool.EXIT,
		BuildMode.Tool.BAY_DOOR,
	]:
		assert_bool(building_tools.has(door_tool)).is_true()
	assert_bool(ops_tools.has(BuildMode.Tool.BAY_DOOR)).is_false()
	assert_int(BuildMenu.category_of(BuildMode.Tool.BAY_DOOR)).is_equal(building)
	assert_bool(BuildMenuCatalog.ROOM_TOOLS[&"bag_room"].has(BuildMode.Tool.BAY_DOOR)).is_true()

	# Tier-1 career hides BAY_DOOR; Tier-2 reveals it.
	var rating: AirportRating = auto_free(AirportRating.new())
	var pax: PassengerSim = auto_free(PassengerSim.new())
	var unlocks := BuildUnlocks.new()
	unlocks.rating = rating
	unlocks.passengers = pax
	unlocks.manual = true
	_port.add_child(unlocks)
	var gated_mode := BuildMode.new()
	gated_mode.grid_size = Vector2i(20, 20)
	gated_mode.unlocks = unlocks
	gated_mode.require_unlocks = true
	_port.add_child(gated_mode)
	gated_mode.set_process(false)
	var gated_menu := BuildMenu.new()
	gated_menu.build_mode = gated_mode
	_port.add_child(gated_menu)

	assert_int(BuildUnlocks.tier_of(BuildMode.Tool.BAY_DOOR)).is_equal(2)
	assert_bool(gated_menu.card(BuildMode.Tool.BAY_DOOR).visible).is_false()
	for i in 60:
		rating.record_passenger(0, true, PassengerSim.MOOD_MAX)
	for i in 20:
		pax.outcome.emit(i, true)
	unlocks.check()
	assert_int(unlocks.tier()).is_equal(2)
	assert_bool(gated_menu.card(BuildMode.Tool.BAY_DOOR).visible).is_true()


func test_clicking_bay_door_in_building_tab_arms_single_item_without_bag_room() -> void:
	var building := BuildMenu.category_index("building")
	_menu.press_category(building)
	await await_idle_frame()
	var card := _menu.card(BuildMode.Tool.BAY_DOOR)
	assert_bool(card.is_visible_in_tree()).is_true()
	card.pressed.emit()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.BAY_DOOR)
	assert_int(_menu.open_category()).is_equal(building)
	assert_bool(_menu.is_room_context()).is_false()
	assert_bool(card.button_pressed).is_true()
	assert_array(_mode.grid.room_ids()).is_empty()


func test_building_tab_bay_door_places_on_exterior_glass_wall_and_replaces_edges() -> void:
	var edits: Array[BuildEdit] = []
	for y in range(4, 9):
		for x in range(4, 9):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	_mode.grid.apply_batch(edits)
	EnclosureKit.close_floor(_mode.grid)
	for x in [5, 6]:
		_mode.grid.apply(BuildEdit.remove_wall(Vector2i(x, 4), NORTH))
		_mode.grid.apply(BuildEdit.place_wall(Vector2i(x, 4), NORTH, BuildGrid.WallKind.GLASS))

	var building := BuildMenu.category_index("building")
	_menu.press_category(building)
	_menu.card(BuildMode.Tool.BAY_DOOR).pressed.emit()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.BAY_DOOR)
	_mode.facing = 0

	var res := _mode.apply_at(_mode.grid.cell_to_world(Vector2i(5, 4)))
	assert_bool(res.ok).override_failure_message(res.reason_text()).is_true()
	assert_int(_mode.grid.wall_kind(Vector2i(5, 4), NORTH)).is_equal(BuildGrid.WallKind.NONE)
	assert_int(_mode.grid.wall_kind(Vector2i(6, 4), NORTH)).is_equal(BuildGrid.WallKind.NONE)
	assert_array(EnclosureGaps.gap_edges(_mode.grid)).is_empty()

	assert_bool(_mode.undo().ok).is_true()
	assert_int(_mode.grid.wall_kind(Vector2i(5, 4), NORTH)).is_equal(BuildGrid.WallKind.GLASS)
	assert_int(_mode.grid.wall_kind(Vector2i(6, 4), NORTH)).is_equal(BuildGrid.WallKind.GLASS)


func test_switching_between_bag_room_context_and_building_tab_stops_bay_door_pulse() -> void:
	var room_id := _mode.grid.apply(BuildEdit.place_room(Rect2i(6, 6, 3, 3), &"bag_room")).room_id
	_menu.enter_room_context(&"bag_room", room_id)
	_menu._pulse_card(BuildMode.Tool.BAY_DOOR)
	assert_int(_menu.pulsed_tool()).is_equal(BuildMode.Tool.BAY_DOOR)

	_menu.press_category(BuildMenu.category_index("building"))
	assert_bool(_menu.is_room_context()).is_false()
	assert_int(_menu.pulsed_tool()).is_equal(BuildMode.Tool.NONE)

	assert_bool(_menu.focus_tool(BuildMode.Tool.BAY_DOOR)).is_true()
	assert_int(_menu.pulsed_tool()).is_equal(BuildMode.Tool.BAY_DOOR)
	_menu.enter_room_context(&"bag_room", room_id)
	assert_int(_menu.pulsed_tool()).is_equal(BuildMode.Tool.NONE)
