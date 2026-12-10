# gdlint:disable = max-file-lines
class_name BaggageSim
extends Node
## Checked bags from the check-in desk along the player's belt to a bag room
## and onto the plane (decisions baggage-rides-a-player-built-belt-from-check-
## in-to-a-bag-roo and baggage-bag-sim-design-route-field-belt-capacity-
## cutoff).
##
## Every passenger checks one bag when PassengerSim emits checked_in. The bag
## waits at its desk until the belt cell the desk's outlet points into is
## free and has a route, then rides the route field (BagRoutes) one cell at a
## time at BELT_MM per tick, and is IN_ROOM when it reaches the centre of a
## belt end in a ready bag room. A belt cell holds one bag. On the flight's
## cutoff tick (doors close minus LOAD_LEAD_TICKS) a bag in the room is
## loaded and every other bag of the flight is missed; a bag reaching the
## room on the cutoff tick itself is loaded. A bag checked in on or after
## the cutoff is missed at once. A missed bag's cause is LATE (still at the
## desk waiting for space, or riding), NO_BELT (its desk has no belt), NO_ROUTE
## (no way from where it is to a bag room) or LOST (the belt under it or its
## bag room's end was taken away; settled at once). bag_settled fires once
## per bag. The rating and the airline fee (Baggage B4) read bag_settled or
## results; this node changes neither.
##
## Tick order, fixed: reconcile (only after a build edit: rebuild the field
## from the grid as it stands then and bring every bag in line with it),
## transfers (computed from the state the tick started with), moves, then
## settle the flights whose cutoff has come, retire old settled bags and drop
## the results of flights FlightSim no longer lists. A bag is made in the
## check_in() call itself and first moves on the next tick, whichever of the
## two sims ticks first.
##
## Transfers: a bag at a cell centre wants the next cell of the field, and
## the head of each desk's queue (its lowest bag id) wants the desk's entry
## cell. A wanted cell that no bag owns or stands on at the start of the tick
## goes to the bag that has waited longest (wait_tick), then the lower id.
## A bag that gets a cell owns it at once, 1000 mm from its centre (500 from
## a desk); the cell it left stays taken while the bag's body is on it.
##
## Reconcile (final-grid semantics: a belt taken away and laid again before
## the next tick changes nothing): a bag whose body is on a cell that is no
## longer belt is LOST; one still short of its cell's centre whose committed
## belt-to-belt edge no longer joins (the cell behind gone, a wall, a port
## turned away) stops where it is (BLOCKED) and goes on when the edge comes
## back, while the half cell from a desk needs no desk; one at a centre with
## no route is BLOCKED and RIDING again once a route exists; an IN_ROOM bag
## whose end is no longer a root is LOST. AT_DESK bags retry every tick.

## A bag settled as loaded (true) or missed, exactly once.
signal bag_settled(bag_id: int, passenger_id: int, flight_id: String, loaded: bool)
## Inbound baggage claim / loss signals (Arrivals A3).
signal inbound_bag_claimed(bag_id: int, passenger_id: int, flight_id: String)
signal inbound_bag_lost(bag_id: int, passenger_id: int, flight_id: String)
## Automated baggage_cart shuttle lifecycle (board 73fa430a; future Ramp Agent hook eddcd9cd).
signal shuttle_dispatched(shuttle_id: int, flight_id: String, cart_id: int)
signal shuttle_arrived(shuttle_id: int, flight_id: String)
signal shuttle_returned(shuttle_id: int, cart_id: int)
signal shuttle_cancelled(shuttle_id: int, cart_id: int)

## Belt speed in mm per tick: 1 m/s, a tuning value.
const BELT_MM := 50
## The last cart leaves the bag room this many ticks before the doors close.
const LOAD_LEAD_TICKS := 200
## Settled bags are kept this long, then dropped.
const SETTLED_KEEP_TICKS := 200
const CART_DEF: StringName = &"baggage_cart"

@export var clock: SimClock
@export var flights: FlightSim
@export var passengers: PassengerSim
## In a scene the grid comes from BuildMode; tests call bind() instead.
@export var build_mode: BuildMode

## Optional Ramp Agent hook: func(cart_id: int, flight_id: String) -> bool.
## Unset: placed carts dispatch automatically at cutoff.
var shuttle_can_dispatch := Callable()
## Optional Ramp Agent hook: func(shuttle: BaggageShuttle) -> bool.
var shuttle_driver_valid := Callable()
## Optional Ramp Agent hook: func(plan: Dictionary, pickup_world: Vector3, inbound: bool) -> int.
var shuttle_entry_ticks := Callable()

var grid: BuildGrid
var routes: BagRoutes
## True after a build edit until the next tick's reconcile. No save is taken
## while it is set (SaveGame.save_problem()).
var routes_stale := false
var tick := 0
## Flight id -> {"loaded": n, "missed": n, "causes": {cause name: n}}.
## Dropped when FlightSim no longer lists the flight.
var results := {}
## In-memory per-flight missed outbound bag reason counts ("No ramp agent",
## "Belt broken", "Too slow") for FlightResult display without changing saves.
var flight_miss_reasons := {}
var loaded_total := 0
var missed_total := 0
var inbound_claimed_total := 0
var inbound_lost_total := 0

var _wallet: Wallet
var _bound_grid: BuildGrid
var _ready_bag_room := false
var _ready_bag_room_dirty := true
var _shuttle_plan_cache := {}
var _shuttle_plan_cache_grid: BuildGrid
var _shuttle_plan_computations := 0
var _bags: Array[Bag] = []
var _by_id := {}
var _next_id := 1
var _shuttles: Array[BaggageShuttle] = []
var _shuttle_by_id := {}
var _next_shuttle_id := 1


func _ready() -> void:
	if clock == null or flights == null or build_mode == null:
		return
	bind(clock, flights, build_mode.grid, passengers, build_mode.wallet())


## Listens to the clock, the grid's edits and loads, and (when given) the
## passengers' check-ins.
func bind(
	with_clock: SimClock,
	with_flights: FlightSim,
	with_grid: BuildGrid,
	with_passengers: PassengerSim = null,
	with_wallet: Wallet = null,
) -> void:
	clock = with_clock
	flights = with_flights
	grid = with_grid
	_bound_grid = with_grid
	_ready_bag_room_dirty = true
	_shuttle_plan_cache.clear()
	_shuttle_plan_cache_grid = with_grid
	passengers = with_passengers
	_wallet = (
		with_wallet
		if with_wallet != null
		else (build_mode.wallet() if build_mode != null else null)
	)
	tick = clock.tick
	routes = BagRoutes.build(grid)
	clock.ticked.connect(on_tick)
	grid.edit_applied.connect(_on_edit_applied)
	grid.graph_changed.connect(_on_graph_changed)
	if flights != null:
		flights.state_changed.connect(_on_flight_state_changed)
	if passengers != null:
		passengers.checked_in.connect(_on_checked_in)
		if passengers.baggage == null:
			passengers.baggage = self


## Checks passenger `passenger_id`'s bag in at desk `desk_id` now, and returns
## the bag. On or after its flight's cutoff it is missed at once. A passenger
## checks one bag: a second check-in while its first bag is kept pushes an
## error and returns null. While no check-in desk connects via belts to a
## ready bag room, the passenger checks no bag and it returns null with no
## error (decision baggage-loop-completion-connect-gated-penalties-visible-wait).
func check_in(passenger_id: int, flight_id: String, desk_id: int, color_index := -1) -> Bag:
	if not has_connected_bag_room():
		return null
	for kept in _bags:
		if kept.passenger == passenger_id:
			push_error(
				"BaggageSim.check_in: passenger %d already has bag %d" % [passenger_id, kept.id]
			)
			return null
	var bag := Bag.new()
	bag.id = _next_id
	_next_id += 1
	bag.passenger = passenger_id
	bag.flight = flight_id
	bag.desk = desk_id
	bag.color = (
		clampi(color_index, 0, Bag.SUITCASE_COLORS.size() - 1)
		if color_index >= 0
		else Bag.color_for_passenger(passenger_id)
	)
	bag.created_tick = clock.tick
	bag.wait_tick = clock.tick
	bag.cutoff_tick = flights.doors_close_tick(flight_id) - LOAD_LEAD_TICKS
	_bags.append(bag)
	_by_id[bag.id] = bag
	if clock.tick >= bag.cutoff_tick:
		_settle(bag, false, Bag.Cause.LATE, clock.tick)
	return bag


## Whether the grid, as it stands now, holds a bag room that is ready (a belt end
## in it, so it has a root for the route field). Cached on grid edits/loads
## when bound so a save and a load always agree on it.
func has_ready_bag_room() -> bool:
	if grid == null:
		return false
	if grid != _bound_grid:
		return _compute_ready_bag_room()
	if _ready_bag_room_dirty:
		_ready_bag_room = _compute_ready_bag_room()
		_ready_bag_room_dirty = false
	return _ready_bag_room


func _compute_ready_bag_room() -> bool:
	for room_id in grid.room_ids():
		if grid.get_room(room_id)["type"] == BeltShaper.BAG_ROOM:
			if RoomRules.status(grid, room_id).ok:
				return true
	return false


## Number of check-in desks routed to a ready bag room (or to `room_id` when
## nonzero), read from the live grid without mutating `routes` or `routes_stale`.
func connected_desk_count(room_id: int = 0) -> int:
	var field := BagRoutes.build(grid) if routes_stale or routes == null else routes
	return field.connected_desk_count(room_id)


## Whether at least one check-in desk on the grid connects via belts (BagRoutes)
## to a ready bag room's belt end. Read from the live grid without mutating
## `routes` or `routes_stale`, so saves and loads always agree.
func has_connected_bag_room() -> bool:
	return connected_desk_count() > 0


func on_tick(new_tick: int) -> void:
	var hitch_t0 := Time.get_ticks_usec()
	tick = new_tick
	if routes_stale:
		_reconcile()
	_transfer()
	_move()
	_claim_pending_for_active_shuttles()
	_advance_shuttles()
	_preempt_waiting_shuttles()
	BaggageInbound.dispatch_shuttles(self)
	_settle_due()
	_retire_settled()
	_prune_results()
	HitchLog.add_span(HitchLog.Span.BAGGAGE_SIM, Time.get_ticks_usec() - hitch_t0)


