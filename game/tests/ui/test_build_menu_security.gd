class_name TestBuildMenuSecurity
extends GdUnitTestSuite
## The security tools in the Operations domain tab: Scanner and 1-click Security
## lane kit sit in Operations, while Search table and Confiscation bin live in
## the contextual Security lane sub-tray (decision 08248cca) and the 4 loose
## core lane parts stay hidden from the Build Menu yet mapped in
## BuildMode.TOOL_OBJECTS.

const LANE_TOOLS := [
	BuildMode.Tool.TRAY_TABLE,
	BuildMode.Tool.XRAY_BELT,
	BuildMode.Tool.ARCH,
	BuildMode.Tool.PICKUP_TABLE,
]
const LANE_DEFS := [
	SecurityLanes.TRAY_TABLE,
	SecurityLanes.XRAY_BELT,
	SecurityLanes.ARCH,
	SecurityLanes.PICKUP_TABLE,
]
const OPERATIONS_SECURITY_TOOLS := [
	BuildMode.Tool.SCANNER,
	BuildMode.Tool.SECURITY_LANE,
]
const CONTEXT_SECURITY_TOOLS := [
	BuildMode.Tool.SECURITY_LANE,
	BuildMode.Tool.SEARCH_TABLE,
	BuildMode.Tool.CONFISCATION_BIN,
]

var _port: SubViewport
var _finances: Finances
var _mode: BuildMode
var _menu: BuildMenu
var _selection: BuiltSelection


func before_test() -> void:
	_port = SubViewport.new()
	_port.size = Vector2i(1280, 720)
	add_child(_port)
	_finances = Finances.new()
	_finances.wallet.credit(50000, Wallet.Category.FEES)
	_port.add_child(_finances)
	_mode = BuildMode.new()
	_mode.grid_size = Vector2i(20, 20)
	_mode.initial_tool = BuildMode.Tool.NONE
	_mode.finances = _finances
	_port.add_child(_mode)
	_mode.set_process(false)
	_selection = BuiltSelection.new()
	_menu = BuildMenu.new()
	_menu.build_mode = _mode
	_port.add_child(_menu)
	_menu.watch_selection(_selection)


func after_test() -> void:
	_port.free()


func _paint_floor() -> void:
	var edits: Array[BuildEdit] = []
	for y in range(2, 16):
		for x in range(2, 16):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	_mode.grid.apply_batch(edits)


func _texts(control: Control) -> Array:
	var out := []
	for label in control.find_children("*", "Label", true, false):
		out.append((label as Label).text)
	return out


func _hover_texts(tool: BuildMode.Tool) -> Array:
	var card := _menu.card(tool) as ItemCardButton
	var popup: Control = auto_free(card._make_custom_tooltip(card.tooltip_text))
	return _texts(popup)


func _visible_context_tools() -> Array[BuildMode.Tool]:
	var out: Array[BuildMode.Tool] = []
	for child in _menu.room_context_grid().get_children():
		var btn := child as Button
		if btn == null or not btn.visible:
			continue
		for tool: BuildMode.Tool in BuildMode.Tool.values():
			if _menu.card(tool) == btn:
				out.append(tool)
				break
	return out


func test_scanner_and_security_kit_sit_in_operations_without_loose_addons() -> void:
	var ops := BuildMenu.category_index("operations")
	var tools: Array = BuildMenu.categories()[ops]["tools"]
	for hidden_tool: BuildMode.Tool in LANE_TOOLS:
		assert_bool(tools.has(hidden_tool)).is_false()
	for addon_tool: BuildMode.Tool in BuildMenuCatalog.SECURITY_LANE_ADDONS:
		assert_bool(tools.has(addon_tool)).is_false()
		assert_int(BuildMenuCatalog.category_of(addon_tool)).is_equal(BuildMenuCatalog.NO_CATEGORY)
		assert_bool(_menu.card(addon_tool).is_visible_in_tree()).is_false()
	var i_scanner := tools.find(BuildMode.Tool.SCANNER)
	assert_int(i_scanner).is_greater_equal(0)
	for offset in OPERATIONS_SECURITY_TOOLS.size():
		assert_int(tools[i_scanner + offset]).is_equal(OPERATIONS_SECURITY_TOOLS[offset])
	assert_int(BuildMenu.remove_category()).is_equal(BuildMenu.REMOVE_CATEGORY)
	assert_str(BuildMenu.categories()[BuildMenu.remove_category()]["name"]).is_equal("Remove")


