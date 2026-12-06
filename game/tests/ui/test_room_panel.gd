class_name TestRoomPanel
extends GdUnitTestSuite
## The Cafe category in BuildMenu (Cafe room, counter and table cards) and
## the room info panel that follows the room under the pointer.

var _port: SubViewport
var _mode: BuildMode
var _menu: BuildMenu


func before_test() -> void:
	_port = SubViewport.new()
	_port.size = Vector2i(1280, 720)
	add_child(_port)
	_mode = BuildMode.new()
	_mode.grid_size = Vector2i(20, 20)
	_port.add_child(_mode)
	# The tests point at rooms through update_room_focus(); with processing on,
	# BuildMode would follow the (camera-less) mouse each frame instead.
	_mode.set_process(false)
	_menu = BuildMenu.new()
	_menu.build_mode = _mode
	_port.add_child(_menu)
	var edits: Array[BuildEdit] = []
	for y in range(2, 12):
		for x in range(2, 14):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	_mode.grid.apply_batch(edits)


func after_test() -> void:
	_port.free()


func _texts(control: Control) -> PackedStringArray:
	var out := PackedStringArray()
	for label in control.find_children("*", "Label", true, false):
		if (label as Label).is_visible_in_tree():
			out.append((label as Label).text)
	return out


func _cafe(rect := Rect2i(3, 3, 5, 4)) -> int:
	return _mode.grid.apply(BuildEdit.place_room(rect, &"cafe")).room_id


func _food() -> int:
	return BuildMenu.category_index("food")


func test_the_food_category_holds_the_cafe_room_counter_and_table() -> void:
	var food := _food()
	assert_int(food).is_not_equal(BuildMenu.NO_CATEGORY)
	assert_int(food).is_less(BuildMenu.REMOVE_CATEGORY)
	assert_str(BuildMenu.CATEGORIES[BuildMenu.REMOVE_CATEGORY]["name"]).is_equal("Remove")
	_menu.category_button(food).pressed.emit()
	assert_bool(_menu.card(BuildMode.Tool.CAFE_ROOM).is_visible_in_tree()).is_true()
	assert_bool(_menu.card(BuildMode.Tool.COUNTER).is_visible_in_tree()).is_false()
	assert_bool(_menu.card(BuildMode.Tool.TABLE).is_visible_in_tree()).is_false()
	assert_array(Array(_texts(_menu.card(BuildMode.Tool.CAFE_ROOM)))).contains(["Cafe"])
	_menu.enter_room_context(&"cafe")
	for tool in [BuildMode.Tool.CAFE_ROOM, BuildMode.Tool.COUNTER, BuildMode.Tool.TABLE]:
		assert_bool(_menu.card(tool).is_visible_in_tree()).is_true()
	assert_array(Array(_texts(_menu.card(BuildMode.Tool.COUNTER)))).contains(["Counter"])
	assert_array(Array(_texts(_menu.card(BuildMode.Tool.TABLE)))).contains(["Table"])


func test_the_cafe_card_picks_the_room_tool() -> void:
	_menu.category_button(_food()).pressed.emit()
	_menu.card(BuildMode.Tool.CAFE_ROOM).pressed.emit()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.CAFE_ROOM)
	assert_bool(_menu.is_room_context()).is_true()
	assert_str(String(_menu.room_context_type())).is_equal("cafe")


func test_the_panel_is_hidden_with_no_room_under_the_pointer() -> void:
	assert_bool(_menu.room_panel().visible).is_false()


func test_the_panel_shows_type_notes_seats_and_spend_of_the_focused_room() -> void:
	var room_id := _cafe()
	_mode.set_tool(BuildMode.Tool.NONE)
	_mode.update_room_focus(_mode.grid.cell_to_world(Vector2i(4, 4)))
	var panel := _menu.room_panel()
	assert_bool(panel.visible).is_true()
	assert_int(panel.room_id()).is_equal(room_id)
	var texts := Array(_texts(panel))
	assert_array(texts).contains(["Cafe", "Needs a counter", "Needs a table", "Seats 0"])
	var spend := "Base spend $%d per visit" % RoomTypes.get_type(&"cafe").base_spend
	assert_array(texts).contains([spend])
	assert_array(texts).not_contains(["Ready"])