func shuttles() -> Array[BaggageShuttle]:
	return _shuttles


func get_shuttle(id: int) -> BaggageShuttle:
	return _shuttle_by_id.get(id)


func active_cart_ids() -> Array[int]:
	var ids: Array[int] = []
	for shuttle in _shuttles:
		ids.append(shuttle.cart_id)
	return ids


## Hook for Tier-2 Ramp Agent staffing (board eddcd9cd) to bind a staff member
## to an active shuttle trip.
func assign_shuttle_driver(
	shuttle_id: int, staff_id: int, entry_ticks := -1, same_room := true
) -> bool:
	var shuttle := get_shuttle(shuttle_id)
	if shuttle == null:
		return false
	shuttle.driver_staff_id = staff_id
	if entry_ticks > 0:
		if shuttle.phase == BaggageShuttle.Phase.TO_BAG_ROOM:
			_shift_to_bag_room_entry(shuttle, entry_ticks)
		elif (
			not shuttle.inbound
			and not same_room
			and (
				shuttle.phase == BaggageShuttle.Phase.TRANSFER_OUT
				or shuttle.phase == BaggageShuttle.Phase.WAIT_BAGS_OUT
			)
		):
			if shuttle.bag_ids.is_empty():
				_reassign_shuttle_to_bag_room(shuttle, entry_ticks)
			else:
				_pause_shuttle_for_driver_arrival(shuttle, entry_ticks)
	return true


func _shift_to_bag_room_entry(shuttle: BaggageShuttle, entry_ticks: int) -> void:
	var new_transfer := tick + maxi(1, entry_ticks)
	if new_transfer <= shuttle.transfer_start_tick:
		return
	var prev_span := maxi(
		BaggageShuttle.TRANSFER_LEG_TICKS, shuttle.start_tick - shuttle.transfer_start_tick
	)
	shuttle.transfer_start_tick = new_transfer
	shuttle.next_load_tick = new_transfer
	if shuttle.inbound:
		_bump_wait_horizon(shuttle, new_transfer)
	elif shuttle.start_tick <= new_transfer:
		_bump_wait_horizon(shuttle, new_transfer + prev_span)


func _reassign_shuttle_to_bag_room(shuttle: BaggageShuttle, entry_ticks: int) -> void:
	if shuttle.inbound or not shuttle.bag_ids.is_empty():
		return
	var combined: Array[int] = []
	for bid in shuttle.carried_bag_ids:
		var bag := get_bag(bid)
		if bag != null and not bag.is_settled():
			bag.shuttle_id = 0
			bag.state = Bag.State.IN_ROOM
			bag.rest_tick = tick
			combined.append(bid)
	shuttle.carried_bag_ids.clear()
	combined.append_array(shuttle.pending_bag_ids)
	shuttle.pending_bag_ids = combined
	if shuttle.pending_bag_ids.is_empty():
		_cancel_shuttle(shuttle)
		return
	var step := maxi(BaggageShuttle.TRANSFER_LEG_TICKS, shuttle.load_step_ticks)
	shuttle.load_step_ticks = step
	shuttle.phase = BaggageShuttle.Phase.TO_BAG_ROOM
	shuttle.load_start_tick = tick
	shuttle.transfer_start_tick = tick + maxi(1, entry_ticks)
	shuttle.next_load_tick = shuttle.transfer_start_tick
	var trips := _trip_count_for_ids(shuttle.pending_bag_ids)
	var min_start := shuttle.transfer_start_tick + maxi(step, (trips * 2 - 1) * step)
	if shuttle.start_tick <= shuttle.transfer_start_tick or shuttle.start_tick < min_start:
		_bump_wait_horizon(shuttle, min_start)


func _pause_shuttle_for_driver_arrival(shuttle: BaggageShuttle, entry_ticks: int) -> void:
	if shuttle.inbound or shuttle.bag_ids.is_empty():
		return
	_release_carried_and_pending_to_room(shuttle)
	shuttle.phase = BaggageShuttle.Phase.WAIT_BAGS_OUT
	shuttle.next_load_tick = tick + maxi(1, entry_ticks)
	var min_start := shuttle.next_load_tick + maxi(1, shuttle.load_step_ticks)
	if shuttle.start_tick < min_start:
		_bump_wait_horizon(shuttle, min_start)


func waiting_for_ramp_carts() -> Array[int]:
	var out: Array[int] = []
	if grid == null or flights == null or not shuttle_can_dispatch.is_valid():
		return out
	var reserved := _pending_shuttle_bags()
	var cutoff_by_flight := {}
	var stage_by_flight := {}
	for bag in _bags:
		if (
			bag.inbound
			or bag.is_settled()
			or bag.shuttle_id != 0
			or reserved.has(bag.id)
			or bag.state != Bag.State.IN_ROOM
		):
			continue
		if tick >= bag.cutoff_tick:
			var list: Array[Bag] = cutoff_by_flight.get(bag.flight, [] as Array[Bag])
			list.append(bag)
			cutoff_by_flight[bag.flight] = list
		else:
			var fstate := flights.state_of(bag.flight)
			if fstate >= 0 and fstate < FlightSim.State.DOORS_CLOSED:
				var list: Array[Bag] = stage_by_flight.get(bag.flight, [] as Array[Bag])
				list.append(bag)
				stage_by_flight[bag.flight] = list
	_collect_waiting_carts(cutoff_by_flight, false, out)
	_collect_waiting_carts(stage_by_flight, true, out)
	BaggageInbound.waiting_for_ramp_carts(self, out)
	return out


func _collect_waiting_carts(by_flight: Dictionary, early_stage: bool, out: Array[int]) -> void:
	var flight_keys := by_flight.keys()
	_sort_flights_by_doors_close(flight_keys)
	for flight_id: String in flight_keys:
		var stand := flights.flight_stand(flight_id)
		if stand.is_empty():
			continue
		var doors_close := flights.doors_close_tick(flight_id)
		var by_cart := {}
		for bag: Bag in by_flight[flight_id]:
			var cart_id := _cart_for_bag(bag)
			if cart_id != 0:
				var list: Array[Bag] = by_cart.get(cart_id, [] as Array[Bag])
				list.append(bag)
				by_cart[cart_id] = list
		var cart_ids := by_cart.keys()
		cart_ids.sort()
		for cart_id: int in cart_ids:
			if out.has(cart_id) or _cart_busy(cart_id):
				continue
			if early_stage and not _early_stage_allowed(cart_id, doors_close):
				continue
			if (
				doors_close >= 0
				and (
					tick + BaggageShuttle.MIN_TRAVEL_TICKS + BaggageShuttle.UNLOAD_TICKS
					>= doors_close
				)
			):
				continue
			if shuttle_can_dispatch.call(cart_id, flight_id):
				continue
			var plan := _shuttle_plan(cart_id, flight_id, stand)
			if not bool(plan.get("ok", false)):
				continue
			var finish_tick := tick + int(plan["travel"]) + BaggageShuttle.UNLOAD_TICKS
			if doors_close >= 0 and finish_tick >= doors_close:
				continue
			out.append(cart_id)


func waiting_for_ramp_reason(staff: StaffSim = null) -> String:
	if waiting_for_ramp_carts().is_empty():
		return "none"
	if staff != null and staff.count(StaffMember.Role.RAMP) == 0:
		return "none_hired"
	return "all_busy"


func get_bag(id: int) -> Bag:
	return _by_id.get(id)


## The kept bag of passenger `passenger_id`, or null: the passenger never
## checked one in, or it was settled long enough ago to be dropped.
func bag_of_passenger(passenger_id: int) -> Bag:
	for bag in _bags:
		if bag.passenger == passenger_id:
			return bag
	return null


func bag_ids() -> Array[int]:
	var ids: Array[int] = []
	for bag in _bags:
		ids.append(bag.id)
	return ids


func bags() -> Array[Bag]:
	return _bags


## The state a bag on a belt must have in `with_routes`: RIDING, BLOCKED (its
## committed belt-to-belt edge no longer joins, or no route from the centre
## it stands on), IN_ROOM (it stands on a root's centre) or MISSED (lost:
## its body is on a cell that is no longer belt). The half cell from a desk
## needs only the belt it leads onto.
static func belt_state(bag: Bag, with_routes: BagRoutes) -> Bag.State:
	var body := bag.physical_cell()
	if not with_routes.is_belt(body):
		return Bag.State.MISSED
	if bag.remain_mm > 0:
		if not bag.from_desk and not with_routes.joined(bag.cell - bag.from_step, bag.from_step):
			return Bag.State.BLOCKED
		return Bag.State.RIDING
	if bag.inbound:
		if with_routes.is_inbound_root(bag.cell):
			return Bag.State.ON_CAROUSEL
		return Bag.State.RIDING if with_routes.has_inbound_route(bag.cell) else Bag.State.BLOCKED
	if with_routes.is_root(bag.cell):
		return Bag.State.IN_ROOM
	return Bag.State.RIDING if with_routes.has_route(bag.cell) else Bag.State.BLOCKED


## Why a bag not in the room misses, judged as things stand.
func miss_cause(bag: Bag) -> Bag.Cause:
	if bag.state == Bag.State.BLOCKED:
		return Bag.Cause.NO_ROUTE
	if bag.state == Bag.State.AT_DESK:
		var entry := routes.entry_of(bag.desk)
		if entry.is_empty():
			return Bag.Cause.NO_BELT
		if not routes.has_route(entry["cell"]):
			return Bag.Cause.NO_ROUTE
	return Bag.Cause.LATE


## JSON-safe state for a save. Reads only. Between a build edit and the next
## tick it pushes an error and returns {}: SaveGame waits for that tick.
func to_snapshot() -> Dictionary:
	if routes_stale:
		push_error("BaggageSim.to_snapshot: a build edit settles on the next tick; save after it")
		return {}
	return BaggageSnapshot.save(self, _next_id, _next_shuttle_id)


