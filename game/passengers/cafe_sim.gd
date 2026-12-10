# gdlint:disable = max-public-methods
# CafeSim is the cafe visit API, and NeedsPolicy asks it whether a visit is
# wanted and viable before one starts, so it has more than 20 public methods.
class_name CafeSim
extends RefCounted
## Cafe visits, owned by PassengerSim and stepped inside its tick (decision
## cafe-visit-design-forecast-the-whole-itinerary-abandon-by-a). A visit is
## committed only when CafeForecast admits the whole itinerary and a seat is
## reserved for it. The guest walks to the back of a counter's queue, orders
## when it reaches the front, walks to the reserved seat, sits for a dwell
## and stands up; then its journey goes on where it left off: TO_SECURITY
## landside, TO_GATE airside. A guest seated at a gate stands up first.
##
## A cafe here is any ready food room (RoomType.food): the cafe, the bar, the
## sit-down restaurant and the grab-and-go stall (F4-6, decision food-and-
## drink-cafe-bar-sit-down-restaurant-and-grab-and-go-st). They share the
## counter and this whole lifecycle (all but the stall share the table too);
## the room type sets the order time, the dwell, the base spend and the mood
## gain, so a visit's length and pay run stall < cafe < bar < restaurant. The
## forecast counts the room's own dwell, so a restaurant is only taken with
## lots of time, and a guest who runs short leaves early and pays the short
## share at any of them.
##
## The stall is the one walk-on venue (RoomType.walk_on): it needs only a
## counter, its visit reserves no seat and has no sit or stand phase, and the
## guest pays when the order is made and goes on from the counter. Its forecast
## and deadline leave from the counter's order spot with no standing up.
##
## Counters keep their own queue and lifecycle and never use the station
## loop. A queue holds every guest committed to the counter, walkers too, in
## commit order, never more than the counter's lane has cells; each guest
## stands on the lane cell of its place.
##
## A counter serves only while a shop server is on duty at it
## (StaffSim.is_open(); ruling store-mechanics-draw-a-room-then-furnish-it-
## required-pieces, point 3): no visit is planned at a closed counter and no
## order starts there. When a counter closes, the order in progress is still
## made (a server fired meanwhile stays until then, decision
## firing-a-staff-member-mid-service-takes-effect-when-the-serv) and every
## other guest in its queue gives up, unpaid. Guests already served go on.
##
## Every phase before standing up checks the visit's deadline. A guest past it
## who has not been served gives up (no charge); one who has been served
## leaves early. The deadline is worked out again after any grid edit, once a
## second on the guest's beat, and every tick for a landside guest, whose
## journey on runs through the scanner queues. A visit whose cafe, counter or
## seat is gone ends the same way.
##
## Hunger (point 5) rises once every HUNGER_RISE_BEATS simulated seconds; at HUNGRY_AT the passenger
## heads for the nearest reachable cafe if the forecast allows, and otherwise
## its mood drops every few seconds. A walking passenger who comes near a cafe
## with lots of time to spare drops in too (browsing, airside from further
## away), with a cooldown between tries.
##
## Money (points 6 and 7) is settled once, synchronously, when a served guest
## stands up or leaves: the amount is worked out in whole numbers, credited to
## PassengerSim.wallet, the visit is marked settled, and only then is `paid`
## emitted. A full visit pays the room type's base spend nudged by mood and
## the airside bonus, resets hunger and lifts mood; leaving early pays part of
## it and resets hunger; giving up before being served pays nothing.
##
## A table that moves with its room (Relocation) does not move its guests: a
## guest sitting down, seated or getting up gets up at the old seat with
## nothing paid, then is admitted again and walks to its seat at the new spot
## for the dwell it still owes, or gives up unpaid; a served guest walking to
## its seat is admitted again the same way. It never goes back to the queue.
##
## Visits, queues and seats are handled in id and key order, with integer
## quantities only, so a save loaded at a tick boundary plays on exactly.

## After the money is in the wallet, for the '+$' pop over the counter.
signal paid(passenger_id: int, room_id: int, amount: int)

## The cafe's ticks to make an order once the guest is at the front, and to
## stay seated when nothing hurries it. The bar, restaurant and stall have
## their own (RoomType.order_ticks and dwell_ticks).
const ORDER_TICKS := RoomTypes.CAFE_ORDER_TICKS
const DWELL_TICKS := RoomTypes.CAFE_DWELL_TICKS
## The approach cell is about a metre from the seated root, so the shuffle in
## and out takes longer than at a gate seat.
const SHUFFLE_TICKS := 12
## Pieces whose seats a guest shuffles into along a bent path: the spots it
## passes between the approach cell and the seat root, as (ahead of the root,
## across from it towards the approach cell) in metres. At the booth the
## bench's end panel stands behind the root across the bench's whole depth, so
## the straight line from the approach cell carried the body through it (board
## 64ee4dc0, game/spike/food_seats_probe.gd). The guest steps forward inside
## the approach cell to 0.68 m across, where half a body still clears the
## panel's outer face (0.42 m; its inner face is at 0.36 m), then slides in
## along a line 0.05 m ahead of the root (0.075 m put a body's front into the
## table edge) and back onto it. The step's front reaches up to about 0.17 m
## into the cell ahead of the approach cell, which shows only where a piece's
## mesh stands that near the cell's edge.
const STEP_IN_PATH := {
	&"restaurant_booth": [Vector2(0.04, 0.68), Vector2(0.05, 0.5), Vector2(0.05, 0.0)],
}
## A guest pulling a roller to a STEP_IN_PATH seat stands this long at the
## approach cell at the start of its sit-down while it sets the roller down
## (RollerPark.TICKS_DOWN, then SitHold.LET_GO_TICKS), and only then steps in
## and sits as a guest with no roller does, over SIT_DOWN_TICKS (board
## 5dc41129). Easing in over the ticks the sit-down had left took the hips
## back before the body was past the booth's end panel: up to 116 body points
## inside it. The hold has room for the turn to face out of the seat
## (PassengerTurns.TURN_TICKS) before the set-down too: a guest whose turn puts
## its pulling hand on the walled side turns first and then sets the roller
## down with the hand now on the open side (RollerPark.turns_first(), user
## ruling of 2026-11-07, board 2eaa9bc4); the hold is the same for every booth
## roller guest, so the sim never asks the view which hand pulls. The sim, the
## forecasts, the save check and the view read it through step_in_hold() and
## sit_ticks().
const STEP_IN_HOLD_TICKS := 20
## Standing up from a STEP_IN_PATH seat, the guest is out along the path this
## many ticks before the stand-up ends, then stands at the approach cell. The
## stand_up clip brings the hips forward from about its tick 18, when the body
## was only half way along the path (a share of 0.5) and reached 4 to 18
## points into the booth's end panel for four of twelve guests with no roller,
## at seats 13-1, 13-2 and 13-3 (board 17b87a51,
## game/spike/food_seats_probe.gd UP_TABLE). Stepping out sooner has the body
## clear of the panel first. A roller guest steps out with the same lead (it
## picks its roller up at the approach cell once the stand-up ends): stepping
## out over the clip's last ticks, its body reached 8 points into the panel at
## seat 13-2 (board cfe95aad). With the lead its pick-up's park reached into a
## wall at seat 13-3, which ParkWalls now keeps it out of. A guest turned back
## mid sit-down by a table move (_relocates()) gets up over the ticks it had sat
## along the sit-down's own path, so it has no lead: the visit carries
## TURNED_BACK until the next stand-up.
const STAND_UP_LEAD_TICKS := 4
## A booth roller guest whose seat moves in its step-in hold turns back at once
## (_relocates()), and its turn-back's stand-up is this many ticks longer
## (turn_back_hold()), so the roller is down and taken up into the pull before
## it sets off however early in the hold the move came: the longest set-down
## (one that turns first, RollerPark.TURN_FIRST_TICKS and TICKS_DOWN) and the
## pick-up's lift (ParkRecovery.COLLECT_TICKS) less the
## ParkRecovery.UP_HOLD_TICKS the stand-up already stands at the approach cell.
## Sim constants and saved state only (the turn-back and its step back, 0 in
## the hold): the sim never asks which set-down the view draws, and a load
## plays on exactly. Turned back 6 ticks into a set-down that turns first with
## no more, the guest set off 6 ticks before the roller's lift was over (Sol
## review of 11c61e7, board 2eaa9bc4); held in its sit-down instead, a save in
## the hold had no relocation to load (Sol re-check of 205d447).
const TURN_BACK_HOLD_TICKS := (
	ceili(RollerPark.TURN_FIRST_TICKS + RollerPark.TICKS_DOWN)
	+ ParkRecovery.COLLECT_TICKS
	- ParkRecovery.UP_HOLD_TICKS
)
## The meta a visit carries while its stand-up reverses a sit-down.
const TURNED_BACK := &"turned_back"
## Seats tried per visit, nearest the counter first.
const SEAT_TRIES := 4
const HUNGER_START_MIN := 0
const HUNGER_START_MAX := 53
const HUNGER_MAX := 100
const HUNGRY_AT := 50
## Hunger rises +1 once every this many passenger beats (seconds).
const HUNGER_RISE_BEATS := 9
## A hungry passenger with no visit loses a mood point every this many beats.
const HUNGRY_MOOD_BEATS := 5
## A refused hungry passenger tries again after this long.
const HUNGER_RETRY_TICKS := 100
## A refused browse retries sooner than a completed visit's cooldown so passing
## a busy or landside venue does not block later airside or hunger visits.
const BROWSE_RETRY_TICKS := 120
## Browsing: how near a cafe's order spot a walking or gate-waiting passenger
## must pass, by octile distance first and then by path; airside and arriving
## passengers browse more.
const BROWSE_REACH_MM := 5500
const NEAR_AIRSIDE_BROWSE_REACH_MM := 8500
const AIRSIDE_BROWSE_REACH_MM := 30000
const ARRIVAL_BROWSE_REACH_MM := 15000
## A browser drops in only with this much spare beyond the margin.
const BROWSE_SPARE_TICKS := 60
const BROWSE_COOLDOWN_TICKS := 600
## Share of airside passengers willing to detour past near-door reach or leave
## a gate seat to kill time at a bar, restaurant, or cafe.
const GATE_BROWSE_PERCENT := 60
## Indoor demand boost multiplier while simulated rain is falling.
const RAIN_DEMAND_MULT := 1.25
## Deterministic 5-of-36 beat schedule giving an exact 1.25x hunger rise rate
## over dry's 4-of-36 (every 9 beats).
const RAIN_HUNGER_BEATS_MOD := 36
const RAIN_HUNGER_RISE_MODS := [0, 7, 14, 22, 29]
const RAIN_GATE_BROWSE_PERCENT := 75
## Safety lead before visit.deadline at which a lingering sit-down guest stands
## up as COMPLETE so boarding-file growth never turns a lingering stay SHORT.
const LINGER_SAFETY_TICKS := PassengerSim.BEAT_TICKS
## Spend in whole percent: mood 0 spends 80% of the base, 100 spends 120%.
const MOOD_SPEND_MIN := 80
const MOOD_SPEND_SPAN := 40
const AIRSIDE_SPEND_PERCENT := 125
## A guest who leaves early pays this share.
const SHORT_SPEND_PERCENT := 50
## The cafe's mood gain for a full visit (RoomType.mood_bonus per venue).
const SERVED_MOOD_BONUS := RoomTypes.CAFE_MOOD_BONUS
## The stages a visit may start from: heading for security after check-in,
## heading for the gate, or waiting at it.
const START_STAGES: Array[Passenger.Stage] = [
	Passenger.Stage.TO_SECURITY,
	Passenger.Stage.TO_GATE,
	Passenger.Stage.STANDING,
	Passenger.Stage.SEATED,
	Passenger.Stage.TO_ROAD_EXIT,
]
## Ticks a visit takes beyond the forecast's legs up to the order being made,
## measured by test_visit_zero_slack.gd and explained by the phases: a guest
## reaches its queue slot on its last step, is seen there (CAFE_QUEUE) on the
## next tick, and the counter takes its order on the tick after that (2); and
## step_counters() enforces the deadline with tick >= deadline, so the order or
## stand-up must come a tick before it (1). The seat leg adds none: the walk to
## the seat starts on the tick of the order.
const QUEUE_LAG_TICKS := 3
## The stages a guest spends at its seat, off its approach cell.
const SEAT_STAGES: Array[Passenger.Stage] = [
	Passenger.Stage.CAFE_SITTING_DOWN,
	Passenger.Stage.CAFE_SEATED,
	Passenger.Stage.CAFE_STANDING_UP,
]

