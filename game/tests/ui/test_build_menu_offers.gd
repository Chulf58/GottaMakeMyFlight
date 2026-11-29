class_name TestBuildMenuOffers
extends GdUnitTestSuite
## Build mode and the Offers sheet both pause the clock via yielding ClockHolds
## holds (decisions
## build-mode-auto-pause-restored-while-offers-planner-stay-unpaused, 9e86b858,
## and offer-panel-restores-clockholds-auto-pause-while-open, effc9074):
## closing the Offers sheet inside build mode keeps the game paused, and opening
## a build tray over the sheet closes the sheet and pauses until build mode ends.

const STRUCTURE := 0

var _port: SubViewport
var _clock: SimClock
var _mode: BuildMode
var _menu: BuildMenu
var _panel: OfferPanel


func before_test() -> void:
	_port = SubViewport.new()
	_port.size = Vector2i(1280, 720)
	add_child(_port)
	_clock = SimClock.new()
	_port.add_child(_clock)
	var desk := OfferDesk.new()
	desk.runway = Runway.new(PlaneClasses.LARGE)
	var sim := FlightSim.new()
	sim.open_airport()
	_port.add_child(desk)
	_port.add_child(sim)
	var saved := TestOfferBoard.save_of(TestOfferBoard.day_records(0, [600, 660, 1200]))
	assert_bool(desk.board.from_snapshot(saved)).is_true()
	_mode = BuildMode.new()
	_mode.initial_tool = BuildMode.Tool.NONE
	_mode.grid_size = Vector2i(20, 20)
	_port.add_child(_mode)
	_menu = BuildMenu.new()
	_menu.build_mode = _mode
	_menu.clock = _clock
	_port.add_child(_menu)
	_panel = OfferPanel.new()
	_panel.desk = desk
	_panel.flights = sim
	_panel.clock = _clock
	_panel.build_mode = _mode
	_panel.save_game = SaveGame.new()
	_port.add_child(_panel.save_game)
	_port.add_child(_panel)


func after_test() -> void:
	_port.free()


func _press_speed(value: int) -> void:
	_clock.set_paused(value == 0)
	if value > 0:
		_clock.set_speed(value)


func test_closing_the_offers_sheet_inside_build_mode_keeps_the_game_paused() -> void:
	_press_speed(2)
	_menu.press_category(STRUCTURE)
	_menu.build_session.sync()
	assert_bool(_clock.paused).is_true()
	_panel.open()
	await get_tree().process_frame
	_panel.close()
	_menu.build_session.sync()
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()
	assert_int(_clock.speed).is_equal(2)
	_menu.press_category(STRUCTURE)
	assert_bool(_clock.paused).is_false()
	assert_int(_clock.speed).is_equal(2)


func test_a_tray_opened_over_the_offers_sheet_closes_sheet_and_pauses_until_closed() -> void:
	_press_speed(3)
	_panel.open()
	assert_bool(_panel.is_open()).is_true()
	assert_bool(_clock.paused).is_true()
	_menu.press_category(STRUCTURE)
	assert_bool(_panel.is_open()).is_false()
	_menu.build_session.sync()
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()
	assert_int(_clock.speed).is_equal(3)
	_menu.press_category(STRUCTURE)
	assert_bool(_clock.paused).is_false()
	assert_int(_clock.speed).is_equal(3)