## Restores a to_snapshot() dictionary, including one that went through JSON,
## against the grid as it is now (SaveGame installs the grid first). Pushes
## an error and returns false, changing nothing, when it is refused.
func from_snapshot(data: Dictionary) -> bool:
	var loaded := BaggageSnapshot.load(data)
	var problem: String = loaded.get("error", "")
	var built := BagRoutes.build(grid)
	if problem == "":
		problem = BaggageSnapshot.grid_problem(loaded["bags"], built, loaded["shuttles"])
	if problem != "":
		push_error("BaggageSim.from_snapshot: %s" % problem)
		return false
	tick = loaded["tick"]
	_next_id = loaded["next_id"]
	_next_shuttle_id = loaded["next_shuttle_id"]
	results = loaded["results"]
	flight_miss_reasons.clear()
	loaded_total = loaded["loaded_total"]
	missed_total = loaded["missed_total"]
	inbound_claimed_total = loaded["inbound_claimed_total"]
	inbound_lost_total = loaded["inbound_lost_total"]
	_bags = loaded["bags"]
	_by_id.clear()
	for bag in _bags:
		_by_id[bag.id] = bag
	_shuttles = loaded["shuttles"]
	_shuttle_by_id.clear()
	for shuttle in _shuttles:
		_shuttle_by_id[shuttle.id] = shuttle
	routes = built
	routes_stale = false
	_ready_bag_room_dirty = true
	_shuttle_plan_cache.clear()
	_shuttle_plan_cache_grid = grid
	return true


func _on_checked_in(passenger_id: int, desk_id: int) -> void:
	if not Bag.passenger_checks_bag(passenger_id):
		return
	var p := passengers.get_passenger(passenger_id)
	var color_index := p.checked_bag_color if p != null else -1
	check_in(passenger_id, p.flight_id, desk_id, color_index)


func _on_flight_state_changed(flight_id: String, new_state: int) -> void:
	if new_state == FlightSim.State.AT_STAND:
		BaggageInbound.spawn_for_flight(self, flight_id)


func _on_edit_applied(_edit: BuildEdit, _result: BuildResult) -> void:
	routes_stale = true
	_ready_bag_room_dirty = true
	_shuttle_plan_cache.clear()


## A grid load relinks everything without an edit; the next tick (or a
## baggage load right after it) rebuilds the field.
func _on_graph_changed(_cells: Array[Vector2i]) -> void:
	routes_stale = true
	_ready_bag_room_dirty = true
	_shuttle_plan_cache.clear()


func _reconcile() -> void:
	routes = BagRoutes.build(grid)
	routes_stale = false
	var kept_shuttles: Array[BaggageShuttle] = []
	for shuttle in _shuttles:
		var record := grid.get_object(shuttle.cart_id)
		var cart_ok := not record.is_empty() and StringName(record["def"]) == CART_DEF
		var drop_ok := (
			not shuttle.inbound
			or shuttle.phase != BaggageShuttle.Phase.TRANSFER_IN
			or (
				BaggageInbound.drop_cell_for_shuttle(self, shuttle) != Vector2i(-1, -1)
				and routes.has_connected_baggage_claim()
			)
		)
		var door_ok := cart_ok and _reconcile_shuttle_bay_door(shuttle)
		if not cart_ok or not drop_ok or not door_ok:
			_cancel_shuttle(shuttle)
		else:
			kept_shuttles.append(shuttle)
	_shuttles = kept_shuttles
	for bag in _bags:
		if bag.inbound:
			BaggageInbound.reconcile_bag(self, bag)
		elif bag.state == Bag.State.IN_ROOM:
			if bag.shuttle_id == 0 and not routes.is_root(bag.cell):
				_settle(bag, false, Bag.Cause.LOST, tick)
		elif bag.on_belt():
			var state := belt_state(bag, routes)
			if state == Bag.State.MISSED:
				_settle(bag, false, Bag.Cause.LOST, tick)
			elif state == Bag.State.IN_ROOM:
				_rest(bag)
			else:
				bag.state = state
	var final_shuttles: Array[BaggageShuttle] = []
	for shuttle in _shuttles:
		var live_pending: Array[int] = []
		for bag_id in shuttle.pending_bag_ids:
			var bag := get_bag(bag_id)
			if shuttle.inbound:
				if (
					bag != null
					and not bag.is_settled()
					and bag.state == Bag.State.ON_PLANE
					and bag.shuttle_id == shuttle.id
				):
					live_pending.append(bag_id)
			elif (
				bag != null
				and not bag.is_settled()
				and bag.state == Bag.State.IN_ROOM
				and bag.shuttle_id == 0
			):
				live_pending.append(bag_id)
		shuttle.pending_bag_ids = live_pending
		if (
			not shuttle.inbound
			and shuttle.bag_ids.is_empty()
			and shuttle.carried_bag_ids.is_empty()
			and shuttle.pending_bag_ids.is_empty()
		):
			_cancel_shuttle(shuttle)
		else:
			if (
				not shuttle.inbound
				and (
					shuttle.phase == BaggageShuttle.Phase.TO_BAG_ROOM
					or shuttle.phase == BaggageShuttle.Phase.TRANSFER_OUT
				)
				and shuttle.carried_bag_ids.is_empty()
				and shuttle.pending_bag_ids.is_empty()
				and not shuttle.bag_ids.is_empty()
			):
				if (
					_has_valid_driver(shuttle)
					and (_should_depart_outbound(shuttle) or not _shuttle_room_has_root(shuttle))
				):
					_finish_transfer_out_now(shuttle)
				else:
					_enter_wait_bags_out(shuttle)
			elif (
				not shuttle.inbound
				and shuttle.phase == BaggageShuttle.Phase.WAIT_BAGS_OUT
				and _has_valid_driver(shuttle)
				and tick >= shuttle.next_load_tick
				and (_should_depart_outbound(shuttle) or not _shuttle_room_has_root(shuttle))
			):
				_finish_transfer_out_now(shuttle)
			final_shuttles.append(shuttle)
	_shuttles = final_shuttles


func _reconcile_shuttle_bay_door(shuttle: BaggageShuttle) -> bool:
	if (
		shuttle.bay_door_id > 0
		and not BaggageShuttle.bay_door_anchors(grid, shuttle.bay_door_id).is_empty()
	):
		return true
	var res := BaggageShuttle.plan_room_route(grid, shuttle.origin_world, shuttle.target_world)
	if not bool(res.get("ok", false)):
		return false
	shuttle.bay_door_id = int(res["bay_door_id"])
	shuttle.bay_inside_world = res["bay_inside"]
	shuttle.bay_door_world = res["bay_door"]
	shuttle.bay_outside_world = res["bay_outside"]
	shuttle.waypoints = res["waypoints"]
	return true


func _cancel_shuttle(shuttle: BaggageShuttle) -> void:
	for bag_id in shuttle.bag_ids:
		var bag := get_bag(bag_id)
		if bag != null and not bag.is_settled():
			if bag.inbound:
				BaggageInbound.settle_lost(self, bag, Bag.Cause.LOST, tick)
			else:
				_settle(bag, false, Bag.Cause.LOST, tick)
	for bag_id in shuttle.carried_bag_ids:
		var bag := get_bag(bag_id)
		if bag != null and not bag.is_settled():
			if bag.inbound:
				BaggageInbound.settle_lost(self, bag, Bag.Cause.LOST, tick)
			else:
				_settle(bag, false, Bag.Cause.LOST, tick)
	if shuttle.inbound:
		for bag_id in shuttle.pending_bag_ids:
			var bag := get_bag(bag_id)
			if bag != null and not bag.is_settled():
				BaggageInbound.settle_lost(self, bag, Bag.Cause.LOST, tick)
	shuttle.bag_ids.clear()
	shuttle.carried_bag_ids.clear()
	shuttle.pending_bag_ids.clear()
	_shuttle_by_id.erase(shuttle.id)
	shuttle_cancelled.emit(shuttle.id, shuttle.cart_id)


func _transfer() -> void:
	var taken := {}
	for bag in _bags:
		if bag.on_belt():
			taken[bag.cell] = true
			taken[bag.physical_cell()] = true
	var heads := {}
	var wants := {}
	for bag in _bags:
		var target := Vector2i.ZERO
		if bag.state == Bag.State.AT_DESK:
			if bag.created_tick >= tick or heads.has(bag.desk):
				continue
			heads[bag.desk] = true
			var entry := routes.entry_of(bag.desk)
			if entry.is_empty() or not routes.has_route(entry["cell"]):
				continue
			target = entry["cell"]
		elif bag.inbound and bag.state == Bag.State.IN_ROOM and bag.shuttle_id == 0:
			if not routes.has_inbound_route(bag.cell):
				continue
			if routes.is_inbound_root(bag.cell):
				if not heads.has(bag.cell) and not taken.has(bag.cell):
					heads[bag.cell] = true
					BaggageInbound.enter_carousel(self, bag, routes.carousel_of(bag.cell))
				continue
			var step := routes.inbound_step_from(bag.cell)
			if step == Vector2i.ZERO:
				continue
			target = bag.cell + step
		elif bag.state == Bag.State.RIDING and bag.remain_mm == 0:
			var step := (
				routes.inbound_step_from(bag.cell) if bag.inbound else routes.step_from(bag.cell)
			)
			if step == Vector2i.ZERO:
				continue
			target = bag.cell + step
		else:
			continue
		if taken.has(target):
			continue
		var best: Bag = wants.get(target)
		if (
			best == null
			or bag.wait_tick < best.wait_tick
			or (bag.wait_tick == best.wait_tick and bag.id < best.id)
		):
			wants[target] = bag
	for target in wants:
		var bag: Bag = wants[target]
		if bag.state == Bag.State.AT_DESK:
			bag.from_step = routes.entry_of(bag.desk)["step"]
			bag.from_desk = true
			bag.remain_mm = Bag.CELL_MM / 2
			bag.state = Bag.State.RIDING
		else:
			bag.from_step = target - bag.cell
			bag.from_desk = false
			bag.remain_mm = Bag.CELL_MM
			bag.state = Bag.State.RIDING
			if bag.inbound:
				bag.carousel = routes.carousel_of(target)
		bag.cell = target


