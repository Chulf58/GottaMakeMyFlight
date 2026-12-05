# gdlint:disable = max-public-methods
# gdlint:disable = max-file-lines
# LandsideSim is the one owner of the road, the curb and the car parks; the
# build tools' calls (build_*, remove_*, set_lot_closed and their counts) took
# it past the 20-method cap.
class_name LandsideSim
extends Node
## Cars and taxis on the fixed road past the terminal (decision
## landside-technical-design-arrival-bookings-landsidesim-vehic), as plain
## vehicle records on the authored 1-D lanes of a LandsideDefinition, in
## whole mm with a fixed gap between cars. It does not listen to the clock:
## PassengerSim's ArrivalBookings steps it once a tick, hands it new vehicles
## and takes the release events it returns.
##
## A car never jumps: between a lane and a curb berth or a parking slot it
## drives the berth's or slot's path (LandsidePaths), at most SPEED_MM a tick,
## in and out again. It lets its passengers out when it has pulled in, and a
## parked car pays the parking fee then, once.
##
## Each step, in order: leaving cars drive on (and are gone at their lane's
## end); in each car park, cars on their slot paths drive on (a car that has
## pulled in parks and lets its passengers out; one that has pulled out joins
## the lot's exit lane when it is clear), cars on the access lane drive to the
## gate, and when no car moves in the lot the oldest request goes next: the car
## at the gate pulls in (or, empty, turns round), or a parked car whose stay is
## over pulls out. Then the curb and road_in: a car in a berth lets held
## passengers out and, DWELL_TICKS after, pulls out when its way back onto the
## road is clear (_merge_clear()); then road_in and the berth paths drive as one
## road, front first, each car no closer than a gap behind the car ahead on the
## road line, whichever lane it is on. A car that means to park stops at its
## lot's turn and takes a free slot there, or, the lot being full, drives on to
## the curb (decision landside-congestion-a-jammed-curb-or-full-car-park-delays-pa).
## A car at the curb's stop takes the nearest free berth or queues. A lane is
## entered at its start only once the car last in it is a gap away, except
## road_in, whose queue runs on off the map (negative positions).
##
## Passengers get out only when the terminal has an entrance; until then
## they stay aboard in the berth or the parked car. A car whose passengers
## all missed their flight while it drove pulls through a berth at once,
## turns round at a car park's gate, or, already in the car park, pulls out
## of its slot without paying. Parked cars stay 1 to 3 game days (decision
## landside-parking-stay-a-parked-car-stays-1-3-game-days-while), drawn from
## the sim RNG when they park.

## A car parked and its fee was credited.
signal parked(vehicle_id: int, lot: int)
## A car that meant to park found its lot full and drives on to the curb.
signal diverted(vehicle_id: int)
## A parked car's active arriving-passenger claims were invalidated before boarding.
signal pickup_claim_lost(vehicle_id: int, claimant_ids: Array[int])

## 10 m/s along a lane inside the precinct; 25 m/s on the outer highway.
const SPEED_MM := 500
const OUTER_ROAD_SPEED_MM := 1250
const OUTER_ROAD_X := 140.0
## Front to front: a 5 m car and 2 m between cars.
const GAP_MM := 7000
const CAR_GAP_MM := 7000
const BUS_CAR_GAP_MM := 11250
const BUS_BUS_GAP_MM := 15310
## Minimum headway down road_in before pipelining another PICKUP vehicle.
const PIPELINE_HEADWAY_MM := 40000
const MERGE_LEAD_MARGIN_MM := 2000
const BUS_STOP_APPROACH_GATE_MM := 8000
## How long a car stands in a curb berth once its passengers got out.
const DWELL_TICKS := 60
## Ticks between two passengers of one party stepping out. At the walking pace
## (PassengerSim.WALK_MM, 98 mm a tick) that is about 0.69 m, so they do not stand
## on one another (decision passenger-spacing-fixed-per-cause-standing-spots-
## staggered-unloading-ordered-files, part 2).
const RELEASE_GAP_TICKS := 7
## Tuning placeholder: the fee per car a surface lot or multi-storey car park
## earns when the car parks (decision
## landside-parking-houses-earn-a-parking-fee-per-car-paid-when, ruling 17fe639a).
const SURFACE_LOT_FEE := 20
const MULTI_STOREY_FEE := 35
const STAY_MIN_TICKS := GameCalendar.TICKS_PER_DAY
const STAY_MAX_TICKS := 3 * GameCalendar.TICKS_PER_DAY
## Minimum parked duration before an arriving passenger may claim a car (4.8 game hours).
const PARK_CLAIM_MIN_TICKS := 288 * GameCalendar.TICKS_PER_MINUTE
## Further ahead than any car can be.
const FAR_MM := 1 << 40
## How far before its first berth a curb's queue head stands: the starter
## curb's stop (LandsideCurb.stop_mm) is this far before its first berth, and a
## built curb bay's stop is as far before its own. A berth's path leaves the
## road line there.
const BERTH_APPROACH_MM := LandsidePaths.BERTH_APPROACH_MM

@export var definition: LandsideDefinition
## In a scene the parking fees go to its wallet; tests set `wallet`.
@export var finances: Finances

var wallet: Wallet
## Optional: terminal grid whose entrance doors decide lot walk distances.
var grid: BuildGrid
## The berth and slot paths of the definition.
var paths: LandsidePaths
## The tick of the last step.
var tick := 0
## Per lot spot: whether a car park stands there. A new game has none.
var lots_built: Array[bool] = []
## Per lot spot: which LandsideLotSpot.Kind is built there (pad default when unbuilt).
var lots_kind: Array[int] = []
## Per lot spot: whether the car park takes no new arrivals, so it drains
## (decision landside-technical-design-arrival-bookings-landsidesim-vehic,
## point 7). Cars already on its lanes park and leave as usual.
var lots_closed: Array[bool] = []
## Per lot spot: the price it was built for, 0 when free or not built; what a
## removal refunds a share of.
var lots_paid: Array[int] = []
## Per curb spot: whether a curb bay stands there, and its price as above.
var curbs_built: Array[bool] = []
var curbs_paid: Array[int] = []
## Per lot spot: daily totals reset on game day rollover (inspect card only).
var lot_earned_today: Array[int] = []
var lot_parked_today: Array[int] = []
var lot_diverted_today: Array[int] = []
## The bookings the last step() kept aboard for want of budget, in order.
var denied: Array[int] = []
## Vehicle id -> true: the vehicles the last step() kept waiting for the line
## outside the entrance (its budget): one with a passenger denied; one still
## in its unload gap that was kept on the step before (`kept`); one queued at
## the stop for a berth while a berth it could take holds one of those; and one held back
## on the road a gap behind one of those. Rebuilt every step, so a car is kept
## only while the hold lasts.
var line_held := {}
## Pickups boarded at the curb during the last step(), {"vehicle": id, "passengers": ids}.
var picked_up: Array[Dictionary] = []

var _stats_day := -1
var _curb_waiters: Array[int] = []
var _bus_waiters: Array[int] = []
var _bus_stop_holder := 0

var _vehicles: Array[LandsideVehicle] = []
## The doors-close tick of each booking aboard's flight, as step() was given.
var _closes := {}
## The step's release budget left (step()); -1 for none.
var _budget := -1
var _by_id := {}
var _next_id := 1
## Derived from the vehicles: the vehicle holding each curb berth (pulling in,
## standing, or pulling out until it is back on the road line), or 0.
var _berths: Array[int] = []
## Derived: where along road_in each berth stands, in mm.
var _berth_mm: Array[int] = []
## Derived: per lot spot, the vehicle holding each slot (driving to it or
## parked in it), or 0.
var _slots: Array = []
var _road_in_mm := 0
var _road_out_mm := 0
var _bus_road_out_mm := 0
var _access_mm: Array[int] = []
var _exit_mm: Array[int] = []


func _ready() -> void:
	if finances != null:
		wallet = finances.wallet
	if definition == null:
		push_error("LandsideSim: no definition is set, so no car can arrive")
		return
	if lots_built.is_empty():
		use_definition(definition)


## Takes `with_definition` and starts empty: no vehicles and no lot built.
## Returns false (with an error) when the definition cannot be driven.
func use_definition(with_definition: LandsideDefinition) -> bool:
	var problem := with_definition.problem()
	if problem != "":
		push_error("LandsideSim: %s" % problem)
		return false
	definition = with_definition
	paths = LandsidePaths.new(definition)
	_road_in_mm = LandsideDefinition.length_mm(definition.road_in)
	_road_out_mm = LandsideDefinition.length_mm(definition.road_out)
	_bus_road_out_mm = LandsideDefinition.length_mm(paths.bus_road_out)
	_access_mm.clear()
	_exit_mm.clear()
	for spot in definition.lots:
		_access_mm.append(LandsideDefinition.length_mm(spot.access))
		_exit_mm.append(LandsideDefinition.length_mm(spot.exit))
	lots_built.assign(_filled(definition.lots.size(), false))
	lots_kind.assign(_default_lot_kinds(definition))
	lots_closed.assign(_filled(definition.lots.size(), false))
	lots_paid.assign(_filled(definition.lots.size(), 0))
	curbs_built.assign(_filled(definition.curb_spots.size(), false))
	curbs_paid.assign(_filled(definition.curb_spots.size(), 0))
	lot_earned_today.assign(_filled(definition.lots.size(), 0))
	lot_parked_today.assign(_filled(definition.lots.size(), 0))
	lot_diverted_today.assign(_filled(definition.lots.size(), 0))
	_stats_day = -1
	_vehicles.clear()
	_by_id.clear()
	_next_id = 1
	_rederive()
	return true