func test_every_tool_with_a_card_is_in_exactly_one_category() -> void:
	for tool in BuildMenu.ITEMS.keys():
		var count := 0
		for category in BuildMenu.categories():
			if category["tools"].has(tool):
				count += 1
		if BuildMenuCatalog.is_room_only_tool(tool):
			assert_int(count).override_failure_message("room tool %d" % tool).is_equal(0)
			assert_bool(BuildMenuCatalog.room_owners_of(tool).is_empty()).is_false()
		elif BuildMenuCatalog.is_security_lane_addon(tool):
			assert_int(count).override_failure_message("security addon %d" % tool).is_equal(0)
		else:
			assert_int(count).override_failure_message("tool %d" % tool).is_equal(1)
	for tool in LANE_TOOLS:
		assert_array(BuildMenuCatalog.item(tool)).is_empty()
		for category in BuildMenu.categories():
			assert_bool(category["tools"].has(tool)).is_false()


func test_each_lane_tool_places_its_part() -> void:
	for i in LANE_TOOLS.size():
		assert_that(BuildMode.TOOL_OBJECTS[LANE_TOOLS[i]]).is_equal(LANE_DEFS[i])


func test_the_security_lane_card_shows_name_price_thumbnail_and_hover_size() -> void:
	var tool := BuildMode.Tool.SECURITY_LANE
	var card := _menu.card(tool)
	assert_object(card).is_not_null()
	assert_array(_texts(card)).contains([BuildMenu.ITEMS[tool][0]])
	assert_array(_hover_texts(tool)).contains(["2x3", "Click"])
	assert_int(BuildMenu.tool_price(tool)).is_equal(SecurityLaneStamp.price())
	assert_bool(BuildMenu.PLACEHOLDER_THUMBNAILS.has(BuildMenu.ITEMS[tool][1])).is_false()
	var picture := card.find_children("*", "TextureRect", true, false)[0] as TextureRect
	assert_object(picture.texture).is_not_null()
	var path := BuildMenu.THUMBNAIL_DIR % BuildMenu.ITEMS[tool][1]
	assert_str(picture.texture.resource_path).is_equal(path)
	assert_int(picture.find_children("*", "ColorRect", true, false).size()).is_equal(0)


func test_picking_scanner_keeps_operations_while_security_lane_opens_contextual_subtray() -> void:
	var ops := BuildMenu.category_index("operations")
	_menu.press_category(ops)
	_menu.card(BuildMode.Tool.SCANNER).pressed.emit()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.SCANNER)
	assert_int(_menu.open_category()).is_equal(ops)
	assert_bool(_menu.is_security_lane_context()).is_false()
	assert_bool(_menu.card(BuildMode.Tool.SCANNER).button_pressed).is_true()

	_menu.card(BuildMode.Tool.SECURITY_LANE).pressed.emit()
	await await_idle_frame()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.SECURITY_LANE)
	assert_bool(_menu.is_tray_open()).is_true()
	assert_bool(_menu.is_security_lane_context()).is_true()
	assert_bool(_menu.is_room_context()).is_false()
	assert_str(_menu.room_title_label().text).is_equal("Security lane items")
	assert_bool(_menu.room_back_button().is_visible_in_tree()).is_true()
	assert_str(_menu.room_back_button().text).is_equal("← Back")
	assert_bool(_menu.room_summary_label().visible).is_false()
	assert_array(_visible_context_tools()).is_equal(CONTEXT_SECURITY_TOOLS)
	assert_bool(_menu.card(BuildMode.Tool.SECURITY_LANE).button_pressed).is_true()

	_menu.room_back_button().pressed.emit()
	await await_idle_frame()
	assert_bool(_menu.is_security_lane_context()).is_false()
	assert_int(_menu.open_category()).is_equal(ops)
	assert_int(_mode.tool).is_equal(BuildMode.Tool.NONE)


