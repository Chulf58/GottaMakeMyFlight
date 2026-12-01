class_name SecurityLooks
extends RefCounted
## What a passenger at security looks like on this tick, read from its
## SecurityRuntime phase (Security 7/8). Pure: it reads the sim and the lane
## geometry (SecurityLanes) and returns where the passenger wants to stand,
## which way it faces, where its tray is and where each carry-on bag is.
## PassengerViews and CarryOnProps draw from it; nothing here keeps state.
##
## At a lane: UNPACK steps toward the tray table and faces it; the bags move
## from the hands into a tray on the tray table, one by one as the unpack work
## runs. ARCH on the first pass: the tray rides the X-ray belt beside the
## passenger. PICKUP steps toward the pickup table, the tray waits there and
## the bags go back to the hands one by one. TO_BERTH, RETURN and LEAVE carry
## the bags. REPACK puts them on the floor in front of the passenger, who faces
## the return route it walks next, so it picks them up ahead of it rather
## than behind (from where a bag would pass through the body). On the second
## pass, after a repack, the passenger puts its bags on a tray again as it
## walks up to the unpack cell (without stopping there), and they ride the
## belt as on the first pass. At
## the basic scanner: SCAN carries the bags, REPACK puts them on the floor
## where the passenger stands, which holds the scanner. Outside security the
## bags are carried, and set down while seated (bag_homes(), floor_spot()) or
## on an activity visit (activity_floor()).
##
## Shared cells: the next queue front walks onto the unpack cell while the
## passenger before it still unpacks there, and a returner crosses the unpack
## cell on its second pass. A queue front of a lane therefore stops at the
## unpack cell's queue-side edge (QUEUE_EDGE_M from its centre) while another
## admitted passenger of that lane unpacks or is in ARCH within CLEAR_M of the
## unpack centre.

enum Home { NONE, HAND, TRAY, FLOOR }
enum Tray { NONE, IN, RIDE, OUT, INSPECT }
## The kinds of carry-on bag (decision carry-on-bag-kinds-backpack-shoulder-or-
## tote-bag-small-rolle): looks only, the sim never reads them.
enum Kind { CASE, BACKPACK, SHOULDER, ROLLER }
## How a kind is carried while its home is HAND: the hard case in the hand,
## the backpack worn on the back, the tote on one shoulder, the roller pulled.
enum Carry { HAND, BACK, SHOULDER, PULL }

## The interior kit piece that draws each kind.
const KIND_PIECES := {
	Kind.CASE: "carry_on_bag",
	Kind.BACKPACK: "carry_backpack",
	Kind.SHOULDER: "carry_shoulder_bag",
	Kind.ROLLER: "carry_roller",
}
const KIND_CARRY := {
	Kind.CASE: Carry.HAND,
	Kind.BACKPACK: Carry.BACK,
	Kind.SHOULDER: Carry.SHOULDER,
	Kind.ROLLER: Carry.PULL,
}
## Carry-on kinds eligible for two-bag passengers (rollers stay 1.0x on 1-bag guests).
const TWO_BAG_KINDS := [Kind.CASE, Kind.BACKPACK, Kind.SHOULDER]

## How far an unpacking or picking-up passenger steps toward its table.
const STEP_M := 0.15
## The step to the tray table eases out over this much of the arch walk, so
## the body walks off it into the arch rather than sideways (setting_off()).
const SETOFF_EASE_M := 0.3
## Ticks over which a basic-scanner passenger walks from the booth centre to
## the exit cell as Phase.SCAN completes (about 1.5 m at WALK_MM).
const BASIC_EXIT_WALK_TICKS := 15
## Ticks over which an alarming or liquids basic-scanner passenger steps from
## the booth centre to the airside half (0, 0) for BODY_CHECK / REPACK (0.5 m
## at WALK_MM).
const BASIC_HOLD_WALK_TICKS := 6
## A returner's arch walk (return_walk_mm()) is drawn by how far it has walked,
## in mm from the unpack cell's centre, never by its pace (the late flag can
## change on the way): its bags go into the tray from PUT_IN_BEFORE_MM before
## the centre to PUT_IN_PAST_MM past it (put_in_share()), the hand letting go
## at the centre (CarryLead.REACH_SHARE of the move), and it turns into the
## arch from RETURN_TURN_BEFORE_MM before to RETURN_TURN_PAST_MM past it
## (_return_corner_yaw()). Both end 0.65 m from the arch's centre or further.
const PUT_IN_BEFORE_MM := 750.0
const PUT_IN_PAST_MM := 250.0
## A returner with two bags puts them in one after the other, each over this
## much of that walk (put_in_window()): the bag on the tray's side first, from
## PUT_IN_BEFORE_MM before the centre, and the other ending PUT_IN_PAST_MM past
## it. Put in together, the bag from the far hand crossed in front of the body
## through the other on its way over (board 521e46a5). At 550 mm the first is
## down in the tray (CarryLead.REACH_SHARE short of its end) 37 mm before the
## other leaves its hand.
const PUT_IN_TWO_MM := 550.0
const RETURN_TURN_BEFORE_MM := 400.0
const RETURN_TURN_PAST_MM := 350.0
## Where a held-back queue front stands, from the unpack cell's centre.
const QUEUE_EDGE_M := 0.5
## A passenger in ARCH this near the unpack centre still holds the queue back:
## past the arch for one leaving, and the whole crossing for a returner, who
## starts its ARCH one cell to the side of the unpack cell.
const CLEAR_M := 1.05
## Two bags are drawn at this scale so both fit one tray.
const TWO_BAG_SCALE := 0.55
## A floor bag's centre, in front of the passenger.
const FLOOR_AHEAD_M := 0.56
## Two floor bags stand this far either side of the passenger's line.
const FLOOR_APART_M := 0.16
## A bag at a gate chair lies at the sitter's feet, this far ahead.
const SEAT_AHEAD_M := 0.62
## How far ahead of a gate chair's front (m, out of the chair) each of a two-bag
## guest's floor bags lies (gate_two_bag()), per body variant (0 male, 1
## female) and per bag (0 on the right, 1 on the left): the toe of that foot in
## the idle clip, the bag's back half at TWO_BAG_SCALE (0.132 m, a hard case)
## and 1 cm (board fc38d1b2). The male idle stance has the left foot 0.347 m
## ahead, the right 0.194 m; the female 0.190 m and 0.064 m.
const GATE_TWO_AHEAD_M := [[0.34, 0.49], [0.21, 0.34]]
## A bag at a cafe seat lies beside the chair, this far to the sitter's right.
const CAFE_BESIDE_M := 0.45
## A bag set down by a sofa or nap pod visitor stands upright on the floor
## beside the seat, on the side of the hand that carries it, its back face this
## far out from the seat's root (Mount_SitRoot) and its thickness (0.23 m at
## most) toward the legs (0.15 m out): inside the piece's own width (0.42 m
## out from a pod's or a sofa end seat's root, where a wall can stand). Lying
## flat, a hard case was 0.35 m across and went into the wall or the shin.
const ACTIVITY_BESIDE_M := 0.40
## And its middle this far ahead of the seat's root: the widest bag (0.39 m
## across) keeps 0.04 m clear of the piece's front, 0.15 m behind the root.
const ACTIVITY_AHEAD_M := 0.15
## A bag a showering visitor sets down stands upright outside the cubicle
## door the same way, its back face this far out from the cubicle's middle line
## (inside the cubicle's width, where a wall can stand beside the cell in front
## of the door) and its thickness toward the line, clear of the legs walking
## in (0.15 m out), on the side of the hand that carries it as the visitor
## faces the door.
const SHOWER_BAG_SIDE_M := 0.41
## Its middle this far out from the cubicle's middle: the widest bag (0.39 m
## across) keeps 0.03 m clear of the door's face at 0.42 m.
const SHOWER_BAG_OUT_M := 0.65
## A bag in a toilet stall stands upright on its end (STALL_UPRIGHT) with its
## back face this far out from the stall's footprint centre: against the inside
## of the closed door's leaves (0.881 m, less a 0.02 m gap), so the deepest bag
## (0.226 m) keeps 0.635 m out, clear of the seated and standing feet (about
## 0.55 m). Lying flat it was 0.35 m deep and the feet stood in it.
const STALL_BAG_M := 0.861
## A stall bag's own axes in the frame of a passenger facing out of the door:
## its length (z) up, so a roller stands on its wheels and a backpack's loop is
## on top; its back face (y = 0, a roller's rods) against the door and its
## front (a case's handle face) toward the seat; its width (x) across.
const STALL_UPRIGHT := Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP)