## Puts a car park of `kind` (-1 for the pad's default) on lot spot `spot`,
## bought for `paid`. False (with an error) for an unknown spot, invalid kind,
## or one already built.
func build_lot(spot: int, paid := 0, kind := -1) -> bool:
	if spot < 0 or spot >= lots_built.size() or lots_built[spot]:
		push_error("LandsideSim.build_lot: spot %d is unknown or built" % spot)
		return false
	var chosen := definition.lots[spot].kind if kind < 0 else kind
	if chosen != LandsideLotSpot.Kind.SURFACE and chosen != LandsideLotSpot.Kind.MULTI_STOREY:
		push_error("LandsideSim.build_lot: unknown kind %d" % chosen)
		return false
	lots_built[spot] = true
	lots_paid[spot] = paid
	lots_kind[spot] = chosen
	_apply_lot_kind(spot, chosen as LandsideLotSpot.Kind)
	return true


## Takes the car park off lot spot `spot`. Refused (false, nothing changed)
## while any car is on its lanes or parked, or when none stands there.
func remove_lot(spot: int) -> bool:
	if spot < 0 or spot >= lots_built.size() or not lots_built[spot] or lot_cars(spot) > 0:
		return false
	lots_built[spot] = false
	lots_closed[spot] = false
	lots_paid[spot] = 0
	var fallback := definition.lots[spot].kind
	lots_kind[spot] = fallback
	_apply_lot_kind(spot, fallback)
	lot_earned_today[spot] = 0
	lot_parked_today[spot] = 0
	lot_diverted_today[spot] = 0
	return true


## Closes the built car park `spot` to new arrivals, or opens it again. False
## for an unknown or unbuilt spot.
func set_lot_closed(spot: int, closed: bool) -> bool:
	if spot < 0 or spot >= lots_built.size() or not lots_built[spot]:
		return false
	lots_closed[spot] = closed
	return true


## How many cars are on lot spot `spot`'s lanes or parked in it.
func lot_cars(spot: int) -> int:
	var count := 0
	for v in _vehicles:
		if v.lot == spot:
			count += 1
	return count


## Whether lot spot `spot` takes new arrivals: built and not closed.
func lot_open(spot: int) -> bool:
	return lots_built[spot] and not lots_closed[spot]


## The LandsideLotSpot.Kind currently active on pad `spot` (its default when unbuilt).
func lot_kind(spot: int) -> LandsideLotSpot.Kind:
	if spot >= 0 and spot < lots_kind.size():
		return lots_kind[spot] as LandsideLotSpot.Kind
	return LandsideLotSpot.Kind.SURFACE


## The active LandsideLotSpot geometry for pad `spot`.
func lot_spot(spot: int) -> LandsideLotSpot:
	if paths != null and spot >= 0 and spot < paths.lots.size():
		return paths.lots[spot]
	return definition.lots[spot]


## Puts a curb bay on curb spot `spot`, bought for `paid`; its berths join the
## curb. False (with an error) for an unknown spot or one already built.
func build_curb(spot: int, paid := 0) -> bool:
	if spot < 0 or spot >= curbs_built.size() or curbs_built[spot]:
		push_error("LandsideSim.build_curb: spot %d is unknown or built" % spot)
		return false
	curbs_built[spot] = true
	curbs_paid[spot] = paid
	return true


## Takes the curb bay off curb spot `spot`. Refused (false, nothing changed)
## while a car is on the path of one of its berths, or when none stands there.
func remove_curb(spot: int) -> bool:
	if spot < 0 or spot >= curbs_built.size() or not curbs_built[spot] or curb_cars(spot) > 0:
		return false
	curbs_built[spot] = false
	curbs_paid[spot] = 0
	return true


## How many cars are on the paths of curb spot `spot`'s berths: pulling in,
## standing or pulling out.
func curb_cars(spot: int) -> int:
	var count := 0
	for v in _vehicles:
		if v.lane == LandsideVehicle.Lane.BERTH and definition.berth_spot(v.stop) == spot:
			count += 1
	return count


## The free slots of lot spot `spot`: neither reserved nor parked in.
func free_slots(spot: int) -> int:
	return (_slots[spot] as Array).count(0) if lots_built[spot] else 0


## How many spaces in lot spot `spot` are occupied or reserved.
func lot_occupied(spot: int) -> int:
	if spot < 0 or spot >= lots_built.size() or not lots_built[spot]:
		return 0
	return lot_spot(spot).slots.size() - free_slots(spot)


## What a car of `intent` will do: PARK only while some car park is open.
func resolve_intent(intent: LandsideVehicle.Intent) -> LandsideVehicle.Intent:
	if intent == LandsideVehicle.Intent.PARK and _lot_for(0) < 0:
		return LandsideVehicle.Intent.DROP
	return intent


## Ticks from entering road_in to letting the passengers out, on a free road
## and with the berths and slots as they are now: to the curb's stop and in
## along the path of the nearest built berth from `stop` (`_nearest_berth()`,
## because a curb dwell lasts 60 ticks while the inbound road drive is 300+
## ticks), or to the turn of the lot a new car would take (_lot_for(): the
## first open lot with a free slot), along its access lane and in along its
## lowest free slot's path. Each leg ends on a tick of its own, as the car
## changes lane there. A car handed over that long before its unload tick gets
## out no earlier than it.
func lead_ticks(intent: LandsideVehicle.Intent) -> int:
	return lead_ticks_for(LandsideVehicle.Kind.CAR, intent)


## Free-road lead ticks from road_in entry to unload/stop for `kind` and `intent`.
func lead_ticks_for(kind: LandsideVehicle.Kind, intent: LandsideVehicle.Intent) -> int:
	if (
		kind == LandsideVehicle.Kind.BUS
		and definition != null
		and definition.bus_stop != null
		and not paths.bus_stop_path.is_empty()
	):
		return (
			_road_in_ticks(paths.bus_stop_split, true)
			+ _ticks(paths.bus_stop_stand - paths.bus_stop_split)
		)
	var spot := _lot_for(0)
	if resolve_intent(intent) == LandsideVehicle.Intent.PARK:
		var slot := maxi((_slots[spot] as Array).find(0), 0)
		return (
			_road_in_ticks(lot_spot(spot).branch_mm)
			+ _ticks(_access_mm[spot])
			+ _ticks(paths.slot_stand[spot][slot] - _access_mm[spot])
		)
	var stop := curb_stop_mm()
	var berth := _nearest_berth(stop)
	if berth < 0:
		return _road_in_ticks(stop)
	return _road_in_ticks(stop) + _ticks(paths.berth_stand[berth] - stop)


## Where the curb's queue head waits, in mm along road_in: the starter curb's
## stop, or, once a curb bay stands upstream of it, just before that bay's first
## berth. A car never reverses, so the stop is upstream of every berth a car
## takes there.
func curb_stop_mm() -> int:
	var stop := definition.curb.stop_mm
	for i in _berths.size():
		var spot := definition.berth_spot(i)
		if spot >= 0 and curbs_built[spot]:
			stop = mini(stop, _berth_mm[i] - BERTH_APPROACH_MM)
	return maxi(stop, 0)


## Where an Airport Bus waits upstream of all built curb bays on bus_road_in.
func bus_stop_mm() -> int:
	var stop := paths.bay_split[0] if not paths.bay_split.is_empty() else curb_stop_mm()
	@warning_ignore("integer_division")
	for k in definition.berth_count() / 2:
		if (
			k < paths.bay_path.size()
			and not paths.bay_path[k].is_empty()
			and _berth_built(k * 2)
			and _berth_built(k * 2 + 1)
		):
			stop = mini(stop, paths.bay_split[k])
	return maxi(stop, 0)


## A new vehicle carrying `bookings` enters road_in behind the last car
## there (off the map while the queue reaches the start). Returns its id.
func add_vehicle(
	kind: LandsideVehicle.Kind,
	intent: LandsideVehicle.Intent,
	bookings: Array[int],
	to_bus_stop := false
) -> int:
	var v := LandsideVehicle.new()
	v.id = _next_id
	_next_id += 1
	v.kind = kind
	v.intent = resolve_intent(intent)
	v.to_bus_stop = (
		to_bus_stop
		or (
			kind == LandsideVehicle.Kind.BUS
			and v.intent != LandsideVehicle.Intent.PICKUP
			and definition != null
			and definition.bus_stop != null
		)
	)
	v.bookings = bookings.duplicate()
	v.lane = LandsideVehicle.Lane.ROAD_IN
	v.pos_mm = 0
	for other in _members(LandsideVehicle.Lane.ROAD_IN, -1):
		v.pos_mm = mini(v.pos_mm, other.pos_mm - gap_between(other.kind, v.kind))
	v.stage = LandsideVehicle.Stage.DRIVE
	v.stage_tick = tick
	_vehicles.append(v)
	_by_id[v.id] = v
	return v.id


## A booking that left the vehicle without getting out (its flight closed).
## A car emptied on road_in no longer means to park: it never turns into a
## lot, so it reserves no slot and pays nothing.
func drop_booking(vehicle_id: int, booking_id: int) -> void:
	var v: LandsideVehicle = _by_id.get(vehicle_id)
	if v == null or not v.bookings.has(booking_id):
		push_error("LandsideSim: vehicle %d does not carry booking %d" % [vehicle_id, booking_id])
		return
	v.bookings.erase(booking_id)
	if v.bookings.is_empty():
		v.release_wait = 0
	if v.bookings.is_empty() and v.lane == LandsideVehicle.Lane.ROAD_IN:
		if v.intent != LandsideVehicle.Intent.PICKUP:
			v.intent = LandsideVehicle.Intent.DROP


## Number of curb berths currently built (starter curb plus built curb bays).
func built_berth_count() -> int:
	var count := 0
	for i in _berths.size():
		if _berth_built(i):
			count += 1
	return count


## Whether berth `berth` exists and its curb spot is built.
func is_berth_built(berth: int) -> bool:
	return berth >= 0 and berth < _berths.size() and _berth_built(berth)


## Active curb PICKUP vehicles currently on road_in or in a curb berth (excluding leaving).
func active_pickup_vehicles() -> int:
	var count := 0
	for v in _vehicles:
		if v.intent != LandsideVehicle.Intent.PICKUP or v.to_bus_stop:
			continue
		if v.lane == LandsideVehicle.Lane.ROAD_IN:
			count += 1
		elif v.lane == LandsideVehicle.Lane.BERTH and v.stage != LandsideVehicle.Stage.LEAVE:
			count += 1
	return count


