class_name LandsidePaths
extends RefCounted
## The routes a car drives into and out of a curb berth or a parking slot, and
## the walk out of a car park, built once from a LandsideDefinition. A berth
## or a slot has one path through it: in from the lane the car leaves, the
## stand where it stops, and out to the start of the lane it joins next.
## LandsideSim keeps a car in a berth or a slot as a position in whole mm along
## that path, so the car moves at most a lane step a tick and never jumps.
##
## A berth's path starts at road_in's start and follows road_in (carried on
## past its end along its last segment) to BERTH_APPROACH_MM before the berth,
## so a car leaving road_in for it keeps its position. It tapers in to
## BERTH_STRAIGHT_MM before the berth and runs straight in; out it runs
## straight on, tapers back to the road line BERTH_APPROACH_MM past the berth
## and drives along it to road_out's start. The taper is not a straight
## diagonal: it takes most of the sideways way early and flattens out, so the
## kerb-side nose corner of a 5.2 m car (the tail corner, going out) does not
## swing out over the kerb on the way (test_landside_lanes_on_road.gd).
##
## A slot's path starts with its lot's access lane, so a car at the gate keeps
## its position: then through a multi-storey's entrance, on the ground to the
## aisle front or up the ramps of the decks below the slot's (each deck's way
## down, reversed), along the deck's aisle to the stall and into it, nose
## first. Out, the car backs into the aisle and drives the same way back out,
## through the entrance or, when the lot has one, its own way_out beside it,
## and on to the exit lane's start. A car that reaches the gate empty turns
## round there, in front of the entrance or at the aisle front. A passenger
## from an upper deck walks the aisle, every ramp down and out through the
## entrance to the gate, never straight through a floor.

const BERTH_APPROACH_MM := 4750
const BERTH_STRAIGHT_MM := 100
## How much of the sideways way from the road line to the berth a car has
## covered at each step of the taper in (the way out is its mirror image). A
## step is the taper's length over one more than the number of entries; the
## taper ends on the straight run, with all the sideways way covered.
const BERTH_TAPER: Array[float] = [
	0.278, 0.462, 0.578, 0.658, 0.722, 0.776, 0.822, 0.861, 0.896, 0.928, 0.956, 0.980
]
## Airport bus road and curb-bay geometry: swept bus_road_in / bus_road_out at
## BUS_PASS_Z (-52.2 m) so passing buses keep >= 2 m lateral clearance from
## parked berth cars, and symmetric S-curves into BUS_BAY_Z (-55.6 m) so all
## 4 corners of the 13.3 m bus stay on asphalt everywhere.
const BUS_PASS_Z := -52.2
const BUS_BAY_Z := -55.6
const BUS_CURVE_STEPS := 12
const BUS_APPROACH_M := 15.0
const BUS_FORECOURT_SPLIT_X := 41.0
const BUS_FORECOURT_PASS_X := 31.0
const BUS_FORECOURT_JOIN_X := -26.0
const BUS_FORECOURT_OUT_X := -40.0
const BUS_STAND_HALF_M := 0.2
const BUS_AXIS_RAMP_MM := 11000
## A slot is on the deck whose aisle height is this close to its own.
const DECK_TOLERANCE := 0.5
## A walk out of a car park climbs or drops at most this much between two of
## its points; a longer ramp segment gets points in between.
const WALK_STEP_M := 0.4

