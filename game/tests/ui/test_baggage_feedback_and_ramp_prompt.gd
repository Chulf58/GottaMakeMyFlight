class_name TestBaggageFeedbackAndRampPrompt
extends GdUnitTestSuite
## Slice 1 baggage overhaul tests (decisions 7971f892 and b91fe2c3):
## - FlightResult.summarize + FlightResultPanel missed-bag cause line (omitted when 0)
## - Lost inbound bag records PassengerThoughts.Kind.BAG_LOST + mood drop
## - Immediate unhandled-pile coral alert with 0 Ramp Agents + click opens StaffPanel on RAMP
## - StaffPanel reveals Ramp Agents column on 1★ when Bag Room exists
## - "Your airport needs" shows "Hire a ramp agent" when Bag Room exists with 0 Ramp Agents

const RAMP := StaffMember.Role.RAMP

var _port: SubViewport
var _w: PassengerTestWorld
var _bag_w: BagTestWorld
var _staff_w: Array = []


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	if _port != null:
		_port.free()
		_port = null
	if _w != null:
		_w.free_all()
		_w = null
	_bag_w = null
	_staff_w.clear()


func _make_bag_room_hud(require_unlocks := true, open_airport := false) -> Dictionary:
	_w = PassengerTestWorld.reference_world()
	_w.auto_staff = false
	_port = SubViewport.new()
	_port.size = Vector2i(1280, 720)
	add_child(_port)
	var mode := BuildMode.new()
	mode.grid_size = _w.grid.size
	mode.grid = _w.grid
	mode.require_unlocks = require_unlocks
	var rating := AirportRating.new()
	rating.clock = _w.clock
	rating.flights = _w.flights
	rating.passengers = _w.sim
	_port.add_child(rating)
	var unlocks := BuildUnlocks.new()
	unlocks.clock = _w.clock
	unlocks.rating = rating
	unlocks.passengers = _w.sim
	unlocks.manual = true
	_port.add_child(unlocks)
	mode.unlocks = unlocks
	_port.add_child(mode)
	var menu := BuildMenu.new()
	menu.name = "BuildMenu"
	menu.build_mode = mode
	_port.add_child(menu)
	var gate := AirportGate.new()
	gate.flights = _w.flights
	gate.staff = _w.staff
	_port.add_child(gate)
	if open_airport:
		assert_bool(_w.flights.open_airport()).is_true()
	var panel := StaffPanel.new()
	panel.name = "StaffPanel"
	panel.staff = _w.staff
	panel.gate = gate
	panel.menu = menu
	panel.unlocks = unlocks
	_port.add_child(panel)
	return {"mode": mode, "menu": menu, "gate": gate, "panel": panel, "unlocks": unlocks}


