class_name TestBuildMenuUnlockGuidance
extends GdUnitTestSuite
## The tray's and category bar's part of the unlock guidance (decisions
## new-unlock-tier-phone-ring-and-a-short-per-family-dialog-onc and
## build-menu-rework-six-domain-tabs-progressive-tab-and-card-u): unlocked cards
## and category buttons with unseen tools carry the "New" tint until hovered or
## picked, a locked card keeps its live requirement for hover popups, and the
## "Unlocked:" status line gives way to the dialog.

var _port: SubViewport
var _mode: BuildMode
var _menu: BuildMenu
var _unlocks: BuildUnlocks
var _rating: AirportRating
var _pax: PassengerSim
var _guide: UnlockGuide


func before_test() -> void:
	_port = SubViewport.new()
	_port.size = Vector2i(1280, 720)
	add_child(_port)
	_rating = auto_free(AirportRating.new())
	_pax = auto_free(PassengerSim.new())
	_unlocks = BuildUnlocks.new()
	_unlocks.rating = _rating
	_unlocks.passengers = _pax
	_unlocks.manual = true
	_port.add_child(_unlocks)
	_guide = UnlockGuide.new()
	_guide.mode = UnlockGuide.Mode.PROFILE
	_guide.unlocks = _unlocks
	_port.add_child(_guide)
	_mode = BuildMode.new()
	_mode.grid_size = Vector2i(20, 20)
	_mode.unlocks = _unlocks
	_mode.require_unlocks = true
	_port.add_child(_mode)
	_menu = BuildMenu.new()
	_menu.build_mode = _mode
	_port.add_child(_menu)
	_menu.watch_guide(_guide)


func after_test() -> void:
	_port.free()


func _earn_cafe_tier() -> void:
	for i in 60:
		_rating.record_passenger(0, true, PassengerSim.MOOD_MAX)
	for i in 20:
		_pax.outcome.emit(i, true)
	_unlocks.check()


func _open_cafe_tier() -> void:
	_earn_cafe_tier()
	_guide.dismiss()


func _new_look(tool: BuildMode.Tool) -> bool:
	return _menu.card(tool).modulate.is_equal_approx(BuildMenu.NEW_TINT)


func test_the_cards_and_tabs_of_a_new_tier_are_tinted_and_clear_when_seen() -> void:
	assert_bool(_new_look(BuildMode.Tool.CAFE_ROOM)).is_false()
	assert_object(_menu.category_button(BuildMenu.category_index("building")).modulate).is_equal(
		Color.WHITE
	)
	_open_cafe_tier()
	assert_bool(_new_look(BuildMode.Tool.CAFE_ROOM)).is_true()
	assert_bool(_new_look(BuildMode.Tool.SECURITY_LANE)).is_true()
	assert_object(_menu.card(BuildMode.Tool.WALL).modulate).is_equal(Color.WHITE)
	assert_bool(_menu.card(BuildMode.Tool.TREE).visible).is_false()
	var food_idx := BuildMenu.category_index("food")
	var food_btn := _menu.category_button(food_idx)
	var facilities_btn := _menu.category_button(BuildMenu.category_index("facilities"))
	var building_btn := _menu.category_button(BuildMenu.category_index("building"))
	assert_bool(food_btn.modulate.is_equal_approx(BuildMenu.NEW_TINT)).is_true()
	assert_object(facilities_btn.modulate).is_equal(Color.WHITE)
	_menu.press_category(food_idx)
	assert_object(food_btn.modulate).is_equal(Color.WHITE)
	assert_bool(building_btn.modulate.is_equal_approx(BuildMenu.NEW_TINT)).is_true()
	_menu.press_category(food_idx)
	assert_bool(food_btn.modulate.is_equal_approx(BuildMenu.NEW_TINT)).is_true()
	assert_bool(building_btn.modulate.is_equal_approx(BuildMenu.NEW_TINT)).is_true()
	assert_object(facilities_btn.modulate).is_equal(Color.WHITE)
	_menu.card(BuildMode.Tool.BAY_DOOR).mouse_entered.emit()
	assert_object(building_btn.modulate).is_equal(Color.WHITE)
	for tool in [BuildMode.Tool.CAFE_ROOM, BuildMode.Tool.COUNTER, BuildMode.Tool.TABLE]:
		_menu.card(tool).mouse_entered.emit()
	assert_object(food_btn.modulate).is_equal(Color.WHITE)


