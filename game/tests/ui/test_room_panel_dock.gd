class_name TestRoomPanelDock
extends GdUnitTestSuite
## Regression tests for RoomPanel docking under non-unit BuildMenu.scale and
## wide/short left-of-rail fallback.

const DEFAULT_VIEW := Vector2i(1280, 720)
const WIDE_VIEW := Vector2i(1536, 864)
const SCALES: Array[float] = [0.85, 1.0, 1.25]

var _port: SubViewport
var _mode: BuildMode
var _menu: BuildMenu
var _room_id := 0


func before() -> void:
	_port = SubViewport.new()
	_port.size = DEFAULT_VIEW
	add_child(_port)
	_mode = BuildMode.new()
	_mode.grid_size = Vector2i(20, 20)
	_port.add_child(_mode)
	_mode.set_process(false)
	_menu = BuildMenu.new()
	_menu.build_mode = _mode
	_port.add_child(_menu)
	var edits: Array[BuildEdit] = []
	for y in range(2, 12):
		for x in range(2, 14):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	_mode.grid.apply_batch(edits)
	_room_id = _mode.grid.apply(BuildEdit.place_room(Rect2i(3, 3, 5, 4), &"cafe")).room_id


func after() -> void:
	if _port != null:
		_port.free()
		_port = null
	_mode = null
	_menu = null


func before_test() -> void:
	_port.size = DEFAULT_VIEW
	_menu.scale = Vector2.ONE
	_mode.set_tool(BuildMode.Tool.NONE)
	_menu.room_panel().show_room(0)


func _screen_rect(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)


func _settle(frames := 2) -> void:
	for i in frames:
		await get_tree().process_frame


func test_room_panel_docks_bottom_right_across_build_menu_scales() -> void:
	var panel := _menu.room_panel()
	for view: Vector2i in [DEFAULT_VIEW, WIDE_VIEW]:
		_port.size = view
		for s: float in SCALES:
			_menu.scale = Vector2.ONE * s
			panel.show_room(_room_id)
			await _settle()
			var rect := _screen_rect(panel)
			assert_bool(panel.visible).is_true()
			assert_bool(Rect2(Vector2.ZERO, Vector2(view)).grow(0.5).encloses(rect)).is_true()
			assert_float(rect.size.x).is_equal_approx(RoomPanel.WIDTH * s, 1.0)
			assert_float(rect.end.x).is_equal_approx(float(view.x) - float(HudLayout.MARGIN), 1.0)
			assert_float(rect.position.x).is_greater_equal(float(view.x) * 0.5)
			var scaled_bar_w := _menu.bar().get_combined_minimum_size().x * s
			var bar_clear := (
				(float(view.x) - scaled_bar_w) * 0.5
				>= float(HudLayout.MARGIN + HudLayout.GROUP_GAP) + RoomPanel.WIDTH * s
			)
			var expected_end_y := (
				float(view.y) - float(HudLayout.MARGIN)
				if bar_clear
				else float(view.y) - float(BuildMenu.MARGIN + BuildMenu.BAR_H + HudLayout.GAP)
			)
			assert_float(rect.end.y).is_equal_approx(expected_end_y, 1.0)


func test_anchored_tooltip_stacks_above_scaled_room_panel() -> void:
	var tip: AnchoredTooltip = auto_free(AnchoredTooltip.new())
	_port.add_child(tip)
	await _settle(1)
	for s: float in [0.85, 1.25]:
		_menu.scale = Vector2.ONE * s
		var panel := _menu.room_panel()
		panel.show_room(_room_id)
		await _settle()
		var clearance := BottomDocks.menu_clearance(_menu, Vector2(DEFAULT_VIEW))
		tip.show_bottom_right(
			"Check-in Desk: open",
			clearance["bar_w"],
			clearance["tray_open"],
			clearance["stack_top"],
			tip
		)
		await _settle(1)
		var panel_rect := _screen_rect(panel)
		var tip_rect := _screen_rect(tip)
		assert_bool(tip.visible).is_true()
		assert_bool(tip_rect.intersects(panel_rect)).is_false()
		assert_float(tip_rect.end.y).is_less_equal(
			panel_rect.position.y - float(HudLayout.GAP) + 1.0
		)


func test_constrained_scroll_height_respects_build_menu_scale() -> void:
	var stack_card: PanelContainer = auto_free(PanelContainer.new())
	stack_card.add_to_group(BottomDocks.BOTTOM_STACK_GROUP)
	stack_card.position = Vector2(360.0, 280.0)
	stack_card.size = Vector2(560.0, 360.0)
	_port.add_child(stack_card)
	var floor_card: PanelContainer = auto_free(PanelContainer.new())
	floor_card.add_to_group(BottomDocks.RIGHT_FLOOR_GROUP)
	floor_card.position = Vector2(
		float(DEFAULT_VIEW.x - HudLayout.MARGIN - HudLayout.RAIL_W), 220.0
	)
	floor_card.size = Vector2(float(HudLayout.RAIL_W), 420.0)
	_port.add_child(floor_card)

	var panel := _menu.room_panel()
	var scroll := panel.find_child("RoomScroll", true, false) as ScrollContainer
	assert_object(scroll).is_not_null()
	var expected_end_x := float(
		DEFAULT_VIEW.x - HudLayout.MARGIN - HudLayout.RAIL_W - HudLayout.GROUP_GAP
	)

	for s: float in SCALES:
		_menu.scale = Vector2.ONE * s
		panel.show_room(_room_id)
		await _settle()
		var rect := _screen_rect(panel)
		assert_int(scroll.vertical_scroll_mode).is_equal(ScrollContainer.SCROLL_MODE_AUTO)
		assert_bool(Rect2(Vector2.ZERO, Vector2(DEFAULT_VIEW)).grow(0.5).encloses(rect)).is_true()
		assert_bool(rect.intersects(_screen_rect(floor_card))).is_false()
		assert_bool(rect.intersects(_screen_rect(stack_card))).is_false()
		assert_float(rect.position.y).is_greater_equal(TopRow.SHEET_TOP - 0.5)
		assert_float(rect.end.x).is_equal_approx(expected_end_x, 1.0)
		assert_float(rect.end.y).is_less_equal(stack_card.position.y - float(HudLayout.GAP) + 1.0)


func test_left_of_rail_fallback_stays_right_anchored_beside_rail() -> void:
	var short_view := Vector2i(1280, 360)
	_port.size = short_view
	var floor_card: PanelContainer = auto_free(PanelContainer.new())
	floor_card.add_to_group(BottomDocks.RIGHT_FLOOR_GROUP)
	floor_card.position = Vector2(float(short_view.x - HudLayout.MARGIN - HudLayout.RAIL_W), 140.0)
	floor_card.size = Vector2(float(HudLayout.RAIL_W), 204.0)
	_port.add_child(floor_card)

	var panel := _menu.room_panel()
	var expected_end_x := float(
		short_view.x - HudLayout.MARGIN - HudLayout.RAIL_W - HudLayout.GROUP_GAP
	)
	for s: float in SCALES:
		_menu.scale = Vector2.ONE * s
		panel.show_room(_room_id)
		await _settle()
		var rect := _screen_rect(panel)
		assert_bool(Rect2(Vector2.ZERO, Vector2(short_view)).grow(0.5).encloses(rect)).is_true()
		assert_bool(rect.intersects(_screen_rect(floor_card))).is_false()
		assert_float(rect.end.x).is_equal_approx(expected_end_x, 1.0)
		assert_float(rect.position.x).is_greater_equal(float(short_view.x) * 0.4)