## The lane geometry of the station `p` is admitted at or queues for, or {}
## at a basic scanner or anywhere else.
static func lane_of(sim: PassengerSim, p: Passenger) -> Dictionary:
	var lanes := sim.layout.security_lanes
	if p.station == 0 or not lanes.is_complete(p.station):
		return {}
	return lanes.lane(p.station)


## A grid step as a world direction.
static func world_dir(step: Vector2i) -> Vector3:
	return Vector3(step.x, 0.0, step.y)


## Where `p` wants to be drawn, from its sim position: a step toward the table
## at UNPACK and PICKUP, held back at the queue edge as the header says, the
## step to the tray table easing out as it sets off into the arch
## (setting_off()), and zero otherwise. PassengerViews moves the drawn offset
## toward it at walking speed, and sets it exactly while setting off.
static func target_offset(sim: PassengerSim, p: Passenger) -> Vector3:
	if p.stage == Passenger.Stage.CHECKIN:
		return _checkin_offset(sim, p)
	var lane := lane_of(sim, p)
	if lane.is_empty():
		return _basic_scan_offset(sim, p)
	if p.stage == Passenger.Stage.SECURITY_QUEUE:
		return _queue_hold(sim, p, lane)
	if p.stage != Passenger.Stage.SECURITY:
		return Vector3.ZERO
	match p.security_phase:
		SecurityRuntime.Phase.UNPACK, SecurityRuntime.Phase.PICKUP:
			return world_dir(lane["side"]) * STEP_M
	if setting_off(sim, p):
		var walked := _arch_walked_mm(p) / (SETOFF_EASE_M * 1000.0)
		return world_dir(lane["side"]) * STEP_M * (1.0 - smoothstep(0.0, 1.0, walked))
	return Vector3.ZERO


static func _checkin_offset(sim: PassengerSim, p: Passenger) -> Vector3:
	if p.is_moving() or p.station <= 0 or not CheckedSuitcaseViews.wants_suitcase(sim, p):
		return Vector3.ZERO
	var record := sim.grid.get_object(p.station)
	if record.is_empty() or StringName(record["def"]) != BeltShaper.DESK:
		return Vector3.ZERO
	var ports := BuildCatalog.belt_ports(record["def"], record["anchor"], record["facing"])
	if ports.is_empty():
		return Vector3.ZERO
	var port: Dictionary = ports[0]
	var along := world_dir(port["side"])
	var to_belt := sim.grid.cell_to_world(port["cell"]) - sim.world_position(p)
	to_belt.y = 0.0
	var lateral := to_belt - along * to_belt.dot(along)
	if lateral.length_squared() < 0.001:
		return Vector3.ZERO
	return lateral.normalized() * 0.28 + along * 0.12


## Whether `p` walks its first pass's arch walk from the unpack cell (ARCH, the
## path still the one from the unpack cell to the arch cell). The step to the
## tray table eases out over its first SETOFF_EASE_M (target_offset()), set
## from how far it has walked, and it faces as setoff_yaw() says.
static func setting_off(sim: PassengerSim, p: Passenger) -> bool:
	if p.stage != Passenger.Stage.SECURITY or p.security_phase != SecurityRuntime.Phase.ARCH:
		return false
	var lane := lane_of(sim, p)
	return not lane.is_empty() and p.path.size() >= 2 and p.path[0] == lane["unpack"]


## The yaw a lane passenger is drawn with from UNPACK until it walks into the
## arch, or NAN where it does not apply (PassengerViews then turns it as any
## other). It turns from `from` (the yaw it had when UNPACK began, or NAN for
## the way it walked onto the unpack cell, arrival_yaw()) to the tray table
## over PassengerTurns.TURN_TICKS from the start of UNPACK, and to the arch's
## axis over as many ticks from the tick its last bag goes in the tray
## (LANE_UNPACK_BAG_TICKS of work left), so it stands turned most of the way
## when ARCH starts and finishes the turn on its first strides, read from how
## far it has walked at its pace. A one-bag passenger turns back before it
## has fully faced the table. Turned only once the walk began, the body was
## still 16 to 51 degrees off the axis at the arch's entry and its feet
## reached 0.45 to 0.65 m out against a 0.38 m half opening (finding
## why-does-the-body-reach-past-the-security-lane-arch-s-0-38-m). Set from the
## start yaw, the work left and the walk, never stepped from the yaw drawn
## before, so a view first drawn mid-turn (a load, a new view) draws the same
## yaw when it started from the way it walked in.
static func setoff_yaw(sim: PassengerSim, p: Passenger, from := NAN) -> float:
	if p.stage != Passenger.Stage.SECURITY:
		return NAN
	var lane := lane_of(sim, p)
	if lane.is_empty():
		return NAN
	var corner := _return_corner_yaw(sim, p)
	if not is_nan(corner):
		return corner
	var turn := float(PassengerTurns.TURN_TICKS)
	var toward := 1.0
	var back := 0.0
	if p.security_phase == SecurityRuntime.Phase.UNPACK:
		var done := SecurityRuntime.work_for(SecurityRuntime.Phase.UNPACK, p) - p.security_work
		toward = smoothstep(0.0, 1.0, done / turn)
		back = SecurityRuntime.LANE_UNPACK_BAG_TICKS - p.security_work
	elif setting_off(sim, p):
		# UNPACK is last drawn with one tick of work left, and ARCH's first tick
		# has walked one step already.
		var pace := PassengerSim.RUN_MM if p.late else PassengerSim.WALK_MM
		back = SecurityRuntime.LANE_UNPACK_BAG_TICKS - 1 + _arch_walked_mm(p) / float(pace)
	else:
		return NAN
	if is_nan(from):
		from = arrival_yaw(sim, p)
	var axis := -Vector2(lane["front"])
	var table := Vector2(lane["side"])
	var at_table := lerp_angle(from, atan2(table.x, table.y), toward)
	return lerp_angle(at_table, atan2(axis.x, axis.y), smoothstep(0.0, 1.0, back / turn))


