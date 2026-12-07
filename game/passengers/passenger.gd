class_name Passenger
extends RefCounted
## One passenger as plain data, owned by PassengerSim. Distances are integer
## millimetres and times integer ticks, so a save restores the exact state.
## The journey stage and the stuck status are separate: a stuck passenger
## keeps its stage and says why it cannot go on.

enum Stage {
	SPAWNED,
	TO_CHECKIN,
	CHECKIN_QUEUE,
	CHECKIN,
	TO_SECURITY,
	SECURITY_QUEUE,
	SECURITY,
	TO_GATE,
	SITTING_DOWN,
	SEATED,
	STANDING,
	STANDING_UP,
	TO_EXIT,
	APRON,
	MADE,
	MISSED,
	# A cafe visit (CafeSim), appended so saved stage numbers keep their
	# meaning: walking to the counter queue, queuing, ordering, walking to the
	# reserved seat, sitting down, seated and standing up.
	CAFE_WALK,
	CAFE_QUEUE,
	CAFE_ORDER,
	CAFE_TO_SEAT,
	CAFE_SITTING_DOWN,
	CAFE_SEATED,
	CAFE_STANDING_UP,
	# A toilet visit (ToiletSim), appended after the cafe stages: walking to
	# the reserved stall's approach cell, stepping in to the turn spot,
	# sitting down, using it, standing up and stepping back out.
	TOILET_WALK,
	TOILET_ENTER,
	TOILET_SITTING_DOWN,
	TOILET_USE,
	TOILET_STANDING_UP,
	TOILET_EXIT,
	# A kiosk visit (ShopSim), appended after the toilet stages: walking to the
	# reserved browse slot and browsing there.
	SHOP_WALK,
	SHOP_BROWSE,
	# Riding a shuttle bus from a Bus Gate bay to a Remote Stand.
	ON_BUS,
	# Arrivals lifecycle (Arrivals A1; seams for A2 pickup & A3 claim).
	DEPLANING,
	TO_AIRSIDE_EXIT,
	TO_ROAD_EXIT,
	# Arrivals A2 landside pickup stages.
	TO_PARKED_CAR,
	TO_CURB_PICKUP,
	WAIT_CURB_PICKUP,
	# Arrivals A3 baggage claim stages.
	TO_CLAIM,
	AT_CLAIM,
	# Arrivals Starter Bus Stop pickup stages.
	TO_BUS_PICKUP,
	WAIT_BUS_PICKUP,
}

enum Direction { DEPARTING, ARRIVING }

## CROWDED is never a live status: it is only a missed passenger's cause
## (missed_stuck), held back in a boarding file when its doors closed
## (PassengerLifecycle.finish(), BoardingFiles.held_back()).
## GATE_FULL: a security queue front waiting for a gate seat or standing spot
## to reserve (GateCapacity); a miss while held so is recorded as CROWDED.
enum Stuck { NONE, NO_CHECKIN, NO_SECURITY, QUEUE_FULL, NO_ROUTE, EXIT_BLOCKED, CROWDED, GATE_FULL }

## Walk-out sub-phase once stage == Stage.MISSED (NONE for legacy/direct stage
## overrides).
enum MissedPhase { NONE, PAUSE, APRON_RETURN, TO_ENTRANCE, TO_ROAD, STUCK_WAIT, DONE }

const STRAIGHT_MM := 1000
const DIAGONAL_MM := 1414
const NO_CELL := Vector2i(-1, -1)
const MOOD_START := 70