var layout := CafeLayout.new()
## Set by any grid edit: every visit's deadline is worked out again on the
## next tick. While it is set, PassengerSim.to_snapshot() refuses and SaveGame
## waits for that tick, so a save never holds it set.
var deadlines_stale := false
## False until the cafe tier opens (BuildUnlocks turns it on): no passenger then
## starts hungry, grows hungry or loses mood to hunger. Off by default so a game
## without the unlock controller has no hungry passengers and no cafe to feed
## them; a test or probe that needs hunger sets it.
var hunger_enabled := false
var weather_cycle: WeatherCycle

var _sim: PassengerSim
var _set_stage: Callable
var _leave_station: Callable
var _release_gate_seat: Callable
## Passenger id -> CafeVisit.
var _visits: Dictionary = {}
## Counter id -> {"room": int, "lane": Array[int], "serving": int}.
var _queues: Dictionary = {}
## Derived: seat key -> passenger id.
var _seats: Dictionary = {}
## Derived: room id -> whether the room sits in an airside zone.
var _airside_rooms: Dictionary = {}
var _layout_dirty := true


## Wires the sim's own stage, station and gate-seat helpers in, so a stage
## change still emits PassengerSim.stage_changed.
func bind(
	sim: PassengerSim, set_stage: Callable, leave_station: Callable, release_gate_seat: Callable
) -> void:
	_sim = sim
	_set_stage = set_stage
	_leave_station = leave_station
	_release_gate_seat = release_gate_seat
	_layout_dirty = true
	if not sim.grid.edit_applied.is_connected(_on_edit_applied):
		sim.grid.edit_applied.connect(_on_edit_applied)


func is_raining() -> bool:
	return weather_cycle != null and weather_cycle.is_sim_raining()


func demand_multiplier() -> float:
	return RAIN_DEMAND_MULT if is_raining() else 1.0


func visit_of(passenger_id: int) -> CafeVisit:
	return _visits.get(passenger_id)


func visit_ids() -> Array[int]:
	var ids: Array[int] = []
	ids.assign(_visits.keys())
	ids.sort()
	return ids


## A counter's queue, front first, walkers included.
func queue_of(counter_id: int) -> Array[int]:
	var out: Array[int] = []
	if _queues.has(counter_id):
		out.assign(_queues[counter_id]["lane"])
	return out


## The passenger a counter is serving, or 0.
func serving_at(counter_id: int) -> int:
	return _queues[counter_id]["serving"] if _queues.has(counter_id) else 0


## The passenger holding a seat, or 0.
func seat_holder(key: String) -> int:
	return _seats.get(key, 0)


## Commits `p` to a visit at the nearest usable cafe when the forecast allows
## it (plan_visit()). False when it may not start one now, no cafe has a free
## seat and room in a queue it can reach, or the whole visit does not fit.
func try_visit(p: Passenger, browsing := false) -> bool:
	var plan := plan_visit(p, browsing)
	if plan.is_empty():
		return false
	_commit(p, plan)
	return true


## The visit `p` would start now, without starting it: the plan of the
## nearest usable cafe when the forecast admits the whole visit, else empty.
## A browsing passenger only looks at cafes within its reach and needs
## BROWSE_SPARE_TICKS more to spare. Changes nothing but the derived layout.
func plan_visit(p: Passenger, browsing := false) -> Dictionary:
	if (
		not START_STAGES.has(p.stage)
		or StageKinds.visit_facility(_sim, p) != StageKinds.Facility.NONE
	):
		return {}
	if browsing and PassengerSim.is_annoyed(p):
		return {}
	refresh()
	# The nearest venue whose whole visit fits: a restaurant that would not
	# fit does not stop a guest from taking a stall or cafe further away.
	for plan in _plans(p, _browse_reach_mm(p) if browsing else 0, browsing):
		var arrival := _visit_arrival(p, plan["legs"])
		if browsing:
			arrival += BROWSE_SPARE_TICKS
		if CafeForecast.admits(_sim, p, arrival):
			plan["route"] = _route(p, plan["target"])
			return plan
	return {}


## Starts the visit a plan_visit() returned on this tick.
func commit_visit(p: Passenger, plan: Dictionary) -> void:
	_commit(p, plan)


## Whether `p` is hungry and may start a cafe visit now: no visit of any
## facility, a start stage and its cooldown over.
func wants_food(p: Passenger) -> bool:
	return p.hunger >= HUNGRY_AT and _may_start(p)


## Whether `p`, not hungry, is walking past or waiting at the gate near a cafe
## within its browse reach and may start a visit now. Near-door passers-by
## may always drop in; extended-reach detours and gate waiters only do so for
## the spontaneous GATE_BROWSE_PERCENT cohort.
func wants_browse(p: Passenger) -> bool:
	if p.hunger >= HUNGRY_AT or PassengerSim.is_annoyed(p) or not _may_start(p):
		return false
	var walking := (
		p.is_moving()
		and (
			p.stage
			in [
				Passenger.Stage.TO_SECURITY,
				Passenger.Stage.TO_GATE,
				Passenger.Stage.TO_ROAD_EXIT,
			]
		)
	)
	var at_gate := p.stage in [Passenger.Stage.SEATED, Passenger.Stage.STANDING]
	if not walking and not at_gate:
		return false
	if walking and _passing_cafe(p, _near_reach_mm(p)):
		return true
	return _is_gate_browser(p) and _passing_cafe(p, _reach_mm(p))