func test_flight_result_missed_bag_causes_and_zero_omission() -> void:
	_bag_w = BagTestWorld.make(self, 600)
	var desk := _bag_w.line()
	var pax := auto_free(PassengerSim.new()) as PassengerSim
	pax.bind(_bag_w.clock, _bag_w.flights, _bag_w.grid)
	pax.baggage = _bag_w.sim
	_bag_w.sim.passengers = pax
	var staff := auto_free(StaffSim.new()) as StaffSim
	staff.bind(pax)
	pax.staff = staff

	# 1. No ramp agent: bag reaches Bag Room IN_ROOM, misses at doors close.
	var bag_no_ramp := _bag_w.sim.check_in(1, BagTestWorld.FLIGHT, desk)
	_bag_w.run_to(BagTestWorld.ARRIVAL)
	assert_int(bag_no_ramp.state).is_equal(Bag.State.IN_ROOM)
	_bag_w.run_to(601)
	assert_int(bag_no_ramp.state).is_equal(Bag.State.MISSED)
	var summary := FlightResult.summarize(pax, BagTestWorld.FLIGHT)
	assert_int(int(summary.get("bags_missed", 0))).is_equal(1)
	assert_str(String(summary.get("bag_cause", ""))).is_equal("No ramp agent")
	assert_str(FlightResultPanel.text_for(summary)).contains("Bags missed: 1 (No ramp agent)")

	# 2. Too slow: checked in after cutoff -> "Too slow".
	_bag_w.flights.add_flight("SLOW1", PassengerTestWorld.starts_with(800, 900))
	_bag_w.run_to(750)
	var bag_slow := _bag_w.sim.check_in(3, "SLOW1", desk)
	assert_int(bag_slow.state).is_equal(Bag.State.MISSED)
	var slow_summary := FlightResult.summarize(pax, "SLOW1")
	assert_str(String(slow_summary.get("bag_cause", ""))).is_equal("Too slow")
	assert_str(FlightResultPanel.text_for(slow_summary)).contains("Bags missed: 1 (Too slow)")

	# 3. Belt broken: missing belt / demolished belt settles LOST -> "Belt broken".
	_bag_w.flights.add_flight("BELT1", PassengerTestWorld.starts_with(1200, 1300))
	var bag_belt := _bag_w.sim.check_in(2, "BELT1", desk)
	_bag_w.run_to(770)
	var belt_id := _bag_w.grid.object_at(bag_belt.physical_cell())
	assert_bool(_bag_w.grid.apply(BuildEdit.remove_object(belt_id)).ok).is_true()
	_bag_w.step()
	assert_int(bag_belt.state).is_equal(Bag.State.MISSED)
	var belt_summary := FlightResult.summarize(pax, "BELT1")
	assert_str(String(belt_summary.get("bag_cause", ""))).is_equal("Belt broken")
	assert_str(FlightResultPanel.text_for(belt_summary)).contains("Bags missed: 1 (Belt broken)")

	# 4. Carry-on / zero missed bags: line omitted cleanly.
	var clean_summary := FlightResult.summarize(pax, "CLEAN1")
	assert_bool(clean_summary.has("bags_missed")).is_false()
	assert_str(FlightResultPanel.text_for(clean_summary)).not_contains("Bags missed")


func test_lost_inbound_bag_triggers_thought_and_mood_drop() -> void:
	_w = PassengerTestWorld.reference_world()
	var bags := auto_free(BaggageSim.new()) as BaggageSim
	bags.bind(_w.clock, _w.flights, _w.grid, _w.sim)
	var p := Passenger.new()
	p.id = 901
	p.flight_id = PassengerTestWorld.FLIGHT
	p.direction = Passenger.Direction.ARRIVING
	p.at = Vector2i(2, 2)
	p.stage = Passenger.Stage.AT_CLAIM
	p.mood = 80
	var bag := Bag.new()
	bag.id = 77
	bag.inbound = true
	bag.flight = PassengerTestWorld.FLIGHT
	bag.passenger = p.id
	bag.state = Bag.State.ON_PLANE
	bags._bags.append(bag)
	bags._by_id[bag.id] = bag
	p.claim_bag_id = bag.id
	_w.sim._passengers.append(p)
	_w.sim._by_id[p.id] = p

	BaggageInbound.settle_lost(bags, bag, Bag.Cause.LOST, _w.clock.tick)
	assert_int(p.claim_bag_id).is_equal(0)
	assert_int(p.mood).is_equal(80 - PassengerArrivals.LOST_BAG_MOOD_LOSS)
	var entries := PassengerThoughts.entries(p)
	assert_int(entries.size()).is_equal(1)
	assert_int(int(entries[0]["kind"])).is_equal(PassengerThoughts.Kind.BAG_LOST)
	assert_str(String(entries[0]["text"])).is_equal("My suitcase never came out!")
	assert_bool(bool(entries[0]["positive"])).is_false()