func test_contextual_subtray_addons_arm_and_place_cleanly_beside_security_lane() -> void:
	_paint_floor()
	_menu.press_category(BuildMenu.category_index("operations"))
	_menu.card(BuildMode.Tool.SECURITY_LANE).pressed.emit()
	await await_idle_frame()

	var lane_pt := _mode.grid.cell_to_world(Vector2i(8, 8))
	var anchor := SecurityLaneStamp.anchor_for(_mode.grid, lane_pt, 0)
	assert_bool(_mode.apply_at(lane_pt).ok).is_true()
	var geom := SecurityLanes.geometry(anchor, 0, SecurityLanes.RIGHT)

	_menu.card(BuildMode.Tool.SEARCH_TABLE).pressed.emit()
	await await_idle_frame()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.SEARCH_TABLE)
	assert_bool(_menu.is_security_lane_context()).is_true()
	assert_bool(_menu.card(BuildMode.Tool.SEARCH_TABLE).button_pressed).is_true()
	assert_bool(_mode.apply_at(_mode.grid.cell_to_world(geom["search_table_cell"])).ok).is_true()

	_menu.card(BuildMode.Tool.CONFISCATION_BIN).pressed.emit()
	await await_idle_frame()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.CONFISCATION_BIN)
	assert_bool(_menu.is_security_lane_context()).is_true()
	assert_bool(_menu.card(BuildMode.Tool.CONFISCATION_BIN).button_pressed).is_true()
	(
		assert_bool(_mode.apply_at(_mode.grid.cell_to_world(geom["confiscation_bin_cell"])).ok)
		. is_true()
	)

	var lanes := _mode.grid.recognised_lanes()
	var arch_id := _mode.grid.object_at(anchor)
	assert_bool(lanes.is_complete(arch_id)).is_true()
	assert_int(lanes.lane(arch_id)["search_table_id"]).is_greater(0)
	assert_int(lanes.lane(arch_id)["confiscation_bin_id"]).is_greater(0)


func test_selecting_built_security_lane_opens_contextual_subtray_and_keeps_it_for_addons() -> void:
	_paint_floor()
	var arch_id := 0
	var geom := SecurityLanes.geometry(Vector2i(8, 8), 0, SecurityLanes.RIGHT)
	for edit: BuildEdit in SecurityLaneStamp.edits_for(Vector2i(8, 8), 0):
		var res := _mode.grid.apply(edit)
		assert_bool(res.ok).is_true()
		if edit.def_id == SecurityLanes.ARCH:
			arch_id = res.object_id
	var tray_id := _mode.grid.object_at(geom["tray_table"])
	assert_int(arch_id).is_greater(0)
	assert_int(tray_id).is_greater(0)

	# Clicking any part of the built Security lane opens the sub-tray with Ready summary.
	_selection.select_object(tray_id)
	await await_idle_frame()
	assert_bool(_menu.is_tray_open()).is_true()
	assert_bool(_menu.is_security_lane_context()).is_true()
	assert_int(_menu.security_lane_context_arch_id()).is_equal(arch_id)
	assert_str(_menu.room_title_label().text).is_equal("Security lane items")
	assert_bool(_menu.room_summary_label().visible).is_true()
	assert_str(_menu.room_summary_label().text).is_equal("Ready")
	assert_array(_visible_context_tools()).is_equal(CONTEXT_SECURITY_TOOLS)

	# Picking an add-on keeps the sub-tray open even after BuiltSelection clears (clicks_taken).
	_menu.card(BuildMode.Tool.SEARCH_TABLE).pressed.emit()
	_selection.clear()
	await await_idle_frame()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.SEARCH_TABLE)
	assert_bool(_menu.is_security_lane_context()).is_true()
	assert_int(_menu.security_lane_context_arch_id()).is_equal(arch_id)

	# Selecting a non-lane built object with no tool armed closes the sub-tray.
	_mode.set_tool(BuildMode.Tool.NONE)
	var desk_res := _mode.grid.apply(BuildEdit.place_object(&"checkin_desk", Vector2i(3, 3), 0))
	assert_bool(desk_res.ok).is_true()
	_selection.select_object(desk_res.object_id)
	await await_idle_frame()
	assert_bool(_menu.is_security_lane_context()).is_false()
	assert_bool(_menu.is_tray_open()).is_false()