## Alias kept for callers checking active curb PICKUP vehicles.
func active_pickup_taxis() -> int:
	return active_pickup_vehicles()


## Remaining passenger capacity across inbound curb PICKUP vehicles not yet dwelling at the curb.
func inbound_pickup_capacity() -> int:
	var cap := 0
	for v in _vehicles:
		if v.intent != LandsideVehicle.Intent.PICKUP or v.to_bus_stop:
			continue
		var inbound := (
			v.lane == LandsideVehicle.Lane.ROAD_IN
			or (v.lane == LandsideVehicle.Lane.BERTH and v.stage == LandsideVehicle.Stage.DRIVE)
		)
		if inbound:
			cap += maxi(int(LandsideVehicle.MAX_PARTY[v.kind]) - v.pickup_boarded, 0)
	return cap


## Remaining passenger capacity across inbound Starter Bus Stop PICKUP buses not yet dwelling.
func inbound_bus_pickup_capacity() -> int:
	var cap := 0
	for v in _vehicles:
		if v.intent != LandsideVehicle.Intent.PICKUP or not v.to_bus_stop:
			continue
		var inbound := (
			v.lane == LandsideVehicle.Lane.ROAD_IN
			or (v.lane == LandsideVehicle.Lane.BUS_STOP and v.stage == LandsideVehicle.Stage.DRIVE)
		)
		if inbound:
			cap += maxi(int(LandsideVehicle.MAX_PARTY[v.kind]) - v.pickup_boarded, 0)
	return cap


## Whether spawning a Starter Bus Stop PICKUP bus is currently allowed (independent of car berths).
func can_spawn_bus_pickup() -> bool:
	if definition == null or definition.bus_stop == null:
		return false
	var active := 0
	for v in _vehicles:
		if v.intent != LandsideVehicle.Intent.PICKUP or not v.to_bus_stop:
			continue
		if (
			v.lane == LandsideVehicle.Lane.ROAD_IN
			or (v.lane == LandsideVehicle.Lane.BUS_STOP and v.stage != LandsideVehicle.Stage.LEAVE)
		):
			active += 1
	if active == 0:
		return true
	if active >= 2:
		return false
	return _min_road_in_pickup_mm(true) >= PIPELINE_HEADWAY_MM


## Whether spawning another curb PICKUP car/taxi preserves DROP priority while pipelining.
func can_spawn_pickup_vehicle() -> bool:
	var berths := built_berth_count()
	if berths <= 0:
		return false
	var reserved := _active_pickup_berths_reserved()
	var base_cap := maxi(1, berths - 1)
	if reserved < base_cap:
		return true
	var max_pipeline := maxi(3, berths)
	if reserved >= max_pipeline:
		return false
	if _active_drop_curb_count() >= berths:
		return false
	return _min_road_in_pickup_mm() >= PIPELINE_HEADWAY_MM


## Alias kept for existing callers/tests.
func can_spawn_pickup_taxi() -> bool:
	return can_spawn_pickup_vehicle()


## Whether spawning an Airport Bus for a curb crowd preserves DROP priority.
func can_spawn_pickup_bus() -> bool:
	var berths := built_berth_count()
	if berths < 2 or not _has_built_bay():
		return false
	var buses := _active_pickup_buses()
	if berths < 4:
		var clear_for_starter := (
			buses == 0
			and _active_drop_curb_count() == 0
			and (active_pickup_vehicles() == 0 or _min_road_in_pickup_mm() >= PIPELINE_HEADWAY_MM)
		)
		return clear_for_starter
	if _active_pickup_berths_reserved() + 2 > berths - 1:
		return false
	return buses == 0 or _min_road_in_pickup_mm() >= PIPELINE_HEADWAY_MM


func _has_built_bay() -> bool:
	@warning_ignore("integer_division")
	for k in definition.berth_count() / 2:
		var b0 := k * 2
		if (
			_berth_built(b0)
			and _berth_built(b0 + 1)
			and definition.berth_spot(b0) == definition.berth_spot(b0 + 1)
		):
			return true
	return false


func _active_pickup_buses() -> int:
	var count := 0
	for v in _vehicles:
		if (
			v.intent != LandsideVehicle.Intent.PICKUP
			or v.kind != LandsideVehicle.Kind.BUS
			or v.to_bus_stop
		):
			continue
		if v.lane == LandsideVehicle.Lane.ROAD_IN:
			count += 1
		elif v.lane == LandsideVehicle.Lane.BERTH and v.stage != LandsideVehicle.Stage.LEAVE:
			count += 1
	return count


func _active_pickup_berths_reserved() -> int:
	var reserved := 0
	for v in _vehicles:
		if v.intent != LandsideVehicle.Intent.PICKUP or v.to_bus_stop:
			continue
		if (
			v.lane == LandsideVehicle.Lane.ROAD_IN
			or (v.lane == LandsideVehicle.Lane.BERTH and v.stage != LandsideVehicle.Stage.LEAVE)
		):
			reserved += 2 if v.kind == LandsideVehicle.Kind.BUS else 1
	return reserved


func _active_drop_curb_count() -> int:
	var count := 0
	for v in _vehicles:
		if v.intent == LandsideVehicle.Intent.PICKUP or v.to_bus_stop:
			continue
		if v.lane == LandsideVehicle.Lane.ROAD_IN and v.intent == LandsideVehicle.Intent.DROP:
			count += 1
		elif v.lane == LandsideVehicle.Lane.BERTH and v.stage != LandsideVehicle.Stage.LEAVE:
			count += 1
	return count


func _min_road_in_pickup_mm(for_bus_stop := false) -> int:
	var min_mm := FAR_MM
	for v in _vehicles:
		if (
			v.intent == LandsideVehicle.Intent.PICKUP
			and v.to_bus_stop == for_bus_stop
			and v.lane == LandsideVehicle.Lane.ROAD_IN
		):
			min_mm = mini(min_mm, v.pos_mm)
	return min_mm


## Oldest unclaimed PARKED vehicle past PARK_CLAIM_MIN_TICKS (ties by id), or null.
func eligible_parked_car() -> LandsideVehicle:
	var best: LandsideVehicle = null
	for v in _vehicles:
		if (
			v.stage != LandsideVehicle.Stage.PARKED
			or not v.bookings.is_empty()
			or not v.claimants.is_empty()
			or v.pickup_ready
		):
			continue
		if v.lot < 0 or v.lot >= lots_built.size() or not lots_built[v.lot]:
			continue
		if tick - v.stage_tick < PARK_CLAIM_MIN_TICKS:
			continue
		if (
			best == null
			or v.stage_tick < best.stage_tick
			or (v.stage_tick == best.stage_tick and v.id < best.id)
		):
			best = v
	return best


## Claims the oldest eligible PARKED car for arriving `passenger_id`, or returns null.
func claim_parked_car(passenger_id: int) -> LandsideVehicle:
	var v := eligible_parked_car()
	if v == null:
		return null
	v.claimants.append(passenger_id)
	return v


## Releases `passenger_id`'s claim on `vehicle_id` if present.
func release_claim(vehicle_id: int, passenger_id: int) -> void:
	var v: LandsideVehicle = _by_id.get(vehicle_id)
	if v == null:
		return
	v.claimants.erase(passenger_id)


## Boards `passenger_id` into claimed PARKED car `vehicle_id` so it pulls out via _grant().
func board_parked_car(vehicle_id: int, passenger_id: int) -> bool:
	var v: LandsideVehicle = _by_id.get(vehicle_id)
	if (
		v == null
		or v.stage != LandsideVehicle.Stage.PARKED
		or not v.claimants.has(passenger_id)
		or v.lot < 0
		or v.lot >= lots_built.size()
		or not lots_built[v.lot]
	):
		return false
	v.claimants.erase(passenger_id)
	if v.claimants.is_empty():
		v.pickup_ready = true
		v.stage_tick = tick
	return true


func vehicle_ids() -> Array[int]:
	var ids: Array[int] = []
	for v in _vehicles:
		ids.append(v.id)
	return ids


func get_vehicle(id: int) -> LandsideVehicle:
	return _by_id.get(id)


## One tick at `now`. Returns the release events in order, each
## {"vehicle": id, "bookings": Array[int], "walk": Array[Vector3]}: the
## bookings whose passengers got out and the walk from where they stepped out.
## With `can_release` false nobody gets out. A party gets out one passenger at
## a time, RELEASE_GAP_TICKS apart, and the rest stay aboard, unless the stagger
## would run to the doors-close tick of their flight (`closes`: booking id to
## that tick, for the bookings aboard), when they all get out at once. An empty
## `closes` means no doors-close limit; a booking aboard missing from a non-empty
## one is an error and gets its party out at once. `rng` draws parked stays.
## `budget`, when 0 or more, is how many passengers may get out this tick in
## all (the free places of the line outside the entrance, EntranceLine): one
## each, in the order the vehicles let passengers out, so a party of four
## with one place lets one out, and the doors-close rush never gets past it.
## A booking that would have got out without the budget is listed in `denied`
## until the next step, and its vehicle in `line_held`. `kept` holds the
## vehicles kept for the line on the step before (line_held as it was then).
func step(
	now: int,
	can_release: bool,
	rng: RandomNumberGenerator,
	closes := {},
	budget := -1,
	kept := {},
	curb_waiters: Array[int] = [],
	bus_waiters: Array[int] = []
) -> Array[Dictionary]:
	tick = now
	_sync_stats_day(now)
	_closes = closes
	_budget = budget
	_curb_waiters = curb_waiters.duplicate()
	_bus_waiters = bus_waiters.duplicate()
	denied.clear()
	line_held.clear()
	picked_up.clear()
	var released: Array[Dictionary] = []
	for v in _vehicles:
		v.release_wait = maxi(v.release_wait - 1, 0)
		# Between two passengers getting out, a car kept for the line is still
		# kept: the rest of its party were refused a place.
		if kept.has(v.id) and not v.bookings.is_empty() and v.release_wait > 0:
			line_held[v.id] = true
	_step_leaving()
	for spot in definition.lots.size():
		_step_lot(spot, can_release, released, rng)
	_step_bus_stop(can_release, released)
	_step_curb(can_release, released)
	return released