var id := 0
var direction: Direction = Direction.DEPARTING
var flight_id := ""
## Optional amenity stops taken/allowed after crossing to landside on arrival.
var arrival_stops := 0
var arrival_stop_cap := 0
var arrival_done := false
## Arrivals A2: whether this passenger seeks a parked car before curb pickup,
## the claimed parked vehicle id (when TO_PARKED_CAR), and target curb berth.
var wants_parked_car := false
var wants_bus_pickup := false
var pickup_vehicle := 0
var pickup_berth := -1
## Arrivals A3: inbound bag id, target claim carousel object id, and whether claimed.
var claim_bag_id := 0
var claim_carousel := 0
var has_claimed_bag := false
## 0 or 1: which Toon character draws this passenger.
var variant := 0
## When it set out for the airport (ArrivalTypes): scheduled passengers draw
## one; debug and spawn_now passengers are typical.
var arrival_type: ArrivalTypes.Type = ArrivalTypes.Type.TYPICAL
var spawn_tick := 0
## The tick its flight starts boarding.
var boarding_tick := 0
var stage: Stage = Stage.SPAWNED
var stuck: Stuck = Stuck.NONE
## The tick the current stage began (sitting and standing durations).
var stage_tick := 0
## The cell the passenger last reached.
var at := NO_CELL
## The committed path, path[path_index] == at while it is walked.
var path: Array[Vector2i] = []
var path_index := 0
## Progress along the step from path[path_index] to the next cell.
var seg_mm := 0
## The station (object id) chosen for the current queue stage, 0 for none.
var station := 0
var service_end := 0
var seat_object := 0
var seat_cell := NO_CELL
var seat_front := NO_CELL
## The cell it stepped from onto its standing spot's cell (GateCapacity.to_spot()),
## or NO_CELL when it walked none: the way it faces there when the spot is on
## the cell's middle (ParkSide.stand_face()). Saved, as the path is cleared;
## set back to NO_CELL wherever its spot is given up (PassengerSim, GateCapacity,
## PassengerGates), so a saved one is one path step from `at` (any of its eight
## neighbours) while it stands or sets off (PassengerSnapshot refuses any other).
var stand_from := NO_CELL
## The placement ({"def", "anchor", "facing"}, Relocation.placement()) of the
## seat row it holds, as the sim last saw it; empty with no seat. Once the row
## moves it stays the placement being left (GateRelocation).
var seat_piece: Dictionary = {}
## Whether it is getting up from a seat row that moved, at seat_piece.
var seat_exiting := false
var exit_object := 0
## The walk outside the terminal, world points: the road to the entrance
## while SPAWNED (on the airport site), the exit door to the plane door
## from APRON on. Empty while neither is under way.
var apron: Array[Vector3] = []
var apron_mm := 0
var mood := MOOD_START
var late := false
var vip := false
var cleared := false
## Set when an edit touched the committed path; replanned on the next tick.
var needs_replan := false
var outcome_tick := -1
## Where the passenger was, and what blocked it, when the doors closed on it.
## Read only while stage is MISSED; the flight result panel groups on them.
var missed_stage: Stage = Stage.SPAWNED
var missed_stuck: Stuck = Stuck.NONE
var missed_phase: MissedPhase = MissedPhase.NONE
## Everything walked so far, path and the walks outside.
var odometer_mm := 0
## 0-100, rising once a simulated second; a cafe visit that serves food
## resets it (CafeSim).
var hunger := 0
## No cafe visit is considered before this tick (CafeSim's retry and browse
## cooldowns).
var cafe_cooldown := 0
## 0-100, rising once a simulated second; using a toilet stall resets it
## (ToiletSim). Drawn from the sim RNG at spawn.
var toilet_need := 0
## No toilet visit is considered before this tick (ToiletSim's retry cooldown).
var toilet_cooldown := 0
## 0-100, rising once a simulated second while waiting (BoredomSim); starts
## from the id, not the sim RNG. A finished kiosk browse resets it (ShopSim).
var boredom := 0
## No kiosk visit is considered before this tick (ShopSim's retry and browse
## cooldowns).
var shop_cooldown := 0
## What it brings to security (CarryOnTraits), drawn at spawn: 0 to 2 carry-on
## bags, and whether it carries liquids and whether it sets off the alarm.
var carry_on := 0
var checked_bag_color := 0
var liquids := false
var alarm := false
## Inside Stage.SECURITY (SecurityRuntime): the phase (SecurityRuntime.Phase,
## NONE outside it) and the integer work left in it. body_resolved is set once
## the arch wand pat-down finishes; bag_resolved is set once the carry-on bag
## search finishes.
var security_phase := 0
var security_work := 0
var body_resolved := false
var bag_resolved := false
## The sim tick a walker whose gate seat went while its roller parked stands
## collecting the bag to (ParkRecovery), 0 when it collects none.
var collect_tick := 0
## The sim tick its last walk on a path ended (QueueRipple.walk()): in a lane
## the walker behind it steps up QueueRipple.STAND_TICKS after.
var halt_tick := 0
## Whether it was late as it began sitting down at a gate seat, as the view
## saw it (ParkRecovery.note_sitting()): a late walker sets its roller down
## from the hand, with no park.
var sat_late := false
## True once the -6 mood comfort nudge for riding a shuttle bus was applied.
var bus_nudged := false
## Active bin-use detour after a cafe or kiosk visit: target bin object id (0
## when none), and tick tossing finishes (-1 while walking to the bin).
var bin_detour_bin := 0
var bin_detour_end := 0
## Its last thoughts, oldest first, PassengerThoughts.STRIDE numbers each
## (PassengerThoughts.record()).
var thoughts := PackedInt64Array()
## The tick each thought kind was last recorded, for repeat suppression apart
## from the shown list; empty until the first thought.
var thought_marks := PackedInt64Array()
## Transient in-memory lateness slack cache populated at tick boundary; never saved.
var _late_slack_tick := -1
var _late_slack_val := 0
var _late_slack_env_rev := -1
var _late_slack_duty_rev := -1
var _late_slack_flights_rev := -1
var _late_slack_stage: Stage = Stage.SPAWNED
var _late_slack_station := 0
var _late_slack_flight := ""
var _late_slack_late := false
var _late_slack_traits := 0
var _late_slack_boarding := false


## Whether the stage is one of a cafe visit's. The enum's order is not the
## journey's order for them: never compare one with < or > (StageKinds
## classifies every stage).
static func in_cafe(stage: Stage) -> bool:
	return StageKinds.facility(stage) == StageKinds.Facility.CAFE