## The yaw a returner (second pass, ARCH) is drawn with on its arch walk (the
## return route's end, the unpack cell, the arch cell) around the unpack
## cell's centre, where the walk turns from across the lane to along it, or
## NAN before that. It turns from the first step's heading to the arch's axis
## from RETURN_TURN_BEFORE_MM before the corner to RETURN_TURN_PAST_MM past it
## on a smoothstep, then faces the axis to the arch cell. Turned only once past
## the corner, a runner was still 46 degrees off the axis at the arch's entry
## and its free arm reached 0.66 m across the 0.38 m half opening (seed 1106001
## --lane, board 40d26b16). Set from the walked distance alone, so it never
## turns back when the pace changes, and never stepped from the yaw drawn before.
static func _return_corner_yaw(sim: PassengerSim, p: Passenger) -> float:
	var past := return_walk_mm(sim, p)
	if is_nan(past) or past < -RETURN_TURN_BEFORE_MM:
		return NAN
	var across := Vector2(p.path[1] - p.path[0])
	var along := Vector2(p.path[2] - p.path[1])
	var whole := RETURN_TURN_BEFORE_MM + RETURN_TURN_PAST_MM
	var share := smoothstep(0.0, 1.0, (past + RETURN_TURN_BEFORE_MM) / whole)
	return lerp_angle(atan2(across.x, across.y), atan2(along.x, along.y), share)


## How far (mm) returner `p` has walked its arch walk past the unpack cell's
## centre (negative before it), or NAN when it is not on that walk: a second
## pass (incident resolved) in ARCH, its path the return route's end, the
## unpack cell and the arch cell, short of the arch cell. Read from the saved
## path and the distance walked on it.
static func return_walk_mm(sim: PassengerSim, p: Passenger) -> float:
	if p.stage != Passenger.Stage.SECURITY or not (p.body_resolved and p.bag_resolved):
		return NAN
	if p.security_phase != SecurityRuntime.Phase.ARCH or p.path_index > 1:
		return NAN
	var lane := lane_of(sim, p)
	var route: Array = lane.get("return_route", [])
	var walk := p.path
	if route.is_empty() or walk.size() != 3 or walk[0] != route.back():
		return NAN
	if walk[1] != lane["unpack"]:
		return NAN
	var first := Passenger.segment_mm(walk[0], walk[1])
	return float(p.seg_mm - (first if p.path_index == 0 else 0))


## How far a returner's bag is through its move into the tray, 0 to 1, by the
## distance walked at `past` (return_walk_mm(), the body as drawn) over its
## `window` (put_in_window(), mm from the unpack cell's centre): by default
## PUT_IN_BEFORE_MM before the centre to PUT_IN_PAST_MM past it.
static func put_in_share(
	past: float, window := Vector2(-PUT_IN_BEFORE_MM, PUT_IN_PAST_MM)
) -> float:
	return clampf((past - window.x) / (window.y - window.x), 0.0, 1.0)


## Whether `p` is putting its bags into the tray at a lane: in Phase.UNPACK
## with carry-on bags (live S1), or on the second-pass returner arch walk
## (unreachable since S1 removed Phase.RETURN, kept for return_walk_mm()).
## A runner is drawn walking there and running on after it
## (PassengerViews._pose(), board b1754061).
static func putting_in(sim: PassengerSim, p: Passenger) -> bool:
	if p.carry_on <= 0:
		return false
	if (
		p.stage == Passenger.Stage.SECURITY
		and p.security_phase == SecurityRuntime.Phase.UNPACK
		and not lane_of(sim, p).is_empty()
	):
		return true
	var past := return_walk_mm(sim, p)
	return not is_nan(past) and past >= -PUT_IN_BEFORE_MM and past <= PUT_IN_PAST_MM


## The stretch of a returner's arch walk (mm from the unpack cell's centre, as
## return_walk_mm()) over which its bag `i` goes into the tray: the whole of
## PUT_IN_BEFORE_MM before to PUT_IN_PAST_MM past for one bag; for two, the bag
## on the tray's side (put_in_first()) over the first PUT_IN_TWO_MM of it and
## the other over the last, so the far bag crosses in front of the body only
## once the near one is down in the tray (board 521e46a5).
static func put_in_window(sim: PassengerSim, p: Passenger, i: int) -> Vector2:
	var whole := Vector2(-PUT_IN_BEFORE_MM, PUT_IN_PAST_MM)
	if p.carry_on < 2:
		return whole
	if i == put_in_first(sim, p):
		return Vector2(whole.x, whole.x + PUT_IN_TWO_MM)
	return Vector2(whole.y - PUT_IN_TWO_MM, whole.y)


## Which of a two-bag returner's bags goes into the tray first: the one on the
## tray table's side (lane "side") of the body facing the arch (bag i is in
## hand i, or worn on side i, 0 the right). Read from the lane alone, so it is
## the same on every draw, after a load too. A roller beside a hard case goes in
## after the case (tray_turn()).
static func put_in_first(sim: PassengerSim, p: Passenger) -> int:
	if roller_beside_case(p):
		return 0 if tray_turn(p, 0, true) == 0 else 1
	var lane := lane_of(sim, p)
	if lane.is_empty():
		return 0
	var facing := -Vector2(lane["front"])
	var right := Vector2(-facing.y, facing.x)
	return 0 if Vector2(lane["side"]).dot(right) > 0.0 else 1


## Whether returner `p`'s bag `i` has reached the start of its put-in window
## (put_in_window()) on its arch walk; true off that walk (_on_passage() decides).
static func _put_in_begun(sim: PassengerSim, p: Passenger, i: int) -> bool:
	var past := return_walk_mm(sim, p)
	return is_nan(past) or past >= put_in_window(sim, p, i).x


## The yaw a lane passenger faces as it reaches the unpack cell: along the last
## step of the path it walked there (an empty lane may be walked into from the
## side), or along the arch's axis with no step (a queue front held back at the
## cell's edge faces the lane). Read from the saved path, so a view first drawn
## during UNPACK starts its turn from the same yaw.
static func arrival_yaw(sim: PassengerSim, p: Passenger) -> float:
	var lane := lane_of(sim, p)
	var way := -Vector2(lane["front"]) if not lane.is_empty() else Vector2.ZERO
	var last := mini(p.path_index, p.path.size() - 1)
	if last >= 1 and p.path[last] == p.at:
		way = Vector2(p.path[last] - p.path[last - 1])
	return atan2(way.x, way.y)


## How far `p` has walked along its path, in millimetres.
static func _arch_walked_mm(p: Passenger) -> int:
	var mm := p.seg_mm
	for i in mini(p.path_index, p.path.size() - 1):
		mm += Passenger.segment_mm(p.path[i], p.path[i + 1])
	return mm


