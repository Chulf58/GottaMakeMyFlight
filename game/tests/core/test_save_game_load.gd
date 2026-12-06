class_name TestSaveGameLoad
extends GdUnitTestSuite
## The whole-world save's shape and its staged load (Economy 8/8, decision
## flights-and-economy-design-tick-derived-calendar-timetable-o, point 8): one
## dictionary with one save_version and one key per part, and a load that
## checks every part before installing any, so a refused load leaves the world
## exactly as it was. One boot of main.tscn for the file, played until the
## airport is open and passengers are in the terminal.

const SEED := 8_812_026
const PLAY_TICKS := 2700

var _main: Node
var _save: SaveGame
var _cached_old := {}
var _cached_sum := ""
var _cached_tick := -1


func before() -> void:
	_main = SaveTestKit.boot(self, SEED)
	_save = SaveTestKit.save_game(_main)
	SaveTestKit.start_airport(_main)
	var flights: FlightSim = _main.get_node("FlightSim")
	var sim: PassengerSim = _main.get_node("PassengerSim")
	for i in PLAY_TICKS:
		SaveTestKit.step(_main)
		if flights.opened_tick > 0 and not sim.passenger_ids().is_empty():
			break


func after() -> void:
	_main.free()


## A save taken now, through JSON as a file holds it.
func _taken() -> Dictionary:
	var data := _save.snapshot()
	assert_bool(data.is_empty()).is_false()
	return JSON.parse_string(JSON.stringify(data, "", true, true))


## A save taken now and the world played on, so loading it would change the
## world: the positive control for every refusal below. Cached across
## read-only refusal tests when the clock tick has not moved.
func _older() -> Dictionary:
	var clock: SimClock = _main.get_node("SimClock")
	if _cached_tick != clock.tick or _cached_old.is_empty():
		_cached_old = _taken()
		for i in 30:
			SaveTestKit.step(_main)
		assert_int(clock.tick).is_greater(str(_cached_old["clock"]["tick"]).to_int())
		_cached_tick = clock.tick
		_cached_sum = SaveTestKit.checksum(_main)
	return _cached_old.duplicate(true)


func _world_checksum(tick: int) -> String:
	if _cached_tick == tick and _cached_sum != "":
		return _cached_sum
	return SaveTestKit.checksum(_main)


func _assert_refused(bad: Dictionary, reason: String) -> void:
	var clock: SimClock = _main.get_node("SimClock")
	var tick := clock.tick
	var before := _world_checksum(tick)
	assert_bool(_save.load_world(bad)).override_failure_message(reason).is_false()
	assert_str(_save.message_text()).override_failure_message(reason).starts_with("Load failed")
	assert_int(clock.tick).is_equal(tick)
	assert_str(SaveTestKit.checksum(_main)).override_failure_message(reason).is_equal(before)


func test_the_airport_is_open_with_passengers_in_the_terminal() -> void:
	var flights: FlightSim = _main.get_node("FlightSim")
	var sim: PassengerSim = _main.get_node("PassengerSim")
	assert_int(flights.opened_tick).is_greater(0)
	assert_int(sim.passenger_ids().size()).is_greater(0)


func test_a_save_holds_one_save_version_and_every_part() -> void:
	var data := _taken()
	var keys: Array = ["save_version"]
	for part in _save.parts():
		keys.append(part.key)
	assert_array(data.keys()).contains_exactly_in_any_order(keys)
	assert_int(int(data["save_version"])).is_equal(SaveGame.SAVE_VERSION)
	assert_array(keys).contains(
		[
			"grid",
			"clock",
			"flights",
			"passengers",
			"staff",
			"wallet",
			"settlement",
			"rescue_grant",
			"offers",
			"rating"
		]
	)


func test_an_older_save_loads_back_into_the_same_world() -> void:
	var old := _taken()
	var old_sum := SaveTestKit.checksum(_main)
	for i in 30:
		SaveTestKit.step(_main)
	assert_str(SaveTestKit.checksum(_main)).is_not_equal(old_sum)
	assert_bool(_save.load_world(old)).is_true()
	assert_str(_save.message_text()).is_equal("Loaded")
	assert_str(SaveTestKit.checksum(_main)).is_equal(old_sum)