## Whether the stage is one of a toilet visit's (never compare with < or >).
static func in_toilet(stage: Stage) -> bool:
	return StageKinds.facility(stage) == StageKinds.Facility.TOILET


static func segment_mm(a: Vector2i, b: Vector2i) -> int:
	return DIAGONAL_MM if a.x != b.x and a.y != b.y else STRAIGHT_MM


static func path_mm(cells: Array[Vector2i]) -> int:
	var mm := 0
	for i in range(1, cells.size()):
		mm += segment_mm(cells[i - 1], cells[i])
	return mm


## Octile distance in millimetres: the length of the best open-floor path.
static func octile_mm(a: Vector2i, b: Vector2i) -> int:
	var dx := absi(a.x - b.x)
	var dy := absi(a.y - b.y)
	return DIAGONAL_MM * mini(dx, dy) + STRAIGHT_MM * absi(dx - dy)


func is_moving() -> bool:
	return path_index < path.size() - 1


func is_arriving() -> bool:
	return direction == Direction.ARRIVING


func is_departing() -> bool:
	return direction == Direction.DEPARTING


func is_done() -> bool:
	return (
		stage == Stage.MADE
		or stage == Stage.MISSED
		or (direction == Direction.ARRIVING and arrival_done)
	)


## Whether this arriving passenger is outside the terminal (deplaning, sidewalk, or pickup).
func walking_outside() -> bool:
	return (
		(
			stage
			in [
				Stage.DEPLANING,
				Stage.TO_ROAD_EXIT,
				Stage.TO_PARKED_CAR,
				Stage.TO_CURB_PICKUP,
				Stage.WAIT_CURB_PICKUP,
				Stage.TO_BUS_PICKUP,
				Stage.WAIT_BUS_PICKUP,
			]
		)
		and not apron.is_empty()
	)


## Whether this missed passenger is actively walking an outside path (returning
## from the apron or walking from the terminal entrance down to the road).
func missed_walking_outside() -> bool:
	return (
		stage == Stage.MISSED
		and (missed_phase == MissedPhase.APRON_RETURN or missed_phase == MissedPhase.TO_ROAD)
		and not apron.is_empty()
	)


## Commits a path that starts at `at`.
func set_path(cells: Array[Vector2i]) -> void:
	path = cells
	path_index = 0
	seg_mm = 0


## Gives up the gate seat it holds.
func forget_seat() -> void:
	seat_object = 0
	seat_cell = NO_CELL
	seat_front = NO_CELL
	seat_piece = {}
	seat_exiting = false


func clear_path() -> void:
	path = [at]
	path_index = 0
	seg_mm = 0


## The last cell of the committed path, or `at` when there is none.
func path_end() -> Vector2i:
	return path[path.size() - 1] if not path.is_empty() else at


func remaining_mm() -> int:
	var mm := -seg_mm
	for i in range(path_index, path.size() - 1):
		mm += segment_mm(path[i], path[i + 1])
	return maxi(mm, 0)


## How far the sim walks it in a tick: at a run while late (PassengerSim._move(),
## SecurityForecast).
func pace_mm() -> int:
	return PassengerSim.RUN_MM if late else PassengerSim.WALK_MM


## The ticks it takes to walk `mm` at pace_mm().
func pace_ticks(mm: int) -> int:
	@warning_ignore("integer_division")
	return (maxi(mm, 0) + pace_mm() - 1) / pace_mm()


## Walks `mm` along the path. Leftover distance at the end is dropped.
func walk(mm: int) -> void:
	if not is_moving():
		return
	odometer_mm += mini(mm, remaining_mm())
	seg_mm += mm
	while path_index < path.size() - 1:
		var length := segment_mm(path[path_index], path[path_index + 1])
		if seg_mm < length:
			return
		seg_mm -= length
		path_index += 1
		at = path[path_index]
	seg_mm = 0


## Grid-space position (cell centres at +0.5) between `at` and the next cell.
func grid_position() -> Vector2:
	var here := Vector2(at) + Vector2(0.5, 0.5)
	if not is_moving() or seg_mm == 0:
		return here
	var next := path[path_index + 1]
	var t := seg_mm / float(segment_mm(at, next))
	return here.lerp(Vector2(next) + Vector2(0.5, 0.5), t)


func apron_total_mm() -> int:
	var mm := 0
	for i in range(1, apron.size()):
		mm += apron_segment_mm(i)
	return mm


## Measured in 3D, so a climb (the jet bridge's stair) costs walk time, and
## the spacing, the forecast and the boarding files all read the same length
## (decision bridge-boarding-sim-route-chosen-at-departure-from-the-fligh).
func apron_segment_mm(i: int) -> int:
	return roundi(apron[i - 1].distance_to(apron[i]) * 1000.0)


## World position along the walk outside at the current progress.
func apron_position() -> Vector3:
	var left := apron_mm
	for i in range(1, apron.size()):
		var length := apron_segment_mm(i)
		if left <= length:
			return apron[i - 1].lerp(apron[i], left / float(maxi(length, 1)))
		left -= length
	return apron[apron.size() - 1]