var definition: LandsideDefinition
## How far along road_in, carried on past its end, road_out starts.
var out_mm := 0
## Swept westbound lanes for Kind.BUS (identical to definition.road_in/out on
## straight test layouts without a forecourt kink).
var bus_road_in := PackedVector3Array()
var bus_road_out := PackedVector3Array()
var bus_out_mm := 0
## Per berth: its path and the path's length, where on it the car stands,
## where it leaves the road line going in (also its distance along road_in),
## where it is back on the road line coming out and that point's distance
## along road_in, and how much longer the way out to there is than the road
## line beside it.
var berth_path: Array[PackedVector3Array] = []
var berth_end: Array[int] = []
var berth_stand: Array[int] = []
var berth_split: Array[int] = []
var berth_join: Array[int] = []
var berth_join_mm: Array[int] = []
var berth_slack: Array[int] = []
## Per curb bay (paired sibling berths [2*k, 2*k+1]): bus path and metrics.
var bay_path: Array[PackedVector3Array] = []
var bay_end: Array[int] = []
var bay_stand: Array[int] = []
var bay_split: Array[int] = []
var bay_join: Array[int] = []
var bay_join_mm: Array[int] = []
var bay_join_axis: Array[int] = []
var bay_slack: Array[int] = []
var bay_mm: Array[int] = []
## Dedicated Starter Bus Stop path and metrics.
var bus_stop_path := PackedVector3Array()
var bus_stop_end := 0
var bus_stop_stand := 0
var bus_stop_split := 0
var bus_stop_join := 0
var bus_stop_join_axis := 0
var bus_stop_slack := 0
var bus_stop_mm := 0
## and where backing out of the stall ends.
var slot_path: Array = []
var slot_end: Array = []
var slot_stand: Array = []
var slot_back: Array = []
## Per lot spot: the turn round at the gate, and its length.
var turn_path: Array[PackedVector3Array] = []
var turn_end: Array[int] = []
## Active LandsideLotSpot per pad index (defaults to definition.lots[i], updated
## by LandsideSim when a pad is built with a chosen kind).
var lots: Array[LandsideLotSpot] = []
var _bus_curve_start_mm := 0
var _bus_curve_end_mm := 0
var _bus_axis_delta_mm := 0
var _bus_out_curve_end_mm := 0
var _bus_out_delta_mm := 0


func _init(with_definition: LandsideDefinition) -> void:
	definition = with_definition
	out_mm = LandsideDefinition.mm_along(definition.road_in, definition.road_out[0])
	_build_bus_roads()
	_build_bus_stop()
	for i in definition.berth_count():
		_add_berth(i)
	@warning_ignore("integer_division")
	for k in definition.berth_count() / 2:
		_add_bay(k)
	var lot_count := definition.lots.size()
	lots.resize(lot_count)
	slot_path.resize(lot_count)
	slot_end.resize(lot_count)
	slot_stand.resize(lot_count)
	slot_back.resize(lot_count)
	turn_path.resize(lot_count)
	turn_end.resize(lot_count)
	for i in lot_count:
		set_lot(i, definition.lots[i])


## Replaces the active lot geometry for pad `spot` and rebuilds its paths.
func set_lot(spot: int, lot_spot: LandsideLotSpot) -> void:
	lots[spot] = lot_spot
	_set_lot_paths(spot, lot_spot)


## The deck a slot of `lot` stands on: 0 for the ground, k for the deck whose
## way down is ramps[k - 1]; -1 when it is on no deck.
static func deck_of(lot: LandsideLotSpot, slot: Vector3) -> int:
	if absf(slot.y - lot.aisle_front.y) <= DECK_TOLERANCE:
		return 0
	for k in lot.ramps.size():
		if absf(slot.y - lot.ramps[k][0].y) <= DECK_TOLERANCE:
			return k + 1
	return -1


## The polyline a car on `lane` follows (lot spot `lot`, berth or slot
## `stop`; a car on a lot's slot lane with no slot is turning round).
func path(lane: LandsideVehicle.Lane, lot: int, stop: int, is_bus := false) -> PackedVector3Array:
	var out := bus_road_in if is_bus else definition.road_in
	match lane:
		LandsideVehicle.Lane.ROAD_OUT:
			out = bus_road_out if is_bus else definition.road_out
		LandsideVehicle.Lane.ACCESS:
			out = lots[lot].access
		LandsideVehicle.Lane.LOT_EXIT:
			out = lots[lot].exit
		LandsideVehicle.Lane.BERTH:
			@warning_ignore("integer_division")
			out = bay_path[stop / 2] if is_bus else berth_path[stop]
		LandsideVehicle.Lane.SLOT:
			out = slot_path[lot][stop] if stop >= 0 else turn_path[lot]
		LandsideVehicle.Lane.BUS_STOP:
			out = bus_stop_path
	return out