## Offer traits slice 2: the settlement's paid signing bonuses are required, so
## a save without them is refused whole and changes nothing.
func test_a_settlement_without_its_paid_bonuses_is_refused() -> void:
	var bad := _older()
	(bad["settlement"] as Dictionary).erase(Settlement.BONUS_SNAPSHOT_KEY)
	_assert_refused(bad, "settlement bonuses_paid")


func test_a_refusal_in_the_last_part_installs_none_of_the_earlier_ones() -> void:
	var bad := _older()
	bad["rating"]["save_version"] = 999
	_assert_refused(bad, "rating save_version")
	assert_str(_save.message_text()).contains("rating")


func test_a_refusal_in_a_part_checked_against_the_staged_grid_changes_nothing() -> void:
	var bad := _older()
	bad["passengers"]["save_version"] = 999
	_assert_refused(bad, "passengers save_version")
	assert_str(_save.message_text()).contains("passengers")


func test_parts_saved_on_different_ticks_are_refused() -> void:
	var bad := _older()
	bad["rating"]["tick"] = int(bad["rating"]["tick"]) - 1
	_assert_refused(bad, "rating tick")
	assert_str(_save.message_text()).contains("saved on tick")


## Version 7 came with the player-built terminal on the airport site,
## version 8 with the moving plane stand, version 9 with land plots, version
## 10 with gates, version 11 with the stations the player closed, version 12
## with the build unlocks, version 13 with the runway's size, 14 with its works,
## 15 with the unlock guide's marks, 16 with the rating's incident adjustments,
## 17 with the incidents, 18 with their shown flag, 19 with their plan, 20 with the
## inspector's counts: a version 6 save
## (from the Toon shell), a version 7 one (before the airside moved north), a
## version 8 one (no land), a version 9 one (no gates), a version 10 one (no
## closed stations), a version 11 one (no unlocks), a version 12 one (no
## runway) and so on up to a version 16 one (no incidents part), and a version
## 20 one (no signing bonuses or Loyal airline count) and a version 21 one
## (offers before Odd hours and Exit fee) and a version 22 one (unlocks without
## the big firsts) and a version 23 one (the 86 cell site grid) are
## refused whole, with no migration, and change nothing, as is a version 24
## one (no calendar epoch in its clock).
func test_a_version_6_save_from_the_toon_shell_is_refused() -> void:
	assert_int(SaveGame.SAVE_VERSION).is_greater(6)
	var bad := _older()
	for version in range(6, SaveGame.SAVE_VERSION):
		bad["save_version"] = version
		_assert_refused(bad, "version %d" % version)
		print("version %d: '%s'" % [version, _save.message_text()])
		assert_str(_save.message_text()).contains("older version")


## A grid saved in another frame than the site's (the Toon shell's 66 x 30
## grid at (-33.5, 0.3, -94.8)) is refused and changes nothing.
func test_a_grid_in_another_frame_than_the_site_is_refused() -> void:
	var old := _older()
	var other := BuildGrid.new(Vector2i(66, 30), Vector3(-33.5, 0.3, -94.8))
	old["grid"] = JSON.parse_string(JSON.stringify(other.to_snapshot()))
	_assert_refused(old, "shell frame")
	print("shell frame: '%s'" % _save.message_text())
	assert_str(_save.message_text()).contains("another frame than the site")


func test_a_bad_top_level_shape_is_refused() -> void:
	var old := _older()
	var unknown := old.duplicate(true)
	unknown["camera"] = {}
	var missing := old.duplicate(true)
	missing.erase("offers")
	var version := old.duplicate(true)
	version["save_version"] = SaveGame.SAVE_VERSION + 1
	var not_a_part := old.duplicate(true)
	not_a_part["wallet"] = [1]
	for case in [
		[unknown, "unknown key"],
		[missing, "missing key"],
		[version, "newer version"],
		[not_a_part, "is not a dictionary"],
	]:
		_assert_refused(case[0], case[1])
		assert_str(_save.message_text()).contains(case[1])
	_assert_refused({}, "empty")
	assert_bool(_save.load_world([])).is_false()