## A wanted visit could not start: `p` waits HUNGER_RETRY_TICKS before trying
## again, or BROWSE_RETRY_TICKS after a refused browse.
func refuse(p: Passenger, browsing := false) -> void:
	p.cafe_cooldown = _sim.tick + (BROWSE_RETRY_TICKS if browsing else HUNGER_RETRY_TICKS)


## A new passenger's starting hunger. The draw is always taken, so the random
## stream is the same with hunger off; the passenger starts with none then.
func start_hunger(rng: RandomNumberGenerator) -> int:
	var drawn := rng.randi_range(HUNGER_START_MIN, HUNGER_START_MAX)
	return drawn if hunger_enabled else 0


## Once a simulated second per passenger: hunger rises every HUNGER_RISE_BEATS
## seconds, unmet hunger costs mood and a visit under way has its deadline
## forecast again. Whether a visit starts is NeedsPolicy's to decide, after
## every need has risen.
func beat(p: Passenger) -> void:
	@warning_ignore("integer_division")
	var beat_number := _sim.tick / PassengerSim.BEAT_TICKS
	var hunger_due := (
		posmod(beat_number, RAIN_HUNGER_BEATS_MOD) in RAIN_HUNGER_RISE_MODS
		if is_raining()
		else posmod(beat_number, HUNGER_RISE_BEATS) == 0
	)
	if not hunger_enabled:
		p.hunger = 0
	elif hunger_due:
		p.hunger = mini(p.hunger + 1, HUNGER_MAX)
	var visit: CafeVisit = _visits.get(p.id)
	if visit != null:
		# The abandon-now forecast with live queues, once a second per guest;
		# a landside guest's is forecast at every tick's boundary instead
		# (refresh_live_deadlines()).
		if visit.resume_stage != Passenger.Stage.TO_SECURITY:
			visit.deadline = _live_deadline(p, visit)
		return
	var hungry := p.hunger >= HUNGRY_AT
	if hungry and posmod(beat_number, HUNGRY_MOOD_BEATS) == 0:
		p.mood = maxi(p.mood - 1, 0)


## What a visit pays, in whole money: `base` x mood% x airside% x the share
## for the outcome, rounded once (half up).
static func spend(base: int, mood: int, airside: bool, outcome: CafeVisit.Outcome) -> int:
	if outcome == CafeVisit.Outcome.NONE:
		return 0
	# Everything in hundredths of a percent until the one rounding.
	var mood_part := MOOD_SPEND_MIN * PassengerSim.MOOD_MAX + mood * MOOD_SPEND_SPAN
	var side := AIRSIDE_SPEND_PERCENT if airside else 100
	var share := 100 if outcome == CafeVisit.Outcome.COMPLETE else SHORT_SPEND_PERCENT
	var scale := PassengerSim.MOOD_MAX * 100 * 100 * 100
	@warning_ignore("integer_division")
	return (base * mood_part * side * share + scale / 2) / scale


## Rebuilds the layout after an edit and brings visits and queues in line
## with it. Called at the start of every tick, before anyone steps.
func reconcile() -> void:
	refresh()
	for id in visit_ids():
		var visit: CafeVisit = _visits.get(id)
		if visit == null:
			continue
		var p := _sim.get_passenger(id)
		if _relocates(p, visit):
			continue
		var walk_on := visit.walk_on()
		var seat := {} if walk_on else layout.seat(visit.room, visit.seat_key)
		var counter := layout.counter(visit.room, visit.counter)
		var no_seat := seat.is_empty() and not walk_on
		if no_seat and visit.served:
			# No chair to get up from: a served guest pays and goes on at once,
			# so no visit outlives its seat.
			if visit.outcome == CafeVisit.Outcome.NONE:
				visit.outcome = CafeVisit.Outcome.SHORT
			_end(p, visit)
			continue
		if no_seat or (counter.is_empty() and not visit.served):
			_leave_early(p, visit)
			continue
		visit.seat = seat
		visit.piece = Relocation.placement(_sim.grid, int(seat.get("object_id", 0)))
		if deadlines_stale:
			visit.deadline = _live_deadline(p, visit)
	var counters: Array = _queues.keys()
	counters.sort()
	for counter_id in counters:
		var q: Dictionary = _queues[counter_id]
		var cells: Array = layout.counter(q["room"], counter_id).get("lane", [])
		while (q["lane"] as Array).size() > cells.size():
			var last: int = (q["lane"] as Array).back()
			_abandon(_sim.get_passenger(last), _visits[last])
		if not _open(counter_id):
			for id: int in (q["lane"] as Array).duplicate():
				if id != q["serving"]:
					_leave_early(_sim.get_passenger(id), _visits[id])
		if (q["lane"] as Array).is_empty() and q["serving"] == 0:
			_queues.erase(counter_id)
	deadlines_stale = false


## Rebuilds the layout when an edit made it stale.
func refresh() -> void:
	if not _layout_dirty:
		return
	layout.rebuild(_sim.grid, _sim.layout)
	_airside_rooms.clear()
	_layout_dirty = false


## Finishes orders that are ready and starts the next at each counter.
func step_counters() -> void:
	var counters: Array = _queues.keys()
	counters.sort()
	for counter_id in counters:
		var q: Dictionary = _queues[counter_id]
		if q["serving"] != 0:
			var served := _sim.get_passenger(q["serving"])
			var visit: CafeVisit = _visits[served.id]
			if _sim.tick >= visit.service_end:
				q["serving"] = 0
				(q["lane"] as Array).erase(served.id)
				_serve(served, visit)
		if q["serving"] != 0 or (q["lane"] as Array).is_empty() or not _open(counter_id):
			continue
		var cells: Array = layout.counter(q["room"], counter_id).get("lane", [])
		var front := _sim.get_passenger(q["lane"][0])
		if cells.is_empty() or front.stage != Passenger.Stage.CAFE_QUEUE:
			continue
		if front.at != cells[0] or front.is_moving():
			continue
		q["serving"] = front.id
		var ordering: CafeVisit = _visits[front.id]
		ordering.service_end = _sim.tick + _order_ticks(counter_id, ordering.venue)
		_set_stage.call(front, Passenger.Stage.CAFE_ORDER)


## One tick of a guest in a cafe stage.
func step(p: Passenger) -> void:
	var visit: CafeVisit = _visits.get(p.id)
	if visit == null:
		push_error("CafeSim: passenger %d is in a cafe stage with no visit" % p.id)
		_set_stage.call(p, Passenger.Stage.TO_GATE if p.cleared else Passenger.Stage.TO_SECURITY)
		return
	var stage := p.stage
	if stage != Passenger.Stage.CAFE_STANDING_UP:
		# A landside guest's deadline was forecast at the last tick's boundary
		# (refresh_live_deadlines()).
		if _sim.tick >= visit.deadline:
			_leave_early(p, visit)
			return
	match stage:
		Passenger.Stage.CAFE_WALK, Passenger.Stage.CAFE_QUEUE:
			_queue_step(p, visit)
		Passenger.Stage.CAFE_TO_SEAT:
			_seat_step(p, visit)
		Passenger.Stage.CAFE_SITTING_DOWN:
			if _sim.tick - p.stage_tick >= sit_ticks(p, visit.piece):
				var dwell := ServiceTypes.find_def(visit.venue).dwell_ticks
				_set_stage.call(p, Passenger.Stage.CAFE_SEATED)
				if visit.relocation != null:
					# Back at its table after a move: only the dwell it still
					# owes, as if it had sat down that much earlier.
					p.stage_tick = _sim.tick - (dwell - visit.relocation.left)
					visit.relocation = null
				visit.dwell_end = p.stage_tick + dwell
		Passenger.Stage.CAFE_SEATED:
			if _sim.tick >= visit.dwell_end:
				if should_linger(p, visit, _sim.tick) and not _should_yield_seat(p, visit):
					# Keep dwell_end == stage_tick + dwell_ticks while lingering so
					# CafeSnapshot validation and table relocations stay unchanged.
					var dwell := ServiceTypes.find_def(visit.venue).dwell_ticks
					visit.dwell_end = _sim.tick + 1
					p.stage_tick = visit.dwell_end - dwell
				else:
					visit.outcome = CafeVisit.Outcome.COMPLETE
					_stand(p, visit)
		Passenger.Stage.CAFE_STANDING_UP:
			if _sim.tick - p.stage_tick >= up_ticks(p, visit.piece) + turn_back_hold(p, visit):
				if visit.relocation != null and visit.relocation.returns():
					_head_to_seat(p, visit)
				else:
					_end(p, visit)