## The ground direction (x, z) `p` faces while it works, or ZERO to keep its
## heading: the tray table at UNPACK, the pickup table at PICKUP, the return
## route at a lane's REPACK, and the lane while a queue front is held back.
static func face(sim: PassengerSim, p: Passenger) -> Vector2:
	var lane := lane_of(sim, p)
	if lane.is_empty():
		if (
			p.stage == Passenger.Stage.SECURITY
			and (
				p.security_phase
				in [
					SecurityRuntime.Phase.SCAN,
					SecurityRuntime.Phase.BODY_CHECK,
					SecurityRuntime.Phase.REPACK,
				]
			)
		):
			var passage: Array = sim.layout.passages.get(p.station, [])
			if passage.size() >= 2:
				return Vector2(passage[passage.size() - 1] - passage[0])
		return Vector2.ZERO
	if p.stage == Passenger.Stage.SECURITY_QUEUE:
		var held := _queue_hold(sim, p, lane) != Vector3.ZERO
		return -Vector2(lane["front"]) if held else Vector2.ZERO
	if p.stage != Passenger.Stage.SECURITY:
		return Vector2.ZERO
	match p.security_phase:
		SecurityRuntime.Phase.UNPACK, SecurityRuntime.Phase.PICKUP:
			return Vector2(lane["side"])
		SecurityRuntime.Phase.REPACK:
			if int(lane.get("search_table_id", 0)) != 0:
				return -Vector2(lane["side"])
			return Vector2(lane["front"])
	return Vector2.ZERO


## Where the tray of `p` is: on the tray table at UNPACK, riding the belt in
## ARCH, on the pickup table at PICKUP, or on the attached search table at
## TO_BERTH/REPACK.
static func tray(sim: PassengerSim, p: Passenger) -> Tray:
	var lane := lane_of(sim, p)
	if p.stage != Passenger.Stage.SECURITY or lane.is_empty():
		return Tray.NONE
	match p.security_phase:
		SecurityRuntime.Phase.UNPACK:
			return Tray.IN
		SecurityRuntime.Phase.ARCH, SecurityRuntime.Phase.BODY_CHECK:
			return Tray.RIDE if _on_passage(sim, p) else Tray.NONE
		SecurityRuntime.Phase.PICKUP:
			return Tray.OUT
		SecurityRuntime.Phase.TO_BERTH, SecurityRuntime.Phase.REPACK:
			if int(lane.get("search_table_id", 0)) != 0:
				return Tray.INSPECT
	return Tray.NONE


## Where each of the carry-on bags of `p` is (Home), one entry per bag, for
## the whole visit: in hand, on the floor while seated at a gate chair, a
## cafe seat or in a toilet stall, and at security as the header says.
static func bag_homes(sim: PassengerSim, p: Passenger) -> Array[Home]:
	var out: Array[Home] = []
	if p.stage == Passenger.Stage.SECURITY:
		for i in p.carry_on:
			out.append(_security_home(sim, p, i))
		return out
	var seated := _seated(sim, p)
	for i in p.carry_on:
		var down := seated or _lost_chair_roller(p, i)
		out.append(Home.FLOOR if down and not _rolled_up(sim, p, i) else Home.HAND)
	return out


## Whether bag `index` of `p` is a roller on the floor of a gate chair that
## was removed while `p` stands up from it (the sim clears the seat and the
## walker keeps rising). It stays down until the stand-up has run
## (_rolled_up()), as with the chair there: taken at once, the pick-up began
## on a body still rising.
static func _lost_chair_roller(p: Passenger, index: int) -> bool:
	return (
		p.stage == Passenger.Stage.STANDING_UP
		and p.seat_object == 0
		and bag_kind(p, index) == Kind.ROLLER
	)


## Whether bag `index` of `p` is a roller taken off the floor into the pull
## while `p` stands up from a gate chair or a cafe seat: once it is up,
## STAND_UP_TICKS in (decision standing-up-with-a-roller-stand-up-then-pick-up-
## then-walk). It stands ParkRecovery.UP_HOLD_TICKS more while the roller is
## picked up, at a gate chair's front (ParkRecovery.stand_up_ticks()) or where
## it sat at a cafe seat (CafeSim.up_ticks()). Started on a body still rising,
## the hand fell short and the bag jumped into it; at a cafe seat the pick-up
## began RollerPark.UP_LEAD_TICKS before the stand-up ended (board 2c659e42).
static func _rolled_up(sim: PassengerSim, p: Passenger, index: int) -> bool:
	if p.stage not in [Passenger.Stage.STANDING_UP, Passenger.Stage.CAFE_STANDING_UP]:
		return false
	if bag_kind_for(sim, p, index) != Kind.ROLLER:
		return false
	return sim.tick - p.stage_tick >= PassengerSim.STAND_UP_TICKS


## Which hand holds bag `index` of `p` when it is carried: 0 the right, 1 the
## left. Two bags take one hand each. One bag is in the right hand, unless
## the cell beside the passenger on its right, for the way it walks (or last
## walked), is closed off by a wall or holds an object (a lane part, a desk)
## and the left is open: then the left, so the bag passes on the open side.
## On an activity visit the way is the one it faces to set its bags down
## (_stay_step), so the bag goes down on the open side. Near a booth seat or a
## sofa or nap pod where a roller parks beside the guest, ParkSide has the
## last word: the open side when only one side is walled.
static func hand_of(sim: PassengerSim, p: Passenger, index: int) -> int:
	if p.carry_on > 1:
		return index
	var checked := checked_hand(sim, p)
	if checked >= 0 and bag_kind_for(sim, p, index) != Kind.SHOULDER:
		return 1 - checked
	return ParkSide.hand(sim, p, _cell_hand(sim, p))


## hand_of()'s one-cell look for a one-bag guest: 1 (the left) when the cell
## beside it on its right is closed and the one on its left open, else 0.
static func _cell_hand(sim: PassengerSim, p: Passenger) -> int:
	var step := _stay_step(sim, p)
	if step == Vector2i.ZERO and p.path.size() >= 2:
		var at := clampi(p.path_index, 0, p.path.size() - 2)
		step = p.path[at + 1] - p.path[at]
	if step == Vector2i.ZERO:
		return 0
	var right := world_dir(step).cross(Vector3.UP)
	var right_step := Vector2i(signi(roundi(right.x)), signi(roundi(right.z)))
	var cell := p.at
	if _closed(sim.grid, cell, right_step) and not _closed(sim.grid, cell, -right_step):
		return 1
	return 0


## The grid way an activity visitor (ActivityPoses.kind not NONE) faces as it
## sets its bags down and picks them up: out of the piece on a sofa or nap pod
## seat, into it at the shower's door. Zero for any other passenger. Its
## visit's path is only its own cell (ShopSim clears it), so the way it walked
## in is gone; this way comes from the piece, the same after a load.
static func _stay_step(sim: PassengerSim, p: Passenger) -> Vector2i:
	var kind := ActivityPoses.kind(sim, p)
	if kind == ActivityPoses.Kind.NONE:
		return Vector2i.ZERO
	var out := ActivityPoses.stay_frame(sim, p).basis.z
	var step := Vector2i(roundi(out.x), roundi(out.z))
	return -step if kind == ActivityPoses.Kind.SHOWER else step