func test_the_panel_follows_furniture_placed_while_it_is_open() -> void:
	_cafe()
	# A seat counts only from a walled-in cell (RoomRules.reachable_seats()).
	EnclosureKit.close_floor(_mode.grid)
	_mode.set_tool(BuildMode.Tool.NONE)
	_mode.update_room_focus(_mode.grid.cell_to_world(Vector2i(4, 4)))
	_mode.grid.apply(BuildEdit.place_object(&"cafe_counter", Vector2i(4, 3), 0))
	_mode.grid.apply(BuildEdit.place_object(&"cafe_table", Vector2i(4, 6), 0))
	await get_tree().process_frame
	await get_tree().process_frame
	var texts := Array(_texts(_menu.room_panel()))
	assert_array(texts).contains(["Cafe", "Ready", "Seats 2"])
	assert_array(texts).not_contains(["Needs a counter"])


func test_the_panel_hides_when_the_pointer_leaves_the_room() -> void:
	_cafe()
	_mode.set_tool(BuildMode.Tool.NONE)
	_mode.update_room_focus(_mode.grid.cell_to_world(Vector2i(4, 4)))
	_mode.update_room_focus(_mode.grid.cell_to_world(Vector2i(12, 10)))
	assert_bool(_menu.room_panel().visible).is_false()