## A guest who got up from a gate seat for the cafe sets off for its queue.
func depart(p: Passenger) -> void:
	var visit: CafeVisit = _visits[p.id]
	var route := _route(p, _slot_cell(p, visit))
	if _sim.tick >= visit.deadline or route.is_empty():
		_abandon(p, visit)
		return
	_walk(p, route)


## Drops the visit of a passenger who made or missed the flight.
func cleanup(p: Passenger) -> void:
	var visit: CafeVisit = _visits.get(p.id)
	if visit == null:
		return
	if visit.served and visit.outcome == CafeVisit.Outcome.NONE:
		visit.outcome = CafeVisit.Outcome.SHORT
	_settle(p, visit)
	_remove(visit)


## Where a guest sitting down, seated or standing up at a cafe seat stands.
func seat_position(p: Passenger) -> Vector3:
	var visit: CafeVisit = _visits.get(p.id)
	if visit == null or visit.seat.is_empty():
		var at := p.grid_position()
		return _sim.grid.origin + Vector3(at.x, 0.0, at.y)
	var approach := _sim.grid.cell_to_world(visit.seat["approach"])
	var root := BuildObjectDef.seat_root_world(_sim.grid, visit.seat)
	match p.stage:
		Passenger.Stage.CAFE_SITTING_DOWN:
			# At the approach cell through a roller guest's step-in hold.
			var spent := _sim.tick - p.stage_tick - step_in_hold(p, visit.piece)
			return _shuffle_at(
				visit, approach, root, clampf(spent / float(SHUFFLE_TICKS), 0.0, 1.0)
			)
		Passenger.Stage.CAFE_STANDING_UP:
			var left := up_ticks(p, visit.piece) - (_sim.tick - p.stage_tick)
			# At the approach cell through a booth roller guest's pick-up there.
			if step_in_hold(p, visit.piece) > 0:
				left -= ParkRecovery.UP_HOLD_TICKS
			# Out along the path early at a STEP_IN_PATH piece (STAND_UP_LEAD_TICKS).
			if not visit.has_meta(TURNED_BACK):
				left -= stand_up_lead(p, visit.piece)
			# Turned back mid sit-down: it holds the step it had made through
			# the roller's pick-up, then steps back from there (Relocation.reached).
			if visit.has_meta(TURNED_BACK) and visit.relocation != null:
				left = mini(left, visit.relocation.reached)
			return _shuffle_at(visit, approach, root, clampf(left / float(SHUFFLE_TICKS), 0.0, 1.0))
	return root


## How far the shuffle of `p` bends off the straight line from its approach
## cell to its seat root at `fraction` of the path's length: zero but at a
## STEP_IN_PATH piece. A roller guest there takes the path in the sim after its
## step-in hold (step_in_hold()), so no view ease adds it.
## Only the tests read it, to sample the path's shape; the sim draws the path
## through _shuffle_at().
func shuffle_bend(p: Passenger, fraction: float) -> Vector3:
	var visit: CafeVisit = _visits.get(p.id)
	if visit == null or visit.seat.is_empty():
		return Vector3.ZERO
	var approach := _sim.grid.cell_to_world(visit.seat["approach"])
	var root := BuildObjectDef.seat_root_world(_sim.grid, visit.seat)
	var points := _shuffle_path(visit, approach, root)
	return _along(points, fraction * _length(points)) - approach.lerp(root, fraction)


## The spot `share` of the shuffle's time from the approach cell to the seat
## root: the straight line at an even pace, or at a STEP_IN_PATH piece its bent
## path, leaving the approach cell at walking pace and slowing to a stop on the
## seat (a cubic in time). Fast enough in its middle that the body is past the
## booth's end panel by about tick 9 of the sit-down, when the sit_down clip
## takes the hips back.
func _shuffle_at(visit: CafeVisit, approach: Vector3, root: Vector3, share: float) -> Vector3:
	var points := _shuffle_path(visit, approach, root)
	if points.size() == 2:
		return approach.lerp(root, share)
	var whole := _length(points)
	var walk := PassengerSim.WALK_MM / 1000.0 * SHUFFLE_TICKS
	var t := share
	var along := (t * t * t - 2.0 * t * t + t) * walk + (3.0 * t * t - 2.0 * t * t * t) * whole
	return _along(points, clampf(along, 0.0, whole))


## The shuffle's spots in the world, from the approach cell to the seat root.
func _shuffle_path(visit: CafeVisit, approach: Vector3, root: Vector3) -> Array[Vector3]:
	var points: Array[Vector3] = [approach]
	var def := StringName(visit.piece.get("def", &""))
	if STEP_IN_PATH.has(def):
		var facing: Vector2i = visit.seat["facing"]
		var ahead := Vector3(facing.x, 0.0, facing.y)
		var across := approach - root
		across -= ahead * across.dot(ahead)
		across = across.normalized()
		for spot: Vector2 in STEP_IN_PATH[def]:
			points.append(root + ahead * spot.x + across * spot.y)
	points.append(root)
	return points


static func _length(points: Array[Vector3]) -> float:
	var whole := 0.0
	for i in range(1, points.size()):
		whole += points[i - 1].distance_to(points[i])
	return whole


## The spot `along` metres down the path `points`.
static func _along(points: Array[Vector3], along: float) -> Vector3:
	for i in range(1, points.size()):
		var leg := points[i - 1].distance_to(points[i])
		if along <= leg and leg > 0.0:
			return points[i - 1].lerp(points[i], along / leg)
		along -= leg
	return points[-1]


## The grid direction a seated guest faces, or zero with no seat.
func seat_facing(p: Passenger) -> Vector2i:
	var visit: CafeVisit = _visits.get(p.id)
	if visit == null or visit.seat.is_empty():
		return Vector2i.ZERO
	return visit.seat["facing"]


## The queues for a save, in counter id order.
func queue_records() -> Array:
	var out := []
	var counters: Array = _queues.keys()
	counters.sort()
	for counter_id in counters:
		var q: Dictionary = _queues[counter_id]
		(
			out
			. append(
				{
					"counter": counter_id,
					"room": q["room"],
					"lane": (q["lane"] as Array).duplicate(),
					"serving": q["serving"],
				}
			)
		)
	return out


## Installs visits and queues a CafeSnapshot.load() checked; rederive() then
## rebuilds the seats and the layout.
func restore(state: Dictionary) -> void:
	_visits = state["visits"]
	_queues = state["queues"]
	deadlines_stale = state["deadlines_stale"]


## The grid direction from a queuing or ordering guest to its counter, or
## zero for anyone else.
func counter_facing(p: Passenger) -> Vector2i:
	var visit: CafeVisit = _visits.get(p.id)
	if visit == null or not p.stage in [Passenger.Stage.CAFE_QUEUE, Passenger.Stage.CAFE_ORDER]:
		return Vector2i.ZERO
	var counter := _sim.grid.get_object(visit.counter)
	if counter.is_empty():
		return Vector2i.ZERO
	return -TerminalLayout.front_of(counter["facing"])


## Rebuilds what is derived from the visits after a load.
func rederive() -> void:
	_layout_dirty = true
	refresh()
	_seats.clear()
	for id in visit_ids():
		var visit: CafeVisit = _visits[id]
		if not visit.seat_key.is_empty():
			_seats[visit.seat_key] = id
		var moving := visit.relocation != null and visit.relocation.exiting
		if moving:
			# Still getting up at the seat's old spot: its geometry is the saved one.
			visit.seat = Relocation.seat_at(visit.relocation.source, visit.seat_key)
			visit.piece = visit.relocation.source
		else:
			visit.seat = layout.seat(visit.room, visit.seat_key)
			visit.piece = Relocation.placement(_sim.grid, int(visit.seat.get("object_id", 0)))
		var venue_id := layout.venue_of(visit.room, visit.counter)
		if venue_id != &"":
			visit.venue = venue_id
		elif moving:
			# Its room is often not ready while the guest gets up (the walls stay
			# behind), so the type comes from the room itself.
			visit.venue = _sim.grid.get_room(visit.room).get("type", visit.venue)
		elif visit.room == 0:
			var obj := _sim.grid.get_object(visit.counter)
			var svc := (
				ServiceTypes.by_piece(StringName(obj.get("def", &"")))
				if not obj.is_empty()
				else null
			)
			if svc != null:
				visit.venue = svc.id


## Tick until which a seated guest at a sit-down food/drink venue lingers past
## minimum dwell: boarding opening or LINGER_SAFETY_TICKS before visit.deadline.
## Returns 0 for non-lingering visits (walk-on stalls, landside, arrivals).
static func linger_end(p: Passenger, visit: CafeVisit) -> int:
	if visit == null or visit.walk_on():
		return 0
	if visit.resume_stage != Passenger.Stage.TO_GATE or not p.is_departing():
		return 0
	if p.boarding_tick <= 0:
		return 0
	return mini(p.boarding_tick, visit.deadline - LINGER_SAFETY_TICKS)