## Where the vehicle stands, in world space.
func world_position(v: LandsideVehicle) -> Vector3:
	var is_bus := v.kind == LandsideVehicle.Kind.BUS
	return LandsideDefinition.point_at(paths.path(v.lane, v.lot, v.stop, is_bus), v.pos_mm)


## The flat direction the vehicle faces.
func heading(v: LandsideVehicle) -> Vector3:
	return paths.facing(v.lane, v.lot, v.stop, v.pos_mm, v.kind == LandsideVehicle.Kind.BUS)


## JSON-safe state, with the bookings PassengerSim keeps (`bookings`) and
## the passengers' tick. Reads only.
func to_snapshot(bookings: ArrivalBookings, at_tick: int) -> Dictionary:
	return LandsideSnapshot.save(self, _vehicles, _next_id, bookings, at_tick)


## Restores a to_snapshot() dictionary into this sim and `bookings`. Pushes an
## error and returns false, changing neither, when it is refused.
func from_snapshot(data: Dictionary, bookings: ArrivalBookings) -> bool:
	var loaded := LandsideSnapshot.load(data, definition)
	if loaded.has("error"):
		push_error("LandsideSim.from_snapshot: %s" % loaded["error"])
		return false
	tick = loaded["tick"]
	lots_built = loaded["lots_built"]
	lots_kind = loaded["lots_kind"]
	lots_closed = loaded["lots_closed"]
	lots_paid = loaded["lots_paid"]
	curbs_built = loaded["curbs_built"]
	curbs_paid = loaded["curbs_paid"]
	_vehicles = loaded["vehicles"]
	_next_id = loaded["next_vehicle_id"]
	_by_id.clear()
	for v in _vehicles:
		_by_id[v.id] = v
	for spot in definition.lots.size():
		var active_kind := (
			lots_kind[spot] as LandsideLotSpot.Kind
			if lots_built[spot]
			else definition.lots[spot].kind
		)
		var active := definition.lot_for_kind(spot, active_kind)
		paths.set_lot(spot, active)
		_access_mm[spot] = LandsideDefinition.length_mm(active.access)
		_exit_mm[spot] = LandsideDefinition.length_mm(active.exit)
	lot_earned_today.assign(_filled(definition.lots.size(), 0))
	lot_parked_today.assign(_filled(definition.lots.size(), 0))
	lot_diverted_today.assign(_filled(definition.lots.size(), 0))
	_bus_road_out_mm = LandsideDefinition.length_mm(paths.bus_road_out)
	_stats_day = GameCalendar.day_of(tick, _clock_epoch())
	_rederive()
	bookings.restore(loaded)
	return true


func _step_leaving() -> void:
	var merging_buses: Array[Array] = []
	for v in _vehicles:
		if v.stage != LandsideVehicle.Stage.LEAVE:
			continue
		if v.lane == LandsideVehicle.Lane.BUS_STOP:
			merging_buses.append([_leave_out_axis(v), v.kind, paths.bus_stop_end - v.pos_mm])
		elif v.lane == LandsideVehicle.Lane.BERTH and v.kind == LandsideVehicle.Kind.BUS:
			@warning_ignore("integer_division")
			var rem := paths.bay_end[v.stop / 2] - v.pos_mm
			merging_buses.append([_leave_out_axis(v), v.kind, rem])
	var lanes := [[LandsideVehicle.Lane.ROAD_OUT, -1, _road_out_mm]]
	for spot in definition.lots.size():
		lanes.append([LandsideVehicle.Lane.LOT_EXIT, spot, _exit_mm[spot]])
	for entry in lanes:
		var is_road_out: bool = entry[0] == LandsideVehicle.Lane.ROAD_OUT
		var members := _members(entry[0], entry[1])
		if is_road_out:
			members.sort_custom(
				func(a: LandsideVehicle, b: LandsideVehicle) -> bool:
					var ax := paths.road_out_axis(a.pos_mm, a.kind == LandsideVehicle.Kind.BUS)
					var bx := paths.road_out_axis(b.pos_mm, b.kind == LandsideVehicle.Kind.BUS)
					return a.id < b.id if ax == bx else ax > bx
			)
		var leader := FAR_MM
		var leader_kind := LandsideVehicle.Kind.CAR
		for v in members:
			var is_bus := v.kind == LandsideVehicle.Kind.BUS
			var gap := gap_between(leader_kind, v.kind)
			var cap_mm := (
				paths.axis_to_road_out(leader - gap, is_bus)
				if is_road_out and leader < FAR_MM
				else leader - gap
			)
			if is_road_out:
				var v_axis := paths.road_out_axis(v.pos_mm, is_bus)
				for mb in merging_buses:
					var b_axis: int = mb[0]
					var b_kind: LandsideVehicle.Kind = mb[1]
					var b_rem: int = mb[2]
					var margin := 0 if b_rem <= SPEED_MM else MERGE_LEAD_MARGIN_MM
					if b_axis > v_axis + margin:
						cap_mm = mini(
							cap_mm,
							paths.axis_to_road_out(b_axis - gap_between(b_kind, v.kind), is_bus)
						)
			v.pos_mm = maxi(v.pos_mm, mini(v.pos_mm + _step_speed(v), cap_mm))
			var end_mm: int = _bus_road_out_mm if is_road_out and is_bus else entry[2]
			if v.pos_mm >= end_mm:
				_remove(v)
				leader = FAR_MM
			else:
				leader = paths.road_out_axis(v.pos_mm, is_bus) if is_road_out else v.pos_mm
				leader_kind = v.kind


## One car park: its slot paths, its access lane, then the requests to move.
## In- and outbound cars share the aisle and the ramps, so they never move at
## once, and one car pulls out at a time; cars pulling in follow each other a
## gap apart from the gate and never stop on the way, so several may.
func _step_lot(
	spot: int, can_release: bool, released: Array[Dictionary], rng: RandomNumberGenerator
) -> void:
	var moving_in := false
	var moving_out := false
	for v in _members(LandsideVehicle.Lane.SLOT, spot):
		match v.stage:
			LandsideVehicle.Stage.PARKED:
				if not v.bookings.is_empty() and can_release and v.release_wait == 0:
					_release(v, paths.lot_walk(spot, v.stop), released)
			LandsideVehicle.Stage.DRIVE:
				var stand := paths.slot_stand[spot][v.stop] as int
				v.pos_mm = mini(v.pos_mm + SPEED_MM, stand)
				if v.pos_mm < stand:
					moving_in = true
				else:
					_arrive_in_slot(v, can_release, released, rng)
			LandsideVehicle.Stage.LEAVE:
				var end := paths.end_of(v.lane, spot, v.stop)
				v.pos_mm = mini(v.pos_mm + SPEED_MM, end)
				if v.pos_mm == end and _lane_clear(LandsideVehicle.Lane.LOT_EXIT, spot):
					_enter(v, LandsideVehicle.Lane.LOT_EXIT, LandsideVehicle.Stage.LEAVE)
				else:
					moving_out = true
	var gate := _step_access(spot)
	if not moving_out:
		_grant(spot, gate, moving_in)


## Drives the access lane to the gate; returns the car waiting there, or null.
func _step_access(spot: int) -> LandsideVehicle:
	var end := _access_mm[spot]
	var leader := FAR_MM
	var waiting: LandsideVehicle = null
	for v in _members(LandsideVehicle.Lane.ACCESS, spot):
		var held := _drive(v, leader, end)
		leader = v.pos_mm
		if v.pos_mm < end:
			_set_moving(v, held)
			continue
		# At the gate it waits until it may go in (its request is its stage tick).
		_set_moving(v, true)
		waiting = v
	return waiting


## Lets the oldest request in car park `spot` move, while no car pulls out
## there: the car at the gate (`gate`, or null) since it reached it, or a
## parked car since its stay ended; ties by vehicle id. A car that would pull
## out waits for the cars `moving_in` to arrive, and so does a newer car at the
## gate, so a stream of arrivals cannot keep it in forever.
func _grant(spot: int, gate: LandsideVehicle, moving_in: bool) -> void:
	var best := gate
	var best_tick := gate.stage_tick if gate != null else FAR_MM
	for v in _members(LandsideVehicle.Lane.SLOT, spot):
		var due := (
			v.stage == LandsideVehicle.Stage.PARKED
			and v.bookings.is_empty()
			and (v.pickup_ready or (v.claimants.is_empty() and tick >= v.leave_tick))
		)
		var req_tick := v.stage_tick if v.pickup_ready else v.leave_tick
		if due and (req_tick < best_tick or (req_tick == best_tick and v.id < best.id)):
			best = v
			best_tick = req_tick
	if best == null:
		return
	# A car turning round at the gate leaves the way it came in: it waits too.
	var outbound := best.lane == LandsideVehicle.Lane.SLOT or best.bookings.is_empty()
	if outbound and moving_in:
		return
	if best.lane == LandsideVehicle.Lane.ACCESS:
		best.lane = LandsideVehicle.Lane.SLOT
		if best.bookings.is_empty():
			# Its passengers missed their flight on the way: it turns round.
			_slots[spot][best.stop] = 0
			best.stop = -1
			_set_stage(best, LandsideVehicle.Stage.LEAVE)
		else:
			_set_stage(best, LandsideVehicle.Stage.DRIVE)
		return
	_slots[spot][best.stop] = 0
	best.leave_tick = 0
	best.pickup_ready = false
	_set_stage(best, LandsideVehicle.Stage.LEAVE)