func test_the_panel_docks_bottom_right_clear_of_bar_and_tray() -> void:
	var room_id := _cafe()
	_mode.set_tool(BuildMode.Tool.NONE)
	_mode.update_room_focus(_mode.grid.cell_to_world(Vector2i(4, 4)))
	await get_tree().process_frame
	await get_tree().process_frame
	var panel := _menu.room_panel()
	var rect: Rect2 = panel.get_global_rect()
	var bar_rect := _menu.bar().get_global_rect()
	var money := (_menu.money_label().get_parent() as Control).get_global_rect()
	print("room panel %s, bar %s" % [rect, bar_rect])
	assert_bool(panel.is_in_group(BottomDocks.RIGHT_HOVER_GROUP)).is_true()
	assert_float(rect.end.x).is_equal_approx(1280.0 - float(HudLayout.MARGIN), 1.0)
	assert_float(rect.position.x).is_greater_equal(
		bar_rect.end.x + float(HudLayout.GROUP_GAP) - 1.0
	)
	assert_float(rect.end.y).is_equal_approx(720.0 - float(HudLayout.MARGIN), 1.0)
	assert_bool(rect.intersects(bar_rect)).is_false()
	assert_bool(rect.intersects(money)).is_false()

	_menu.press_category(_food())
	panel.show_room(room_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var tray_rect := _menu.tray().get_global_rect()
	rect = panel.get_global_rect()
	assert_bool(_menu.is_tray_open()).is_true()
	assert_bool(rect.intersects(tray_rect)).is_false()
	assert_float(rect.end.y).is_less_equal(tray_rect.position.y - float(HudLayout.GAP) + 1.0)


func test_the_panel_stacks_above_right_floor_inspect_and_under_hover_tooltip() -> void:
	var room_id := _cafe()
	var inspect := PanelContainer.new()
	inspect.add_to_group(BottomDocks.RIGHT_FLOOR_GROUP)
	inspect.position = Vector2(
		1280.0 - float(HudLayout.MARGIN) - float(HudLayout.RAIL_W),
		720.0 - float(BuildMenu.MARGIN + BuildMenu.BAR_H + HudLayout.GAP) - 140.0
	)
	inspect.size = Vector2(float(HudLayout.RAIL_W), 140.0)
	_port.add_child(inspect)
	_mode.set_tool(BuildMode.Tool.NONE)
	_mode.update_room_focus(_mode.grid.cell_to_world(Vector2i(4, 4)))
	await get_tree().process_frame
	await get_tree().process_frame

	var panel := _menu.room_panel()
	var rect := panel.get_global_rect()
	var inspect_rect := inspect.get_global_rect()
	assert_int(panel.room_id()).is_equal(room_id)
	assert_float(rect.end.x).is_equal_approx(1280.0 - float(HudLayout.MARGIN), 1.0)
	assert_bool(rect.intersects(inspect_rect)).is_false()
	assert_float(rect.end.y).is_less_equal(inspect_rect.position.y - float(HudLayout.GAP) + 1.0)

	var tip := AnchoredTooltip.new()
	_port.add_child(tip)
	await get_tree().process_frame
	var clearance := BottomDocks.menu_clearance(_menu, Vector2(1280.0, 720.0))
	tip.show_bottom_right(
		"Check-in Desk: serves departing passengers.",
		clearance["bar_w"],
		clearance["tray_open"],
		clearance["stack_top"],
		tip
	)
	await get_tree().process_frame
	var tip_rect := tip.get_global_rect()
	assert_bool(tip.visible).is_true()
	assert_bool(tip_rect.intersects(rect)).is_false()
	assert_bool(tip_rect.intersects(inspect_rect)).is_false()
	assert_float(tip_rect.end.y).is_less_equal(rect.position.y - float(HudLayout.GAP) + 1.0)


func test_the_panel_scrolls_when_constrained_and_restores_natural_height_when_free() -> void:
	_cafe(Rect2i(3, 3, 2, 2))
	_mode.set_tool(BuildMode.Tool.NONE)
	_mode.update_room_focus(_mode.grid.cell_to_world(Vector2i(4, 4)))
	await get_tree().process_frame
	await get_tree().process_frame
	var panel := _menu.room_panel()
	var scroll := panel.find_child("RoomScroll", true, false) as ScrollContainer
	assert_object(scroll).is_not_null()
	assert_int(scroll.vertical_scroll_mode).is_equal(ScrollContainer.SCROLL_MODE_DISABLED)
	assert_float(scroll.custom_minimum_size.y).is_equal(0.0)
	var natural_h := panel.size.y

	var stack_card := PanelContainer.new()
	stack_card.add_to_group(BottomDocks.BOTTOM_STACK_GROUP)
	stack_card.position = Vector2(360.0, 280.0)
	stack_card.size = Vector2(560.0, 360.0)
	_port.add_child(stack_card)
	var floor_card := PanelContainer.new()
	floor_card.add_to_group(BottomDocks.RIGHT_FLOOR_GROUP)
	floor_card.position = Vector2(1280.0 - float(HudLayout.MARGIN) - float(HudLayout.RAIL_W), 220.0)
	floor_card.size = Vector2(float(HudLayout.RAIL_W), 420.0)
	_port.add_child(floor_card)
	await get_tree().process_frame
	await get_tree().process_frame

	var cramped := panel.get_global_rect()
	assert_int(scroll.vertical_scroll_mode).is_equal(ScrollContainer.SCROLL_MODE_AUTO)
	assert_float(cramped.position.y).is_greater_equal(TopRow.SHEET_TOP - 0.5)
	assert_bool(cramped.intersects(stack_card.get_global_rect())).is_false()
	assert_float(cramped.size.y).is_less(natural_h)

	stack_card.free()
	floor_card.free()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_int(scroll.vertical_scroll_mode).is_equal(ScrollContainer.SCROLL_MODE_DISABLED)
	assert_float(scroll.custom_minimum_size.y).is_equal(0.0)
	assert_float(panel.size.y).is_equal_approx(natural_h, 1.0)


func test_viewport_resize_immediately_repositions_panel() -> void:
	_cafe(Rect2i(3, 3, 2, 2))
	_mode.set_tool(BuildMode.Tool.NONE)
	_mode.update_room_focus(_mode.grid.cell_to_world(Vector2i(4, 4)))
	await get_tree().process_frame
	await get_tree().process_frame

	var panel := _menu.room_panel()
	assert_bool(panel.visible).is_true()
	var pos_1280 := panel.position
	assert_float(panel.get_global_rect().end.x).is_equal_approx(
		1280.0 - float(HudLayout.MARGIN), 1.0
	)

	# Resize viewport and verify RoomPanel moves immediately on size_changed
	# without waiting for _process().
	panel.set_process(false)
	_port.size = Vector2i(1024, 600)
	var new_rect := panel.get_global_rect()
	assert_bool(panel.position.is_equal_approx(pos_1280)).is_false()
	assert_float(new_rect.end.x).is_equal_approx(1024.0 - float(HudLayout.MARGIN), 1.0)
	assert_float(new_rect.end.y).is_less_equal(600.0 - float(HudLayout.MARGIN) + 1.0)
	panel.set_process(true)