## A load into a Finances that has not been set up yet, as in a scene whose
## Finances has not entered the tree: only Finances.restore() marks it set up,
## so entering the tree afterwards credits no starting budget on top. Loading
## through wallet.from_snapshot() directly would leave it unset, and _ready()
## would add PriceTable.STARTING_BUDGET.
func test_a_wallet_part_goes_through_finances_restore_before_any_new_game() -> void:
	var data := _taken()
	data["wallet"]["balance"] = "1234"
	var live := _save.finances
	var fresh := FinancesDouble.new()
	_save.finances = fresh
	var loaded := _save.load_world(data)
	_save.finances = live
	assert_bool(loaded).is_true()
	assert_int(fresh.restores).is_equal(1)
	assert_int(fresh.wallet.balance).is_equal(1234)
	add_child(fresh)
	assert_int(fresh.wallet.balance).is_equal(1234)
	assert_bool(fresh.start_new_game()).is_false()
	assert_int(fresh.wallet.balance).is_equal(1234)
	fresh.free()


func _step_until_boarding_door_file() -> bool:
	var sim: PassengerSim = _main.get_node("PassengerSim")
	for i in 3000:
		var doors: Array = sim.files.to_dict()["doors"]
		for entry: Dictionary in doors:
			for id: int in entry["passengers"]:
				if sim.get_passenger(id).stage == Passenger.Stage.TO_EXIT:
					return true
		SaveTestKit.step(_main)
	return false


func test_a_save_with_a_passenger_in_a_boarding_door_file_loads_back() -> void:
	assert_bool(_step_until_boarding_door_file()).is_true()
	var saved := _taken()
	var saved_sum := SaveTestKit.checksum(_main)
	for i in 5:
		SaveTestKit.step(_main)
	assert_str(SaveTestKit.checksum(_main)).is_not_equal(saved_sum)
	assert_bool(_save.load_world(saved)).override_failure_message(_save.message_text()).is_true()
	assert_str(_save.message_text()).is_equal("Loaded")
	assert_str(SaveTestKit.checksum(_main)).is_equal(saved_sum)

	# Loading also succeeds when the live world currently has no open gate staff.
	var live_staff: StaffSim = _main.get_node("Staff")
	live_staff.fire(StaffMember.Role.GATE)
	assert_bool(_save.load_world(saved)).override_failure_message(_save.message_text()).is_true()
	assert_str(_save.message_text()).is_equal("Loaded")
	assert_str(SaveTestKit.checksum(_main)).is_equal(saved_sum)

	# Negative case: if the gate desk is unstaffed in the saved staff state,
	# a passenger in that gate's door file is still refused cleanly.
	var bad := saved.duplicate(true)
	var members: Array = bad["staff"]["members"]
	var kept := []
	for m: Dictionary in members:
		if int(m["role"]) != StaffMember.Role.GATE:
			kept.append(m)
	assert_int(kept.size()).is_less(members.size())
	bad["staff"]["members"] = kept
	for i in 5:
		SaveTestKit.step(_main)
	_assert_refused(bad, "unstaffed gate door file")
	assert_str(_save.message_text()).contains("not walking to that open exit")


func test_loaded_toast_avoids_open_mood_legend_card() -> void:
	var saved := _taken()
	var mood := _main.get_node("MoodOverlay") as MoodOverlay
	mood.set_shown(true)
	await get_tree().process_frame
	await get_tree().process_frame
	var legend := _main.find_child("MoodLegendCard", true, false) as Control
	assert_object(legend).is_not_null()
	assert_bool(legend.is_visible_in_tree()).is_true()

	var legend_rect := legend.get_global_rect()
	var obstacles: Array[Rect2] = _save._hud_obstacles()
	var found_legend := false
	for rect in obstacles:
		if rect.is_equal_approx(legend_rect):
			found_legend = true
			break
	assert_bool(found_legend).is_true()

	# Place the toast while MoodLegendCard covers the center slot: it must avoid it.
	var label := _save.get("_label") as Label
	var vp_w := _main.get_viewport().get_visible_rect().size.x
	var prev_pos := legend.position
	legend.position = Vector2(vp_w * 0.5 - legend.size.x * 0.5, float(TopRow.SHEET_TOP))
	assert_bool(_save.load_world(saved)).override_failure_message(_save.message_text()).is_true()
	await get_tree().process_frame
	assert_bool(label.visible).is_true()
	assert_bool(label.get_global_rect().intersects(legend.get_global_rect())).is_false()
	legend.position = prev_pos
	mood.set_shown(false)


## Finances that counts its restore() calls.
class FinancesDouble:
	extends Finances
	var restores := 0

	func restore(data: Dictionary) -> bool:
		restores += 1
		return super(data)