## Whether a seated guest at a sit-down food/drink venue should linger past its
## minimum dwell rather than returning to a gate seat.
static func should_linger(p: Passenger, visit: CafeVisit, tick: int) -> bool:
	return tick < linger_end(p, visit)


## The visits `p` could start, nearest cafe by path first, ties to the lower
## room id: one per cafe whose soonest counter has room in its queue and which
## has a free seat reachable from that counter. With `reach_mm` above 0, only
## cafes whose order spot is that near, by octile distance and then by path.
## Airside kill-time browsers prefer sit-down venues (bars/restaurants first,
## then cafes) ahead of walk-on stalls. Empty when there is none.
func _plans(p: Passenger, reach_mm := 0, browsing := false) -> Array[Dictionary]:
	var prefer_sit_down := browsing and p.cleared and p.is_departing()
	var found: Array[Dictionary] = []
	for cafe in layout.cafes:
		var counter := _soonest_counter(cafe)
		if counter.is_empty():
			continue
		var lane: Array = counter["lane"]
		if reach_mm > 0 and Passenger.octile_mm(p.at, lane[0]) > reach_mm:
			continue
		var venue_def := ServiceTypes.find_def(cafe["type"])
		var walk_on := venue_def.walk_on
		# A walk-on guest reserves no seat: the plan carries an empty one.
		var seat := {} if walk_on else _free_seat(cafe, lane[0])
		if seat.is_empty() and not walk_on:
			continue
		var target: Vector2i = lane[queue_of(counter["id"]).size()]
		var mm := _sim.routes.visit_mm(p, target)
		if mm >= JourneyForecast.NEVER_MM:
			continue
		if reach_mm > 0 and mm > reach_mm:
			continue
		var plan := {
			"mm": mm,
			"room": cafe["room"],
			"type": cafe["type"],
			"rank": _browse_venue_rank(venue_def) if prefer_sit_down else 0,
			"counter": counter,
			"seat": seat,
			"target": target,
		}
		plan["legs"] = {
			"pre_ticks": ParkRecovery.stand_up_ticks(p) if p.stage == Passenger.Stage.SEATED else 0,
			"to_queue_mm": mm,
			"order_ticks": _order_eta(cafe["room"], counter["id"]) + QUEUE_LAG_TICKS,
			"to_seat_mm": 0 if walk_on else seat["mm"],
			"sit_ticks": 0 if walk_on else sit_ticks(p, _placement_of(seat)),
			"up_ticks": 0 if walk_on else up_ticks(p, _placement_of(seat)),
			"dwell_ticks": venue_def.dwell_ticks,
			"leave_cell": lane[0] if walk_on else seat["approach"],
			"resume_stage": _resume_stage(p),
			"walk_on": walk_on,
		}
		found.append(plan)
	found.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			if a["rank"] != b["rank"]:
				return a["rank"] < b["rank"]
			if a["mm"] != b["mm"]:
				return a["mm"] < b["mm"]
			if a["room"] != b["room"]:
				return a["room"] < b["room"]
			return a["counter"]["id"] < b["counter"]["id"]
	)
	return found


static func _browse_venue_rank(venue_def: ServiceDef) -> int:
	if venue_def.walk_on:
		return 2
	if venue_def.id == &"bar" or venue_def.id == &"restaurant":
		return 0
	return 1


## The placement (Relocation.placement()) of the table piece `seat` is at.
func _placement_of(seat: Dictionary) -> Dictionary:
	return Relocation.placement(_sim.grid, int(seat.get("object_id", 0)))


## The open counter with room in its queue that would serve a newcomer
## soonest, ties to the lower id; empty when every queue is full or closed.
func _soonest_counter(cafe: Dictionary) -> Dictionary:
	var best := {}
	var best_eta := 0
	for counter in cafe["counters"]:
		if not _open(counter["id"]):
			continue
		if queue_of(counter["id"]).size() >= (counter["lane"] as Array).size():
			continue
		var eta := _order_eta(cafe["room"], counter["id"])
		if best.is_empty() or eta < best_eta:
			best = counter
			best_eta = eta
	return best


## Ticks until a newcomer joining a counter's queue now has its order: the
## order in progress, the guests ahead and its own, each taking the order
## time of the counter's room type scaled by its server's training level.
func _order_eta(room_id: int, counter_id: int) -> int:
	var each := _order_ticks(counter_id, layout.venue_of(room_id, counter_id))
	var left := 0
	var ahead := queue_of(counter_id).size()
	var serving := serving_at(counter_id)
	if serving != 0:
		left = maxi(0, (_visits[serving] as CafeVisit).service_end - _sim.tick)
		ahead -= 1
	return left + ahead * each + each


func _order_ticks(counter_id: int, venue: StringName) -> int:
	var base := ServiceTypes.find_def(venue).order_ticks
	if _sim.staff == null:
		return base
	var staff_id := _sim.staff.staff_at(counter_id)
	var m := _sim.staff.get_member(staff_id) if staff_id != 0 else null
	if m == null:
		return base
	return maxi(1, roundi(float(base) / m.level_speed_factor()))


## The free seat nearest `from` that can be walked to from it, with the walk
## in "mm"; empty when none of the nearest SEAT_TRIES can. A free stool at a
## counter comes before any table seat, however near (decision bar-guests-
## sit-at-the-bar-counter-stools-first-then-at-table).
func _free_seat(cafe: Dictionary, from: Vector2i) -> Dictionary:
	var free: Array = []
	for seat in cafe["seats"]:
		if not _seats.has(seat["key"]):
			var rank := 0 if seat["at_counter"] else 1
			free.append([rank, Passenger.octile_mm(from, seat["approach"]), free.size(), seat])
	free.sort()
	for i in mini(free.size(), SEAT_TRIES):
		var seat: Dictionary = free[i][3]
		var mm := _sim.routes.walk_mm(from, seat["approach"])
		if mm >= JourneyForecast.NEVER_MM:
			continue
		var out := seat.duplicate()
		out["mm"] = mm
		return out
	return {}


## The shortest way from where `p` stands to `target` (VisitRoute.plan()).
func _route(p: Passenger, target: Vector2i) -> Dictionary:
	return VisitRoute.plan(_sim.grid, p, target)


## The tick `p` would reach the plane door after the planned visit. A walk-on
## visit ends at the counter with the order: no walk to a seat, no sitting
## down, no dwell and no standing up (CafeForecast.visit_arrival() is the
## seated visit's).
func _visit_arrival(p: Passenger, legs: Dictionary) -> int:
	if not legs["walk_on"]:
		return CafeForecast.visit_arrival(_sim, p, legs)
	var duration := (
		int(legs["pre_ticks"])
		+ JourneyForecast.walk_ticks(legs["to_queue_mm"])
		+ int(legs["order_ticks"])
	)
	return VisitForecast.arrival(_sim, p, duration, legs["leave_cell"], 0, legs["resume_stage"])


## The cell a guest sets off from when it leaves the visit: its seat's approach
## cell, or for a walk-on guest the counter's order spot. NO_CELL with neither.
func _leave_cell(p: Passenger, visit: CafeVisit) -> Vector2i:
	if not visit.walk_on():
		return visit.seat.get("approach", Passenger.NO_CELL)
	var lane: Array = layout.counter(visit.room, visit.counter).get("lane", [])
	return lane[0] if not lane.is_empty() else p.at


## Ticks a guest takes to set off from the leave cell: standing up from a
## seat (up_ticks()), nothing for a walk-on guest.
func _leave_delay(p: Passenger, visit: CafeVisit) -> int:
	return 0 if visit.walk_on() else up_ticks(p, visit.piece) + turn_back_hold(p, visit)


## The ticks a turn-back's stand-up of `p` (its `visit`) runs past up_ticks():
## TURN_BACK_HOLD_TICKS for a booth roller guest turned back in its step-in
## hold (a turn-back that had made no step onto the seat), 0 otherwise. Read
## from the saved turn-back (CafeSnapshot "turned_back", the relocation's
## reached), so a load gives the same stand-up.
static func turn_back_hold(p: Passenger, visit: CafeVisit) -> int:
	var moving := visit.relocation
	if moving == null or not moving.exiting or not visit.has_meta(TURNED_BACK):
		return 0
	if moving.reached != 0 or step_in_hold(p, moving.source) <= 0:
		return 0
	return TURN_BACK_HOLD_TICKS