func has_parallel_forecourt() -> bool:
	return _bus_axis_delta_mm != 0


func forecourt_pass_axis_mm() -> int:
	return bus_in_to_axis(_bus_curve_end_mm)


func bus_in_to_axis(mm: int) -> int:
	if _bus_axis_delta_mm == 0 or mm <= _bus_curve_end_mm:
		return mm
	var ramp_end := _bus_curve_end_mm + BUS_AXIS_RAMP_MM
	if mm >= ramp_end:
		return mm + _bus_axis_delta_mm
	return (
		mm
		+ roundi(
			float(_bus_axis_delta_mm) * float(mm - _bus_curve_end_mm) / float(BUS_AXIS_RAMP_MM)
		)
	)


func axis_to_bus_in(axis_mm: int) -> int:
	if _bus_axis_delta_mm == 0 or axis_mm <= _bus_curve_end_mm:
		return axis_mm
	var end_axis := _bus_curve_end_mm + BUS_AXIS_RAMP_MM + _bus_axis_delta_mm
	if axis_mm >= end_axis:
		return axis_mm - _bus_axis_delta_mm
	return (
		_bus_curve_end_mm
		+ roundi(
			(
				float(BUS_AXIS_RAMP_MM)
				* float(axis_mm - _bus_curve_end_mm)
				/ float(end_axis - _bus_curve_end_mm)
			)
		)
	)


func road_out_axis(mm: int, is_bus: bool) -> int:
	if not is_bus or _bus_out_delta_mm == 0:
		return mm
	return mm + _bus_out_delta_mm


func axis_to_road_out(axis_mm: int, is_bus: bool) -> int:
	if not is_bus or _bus_out_delta_mm == 0:
		return axis_mm
	return axis_mm - _bus_out_delta_mm


## A berth or slot path's length in mm; the turn round's for no slot.
func end_of(lane: LandsideVehicle.Lane, lot: int, stop: int, is_bus := false) -> int:
	if lane == LandsideVehicle.Lane.BERTH:
		@warning_ignore("integer_division")
		return bay_end[stop / 2] if is_bus else berth_end[stop]
	if lane == LandsideVehicle.Lane.BUS_STOP:
		return bus_stop_end
	if stop < 0:
		return turn_end[lot]
	return slot_end[lot][stop]


## Where on a berth or slot path the car stands; -1 for the turn round.
func stand_of(lane: LandsideVehicle.Lane, lot: int, stop: int, is_bus := false) -> int:
	if lane == LandsideVehicle.Lane.BERTH:
		@warning_ignore("integer_division")
		return bay_stand[stop / 2] if is_bus else berth_stand[stop]
	if lane == LandsideVehicle.Lane.BUS_STOP:
		return bus_stop_stand
	if stop < 0:
		return -1
	return slot_stand[lot][stop]


## The flat way a car `mm` along its path faces: the way it drives, except
## while it backs out of a stall, and in the stall itself, nose in.
func facing(lane: LandsideVehicle.Lane, lot: int, stop: int, mm: int, is_bus := false) -> Vector3:
	var dir := LandsideDefinition.heading_at(path(lane, lot, stop, is_bus), mm)
	if lane == LandsideVehicle.Lane.SLOT and stop >= 0:
		if mm >= slot_stand[lot][stop] and mm < slot_back[lot][stop]:
			return -dir
	return dir