## The kind of carry-on bag `index` of `p`: a fixed hash of the passenger's id
## and the bag's index, so a save, a load and a replay draw the same bags
## without any saved state, and the sim RNG is not drawn from. Rollers go only
## to one-bag passengers (decision roller-suitcases-full-size-only-on-one-bag-
## passengers), so every roller renders at 1.0x scale; two-bag passengers pick
## from CASE, BACKPACK and SHOULDER, and a second bag never repeats a backpack
## (or a roller for <= 1 bags).
static func bag_kind(p: Passenger, index: int) -> Kind:
	if p.carry_on > 1:
		var count := TWO_BAG_KINDS.size()
		var first_idx := _mix(p.id * 2) % count
		if index == 0:
			return TWO_BAG_KINDS[first_idx]
		var second_idx := _mix(p.id * 2 + 1) % count
		if second_idx == first_idx and TWO_BAG_KINDS[first_idx] in [Kind.BACKPACK, Kind.SHOULDER]:
			second_idx = (first_idx + 1 + _mix(p.id * 2 + 7) % (count - 1)) % count
		return TWO_BAG_KINDS[second_idx]
	var first := _mix(p.id * 2) % Kind.size() as Kind
	if index == 0:
		return first
	var second := _mix(p.id * 2 + 1) % Kind.size() as Kind
	if second == first and first in [Kind.BACKPACK, Kind.ROLLER, Kind.SHOULDER]:
		second = (first + 1 + _mix(p.id * 2 + 7) % (Kind.size() - 1)) % Kind.size() as Kind
	return second


static func trip_has_checked_bag(sim: PassengerSim, p: Passenger) -> bool:
	if sim == null or p == null:
		return false
	if p.is_arriving():
		return p.has_claimed_bag and not p.arrival_done
	return CheckedSuitcaseViews.has_connected_bag_room(sim) and Bag.passenger_checks_bag(p.id)


static func bag_kind_for(sim: PassengerSim, p: Passenger, index: int) -> Kind:
	if p == null:
		return Kind.CASE
	if not trip_has_checked_bag(sim, p):
		return bag_kind(p, index)
	if p.carry_on <= 1:
		var base := bag_kind(p, index)
		if base == Kind.ROLLER:
			return TWO_BAG_KINDS[_mix(p.id * 2 + index + 5) % TWO_BAG_KINDS.size()]
		return base
	var first := bag_kind(p, 0)
	var second := bag_kind(p, 1)
	if first == Kind.BACKPACK or second == Kind.BACKPACK:
		return first if index == 0 else second
	return Kind.BACKPACK if index == 0 else second


static func checked_hand(sim: PassengerSim, p: Passenger) -> int:
	if not CheckedSuitcaseViews.wants_suitcase(sim, p):
		return -1
	if p.carry_on <= 0:
		return 0
	if p.carry_on == 1:
		return 1 if bag_kind_for(sim, p, 0) == Kind.SHOULDER else 0
	return 0 if bag_kind_for(sim, p, 0) == Kind.BACKPACK else 1


## How bag `index` of `p` is carried while in hand (Carry).
static func carry_of(p: Passenger, index: int) -> Carry:
	return KIND_CARRY[bag_kind(p, index)]


## How bag `index` of `p` is carried while in hand (Carry), matching
## bag_kind_for(sim, p, index) when a connected bag room enforces a backpack.
static func carry_of_for(sim: PassengerSim, p: Passenger, index: int) -> Carry:
	return KIND_CARRY[bag_kind_for(sim, p, index)]


## The side a worn shoulder bag hangs on: 0 the right, 1 the left, by its
## index (stable, so a narrow cell never moves it across).
static func worn_side(index: int) -> int:
	return index % 2


## A 32-bit integer mixer (a non-negative result).
static func _mix(value: int) -> int:
	var x := value & 0xFFFFFFFF
	x = ((x >> 16) ^ x) * 0x45D9F3B & 0xFFFFFFFF
	x = ((x >> 16) ^ x) * 0x45D9F3B & 0xFFFFFFFF
	return (x >> 16) ^ x


## Whether `p` carries its bags in front of the body: when the cell it stands
## on, or the next cell it walks into, is closed on both flanks for the way it
## walks (decision in-a-cell-closed-on-both-sides-a-passenger-carries-their-
## bag). A side-carried bag reaches about 0.55-0.6 m out, more than such a
## cell leaves. Standing still, the cell it stands on and its last step count.
## Held in a boarding file (RollerPark.filed_still()) its path is open but it
## takes no step, so it counts as standing: with no step taken on the path it
## reads as it did before the path (false), as no path does, else the cell it
## stands on and its last step count (board aa2db71d: a stander held at the
## gate read the step it had not taken, and its stood roller tipped).
## A basic scanner booth's cells count as closed on both sides, standing or
## walking (decision basic-scanner-booth-passengers-carry-their-bags-in-front-
## and): its panels leave about 0.41 m either side of the centre line.
static func carry_front(sim: PassengerSim, p: Passenger) -> bool:
	if in_booth_passage(sim, p):
		return true
	if p.path.size() < 2:
		return false
	var held := p.is_moving() and RollerPark.filed_still(sim, p)
	if held and p.path_index == 0:
		return false
	var at := p.path_index - 1 if held else clampi(p.path_index, 0, p.path.size() - 2)
	var step := p.path[at + 1] - p.path[at]
	if step == Vector2i.ZERO:
		return false
	var right := world_dir(step).cross(Vector3.UP)
	var flank := Vector2i(signi(roundi(right.x)), signi(roundi(right.z)))
	var cells: Array[Vector2i] = [p.at]
	if p.is_moving() and not held:
		cells.append(p.path[at + 1])
	for cell in cells:
		if _closed(sim.grid, cell, flank) and _closed(sim.grid, cell, -flank):
			return true
	return false


## Whether `p` is in Phase.SCAN of a basic security_scanner with a valid passage.
static func in_basic_scan(sim: PassengerSim, p: Passenger) -> bool:
	if p.stage != Passenger.Stage.SECURITY or p.security_phase != SecurityRuntime.Phase.SCAN:
		return false
	if not lane_of(sim, p).is_empty():
		return false
	return sim.layout.passages.get(p.station, []).size() >= 3


static func _in_basic_booth_hold(sim: PassengerSim, p: Passenger) -> bool:
	if p.stage != Passenger.Stage.SECURITY:
		return false
	if (
		p.security_phase != SecurityRuntime.Phase.SCAN
		and p.security_phase != SecurityRuntime.Phase.BODY_CHECK
	):
		return false
	if not lane_of(sim, p).is_empty():
		return false
	return sim.layout.passages.get(p.station, []).size() >= 3