## A car that has pulled into its slot parks (the fee once) and lets its
## passengers out; an empty one is due to leave at once and pays nothing.
func _arrive_in_slot(
	v: LandsideVehicle, can_release: bool, released: Array[Dictionary], rng: RandomNumberGenerator
) -> void:
	if v.bookings.is_empty():
		v.leave_tick = maxi(tick, 1)
		_set_stage(v, LandsideVehicle.Stage.PARKED)
		return
	_park(v, rng)
	if can_release:
		_release(v, paths.lot_walk(v.lot, v.stop), released)


## The curb and road_in. First every car standing in a berth lets held
## passengers out or starts pulling out; then road_in and the berth paths
## drive as one road (_drive_road()).
func _step_curb(can_release: bool, released: Array[Dictionary]) -> void:
	var waiting := FAR_MM
	for v in _members(LandsideVehicle.Lane.BERTH, -1):
		if v.stage != LandsideVehicle.Stage.DWELL:
			continue
		if v.intent == LandsideVehicle.Intent.PICKUP:
			if (
				v.pickup_boarded > 0
				and tick - v.stage_tick < DWELL_TICKS
				and not _curb_waiters.is_empty()
			):
				_board_curb_pickup(v)
		elif not v.bookings.is_empty():
			if can_release and v.release_wait == 0:
				_release(v, [definition.berth_get_out(v.stop)], released)
				v.stage_tick = tick
			continue
		if tick - v.stage_tick < DWELL_TICKS:
			continue
		if _merge_clear(v):
			_set_stage(v, LandsideVehicle.Stage.LEAVE)
		else:
			waiting = mini(waiting, _berth_mm_of(v))
	_drive_road(waiting, can_release, released)


func _step_bus_stop(can_release: bool, released: Array[Dictionary]) -> void:
	if definition == null or definition.bus_stop == null or paths.bus_stop_path.is_empty():
		return
	for v in _members(LandsideVehicle.Lane.BUS_STOP, -1):
		if v.stage == LandsideVehicle.Stage.DRIVE:
			v.pos_mm = mini(v.pos_mm + SPEED_MM, paths.bus_stop_stand)
			if v.pos_mm < paths.bus_stop_stand:
				continue
			_set_stage(v, LandsideVehicle.Stage.DWELL)
			if v.intent == LandsideVehicle.Intent.PICKUP:
				if _board_bus_pickup(v) == 0:
					v.stage_tick = tick - DWELL_TICKS
			elif v.bookings.is_empty():
				v.stage_tick = tick - DWELL_TICKS
			elif can_release:
				_release(v, definition.bus_stop.get_out, released)
			continue
		if v.stage == LandsideVehicle.Stage.DWELL:
			if v.intent == LandsideVehicle.Intent.PICKUP:
				if (
					v.pickup_boarded > 0
					and tick - v.stage_tick < DWELL_TICKS
					and not _bus_waiters.is_empty()
				):
					_board_bus_pickup(v)
			elif not v.bookings.is_empty():
				if can_release and v.release_wait == 0:
					_release(v, definition.bus_stop.get_out, released)
					v.stage_tick = tick
				continue
			if tick - v.stage_tick < DWELL_TICKS:
				continue
			_set_stage(v, LandsideVehicle.Stage.LEAVE)
		if v.stage == LandsideVehicle.Stage.LEAVE:
			var end := paths.bus_stop_end
			var out_cap := end
			var enter_axis := paths.road_out_axis(0, true)
			var v_axis := _leave_out_axis(v)
			for o in _members(LandsideVehicle.Lane.ROAD_OUT, -1):
				var o_axis := paths.road_out_axis(o.pos_mm, o.kind == LandsideVehicle.Kind.BUS)
				if o_axis < v_axis - MERGE_LEAD_MARGIN_MM:
					continue
				var deficit := maxi(0, enter_axis + gap_between(o.kind, v.kind) - o_axis)
				out_cap = mini(out_cap, end - deficit)
			for o in _members(LandsideVehicle.Lane.BERTH, -1):
				if o.kind == LandsideVehicle.Kind.BUS and o.stage == LandsideVehicle.Stage.LEAVE:
					@warning_ignore("integer_division")
					var o_rem := paths.bay_end[o.stop / 2] - o.pos_mm
					if o_rem < end - v.pos_mm:
						out_cap = mini(out_cap, end - o_rem - BUS_BUS_GAP_MM)
			v.pos_mm = maxi(v.pos_mm, mini(v.pos_mm + SPEED_MM, out_cap))
			if v.pos_mm >= end and _lane_clear(LandsideVehicle.Lane.ROAD_OUT, -1, v.kind):
				_bus_stop_holder = 0
				_enter(v, LandsideVehicle.Lane.ROAD_OUT, LandsideVehicle.Stage.LEAVE)


func _drive_road(waiting: int, can_release: bool, released: Array[Dictionary]) -> void:
	var parallel := paths.has_parallel_forecourt()
	var pass_mm := paths.forecourt_pass_axis_mm()
	var road: Array[LandsideVehicle] = []
	for v in _vehicles:
		if v.lane == LandsideVehicle.Lane.ROAD_IN:
			road.append(v)
		elif (
			v.lane == LandsideVehicle.Lane.BERTH
			and (v.stage != LandsideVehicle.Stage.DWELL or v.kind == LandsideVehicle.Kind.BUS)
		):
			road.append(v)
	road.sort_custom(
		func(a: LandsideVehicle, b: LandsideVehicle) -> bool:
			var by_axis := _axis(a) - _axis(b)
			return a.id < b.id if by_axis == 0 else by_axis > 0
	)
	var car_leader := FAR_MM
	var car_leader_kind := LandsideVehicle.Kind.CAR
	var car_leader_held := false
	var bus_leader := FAR_MM
	var bus_leader_kind := LandsideVehicle.Kind.BUS
	var bus_leader_held := false
	var shared_leader := FAR_MM
	var shared_leader_kind := LandsideVehicle.Kind.CAR
	# Whether the car the next one keeps its gap behind is kept for the line.
	var shared_leader_held := false
	for v in road:
		var is_bus := v.kind == LandsideVehicle.Kind.BUS
		var is_parallel_bus := is_bus and v.lane == LandsideVehicle.Lane.ROAD_IN
		var leader := shared_leader
		var leader_kind := shared_leader_kind
		var leader_held := shared_leader_held
		if parallel:
			if is_parallel_bus:
				leader = bus_leader
				leader_kind = bus_leader_kind
				leader_held = bus_leader_held
				if (_axis(v) < pass_mm or shared_leader < pass_mm) and shared_leader < leader:
					leader = shared_leader
					leader_kind = shared_leader_kind
					leader_held = shared_leader_held
			else:
				leader = car_leader
				leader_kind = car_leader_kind
				leader_held = car_leader_held
				if _axis(v) < pass_mm and shared_leader < pass_mm and shared_leader < leader:
					leader = shared_leader
					leader_kind = shared_leader_kind
					leader_held = shared_leader_held
				if (
					is_bus
					and v.lane == LandsideVehicle.Lane.BERTH
					and v.stage == LandsideVehicle.Stage.DRIVE
					and bus_leader < leader
				):
					@warning_ignore("integer_division")
					if v.pos_mm <= paths.bay_split[v.stop / 2]:
						leader = bus_leader
						leader_kind = bus_leader_kind
						leader_held = bus_leader_held
		var next := leader
		if v.lane == LandsideVehicle.Lane.ROAD_IN:
			next = _drive_road_in(v, leader, leader_kind, waiting, leader_held)
		elif v.stage == LandsideVehicle.Stage.DWELL:
			next = _axis(v)
		elif v.stage == LandsideVehicle.Stage.DRIVE:
			next = _pull_in(v, leader, leader_kind, can_release, released)
		else:
			next = _pull_out(v, leader, leader_kind)
		if next != leader:
			var held_now := line_held.has(v.id)
			if is_parallel_bus:
				bus_leader = next
				bus_leader_kind = v.kind
				bus_leader_held = held_now
			else:
				car_leader = next
				car_leader_kind = v.kind
				car_leader_held = held_now
				if (
					is_bus
					and v.lane == LandsideVehicle.Lane.BERTH
					and v.stage == LandsideVehicle.Stage.DRIVE
				):
					@warning_ignore("integer_division")
					if v.pos_mm <= paths.bay_split[v.stop / 2] + 4000:
						bus_leader = next
						bus_leader_kind = v.kind
						bus_leader_held = held_now
			if not parallel or next < pass_mm:
				shared_leader = next
				shared_leader_kind = v.kind
				shared_leader_held = held_now


## One car on road_in: to its stop, then into its lot's access lane, or into
## the berth path of the nearest free berth. Returns the road position it
## holds the car behind to. Held back by a car kept for the line
## (`leader_held`), or waiting at the stop while a berth it could take holds
## one (_berth_kept()), it is kept for the line too (line_held).
func _drive_road_in(
	v: LandsideVehicle,
	leader: int,
	leader_kind: LandsideVehicle.Kind,
	waiting: int,
	leader_held: bool
) -> int:
	# An empty DROP/PARK car never parks, however it got here (a save included).
	if v.bookings.is_empty() and v.intent != LandsideVehicle.Intent.PICKUP:
		v.intent = LandsideVehicle.Intent.DROP
	var is_bus := v.kind == LandsideVehicle.Kind.BUS
	var spot := -1 if v.to_bus_stop else _lot_ahead(v)
	var stop := curb_stop_mm()
	if v.to_bus_stop and not paths.bus_stop_path.is_empty():
		stop = paths.bus_stop_split
		if _berth1_leaving():
			var gate := paths.bus_stop_split - BUS_STOP_APPROACH_GATE_MM
			if v.pos_mm <= gate:
				stop = gate
	elif is_bus:
		stop = bus_stop_mm()
	if spot >= 0:
		stop = lot_spot(spot).branch_mm
	var local_leader := paths.axis_to_bus_in(leader) if is_bus and leader < FAR_MM else leader
	var held := _drive(v, local_leader, stop, leader_kind)
	if held and leader_held:
		line_held[v.id] = true
	if v.pos_mm < stop:
		_set_moving(v, held)
		return _axis(v)
	if spot >= 0:
		if _turn_into_lot(v, spot):
			return FAR_MM
		# Waiting for room on the access lane, or (the lot full) driving on.
		_set_moving(v, v.intent == LandsideVehicle.Intent.PARK)
		return _axis(v)
	_pull_into_curb(v, waiting)
	return _axis(v)