## The way into the start of the path a car on `lane` of lot spot `lot`
## follows, for a wheel still behind that start: a lot exit lane is reached
## from its lot's way out (both a slot's path and the turn round end with it),
## which on the multi-storey comes down the ramp from the slab. Every other path
## starts where the way in is flat at the start's height (the road, a lane its
## path begins with), so it has none: empty.
func lead_in(lane: LandsideVehicle.Lane, lot: int) -> PackedVector3Array:
	if lane == LandsideVehicle.Lane.LOT_EXIT:
		return lots[lot].way_out
	return PackedVector3Array()


## How a position on the place `before` reads on the place `now` a tick
## later: the mm to take off a position on `before` to have it on `now`, 0
## when both share the coordinate (the same place, a lane and the path that
## starts with it), or -1 when `now` does not carry on from `before` (a load).
## Each place is [lane, lot spot, berth or slot].
func handover(before: Array, now: Array) -> int:
	var lane_before: LandsideVehicle.Lane = before[0]
	var lane_now: LandsideVehicle.Lane = now[0]
	var same_lot: bool = before[1] == now[1]
	var off := -1
	if before == now:
		off = 0
	elif lane_before == LandsideVehicle.Lane.ROAD_IN and lane_now == LandsideVehicle.Lane.BERTH:
		off = 0
	elif lane_before == LandsideVehicle.Lane.ROAD_IN and lane_now == LandsideVehicle.Lane.ACCESS:
		off = lots[now[1]].branch_mm
	elif lane_before == LandsideVehicle.Lane.ACCESS and lane_now == LandsideVehicle.Lane.SLOT:
		off = 0 if same_lot else -1
	elif lane_before == LandsideVehicle.Lane.BERTH and lane_now == LandsideVehicle.Lane.ROAD_OUT:
		var is_bus: bool = before.size() >= 4 and bool(before[3])
		@warning_ignore("integer_division")
		off = bay_end[before[2] / 2] if is_bus else berth_end[before[2]]
	elif lane_before == LandsideVehicle.Lane.ROAD_IN and lane_now == LandsideVehicle.Lane.BUS_STOP:
		off = 0
	elif lane_before == LandsideVehicle.Lane.BUS_STOP and lane_now == LandsideVehicle.Lane.ROAD_OUT:
		off = bus_stop_end
	elif lane_before == LandsideVehicle.Lane.SLOT and lane_now == LandsideVehicle.Lane.LOT_EXIT:
		off = end_of(lane_before, before[1], before[2]) if same_lot else -1
	return off


## The walk of the passengers who get out of a car parked in slot `slot` of
## lot spot `spot`: from the slot, along the aisle and (on an upper deck) down
## every ramp to the aisle front, then out through the entrance opening when
## the lot has one, then the gate and the crossing.
func lot_walk(spot: int, slot: int) -> Array[Vector3]:
	var lot := lots[spot]
	var at := lot.slots[slot]
	var walk := PackedVector3Array([at])
	var deck := deck_of(lot, at)
	if deck > 0 or not lot.entrance.is_empty():
		_append(walk, Vector3(lot.aisle_front.x, at.y, at.z))
		if deck == 0:
			_append(walk, lot.aisle_front)
		for k in range(deck - 1, -1, -1):
			_append_all(walk, lot.ramps[k])
		var out_door := lot.entrance.duplicate()
		out_door.reverse()
		_append_all(walk, out_door)
	_append(walk, lot.access[lot.access.size() - 1])
	_append_all(walk, lot.crossing)
	var out: Array[Vector3] = []
	out.append(walk[0])
	for i in range(1, walk.size()):
		var a := walk[i - 1]
		var b := walk[i]
		var parts := maxi(ceili(absf(b.y - a.y) / WALK_STEP_M), 1)
		for part in range(1, parts):
			out.append(a.lerp(b, float(part) / parts))
		out.append(b)
	return out