## Holds a basic-scanner passenger inside the booth centre while Phase.SCAN work
## remains, then walks smoothly to the exit cell (or to the airside booth half
## passage[2] when BODY_CHECK / REPACK follows, holding there face-to-face with
## the officer at (0, -1) until cleared).
static func _basic_scan_offset(sim: PassengerSim, p: Passenger) -> Vector3:
	if p.stage != Passenger.Stage.SECURITY or not lane_of(sim, p).is_empty():
		return Vector3.ZERO
	var passage: Array = sim.layout.passages.get(p.station, [])
	if passage.size() < 3:
		return Vector3.ZERO
	var hold_at := sim.grid.cell_to_world(passage[2])
	if (
		p.security_phase == SecurityRuntime.Phase.BODY_CHECK
		or p.security_phase == SecurityRuntime.Phase.REPACK
	):
		return hold_at - sim.world_position(p)
	if p.security_phase != SecurityRuntime.Phase.SCAN:
		return Vector3.ZERO
	var entry := sim.grid.cell_to_world(passage[0])
	var exit_at := sim.grid.cell_to_world(passage[passage.size() - 1])
	var scan_at := (sim.grid.cell_to_world(passage[1]) + hold_at) * 0.5
	var span := exit_at - entry
	span.y = 0.0
	var total_m := span.length()
	if total_m <= 0.001:
		return Vector3.ZERO
	var dir := span / total_m
	var sim_along := (sim.world_position(p) - entry).dot(dir)
	var scan_along := (scan_at - entry).dot(dir)
	var drawn_along := minf(sim_along, scan_along)
	if SecurityRuntime.incident_open(p):
		var hold_along := (hold_at - entry).dot(dir)
		if p.security_work <= BASIC_HOLD_WALK_TICKS:
			var frac := (
				1.0
				- clampf(float(p.security_work - 1) / float(BASIC_HOLD_WALK_TICKS - 1), 0.0, 1.0)
			)
			var out_along := lerpf(scan_along, hold_along, frac)
			drawn_along = minf(sim_along, out_along)
	elif p.security_work <= BASIC_EXIT_WALK_TICKS:
		var frac := (
			1.0 - clampf(float(p.security_work - 1) / float(BASIC_EXIT_WALK_TICKS - 1), 0.0, 1.0)
		)
		var out_along := lerpf(scan_along, total_m, frac)
		drawn_along = minf(sim_along, out_along)
	return dir * (drawn_along - sim_along)


## Whether `p` stands in a basic scanner booth, walks into one now, or waits
## at a booth's entry cell in the security queue (or, still on its way to
## security, walks into or stands on its own booth's entry): there its bags are carried
## in front and its free arms tucked in (CarryOnProps). The entry counts so the
## turn has ended before the bags reach the booth's rails; leaving, the cell it
## stands on stays a booth cell until it arrives in the cell past the booth.
static func in_booth_passage(sim: PassengerSim, p: Passenger) -> bool:
	if in_booth(sim.grid, p.at):
		return true
	if _in_basic_booth_hold(sim, p):
		var drawn := sim.world_position(p) + _basic_scan_offset(sim, p)
		if in_booth(sim.grid, sim.grid.world_to_cell(drawn)):
			return true
	var queued := p.stage == Passenger.Stage.SECURITY_QUEUE or p.stage == Passenger.Stage.SECURITY
	if queued and _booth_entry(sim, p.at):
		return true
	# Arrived at its own entry on the way, it joins the queue next tick.
	if p.stage == Passenger.Stage.TO_SECURITY and _own_entry(sim, p, p.at):
		return true
	if not p.is_moving() or p.path.size() < 2:
		return false
	var at := clampi(p.path_index, 0, p.path.size() - 2)
	var next := p.path[at + 1]
	if in_booth(sim.grid, next):
		return true
	# Walking up to the entry it starts a step early, so the turn (after a
	# roller's lift into the hand, CarryOnProps) ends before the booth's rails.
	if queued:
		return _booth_entry(sim, next)
	# So does a walker still on its way to security that walks into its own
	# booth's entry: with no queue it is admitted there without stopping, and
	# started at the entry it was still turning 1.4 m out.
	return p.stage == Passenger.Stage.TO_SECURITY and _own_entry(sim, p, next)


## Whether `cell` is the entry cell of the basic scanner `p` chose (its station).
static func _own_entry(sim: PassengerSim, p: Passenger, cell: Vector2i) -> bool:
	var passage: Array = sim.layout.passages.get(p.station, [])
	return passage.size() > 1 and passage[0] == cell and in_booth(sim.grid, passage[1])


## Whether `cell` is the entry cell of a basic scanner's passage.
static func _booth_entry(sim: PassengerSim, cell: Vector2i) -> bool:
	var layout: TerminalLayout = sim.layout
	for id: int in layout.scanners:
		var passage: Array = layout.passages.get(id, [])
		if not passage.is_empty() and passage[0] == cell and in_booth(sim.grid, passage[1]):
			return true
	return false


## Whether `cell` lies inside a basic scanner booth (a security_scanner).
static func in_booth(grid: BuildGrid, cell: Vector2i) -> bool:
	return def_at(grid, cell) == &"security_scanner"


## Whether `p` stands in a security lane's arch or walks into one now: there
## its free arms tuck in as at a basic scanner booth (CarryOnProps), since the
## arch is narrowed to fit inside its cell beside a wall (decision security-
## lane-arch-is-narrowed-to-fit-inside-its-cell-beside-a). Its bags are in the
## tray then, so nothing goes to the front. Leaving, the arch cell counts until
## it arrives in the cell past it.
static func in_arch_passage(sim: PassengerSim, p: Passenger) -> bool:
	if def_at(sim.grid, p.at) == SecurityLanes.ARCH:
		return true
	if not p.is_moving() or p.path.size() < 2:
		return false
	var at := clampi(p.path_index, 0, p.path.size() - 2)
	return def_at(sim.grid, p.path[at + 1]) == SecurityLanes.ARCH


## The def id of the object on `cell`, or an empty name.
static func def_at(grid: BuildGrid, cell: Vector2i) -> StringName:
	var id := grid.object_at(cell)
	return StringName(grid.get_object(id).get("def", "")) if id != 0 else &""


## Whether either straight part of a (possibly diagonal) step out of `cell`
## is closed (_side_closed).
static func _closed(grid: BuildGrid, cell: Vector2i, toward: Vector2i) -> bool:
	if toward.x != 0 and _side_closed(grid, cell, Vector2i(toward.x, 0)):
		return true
	return toward.y != 0 and _side_closed(grid, cell, Vector2i(0, toward.y))


## The scale every bag of `p` is drawn at.
static func bag_scale(p: Passenger) -> float:
	return TWO_BAG_SCALE if p.carry_on > 1 else 1.0


## Bag `index` of `count`, relative to the tray's mount: centred for one bag,
## end to end along the tray's length for two.
static func in_tray(index: int, count: int, bag_length: float) -> Vector3:
	if count < 2:
		return Vector3.ZERO
	var half := bag_length * TWO_BAG_SCALE * 0.5 + 0.003
	return Vector3(0.0, 0.0, half if index == 0 else -half)


