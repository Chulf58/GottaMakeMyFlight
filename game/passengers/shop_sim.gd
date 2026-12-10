# gdlint:disable = max-public-methods
# ShopSim is the kiosk visit API: NeedsPolicy asks it whether a visit is
# wanted and viable before one starts, and the sim, the views and the save
# each read it, so it has more than 20 public methods.
class_name ShopSim
extends RefCounted
## Kiosk visits, owned by PassengerSim and stepped inside its tick (decision
## boredom-and-shops-design-boredom-need-while-waiting-kiosk-sh, point 2). A
## kiosk's browse slots (ShopLayout) are its use slots, with no queue and no
## checkout: a visit reserves its slot when it is committed, so a passenger
## still walking there holds it. A visit is committed only when VisitForecast
## admits the whole of it on real routes. The passenger walks to the slot,
## browses there facing the display for BROWSE_TICKS and its journey goes on
## where it left off: TO_SECURITY landside, TO_GATE airside. A passenger
## seated at a gate stands up first.
##
## A kiosk is open only while a shop server is on duty at one of its counters
## (ShopCounters.room_open(); ruling store-mechanics-draw-a-room-then-furnish-
## it-required-pieces, point 3); a closed kiosk gets no visit. When it closes,
## a passenger still walking there (or getting up for it) gives up, unpaid; one
## already browsing finishes and pays, as a service under way ends first.
##
## Two things start a visit, both through NeedsPolicy: boredom at or over
## BoredomSim.BORED_AT (wants_relief(), retrying after RETRY_TICKS when no slot
## is free or there is no time), and spare time (wants_browse()): a passenger
## walking past a kiosk within its reach, airside further, with SPARE_TICKS
## more to spare than the visit needs, who tries again after
## BROWSE_COOLDOWN_TICKS. Every visit ends with that cooldown too.
##
## Every shop type runs on this pipeline (RoomTypes.RoomType.shop: the kiosk,
## the pharmacy, duty free, fashion, the exchange and the ATM); what differs per
## type is its data: the browse piece and its slots (ShopLayout), the counter or
## till that opens it (ShopCounters.COUNTER_ROOMS; an ATM needs none), its base
## spend and whether a visit relieves boredom (RoomType.relieves_boredom). A
## bored passenger plans only a shop that relieves it, so the exchange and the
## ATM get spare-time browsers only. "Kiosk" below stands for any of them.
##
## A passenger may have a shopping wish for one shop type (WishTable; ruling
## store-variety-passengers-have-a-shopping-wish-weighted-by-arrival-type-
## unmet-settles-for-less, decision shopping-wish-technical-design-id-hash-
## wish-admissible-wished-slot-then-fallback). A bored wisher plans the
## nearest free slot of its wished type whose whole visit the forecast admits,
## and with none, the nearest admitted slot of any other shop that relieves
## boredom: a fallback visit. Admission is asked of each slot in turn, so a
## wished shop it has no time for never stops a fallback it has time for. A
## passenger with no wish, and a spare-time browser, plan as before: the
## nearest free slot, then the forecast of that one.
##
## A browse piece that moves with its room (Relocation) does not move its
## visitor: one browsing at it leaves where it stands, with nothing settled and
## the stay it still owes (a lounge or nap pod sitter stands up, a shower user
## steps out: ActivityPoses.exit_ticks(), or a sit-down or step-in still under
## way turned back from where it had got to: turn_back_ticks(); a kiosk
## browser just turns away),
## then is admitted again and walks to the piece at its new spot to stay the
## time owed, or goes on unpaid when it no longer fits. One already at the end
## of its stay finishes and settles at the old spot. A walker whose piece moved
## is admitted again the same way. ActivityPoses reads the placement the visit
## last saw (ShopVisit.piece), not the live grid.
##
## Money is settled once, when the browse finishes: spend() of the base spend
## of the visited room's type, nudged by mood, with the airside bonus, credited to
## PassengerSim.wallet as Wallet.Category.SHOP; then boredom is reset (unless
## the type does not relieve it), the type's mood_bonus is added (an activity
## or rest room's; capped at PassengerSim.MOOD_MAX) and `paid` is emitted. A
## free type (base spend 0) credits nothing and emits nothing. A fallback visit pays
## FALLBACK_SHARE of spend() of the lower of the visited and the wished base
## spend, so settling for a dearer shop never earns more than the wished one,
## and costs the passenger FALLBACK_MOOD mood. A browse that does not finish
## (its deadline passed, its slot or kiosk gone) pays nothing and leaves
## boredom and mood as they were.
##
## Every phase checks the visit's deadline: the last tick the passenger can
## leave the slot and still reach the plane door VisitForecast.MARGIN_TICKS
## before the doors close. A browse that completes on that tick settles; one
## that would complete after it ends unpaid. It is worked out again after any grid edit, once a
## second on the passenger's beat, and every tick for a landside visit.
##
## Visits and slots are handled in id and key order with integer quantities
## only, so a save loaded at a tick boundary plays on exactly. Who owns which
## visit and slot, the choice of slot and the reconcile walk are
## FacilitySlots', shared with ToiletSim; the browse, its outcome and the
## money are here.