func _add_berth(index: int) -> void:
	var road := definition.road_in
	var b := definition.berth_mm(index)
	var at := definition.berth_position(index)
	var dir := LandsideDefinition.heading_at(road, b)
	var straight := dir * (BERTH_STRAIGHT_MM / 1000.0)
	var split := maxi(b - BERTH_APPROACH_MM, 0)
	var join_mm := mini(b + BERTH_APPROACH_MM, out_mm)
	var sideways := at - LandsideDefinition.point_on(road, b)
	var taper_in := b - BERTH_STRAIGHT_MM - split
	var taper_out := join_mm - b - BERTH_STRAIGHT_MM
	var points := _prefix(road, split)
	_append_all(points, _taper(road, sideways, split, taper_in, false))
	_append(points, at - straight)
	_append(points, at)
	var stand := LandsideDefinition.length_mm(points)
	_append(points, at + straight)
	_append_all(points, _taper(road, sideways, b + BERTH_STRAIGHT_MM, taper_out, true))
	var join_pt := LandsideDefinition.point_on(road, join_mm)
	_append(points, join_pt)
	var join := LandsideDefinition.length_mm(points)
	var out_start := definition.road_out[0]
	if absf(out_start.z - join_pt.z) > 1.0:
		if join_pt.x > -13.5:
			_append(points, Vector3(-13.5, join_pt.y, join_pt.z))
		if join_pt.x > -18.0:
			_append(points, Vector3(-18.0, join_pt.y, out_start.z))
	_append(points, out_start)
	berth_path.append(points)
	berth_end.append(LandsideDefinition.length_mm(points))
	berth_stand.append(stand)
	berth_split.append(split)
	berth_join.append(join)
	berth_join_mm.append(join_mm)
	berth_slack.append(maxi((join - stand) - (join_mm - b), 0))


func _build_bus_roads() -> void:
	var road_in := definition.road_in
	var road_out := definition.road_out
	if (
		road_in.size() < 2
		or road_out.size() < 2
		or absf(road_in[0].z - road_in[road_in.size() - 1].z) <= 1.0
	):
		bus_road_in = road_in.duplicate()
		bus_road_out = road_out.duplicate()
		bus_out_mm = out_mm
		return
	var y := road_in[0].y
	var pts_in := PackedVector3Array([road_in[0], Vector3(BUS_FORECOURT_SPLIT_X, y, road_in[0].z)])
	_append_scurve(
		pts_in,
		Vector3(BUS_FORECOURT_SPLIT_X, y, road_in[0].z),
		Vector3(BUS_FORECOURT_PASS_X, y, BUS_PASS_Z),
		BUS_CURVE_STEPS
	)
	_append(pts_in, Vector3(BUS_FORECOURT_JOIN_X, y, BUS_PASS_Z))
	bus_road_in = pts_in
	var out_end := road_out[road_out.size() - 1]
	bus_road_out = PackedVector3Array([Vector3(BUS_FORECOURT_OUT_X, y, out_end.z), out_end])
	_bus_curve_start_mm = roundi((road_in[0].x - BUS_FORECOURT_SPLIT_X) * 1000.0)
	_bus_curve_end_mm = LandsideDefinition.mm_along(
		bus_road_in, Vector3(BUS_FORECOURT_PASS_X, y, BUS_PASS_Z)
	)
	var forecourt_z := road_in[road_in.size() - 1].z
	var road_pass_mm := LandsideDefinition.mm_along(
		road_in, Vector3(BUS_FORECOURT_PASS_X, y, forecourt_z)
	)
	_bus_axis_delta_mm = road_pass_mm - _bus_curve_end_mm
	bus_out_mm = (
		LandsideDefinition.length_mm(bus_road_in)
		+ roundi(Vector3(BUS_FORECOURT_JOIN_X, y, BUS_PASS_Z).distance_to(bus_road_out[0]) * 1000.0)
	)
	if road_out.size() >= 2:
		var out_straight := road_out[road_out.size() - 2]
		_bus_out_curve_end_mm = LandsideDefinition.mm_along(bus_road_out, out_straight)
		var road_out_straight_mm := LandsideDefinition.mm_along(road_out, out_straight)
		_bus_out_delta_mm = road_out_straight_mm - _bus_out_curve_end_mm