func test_the_operations_and_security_subtray_fit_without_overlap_at_1080p_and_720p() -> void:
	for view_size in [Vector2i(1920, 1080), Vector2i(1280, 720)]:
		_port.size = view_size
		await await_idle_frame()
		_menu.press_category(BuildMenu.category_index("operations"))
		await await_idle_frame()
		await await_idle_frame()
		var ops_need := _menu.tray().get_combined_minimum_size()
		assert_float(ops_need.x).is_less_equal(BuildMenu.COLUMN_W)
		assert_float(ops_need.y).is_less_equal(BuildMenu.tray_height_for_rows(2))

		_menu.card(BuildMode.Tool.SECURITY_LANE).pressed.emit()
		await await_idle_frame()
		await await_idle_frame()
		var view_rect := Rect2(Vector2.ZERO, Vector2(view_size))
		var tray_rect := _menu.tray().get_global_rect()
		var bar_rect := _menu.bar().get_global_rect()
		assert_bool(view_rect.encloses(tray_rect)).is_true()
		assert_bool(view_rect.encloses(bar_rect)).is_true()
		assert_bool(tray_rect.intersects(bar_rect)).is_false()
		assert_float(tray_rect.end.y).is_less_equal(bar_rect.position.y)

		var addon := _menu.card(BuildMode.Tool.SEARCH_TABLE) as ItemCardButton
		var tip_pos := Vector2(addon.card_screen_position(Vector2(280.0, 200.0)))
		var tip_rect := Rect2(tip_pos, Vector2(280.0, 200.0))
		assert_bool(view_rect.encloses(tip_rect)).is_true()
		assert_bool(tip_rect.intersects(tray_rect)).is_false()
		assert_bool(tip_rect.intersects(bar_rect)).is_false()


func test_switching_from_room_context_to_security_lane_resets_back_category() -> void:
	_paint_floor()
	var arch_id := 0
	for edit: BuildEdit in SecurityLaneStamp.edits_for(Vector2i(8, 8), 0):
		var res := _mode.grid.apply(edit)
		assert_bool(res.ok).is_true()
		if edit.def_id == SecurityLanes.ARCH:
			arch_id = res.object_id

	_menu.press_category(BuildMenu.category_index("facilities"))
	_menu.card(BuildMode.Tool.TOILET_ROOM).pressed.emit()
	await await_idle_frame()
	assert_bool(_menu.is_room_context()).is_true()

	_mode.set_tool(BuildMode.Tool.NONE)
	_selection.select_object(arch_id)
	await await_idle_frame()
	assert_bool(_menu.is_security_lane_context()).is_true()

	_menu.room_back_button().pressed.emit()
	await await_idle_frame()
	assert_bool(_menu.is_security_lane_context()).is_false()
	assert_bool(_menu.is_tray_open()).is_false()
	assert_int(_menu.open_category()).is_equal(BuildMenu.NO_CATEGORY)
	assert_int(_selection.kind).is_equal(BuiltSelection.Kind.NONE)