func _move() -> void:
	for bag in _bags:
		if bag.state != Bag.State.RIDING or bag.remain_mm == 0:
			continue
		bag.remain_mm = maxi(0, bag.remain_mm - BELT_MM)
		if bag.remain_mm > 0:
			continue
		bag.wait_tick = tick
		if bag.inbound:
			if routes.is_inbound_root(bag.cell):
				BaggageInbound.enter_carousel(self, bag, routes.carousel_of(bag.cell))
			elif not routes.has_inbound_route(bag.cell):
				bag.state = Bag.State.BLOCKED
		elif routes.is_root(bag.cell):
			_rest(bag)
		elif not routes.has_route(bag.cell):
			bag.state = Bag.State.BLOCKED


func _rest(bag: Bag) -> void:
	bag.state = Bag.State.IN_ROOM
	bag.remain_mm = 0
	bag.rest_tick = tick


func _has_valid_driver(shuttle: BaggageShuttle) -> bool:
	if shuttle == null:
		return false
	if shuttle_driver_valid.is_valid():
		return bool(shuttle_driver_valid.call(shuttle))
	return true


func _entry_ticks_for(plan: Dictionary, pickup_world: Vector3, inbound: bool) -> int:
	if not shuttle_can_dispatch.is_valid():
		return 0
	if shuttle_entry_ticks.is_valid():
		return maxi(1, int(shuttle_entry_ticks.call(plan, pickup_world, inbound)))
	return BaggageShuttle.ENTRY_TICKS


func _advance_shuttles() -> void:
	var kept: Array[BaggageShuttle] = []
	for shuttle in _shuttles:
		if shuttle.phase == BaggageShuttle.Phase.TO_BAG_ROOM:
			if not shuttle.inbound:
				var deadline := _hard_deadline_for(shuttle)
				if deadline >= 0 and tick >= deadline:
					_release_pending_to_room(shuttle)
					_cancel_shuttle(shuttle)
					continue
			if not _has_valid_driver(shuttle):
				if tick >= shuttle.transfer_start_tick:
					shuttle.transfer_start_tick = tick + 1
					shuttle.next_load_tick = shuttle.transfer_start_tick
					if shuttle.inbound:
						_bump_wait_horizon(shuttle, shuttle.transfer_start_tick)
					elif shuttle.start_tick <= shuttle.transfer_start_tick:
						_bump_wait_horizon(
							shuttle,
							shuttle.transfer_start_tick + maxi(1, shuttle.load_step_ticks),
						)
			elif tick >= shuttle.transfer_start_tick:
				if shuttle.inbound:
					if shuttle.start_tick != tick:
						_bump_wait_horizon(shuttle, tick)
					shuttle.phase = BaggageShuttle.Phase.OUTBOUND
				else:
					_start_transfer_out(shuttle)
		elif shuttle.phase == BaggageShuttle.Phase.TRANSFER_OUT:
			_advance_transfer_out(shuttle)
		elif shuttle.phase == BaggageShuttle.Phase.WAIT_BAGS_OUT:
			_advance_wait_bags_out(shuttle)
		if not _shuttle_by_id.has(shuttle.id):
			continue
		if shuttle.phase == BaggageShuttle.Phase.OUTBOUND and tick >= shuttle.arrive_tick:
			shuttle.phase = BaggageShuttle.Phase.UNLOADING
			shuttle_arrived.emit(shuttle.id, shuttle.flight)
		if shuttle.phase == BaggageShuttle.Phase.UNLOADING and tick >= shuttle.unload_tick:
			if shuttle.inbound:
				BaggageInbound.finish_unloading_shuttle(self, shuttle)
			else:
				for bag_id in shuttle.bag_ids:
					var bag := get_bag(bag_id)
					if bag != null and not bag.is_settled():
						_settle(bag, true, Bag.Cause.NONE, tick)
				shuttle.bag_ids.clear()
			shuttle.phase = BaggageShuttle.Phase.RETURNING
		if shuttle.phase == BaggageShuttle.Phase.RETURNING and tick >= shuttle.return_tick:
			if shuttle.inbound:
				if not _has_valid_driver(shuttle):
					shuttle.return_tick = tick + 1
					kept.append(shuttle)
				elif BaggageInbound.start_transfer_in(self, shuttle):
					_shuttle_by_id.erase(shuttle.id)
					shuttle_returned.emit(shuttle.id, shuttle.cart_id)
				else:
					kept.append(shuttle)
			else:
				_shuttle_by_id.erase(shuttle.id)
				shuttle_returned.emit(shuttle.id, shuttle.cart_id)
		elif shuttle.phase == BaggageShuttle.Phase.TRANSFER_IN:
			if not _has_valid_driver(shuttle):
				if tick >= shuttle.next_load_tick:
					shuttle.return_tick += 1
					shuttle.next_load_tick += 1
				kept.append(shuttle)
			elif BaggageInbound.advance_transfer_in(self, shuttle):
				_shuttle_by_id.erase(shuttle.id)
				shuttle_returned.emit(shuttle.id, shuttle.cart_id)
			else:
				kept.append(shuttle)
		else:
			kept.append(shuttle)
	_shuttles = kept


func _depart_or_cancel(shuttle: BaggageShuttle) -> void:
	if shuttle.bag_ids.is_empty():
		_cancel_shuttle(shuttle)
	else:
		_finish_transfer_out_now(shuttle)


func _pause_transfer_out(shuttle: BaggageShuttle, deadline: int) -> void:
	if tick >= shuttle.next_load_tick:
		shuttle.transfer_start_tick += 1
		shuttle.next_load_tick += 1
	if tick + 1 >= shuttle.start_tick:
		var next_horizon := (
			tick + 100
			if deadline < 0
			else mini(deadline, maxi(tick + 2, shuttle.next_load_tick + 1))
		)
		if next_horizon > shuttle.start_tick:
			_bump_wait_horizon(shuttle, next_horizon)


func _start_transfer_out(shuttle: BaggageShuttle) -> void:
	var deadline := _hard_deadline_for(shuttle)
	if not _has_valid_driver(shuttle):
		if deadline >= 0 and tick >= deadline:
			_finish_carried_and_release_pending(shuttle)
			_depart_or_cancel(shuttle)
			return
		shuttle.phase = BaggageShuttle.Phase.TO_BAG_ROOM
		shuttle.transfer_start_tick = tick + 1
		shuttle.next_load_tick = shuttle.transfer_start_tick
		if shuttle.start_tick <= shuttle.transfer_start_tick:
			_bump_wait_horizon(
				shuttle, shuttle.transfer_start_tick + maxi(1, shuttle.load_step_ticks)
			)
		return
	if deadline >= 0 and tick >= deadline:
		_finish_carried_and_release_pending(shuttle)
		_depart_or_cancel(shuttle)
		return
	if shuttle.transfer_start_tick >= shuttle.start_tick:
		var min_end := shuttle.transfer_start_tick + maxi(1, shuttle.load_step_ticks)
		var cap_end := deadline if deadline >= 0 else min_end + 100
		if min_end > cap_end:
			_finish_carried_and_release_pending(shuttle)
			_depart_or_cancel(shuttle)
			return
		_bump_wait_horizon(shuttle, min_end)
	if shuttle.pending_bag_ids.is_empty():
		if not shuttle.bag_ids.is_empty() and not _should_depart_outbound(shuttle):
			_enter_wait_bags_out(shuttle)
		else:
			_depart_or_cancel(shuttle)
		return
	shuttle.phase = BaggageShuttle.Phase.TRANSFER_OUT
	_pickup_outbound_batch(shuttle)
	if shuttle.carried_bag_ids.is_empty() and shuttle.pending_bag_ids.is_empty():
		if shuttle.bag_ids.is_empty():
			_cancel_shuttle(shuttle)
		elif _should_depart_outbound(shuttle):
			_finish_transfer_out_now(shuttle)
		else:
			_enter_wait_bags_out(shuttle)
	else:
		shuttle.next_load_tick = shuttle.transfer_start_tick + maxi(1, shuttle.load_step_ticks)


func _advance_transfer_out(shuttle: BaggageShuttle) -> void:
	var deadline := _hard_deadline_for(shuttle)
	if not _has_valid_driver(shuttle):
		if deadline >= 0 and tick >= deadline:
			_return_bags_to_room_and_cancel(shuttle)
		else:
			_pause_transfer_out(shuttle, deadline)
		return
	if not _step_transfer_out_loop(shuttle, deadline):
		return
	if deadline >= 0 and tick >= deadline:
		_finish_carried_and_release_pending(shuttle)
		_depart_or_cancel(shuttle)
		return
	if tick >= shuttle.start_tick:
		if not shuttle.carried_bag_ids.is_empty() or not shuttle.pending_bag_ids.is_empty():
			var target_horizon := (
				tick + 100
				if deadline < 0
				else mini(deadline, maxi(tick + 1, shuttle.next_load_tick))
			)
			if target_horizon > shuttle.start_tick:
				_bump_wait_horizon(shuttle, target_horizon)
				return
		_finish_carried_and_release_pending(shuttle)
		if shuttle.bag_ids.is_empty() or _should_depart_outbound(shuttle):
			_depart_or_cancel(shuttle)
		else:
			_enter_wait_bags_out(shuttle)


func _step_transfer_out_loop(shuttle: BaggageShuttle, deadline: int) -> bool:
	while tick >= shuttle.next_load_tick:
		if not shuttle.carried_bag_ids.is_empty():
			shuttle.bag_ids.append_array(shuttle.carried_bag_ids)
			shuttle.carried_bag_ids.clear()
			if shuttle.bag_ids.size() >= BaggageViews.MAX_CART_BAGS:
				_release_pending_to_room(shuttle)
				_finish_transfer_out_now(shuttle)
				return false
			if shuttle.pending_bag_ids.is_empty():
				if _should_depart_outbound(shuttle):
					_finish_transfer_out_now(shuttle)
				else:
					_enter_wait_bags_out(shuttle)
				return false
			shuttle.next_load_tick += maxi(1, shuttle.load_step_ticks)
		else:
			if deadline >= 0 and tick >= deadline:
				_release_pending_to_room(shuttle)
				_depart_or_cancel(shuttle)
				return false
			_pickup_outbound_batch(shuttle)
			if shuttle.carried_bag_ids.is_empty():
				if shuttle.bag_ids.is_empty() or _should_depart_outbound(shuttle):
					_depart_or_cancel(shuttle)
				else:
					_enter_wait_bags_out(shuttle)
				return false
			shuttle.next_load_tick += maxi(1, shuttle.load_step_ticks)
	return true