func _build_bus_stop() -> void:
	var stop := definition.bus_stop
	if stop == null or stop.berths.is_empty():
		bus_stop_path = PackedVector3Array()
		bus_stop_end = 0
		bus_stop_stand = 0
		bus_stop_split = 0
		bus_stop_join = 0
		bus_stop_join_axis = 0
		bus_stop_slack = 0
		bus_stop_mm = 0
		return
	var road := definition.road_in
	var stand_pt := stop.berths[0]
	var b := LandsideDefinition.mm_along(road, stand_pt)
	if _bus_axis_delta_mm == 0:
		var split_flat := maxi(b - 8000, 0)
		var join_mm_flat := mini(b + 8000, out_mm)
		var points_flat := _prefix(road, split_flat)
		_append(points_flat, stand_pt)
		var stand_flat := LandsideDefinition.length_mm(points_flat)
		_append(points_flat, LandsideDefinition.point_on(road, join_mm_flat))
		var join_flat := LandsideDefinition.length_mm(points_flat)
		_append(points_flat, definition.road_out[0])
		bus_stop_path = points_flat
		bus_stop_end = LandsideDefinition.length_mm(points_flat)
		bus_stop_stand = stand_flat
		bus_stop_split = split_flat
		bus_stop_join = join_flat
		bus_stop_join_axis = join_mm_flat
		bus_stop_slack = maxi((join_flat - stand_flat) - (join_mm_flat - b), 0)
		bus_stop_mm = b
		return
	var y := stand_pt.y
	var start_pass := Vector3(stand_pt.x + 13.0, y, BUS_PASS_Z)
	var split := LandsideDefinition.mm_along(bus_road_in, start_pass)
	var points := _prefix(bus_road_in, split)
	_append_scurve(
		points, start_pass, Vector3(stand_pt.x + BUS_STAND_HALF_M, y, stand_pt.z), BUS_CURVE_STEPS
	)
	_append(points, stand_pt)
	var stand := LandsideDefinition.length_mm(points)
	var leave_pt := Vector3(stand_pt.x - BUS_STAND_HALF_M, y, stand_pt.z)
	_append(points, leave_pt)
	var p1 := Vector3(stand_pt.x - 2.0, y, stand_pt.z + 0.5)
	var p2 := Vector3(stand_pt.x - 5.5, y, stand_pt.z + 0.5)
	var p3 := Vector3(bus_road_out[0].x, y, bus_road_out[0].z)
	for i in range(1, 17):
		var t := float(i) / 16.0
		var u := 1.0 - t
		var pt := (
			u * u * u * leave_pt + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * p3
		)
		_append(points, pt)
	var join := LandsideDefinition.length_mm(points)
	var join_axis := out_mm + _bus_out_delta_mm
	bus_stop_path = points
	bus_stop_end = join
	bus_stop_stand = stand
	bus_stop_split = split
	bus_stop_join = join
	bus_stop_join_axis = join_axis
	bus_stop_slack = maxi((join - stand) - (join_axis - b), 0)
	bus_stop_mm = b