## After the money is in the wallet, for the '+$' pop over the kiosk.
signal paid(passenger_id: int, room_id: int, amount: int)

## Ticks spent browsing at the slot, when the room's type sets no dwell of its
## own (browse_ticks()).
const BROWSE_TICKS := 120
## The tick between the end of the walk and the first tick of the browse: the
## walk step sees the passenger standing at the slot only on the tick after it
## arrived.
const ARRIVE_TICKS := 1
## A bored passenger who could not start a visit tries again after this long.
const RETRY_TICKS := 100
## A refused spare-time browse tries again after this long so passing a full or
## landside kiosk does not block later airside or boredom visits.
const BROWSE_RETRY_TICKS := 120
## After a visit, no visit is considered for this long.
const BROWSE_COOLDOWN_TICKS := 1050
## Spare-time browsing: how near a browse slot a walking or gate-waiting
## passenger must pass, by octile distance first and then by path; airside and
## arriving passengers browse more.
const BROWSE_REACH_MM := 7000
const NEAR_AIRSIDE_BROWSE_REACH_MM := 8000
const AIRSIDE_BROWSE_REACH_MM := 30000
const ARRIVAL_BROWSE_REACH_MM := 15000
## A spare-time browser drops in only with this much spare beyond the margin.
const SPARE_TICKS := 80
## Share of airside passengers willing to detour past near-door reach or leave
## a gate seat for a spare-time shop browse.
const GATE_BROWSE_PERCENT := 24
## The share of the spend a fallback visit pays, and the mood it costs, once,
## when it settles. Tuning values.
const FALLBACK_SHARE := 0.5
const FALLBACK_MOOD := 3
## The phases that check the deadline: all of them.
const CHECKED_STAGES: Array[Passenger.Stage] = [
	Passenger.Stage.SHOP_WALK,
	Passenger.Stage.SHOP_BROWSE,
]

var layout := ShopLayout.new()
## Set by any grid edit: every visit's deadline is worked out again on the
## next tick. Saved as it is, so a loaded game does the same.
var deadlines_stale: bool:
	get:
		return _core.deadlines_stale
	set(value):
		_core.deadlines_stale = value
## How a passenger's shopping wish is found: called with a Passenger, it
## returns a WishTable.CANDIDATES type or WishTable.NONE. Unset, WishTable.of()
## decides; a test sets it to pin a wish.
var wishes := Callable()

var _sim: PassengerSim
var _set_stage: Callable
var _leave_station: Callable
var _release_gate_seat: Callable
## The visits (passenger id -> ShopVisit) and slot holders, keyed by slot key.
var _core := FacilitySlots.new()


## Wires the sim's own stage, station and gate-seat helpers in, so a stage
## change still emits PassengerSim.stage_changed.
func bind(
	sim: PassengerSim, set_stage: Callable, leave_station: Callable, release_gate_seat: Callable
) -> void:
	_sim = sim
	_set_stage = set_stage
	_leave_station = leave_station
	_release_gate_seat = release_gate_seat
	_core.bind(sim, layout)


## What a finished browse pays, in whole money: `base` nudged by mood with the
## airside bonus, as a full cafe visit is (CafeSim.spend()).
static func spend(base: int, mood: int, airside: bool) -> int:
	return CafeSim.spend(base, mood, airside, CafeVisit.Outcome.COMPLETE)


## Ticks a visit to a service of `type` stays at its slot: the type's dwell_ticks
## (an activity or rest service's stay) when it has one, else BROWSE_TICKS.
static func browse_ticks(type: ServiceDef) -> int:
	return type.dwell_ticks if type.dwell_ticks > 0 else BROWSE_TICKS