func _advance_wait_bags_out(shuttle: BaggageShuttle) -> void:
	var deadline := _hard_deadline_for(shuttle)
	if not _has_valid_driver(shuttle):
		if deadline >= 0 and tick >= deadline:
			_return_bags_to_room_and_cancel(shuttle)
		elif tick + 1 >= shuttle.start_tick:
			var target_h := tick + 100 if deadline < 0 else deadline
			if target_h > shuttle.start_tick:
				_bump_wait_horizon(shuttle, target_h)
		return
	if tick < shuttle.next_load_tick:
		if deadline >= 0 and tick >= deadline:
			_return_bags_to_room_and_cancel(shuttle)
		else:
			var min_start := shuttle.next_load_tick + maxi(1, shuttle.load_step_ticks)
			if tick + 1 >= shuttle.start_tick or shuttle.start_tick < min_start:
				_bump_wait_horizon(shuttle, maxi(shuttle.start_tick, min_start))
		return
	if not shuttle.pending_bag_ids.is_empty():
		if deadline >= 0 and tick >= deadline:
			_release_pending_to_room(shuttle)
			_depart_or_cancel(shuttle)
		else:
			_resume_transfer_out(shuttle)
		return
	if _should_depart_outbound(shuttle):
		_finish_transfer_out_now(shuttle)
	elif tick + 1 >= shuttle.start_tick:
		_bump_wait_horizon(shuttle, tick + 100)


func _enter_wait_bags_out(shuttle: BaggageShuttle) -> void:
	shuttle.phase = BaggageShuttle.Phase.WAIT_BAGS_OUT
	shuttle.next_load_tick = tick
	var cutoff := _outbound_cutoff_tick(shuttle)
	var target_start := maxi(tick + 2, cutoff) if cutoff >= 0 else tick + 100
	if shuttle.start_tick < target_start:
		_bump_wait_horizon(shuttle, target_start)


func _resume_transfer_out(shuttle: BaggageShuttle) -> void:
	var step := mini(BaggageShuttle.TRANSFER_LEG_TICKS, maxi(1, tick - shuttle.load_start_tick))
	var deadline := _hard_deadline_for(shuttle)
	var trips := _trip_count_for_ids(shuttle.pending_bag_ids)
	var legs := trips * 2
	if deadline >= 0:
		var avail := deadline - tick
		if avail < step * 2:
			_release_pending_to_room(shuttle)
			if shuttle.bag_ids.is_empty():
				_cancel_shuttle(shuttle)
			else:
				_finish_transfer_out_now(shuttle)
			return
	shuttle.load_step_ticks = step
	shuttle.transfer_start_tick = tick - step
	shuttle.next_load_tick = tick + step
	shuttle.phase = BaggageShuttle.Phase.TRANSFER_OUT
	var needed_start := tick + legs * step
	if deadline >= 0:
		needed_start = mini(needed_start, deadline)
	if shuttle.start_tick <= tick or shuttle.start_tick < needed_start:
		_bump_wait_horizon(shuttle, needed_start)


func _extend_schedule_for_pending(shuttle: BaggageShuttle) -> void:
	var deadline := _hard_deadline_for(shuttle)
	var step := maxi(1, shuttle.load_step_ticks)
	var trips := _trip_count_for_ids(shuttle.pending_bag_ids)
	var extra_legs := trips * 2 + (1 if not shuttle.carried_bag_ids.is_empty() else 0)
	var base := maxi(tick, shuttle.transfer_start_tick)
	var needed := base + extra_legs * step
	if deadline >= 0:
		needed = mini(needed, deadline)
	if shuttle.start_tick < needed:
		_bump_wait_horizon(shuttle, needed)


func _bump_wait_horizon(shuttle: BaggageShuttle, new_start: int) -> void:
	var travel := maxi(BaggageShuttle.MIN_TRAVEL_TICKS, shuttle.arrive_tick - shuttle.start_tick)
	shuttle.start_tick = new_start
	shuttle.arrive_tick = new_start + travel
	shuttle.unload_tick = shuttle.arrive_tick + BaggageShuttle.UNLOAD_TICKS
	shuttle.return_tick = shuttle.unload_tick + travel


func _finish_carried_and_release_pending(shuttle: BaggageShuttle) -> void:
	for bid in shuttle.carried_bag_ids:
		shuttle.bag_ids.append(bid)
	shuttle.carried_bag_ids.clear()
	_release_pending_to_room(shuttle)


func _release_pending_to_room(shuttle: BaggageShuttle) -> void:
	shuttle.pending_bag_ids.clear()


func _pickup_outbound_batch(shuttle: BaggageShuttle) -> void:
	var target_cell := Vector2i(-1, -1)
	var kept: Array[int] = []
	var room_for_cart := BaggageViews.MAX_CART_BAGS - shuttle.bag_ids.size()
	for bag_id in shuttle.pending_bag_ids:
		var bag := get_bag(bag_id)
		if bag == null or bag.is_settled() or bag.state != Bag.State.IN_ROOM:
			continue
		if (
			shuttle.carried_bag_ids.size() < mini(BaggageShuttle.CARRY_BATCH_SIZE, room_for_cart)
			and (target_cell == Vector2i(-1, -1) or bag.cell == target_cell)
		):
			target_cell = bag.cell
			bag.shuttle_id = shuttle.id
			shuttle.carried_bag_ids.append(bag_id)
		else:
			kept.append(bag_id)
	shuttle.pending_bag_ids = kept


func _finish_transfer_out_now(shuttle: BaggageShuttle) -> void:
	var travel := maxi(BaggageShuttle.MIN_TRAVEL_TICKS, shuttle.arrive_tick - shuttle.start_tick)
	shuttle.start_tick = tick
	shuttle.arrive_tick = tick + travel
	shuttle.unload_tick = shuttle.arrive_tick + BaggageShuttle.UNLOAD_TICKS
	shuttle.return_tick = shuttle.unload_tick + travel
	shuttle.next_load_tick = tick
	shuttle.phase = BaggageShuttle.Phase.OUTBOUND


func _pending_shuttle_bags() -> Dictionary:
	var out := {}
	for shuttle in _shuttles:
		for bag_id in shuttle.pending_bag_ids:
			out[bag_id] = true
	return out


func _claim_pending_for_active_shuttles() -> void:
	if grid == null:
		return
	var reserved := _pending_shuttle_bags()
	for shuttle in _shuttles:
		if shuttle.inbound:
			continue
		if (
			shuttle.phase != BaggageShuttle.Phase.TO_BAG_ROOM
			and shuttle.phase != BaggageShuttle.Phase.TRANSFER_OUT
			and shuttle.phase != BaggageShuttle.Phase.WAIT_BAGS_OUT
		):
			continue
		if shuttle.phase == BaggageShuttle.Phase.WAIT_BAGS_OUT and tick < shuttle.next_load_tick:
			continue
		var room_id := _shuttle_room_id(shuttle)
		if room_id == 0:
			continue
		var deadline := _hard_deadline_for(shuttle)
		if deadline >= 0 and tick >= deadline:
			continue
		var total := (
			shuttle.bag_ids.size() + shuttle.carried_bag_ids.size() + shuttle.pending_bag_ids.size()
		)
		var cap := BaggageViews.MAX_CART_BAGS - total
		if cap <= 0:
			continue
		var candidates: Array[Bag] = []
		for bag in _bags:
			if (
				not bag.inbound
				and not bag.is_settled()
				and bag.shuttle_id == 0
				and not reserved.has(bag.id)
				and bag.state == Bag.State.IN_ROOM
				and bag.flight == shuttle.flight
				and grid.room_at(bag.cell) == room_id
			):
				candidates.append(bag)
		if candidates.is_empty():
			continue
		candidates.sort_custom(
			func(a: Bag, b: Bag) -> bool:
				return a.rest_tick < b.rest_tick or (a.rest_tick == b.rest_tick and a.id < b.id)
		)
		var added := false
		for i in mini(cap, candidates.size()):
			var bag := candidates[i]
			shuttle.pending_bag_ids.append(bag.id)
			reserved[bag.id] = true
			added = true
		if added and shuttle.phase != BaggageShuttle.Phase.WAIT_BAGS_OUT:
			_extend_schedule_for_pending(shuttle)


func _shuttle_room_id(shuttle: BaggageShuttle) -> int:
	if grid == null:
		return 0
	var record := grid.get_object(shuttle.cart_id)
	if not record.is_empty():
		var rid := grid.room_at(record["anchor"])
		if rid != 0:
			return rid
	return grid.room_at(grid.world_to_cell(shuttle.origin_world))


func _shuttle_room_has_root(shuttle: BaggageShuttle) -> bool:
	var rid := _shuttle_room_id(shuttle)
	if rid == 0 or routes == null:
		return false
	var area: Rect2i = grid.get_room(rid).get("rect", Rect2i())
	if area.size == Vector2i.ZERO:
		return false
	for x in range(area.position.x, area.end.x):
		for y in range(area.position.y, area.end.y):
			if routes.is_root(Vector2i(x, y)):
				return true
	return false


func _should_depart_outbound(shuttle: BaggageShuttle) -> bool:
	if (
		shuttle.bag_ids.is_empty()
		or not _has_valid_driver(shuttle)
		or (shuttle.phase == BaggageShuttle.Phase.WAIT_BAGS_OUT and tick < shuttle.next_load_tick)
	):
		return false
	if shuttle.bag_ids.size() >= BaggageViews.MAX_CART_BAGS:
		return true
	var deadline := _hard_deadline_for(shuttle)
	if deadline >= 0 and tick >= deadline:
		return true
	var cutoff := _outbound_cutoff_tick(shuttle)
	if cutoff >= 0 and tick >= cutoff:
		return true
	if (
		passengers != null
		and not passengers.has_pending_checkins(shuttle.flight)
		and not _has_unassigned_outbound_bags(shuttle.flight)
	):
		return true
	return false