func _add_bay(bay_index: int) -> void:
	var b0 := bay_index * 2
	var b1 := b0 + 1
	if b1 >= definition.berth_count() or definition.berth_spot(b0) != definition.berth_spot(b1):
		bay_path.append(PackedVector3Array())
		bay_end.append(0)
		bay_stand.append(0)
		bay_split.append(0)
		bay_join.append(0)
		bay_join_mm.append(0)
		bay_join_axis.append(0)
		bay_slack.append(0)
		bay_mm.append(0)
		return
	var road := definition.road_in
	var center := (definition.berth_position(b0) + definition.berth_position(b1)) * 0.5
	var b := LandsideDefinition.mm_along(road, center)
	if _bus_axis_delta_mm == 0:
		var split_flat := maxi(b - 8000, 0)
		var join_mm_flat := mini(b + 8000, out_mm)
		var points_flat := _prefix(road, split_flat)
		_append(points_flat, center)
		var stand_flat := LandsideDefinition.length_mm(points_flat)
		_append(points_flat, LandsideDefinition.point_on(road, join_mm_flat))
		var join_flat := LandsideDefinition.length_mm(points_flat)
		_append(points_flat, definition.road_out[0])
		bay_path.append(points_flat)
		bay_end.append(LandsideDefinition.length_mm(points_flat))
		bay_stand.append(stand_flat)
		bay_split.append(split_flat)
		bay_join.append(join_flat)
		bay_join_mm.append(join_mm_flat)
		bay_join_axis.append(join_mm_flat)
		bay_slack.append(maxi((join_flat - stand_flat) - (join_mm_flat - b), 0))
		bay_mm.append(b)
		return
	var y := road[0].y
	var cx := center.x
	var points: PackedVector3Array
	var split: int
	if cx + BUS_APPROACH_M > BUS_FORECOURT_PASS_X:
		var start_east := Vector3(BUS_FORECOURT_SPLIT_X, y, road[0].z)
		split = _bus_curve_start_mm
		points = _prefix(bus_road_in, split)
		_append_scurve(points, start_east, Vector3(cx + BUS_STAND_HALF_M, y, BUS_BAY_Z), 16)
	else:
		var start_pass := Vector3(cx + BUS_APPROACH_M, y, BUS_PASS_Z)
		split = LandsideDefinition.mm_along(bus_road_in, start_pass)
		points = _prefix(bus_road_in, split)
		_append_scurve(
			points, start_pass, Vector3(cx + BUS_STAND_HALF_M, y, BUS_BAY_Z), BUS_CURVE_STEPS
		)
	_append(points, Vector3(cx, y, BUS_BAY_Z))
	var stand := LandsideDefinition.length_mm(points)
	_append(points, Vector3(cx - BUS_STAND_HALF_M, y, BUS_BAY_Z))
	var join: int
	var join_mm: int
	var join_axis: int
	if cx - BUS_APPROACH_M < BUS_FORECOURT_JOIN_X:
		_append_scurve(points, Vector3(cx - BUS_STAND_HALF_M, y, BUS_BAY_Z), bus_road_out[0], 16)
		join = LandsideDefinition.length_mm(points)
		join_mm = bus_out_mm
		join_axis = out_mm
	else:
		var join_pt := Vector3(cx - BUS_APPROACH_M, y, BUS_PASS_Z)
		_append_scurve(
			points, Vector3(cx - BUS_STAND_HALF_M, y, BUS_BAY_Z), join_pt, BUS_CURVE_STEPS
		)
		join = LandsideDefinition.length_mm(points)
		join_mm = LandsideDefinition.mm_along(bus_road_in, join_pt)
		join_axis = bus_in_to_axis(join_mm)
		_append(points, Vector3(BUS_FORECOURT_JOIN_X, y, BUS_PASS_Z))
		_append_scurve(
			points, Vector3(BUS_FORECOURT_JOIN_X, y, BUS_PASS_Z), bus_road_out[0], BUS_CURVE_STEPS
		)
	bay_path.append(points)
	bay_end.append(LandsideDefinition.length_mm(points))
	bay_stand.append(stand)
	bay_split.append(split)
	bay_join.append(join)
	bay_join_mm.append(join_mm)
	bay_join_axis.append(join_axis)
	bay_slack.append(maxi((join - stand) - (join_axis - b), 0))
	bay_mm.append(b)


static func _append_scurve(
	points: PackedVector3Array, from: Vector3, to: Vector3, steps: int
) -> void:
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		var s := 0.5 - 0.5 * cos(t * PI)
		_append(
			points, Vector3(lerpf(from.x, to.x, t), lerpf(from.y, to.y, t), lerpf(from.z, to.z, s))
		)