## Ticks the stay of `visit` in a service of `type` lasts from the start of its
## browse stage: browse_ticks(), or, once the visitor is back at a piece that
## moved (Relocation), the stay still owed. While it leaves the old spot the
## stage clock is set so that the whole browse_ticks() ends with the exit.
static func stay_ticks(visit: ShopVisit, type: ServiceDef) -> int:
	var moving := visit.relocation
	if moving != null and not moving.exiting and moving.returns():
		return moving.left
	return browse_ticks(type)


func visit_of(passenger_id: int) -> ShopVisit:
	return _core.visit_of(passenger_id)


func visit_ids() -> Array[int]:
	return _core.ids()


## The passenger holding a slot, walkers included, or 0.
func slot_holder(key: String) -> int:
	return _core.holder(key)


## Whether `p` is bored and may start a visit now.
func wants_relief(p: Passenger) -> bool:
	return BoredomSim.is_bored(p) and _may_start(p)


## Whether `p`, not bored, is walking past or waiting at the gate near a kiosk
## within its browse reach and may start a visit now. Near-door passers-by may
## always drop in; extended-reach detours and gate waiters only do so for the
## spontaneous GATE_BROWSE_PERCENT cohort.
func wants_browse(p: Passenger) -> bool:
	if BoredomSim.is_bored(p) or PassengerSim.is_annoyed(p) or not _may_start(p):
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
	if walking and _passing_shop(p, _near_reach_mm(p)):
		return true
	return _is_gate_browser(p) and _passing_shop(p, _reach_mm(p))


## The visit `p` would start now, without starting it: {"slot", "route",
## "fallback"} for the free slot nearest by path (within its reach when
## `browsing`; of a shop that relieves boredom when not) when the forecast
## admits the whole visit, with SPARE_TICKS more when browsing; else empty.
## When not browsing and `p` has a wish, the nearest admitted slot of the
## wished type, else the nearest admitted slot of another type, a fallback.
## Changes nothing but the derived layout.
func plan_visit(p: Passenger, browsing := false) -> Dictionary:
	if not CafeSim.START_STAGES.has(p.stage):
		return {}
	if StageKinds.visit_facility(_sim, p) != StageKinds.Facility.NONE:
		return {}
	if browsing and PassengerSim.is_annoyed(p):
		return {}
	refresh()
	var wish := WishTable.NONE if browsing else wish_of(p)
	if wish == WishTable.NONE:
		var keep := Callable() if browsing else _relieving
		var plan := _plan(p, _reach_mm(p) if browsing else 0, keep)
		if plan.is_empty() or not _admits(p, plan["slot"], plan["route"], browsing):
			return {}
		plan["fallback"] = false
		return plan
	return _plan_wished(p, wish)


## The plan of a passenger with shopping wish `wish`: the nearest admitted slot
## of the wished type, else of another shop that relieves boredom (a fallback),
## else of an activity or rest room, which is no substitute for a shop and so
## no fallback: with no shop to go to, a wisher takes the nearest one it has
## time for, as a passenger with no wish does. Empty when none fits.
func _plan_wished(p: Passenger, wish: StringName) -> Dictionary:
	var admit := func(slot: Dictionary, route: Dictionary) -> bool:
		return _admits(p, slot, route, false)
	var wished := func(type: ServiceDef) -> bool: return type.relieves_boredom and type.id == wish
	var plan := _plan(p, 0, wished, admit)
	if not plan.is_empty():
		plan["fallback"] = false
		return plan
	var other := func(type: ServiceDef) -> bool:
		return type.relieves_boredom and not type.activity and type.id != wish
	plan = _plan(p, 0, other, admit)
	if not plan.is_empty():
		plan["fallback"] = true
		return plan
	var activity := func(type: ServiceDef) -> bool: return type.activity
	plan = _plan(p, 0, activity, admit)
	if not plan.is_empty():
		plan["fallback"] = false
	return plan


## Starts the visit a plan_visit() returned on this tick.
func commit_visit(p: Passenger, plan: Dictionary) -> void:
	var slot: Dictionary = plan["slot"]
	var visit := ShopVisit.new()
	visit.passenger = p.id
	visit.room = slot["room"]
	visit.display = slot["display"]
	visit.index = slot["index"]
	visit.slot = slot
	visit.piece = Relocation.placement(_sim.grid, visit.display)
	visit.resume_stage = _resume_stage(p)
	visit.fallback = plan["fallback"]
	visit.deadline = VisitForecast.deadline(_sim, p, slot["approach"], 0, visit.resume_stage)
	_core.reserve(visit)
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