func _pull_into_curb(v: LandsideVehicle, waiting: int) -> void:
	if v.to_bus_stop:
		if (
			_bus_stop_holder != 0
			or paths.bus_stop_path.is_empty()
			or _berth1_leaving()
			or v.pos_mm < paths.bus_stop_split
		):
			_set_moving(v, true)
			return
		_bus_stop_holder = v.id
		v.lane = LandsideVehicle.Lane.BUS_STOP
		v.stop = -1
		_set_stage(v, LandsideVehicle.Stage.DRIVE)
		return
	if v.kind == LandsideVehicle.Kind.BUS:
		var bay := _free_bus_bay(v.pos_mm, waiting)
		if bay < 0:
			_set_moving(v, true)
			return
		var b0 := bay * 2
		_berths[b0] = v.id
		_berths[b0 + 1] = v.id
		v.lane = LandsideVehicle.Lane.BERTH
		v.stop = b0
		_set_stage(v, LandsideVehicle.Stage.DRIVE)
		return
	var berth := _free_berth(v.pos_mm, waiting)
	if berth < 0:
		if _berth_kept(v.pos_mm, waiting):
			line_held[v.id] = true
		_set_moving(v, true)
		return
	_berths[berth] = v.id
	v.lane = LandsideVehicle.Lane.BERTH
	v.stop = berth
	_set_stage(v, LandsideVehicle.Stage.DRIVE)


## A car pulling into its berth: along the road line it keeps a gap behind
## `leader`; once it has pulled in it lets its passengers out (or, empty,
## pulls through at once).
func _pull_in(
	v: LandsideVehicle,
	leader: int,
	leader_kind: LandsideVehicle.Kind,
	can_release: bool,
	released: Array[Dictionary]
) -> int:
	var is_bus := v.kind == LandsideVehicle.Kind.BUS
	@warning_ignore("integer_division")
	var bay := v.stop / 2
	var stand := paths.bay_stand[bay] if is_bus else paths.berth_stand[v.stop]
	var split := paths.bay_split[bay] if is_bus else paths.berth_split[v.stop]
	var gap := gap_between(leader_kind, v.kind)
	var local_leader := paths.axis_to_bus_in(leader) if is_bus and leader < FAR_MM else leader
	var reach := mini(v.pos_mm + SPEED_MM, stand)
	if v.pos_mm <= split and local_leader - gap < split:
		reach = maxi(v.pos_mm, mini(reach, local_leader - gap))
	v.pos_mm = reach
	if v.pos_mm < stand:
		if is_bus:
			return _axis(v)
		return v.pos_mm if v.pos_mm <= split else leader
	_set_stage(v, LandsideVehicle.Stage.DWELL)
	if v.intent == LandsideVehicle.Intent.PICKUP:
		if _board_curb_pickup(v) == 0:
			v.stage_tick = tick - DWELL_TICKS
	elif v.bookings.is_empty():
		v.stage_tick = tick - DWELL_TICKS
	elif can_release:
		_release(v, [definition.berth_get_out(v.stop)], released)
	return _axis(v) if is_bus else leader


func _board_curb_pickup(v: LandsideVehicle) -> int:
	return _board_pickup_from(v, _curb_waiters)


func _board_bus_pickup(v: LandsideVehicle) -> int:
	return _board_pickup_from(v, _bus_waiters)


func _board_pickup_from(v: LandsideVehicle, waiters: Array[int]) -> int:
	var cap: int = int(LandsideVehicle.MAX_PARTY[v.kind]) - v.pickup_boarded
	if cap <= 0 or waiters.is_empty():
		return 0
	var boarded: Array[int] = []
	while boarded.size() < cap and not waiters.is_empty():
		boarded.append(waiters.pop_front())
	v.pickup_boarded += boarded.size()
	picked_up.append({"vehicle": v.id, "passengers": boarded})
	return boarded.size()


## A car pulling out of its berth, a gap behind `leader`; the berth is free
## once it is back on the road line, and at its path's end it joins road_out
## when that is clear.
func _pull_out(v: LandsideVehicle, leader: int, leader_kind: LandsideVehicle.Kind) -> int:
	var is_bus := v.kind == LandsideVehicle.Kind.BUS
	@warning_ignore("integer_division")
	var bay := v.stop / 2
	var end := paths.bay_end[bay] if is_bus else paths.berth_end[v.stop]
	var join := paths.bay_join[bay] if is_bus else paths.berth_join[v.stop]
	var join_axis := paths.bay_join_axis[bay] if is_bus else paths.berth_join_mm[v.stop]
	var gap := gap_between(leader_kind, v.kind)
	var room := join + leader - gap - join_axis
	var out_cap := end
	var enter_axis := paths.road_out_axis(0, is_bus)
	var v_axis := _leave_out_axis(v)
	for o in _members(LandsideVehicle.Lane.ROAD_OUT, -1):
		var o_axis := paths.road_out_axis(o.pos_mm, o.kind == LandsideVehicle.Kind.BUS)
		if is_bus and o_axis < v_axis - MERGE_LEAD_MARGIN_MM:
			continue
		var deficit := maxi(0, enter_axis + gap_between(o.kind, v.kind) - o_axis)
		out_cap = mini(out_cap, end - deficit)
	if is_bus and _bus_stop_holder != 0:
		var bs := get_vehicle(_bus_stop_holder)
		if bs != null and bs.stage == LandsideVehicle.Stage.LEAVE:
			var o_rem := paths.bus_stop_end - bs.pos_mm
			if o_rem < end - v.pos_mm:
				out_cap = mini(out_cap, end - o_rem - BUS_BUS_GAP_MM)
	v.pos_mm = maxi(v.pos_mm, mini(mini(v.pos_mm + SPEED_MM, out_cap), room))
	if v.pos_mm >= join:
		_release_berths(v)
	if v.pos_mm == end and _lane_clear(LandsideVehicle.Lane.ROAD_OUT, -1, v.kind):
		_enter(v, LandsideVehicle.Lane.ROAD_OUT, LandsideVehicle.Stage.LEAVE)
		return paths.out_mm
	return _axis(v)


func _release_berths(v: LandsideVehicle) -> void:
	if v.stop >= 0 and v.stop < _berths.size() and _berths[v.stop] == v.id:
		_berths[v.stop] = 0
	if (
		v.kind == LandsideVehicle.Kind.BUS
		and v.stop + 1 >= 0
		and v.stop + 1 < _berths.size()
		and _berths[v.stop + 1] == v.id
	):
		_berths[v.stop + 1] = 0


## Where a car on road_in or a berth path is along the road line, in mm along
## road_in (carried on): its position while on the line; tapering out, the road
## point level with the rest of its way out; tapering in or standing, its
## berth's.
func _axis(v: LandsideVehicle) -> int:
	if v.lane != LandsideVehicle.Lane.BERTH:
		return (
			paths.bus_in_to_axis(v.pos_mm)
			if v.kind == LandsideVehicle.Kind.BUS and v.lane == LandsideVehicle.Lane.ROAD_IN
			else v.pos_mm
		)
	if v.kind == LandsideVehicle.Kind.BUS:
		@warning_ignore("integer_division")
		var bay := v.stop / 2
		if v.pos_mm <= paths.bay_split[bay]:
			return paths.bus_in_to_axis(v.pos_mm)
		if v.pos_mm > paths.bay_stand[bay]:
			if v.pos_mm <= paths.bay_join[bay]:
				var span := maxi(paths.bay_join[bay] - paths.bay_stand[bay], 1)
				return (
					paths.bay_mm[bay]
					+ roundi(
						(
							float(paths.bay_join_axis[bay] - paths.bay_mm[bay])
							* float(v.pos_mm - paths.bay_stand[bay])
							/ float(span)
						)
					)
				)
			return paths.bay_join_axis[bay] + v.pos_mm - paths.bay_join[bay]
		return paths.bay_mm[bay] - (paths.bay_stand[bay] - v.pos_mm)
	var i := v.stop
	return _path_axis(
		v.pos_mm,
		paths.berth_split[i],
		paths.berth_stand[i],
		paths.berth_join[i],
		paths.berth_join_mm[i],
		_berth_mm[i]
	)


static func _path_axis(
	pos_mm: int, split: int, stand: int, join: int, join_mm: int, mid_mm: int
) -> int:
	if pos_mm <= split:
		return pos_mm
	if pos_mm > stand:
		return join_mm + pos_mm - join
	return mid_mm - (stand - pos_mm)


func _berth_mm_of(v: LandsideVehicle) -> int:
	if v.kind == LandsideVehicle.Kind.BUS:
		@warning_ignore("integer_division")
		return paths.bay_mm[v.stop / 2]
	return _berth_mm[v.stop]