## Where floor bag `index` of `count` of `p` lies, in the passenger's frame
## (+z ahead, +x its left, on the floor): at the feet of a gate chair (a
## two-bag guest's in the chair front's frame, gate_two_bag()), beside
## a cafe seat (the table is ahead), upright against the door inside a toilet
## stall (stall_floor()), and ahead of a repacking passenger. One bag lies
## across the passenger's line, two lie along it side by side, each on the side
## of the hand that carries it (bag i in hand i, 0 the right, -x), so the hands
## do not cross to set them down or pick them up (in a stall, two stand side by
## side across it).
static func floor_spot(sim: PassengerSim, p: Passenger, index: int, count: int) -> Transform3D:
	var across := Basis(Vector3.UP, PI / 2.0) if count < 2 else Basis.IDENTITY
	var side := 0.0 if count < 2 else (-FLOOR_APART_M if index == 0 else FLOOR_APART_M)
	var where := StageKinds.location(p.stage)
	if where == StageKinds.Location.FACILITY_SEAT and _in_stall(sim, p):
		# On the stall's floor against the door, ahead of the feet.
		var stall := sim.toilets.visit_of(p.id).stall
		var out := world_dir(stall["front"])
		var body := Transform3D(Basis(Vector3.UP, atan2(out.x, out.z)), sim.world_position(p))
		var spot := body.affine_inverse() * stall_floor(stall, index, count)
		spot.origin.y = 0.0
		return spot
	if where == StageKinds.Location.FACILITY_SEAT:
		# Beside the chair, lying along it, bag 0 ahead of bag 1.
		var along := 0.0 if count < 2 else -side
		return Transform3D(Basis.IDENTITY, Vector3(-CAFE_BESIDE_M, 0.0, along))
	if count >= 2 and gate_two_front(sim, p) != null:
		# In the chair front's frame (gate_two_front(), CarryPlace lays it there),
		# ahead of the toes of the body standing at the front: SEAT_AHEAD_M ahead
		# of the sim's spot, which goes back into the seat while the body is
		# still drawn standing at the front (SitHold), lay on its own foot (board
		# fc38d1b2).
		return gate_two_bag(PassengerLooks.body_of(p.id, p.variant), index)
	if where == StageKinds.Location.GATE_SEAT:
		return Transform3D(across, Vector3(side, 0.0, SEAT_AHEAD_M))
	return Transform3D(across, Vector3(side, 0.0, FLOOR_AHEAD_M))


## The frame (world, on the floor) a two-bag guest `p`'s floor bags that are
## not a roller lie in at a gate chair (gate_two_bag()), fixed while the body
## stands at the front, eases into the seat and back out: the chair front's
## cell centre facing out of the chair. Null when `p` is not sitting down,
## seated or standing up at a gate chair.
static func gate_two_front(sim: PassengerSim, p: Passenger) -> Variant:
	if StageKinds.location(p.stage) != StageKinds.Location.GATE_SEAT:
		return null
	if p.seat_cell == Passenger.NO_CELL:
		return null
	var front_at := sim.grid.cell_to_world(p.seat_front)
	var out := front_at - sim.grid.cell_to_world(p.seat_cell)
	return Transform3D(Basis(Vector3.UP, atan2(out.x, out.z)), front_at)


## Where floor bag `index` of a two-bag guest of body `look`
## (PassengerLooks.BODIES index) lies at a gate chair, in the chair front's
## frame (the front cell's centre on the floor, +z out of the chair): along the
## line, FLOOR_APART_M out on the side of the hand that carries it, ahead of
## that foot's toe (GATE_TWO_AHEAD_M).
static func gate_two_bag(look: int, index: int) -> Transform3D:
	var variant := clampi(look / PassengerLooks.PER_VARIANT, 0, GATE_TWO_AHEAD_M.size() - 1)
	var side := -FLOOR_APART_M if index == 0 else FLOOR_APART_M
	return Transform3D(Basis.IDENTITY, Vector3(side, 0.0, GATE_TWO_AHEAD_M[variant][index]))


## Where each of the `count` floor bags of an activity visitor `p` stands, in
## the world (empty for any other passenger): fixed while the body steps onto
## its seat and off, or into the shower and out (ActivityPoses.stay_frame).
## Each stands upright on its end (a roller on its wheels) on the floor, its
## back face (y = 0) outward and its thickness toward the body: by a sofa or
## nap pod seat in front of the piece, beside the legs on the side of the hand
## that carries it (ACTIVITY_BESIDE_M, ACTIVITY_AHEAD_M); at the shower
## outside the door, on the side of its hand as the visitor faces the door
## (SHOWER_BAG_SIDE_M, SHOWER_BAG_OUT_M). Each origin is on the floor;
## CarryOnProps lifts a bag by its own bounds onto it (on_floor()).
static func activity_floor(sim: PassengerSim, p: Passenger, count: int) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var kind := ActivityPoses.kind(sim, p)
	if kind == ActivityPoses.Kind.NONE:
		return out
	var frame := ActivityPoses.stay_frame(sim, p)
	var shower := kind == ActivityPoses.Kind.SHOWER
	for i in count:
		# +1 on the left of one facing out of the piece, -1 on its right; facing
		# the shower's door the hands swap sides.
		var side := 1.0 if hand_of(sim, p, i) == 1 else -1.0
		if shower:
			side = -side
		# Its length (z) up, its back (y) outward.
		var upright := Basis(Vector3(0.0, 0.0, -side), Vector3(-side, 0.0, 0.0), Vector3.UP)
		var at := Vector3(side * ACTIVITY_BESIDE_M, 0.0, ACTIVITY_AHEAD_M)
		if shower:
			at = Vector3(side * SHOWER_BAG_SIDE_M, 0.0, SHOWER_BAG_OUT_M)
		out.append(frame * Transform3D(upright, at))
	return out


## A floor bag of bounds `box` (scale 1) at `spot` (activity_floor()) drawn at
## `scale_by`: lifted so its lowest point is on the floor under the spot
## (the CarryOnProps placement of an activity visitor's floor bags).
static func on_floor(spot: Transform3D, box: AABB, scale_by: float) -> Transform3D:
	var placed := Transform3D(spot.basis.scaled(Vector3.ONE * scale_by), spot.origin)
	return placed.translated(Vector3.UP * (spot.origin.y - StallCarry.lowest(placed, box)))


## Whether the edge of `cell` toward `toward` (a straight grid step) has a
## wall, or the cell beyond holds an object.
static func _side_closed(grid: BuildGrid, cell: Vector2i, toward: Vector2i) -> bool:
	var side := BuildGrid.SIDE_STEP.find(toward)
	if side < 0:
		return false
	return grid.has_wall(cell, side) or grid.object_at(cell + toward) != 0