## The ticks `p` stands at the approach cell at the start of its sit-down at a
## seat of `piece` (a Relocation.placement()): STEP_IN_HOLD_TICKS with a roller
## at a STEP_IN_PATH piece, 0 otherwise.
static func step_in_hold(p: Passenger, piece: Dictionary) -> int:
	if not STEP_IN_PATH.has(StringName(piece.get("def", &""))):
		return 0
	return STEP_IN_HOLD_TICKS if ParkRecovery.has_roller(p) else 0


## The ticks before the end of a stand-up from a seat of `piece` (a
## Relocation.placement()) by which `p` is out at the approach cell:
## STAND_UP_LEAD_TICKS at a STEP_IN_PATH piece, with a roller or not, 0
## otherwise.
static func stand_up_lead(_p: Passenger, piece: Dictionary) -> int:
	return STAND_UP_LEAD_TICKS if STEP_IN_PATH.has(StringName(piece.get("def", &""))) else 0


## How many ticks the sit-down (CAFE_SITTING_DOWN) of `p` at a seat of `piece`
## lasts: the step-in hold, then SIT_DOWN_TICKS.
static func sit_ticks(p: Passenger, piece: Dictionary) -> int:
	return step_in_hold(p, piece) + PassengerSim.SIT_DOWN_TICKS


## The step-in hold (step_in_hold()) of `p`'s sit-down now: 0 unless it is
## sitting down at a cafe seat.
func hold_now(p: Passenger) -> int:
	var visit: CafeVisit = _visits.get(p.id)
	if visit == null or p.stage != Passenger.Stage.CAFE_SITTING_DOWN:
		return 0
	return step_in_hold(p, visit.piece)


## How many ticks the stand-up from a cafe seat (CAFE_STANDING_UP) of `p`
## lasts, to the tick it sets off from the seat's approach cell. A guest with no
## roller stands up over STAND_UP_TICKS, shuffling out to the approach cell
## over the last SHUFFLE_TICKS of it. A guest with a roller stands up fully
## where it sat, stands there ParkRecovery.UP_HOLD_TICKS more while the roller
## is taken off the floor into the pull, and only then shuffles out (decision
## standing-up-with-a-roller-stand-up-then-pick-up-then-walk, board 2c659e42).
## Its floor bag lies in the body's frame (SecurityLooks.floor_spot()), so a
## shuffle before the pick-up would slide it along the floor with the body.
## At a seat of a STEP_IN_PATH `piece` (a booth) the roller lies fixed at the
## approach cell where it was set down (RollerPark.chair_front()), so the guest
## stands up and steps out as one with no roller does, then picks it up there
## over UP_HOLD_TICKS (board 5dc41129). The sim, the cafe forecast and the view
## (seat_position()) all read it here.
static func up_ticks(p: Passenger, piece := {}) -> int:
	if not ParkRecovery.has_roller(p):
		return PassengerSim.STAND_UP_TICKS
	if step_in_hold(p, piece) > 0:
		return PassengerSim.STAND_UP_TICKS + ParkRecovery.UP_HOLD_TICKS
	return PassengerSim.STAND_UP_TICKS + ParkRecovery.UP_HOLD_TICKS + SHUFFLE_TICKS


## The world spot of the root of `p`'s seat; its grid position with no seat.
func seat_root(p: Passenger) -> Vector3:
	var visit: CafeVisit = _visits.get(p.id)
	if visit == null or visit.seat.is_empty():
		return _sim.grid.origin + Vector3(p.grid_position().x, 0.0, p.grid_position().y)
	return BuildObjectDef.seat_root_world(_sim.grid, visit.seat)


## Whether `p` is a guest with a roller at a booth seat (step_in_hold()), whose
## roller lies fixed at the seat's approach cell while it sits; false with no
## visit.
func booth_roller(p: Passenger) -> bool:
	var visit: CafeVisit = _visits.get(p.id)
	return visit != null and not visit.seat.is_empty() and step_in_hold(p, visit.piece) > 0


## The deadline of a visit under way, forecast again with the queues and
## The deadline of every landside visit under way, forecast again at the
## tick's boundary, after every passenger has stepped (decision hold-line-
## rebuild-the-security-line-follows-where-people-sta): the rest of a landside
## journey runs through the scanners, whose queues can fill between beats, so
## it is forecast every tick, against one state. Its guest checks it on the
## next tick.
func refresh_live_deadlines() -> void:
	var ids: Array = _visits.keys()
	ids.sort()
	for id: int in ids:
		var visit: CafeVisit = _visits[id]
		var p := _sim.get_passenger(id)
		if p == null or visit.resume_stage != Passenger.Stage.TO_SECURITY:
			continue
		if p.stage != Passenger.Stage.CAFE_STANDING_UP:
			visit.deadline = _live_deadline(p, visit)


## stations as they are now (VisitForecast.live_deadline()); the visit's own
## when it has no cell to leave from.
func _live_deadline(p: Passenger, visit: CafeVisit) -> int:
	var cell := _leave_cell(p, visit)
	if cell == Passenger.NO_CELL:
		return visit.deadline
	return VisitForecast.live_deadline(_sim, p, cell, _leave_delay(p, visit), visit.resume_stage)


func _may_start(p: Passenger) -> bool:
	return (
		_sim.tick >= p.cafe_cooldown
		and START_STAGES.has(p.stage)
		and StageKinds.visit_facility(_sim, p) == StageKinds.Facility.NONE
	)


func _near_reach_mm(p: Passenger) -> int:
	if p.is_arriving():
		return ARRIVAL_BROWSE_REACH_MM
	return NEAR_AIRSIDE_BROWSE_REACH_MM if p.cleared else BROWSE_REACH_MM


func _reach_mm(p: Passenger) -> int:
	if p.is_arriving():
		return ARRIVAL_BROWSE_REACH_MM
	return AIRSIDE_BROWSE_REACH_MM if p.cleared else BROWSE_REACH_MM


func _browse_reach_mm(p: Passenger) -> int:
	return _reach_mm(p) if _is_gate_browser(p) else _near_reach_mm(p)


func _should_yield_seat(p: Passenger, visit: CafeVisit) -> bool:
	refresh()
	var cafe := _cafe_by_room(visit.room)
	if cafe.is_empty() or _has_free_seat(cafe):
		return false
	for other_id: int in _visits:
		if other_id == p.id:
			continue
		var ov: CafeVisit = _visits[other_id]
		if ov.room != visit.room or ov.walk_on():
			continue
		var op := _sim.get_passenger(other_id)
		if op == null:
			continue
		if (
			op.stage == Passenger.Stage.CAFE_STANDING_UP
			and (ov.relocation == null or not ov.relocation.returns())
		):
			return false
		if (
			op.stage == Passenger.Stage.CAFE_SEATED
			and should_linger(op, ov, _sim.tick)
			and (
				_sim.tick >= ov.dwell_end
				and (
					op.stage_tick < p.stage_tick or (op.stage_tick == p.stage_tick and op.id < p.id)
				)
			)
		):
			return false
	return _room_under_pressure(cafe, visit.seat)


func _cafe_by_room(room_id: int) -> Dictionary:
	for cafe in layout.cafes:
		if int(cafe["room"]) == room_id:
			return cafe
	return {}


func _has_free_seat(cafe: Dictionary) -> bool:
	for seat in cafe["seats"]:
		if not _seats.has(seat["key"]):
			return true
	return false


func _is_room_airside(room_id: int) -> bool:
	if room_id <= 0:
		return false
	if not _airside_rooms.has(room_id):
		var room := _sim.grid.get_room(room_id)
		var rect: Rect2i = room.get("rect", Rect2i())
		_airside_rooms[room_id] = GridPathing.is_airside_area(_sim.grid, rect)
	return bool(_airside_rooms[room_id])


func _room_under_pressure(cafe: Dictionary, vacated_seat: Dictionary) -> bool:
	var room_id: int = cafe["room"]
	for id: int in _visits:
		var v: CafeVisit = _visits[id]
		if (
			v.room == room_id
			and not v.walk_on()
			and not v.served
			and _seats.get(v.seat_key, 0) != v.passenger
		):
			return true
	if _sim.tick % PassengerSim.BEAT_TICKS != 0:
		return false
	var counter := _soonest_counter(cafe)
	if counter.is_empty():
		return false
	var airside := _is_room_airside(room_id)
	var venue_def := ServiceTypes.find_def(cafe["type"])
	for id: int in _sim.passenger_ids():
		var q := _sim.get_passenger(id)
		if q != null and _passenger_wants_room(q, cafe, vacated_seat, counter, venue_def, airside):
			return true
	return false