## Whether the car standing in its berth may pull out now: nothing on the road
## line from beside its berth to a gap past where it rejoins it, no car
## tapering there, and no car moving up behind that would pass it within a gap
## (the way out's extra length counted, as the car behind gains it).
## A car waiting at the stop is not in its way: it stands still and keeps its
## gap once it moves.
func _merge_clear(v: LandsideVehicle) -> bool:
	var is_bus := v.kind == LandsideVehicle.Kind.BUS
	if not is_bus and v.stop == 1 and _bus_stop_blocked_for_berth1():
		return false
	var parallel := paths.has_parallel_forecourt()
	var pass_mm := paths.forecourt_pass_axis_mm()
	@warning_ignore("integer_division")
	var bay := v.stop / 2
	var b := paths.bay_mm[bay] if is_bus else _berth_mm[v.stop]
	var join_mm := paths.bay_join_axis[bay] if is_bus else paths.berth_join_mm[v.stop]
	var slack := paths.bay_slack[bay] if is_bus else paths.berth_slack[v.stop]
	for o in _vehicles:
		if o == v or not (o.lane in [LandsideVehicle.Lane.ROAD_IN, LandsideVehicle.Lane.BERTH]):
			continue
		if (
			o.lane == LandsideVehicle.Lane.BERTH
			and o.stage == LandsideVehicle.Stage.DWELL
			and o.kind != LandsideVehicle.Kind.BUS
		):
			continue
		var axis := _axis(o)
		var o_parallel := (
			o.kind == LandsideVehicle.Kind.BUS and o.lane == LandsideVehicle.Lane.ROAD_IN
		)
		if parallel and not is_bus and o_parallel and axis >= pass_mm:
			continue
		var ahead_to := join_mm + gap_between(o.kind, v.kind)
		if axis >= b and axis <= ahead_to:
			return false
		if is_bus:
			continue
		var behind_from := b - gap_between(v.kind, o.kind) - slack - SPEED_MM
		if (
			axis < behind_from
			or axis >= b
			or o.stage == LandsideVehicle.Stage.QUEUE
			or o.stage == LandsideVehicle.Stage.DWELL
		):
			continue
		var stops_short := (
			o.lane == LandsideVehicle.Lane.BERTH
			and o.stage == LandsideVehicle.Stage.DRIVE
			and _berth_mm_of(o) < b
		)
		if not stops_short:
			return false
	return true


## At its lot's turn: reserve the lowest free slot and turn onto the access
## lane once it has room, or (the lot full) give up parking. True when it
## turned.
func _turn_into_lot(v: LandsideVehicle, spot: int) -> bool:
	var slot := (_slots[spot] as Array).find(0)
	if slot < 0:
		v.intent = LandsideVehicle.Intent.DROP
		if spot >= 0 and spot < lot_diverted_today.size():
			lot_diverted_today[spot] += 1
		diverted.emit(v.id)
		return false
	if not _lane_clear(LandsideVehicle.Lane.ACCESS, spot):
		return false
	_slots[spot][slot] = v.id
	v.lot = spot
	v.stop = slot
	_enter(v, LandsideVehicle.Lane.ACCESS, LandsideVehicle.Stage.DRIVE)
	return true


## Moves `v` a step toward its `stop` (never back), no closer than a gap
## behind the car ahead at `leader`. True when that car held it back.
func _drive(
	v: LandsideVehicle, leader: int, stop: int, leader_kind := LandsideVehicle.Kind.CAR
) -> bool:
	var gap := gap_between(leader_kind, v.kind)
	var reach := mini(v.pos_mm + _step_speed(v), stop)
	v.pos_mm = maxi(v.pos_mm, mini(reach, leader - gap))
	return leader - gap < reach


func _step_speed(v: LandsideVehicle) -> int:
	if (
		v.lane == LandsideVehicle.Lane.ROAD_IN
		or v.lane == LandsideVehicle.Lane.ROAD_OUT
		or v.lane == LandsideVehicle.Lane.LOT_EXIT
	):
		if absf(world_position(v).x) > OUTER_ROAD_X:
			return OUTER_ROAD_SPEED_MM
	return SPEED_MM


func _road_in_ticks(to_mm: int, is_bus := false) -> int:
	if definition == null:
		return _ticks(to_mm)
	var road := paths.bus_road_in if is_bus else definition.road_in
	if road.size() < 2 or absf(road[0].x) <= OUTER_ROAD_X:
		return _ticks(to_mm)
	var outer_mm := 0
	var p0 := road[0]
	var p1 := road[1]
	if absf(p0.x) > OUTER_ROAD_X and absf(p1.x) <= OUTER_ROAD_X and not is_equal_approx(p0.x, p1.x):
		var frac := (absf(p0.x) - OUTER_ROAD_X) / absf(p0.x - p1.x)
		outer_mm = mini(to_mm, ceili(p0.distance_to(p1) * 1000.0 * frac))
	var t_out := ceili(float(outer_mm) / OUTER_ROAD_SPEED_MM)
	var pos_after_out := mini(t_out * OUTER_ROAD_SPEED_MM, to_mm)
	return t_out + _ticks(maxi(to_mm - pos_after_out, 0))


static func gap_between(a_kind: LandsideVehicle.Kind, b_kind: LandsideVehicle.Kind) -> int:
	var a_bus := a_kind == LandsideVehicle.Kind.BUS
	var b_bus := b_kind == LandsideVehicle.Kind.BUS
	if a_bus and b_bus:
		return BUS_BUS_GAP_MM
	if a_bus or b_bus:
		return BUS_CAR_GAP_MM
	return CAR_GAP_MM


## DRIVE or QUEUE; the stage tick moves only when the stage does.
func _set_moving(v: LandsideVehicle, queued: bool) -> void:
	var stage := LandsideVehicle.Stage.QUEUE if queued else LandsideVehicle.Stage.DRIVE
	if v.stage != stage:
		_set_stage(v, stage)


## Parking fee per car for lot spot `spot`.
func parking_fee(spot: int) -> int:
	if (
		definition != null
		and spot >= 0
		and spot < definition.lots.size()
		and lot_kind(spot) == LandsideLotSpot.Kind.MULTI_STOREY
	):
		return MULTI_STOREY_FEE
	return SURFACE_LOT_FEE


## Parks `v` in its reserved slot. The fee is settled the way shop income is
## (CafeSim and ShopSim._settle()): credited first, and `parked` is emitted
## only once the credit landed. Without a wallet, or when the wallet refuses
## (Wallet.MAX_BALANCE), an error says so and no fee is taken; the car
## still parks, so its passengers are not held up by the balance.
func _park(v: LandsideVehicle, rng: RandomNumberGenerator) -> void:
	v.leave_tick = tick + rng.randi_range(STAY_MIN_TICKS, STAY_MAX_TICKS)
	_set_stage(v, LandsideVehicle.Stage.PARKED)
	if wallet == null:
		push_error("LandsideSim: no wallet to pay vehicle %d's parking fee into" % v.id)
		return
	var fee := parking_fee(v.lot)
	if not wallet.credit(fee, Wallet.Category.PARKING):
		push_error("LandsideSim: the wallet refused vehicle %d's parking fee" % v.id)
		return
	if v.lot >= 0 and v.lot < lot_parked_today.size():
		lot_parked_today[v.lot] += 1
		lot_earned_today[v.lot] += fee
	parked.emit(v.id, v.lot)


## The first passenger aboard gets out; the next may RELEASE_GAP_TICKS later.
## When the last would step out at or after the doors-close tick of the flight
## (`_closes`), all get out at once, as before the stagger, so the stagger never
## costs a flight.
func _release(v: LandsideVehicle, walk: Array, released: Array[Dictionary]) -> void:
	var points: Array[Vector3] = []
	points.assign(walk)
	var close := FAR_MM
	if not _closes.is_empty():
		if _closes.has(v.bookings[0]):
			close = _closes[v.bookings[0]]
		else:
			# A caller left a booking out: get everyone out now, the safe side.
			push_error("LandsideSim: no doors-close tick for booking %d" % v.bookings[0])
			close = 0
	var last := tick + v.release_wait + (v.bookings.size() - 1) * RELEASE_GAP_TICKS
	var out: Array[int] = []
	while not v.bookings.is_empty() and (out.is_empty() or last >= close):
		if _budget == 0:
			denied.append(v.bookings[0])
			line_held[v.id] = true
			break
		out.append(v.bookings.pop_front())
		if _budget > 0:
			_budget -= 1
	if out.is_empty():
		return
	released.append({"vehicle": v.id, "bookings": out, "walk": points})
	v.release_wait = 0 if v.bookings.is_empty() else RELEASE_GAP_TICKS


func _enter(v: LandsideVehicle, lane: LandsideVehicle.Lane, stage: LandsideVehicle.Stage) -> void:
	if lane != LandsideVehicle.Lane.ACCESS:
		v.stop = -1
	if lane == LandsideVehicle.Lane.ROAD_OUT:
		v.lot = -1
	v.lane = lane
	v.pos_mm = 0
	_set_stage(v, stage)


func _set_stage(v: LandsideVehicle, stage: LandsideVehicle.Stage) -> void:
	v.stage = stage
	v.stage_tick = tick


func _remove(v: LandsideVehicle) -> void:
	if not v.claimants.is_empty():
		var lost := v.claimants.duplicate()
		v.claimants.clear()
		pickup_claim_lost.emit(v.id, lost)
	_vehicles.erase(v)
	_by_id.erase(v.id)


## Ticks to drive `mm` at SPEED_MM.
static func _ticks(mm: int) -> int:
	return ceili(float(mm) / SPEED_MM)


## A car that means to park: the lot it will take from `pos_mm`, or -1 (it
## drops off at the curb then).
func _lot_ahead(v: LandsideVehicle) -> int:
	if v.intent != LandsideVehicle.Intent.PARK:
		return -1
	var spot := _lot_for(v.pos_mm)
	if spot < 0:
		v.intent = LandsideVehicle.Intent.DROP
	return spot


## The lot a car at `pos_mm` on road_in takes: the open lot whose walk to the
## terminal entrance is shortest (ties by upstream turn order, then spot index)
## whose turn it has not passed and which has a free slot, or the shortest-walk
## open lot ahead when every one is full (it finds that out at the turn and
## drops at the curb), or -1. lead_ticks() and resolve_intent() ask this for a
## new car (position 0), so what they promise is what the car then does.
func _lot_for(pos_mm: int) -> int:
	var fallback := -1
	for spot in _lots_by_walk():
		if lot_spot(spot).branch_mm < pos_mm:
			continue
		if free_slots(spot) > 0:
			return spot
		if fallback < 0:
			fallback = spot
	return fallback