## A wanted visit could not start: `p` carries on and tries again after
## RETRY_TICKS, or BROWSE_RETRY_TICKS after a refused spare-time browse.
func refuse(p: Passenger, browsing := false) -> void:
	p.shop_cooldown = _sim.tick + (BROWSE_RETRY_TICKS if browsing else RETRY_TICKS)


## Once a simulated second per passenger: a visit under way has its deadline
## forecast again (landside visits at every tick's boundary instead, via
## refresh_live_deadlines()). Boredom itself is BoredomSim's.
func beat(p: Passenger) -> void:
	var visit := visit_of(p.id)
	if (
		visit != null
		and visit.resume_stage != Passenger.Stage.TO_SECURITY
		and (CHECKED_STAGES.has(p.stage) or p.stage == Passenger.Stage.STANDING_UP)
	):
		visit.deadline = _live_deadline(p, visit)


## Rebuilds the layout after an edit and brings visits in line with it: a
## visit whose slot is gone ends unpaid, and every deadline is forecast again.
## Called at the start of every tick, before anyone steps.
func reconcile() -> void:
	_core.reconcile(_keep, _live_deadline)


## Rebuilds the layout when an edit made it stale.
func refresh() -> void:
	_core.refresh()


## One tick of a passenger in a kiosk stage.
func step(p: Passenger) -> void:
	var visit := visit_of(p.id)
	if visit == null:
		push_error("ShopSim: passenger %d is in a kiosk stage with no visit" % p.id)
		_set_stage.call(p, Passenger.Stage.TO_GATE if p.cleared else Passenger.Stage.TO_SECURITY)
		return
	# A landside visit's deadline was forecast at the last tick's boundary
	# (refresh_live_deadlines()).
	# A browse that completes on the deadline tick itself still settles: the
	# deadline is the last tick the passenger may leave the slot.
	var browsed := (
		p.stage == Passenger.Stage.SHOP_BROWSE
		and _sim.tick - p.stage_tick >= stay_ticks(visit, _visit_type(visit))
	)
	if visit.relocation != null and visit.relocation.exiting and visit.relocation.returns():
		# Leaving a piece that moved, the stay still owed: no deadline cuts the
		# exit short; when it ends the visit is admitted again.
		if browsed:
			_head_to_piece(p, visit)
		return
	if browsed and _sim.tick <= visit.deadline:
		_settle(p, visit)
		_end(p, visit, true)
		return
	if _sim.tick >= visit.deadline:
		_end(p, visit)
		return
	if p.stage == Passenger.Stage.SHOP_WALK:
		_walk_step(p, visit)


## A passenger who got up from a gate seat for the kiosk sets off for it.
func depart(p: Passenger) -> void:
	var visit := visit_of(p.id)
	var route := VisitRoute.plan(_sim.grid, p, visit.slot.get("approach", p.at))
	if _sim.tick >= visit.deadline or visit.slot.is_empty() or route.is_empty():
		_end(p, visit)
		return
	_walk(p, route)


## Drops the visit of a passenger who made or missed the flight.
func cleanup(p: Passenger) -> void:
	var visit := visit_of(p.id)
	if visit != null:
		_core.release(visit)


## The grid direction a browsing passenger faces (towards the display), or
## zero otherwise.
func browse_facing(p: Passenger) -> Vector2i:
	var visit := visit_of(p.id)
	if visit == null or visit.slot.is_empty() or p.stage != Passenger.Stage.SHOP_BROWSE:
		return Vector2i.ZERO
	return visit.slot["facing"]


## The service definition `passenger_id` is visiting, or null.
func visit_type(passenger_id: int) -> ServiceDef:
	var visit := visit_of(passenger_id)
	return _visit_type(visit) if visit != null else null


## The name of the shop type `passenger_id` is visiting in running text
## ("kiosk", "pharmacy", "ATM": each word lower-cased unless it is all
## capitals), or empty with no visit or when its room/piece is gone.
func store_name(passenger_id: int) -> String:
	var visit := visit_of(passenger_id)
	if visit == null:
		return ""
	var type := _visit_type(visit)
	if type == null:
		return ""
	var words := type.display_name.split(" ")
	for i in words.size():
		if words[i] != words[i].to_upper():
			words[i] = words[i].to_lower()
	return " ".join(words)