func _passenger_wants_room(
	q: Passenger,
	cafe: Dictionary,
	vacated_seat: Dictionary,
	counter: Dictionary,
	venue_def: ServiceDef,
	airside: bool
) -> bool:
	if (
		not START_STAGES.has(q.stage)
		or StageKinds.visit_facility(_sim, q) != StageKinds.Facility.NONE
		or q.cafe_cooldown > _sim.tick + BROWSE_RETRY_TICKS
		or (airside and not q.cleared)
		or (
			q.is_departing()
			and (
				q.late
				or (q.boarding_tick > 0 and _sim.tick + venue_def.dwell_ticks >= q.boarding_tick)
			)
		)
		or (q.is_arriving() and (q.walking_outside() or q.arrival_stops >= q.arrival_stop_cap))
	):
		return false
	var hungry := q.hunger >= HUNGRY_AT
	var reach := 0 if hungry else _candidate_browse_reach(q)
	if reach < 0:
		return false
	var lane: Array = counter["lane"]
	if reach > 0 and Passenger.octile_mm(q.at, lane[0]) > reach:
		return false
	var route := _route(q, lane[queue_of(counter["id"]).size()])
	if route.is_empty() or (reach > 0 and int(route["mm"]) > reach):
		return false
	var seat: Dictionary = vacated_seat if not vacated_seat.is_empty() else cafe["seats"][0]
	var piece := _placement_of(seat)
	var legs := {
		"pre_ticks": ParkRecovery.stand_up_ticks(q) if q.stage == Passenger.Stage.SEATED else 0,
		"to_queue_mm": int(route["mm"]),
		"order_ticks": _order_ticks(counter["id"], cafe["type"]) + QUEUE_LAG_TICKS,
		"to_seat_mm": 0,
		"sit_ticks": sit_ticks(q, piece),
		"up_ticks": up_ticks(q, piece),
		"dwell_ticks": venue_def.dwell_ticks,
		"leave_cell": seat["approach"],
		"resume_stage": _resume_stage(q),
		"walk_on": false,
	}
	var arrival := CafeForecast.visit_arrival(_sim, q, legs)
	if not hungry:
		arrival += BROWSE_SPARE_TICKS
	return CafeForecast.admits(_sim, q, arrival)


func _candidate_browse_reach(q: Passenger) -> int:
	var walking := (
		q.is_moving()
		and (
			q.stage
			in [
				Passenger.Stage.TO_SECURITY,
				Passenger.Stage.TO_GATE,
				Passenger.Stage.TO_ROAD_EXIT,
			]
		)
	)
	var at_gate := q.stage in [Passenger.Stage.SEATED, Passenger.Stage.STANDING]
	if (not walking and not at_gate) or (not walking and not _is_gate_browser(q)):
		return -1
	return _browse_reach_mm(q)


func _browse_percent() -> int:
	return RAIN_GATE_BROWSE_PERCENT if is_raining() else GATE_BROWSE_PERCENT


func _is_gate_browser(p: Passenger) -> bool:
	return WishTable._mix(p.id ^ 0x43414645) % 100 < _browse_percent()


## Whether some open counter's order spot is within `reach` of `p`, by octile
## distance (the cheap first test; _plans() checks the path).
func _passing_cafe(p: Passenger, reach := -1) -> bool:
	refresh()
	var limit := _reach_mm(p) if reach < 0 else reach
	for cafe in layout.cafes:
		for counter in cafe["counters"]:
			if _open(counter["id"]) and Passenger.octile_mm(p.at, counter["lane"][0]) <= limit:
				return true
	return false


## Whether a shop server serves at the counter (StaffSim.is_open()); never
## without a StaffSim, as at a desk.
func _open(counter_id: int) -> bool:
	return _sim.staff != null and _sim.staff.is_open(counter_id)


func _resume_stage(p: Passenger) -> Passenger.Stage:
	if p.is_arriving():
		return Passenger.Stage.TO_ROAD_EXIT
	if p.stage == Passenger.Stage.TO_SECURITY:
		return Passenger.Stage.TO_SECURITY
	return Passenger.Stage.TO_GATE


func _commit(p: Passenger, plan: Dictionary) -> void:
	var seat: Dictionary = plan["seat"]
	var counter_id: int = plan["counter"]["id"]
	var visit := CafeVisit.new()
	visit.passenger = p.id
	visit.room = plan["room"]
	visit.venue = plan["type"]
	visit.counter = counter_id
	visit.seat_key = seat.get("key", "")
	visit.seat = layout.seat(visit.room, visit.seat_key)
	visit.piece = Relocation.placement(_sim.grid, int(visit.seat.get("object_id", 0)))
	visit.resume_stage = _resume_stage(p)
	visit.deadline = VisitForecast.deadline(
		_sim, p, _leave_cell(p, visit), _leave_delay(p, visit), visit.resume_stage
	)
	_visits[p.id] = visit
	if not visit.seat_key.is_empty():
		_seats[visit.seat_key] = p.id
	if not _queues.has(counter_id):
		_queues[counter_id] = {"room": visit.room, "lane": [], "serving": 0}
	(_queues[counter_id]["lane"] as Array).append(p.id)
	p.late = false
	p.stuck = Passenger.Stuck.NONE
	match p.stage:
		Passenger.Stage.TO_SECURITY:
			_leave_station.call(p)
		Passenger.Stage.SEATED:
			# Up from the gate seat first; PassengerSim calls depart() after.
			_set_stage.call(p, Passenger.Stage.STANDING_UP)
			return
		_:
			_release_gate_seat.call(p)
	_walk(p, plan["route"])


func _walk(p: Passenger, route: Dictionary) -> void:
	VisitRoute.start(p, route)
	_set_stage.call(p, Passenger.Stage.CAFE_WALK)


## The lane cell of the guest's place in its counter's queue.
func _slot_cell(p: Passenger, visit: CafeVisit) -> Vector2i:
	var lane: Array = layout.counter(visit.room, visit.counter).get("lane", [])
	if lane.is_empty():
		return p.at
	var index := queue_of(visit.counter).find(p.id)
	return lane[clampi(index, 0, lane.size() - 1)]


func _queue_step(p: Passenger, visit: CafeVisit) -> void:
	if p.is_moving():
		return
	var target := _slot_cell(p, visit)
	if p.at == target:
		if p.stage == Passenger.Stage.CAFE_WALK:
			_set_stage.call(p, Passenger.Stage.CAFE_QUEUE)
		return
	var path := _sim.grid.find_path(p.at, target)
	if path.is_empty():
		_abandon(p, visit)
		return
	p.set_path(path)


func _serve(p: Passenger, visit: CafeVisit) -> void:
	if visit.walk_on():
		# The counters step before the guest's own deadline check, and this
		# ends the visit on the spot: so the deadline (forecast at the last
		# tick's boundary for a landside guest) is enforced here, and a guest
		# past it gives up unpaid.
		if visit.resume_stage != Passenger.Stage.TO_SECURITY:
			visit.deadline = _live_deadline(p, visit)
		if _sim.tick >= visit.deadline:
			_abandon(p, visit)
			return
		# Paid at the counter: the guest goes on from it, with no seat to walk
		# to and no sit or stand phase.
		visit.served = true
		visit.outcome = CafeVisit.Outcome.COMPLETE
		_end(p, visit)
		return
	visit.served = true
	var path := _sim.grid.find_path(p.at, visit.seat.get("approach", p.at))
	if visit.seat.is_empty() or path.is_empty():
		visit.outcome = CafeVisit.Outcome.SHORT
		_end(p, visit)
		return
	p.set_path(path)
	_set_stage.call(p, Passenger.Stage.CAFE_TO_SEAT)


func _seat_step(p: Passenger, visit: CafeVisit) -> void:
	if p.is_moving():
		return
	var approach: Vector2i = visit.seat["approach"]
	if p.at == approach:
		p.clear_path()
		_set_stage.call(p, Passenger.Stage.CAFE_SITTING_DOWN)
		return
	var path := _sim.grid.find_path(p.at, approach)
	if path.is_empty():
		visit.outcome = CafeVisit.Outcome.SHORT
		_end(p, visit)
		return
	p.set_path(path)