func _has_unassigned_outbound_bags(flight_id: String) -> bool:
	for bag in _bags:
		if (
			not bag.inbound
			and not bag.is_settled()
			and bag.flight == flight_id
			and bag.shuttle_id == 0
		):
			return true
	return false


func _outbound_cutoff_tick(shuttle: BaggageShuttle) -> int:
	var cutoff := -1
	if flights != null:
		var doors_close := flights.doors_close_tick(shuttle.flight)
		if doors_close >= 0:
			cutoff = doors_close - LOAD_LEAD_TICKS
	for bag_id in shuttle.bag_ids:
		var bag := get_bag(bag_id)
		if bag != null and bag.cutoff_tick >= 0:
			cutoff = bag.cutoff_tick if cutoff < 0 else mini(cutoff, bag.cutoff_tick)
	return cutoff


func _hard_deadline_for(shuttle: BaggageShuttle) -> int:
	if flights == null:
		return -1
	var doors_close := flights.doors_close_tick(shuttle.flight)
	if doors_close < 0:
		return -1
	var travel := maxi(BaggageShuttle.MIN_TRAVEL_TICKS, shuttle.arrive_tick - shuttle.start_tick)
	return doors_close - travel - BaggageShuttle.UNLOAD_TICKS - 1


func _preempt_waiting_shuttles() -> void:
	if grid == null or flights == null or routes == null:
		return
	_preempt_for_inbound()
	_preempt_for_earlier_flight()


func _preempt_for_inbound() -> void:
	var in_waiting := BaggageInbound._on_plane_by_flight(self)
	if in_waiting.is_empty():
		return
	var earliest_in := ""
	var earliest_pushback := -1
	for fid: String in in_waiting.keys():
		var state := flights.state_of(fid)
		var stand := flights.flight_stand(fid)
		if (
			stand.is_empty()
			or state < FlightSim.State.AT_STAND
			or state >= FlightSim.State.PUSHBACK
		):
			continue
		var pb := flights.state_start(fid, FlightSim.State.PUSHBACK)
		if earliest_in == "" or (pb >= 0 and (earliest_pushback < 0 or pb < earliest_pushback)):
			earliest_in = fid
			earliest_pushback = pb
	if earliest_in == "":
		return
	var idle_cart: int = BaggageInbound._idle_inbound_cart(self)
	var agent_blocked: bool = (
		idle_cart != 0
		and shuttle_can_dispatch.is_valid()
		and not bool(shuttle_can_dispatch.call(idle_cart, earliest_in))
	)
	if idle_cart != 0 and not agent_blocked:
		return
	var in_rooms := _inbound_room_ids()
	if in_rooms.is_empty():
		return
	var best_shuttle: BaggageShuttle = null
	var best_plan := {}
	for shuttle in _shuttles:
		if not _is_staging_outbound(shuttle):
			continue
		if not agent_blocked and not in_rooms.has(_shuttle_room_id(shuttle)):
			continue
		if agent_blocked and shuttle.driver_staff_id == 0:
			continue
		if best_shuttle != null and not _is_later_closing(shuttle, best_shuttle):
			continue
		var in_cart: int = idle_cart if agent_blocked else shuttle.cart_id
		var in_plan := _shuttle_plan(in_cart, earliest_in, flights.flight_stand(earliest_in))
		if not bool(in_plan.get("ok", false)):
			continue
		best_shuttle = shuttle
		best_plan = in_plan
	if best_shuttle == null:
		return
	var in_cart_id: int = idle_cart if agent_blocked else best_shuttle.cart_id
	var in_travel := int(best_plan["travel"])
	var in_drop := BaggageInbound.drop_cell_for_shuttle(
		self, BaggageInbound._probe_drop_shuttle(in_cart_id)
	)
	var in_pickup: Vector3 = best_plan.get("origin", Vector3.ZERO)
	if in_drop != Vector2i(-1, -1):
		in_pickup = grid.cell_to_world(in_drop)
		in_pickup.y = BaggageShuttle.ground_y(grid, in_pickup)
	var in_entry := (
		_entry_ticks_for(best_plan, in_pickup, true) if shuttle_can_dispatch.is_valid() else 0
	)
	var in_count: int = in_waiting[earliest_in].size()
	var in_batches := maxi(1, ceili(float(in_count) / float(BaggageShuttle.CARRY_BATCH_SIZE)))
	var in_transfer := (in_batches * 2 - 1) * BaggageShuttle.TRANSFER_LEG_TICKS
	var in_rt := in_entry + in_travel + BaggageShuttle.UNLOAD_TICKS + in_travel + in_transfer
	var out_travel := maxi(
		BaggageShuttle.MIN_TRAVEL_TICKS, best_shuttle.arrive_tick - best_shuttle.start_tick
	)
	var out_rt := out_travel + BaggageShuttle.UNLOAD_TICKS + out_travel
	var out_doors := flights.doors_close_tick(best_shuttle.flight)
	var fits_both: bool = (
		_has_valid_driver(best_shuttle)
		and (
			best_shuttle.phase != BaggageShuttle.Phase.WAIT_BAGS_OUT
			or tick >= best_shuttle.next_load_tick
		)
		and not best_shuttle.bag_ids.is_empty()
		and (earliest_pushback < 0 or tick + out_rt + in_rt < earliest_pushback)
		and (out_doors < 0 or tick + out_travel + BaggageShuttle.UNLOAD_TICKS < out_doors)
	)
	var out_need := out_rt
	if best_shuttle.bag_ids.is_empty():
		var out_total := maxi(
			1, best_shuttle.carried_bag_ids.size() + best_shuttle.pending_bag_ids.size()
		)
		var out_batches := maxi(1, ceili(float(out_total) / float(BaggageShuttle.CARRY_BATCH_SIZE)))
		var out_transfer := (out_batches * 2 - 1) * BaggageShuttle.TRANSFER_LEG_TICKS
		var out_plan := _shuttle_plan(
			best_shuttle.cart_id, best_shuttle.flight, flights.flight_stand(best_shuttle.flight)
		)
		var out_entry := 0
		if shuttle_can_dispatch.is_valid() and bool(out_plan.get("ok", false)):
			out_entry = _entry_ticks_for(out_plan, best_shuttle.pickup_world, false)
		out_need = out_entry + out_transfer + out_travel + BaggageShuttle.UNLOAD_TICKS
	var preserve_urgent_outbound := (
		out_doors >= 0
		and (earliest_pushback < 0 or out_doors <= earliest_pushback)
		and tick + in_rt + out_need >= out_doors
	)
	if fits_both:
		if (
			(
				not best_shuttle.carried_bag_ids.is_empty()
				or not best_shuttle.pending_bag_ids.is_empty()
			)
			and out_doors >= 0
			and tick >= out_doors - LOAD_LEAD_TICKS - 260
		):
			return
		_release_carried_and_pending_to_room(best_shuttle)
		_finish_transfer_out_now(best_shuttle)
	elif not preserve_urgent_outbound:
		_return_bags_to_room_and_cancel(best_shuttle)


func _preempt_for_earlier_flight() -> void:
	var reserved := _pending_shuttle_bags()
	var by_flight := {}
	for bag in _bags:
		if (
			bag.inbound
			or bag.is_settled()
			or bag.shuttle_id != 0
			or reserved.has(bag.id)
			or bag.state != Bag.State.IN_ROOM
		):
			continue
		var fstate := flights.state_of(bag.flight)
		if fstate < 0 or fstate >= FlightSim.State.DOORS_CLOSED:
			continue
		var list: Array[Bag] = by_flight.get(bag.flight, [] as Array[Bag])
		list.append(bag)
		by_flight[bag.flight] = list
	if by_flight.is_empty():
		return
	var fkeys := by_flight.keys()
	_sort_flights_by_doors_close(fkeys)
	for f1: String in fkeys:
		var stand1 := flights.flight_stand(f1)
		if stand1.is_empty():
			continue
		var group1: Array[Bag] = by_flight[f1]
		var cart_id := _cart_for_bag(group1[0])
		if cart_id == 0:
			continue
		var blocking: BaggageShuttle = null
		if _cart_busy(cart_id):
			for s in _shuttles:
				if s.cart_id == cart_id:
					blocking = s
					break
		elif shuttle_can_dispatch.is_valid() and not shuttle_can_dispatch.call(cart_id, f1):
			for s in _shuttles:
				if (
					_is_staging_outbound(s)
					and s.driver_staff_id > 0
					and (blocking == null or _is_later_closing(s, blocking))
				):
					blocking = s
		if blocking == null or not _is_staging_outbound(blocking):
			continue
		var d1 := flights.doors_close_tick(f1)
		var d2 := flights.doors_close_tick(blocking.flight)
		if d1 < 0 or (d2 >= 0 and d1 >= d2):
			continue
		var plan1 := _shuttle_plan(cart_id, f1, stand1)
		if not bool(plan1.get("ok", false)):
			continue
		var f1_cutoff := _flight_cutoff_for_bags(f1, group1)
		var f1_travel := int(plan1["travel"])
		var f1_pickup := grid.cell_to_world(group1[0].cell)
		f1_pickup.y = BaggageShuttle.ground_y(grid, f1_pickup)
		var f1_est := _estimate_schedule(group1, f1_travel, d1, plan1, f1_pickup)
		if not bool(f1_est["ok"]):
			continue
		var out_travel := maxi(
			BaggageShuttle.MIN_TRAVEL_TICKS, blocking.arrive_tick - blocking.start_tick
		)
		var out_rt := out_travel * 2 + BaggageShuttle.UNLOAD_TICKS
		var f1_prep := (
			int(f1_est["entry_ticks"])
			+ int(f1_est["transfer_span"])
			+ BaggageShuttle.TRANSFER_LEG_TICKS
		)
		if tick < f1_cutoff - (out_rt + f1_prep):
			continue
		var f1_finish_after_out := (
			tick
			+ out_rt
			+ int(f1_est["entry_ticks"])
			+ int(f1_est["transfer_span"])
			+ f1_travel
			+ BaggageShuttle.UNLOAD_TICKS
		)
		if (
			blocking.phase == BaggageShuttle.Phase.WAIT_BAGS_OUT
			and _has_valid_driver(blocking)
			and tick >= blocking.next_load_tick
			and not blocking.bag_ids.is_empty()
			and f1_finish_after_out < d1
		):
			_release_pending_to_room(blocking)
			_finish_transfer_out_now(blocking)
		elif (
			blocking.phase == BaggageShuttle.Phase.TRANSFER_OUT
			and not blocking.carried_bag_ids.is_empty()
			and f1_finish_after_out + BaggageShuttle.TRANSFER_LEG_TICKS < d1
		):
			continue
		else:
			_return_bags_to_room_and_cancel(blocking)
		return