## The shopping wish of `p`: a WishTable.CANDIDATES type or WishTable.NONE
## (`wishes`, else WishTable.of()). For the view; it is never saved.
func wish_of(p: Passenger) -> StringName:
	return wishes.call(p) if wishes.is_valid() else WishTable.of(p)


## How the wish of `passenger_id` stands, for the view, from what the planner
## committed (WishTable.State): FULFILLED or SUBSTITUTED while a bored
## passenger's visit is under way (a fallback visit is SUBSTITUTED), WANTED
## while a bored wisher has none or only an activity or rest room (which meets
## boredom but not a shopping wish), and NONE otherwise: no wish, not bored, a
## spare-time browse or no such passenger. A browse starts only when not bored
## and a relief visit only when bored, and no shop stage changes boredom, so
## boredom tells the two apart. Never plans or pathfinds.
func visit_wish_state(passenger_id: int) -> WishTable.State:
	var p := _sim.get_passenger(passenger_id)
	if p == null or not BoredomSim.is_bored(p):
		return WishTable.State.NONE
	var visit := visit_of(passenger_id)
	if visit != null:
		if visit.fallback:
			return WishTable.State.SUBSTITUTED
		var unmet := _visit_type(visit).activity
		if wish_of(p) == WishTable.NONE:
			return WishTable.State.NONE
		return WishTable.State.WANTED if unmet else WishTable.State.FULFILLED
	return WishTable.State.NONE if wish_of(p) == WishTable.NONE else WishTable.State.WANTED


## Installs visits a ShopSnapshot.load() checked; rederive() then rebuilds the
## slot holders and the layout.
func restore(state: Dictionary) -> void:
	_core.restore(state["visits"], state["deadlines_stale"])


## Rebuilds what is derived from the visits after a load.
func rederive() -> void:
	_core.rederive()
	for id in visit_ids():
		var visit := visit_of(id)
		if visit.relocation != null and visit.relocation.exiting:
			# Still leaving the piece's old spot: its geometry is the saved one.
			visit.piece = visit.relocation.source
			visit.slot = ShopLayout.entry_at(visit.display, visit.index, visit.room, visit.piece)
		else:
			visit.slot = layout.slot(visit.display, visit.index)
			visit.piece = Relocation.placement(_sim.grid, visit.display)