## Whether `p` sits at a gate chair, a cafe seat or in a toilet stall (or is
## sitting down or standing up there), or has its bags down on an activity
## visit (ActivityPoses.bags_down: on a sofa or nap pod seat, or at the
## shower). Stepping into or out of a stall is not seated: the bags stay in
## hand.
static func _seated(sim: PassengerSim, p: Passenger) -> bool:
	if ActivityPoses.bags_down(sim, p):
		return true
	var where := StageKinds.location(p.stage)
	if where == StageKinds.Location.GATE_SEAT and p.seat_object != 0:
		return true
	if where != StageKinds.Location.FACILITY_SEAT:
		return false
	return sim.cafes.seat_facing(p) != Vector2i.ZERO or _in_stall(sim, p)


## Whether `p` sits down, sits or stands up in a toilet stall, facing out of
## its door.
static func _in_stall(sim: PassengerSim, p: Passenger) -> bool:
	return sim.toilets.use_facing(p) != Vector2i.ZERO


## Where floor bag `index` of `count` stands in `stall` (a ToiletLayout
## entry), in the world, a point fixed in the stall (the body shuffles between
## Mount_Turn and Mount_Use above it): STALL_UPRIGHT turned to face out of the
## door, its back face STALL_BAG_M out from the footprint centre, one bag on the
## centre line and two FLOOR_APART_M either side of it (each on its hand's
## side), its origin on the floor
## (CarryOnProps lifts a bag by its own bounds so it stands on the floor).
static func stall_floor(stall: Dictionary, index: int, count: int) -> Transform3D:
	var out := world_dir(stall["front"])
	var facing := Basis(Vector3.UP, atan2(out.x, out.z))
	var centre: Vector3 = stall["use"] - out * ToiletLayout.USE_M
	# Each of two bags on the side of the hand that carries it (bag i in hand i,
	# 0 the right, -x), so they do not cross over as they are picked up.
	var side := 0.0 if count < 2 else (-FLOOR_APART_M if index == 0 else FLOOR_APART_M)
	var at := centre + out * STALL_BAG_M + facing * Vector3(side, 0.0, 0.0)
	return Transform3D(facing * STALL_UPRIGHT, at)


static func _security_home(sim: PassengerSim, p: Passenger, i: int) -> Home:
	var lane := lane_of(sim, p)
	var on_lane := not lane.is_empty()
	var has_search_table := on_lane and int(lane.get("search_table_id", 0)) != 0
	var phase := p.security_phase as SecurityRuntime.Phase
	var done := SecurityRuntime.work_for(phase, p) - p.security_work
	var home := Home.HAND
	match phase:
		SecurityRuntime.Phase.REPACK:
			home = Home.TRAY if has_search_table else Home.FLOOR
		SecurityRuntime.Phase.TO_BERTH:
			home = Home.TRAY if has_search_table else Home.HAND
		SecurityRuntime.Phase.UNPACK:
			var in_tray := (
				SecurityRuntime.LANE_UNPACK_TICKS
				+ tray_turn(p, i, true) * SecurityRuntime.LANE_UNPACK_BAG_TICKS
			)
			home = Home.TRAY if done >= in_tray else Home.HAND
		SecurityRuntime.Phase.ARCH, SecurityRuntime.Phase.BODY_CHECK:
			# A returner's second bag of two stays in the hand to its window.
			var begun := _on_passage(sim, p) and _put_in_begun(sim, p, i)
			home = Home.TRAY if begun else Home.HAND
		SecurityRuntime.Phase.PICKUP:
			var out_of_tray := (
				SecurityRuntime.LANE_PICKUP_TICKS
				+ tray_turn(p, i, false) * SecurityRuntime.LANE_PICKUP_BAG_TICKS
			)
			home = Home.TRAY if done < out_of_tray else Home.HAND
	if not on_lane and home == Home.TRAY:
		home = Home.HAND
	return home


## Whether `p` carries a roller in one hand and a hard case in the other.
## bag_kind() never gives two rollers, and backpacks and totes are worn, so CASE
## is the only other hand-held bag kind.
static func roller_beside_case(p: Passenger) -> bool:
	if p.carry_on != 2:
		return false
	var kinds := [bag_kind(p, 0), bag_kind(p, 1)]
	return Kind.ROLLER in kinds and Kind.CASE in kinds


## Bag `i` of `p`'s turn (0 first) to go into a lane tray (`into` true) or come
## out of it: bag order, except that a roller carried beside a hard case goes in
## after the case and comes out before it, so the hand that held the case is
## free to take the roller's carry handle (decision roller-handover-when-the-
## other-hand-holds-a-bag-the-other-ba, RollerHandover). Read from the bags'
## kinds alone, so it is the same on every draw and after a load.
static func tray_turn(p: Passenger, i: int, into: bool) -> int:
	if not roller_beside_case(p):
		return i
	var roller := bag_kind(p, i) == Kind.ROLLER
	return int(roller) if into else int(not roller)


## Whether a lane passenger in ARCH has reached the passage: always on the
## first pass; on a returner's second pass once it nears the unpack cell on
## the step from the return route's end (PUT_IN_BEFORE_MM before the unpack
## cell's centre; its path runs from there through the passage), and from then
## on to the end of ARCH. The arch
## walk's last step, from the arch cell onto the pickup cell, is a new path:
## read by its index alone, the bags left the tray with the body between the
## posts, and the hand reached across them for the belt (user ruling "Pick up
## after the arch", board 0dd2c787 item b).
static func _on_passage(sim: PassengerSim, p: Passenger) -> bool:
	if not (p.body_resolved and p.bag_resolved) or p.path_index >= 1:
		return true
	var route: Array = lane_of(sim, p).get("return_route", [])
	if route.is_empty():
		return false
	# A returner does not stop at the unpack cell: its bags went in the tray
	# only once it stood there, and the move ran on into the arch (a runner
	# reached 0.64 m across the 0.38 m half opening gripping its shoulder bag,
	# seed 1106001 --lane, board 40d26b16). By distance walked, never by pace,
	# so a change of the late flag never sends the bags back to the hand.
	return p.at != route.back() or return_walk_mm(sim, p) >= -PUT_IN_BEFORE_MM


## A queue front of a lane stops at the unpack cell's queue-side edge while
## another admitted passenger of the lane unpacks or is in ARCH near the
## unpack centre. The offset grows as it walks in, so the hold is continuous.
static func _queue_hold(sim: PassengerSim, p: Passenger, lane: Dictionary) -> Vector3:
	var unpack := sim.grid.cell_to_world(lane["unpack"])
	var front := world_dir(lane["front"])
	var rel := sim.world_position(p) - unpack
	var ahead := rel.dot(front)
	if ahead >= QUEUE_EDGE_M or (rel - front * ahead).length() > 0.3:
		return Vector3.ZERO
	if not _crossing_busy(sim, p, unpack):
		return Vector3.ZERO
	return front * (QUEUE_EDGE_M - ahead)


static func _crossing_busy(sim: PassengerSim, p: Passenger, unpack: Vector3) -> bool:
	var record := sim.security.record_of(p.station)
	for id: int in record.get("admitted", []):
		if id == p.id:
			continue
		var other := sim.get_passenger(id)
		match other.security_phase:
			SecurityRuntime.Phase.UNPACK:
				return true
			SecurityRuntime.Phase.ARCH:
				if sim.world_position(other).distance_to(unpack) < CLEAR_M:
					return true
	return false