## The open lots ordered by walk distance to the terminal entrance (shortest
## first; ties within 1 mm by upstream turn order, then spot index).
func _lots_by_walk() -> Array[int]:
	var spots: Array[int] = []
	var walks := {}
	var doors := _entrance_doors()
	for spot in lots_built.size():
		if not lot_open(spot):
			continue
		spots.append(spot)
		var kind := (
			LandsidePlacement.Kind.MULTI_STOREY
			if lot_kind(spot) == LandsideLotSpot.Kind.MULTI_STOREY
			else LandsidePlacement.Kind.SURFACE_LOT
		)
		walks[spot] = LandsidePlacement.walk_to_door_m(definition, kind, spot, doors)
	spots.sort_custom(
		func(a: int, b: int) -> bool:
			var diff := float(walks[a]) - float(walks[b])
			if absf(diff) > 0.001:
				return diff < 0.0
			var by_turn := lot_spot(a).branch_mm - lot_spot(b).branch_mm
			return a < b if by_turn == 0 else by_turn < 0
	)
	return spots


func _entrance_doors() -> Array[Vector3]:
	var active_grid := grid
	if active_grid == null and is_inside_tree() and get_parent() != null:
		var mode := get_parent().get_node_or_null("BuildMode") as BuildMode
		if mode != null:
			active_grid = mode.grid
	var doors := LandsidePlacement.landside_doors(active_grid)
	if not doors.is_empty():
		return doors
	if definition != null and definition.curb != null and not definition.curb.get_out.is_empty():
		return [definition.curb.get_out[0]]
	return [Vector3.ZERO]


func _sync_stats_day(now: int) -> void:
	var day := GameCalendar.day_of(now, _clock_epoch())
	if day == _stats_day:
		return
	_stats_day = day
	lot_earned_today.fill(0)
	lot_parked_today.fill(0)
	lot_diverted_today.fill(0)


func _clock_epoch() -> int:
	if is_inside_tree() and get_parent() != null:
		return SimClock.epoch_of(get_parent().get_node_or_null("SimClock") as SimClock)
	return 0


## The free curb bay (sibling berth pair [2*k, 2*k+1]) an Airport Bus reaches
## first, with no occupied berth upstream of it so the bus never passes a car
## dwelling in an upstream bay, or -1.
func _free_bus_bay(pos_mm: int, before_mm: int) -> int:
	var best := -1
	for k in paths.bay_path.size():
		if paths.bay_path[k].is_empty():
			continue
		var b0 := k * 2
		var b1 := b0 + 1
		if not _berth_built(b0) or not _berth_built(b1):
			continue
		if _berths[b0] != 0 or _berths[b1] != 0:
			continue
		if paths.bay_split[k] < pos_mm or paths.bay_mm[k] >= before_mm:
			continue
		var upstream_bus := false
		for j in _berths.size():
			if _berths[j] != 0 and _berth_mm[j] < paths.bay_mm[k]:
				var occ: LandsideVehicle = _by_id.get(_berths[j])
				if occ != null and occ.kind == LandsideVehicle.Kind.BUS:
					upstream_bus = true
					break
		if upstream_bus:
			continue
		if best < 0 or paths.bay_mm[k] < paths.bay_mm[best]:
			best = k
	return best


## The free berth, of the starter curb and the built curb bays, that a car at
## `pos_mm` reaches first driving on, standing before `before_mm`, or -1. A
## berth whose path leaves the road behind the car is never taken: it would
## reverse.
func _free_berth(pos_mm: int, before_mm: int) -> int:
	var best := -1
	for i in _berths.size():
		if _berths[i] != 0 or not _berth_built(i) or paths.berth_split[i] < pos_mm:
			continue
		if _berth_mm[i] >= before_mm:
			continue
		if best < 0 or _berth_mm[i] < _berth_mm[best]:
			best = i
	return best


## The built berth whose path a car at `pos_mm` reaches first, taken or not.
func _nearest_berth(pos_mm: int) -> int:
	var best := -1
	for i in _berths.size():
		if not _berth_built(i) or paths.berth_split[i] < pos_mm:
			continue
		if best < 0 or _berth_mm[i] < _berth_mm[best]:
			best = i
	return best


## Whether a berth that a car at `pos_mm` could take, were it free, holds a
## car kept for the line this step (line_held): built, its path leaving the
## road ahead of the car, and standing before `before_mm` (_free_berth()). A
## kept car in a berth the waiting car could not take anyway does not keep it.
func _berth_kept(pos_mm: int, before_mm: int) -> bool:
	for i in _berths.size():
		if _berths[i] == 0 or not line_held.has(_berths[i]):
			continue
		if _berth_built(i) and paths.berth_split[i] >= pos_mm and _berth_mm[i] < before_mm:
			return true
	return false


func _berth_built(i: int) -> bool:
	var spot := definition.berth_spot(i)
	return spot < 0 or curbs_built[spot]


static func _filled(count: int, value: Variant) -> Array:
	var out := []
	out.resize(count)
	out.fill(value)
	return out


## The vehicles on a lane (and lot spot), front first, ties by id.
func _members(lane: LandsideVehicle.Lane, spot: int) -> Array[LandsideVehicle]:
	var out: Array[LandsideVehicle] = []
	for v in _vehicles:
		if v.lane == lane and (spot < 0 or v.lot == spot):
			out.append(v)
	out.sort_custom(_front_first)
	return out


static func _front_first(a: LandsideVehicle, b: LandsideVehicle) -> bool:
	if a.pos_mm != b.pos_mm:
		return a.pos_mm > b.pos_mm
	return a.id < b.id


## Whether a car may enter the lane's start: the last car there is a gap on.
func _lane_clear(
	lane: LandsideVehicle.Lane, spot: int, follower_kind := LandsideVehicle.Kind.CAR
) -> bool:
	var enter_axis := (
		paths.road_out_axis(0, follower_kind == LandsideVehicle.Kind.BUS)
		if lane == LandsideVehicle.Lane.ROAD_OUT
		else 0
	)
	for v in _members(lane, spot):
		var pos := (
			paths.road_out_axis(v.pos_mm, v.kind == LandsideVehicle.Kind.BUS)
			if lane == LandsideVehicle.Lane.ROAD_OUT
			else v.pos_mm
		)
		if (
			lane == LandsideVehicle.Lane.ROAD_OUT
			and follower_kind == LandsideVehicle.Kind.BUS
			and pos < enter_axis - gap_between(follower_kind, v.kind)
		):
			continue
		if pos < enter_axis + gap_between(v.kind, follower_kind):
			return false
	return true


func _leave_out_axis(v: LandsideVehicle) -> int:
	if v.lane == LandsideVehicle.Lane.BUS_STOP:
		return paths.road_out_axis(0, true) - (paths.bus_stop_end - v.pos_mm)
	if v.lane == LandsideVehicle.Lane.BERTH:
		if v.kind == LandsideVehicle.Kind.BUS:
			@warning_ignore("integer_division")
			return paths.road_out_axis(0, true) - (paths.bay_end[v.stop / 2] - v.pos_mm)
		return -(paths.berth_end[v.stop] - v.pos_mm)
	return paths.road_out_axis(v.pos_mm, v.kind == LandsideVehicle.Kind.BUS)


func _berth1_leaving() -> bool:
	for o in _vehicles:
		if (
			o.lane == LandsideVehicle.Lane.BERTH
			and o.kind != LandsideVehicle.Kind.BUS
			and o.stop == 1
			and o.stage == LandsideVehicle.Stage.LEAVE
			and o.pos_mm < paths.berth_end[1]
		):
			return true
	return false


func _bus_stop_blocked_for_berth1() -> bool:
	if _bus_stop_holder != 0:
		var bs := get_vehicle(_bus_stop_holder)
		if bs != null and bs.pos_mm < paths.bus_stop_stand + 7000:
			return true
	if paths.bus_stop_path.is_empty():
		return false
	for o in _vehicles:
		if (
			o.lane == LandsideVehicle.Lane.ROAD_IN
			and o.to_bus_stop
			and o.pos_mm >= paths.bus_stop_split - BUS_STOP_APPROACH_GATE_MM
		):
			return true
	return false


func _apply_lot_kind(spot: int, kind: LandsideLotSpot.Kind) -> void:
	var active := definition.lot_for_kind(spot, kind)
	paths.set_lot(spot, active)
	_access_mm[spot] = LandsideDefinition.length_mm(active.access)
	_exit_mm[spot] = LandsideDefinition.length_mm(active.exit)
	var holders: Array[int] = []
	holders.resize(active.slots.size())
	holders.fill(0)
	_slots[spot] = holders


static func _default_lot_kinds(with_definition: LandsideDefinition) -> Array[int]:
	var out: Array[int] = []
	for spot in with_definition.lots:
		out.append(int(spot.kind))
	return out


## Berth and slot holders from the vehicle records, after a load or a reset:
## a berth is held until its car is back on the road line, a slot until its car
## starts to pull out.
func _rederive() -> void:
	_bus_stop_holder = 0
	_berths.resize(definition.berth_count())
	_berths.fill(0)
	_berth_mm.clear()
	for i in _berths.size():
		_berth_mm.append(definition.berth_mm(i))
	_slots.clear()
	for i in definition.lots.size():
		var holders: Array[int] = []
		holders.resize(lot_spot(i).slots.size())
		holders.fill(0)
		_slots.append(holders)
	for v in _vehicles:
		if v.lane == LandsideVehicle.Lane.BERTH:
			@warning_ignore("integer_division")
			var join := (
				paths.bay_join[v.stop / 2]
				if v.kind == LandsideVehicle.Kind.BUS
				else paths.berth_join[v.stop]
			)
			if v.pos_mm < join:
				_berths[v.stop] = v.id
				if v.kind == LandsideVehicle.Kind.BUS and v.stop + 1 < _berths.size():
					_berths[v.stop + 1] = v.id
		elif v.lane == LandsideVehicle.Lane.BUS_STOP:
			_bus_stop_holder = v.id
		elif LandsideSnapshot.holds_slot(v):
			_slots[v.lot][v.stop] = v.id