func _is_staging_outbound(shuttle: BaggageShuttle) -> bool:
	return (
		not shuttle.inbound
		and (
			shuttle.phase == BaggageShuttle.Phase.TO_BAG_ROOM
			or shuttle.phase == BaggageShuttle.Phase.TRANSFER_OUT
			or shuttle.phase == BaggageShuttle.Phase.WAIT_BAGS_OUT
		)
	)


func _is_later_closing(cand: BaggageShuttle, current: BaggageShuttle) -> bool:
	var dc := flights.doors_close_tick(cand.flight)
	var dr := flights.doors_close_tick(current.flight)
	if dc < 0:
		return dr >= 0 or cand.id > current.id
	if dr < 0:
		return false
	return dc > dr or (dc == dr and cand.id > current.id)


func _inbound_room_ids() -> Dictionary:
	var rooms := {}
	for end_cell in routes.inbound_bag_room_ends():
		var rid := grid.room_at(end_cell)
		if rid != 0:
			rooms[rid] = true
	return rooms


func _flight_cutoff_for_bags(flight_id: String, group: Array[Bag]) -> int:
	var d := flights.doors_close_tick(flight_id)
	var cutoff := d - LOAD_LEAD_TICKS if d >= 0 else -1
	for bag in group:
		if bag.cutoff_tick >= 0:
			cutoff = bag.cutoff_tick if cutoff < 0 else mini(cutoff, bag.cutoff_tick)
	return cutoff


func _release_carried_and_pending_to_room(shuttle: BaggageShuttle) -> void:
	for bag_id in shuttle.carried_bag_ids:
		var bag := get_bag(bag_id)
		if bag != null and not bag.is_settled():
			bag.shuttle_id = 0
			bag.state = Bag.State.IN_ROOM
			bag.rest_tick = tick
	shuttle.carried_bag_ids.clear()
	shuttle.pending_bag_ids.clear()


func _return_bags_to_room_and_cancel(shuttle: BaggageShuttle) -> void:
	for bag_id in shuttle.bag_ids:
		var bag := get_bag(bag_id)
		if bag != null and not bag.is_settled():
			bag.shuttle_id = 0
			bag.state = Bag.State.IN_ROOM
			bag.rest_tick = tick
	shuttle.bag_ids.clear()
	_release_carried_and_pending_to_room(shuttle)
	_shuttles.erase(shuttle)
	_shuttle_by_id.erase(shuttle.id)
	shuttle_cancelled.emit(shuttle.id, shuttle.cart_id)


func _settle_due() -> void:
	var reserved := _pending_shuttle_bags()
	var cutoff_by_flight := {}
	var stage_by_flight := {}
	for bag in _bags:
		if bag.inbound or bag.is_settled() or bag.shuttle_id != 0 or reserved.has(bag.id):
			continue
		if tick >= bag.cutoff_tick:
			if bag.state == Bag.State.IN_ROOM:
				var list: Array[Bag] = cutoff_by_flight.get(bag.flight, [] as Array[Bag])
				list.append(bag)
				cutoff_by_flight[bag.flight] = list
			else:
				_settle(bag, false, miss_cause(bag), tick)
		elif bag.state == Bag.State.IN_ROOM and flights != null:
			var fstate := flights.state_of(bag.flight)
			if fstate >= 0 and fstate < FlightSim.State.DOORS_CLOSED:
				var list: Array[Bag] = stage_by_flight.get(bag.flight, [] as Array[Bag])
				list.append(bag)
				stage_by_flight[bag.flight] = list
	var cutoff_keys := cutoff_by_flight.keys()
	_sort_flights_by_doors_close(cutoff_keys)
	for flight_id: String in cutoff_keys:
		_dispatch_or_load(flight_id, cutoff_by_flight[flight_id], false)
	var stage_keys := stage_by_flight.keys()
	_sort_flights_by_doors_close(stage_keys)
	for flight_id: String in stage_keys:
		_dispatch_or_load(flight_id, stage_by_flight[flight_id], true)


func _sort_flights_by_doors_close(keys: Array) -> void:
	keys.sort_custom(
		func(a: String, b: String) -> bool:
			var da := flights.doors_close_tick(a) if flights != null else -1
			var db := flights.doors_close_tick(b) if flights != null else -1
			if da < 0 and db >= 0:
				return false
			if db < 0 and da >= 0:
				return true
			if da != db:
				return da < db
			return a < b
	)


func _dispatch_or_load(flight_id: String, room_bags: Array[Bag], early_stage := false) -> void:
	var stand := flights.flight_stand(flight_id)
	var doors_close := flights.doors_close_tick(flight_id)
	var by_cart := {}
	for bag in room_bags:
		var cart_id := _cart_for_bag(bag)
		var list: Array[Bag] = by_cart.get(cart_id, [] as Array[Bag])
		list.append(bag)
		by_cart[cart_id] = list
	var cart_ids := by_cart.keys()
	cart_ids.sort()
	for cart_id: int in cart_ids:
		var group: Array[Bag] = by_cart[cart_id]
		if cart_id == 0:
			if not early_stage and (stand.is_empty() or (doors_close >= 0 and tick >= doors_close)):
				for bag in group:
					_settle(bag, false, Bag.Cause.LATE, tick)
			continue
		if stand.is_empty():
			if not early_stage:
				for bag in group:
					_settle(bag, false, Bag.Cause.LATE, tick)
			continue
		if early_stage:
			if _cart_busy(cart_id):
				continue
			if not _early_stage_allowed(cart_id, doors_close):
				continue
			if (
				doors_close >= 0
				and (
					tick + BaggageShuttle.MIN_TRAVEL_TICKS + BaggageShuttle.UNLOAD_TICKS
					>= doors_close
				)
			):
				continue
			if (
				shuttle_can_dispatch.is_valid()
				and not shuttle_can_dispatch.call(cart_id, flight_id)
			):
				continue
		elif (
			doors_close < 0
			or tick + BaggageShuttle.MAX_TRAVEL_TICKS + BaggageShuttle.UNLOAD_TICKS < doors_close
		):
			if _cart_busy(cart_id):
				continue
			if (
				shuttle_can_dispatch.is_valid()
				and not shuttle_can_dispatch.call(cart_id, flight_id)
			):
				continue
		var plan := _shuttle_plan(cart_id, flight_id, stand)
		if not bool(plan.get("ok", false)):
			if not early_stage and doors_close >= 0 and tick >= doors_close:
				for bag in group:
					_settle(bag, false, Bag.Cause.LATE, tick)
			continue
		var finish_tick := tick + int(plan["travel"]) + BaggageShuttle.UNLOAD_TICKS
		if doors_close >= 0 and finish_tick >= doors_close:
			if not early_stage:
				for bag in group:
					_settle(bag, false, Bag.Cause.LATE, tick)
			continue
		if _cart_busy(cart_id):
			continue
		if shuttle_can_dispatch.is_valid() and not shuttle_can_dispatch.call(cart_id, flight_id):
			continue
		var sorted_group := group.duplicate()
		sorted_group.sort_custom(
			func(a: Bag, b: Bag) -> bool:
				return a.rest_tick < b.rest_tick or (a.rest_tick == b.rest_tick and a.id < b.id)
		)
		var first_end := grid.cell_to_world(sorted_group[0].cell)
		first_end.y = BaggageShuttle.ground_y(grid, first_end)
		var sched := _estimate_schedule(
			sorted_group, int(plan["travel"]), doors_close, plan, first_end
		)
		if not bool(sched["ok"]):
			continue
		_start_shuttle(cart_id, flight_id, stand, plan, sorted_group)


func _early_stage_allowed(cart_id: int, doors_close: int) -> bool:
	if BaggageInbound.reserves_cart_for_inbound(self, cart_id, doors_close):
		return false
	return doors_close < 0 or tick < doors_close


func _cart_busy(cart_id: int) -> bool:
	for shuttle in _shuttles:
		if shuttle.cart_id == cart_id:
			return true
	return false


func _cart_for_bag(bag: Bag) -> int:
	var room_id := grid.room_at(bag.cell)
	if room_id == 0:
		return 0
	var room := grid.get_room(room_id)
	if room.is_empty():
		return 0
	var area: Rect2i = room["rect"]
	var in_room: Array[int] = []
	var ids := grid.object_ids()
	ids.sort()
	for object_id in ids:
		var record := grid.get_object(object_id)
		if StringName(record["def"]) != CART_DEF:
			continue
		if RoomRules.piece_inside(grid, object_id, area):
			in_room.append(object_id)
	if in_room.is_empty():
		return 0
	var best_id := 0
	var best_busy := true
	var best_dist := INF
	for object_id in in_room:
		var busy := _cart_busy(object_id)
		var dist := Vector2(grid.get_object(object_id)["anchor"] - bag.cell).length_squared()
		if best_id == 0 or (not busy and best_busy) or (busy == best_busy and dist < best_dist):
			best_id = object_id
			best_busy = busy
			best_dist = dist
	return best_id