func _set_lot_paths(spot: int, lot: LandsideLotSpot) -> void:
	var paths: Array[PackedVector3Array] = []
	var ends: Array[int] = []
	var stands: Array[int] = []
	var backs: Array[int] = []
	for slot in lot.slots:
		var inside := _inside(lot, slot)
		var points := lot.access.duplicate()
		_append_all(points, inside)
		var stand := LandsideDefinition.length_mm(points)
		# Back the way it came; through the entrance in reverse, or out of the
		# entrance's own way out.
		var from := lot.entrance.size() if not lot.way_out.is_empty() else 0
		var way_out := inside.slice(from, inside.size() - 1)
		way_out.reverse()
		_append_all(points, way_out)
		_append_all(points, lot.way_out)
		_append(points, lot.exit[0])
		paths.append(points)
		ends.append(LandsideDefinition.length_mm(points))
		stands.append(stand)
		backs.append(stand + roundi(slot.distance_to(inside[inside.size() - 2]) * 1000.0))
	slot_path[spot] = paths
	slot_end[spot] = ends
	slot_stand[spot] = stands
	slot_back[spot] = backs
	var turn := lot.access.duplicate()
	_append(turn, lot.entrance[0] if not lot.entrance.is_empty() else lot.aisle_front)
	# Back out down the way-out ramp (from its point at the entrance's first
	# depth: the first point is inside the building), not across the slab edge.
	if not lot.way_out.is_empty():
		_append_all(turn, lot.way_out.slice(1))
	_append(turn, lot.exit[0])
	turn_path[spot] = turn
	turn_end[spot] = LandsideDefinition.length_mm(turn)


## The points between a berth's road line and its straight run: the way along
## `road` from `from_mm` for `length` mm in BERTH_TAPER.size() + 1 equal steps,
## each pushed `sideways` (road line to berth) by the share BERTH_TAPER gives
## it, the last step's share first when `out`. The two ends are the caller's.
static func _taper(
	road: PackedVector3Array,
	sideways: Vector3,
	from_mm: int,
	length: int,
	out: bool,
	taper: Array[float] = BERTH_TAPER
) -> PackedVector3Array:
	var points := PackedVector3Array()
	var steps := taper.size() + 1
	for k in taper.size():
		var covered := taper[taper.size() - 1 - k if out else k]
		var along := from_mm + roundi(float(length) * (k + 1) / steps)
		_append(points, LandsideDefinition.point_on(road, along) + sideways * covered)
	return points


## Inside the lot, from the gate to `slot`: through the entrance, then on the
## ground to the aisle front, or up the ramps of the decks below; along the
## aisle to the stall and into it.
static func _inside(lot: LandsideLotSpot, slot: Vector3) -> PackedVector3Array:
	var out := lot.entrance.duplicate()
	var deck := maxi(deck_of(lot, slot), 0)
	if deck == 0:
		_append(out, lot.aisle_front)
	for k in deck:
		var up := lot.ramps[k].duplicate()
		up.reverse()
		_append_all(out, up)
	_append(out, Vector3(lot.aisle_front.x, slot.y, slot.z))
	_append(out, slot)
	return out


## `points` up to `mm` along them, the last segment carried on past the end.
static func _prefix(points: PackedVector3Array, mm: int) -> PackedVector3Array:
	var out := PackedVector3Array([points[0]])
	var walked := 0
	for i in range(1, points.size()):
		var segment := roundi(points[i - 1].distance_to(points[i]) * 1000.0)
		if walked + segment >= mm:
			break
		walked += segment
		out.append(points[i])
	if mm > walked:
		out.append(LandsideDefinition.point_on(points, mm))
	return out


static func _append(points: PackedVector3Array, point: Vector3) -> void:
	if points.is_empty() or not points[points.size() - 1].is_equal_approx(point):
		points.append(point)


static func _append_all(points: PackedVector3Array, more: PackedVector3Array) -> void:
	for point in more:
		_append(points, point)