func test_hovering_a_new_card_clears_its_tint_only() -> void:
	_open_cafe_tier()
	_menu.card(BuildMode.Tool.CAFE_ROOM).mouse_entered.emit()
	assert_bool(_new_look(BuildMode.Tool.CAFE_ROOM)).is_false()
	assert_object(_menu.card(BuildMode.Tool.CAFE_ROOM).modulate).is_equal(Color.WHITE)
	assert_bool(_new_look(BuildMode.Tool.COUNTER)).is_true()


func test_picking_a_new_card_clears_its_tint() -> void:
	_open_cafe_tier()
	_menu.press_card(BuildMode.Tool.COUNTER)
	assert_bool(_new_look(BuildMode.Tool.COUNTER)).is_false()


func test_a_tool_picked_directly_clears_its_tint_too() -> void:
	_open_cafe_tier()
	_mode.set_tool(BuildMode.Tool.TABLE)
	assert_int(_mode.tool).is_equal(BuildMode.Tool.TABLE)
	assert_bool(_new_look(BuildMode.Tool.TABLE)).is_false()
	assert_bool(_new_look(BuildMode.Tool.COUNTER)).is_true()


func test_a_refused_pick_leaves_the_tint_and_the_mark() -> void:
	_open_cafe_tier()
	_mode.set_tool(BuildMode.Tool.TREE)
	assert_int(_mode.tool).is_not_equal(BuildMode.Tool.TREE)
	assert_bool(_unlocks.tool_seen(BuildMode.Tool.TREE)).is_false()


func test_without_a_guide_no_card_or_tab_is_tinted() -> void:
	var bare: BuildMenu = auto_free(BuildMenu.new())
	bare.build_mode = _mode
	_port.add_child(bare)
	_open_cafe_tier()
	assert_object(bare.card(BuildMode.Tool.CAFE_ROOM).modulate).is_equal(Color.WHITE)
	assert_object(bare.category_button(BuildMenu.category_index("food")).modulate).is_equal(
		Color.WHITE
	)


func test_the_unlocked_status_line_gives_way_to_the_open_dialog() -> void:
	_earn_cafe_tier()
	assert_bool(_guide.is_open()).is_true()
	assert_str(_menu.status_label().text).not_contains("Unlocked:")


func test_the_unlocked_status_line_still_shows_without_a_dialog() -> void:
	var bare_guide: UnlockGuide = auto_free(UnlockGuide.new())
	bare_guide.mode = UnlockGuide.Mode.OFF
	bare_guide.unlocks = _unlocks
	_port.add_child(bare_guide)
	_menu.watch_guide(bare_guide)
	_earn_cafe_tier()
	assert_bool(bare_guide.is_open()).is_false()
	assert_str(_menu.status_label().text).starts_with("Unlocked:")


func test_a_locked_card_keeps_its_description_and_live_requirement() -> void:
	var card := _menu.card(BuildMode.Tool.CAFE_ROOM)
	assert_array(card.info).is_equal(ItemInfo.of(BuildMode.Tool.CAFE_ROOM))
	var text := card._get_tooltip(Vector2.ZERO)
	assert_str(text).contains(ItemInfo.of(BuildMode.Tool.CAFE_ROOM)[0])
	assert_str(text).contains("Unlocks at 40% quality and 20 passengers")
	var hover: Control = auto_free(card._make_custom_tooltip(text))
	assert_object(hover).is_not_null()
	var requirement := hover.find_child("Requirement", true, false) as Label
	assert_str(requirement.text).starts_with("Unlocks at 40% quality and 20 passengers")
	assert_int(card.details.size()).is_equal(2)
	assert_array(hover.find_children("*", "Label", true, false)).has_size(7 + card.details.size())


func test_the_now_numbers_of_a_locked_card_follow_the_flights_made() -> void:
	var card := _menu.card(BuildMode.Tool.CAFE_ROOM)
	assert_str(card._get_tooltip(Vector2.ZERO)).contains("0 passengers)")
	for i in 7:
		_pax.outcome.emit(i, true)
	assert_str(card._get_tooltip(Vector2.ZERO)).contains("7 passengers)")
	var hover: Control = auto_free(card._make_custom_tooltip(""))
	assert_str((hover.find_child("Requirement", true, false) as Label).text).contains(
		"7 passengers"
	)


func test_an_unlocked_card_keeps_its_description_and_loses_the_requirement() -> void:
	_open_cafe_tier()
	var card := _menu.card(BuildMode.Tool.CAFE_ROOM)
	assert_bool(card.requirement.is_valid()).is_false()
	assert_str(card._get_tooltip(Vector2.ZERO)).not_contains("Unlocks at")
	assert_str(card._get_tooltip(Vector2.ZERO)).contains(ItemInfo.of(BuildMode.Tool.CAFE_ROOM)[0])