## A guest whose table the grid now holds at another placement (Relocation):
## one sitting down turns back and gets up, one seated gets up with the dwell
## it still owes, one already getting up just finishes, all at the old seat and
## with nothing settled; a served guest walking to its seat is admitted again
## (_head_to_seat()). True when reconcile must leave the visit alone: held at
## its old seat, or ended. A guest still queuing or ordering just takes the
## table's new spot, as after any edit.
func _relocates(p: Passenger, visit: CafeVisit) -> bool:
	if visit.relocation != null and visit.relocation.exiting:
		# A table gone from the room meanwhile: it only finishes getting up.
		var table := int(visit.seat.get("object_id", 0))
		var def_id := StringName(visit.relocation.source["def"])
		visit.relocation.drop_return_unless(_sim.grid, table, def_id, visit.room)
		return true
	var live := Relocation.placement(_sim.grid, int(visit.seat.get("object_id", 0)))
	if not Relocation.moved(visit.piece, live):
		return false
	if p.stage == Passenger.Stage.CAFE_TO_SEAT:
		_head_to_seat(p, visit)
		return true
	if not SEAT_STAGES.has(p.stage):
		return false
	var owed := ServiceTypes.find_def(visit.venue).dwell_ticks
	if visit.relocation != null:
		owed = visit.relocation.left
	match p.stage:
		Passenger.Stage.CAFE_SITTING_DOWN:
			# Turned back partway: getting up takes as long as sitting down took,
			# none of it for a step-in hold at the approach cell.
			var spent := _sim.tick - p.stage_tick - step_in_hold(p, visit.piece)
			spent = clampi(spent, 0, PassengerSim.SIT_DOWN_TICKS)
			# The step onto the seat it had made, which the stand-up reverses
			# (seat_position()).
			var reached := clampi(spent, 0, SHUFFLE_TICKS)
			visit.relocation = Relocation.leaving(visit.piece, owed, reached)
			_set_stage.call(p, Passenger.Stage.CAFE_STANDING_UP)
			p.stage_tick = _sim.tick - (PassengerSim.STAND_UP_TICKS - spent)
			visit.set_meta(TURNED_BACK, true)
			# Its way on from the old seat now takes the turn-back's stand-up
			# (turn_back_hold()), as the common path refreshes it after an edit.
			if deadlines_stale:
				visit.deadline = _live_deadline(p, visit)
		Passenger.Stage.CAFE_SEATED:
			owed = maxi(visit.dwell_end - _sim.tick, 1)
			visit.relocation = Relocation.leaving(visit.piece, owed)
			visit.remove_meta(TURNED_BACK)
			_set_stage.call(p, Passenger.Stage.CAFE_STANDING_UP)
		_:
			# Already up and paid: it only finishes getting up where it sat.
			visit.relocation = Relocation.leaving(visit.piece, -1)
	return true


## A served guest whose table moved heads for its seat at the new spot, when
## the rest of the visit still fits before its flight: the walk there, sitting
## down, the dwell it still owes, getting up and the way on (VisitForecast).
## Otherwise, or with no seat it can reach, it gives up unpaid (ruling
## moving-a-room-with-its-furniture-is-free-and-keeps-paid-pric, point 4).
func _head_to_seat(p: Passenger, visit: CafeVisit) -> void:
	refresh()
	var owed := ServiceTypes.find_def(visit.venue).dwell_ticks
	if visit.relocation != null:
		visit.relocation.exiting = false
		owed = visit.relocation.left
	var seat := layout.seat(visit.room, visit.seat_key)
	var route := {}
	if not seat.is_empty():
		route = _route(p, seat["approach"])
		if route.is_empty() and p.at == seat["approach"] and not p.is_moving():
			route = {"path": [p.at], "keep": 0, "from": p.at, "mm": 0}
	if route.is_empty():
		_abandon(p, visit)
		return
	var piece := Relocation.placement(_sim.grid, int(seat["object_id"]))
	var ticks := JourneyForecast.walk_ticks(route["mm"]) + sit_ticks(p, piece) + owed
	# Up from the old seat, the walk starts on the next tick (no double step).
	if p.stage == Passenger.Stage.CAFE_STANDING_UP:
		ticks += 1
	# The guest must start to get up before its deadline: on the deadline tick
	# itself step() sends it off early, short-paid, instead of finishing.
	ticks += 1
	var arrival := VisitForecast.arrival(
		_sim, p, ticks, seat["approach"], up_ticks(p, piece), visit.resume_stage
	)
	if not VisitForecast.admits(_sim, p, arrival):
		_abandon(p, visit)
		return
	visit.seat = seat
	visit.piece = piece
	visit.deadline = _live_deadline(p, visit)
	if p.stage == Passenger.Stage.CAFE_STANDING_UP:
		# This tick took the last step off the old seat: the walk starts on the
		# next (_seat_step()), so no tick moves it by two steps at once.
		p.clear_path()
	else:
		VisitRoute.start(p, route)
	if p.stage != Passenger.Stage.CAFE_TO_SEAT:
		_set_stage.call(p, Passenger.Stage.CAFE_TO_SEAT)


## The deadline passed or the cafe, counter or seat went away. A guest not yet
## served gives up; a served one leaves early, standing up first if it sits.
func _leave_early(p: Passenger, visit: CafeVisit) -> void:
	if p.stage == Passenger.Stage.STANDING_UP:
		# Still getting up from a gate seat: drop the visit, the gate takes over.
		_remove(visit)
		return
	if not visit.served:
		_abandon(p, visit)
		return
	visit.outcome = CafeVisit.Outcome.SHORT
	match p.stage:
		Passenger.Stage.CAFE_SITTING_DOWN, Passenger.Stage.CAFE_SEATED:
			_stand(p, visit)
		Passenger.Stage.CAFE_STANDING_UP:
			pass
		_:
			_end(p, visit)


## A served guest gets up: the visit is paid for as it does.
func _stand(p: Passenger, visit: CafeVisit) -> void:
	_settle(p, visit)
	visit.remove_meta(TURNED_BACK)
	_set_stage.call(p, Passenger.Stage.CAFE_STANDING_UP)


## The visit is over: the guest goes on with its journey.
func _end(p: Passenger, visit: CafeVisit) -> void:
	_settle(p, visit)
	_remove(visit)
	_resume(p, visit)


## Pays for a served visit once: the amount goes into the wallet, the visit
## is marked settled, the guest's hunger and mood change, and then `paid` is
## emitted. A visit with no outcome (not served) pays nothing. Without a
## wallet, or when the wallet refuses, nothing is settled and an error says so.
func _settle(p: Passenger, visit: CafeVisit) -> void:
	if visit.settled or visit.outcome == CafeVisit.Outcome.NONE:
		return
	var venue := ServiceTypes.find_def(visit.venue)
	var base := venue.base_spend
	var airside := visit.resume_stage == Passenger.Stage.TO_GATE
	var amount := spend(base, p.mood, airside, visit.outcome)
	if visit.room > 0 and _sim.grid != null:
		var level := int(RoomPrestige.evaluate_room(_sim.grid, visit.room)["level"])
		amount = RoomPrestige.apply_spend_bonus(amount, level)
	if _sim.boredom.prize.boosts(p):
		amount = PrizeCar.boosted(amount)
	if _sim.wallet == null:
		push_error("CafeSim: no wallet to pay passenger %d's %d into" % [p.id, amount])
		return
	if not _sim.wallet.credit(amount, Wallet.Category.SHOP):
		push_error("CafeSim: the wallet refused passenger %d's %d" % [p.id, amount])
		return
	visit.amount = amount
	visit.settled = true
	p.hunger = 0
	var facility := visit.room if visit.room > 0 else visit.counter
	if visit.outcome == CafeVisit.Outcome.COMPLETE:
		p.mood = mini(p.mood + venue.mood_bonus, PassengerSim.MOOD_MAX)
		PassengerThoughts.record(p, PassengerThoughts.Kind.MEAL, _sim.tick, p.at, facility)
	# A settled visit is one real use of its seat (MessSim). If the guest can
	# carry litter to a nearby bin with safe flight margin, skip floor litter here.
	var litter := not MessSim.SPILL_VENUES.has(visit.venue)
	var spot := _leave_cell(p, visit)
	var delay := 0 if visit.walk_on() else _leave_delay(p, visit)
	var detoured := (
		litter and not BinDetour.plan_from(_sim, p, spot, visit.resume_stage, delay).is_empty()
	)
	_sim.messes.cafe_used(visit, detoured)
	paid.emit(p.id, visit.room, amount)


## Gives up before being served: no charge and nothing changes for the guest
## but the thought of food given up.
func _abandon(p: Passenger, visit: CafeVisit) -> void:
	var facility := visit.room if visit.room > 0 else visit.counter
	PassengerThoughts.record(p, PassengerThoughts.Kind.FOOD_GIVEN_UP, _sim.tick, p.at, facility)
	_remove(visit)
	_resume(p, visit)


func _resume(p: Passenger, visit: CafeVisit) -> void:
	p.cafe_cooldown = _sim.tick + BROWSE_COOLDOWN_TICKS
	p.station = 0
	p.stuck = Passenger.Stuck.NONE
	p.clear_path()
	_set_stage.call(p, visit.resume_stage)
	if visit.settled and not MessSim.SPILL_VENUES.has(visit.venue):
		BinDetour.try_start(_sim, p)


func _remove(visit: CafeVisit) -> void:
	_visits.erase(visit.passenger)
	if _seats.get(visit.seat_key, 0) == visit.passenger:
		_seats.erase(visit.seat_key)
	if _queues.has(visit.counter):
		var q: Dictionary = _queues[visit.counter]
		(q["lane"] as Array).erase(visit.passenger)
		if q["serving"] == visit.passenger:
			q["serving"] = 0


func _on_edit_applied(_edit: BuildEdit, _result: BuildResult) -> void:
	_layout_dirty = true
	deadlines_stale = true