func _shuttle_plan(cart_id: int, flight_id: String, stand: Dictionary) -> Dictionary:
	if grid == null:
		return {"ok": false, "travel": BaggageShuttle.MIN_TRAVEL_TICKS}
	if _shuttle_plan_cache_grid != grid:
		_shuttle_plan_cache.clear()
		_shuttle_plan_cache_grid = grid
	var model := PlaneClasses.flight_model(flights, flight_id)
	var target := BaggageShuttle.cargo_point(stand, model)
	target.y = BaggageShuttle.ground_y(grid, target)
	var by_target: Dictionary = _shuttle_plan_cache.get(cart_id, {})
	if by_target.has(target):
		return by_target[target]
	_shuttle_plan_computations += 1
	var record := grid.get_object(cart_id)
	var plan: Dictionary
	if record.is_empty():
		plan = {"ok": false, "travel": BaggageShuttle.MIN_TRAVEL_TICKS}
	else:
		var def := BuildCatalog.get_def(CART_DEF)
		var origin := BuildView.object_transform(
			grid, def.footprint(record["anchor"], record["facing"]), record["facing"]
		)
		origin.origin.y = BaggageShuttle.ground_y(grid, origin.origin)
		var room_route := BaggageShuttle.plan_room_route(grid, origin.origin, target)
		if not bool(room_route.get("ok", false)):
			plan = {"ok": false, "travel": BaggageShuttle.MIN_TRAVEL_TICKS}
		else:
			var route: Array[Vector3] = room_route["waypoints"]
			var dist_m := BaggageShuttle.route_length(route)
			var travel := clampi(
				roundi(dist_m * BaggageShuttle.TRAVEL_TICKS_PER_M),
				BaggageShuttle.MIN_TRAVEL_TICKS,
				BaggageShuttle.MAX_TRAVEL_TICKS
			)
			plan = {
				"ok": true,
				"origin": origin.origin,
				"origin_yaw": -int(record["facing"]) * PI / 2.0,
				"target": target,
				"route": route,
				"travel": travel,
				"bay_door_id": int(room_route["bay_door_id"]),
				"bay_inside": room_route["bay_inside"],
				"bay_door": room_route["bay_door"],
				"bay_outside": room_route["bay_outside"],
			}
	by_target[target] = plan
	_shuttle_plan_cache[cart_id] = by_target
	return plan


func _trip_count_for_group(group: Array[Bag]) -> int:
	if group.is_empty():
		return 1
	var counts := {}
	for bag in group:
		counts[bag.cell] = int(counts.get(bag.cell, 0)) + 1
	var trips := 0
	for count: int in counts.values():
		trips += ceili(float(count) / float(BaggageShuttle.CARRY_BATCH_SIZE))
	return maxi(1, trips)


func _trip_count_for_ids(ids: Array[int]) -> int:
	var group: Array[Bag] = []
	for bag_id in ids:
		var bag := get_bag(bag_id)
		if bag != null:
			group.append(bag)
	return _trip_count_for_group(group)


func _estimate_schedule(
	group: Array[Bag],
	travel: int,
	doors_close: int,
	plan: Dictionary = {},
	pickup_world: Vector3 = Vector3.ZERO,
) -> Dictionary:
	var trips := _trip_count_for_group(group)
	var legs := trips * 2 - 1
	var entry_ticks := (
		_entry_ticks_for(plan, pickup_world, false)
		if not plan.is_empty()
		else (BaggageShuttle.ENTRY_TICKS if shuttle_can_dispatch.is_valid() else 0)
	)
	var step_ticks := BaggageShuttle.TRANSFER_LEG_TICKS
	var min_needed := entry_ticks + step_ticks
	var avail := (
		(doors_close - tick - travel - BaggageShuttle.UNLOAD_TICKS)
		if doors_close >= 0
		else entry_ticks + legs * step_ticks + 1
	)
	if avail <= min_needed:
		return {
			"ok": false,
			"entry_ticks": entry_ticks,
			"step_ticks": step_ticks,
			"transfer_span": 0,
		}
	var transfer_avail := avail - 1 - entry_ticks
	var transfer_span := mini(transfer_avail, legs * step_ticks)
	return {
		"ok": true,
		"entry_ticks": entry_ticks,
		"step_ticks": step_ticks,
		"transfer_span": transfer_span,
	}


func _start_shuttle(
	cart_id: int,
	flight_id: String,
	stand: Dictionary,
	plan: Dictionary,
	group: Array[Bag],
) -> void:
	var sorted := group.duplicate()
	sorted.sort_custom(
		func(a: Bag, b: Bag) -> bool:
			return a.rest_tick < b.rest_tick or (a.rest_tick == b.rest_tick and a.id < b.id)
	)
	if sorted.size() > BaggageViews.MAX_CART_BAGS:
		sorted = sorted.slice(0, BaggageViews.MAX_CART_BAGS)
	var doors_close := flights.doors_close_tick(flight_id)
	var travel: int = plan["travel"]
	var first_end := grid.cell_to_world(sorted[0].cell)
	first_end.y = BaggageShuttle.ground_y(grid, first_end)
	var sched := _estimate_schedule(sorted, travel, doors_close, plan, first_end)
	var entry_ticks: int = sched["entry_ticks"]
	var step_ticks: int = sched["step_ticks"]
	var transfer_span: int = sched["transfer_span"]
	var shuttle := BaggageShuttle.new()
	shuttle.id = _next_shuttle_id
	_next_shuttle_id += 1
	shuttle.cart_id = cart_id
	shuttle.bay_door_id = int(plan["bay_door_id"])
	shuttle.flight = flight_id
	shuttle.load_start_tick = tick
	shuttle.transfer_start_tick = tick + entry_ticks
	shuttle.load_step_ticks = step_ticks
	var planned_start := shuttle.transfer_start_tick + maxi(step_ticks, transfer_span)
	if doors_close >= 0:
		var cutoff := doors_close - LOAD_LEAD_TICKS
		var deadline := doors_close - travel - BaggageShuttle.UNLOAD_TICKS - 1
		if tick < cutoff:
			planned_start = mini(deadline, maxi(planned_start, cutoff))
		else:
			planned_start = mini(deadline, planned_start)
	else:
		planned_start = maxi(planned_start, tick + 100)
	shuttle.start_tick = maxi(shuttle.transfer_start_tick + step_ticks, planned_start)
	shuttle.arrive_tick = shuttle.start_tick + travel
	shuttle.unload_tick = shuttle.arrive_tick + BaggageShuttle.UNLOAD_TICKS
	shuttle.return_tick = shuttle.unload_tick + travel
	shuttle.origin_world = plan["origin"]
	shuttle.origin_yaw = float(plan["origin_yaw"])
	shuttle.target_world = plan["target"]
	shuttle.target_yaw = StandPlacement.SIDE_YAW[StandPlacement.side_of(stand)]
	shuttle.pickup_world = first_end
	shuttle.bay_inside_world = plan["bay_inside"]
	shuttle.bay_door_world = plan["bay_door"]
	shuttle.bay_outside_world = plan["bay_outside"]
	shuttle.waypoints = (plan["route"] as Array[Vector3]).duplicate()
	for bag: Bag in sorted:
		shuttle.pending_bag_ids.append(bag.id)
	if entry_ticks > 0:
		shuttle.phase = BaggageShuttle.Phase.TO_BAG_ROOM
		shuttle.next_load_tick = shuttle.transfer_start_tick
	else:
		_start_transfer_out(shuttle)
	_shuttles.append(shuttle)
	_shuttle_by_id[shuttle.id] = shuttle
	shuttle_dispatched.emit(shuttle.id, flight_id, cart_id)


func _settle(bag: Bag, loaded: bool, cause: Bag.Cause, at_tick: int) -> void:
	if bag.is_settled():
		push_error("BaggageSim: bag %d is already settled" % bag.id)
		return
	var reason_label := "" if loaded else _miss_reason_label(bag, cause)
	bag.shuttle_id = 0
	bag.state = Bag.State.LOADED if loaded else Bag.State.MISSED
	bag.cause = cause
	bag.outcome_tick = at_tick
	var result: Dictionary = results.get(bag.flight, {"loaded": 0, "missed": 0, "causes": {}})
	if loaded:
		loaded_total += 1
		result["loaded"] += 1
		if (
			_wallet != null
			and PriceTable.CHECKED_BAG_BONUS > 0
			and _wallet.can_credit(PriceTable.CHECKED_BAG_BONUS, Wallet.Category.FEES)
		):
			_wallet.credit(PriceTable.CHECKED_BAG_BONUS, Wallet.Category.FEES)
	else:
		missed_total += 1
		result["missed"] += 1
		var key := Bag.CAUSE_NAMES[cause]
		result["causes"][key] = result["causes"].get(key, 0) + 1
		var per_flight: Dictionary = flight_miss_reasons.get(bag.flight, {})
		per_flight[reason_label] = int(per_flight.get(reason_label, 0)) + 1
		flight_miss_reasons[bag.flight] = per_flight
	results[bag.flight] = result
	bag_settled.emit(bag.id, bag.passenger, bag.flight, loaded)


func _miss_reason_label(bag: Bag, cause: Bag.Cause) -> String:
	if cause == Bag.Cause.NO_BELT or cause == Bag.Cause.NO_ROUTE or cause == Bag.Cause.LOST:
		return "Belt broken"
	if bag.state == Bag.State.IN_ROOM:
		if passengers != null and passengers.staff != null:
			if passengers.staff.count(StaffMember.Role.RAMP) == 0:
				return "No ramp agent"
		elif shuttle_can_dispatch.is_valid():
			var cart_id := _cart_for_bag(bag)
			if cart_id != 0 and not shuttle_can_dispatch.call(cart_id, bag.flight):
				return "No ramp agent"
	return "Too slow"


func _retire_settled() -> void:
	var kept: Array[Bag] = []
	for bag in _bags:
		if bag.is_settled() and tick - bag.outcome_tick >= SETTLED_KEEP_TICKS:
			_by_id.erase(bag.id)
		else:
			kept.append(bag)
	if kept.size() != _bags.size():
		_bags = kept


func _prune_results() -> void:
	if results.is_empty():
		return
	var live := flights.flight_ids()
	for flight_id in results.keys():
		if not live.has(flight_id):
			results.erase(flight_id)
			flight_miss_reasons.erase(flight_id)