func _may_start(p: Passenger) -> bool:
	return (
		_sim.tick >= p.shop_cooldown
		and CafeSim.START_STAGES.has(p.stage)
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


static func _is_gate_browser(p: Passenger) -> bool:
	return WishTable._mix(p.id ^ 0x53484F50) % 100 < GATE_BROWSE_PERCENT


## Whether some free slot is within `reach` of `p`, by octile distance (the
## cheap first test; _plan() checks the path).
func _passing_shop(p: Passenger, reach := -1) -> bool:
	refresh()
	var limit := _reach_mm(p) if reach < 0 else reach
	for shop in layout.shops:
		if not ShopCounters.shop_open(_sim, shop):
			continue
		for slot in shop["slots"]:
			if _core.is_free(slot["key"]) and Passenger.octile_mm(p.at, slot["approach"]) <= limit:
				return true
	return false


## The free slot of an open kiosk nearest `p` by path, with the walk:
## {"slot", "route"} (FacilitySlots.nearest()). Slots at the same octile distance are tried in
## display id and then index order, and on an equal path the one tried first
## wins. Only slots within `reach_mm` by path count when it is above 0, only
## shops whose ServiceDef `keep` accepts when it is set, and only slots `admit`
## accepts (a slot entry and its route) when it is set. Empty when no such
## slot can be reached.
func _plan(p: Passenger, reach_mm := 0, keep := Callable(), admit := Callable()) -> Dictionary:
	var free: Array = []
	for shop in layout.shops:
		if not ShopCounters.shop_open(_sim, shop):
			continue
		if keep.is_valid() and not keep.call(_shop_type(shop)):
			continue
		for slot in shop["slots"]:
			if not _core.is_free(slot["key"]):
				continue
			var octile := Passenger.octile_mm(p.at, slot["approach"])
			if reach_mm > 0 and octile - Passenger.DIAGONAL_MM > reach_mm:
				continue
			free.append([octile, [slot["display"], slot["index"]], slot])
	free.sort()
	var best_slot: Dictionary = {}
	var best_mm := 0
	for item: Array in free:
		if not best_slot.is_empty() and int(item[0]) - Passenger.DIAGONAL_MM > best_mm:
			break
		var entry: Dictionary = item[2]
		var mm := _sim.routes.visit_mm(p, entry["approach"])
		if mm >= JourneyForecast.NEVER_MM or (reach_mm > 0 and mm > reach_mm):
			continue
		if admit.is_valid() and not admit.call(entry, {"mm": mm}):
			continue
		if best_slot.is_empty() or mm < best_mm:
			best_slot = entry
			best_mm = mm
	if best_slot.is_empty():
		return {}
	var route := VisitRoute.plan(_sim.grid, p, best_slot["approach"])
	if route.is_empty():
		return {}
	return {"slot": best_slot, "route": route}


func _shop_type(shop: Dictionary) -> ServiceDef:
	return ServiceTypes.find_def(shop["type"])


func _slot_type(slot: Dictionary) -> ServiceDef:
	var room_id := int(slot.get("room", 0))
	if room_id > 0:
		var room := _sim.grid.get_room(room_id)
		return RoomTypes.get_type(room["type"]) if not room.is_empty() else null
	var obj := _sim.grid.get_object(int(slot.get("display", 0)))
	return ServiceTypes.by_piece(StringName(obj.get("def", &"")))


func _visit_type(visit: ShopVisit) -> ServiceDef:
	if visit.room > 0:
		var room := _sim.grid.get_room(visit.room)
		return RoomTypes.get_type(room["type"]) if not room.is_empty() else null
	var def_id := StringName(visit.piece.get("def", &""))
	if def_id == &"":
		var obj := _sim.grid.get_object(visit.display)
		def_id = StringName(obj.get("def", &""))
	return ServiceTypes.by_piece(def_id)


## Whether a visit to a service of `type` relieves boredom (its type's flag).
static func _relieving(type: ServiceDef) -> bool:
	return type.relieves_boredom


## Whether the forecast admits the whole of a visit to `slot` walking
## `route`, with SPARE_TICKS more when `browsing`.
func _admits(p: Passenger, slot: Dictionary, route: Dictionary, browsing: bool) -> bool:
	var arrival := VisitForecast.arrival(
		_sim,
		p,
		_visit_ticks(p, route["mm"], _slot_type(slot)),
		slot["approach"],
		0,
		_resume_stage(p)
	)
	if browsing:
		arrival += SPARE_TICKS
	return VisitForecast.admits(_sim, p, arrival)


## Ticks from now until a visit to a service of `type`, walking `walk_mm`, leaves
## its slot.
func _visit_ticks(p: Passenger, walk_mm: int, type: ServiceDef) -> int:
	var pre := ParkRecovery.stand_up_ticks(p) if p.stage == Passenger.Stage.SEATED else 0
	return pre + JourneyForecast.walk_ticks(walk_mm) + ARRIVE_TICKS + browse_ticks(type)


## The deadline of every landside visit under way, forecast again at the
## tick's boundary, after every passenger has stepped: the rest of a landside
## journey runs through the scanners, whose queues can fill between beats, so
## it is forecast every tick, against one state. Its visitor checks it on
## the next tick.
func refresh_live_deadlines() -> void:
	for id in _core.ids():
		var visit := visit_of(id)
		var p := _sim.get_passenger(id)
		if p == null or visit.resume_stage != Passenger.Stage.TO_SECURITY:
			continue
		if CHECKED_STAGES.has(p.stage) or p.stage == Passenger.Stage.STANDING_UP:
			visit.deadline = _live_deadline(p, visit)


func _live_deadline(p: Passenger, visit: ShopVisit) -> int:
	if visit.slot.is_empty():
		return visit.deadline
	return VisitForecast.live_deadline(_sim, p, visit.slot["approach"], 0, visit.resume_stage)


func _resume_stage(p: Passenger) -> Passenger.Stage:
	if p.is_arriving():
		return Passenger.Stage.TO_ROAD_EXIT
	if p.stage == Passenger.Stage.TO_SECURITY:
		return Passenger.Stage.TO_SECURITY
	return Passenger.Stage.TO_GATE


func _walk(p: Passenger, route: Dictionary) -> void:
	VisitRoute.start(p, route)
	_set_stage.call(p, Passenger.Stage.SHOP_WALK)


func _walk_step(p: Passenger, visit: ShopVisit) -> void:
	if p.is_moving():
		return
	var approach: Vector2i = visit.slot["approach"]
	if p.at == approach:
		p.clear_path()
		_set_stage.call(p, Passenger.Stage.SHOP_BROWSE)
		return
	var path := _sim.grid.find_path(p.at, approach)
	if path.is_empty():
		_end(p, visit)
		return
	p.set_path(path)


## The browse finished: the money goes into the wallet, then boredom is reset
## (when the room's type relieves it), a fallback visit costs FALLBACK_MOOD
## mood and `paid` is emitted. Without a wallet, or when the wallet refuses,
## nothing is settled and an error says so.
func _settle(p: Passenger, visit: ShopVisit) -> void:
	var airside := visit.resume_stage == Passenger.Stage.TO_GATE
	var type := _visit_type(visit)
	var amount := spend(type.base_spend, p.mood, airside)
	if visit.fallback:
		var wished := RoomTypes.get_type(wish_of(p)).base_spend
		amount = int(spend(mini(type.base_spend, wished), p.mood, airside) * FALLBACK_SHARE)
	if visit.room > 0 and not type.activity and _sim.grid != null:
		var level := int(RoomPrestige.evaluate_room(_sim.grid, visit.room)["level"])
		amount = RoomPrestige.apply_spend_bonus(amount, level)
	# A purchase near a prize car pays more; a fee (activity, exchange, ATM) does not.
	if type.relieves_boredom and not type.activity and _sim.boredom.prize.boosts(p):
		amount = PrizeCar.boosted(amount)
	# A free visit (the play area, the lounge) credits nothing and has no pop.
	if amount > 0:
		if _sim.wallet == null:
			push_error("ShopSim: no wallet to pay passenger %d's %d into" % [p.id, amount])
			return
		if not _sim.wallet.credit(amount, Wallet.Category.SHOP):
			push_error("ShopSim: the wallet refused passenger %d's %d" % [p.id, amount])
			return
	if type.relieves_boredom:
		p.boredom = 0
	p.mood = mini(p.mood + type.mood_bonus, PassengerSim.MOOD_MAX)
	if visit.fallback:
		p.mood = maxi(p.mood - FALLBACK_MOOD, 0)
	# A finished browse is one real use of its slot or room (MessSim). Kiosk
	# visitors with a safe nearby bin detour to toss litter there instead.
	var detoured := (
		type.id == MessSim.KIOSK_TYPE
		and not BinDetour.plan_from(_sim, p, p.at, visit.resume_stage, 0).is_empty()
	)
	_sim.messes.shop_used(visit, type.id, detoured)
	if amount > 0:
		paid.emit(p.id, visit.room, amount)


## FacilitySlots.reconcile()'s check of one visit: its slot entry is brought
## up to date, or the slot or its kiosk is gone, or the kiosk closed before
## the browse began, and the visit ends unpaid (one still getting up from a
## gate seat lets the gate take over).
func _keep(p: Passenger, visit: ShopVisit) -> bool:
	if _relocates(p, visit):
		return visit_of(p.id) == visit
	var slot := layout.slot(visit.display, visit.index)
	var open := (
		ShopCounters.room_open(_sim, visit.room)
		if visit.room > 0
		else ShopCounters.piece_open(_sim, visit.display)
	)
	var closed := p.stage != Passenger.Stage.SHOP_BROWSE and not open
	if slot.is_empty() or int(slot["room"]) != visit.room or closed:
		if p.stage == Passenger.Stage.STANDING_UP:
			_core.release(visit)
		else:
			_end(p, visit)
		return false
	visit.slot = slot
	visit.piece = Relocation.placement(_sim.grid, visit.display)
	return true


## A passenger whose browse piece the grid now holds at another placement
## (Relocation): one at the piece leaves it where it was, with the stay it
## still owes (_start_exit()), and one walking there is admitted again for the
## piece at its new spot (_head_to_piece()). True when reconcile must leave the
## visit alone: held at its old piece, or (for a walker) handled.
func _relocates(p: Passenger, visit: ShopVisit) -> bool:
	if visit.relocation != null and visit.relocation.exiting:
		# The room gone meanwhile ends the visit; otherwise the exit goes on at
		# the old spot, and the return is judged when it ends.
		if visit.room > 0 and _sim.grid.get_room(visit.room).is_empty():
			_end(p, visit)
		return true
	if not Relocation.moved(visit.piece, Relocation.placement(_sim.grid, visit.display)):
		return false
	if visit.room > 0 and _sim.grid.get_room(visit.room).is_empty():
		return false
	match p.stage:
		Passenger.Stage.SHOP_WALK:
			_head_to_piece(p, visit)
			return true
		Passenger.Stage.SHOP_BROWSE:
			_start_exit(p, visit)
			return true
	return false


## A browser at a piece that moved leaves it where it stands. With the stay
## still to go it plays the exit of an ordinary stay's end (ActivityPoses.
## exit_ticks(), none for a kiosk display) and is then admitted again for the
## piece at its new spot; the stage clock is set so that the exit ends with
## the whole browse_ticks(). A visitor still sitting down or stepping in turns
## that back from where it had got to (ActivityPoses.turn_back_ticks()), with
## no step further in first. With the end of the stay already under way it
## finishes and settles there as usual (a final exit).
func _start_exit(p: Passenger, visit: ShopVisit) -> void:
	var type := _visit_type(visit)
	var left := stay_ticks(visit, type) - (_sim.tick - p.stage_tick)
	var exit := ActivityPoses.turn_back_ticks(_sim, p)
	var stepped := ActivityPoses.reach(_sim, p)
	var remaining := left
	if left <= exit:
		visit.relocation = Relocation.leaving(visit.piece, -1, stepped)
	else:
		visit.relocation = Relocation.leaving(visit.piece, left, stepped)
		remaining = exit
	p.stage_tick = _sim.tick + remaining - browse_ticks(type)
	if exit == 0:
		_head_to_piece(p, visit)


## A passenger whose browse piece moved heads for it at the new spot, when the
## rest of the visit still fits before its flight: the walk there and the stay
## it still owes (VisitForecast). Otherwise, or with no slot it can reach or
## its shop closed, it goes on with its journey unpaid (ruling moving-a-room-
## with-its-furniture-is-free-and-keeps-paid-pric, point 4).
func _head_to_piece(p: Passenger, visit: ShopVisit) -> void:
	refresh()
	var type := _visit_type(visit)
	var owed := browse_ticks(type)
	if visit.relocation != null:
		visit.relocation.exiting = false
		owed = visit.relocation.left
	var slot := layout.slot(visit.display, visit.index)
	var route := {}
	# The piece must still be one of the visit's own room (as for a cafe table
	# or a toilet stall): in another room it is another shop's, and the visit
	# was agreed for this one.
	var open := (
		ShopCounters.room_open(_sim, visit.room)
		if visit.room > 0
		else ShopCounters.piece_open(_sim, visit.display)
	)
	var usable := (
		not slot.is_empty()
		and int(slot["room"]) == visit.room
		and Relocation.destination_ok(_sim.grid, visit.display, visit.piece["def"], visit.room)
		and open
	)
	if usable:
		route = VisitRoute.plan(_sim.grid, p, slot["approach"])
		if route.is_empty() and p.at == slot["approach"] and not p.is_moving():
			route = {"path": [p.at], "keep": 0, "from": p.at, "mm": 0}
	if route.is_empty():
		_end(p, visit)
		return
	var ticks := JourneyForecast.walk_ticks(route["mm"]) + ARRIVE_TICKS + owed
	var arrival := VisitForecast.arrival(_sim, p, ticks, slot["approach"], 0, visit.resume_stage)
	if not VisitForecast.admits(_sim, p, arrival):
		_end(p, visit)
		return
	visit.slot = slot
	visit.piece = Relocation.placement(_sim.grid, visit.display)
	visit.deadline = _live_deadline(p, visit)
	VisitRoute.start(p, route)
	if p.stage != Passenger.Stage.SHOP_WALK:
		_set_stage.call(p, Passenger.Stage.SHOP_WALK)


## The visit is over, finished or not: the passenger goes on with its journey.
func _end(p: Passenger, visit: ShopVisit, settled := false) -> void:
	var type := _visit_type(visit) if settled else null
	_core.release(visit)
	p.shop_cooldown = _sim.tick + BROWSE_COOLDOWN_TICKS
	p.station = 0
	p.stuck = Passenger.Stuck.NONE
	p.clear_path()
	_set_stage.call(p, visit.resume_stage)
	if settled and type != null and type.id == MessSim.KIOSK_TYPE:
		BinDetour.try_start(_sim, p)