func test_unhandled_in_room_bag_fires_coral_alert_early_and_opens_staff_panel() -> void:
	var ctx := _make_bag_room_hud(false, true)
	var menu := ctx["menu"] as BuildMenu
	var panel := ctx["panel"] as StaffPanel
	# Place a bag room and belt-connected desk, with 0 Ramp Agents and no cart wait deadline yet.
	assert_bool(_w.grid.apply(BuildEdit.place_room(Rect2i(14, 10, 3, 3), &"bag_room")).ok).is_true()
	var bags := auto_free(BaggageSim.new()) as BaggageSim
	bags.bind(_w.clock, _w.flights, _w.grid, _w.sim)
	var bag := Bag.new()
	bag.id = 501
	bag.flight = PassengerTestWorld.FLIGHT
	bag.inbound = false
	bag.state = Bag.State.IN_ROOM
	bag.cell = Vector2i(15, 11)
	bag.cutoff_tick = _w.clock.tick + 1000
	bags._bags.append(bag)
	bags._by_id[bag.id] = bag

	# Immediate coral alert fires BEFORE cutoff while staff.count(RAMP) == 0.
	var causes := AlertSources.ramp(_w.sim, bags).filter(
		func(c: Dictionary) -> bool: return c.get("key") == AlertSources.RAMP_BAGGAGE
	)
	assert_int(causes.size()).is_equal(1)
	assert_bool(bool(causes[0].get("coral", false))).is_true()
	assert_str(String(causes[0]["detail"])).contains("No ramp agents hired")

	# Wire PassengerHud + AlertStack and verify click opens StaffPanel on RAMP.
	var hud := PassengerHud.new()
	hud.clock = _w.clock
	hud.flights = _w.flights
	hud.sim = _w.sim
	hud.build_mode = ctx["mode"]
	_port.add_child(hud)
	var stack := hud.find_child("AlertStack", true, false) as AlertStack
	assert_object(stack).is_not_null()
	stack.baggage = bags
	_w.step()
	stack.refresh()
	assert_bool(menu.staff_open).is_false()
	assert_bool(stack.press_card(AlertSources.RAMP_BAGGAGE)).is_true()
	assert_bool(menu.staff_open).is_true()
	assert_int(panel.selected_role()).is_equal(RAMP)

	# Hiring a Ramp Agent clears the unhandled-pile alert.
	assert_int(_w.staff.hire(RAMP)).is_greater(0)
	var remaining := AlertSources.ramp(_w.sim, bags).filter(
		func(c: Dictionary) -> bool: return c.get("key") == AlertSources.RAMP_BAGGAGE
	)
	assert_array(remaining).is_empty()


func test_staff_panel_reveals_ramp_column_on_tier1_when_bag_room_exists() -> void:
	var ctx := _make_bag_room_hud(true, false)
	var panel := ctx["panel"] as StaffPanel
	var unlocks := ctx["unlocks"] as BuildUnlocks
	assert_int(unlocks.tier()).is_equal(BuildUnlocks.START_TIER)
	assert_bool(panel.is_role_visible(RAMP)).is_false()

	var placed := _w.grid.apply(BuildEdit.place_room(Rect2i(14, 10, 3, 3), &"bag_room"))
	assert_bool(placed.ok).is_true()
	assert_bool(panel.is_role_visible(RAMP)).is_true()

	assert_bool(_w.grid.apply(BuildEdit.remove_room(placed.room_id)).ok).is_true()
	assert_bool(panel.is_role_visible(RAMP)).is_false()

	assert_int(_w.staff.hire(RAMP)).is_greater(0)
	assert_bool(panel.is_role_visible(RAMP)).is_true()


func test_your_airport_needs_shows_hire_ramp_agent_for_bag_room() -> void:
	var ctx := _make_bag_room_hud(false, true)
	var panel := ctx["panel"] as StaffPanel
	var menu := ctx["menu"] as BuildMenu
	assert_str(panel.hint_text()).not_contains("Hire a ramp agent")

	assert_bool(_w.grid.apply(BuildEdit.place_room(Rect2i(14, 10, 3, 3), &"bag_room")).ok).is_true()
	assert_str(panel.hint_label().text).contains("Your airport needs")
	assert_str(panel.hint_text()).contains("Hire a ramp agent")

	# Clicking the checklist row opens StaffPanel on Role.RAMP.
	assert_bool(menu.staff_open).is_false()
	panel.checklist().row_activated.emit({"kind": "staff", "role": RAMP})
	assert_bool(menu.staff_open).is_true()
	assert_int(panel.selected_role()).is_equal(RAMP)

	# Hiring a Ramp Agent clears the line.
	assert_int(_w.staff.hire(RAMP)).is_greater(0)
	assert_str(panel.hint_text()).not_contains("Hire a ramp agent")
