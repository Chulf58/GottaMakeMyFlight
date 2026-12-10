class_name CarryOnProps
extends Node3D
## The carry-on bags of every drawn passenger, and the trays at security
## lanes (Security 7/8; decisions passengers-carry-their-carry-on-bags-for-
## the-whole-visit-fro, carried-bags-stay-gripped-in-the-hand-clear-body-
## contact-by and carry-on-bag-kinds-backpack-shoulder-or-tote-bag-small-
## rolle). SecurityLooks says where each bag is (in hand, in a tray or on the
## floor) and what kind it is. sync() runs on each tick after PassengerViews
## has posed its characters: it takes or returns pooled props, one pool per
## kind, and moves each pulled roller's trailing axle. draw() runs each frame
## after the characters are placed: it poses each character's CarryArms and
## puts every prop in place from them, so a tray riding the X-ray belt keeps
## pace with its passenger between ticks.
##
## While its home is HAND a bag is carried its kind's way (SecurityLooks.Carry):
## - HAND, the hard case: upright with its top edge in the hand, just past the
##   knuckles (the Fingers bone) of the hand SecurityLooks.hand_of() names, its
##   thin side to the leg; in a cell closed on both sides it turns about the
##   grip to a front carry (the arm with it).
## - BACK, the backpack: worn, its back panel CarryWorn.BACK_FROM_SPINE_M behind the
##   Spine_03 bone and leaning with it; the arms are left to the animation.
## - SHOULDER, the tote: hung on the shoulder of SecurityLooks.worn_side(), its
##   strap stretched (Strap_Reach, Strap_Top) from the bag's top edge to a bar
##   STRAP_OVER_ARM_M over the Arm bone, the bag outside the hip; that arm holds
##   the strap at the chest (CarryArm's front pose with a raised forearm).
## - PULL, the roller: pulled by its grip bar in the hand, its wheels on the
##   floor at an axle RollerPull.TRAIL_M back along the line the body walked (RollerPull.trail()),
##   moved once per tick in sync() and drawn with the clock's alpha, so it
##   takes each corner where the body did instead of swinging with the body's
##   instant turn; the rods (Pull_Reach) stretch to the hand.
## A roller is lifted and carried in the hand while its walker is at security
## (narrow lane cells and tables) or runs (a long stride kicks back into a
## trailing case), hung by its grip bar, rods in, and it goes between that and
## the pull by the bar (CarryHand.swap_transform: the rods run out or in from the hand
## as the axle goes between under the hand and behind the walker). Worn bags
## keep their carry in a narrow cell: only a hand-carried bag turns to the
## front. At a toilet stall (StallCarry) a roller and a backpack are taken in
## the hand too (the backpack by its grab loop) and every hand-carried bag is
## held in front, from just before the stall until the walker is clear of it;
## inside, a bag goes between the hand and the floor without the lift and the
## push out: set down it turns round with the body already upright against the
## door and goes straight down; picked up it rises upright first.
##
## A bag that changes home (or hand) moves there over TRANSFER_TICKS of sim
## time (the clock's tick plus its alpha; CarryLead.ticks_of(): a roller that
## parks on its wheels, RollerPark.TICKS), led by the hand outside a stall
## (CarryLead: the hand reaches a bag on the floor, in a tray, on the back or
## the shoulder first, bending down for a low one (CarryStoop), the bag is
## placed from the grip along its path, and the hand lets go once it is down);
## the path is lifted and kept out from the body, and a bag picked up from the
## floor ahead passes outside the thigh (CarryMoves). There is no overhead
## route (decision carry-on-bags-stay-in-the-hand-during-every-move-no-
## overhead). In a turn between side and front carry the holding arm reaches
## further forward, so the turning bag passes ahead of the thighs, and at a
## basic scanner the bags go to the front BoothCarry.LEAD_M before the booth.
## It reads the sim and the views and never writes either.

## Which bags CarryPlace.place_bags() places.
enum Placing { HAND, NOT_HAND }

## The grip sits this far past the knuckles along the hand's own axis.
const GRIP_ALONG_M := 0.03
## In front, a bag's handle sits this far under the knuckles, in the palm.
const FRONT_PALM_M := 0.04
const TRANSFER_TICKS := 6.0
## How high a moving bag rises midway, so it goes over a table edge.
const TRANSFER_LIFT_M := 0.3
## A moving bag's path keeps its middle this far from the body's centre line.
const TRANSFER_CLEAR_M := 0.38
## How high a bag picked up from below rises over the walker's knee.
const KNEE_LIFT_M := 0.3
const GRIP_BONES: Array[String] = ["Fingers.R", "Fingers.L"]
const ARM_BONES: Array[String] = ["Arm.R", "Arm.L"]
const SPINE_BONE := "Spine_03"
## Shoulder bag: minimum hip offset out from centre line, outward offset
## from upright Arm joint to tote top, outward offset from Arm joint onto
## shoulder shelf, height of Strap_Top origin above Arm joint, and drop to
## tote top rim.
const STRAP_OUT_M := 0.265
const STRAP_HIP_CLEAR_M := 0.092
const STRAP_SHOULDER_OUT_M := -0.008
const STRAP_OVER_ARM_M := 0.028
const STRAP_PICKUP_HIP_M := 0.095
const STRAP_PICKUP_OUT_M := 0.055
const STRAP_PICKUP_OVER_M := 0.052
const STRAP_M := 0.45
## The roller's axle in its own frame at scale 1 (build_carry_on_kit.py: on
## the rod line, at the wheels), and how far the grip bar's middle is past
## Pull_Top's origin.
const ROLLER_AXLE := Vector3(0.0, 0.03, -0.19)
const ROLLER_GRIP_PAST_TOP_M := 0.015
## A bag picked up from a stall's floor goes this much further ahead of the
## walker while it rises (the leading foot reaches 0.3-0.35 m ahead of the
## body's centre, the bag stands 0.29 m ahead).
const PICK_AHEAD_M := 0.2
## The roller's carry handle (build_carry_on_kit.py Roller_Handle), where a
## lifted roller is held.
const ROLLER_HANDLE := Vector3(0.0, 0.225, 0.165)
## The backpack's grab loop (build_carry_on_kit.py Pack_Loop), its top, where
## a backpack taken in hand at a toilet stall is held (StallCarry).
const BACKPACK_LOOP := Vector3(0.0, 0.082, 0.235)
## A stretchable strip or rod as built (build_carry_on_kit.py REACH_BUILT).
const REACH_BUILT_M := 0.02
## Kind -> [the stretched node, the node moved to its end].
const REACH_NODES := {
	SecurityLooks.Kind.SHOULDER: ["Strap_Reach", "Strap_Top"],
	SecurityLooks.Kind.ROLLER: ["Pull_Reach", "Pull_Top"],
}

## Kind -> its bounds at scale 1, all meshes with their transforms in the piece
## (read once).
static var _sizes := {}
## Mount name -> its transform relative to its kit piece's root.
static var _mounts := {}

var sim: PassengerSim
var views: PassengerViews
var checked_bags: CheckedSuitcaseViews
## Sim time for bag moves; without one a move is instant.
var clock: SimClock

## Passenger id -> {"tray": Node3D or null, "tray_at": SecurityLooks.Tray,
## "bags": Array of {"node", "kind", "place", "changed", "axle"} (set by
## sync()) and "home", "was", "from", "since", "reach_from" (set by draw()),
## "homes", "hands", "kinds", "lane", "scale", "floor": Array of Transform3D,
## "front", "front_from", "front_since", "weight"}.
var _held := {}
var _free_trays: Array[Node3D] = []
## Passenger id -> the tick its record was last released (release()), so a
## record made again on that tick (after a load) is told from a new one.
var _released_at := {}
## Character node -> the passenger id it draws now (for _on_pose).
var _body_ids := {}
## Kit piece -> pooled bag nodes of that kind.
var _free_bags := {}


## A mount's transform relative to its piece (read once from the kit scene).
static func mount_local(piece: StringName, mount: String) -> Transform3D:
	if not _mounts.has(mount):
		var node := InteriorKit.instantiate(piece)
		var found := node.find_child(mount, true, false) as Node3D
		_mounts[mount] = _in_piece(found, node)
		node.free()
	return _mounts[mount]


## A bag kind's bounds at scale 1, handle included (read once): every mesh with
## its full transform in the piece.
static func bag_box(kind := SecurityLooks.Kind.CASE) -> AABB:
	if not _sizes.has(kind):
		var node := InteriorKit.instantiate(SecurityLooks.KIND_PIECES[kind])
		var box := AABB()
		var first := true
		for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			var b := _in_piece(mi, node) * mi.get_aabb()
			box = b if first else box.merge(b)
			first = false
		node.free()
		_sizes[kind] = box
	return _sizes[kind]


## A bag kind's size at scale 1, handle included.
static func bag_size(kind := SecurityLooks.Kind.CASE) -> Vector3:
	return bag_box(kind).size


## The world transform of a lane's mount on `piece`.
static func mount_world(
	grid: BuildGrid, lane: Dictionary, piece: StringName, mount: String
) -> Transform3D:
	var cells: Array[Vector2i] = [lane[piece]]
	return BuildView.object_transform(grid, cells, lane["facing"]) * mount_local(piece, mount)


## The point of a hand-carried bag (in its own frame, scale 1) held at the grip
## in the side carry: a hard case's top edge on its handle face, read from its
## mesh (CaseGrip.edge()), a lifted roller's carry handle, a backpack's loop.
static func grip_anchor(kind: SecurityLooks.Kind) -> Vector3:
	if kind == SecurityLooks.Kind.ROLLER:
		return ROLLER_HANDLE
	if kind == SecurityLooks.Kind.BACKPACK:
		return BACKPACK_LOOP
	return CaseGrip.anchor(kind)


## `node`'s transform relative to `root`, through every parent between them.
static func _in_piece(node: Node, root: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var at: Node = node
	while at != null and at != root:
		xf = (at as Node3D).transform * xf
		at = at.get_parent()
	return xf


## Takes and returns props to match each drawn passenger's look on this tick.
func sync() -> void:
	var seen := {}
	for id: int in _released_at.keys():
		if _released_at[id] < _tick():
			_released_at.erase(id)
	var now_tick := _tick()
	var rv := sim.grid.route_version() if sim != null and sim.grid != null else -1
	var er := sim.env_revision if sim != null else -1
	for id in sim.passenger_ids():
		var node := views.node_for(id)
		if node == null:
			continue
		var p := sim.get_passenger(id)
		var fast_held: Dictionary = _held.get(id, {})
		if not fast_held.is_empty() and not bool(fast_held.get("_sync_busy", true)):
			var tick_pos := views.tick_position(id, true)
			if (
				fast_held.get("_sync_node") == node
				and p.collect_tick == 0
				and not p.is_moving()
				and not sim.files.holds(p.id)
				and p.stage == int(fast_held.get("_sync_stage", -1))
				and p.late == bool(fast_held.get("_sync_late", false))
				and p.carry_on == int(fast_held.get("_sync_co", -1))
				and p.station == int(fast_held.get("_sync_station", 0))
				and p.seat_object == int(fast_held.get("_sync_seat_obj", 0))
				and p.exit_object == int(fast_held.get("_sync_exit_obj", 0))
				and p.checked_bag_color == int(fast_held.get("_sync_cb", -1))
				and p.has_claimed_bag == bool(fast_held.get("_sync_hcb", false))
				and er == int(fast_held.get("_sync_er", -1))
				and rv == int(fast_held.get("_sync_rv", -1))
				and p.at == fast_held.get("_sync_at", Passenger.NO_CELL)
				and p.seg_mm == int(fast_held.get("_sync_seg", -1))
				and p.apron_mm == int(fast_held.get("_sync_apron", -1))
				and p.path_index == int(fast_held.get("_sync_pidx", -1))
				and p.security_phase == int(fast_held.get("_sync_sp", -1))
				and p.security_work == int(fast_held.get("_sync_sw", -1))
				and tick_pos == views.tick_position(id, false)
				and tick_pos == fast_held.get("_sync_pos", Vector3.INF)
			):
				if bool(fast_held.get("_sync_queued_hold", false)):
					for qb: Dictionary in fast_held["bags"]:
						if RollerPark.queued(qb):
							var q_at := now_tick - float(qb.get("since", now_tick))
							var q_ticks := q_at + RollerPark.QUEUE_AHEAD_TICKS
							qb["ticks"] = maxf(CarryLead.ticks_of(qb), q_ticks)
				seen[id] = true
				continue
		var in_file := p.stage in RollerPark.FILE_STAGES and sim.files.holds(p.id)
		var cell_cacheable := (
			p.collect_tick == 0
			and p.stage != Passenger.Stage.SECURITY
			and p.stage != Passenger.Stage.TOILET_WALK
			and p.stage != Passenger.Stage.STANDING_UP
			and p.stage != Passenger.Stage.CAFE_STANDING_UP
			and not StallCarry.in_stall(p)
			and not in_file
			and ActivityPoses.kind(sim, p) == ActivityPoses.Kind.NONE
		)
		var cell_key: Array = []
		var cell_vals: Array = []
		var cell_hit := false
		if cell_cacheable:
			var p_win := p.path.slice(
				maxi(p.path_index - 1, 0),
				mini(p.path_index + PullSide.AHEAD_CELLS + 2, p.path.size())
			)
			cell_key = [
				p.at,
				p.path_index,
				p.is_moving(),
				p.stage,
				p.late,
				p.carry_on,
				p.station,
				p.seat_object,
				p.seat_front,
				p.checked_bag_color,
				p.has_claimed_bag,
				p.arrival_done,
				p.path.size(),
				p_win,
				er,
				rv
			]
			if not fast_held.is_empty() and fast_held.get("_cell_key", []) == cell_key:
				cell_vals = fast_held.get("_cell_vals", [])
				cell_hit = not cell_vals.is_empty()
		var homes: Array[SecurityLooks.Home]
		var checked_hand: int
		var booth: bool
		var in_arch: bool
		if cell_hit:
			homes = (cell_vals[0] as Array).duplicate()
			checked_hand = int(cell_vals[1])
			booth = bool(cell_vals[2])
			in_arch = bool(cell_vals[3])
		else:
			homes = SecurityLooks.bag_homes(sim, p)
			checked_hand = SecurityLooks.checked_hand(sim, p)
			booth = SecurityLooks.in_booth_passage(sim, p)
			in_arch = SecurityLooks.in_arch_passage(sim, p)
		var tray_at := (
			SecurityLooks.tray(sim, p)
			if p.stage == Passenger.Stage.SECURITY
			else SecurityLooks.Tray.NONE
		)
		var has_checked := checked_hand >= 0
		# Bags go to the front (a roller into the hand first) before the booth.
		var booth_bags := (
			booth
			or (p.stage == Passenger.Stage.SECURITY_QUEUE and BoothCarry.approaching(sim, p))
			or (p.stage == Passenger.Stage.SECURITY and BoothCarry.approaching(sim, p))
		)
		# A lane's arch and a toilet stall's doorway tuck the arms too.
		var tuck_in := booth or in_arch or StallCarry.in_doorway(p)
		var tucked := tuck_in or BoothCarry.tuck_weight(fast_held, now_tick) > 0.0
		if homes.is_empty() and not tucked and not has_checked:
			CarryArmPose.arms_off(self, node)
		if (
			homes.is_empty()
			and tray_at == SecurityLooks.Tray.NONE
			and not tucked
			and not has_checked
		):
			continue
		seen[id] = true
		var hands: Array[int] = []
		var kinds: Array[SecurityLooks.Kind] = []
		var lifts: Array[bool] = []
		var near_row := StallCarry.beside_row(sim, p)
		var at_stall := (
			StallCarry.in_stall(p)
			or (
				(near_row or p.stage == Passenger.Stage.TOILET_WALK)
				and StallCarry.held_by_hand(sim, p)
			)
		)
		# A roller is taken in hand before the turn to the front (StallCarry).
		var lift_stall := (
			at_stall
			or near_row
			or (
				p.stage == Passenger.Stage.TOILET_WALK
				and StallCarry.held_by_hand(sim, p, StallCarry.LIFT_LEAD_M)
			)
		)
		var raw_hands: Array[int] = []
		if cell_hit:
			kinds = (cell_vals[4] as Array).duplicate()
			raw_hands = cell_vals[5]
			for i in homes.size():
				var roller := kinds[i] == SecurityLooks.Kind.ROLLER
				lifts.append(_lifted(kinds[i], p, lift_stall if roller else at_stall, booth_bags))
				var worn: bool = (
					not lifts[i]
					and (
						SecurityLooks.KIND_CARRY[kinds[i]]
						in [SecurityLooks.Carry.BACK, SecurityLooks.Carry.SHOULDER]
					)
				)
				hands.append(SecurityLooks.worn_side(i) if worn else raw_hands[i])
		else:
			for i in homes.size():
				kinds.append(SecurityLooks.bag_kind_for(sim, p, i))
				var roller := kinds[i] == SecurityLooks.Kind.ROLLER
				lifts.append(_lifted(kinds[i], p, lift_stall if roller else at_stall, booth_bags))
				# A worn bag keeps its side, so a narrow cell never moves it across.
				var worn: bool = (
					not lifts[i]
					and (
						SecurityLooks.KIND_CARRY[kinds[i]]
						in [SecurityLooks.Carry.BACK, SecurityLooks.Carry.SHOULDER]
					)
				)
				var raw_h := SecurityLooks.hand_of(sim, p, i)
				raw_hands.append(raw_h)
				hands.append(SecurityLooks.worn_side(i) if worn else raw_h)
		# A stall is closed on both sides, its approach as good as (StallCarry).
		var raw_front: bool = bool(cell_vals[6]) if cell_hit else SecurityLooks.carry_front(sim, p)
		var front := raw_front or at_stall or booth_bags
		# A hard case beside a pulled roller goes in front through a door
		# (DoorSteer). Kept apart: a queue stand still happens beside it.
		var door_case := kinds.size() >= 2 and DoorSteer.case_front(sim, p, kinds, homes, lifts)
		var held: Dictionary = _held.get(id, {"tray": null, "bags": []})
		_held[id] = held
		var sit_face: float = float(cell_vals[7]) if cell_hit else RollerPark.sit_face(sim, p)
		if cell_cacheable and not cell_hit:
			held["_cell_key"] = cell_key
			held["_cell_vals"] = [
				homes.duplicate(),
				checked_hand,
				booth,
				in_arch,
				kinds.duplicate(),
				raw_hands.duplicate(),
				raw_front,
				sit_face,
			]
		elif not cell_cacheable:
			held.erase("_cell_key")
			held.erase("_cell_vals")
		# A tray kept for a bag still moving out of it stays where it was, on the
		# lane it was on: its passenger may have lost the lane (finished, sent
		# back, the station closed), and lane_of() is then empty.
		if tray_at != SecurityLooks.Tray.NONE or held["tray"] == null:
			held["tray_at"] = tray_at
			held["lane"] = SecurityLooks.lane_of(sim, p)
		held["homes"] = homes
		held["hands"] = hands
		held["kinds"] = kinds
		held["checked_hand"] = checked_hand
		held["checked_is_roller"] = has_checked and not p.is_arriving()
		held["in_stall"] = StallCarry.in_stall(p)
		held["sit_face"] = sit_face
		# At its booth seat (BoothRoller.fix_start()), not queuing for it.
		held["booth"] = not is_nan(held["sit_face"]) and sim.cafes.booth_roller(p)
		held["security"] = p.stage in [Passenger.Stage.SECURITY_QUEUE, Passenger.Stage.SECURITY]
		held["body_check"] = (
			p.stage == Passenger.Stage.SECURITY
			and p.security_phase == SecurityRuntime.Phase.BODY_CHECK
			and not p.is_moving()
			and p.security_work > 0
		)
		# Ticks of lane UNPACK work done, or -1 off it (CarryArmPose.unpack_still()).
		held["unpack_done"] = CarryArmPose.unpack_done(p)
		held["stall"] = StallCarry.stall_of(sim, p)
		# At a booth a roller's lift into the hand ends before the front turn.
		if booth_bags and BoothCarry.roller_rising(held, kinds, lifts, _tick()):
			front = false
		var turned := front or door_case
		if not held.has("front"):
			# A new record (a new passenger, or after a load) starts in the
			# carry it needs, with no turn to play.
			held["front"] = turned
		elif turned != held["front"]:
			# Turning between side and front carry starts from where it is now,
			# at this tick: a frame that runs several ticks stamps each one.
			held["front_from"] = CarryHand.front_weight(held, _tick())
			held["bag_from"] = CarryHand.bag_weight(held, _tick())
			held["front_since"] = _tick()
			held["front"] = turned
		# A record made again after a load (PassengerViews.snap() releases every
		# record, then syncs on the same tick) starts in the tuck it needs.
		BoothCarry.update_tuck(held, tuck_in, _released_at.get(id, -1.0) == _tick(), _tick())
		# A roller held by its bar for a stall stays so (StallCarry.keeps_bar()).
		var was: Array = held["bags"]
		var fw := CarryHand.front_weight(held, _tick())
		# A roller lifted at a booth stays in hand until the turn back has ended.
		var kept := BoothCarry.kept_lifted(
			held, kinds, lifts, fw, BoothCarry.tuck_weight(held, _tick()), booth_bags
		)
		for i in kinds.size():
			lifts[i] = lifts[i] or kept[i]
		for i in mini(was.size(), kinds.size()):
			if StallCarry.keeps_bar(was[i], kinds[i], fw, near_row):
				lifts[i] = true
		if checked_hand >= 0:
			for i in homes.size():
				var worn_now: bool = (
					not lifts[i]
					and (
						SecurityLooks.KIND_CARRY[kinds[i]]
						in [SecurityLooks.Carry.BACK, SecurityLooks.Carry.SHOULDER]
					)
				)
				if (
					not worn_now
					and homes[i] == SecurityLooks.Home.HAND
					and hands[i] == checked_hand
				):
					hands[i] = 1 - checked_hand
			if held["checked_is_roller"]:
				var rec: Dictionary = held.get("checked_bag", {})
				rec["kind"] = SecurityLooks.Kind.ROLLER
				var handoff_u := CheckedSuitcaseViews.handoff_progress(sim, p, _tick())
				if handoff_u > 0.0:
					if not rec.has("handoff_axle"):
						var pair: Array = rec.get("axle", [])
						if pair.size() >= 2:
							rec["handoff_axle"] = pair[1]
						else:
							var out := -1.0 if checked_hand == 0 else 1.0
							var bf := Transform3D(
								Basis(Vector3.UP, node.rotation.y), views.tick_position(id, true)
							)
							rec["handoff_axle"] = (
								bf
								* Vector3(
									out * RollerPull.TRAIL_SIDE_M,
									ROLLER_AXLE.y,
									-RollerPull.TRAIL_M
								)
							)
					rec["carry"] = SecurityLooks.Carry.HAND
				else:
					rec["carry"] = SecurityLooks.Carry.PULL
					rec.erase("handoff_axle")
					var cwalk := PullSide.walk_of(sim, views, p)
					PullSide.tuck(
						rec, sim.grid, cwalk[0], cwalk[1], cwalk[2], checked_hand, _tick()
					)
					RollerPull.step(self, rec, node, id, SecurityLooks.Home.HAND, checked_hand)
				held["checked_bag"] = rec
			else:
				held.erase("checked_bag")
			for i in mini(was.size(), kinds.size()):
				if (
					kinds[i] == SecurityLooks.Kind.ROLLER
					and homes[i] == SecurityLooks.Home.HAND
					and not lifts[i]
					and not was[i].is_empty()
					and was[i].get("kind", -1) == kinds[i]
				):
					var walk := PullSide.walk_of(sim, views, p)
					PullSide.tuck(was[i], sim.grid, walk[0], walk[1], walk[2], hands[i], _tick())
		else:
			held.erase("checked_bag")
			var pulled_roller := false
			for i in mini(was.size(), kinds.size()):
				if (
					kinds[i] == SecurityLooks.Kind.ROLLER
					and homes[i] == SecurityLooks.Home.HAND
					and not lifts[i]
				):
					pulled_roller = true
					break
			if pulled_roller and not _skip_open_pull_resolve(held, was, p, hands, now_tick, er, rv):
				PullSide.resolve(was, sim, views, p, kinds, homes, lifts, hands, now_tick)
		# Standing still in a queue, not turned to a front carry (RollerPark.queue_stand());
		# a door case's turn (door_case) does not stop it.
		var any_roller := SecurityLooks.Kind.ROLLER in kinds
		if not any_roller:
			for wb: Dictionary in was:
				if wb.get("kind", -1) == SecurityLooks.Kind.ROLLER:
					any_roller = true
					break
		var queue_still := (
			any_roller
			and RollerPark.queue_still(sim, p)
			and not front
			and views.tick_position(id, true).distance_to(views.tick_position(id, false)) < 0.001
		)
		if any_roller:
			for i in mini(was.size(), kinds.size()):
				# A roller going between the hand and the pull by its bar keeps its
				# hand until it is there, and one held by its bar keeps its hand while
				# it is, so the pull starts in that hand (a change of hand would be a
				# move of its own, off the bar).
				if (
					was[i]["kind"] == kinds[i]
					and (
						(was[i].get("by_bar", false) and (lift_stall or near_row))
						or (
							was[i].get("swap", false)
							and (
								now_tick - float(was[i].get("changed", -INF))
								< CarryLead.ticks_of(was[i])
							)
						)
					)
				):
					hands[i] = (int(was[i]["place"]) / 2) % 2
				# A roller pulled by a walker standing still in a queue is stood up beside it.
				var stands := queue_still and homes[i] == SecurityLooks.Home.HAND and not lifts[i]
				var up := p.stage in RollerPark.QUEUE_STAGES
				var lane_front := up and sim.queue_of(p.station).find(p.id) == 0
				var heading := views.walk_heading(p)
				var turn := RollerPark.tip_wait(node.rotation.y, heading, was[i], up, lane_front)
				var wait := QueueStandWait.ticks(sim, p)
				RollerPark.queue_stand(
					was[i], kinds[i], stands, now_tick, wait, turn, node.rotation.y
				)
				# Its side, from the sim (ParkSide.choose_stand()), before hold_park() holds it.
				ParkSide.choose_stand(sim, p, was[i])
				# How far out a seat park stands it for each hand, by the body and a
				# booth's end panel (BoothRoller.side_m()); a park's stamp keeps it.
				var p_loc := StageKinds.location(p.stage)
				var at_seat := (
					bool(held["booth"])
					or p_loc == StageKinds.Location.GATE_SEAT
					or p_loc == StageKinds.Location.FACILITY_SEAT
				)
				if kinds[i] == SecurityLooks.Kind.ROLLER and at_seat:
					was[i]["side_now"] = [
						BoothRoller.side_m(sim, p, 0), BoothRoller.side_m(sim, p, 1)
					]
				# A parking roller keeps home, hand and lift to the park's end; one lying, its lift.
				RollerPark.hold_park(
					was[i], kinds[i], homes, hands, i, now_tick, p.collect_tick != 0
				)
				if RollerPark.holds_lift(was[i], kinds[i], homes[i], now_tick):
					lifts[i] = int(was[i].get("place", 0)) % 2 == 1
		held["scale"] = SecurityLooks.bag_scale(p)
		var spots: Array[Transform3D] = []
		var frames: Array = []
		var loc := StageKinds.location(p.stage)
		var need_chair: bool = loc == StageKinds.Location.GATE_SEAT or bool(held["booth"])
		var need_floor_base := (
			p.stage == Passenger.Stage.SECURITY
			or loc == StageKinds.Location.GATE_SEAT
			or loc == StageKinds.Location.FACILITY_SEAT
		)
		for i in homes.size():
			var was_floor := (
				i < was.size()
				and (
					int(was[i].get("home", -1)) / 4 == SecurityLooks.Home.FLOOR
					or int(was[i].get("was", -1)) / 4 == SecurityLooks.Home.FLOOR
				)
			)
			if need_floor_base or homes[i] == SecurityLooks.Home.FLOOR or was_floor:
				spots.append(RollerPark.floor_spot(sim, p, kinds[i], hands[i], i, homes.size()))
			else:
				spots.append(Transform3D.IDENTITY)
			frames.append(RollerPark.chair_front(sim, p, kinds[i]) if need_chair else null)
		held["floor"] = spots
		held["floor_at"] = frames
		if ActivityPoses.kind(sim, p) != ActivityPoses.Kind.NONE or held.has("activity_floor"):
			ActivityCarry.sync(held, sim, p, homes.size())
		if tray_at != SecurityLooks.Tray.NONE and held["tray"] == null:
			held["tray"] = _take("security_tray")
		var bags: Array = held["bags"]
		while bags.size() > homes.size():
			var gone: Dictionary = bags.pop_back()
			_give(SecurityLooks.KIND_PIECES[gone["kind"]], gone["node"])
		for i in homes.size():
			if i < bags.size() and bags[i]["kind"] != kinds[i]:
				_give(SecurityLooks.KIND_PIECES[bags[i]["kind"]], bags[i]["node"])
				bags[i] = {"node": _take(SecurityLooks.KIND_PIECES[kinds[i]]), "home": -1}
			elif i >= bags.size():
				bags.append({"node": _take(SecurityLooks.KIND_PIECES[kinds[i]]), "home": -1})
			bags[i]["kind"] = kinds[i]
		PassengerLooks.paint_bags(bags, p.id)
		# A change of home or hand is stamped with this tick; draw() starts the
		# move from where the bag was drawn last.
		for i in bags.size():
			var lifted := lifts[i]
			var carry: SecurityLooks.Carry = (
				SecurityLooks.Carry.HAND if lifted else SecurityLooks.KIND_CARRY[kinds[i]]
			)
			var place: int = (homes[i] * 2 + hands[i]) * 2 + int(lifted)
			# A lifted roller hangs by its grip bar (CarryHand.case_transform) and goes
			# between the hand and the pull by the bar (decision carry-on-bags-
			# stay-in-the-hand-during-every-move-no-overhead).
			var by_bar: bool = lifted and kinds[i] == SecurityLooks.Kind.ROLLER
			# A roller lifted before and now that stops or starts being held by its
			# bar for a stall (its walker turns late, or reaches security) moves
			# between the two grips, not snaps: a new move, not a swap.
			var was_lifted: bool = int(bags[i].get("place", 0)) % 2 == 1
			if lifted and was_lifted and bags[i].get("by_bar", by_bar) != by_bar:
				bags[i]["place"] = -2
			if bags[i].get("place", -2) != place:
				# Only the lift changed, in the same hand, on a roller held by its
				# bar before or after: it goes to or from the pull by the bar.
				var old: int = bags[i].get("place", -2)
				bags[i]["swap"] = (
					kinds[i] == SecurityLooks.Kind.ROLLER
					and homes[i] == SecurityLooks.Home.HAND
					and old >= 0
					and old / 2 == place / 2
					and (by_bar or bags[i].get("by_bar", false))
				)
				bags[i]["place"] = place
				bags[i]["changed"] = CarrySwap.start(bags[i], lifted, node, _tick())
				bags[i]["carry_was"] = bags[i].get("carry", carry)
			bags[i]["carry"] = carry
			bags[i]["by_bar"] = by_bar
			# A returner's bags go into the tray by the distance it walks, not by
			# a clock (SecurityLooks.put_in_share(), CarryPlace.progress_of()).
			if p.stage == Passenger.Stage.SECURITY:
				var step := views.tick_position(id, true).distance_to(
					views.tick_position(id, false)
				)
				CarryPlace.stamp_put_in(
					bags[i],
					homes[i],
					SecurityLooks.return_walk_mm(sim, p),
					step * 1000.0,
					_tick(),
					SecurityLooks.put_in_window(sim, p, i)
				)
			else:
				bags[i].erase("put_in")
			RollerPull.step(self, bags[i], node, id, homes[i], hands[i])
			# A roller's pick-up at a seat decides its roll on this tick, drawn or not.
			if kinds[i] == SecurityLooks.Kind.ROLLER:
				RollerPark.roll_step(
					bags[i], kinds[i], now_tick, views.tick_position(id, true), held["sit_face"]
				)
		if near_row or held.has("bar_on"):
			StallCarry.stamp_bar_turn(held, near_row, _tick())
		# The tray goes once no bag is moving out of it (the hand takes a bag
		# from the tray before the tray is gone).
		var moving := false
		for b: Dictionary in bags:
			if now_tick - float(b.get("changed", -INF)) < CarryLead.ticks_of(b):
				moving = true
				break
		if tray_at == SecurityLooks.Tray.NONE and held["tray"] != null and not moving:
			_give("security_tray", held["tray"])
			held["tray"] = null
			held["tray_at"] = tray_at
			held["lane"] = SecurityLooks.lane_of(sim, p)
		held.erase("_arms_idle")
		var has_hand_pose := has_checked
		var has_not_hand := false
		var has_tray_bag := held["tray"] != null
		var has_shoulder := false
		var has_roller := false
		var has_hand_roller := false
		var has_pulled_roller := false
		var roller_in_queue_wait := false
		for i in bags.size():
			if homes[i] == SecurityLooks.Home.HAND:
				has_hand_pose = true
			else:
				has_not_hand = true
				if (
					homes[i] == SecurityLooks.Home.TRAY
					or int(bags[i].get("was", -1)) / 4 == SecurityLooks.Home.TRAY
				):
					has_tray_bag = true
			if kinds[i] == SecurityLooks.Kind.SHOULDER:
				has_shoulder = true
			if kinds[i] == SecurityLooks.Kind.ROLLER:
				has_roller = true
				if homes[i] == SecurityLooks.Home.HAND:
					has_hand_roller = true
					if not lifts[i]:
						has_pulled_roller = true
						if p.stage in RollerPark.QUEUE_STAGES and not RollerPark.queued(bags[i]):
							roller_in_queue_wait = true
		held["_has_hand_pose"] = has_hand_pose
		held["_has_not_hand"] = has_not_hand
		held["_has_tray_bag"] = has_tray_bag
		held["_has_shoulder"] = has_shoulder
		held["_has_roller"] = has_roller
		var cur_tick_pos := views.tick_position(id, true)
		var front_done := (
			CarryHand.front_weight(held, now_tick) == (1.0 if bool(held["front"]) else 0.0)
		)
		var tuck_done := not tuck_in and BoothCarry.tuck_weight(held, now_tick) == 0.0
		var non_queued_moving := false
		var queued_hold_ready := false
		for b: Dictionary in bags:
			if RollerPark.queued(b):
				if (
					not b.has("queue_tip")
					and now_tick - float(b.get("since", now_tick)) >= RollerPark.QUEUE_STAND_TICKS
				):
					queued_hold_ready = true
				else:
					non_queued_moving = true
					break
			elif now_tick - float(b.get("changed", -INF)) < CarryLead.ticks_of(b):
				non_queued_moving = true
				break
		var base_settled := (
			not non_queued_moving
			and not booth_bags
			and tuck_done
			and front_done
			and held["tray"] == null
			and tray_at == SecurityLooks.Tray.NONE
			and not has_checked
			and p.collect_tick == 0
			and not StallCarry.in_doorway(p)
			and not StallCarry.in_stall(p)
		)
		var stationary := (
			not p.is_moving()
			and (p.apron.is_empty() or p.apron_mm >= p.apron_total_mm())
			and cur_tick_pos == views.tick_position(id, false)
		)
		var queue_hold_ok := (
			queued_hold_ready
			and p.stage in RollerPark.QUEUE_STAGES
			and RollerPark.queue_still(sim, p)
		)
		var steady_base := (
			base_settled
			and stationary
			and not (has_roller and not is_nan(held["sit_face"]))
			and p.stage != Passenger.Stage.SECURITY
			and p.stage != Passenger.Stage.TOILET_WALK
			and ActivityPoses.kind(sim, p) == ActivityPoses.Kind.NONE
		)
		var steady := (
			steady_base
			and not roller_in_queue_wait
			and not (has_pulled_roller and RollerPark.queue_still(sim, p))
		)
		var steady_queued := steady_base and not roller_in_queue_wait and queue_hold_ok
		held["_sync_seq"] = int(held.get("_sync_seq", 0)) + 1
		held["_sync_busy"] = not (steady or steady_queued)
		held["_sync_queued_hold"] = steady_queued
		if steady or steady_queued:
			held["_sync_node"] = node
			held["_sync_stage"] = p.stage
			held["_sync_late"] = p.late
			held["_sync_co"] = p.carry_on
			held["_sync_station"] = p.station
			held["_sync_seat_obj"] = p.seat_object
			held["_sync_exit_obj"] = p.exit_object
			held["_sync_cb"] = p.checked_bag_color
			held["_sync_hcb"] = p.has_claimed_bag
			held["_sync_er"] = er
			held["_sync_rv"] = rv
			held["_sync_at"] = p.at
			held["_sync_seg"] = p.seg_mm
			held["_sync_apron"] = p.apron_mm
			held["_sync_pidx"] = p.path_index
			held["_sync_sp"] = p.security_phase
			held["_sync_sw"] = p.security_work
			held["_sync_pos"] = cur_tick_pos
	for id in _held.keys():
		if not seen.has(id):
			release(id)


func _skip_open_pull_resolve(
	held: Dictionary, was: Array, p: Passenger, hands: Array[int], now_tick: float, er: int, rv: int
) -> bool:
	if p.carry_on != 1 or was.is_empty() or sim == null or sim.grid == null:
		return false
	var outdoor := StageKinds.is_outside(p.stage) or p.walking_outside()
	if not p.is_moving() and not outdoor:
		return false
	var bag: Dictionary = was[0]
	if (
		bag.get("kind", -1) != SecurityLooks.Kind.ROLLER
		or bool(bag.get("tuck_on", false))
		or RollerPull.tuck_weight(bag, now_tick) > 0.01
		or PullSide.holds(bag, now_tick)
		or PullSide.stood(bag, now_tick)
		or (p.stage in RollerPark.QUEUE_STAGES and p.stage != Passenger.Stage.STANDING)
		or PullSide.gate_stamped(sim, p)
		or PullSide.drawn_hand(bag, hands[0]) != hands[0]
	):
		return false
	var at_cell := sim.grid.world_to_cell(views.tick_position(p.id, true)) if outdoor else p.at
	var p_end := mini(p.path_index + PullSide.AHEAD_CELLS + 2, p.path.size())
	var p_win := [] if outdoor else p.path.slice(maxi(p.path_index, 0), p_end)
	var key := [at_cell, p.path_index, outdoor, p.path.size(), p_win, rv, er]
	if held.get("_open_pull_key", []) == key:
		return bool(held.get("_open_pull_val", false))
	var open := _is_open_pull(p, outdoor, at_cell)
	held["_open_pull_key"] = key
	held["_open_pull_val"] = open
	return open


func _is_open_pull(p: Passenger, outdoor: bool, at_cell: Vector2i) -> bool:
	var end_idx := p.path_index if outdoor else p.path_index + PullSide.AHEAD_CELLS + 1
	if not outdoor and p.path.size() <= end_idx:
		return false
	var grid := sim.grid
	var checked := {}
	for k in range(p.path_index if outdoor else maxi(p.path_index, 0), end_idx + 1):
		var base: Vector2i = at_cell if outdoor else (p.at if k == p.path_index else p.path[k])
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var cell := base + Vector2i(dx, dy)
				if checked.has(cell):
					continue
				checked[cell] = true
				if grid.object_at(cell) != 0:
					return false
				for side in 4:
					if grid.wall_kind(cell, side) != BuildGrid.WallKind.NONE:
						return false
	return true


## Whether a bag of `kind` is lifted by its handle and carried as the hard
## case is: a roller through security (narrow lane cells, tables) and while
## its walker runs (a long stride kicks back into a trailing case), and a
## roller or a backpack at a toilet stall (`at_stall`, StallCarry). A roller
## is also lifted through a basic scanner booth's passage (`at_booth`,
## SecurityLooks.in_booth_passage), from the queue front at its entry.
static func _lifted(
	kind: SecurityLooks.Kind, p: Passenger, at_stall: bool, at_booth := false
) -> bool:
	var roller := kind == SecurityLooks.Kind.ROLLER
	if roller and (p.stage == Passenger.Stage.SECURITY or p.late or at_booth):
		return true
	return at_stall and kind in [SecurityLooks.Kind.ROLLER, SecurityLooks.Kind.BACKPACK]


## Returns every prop of passenger `id` to the pool.
func release(id: int) -> void:
	_released_at[id] = _tick()
	# Its pooled body goes back with no reach or stoop of this passenger's
	# moves: the next passenger it draws may have no bag to reach for.
	for body: Node3D in _body_ids.keys():
		if _body_ids[body] == id:
			CarryArmPose.arms_off(self, body)
			_body_ids.erase(body)
	var held: Dictionary = _held.get(id, {})
	if held.is_empty():
		return
	if held["tray"] != null:
		_give("security_tray", held["tray"])
	for bag: Dictionary in held["bags"]:
		_give(SecurityLooks.KIND_PIECES[bag["kind"]], bag["node"])
	_held.erase(id)


## Props of passenger `id`: {"tray": Node3D or null, "bags": Array[Node3D],
## "kinds": Array of SecurityLooks.Kind, "carries": the SecurityLooks.Carry
## each is held with while in hand}.
func props_of(id: int) -> Dictionary:
	var held: Dictionary = _held.get(id, {})
	var bags: Array[Node3D] = []
	var kinds: Array = []
	var carries: Array = []
	for bag: Dictionary in held.get("bags", []):
		bags.append(bag["node"])
		kinds.append(bag["kind"])
		carries.append(bag.get("carry", SecurityLooks.KIND_CARRY[bag["kind"]]))
	return {"tray": held.get("tray"), "bags": bags, "kinds": kinds, "carries": carries}


## How far bag `index` of passenger `id` is through its move to its home,
## 0 to 1 (1 when it is not moving).
func transfer_progress(id: int, index: int) -> float:
	var bags: Array = _held.get(id, {}).get("bags", [])
	if index >= bags.size() or not bags[index].has("since"):
		return 1.0
	return CarryPlace.progress_of(bags[index], _now())


## How far passenger `id` has turned to the front carry: 0 side, 1 front.
## The turn runs for every passenger in a narrow cell; only a hard case (and
## the free arm beside it) follows it.
func front_weight_of(id: int) -> float:
	return CarryHand.front_weight(_held.get(id, {}), _now())


## How far passenger `id` has tucked its free arms in for a booth or an arch:
## 0 swinging, 1 tucked (BoothCarry.tuck_weight).
func tuck_of(id: int) -> float:
	return BoothCarry.tuck_weight(_held.get(id, {}), _now())


## How far the hard case (or lifted roller) of passenger `id` has turned to
## the front carry: 0 side, 1 front (CarryHand.bag_weight).
func bag_turn_of(id: int) -> float:
	return CarryHand.bag_weight(_held.get(id, {}), _now())


## How many times bag `index` of passenger `id` has been put in place (a move
## only stamped, not placed, does not count): a bag in a hand once for each
## skeleton report after a draw, or once before the frame is drawn.
func placements_of(id: int, index: int) -> int:
	return int(_bag_of(id, index).get("placed", 0))


## How many draws bag `index` of passenger `id` has been taken a step on while
## going to a hand (_step_hand_bags): one per draw.
func steps_of(id: int, index: int) -> int:
	return int(_bag_of(id, index).get("steps", 0))


## How many steps the axle follower of bag `index` of passenger `id` (a pulled
## roller) has taken (RollerPull.drawn): one per draw while it is pulled.
func follows_of(id: int, index: int) -> int:
	return int(_bag_of(id, index).get("follows", 0))


func _bag_of(id: int, index: int) -> Dictionary:
	var bags: Array = _held.get(id, {}).get("bags", [])
	return bags[index] if index < bags.size() else {}


## A copy of the record of bag `index` of passenger `id` (_held's "bags"
## entry), for checks; {} when there is none.
func bag_state(id: int, index: int) -> Dictionary:
	return _bag_of(id, index).duplicate()


## Where bag `index` of passenger `id` was placed from a hand's grip, as drawn
## now (world; the point of the bag that was at the grip), or Vector3.INF when
## it was not placed from a hand (resting, worn).
func hand_point(id: int, index: int) -> Vector3:
	var bag := _bag_of(id, index)
	if int(bag.get("held_by", -1)) < 0:
		return Vector3.INF
	return (bag["node"] as Node3D).global_transform * (bag["held_at"] as Vector3)


## How many times passenger `id`'s props have been drawn (draw()): once a
## frame, twice on a frame PassengerViews.snap() also draws.
func draws_of(id: int) -> int:
	return int(_held.get(id, {}).get("draw_seq", 0))


## Where the hand holds bag `index` of passenger `id` as the bag is drawn now
## (a hard case or lifted roller in hand: its point at the grip, through the
## side and front carry), or Vector3.INF for a bag not held that way. A check
## compares it with grip_of() before the frame is drawn, to see that the bag
## was placed from the hand's final pose.
func held_point(id: int, index: int) -> Vector3:
	var held: Dictionary = _held.get(id, {})
	var bags: Array = held.get("bags", [])
	if index >= bags.size() or held["homes"][index] != SecurityLooks.Home.HAND:
		return Vector3.INF
	var bag: Dictionary = bags[index]
	if bag.get("carry") != SecurityLooks.Carry.HAND:
		return Vector3.INF
	var ahead := CarryHand.carried_in_front(Vector3.ZERO, 0.0, held["scale"], bag["kind"])
	var held_ahead := ahead.affine_inverse() * Vector3.ZERO
	var at := grip_anchor(bag["kind"]).lerp(held_ahead, held.get("bag_weight", 0.0))
	return (bag["node"] as Node3D).global_transform * at


## How far the grip bar of roller `index` of passenger `id` is from its hand as
## drawn now, while the hand holds it by the bar (pulled, in hand for a stall
## (CarryHand.barred), or going between the two), or -1 (not a roller, or not held by
## the bar).
func bar_gap_of(id: int, index: int) -> float:
	var held: Dictionary = _held.get(id, {})
	var bags: Array = held.get("bags", [])
	var body := views.node_for(id)
	if index >= bags.size() or body == null or held["homes"][index] != SecurityLooks.Home.HAND:
		return -1.0
	var bag: Dictionary = bags[index]
	if bag["kind"] != SecurityLooks.Kind.ROLLER:
		return -1.0
	var by_bar: bool = bag.get("by_bar", false)
	if not (bag["carry"] == SecurityLooks.Carry.PULL or by_bar or swapping(id, index)):
		return -1.0
	var node: Node3D = bag["node"]
	var bar := Vector3(
		0.0, ROLLER_AXLE.y, CarryHand.bar_z(self, node, _reach_of(node, bag["kind"]))
	)
	return (node.global_transform * bar).distance_to(grip_of(body, held["hands"][index]))


## Returns an unencumbered arm side (`0` right `.R` preferred, `1` left `.L`
## fallback, `-1` if neither is free) for an upright outdoor umbrella hold.
## Read-only against carry-on bags, checked bags, SHOULDER worn_side(), front
## carry, CarryLead reaches, airstairs, and seated/stowed poses.
func free_arm_for_umbrella(id: int, p: Passenger, check_views: Node = null) -> int:
	if _umbrella_pose_blocked(p):
		return -1
	var held: Dictionary = _held.get(id, {})
	if _carrying_in_front(p, held):
		return -1
	var busy := [false, false]
	_mark_busy_umbrella_arms(id, p, held, check_views, busy)
	if not busy[0]:
		return 0
	return 1 if not busy[1] else -1


func _umbrella_pose_blocked(p: Passenger) -> bool:
	if p == null or sim == null:
		return true
	var blocked_stage := (
		StageKinds.pose(p.stage) != StageKinds.Pose.UPRIGHT
		or ActivityPoses.kind(sim, p) != ActivityPoses.Kind.NONE
		or p.stage == Passenger.Stage.ON_BUS
		or (
			p.stage
			in [
				Passenger.Stage.SECURITY_QUEUE,
				Passenger.Stage.SECURITY,
				Passenger.Stage.TOILET_WALK,
			]
		)
		or StallCarry.in_stall(p)
		or StallCarry.in_doorway(p)
	)
	if blocked_stage:
		return true
	if p.stage in [Passenger.Stage.APRON, Passenger.Stage.DEPLANING] and p.apron.size() >= 2:
		var ground_y := float(sim.site.ground_height) if sim.site != null else 0.0
		return p.apron_position().y > ground_y + 0.35
	return false


func _carrying_in_front(p: Passenger, held: Dictionary) -> bool:
	var now := _now()
	if (
		bool(held.get("front", false))
		or CarryHand.front_weight(held, now) > 0.01
		or BoothCarry.tuck_weight(held, now) > 0.01
	):
		return true
	return SecurityLooks.carry_front(sim, p)


func _mark_busy_umbrella_arms(
	_id: int, p: Passenger, held: Dictionary, check_views: Node, busy: Array
) -> void:
	var checked_hand := int(held.get("checked_hand", SecurityLooks.checked_hand(sim, p)))
	if checked_hand == 0 or checked_hand == 1:
		busy[checked_hand] = true
	var reach_on: Array = held.get("reach_on", [false, false])
	for s in mini(2, reach_on.size()):
		if bool(reach_on[s]):
			busy[s] = true
	var now := _now()
	if not held.is_empty():
		var homes: Array = held.get("homes", [])
		var kinds: Array = held.get("kinds", [])
		var hands: Array = held.get("hands", [])
		var bags: Array = held.get("bags", [])
		for i in homes.size():
			var kind: SecurityLooks.Kind = kinds[i]
			var hand := int(hands[i])
			var bag: Dictionary = bags[i] if i < bags.size() else {}
			var carry: SecurityLooks.Carry = bag.get("carry", SecurityLooks.KIND_CARRY[kind])
			var lweights: Array = bag.get("lead", {}).get("weights", [])
			for s in mini(2, lweights.size()):
				if float(lweights[s]) > 0.01:
					busy[s] = true
			if homes[i] == SecurityLooks.Home.HAND:
				if carry == SecurityLooks.Carry.SHOULDER:
					busy[SecurityLooks.worn_side(i)] = true
					if hand == 0 or hand == 1:
						busy[hand] = true
				elif carry == SecurityLooks.Carry.HAND or carry == SecurityLooks.Carry.PULL:
					if hand == 0 or hand == 1:
						busy[hand] = true
			elif CarryPlace.leading(bag, now) or CarryPlace.progress_of(bag, now) < 1.0:
				if hand == 0 or hand == 1:
					busy[hand] = true
	else:
		for i in mini(p.carry_on, 2):
			var kind := SecurityLooks.bag_kind_for(sim, p, i)
			var carry: SecurityLooks.Carry = SecurityLooks.KIND_CARRY[kind]
			if carry == SecurityLooks.Carry.SHOULDER:
				busy[SecurityLooks.worn_side(i)] = true
			elif carry == SecurityLooks.Carry.HAND or carry == SecurityLooks.Carry.PULL:
				var hand := SecurityLooks.hand_of(sim, p, i)
				if checked_hand >= 0 and hand == checked_hand:
					hand = 1 - checked_hand
				if hand == 0 or hand == 1:
					busy[hand] = true
	if check_views != null and check_views.has_method(&"node_for"):
		var body := check_views.call(&"node_for", p.id) as Node3D
		if body != null and body.has_meta(&"carry_rig"):
			var arms: Array = body.get_meta(&"carry_rig").get("arms", [])
			for s in mini(2, arms.size()):
				var arm := arms[s] as CarryArm
				if arm != null and arm.active and not arm.umbrella:
					if arm.holds or arm.front_weight > 0.01 or arm.reach_weight > 0.01:
						busy[s] = true


## Whether roller `index` of passenger `id` is going between the hand and the
## pull by its grip bar now (CarryHand.swap_transform).
func swapping(id: int, index: int) -> bool:
	var bag := _bag_of(id, index)
	return bag.get("swap", false) and transfer_progress(id, index) < 1.0


## How many bag and tray nodes are drawn now.
func drawn_count() -> int:
	var count := 0
	for held: Dictionary in _held.values():
		count += (held["bags"] as Array).size() + int(held["tray"] != null)
	return count


func _ready() -> void:
	RenderingServer.frame_pre_draw.connect(_unposed)


func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_unposed):
		RenderingServer.frame_pre_draw.disconnect(_unposed)


## Before the frame is drawn: bags going to a hand, which draw() leaves to
## _on_pose, are placed now when their skeleton did not report after the
## latest draw.
func _unposed() -> void:
	var now := _now()
	for id in _held:
		var held: Dictionary = _held[id]
		var body := views.node_for(id)
		if body == null or held.get("left_to_pose", -1) != Engine.get_process_frames():
			continue
		if held.get("posed_seq", -1) != held["draw_seq"]:
			held["posed_seq"] = held["draw_seq"]
			var tray_xf := (
				CarryPlace.tray_transform(self, held, body)
				if held["tray"] != null or bool(held.get("_has_tray_bag", false))
				else Transform3D.IDENTITY
			)
			CarryPlace.place_bags(self, held, body, tray_xf, now, Placing.HAND)
			if bool(held.get("_has_shoulder", false)):
				_fit_worn_shoulder_bags(held, body, now)
			if int(held.get("checked_hand", -1)) >= 0 and checked_bags != null:
				checked_bags.place_for_passenger(sim, id, body, self, held, now)


## Places every prop for this frame but the bags going to a hand, and takes
## those a step (_step_hand_bags: once per draw). They are placed from the hand
## each time the character's skeleton reports after this draw (_on_pose), so
## the last report of the frame wins and they never trail the hand, or before
## the frame is drawn (_unposed) if the skeleton did not report after it.
func draw() -> void:
	var now := _now()
	var frame := Engine.get_process_frames()
	for id in _held:
		var held: Dictionary = _held[id]
		var body := views.node_for(id)
		if body == null:
			continue
		var need_tray := held["tray"] != null or bool(held.get("_has_tray_bag", false))
		var tray_xf := (
			CarryPlace.tray_transform(self, held, body) if need_tray else Transform3D.IDENTITY
		)
		if held["tray"] != null:
			(held["tray"] as Node3D).global_transform = tray_xf
		held["weight"] = CarryHand.front_weight(held, now)
		held["tuck_weight"] = BoothCarry.tuck_weight(held, now)
		held["bag_weight"] = CarryHand.bag_weight(held, now)
		_body_ids[body] = id
		_sync_checked_pose(id, held, now)
		var bags: Array = held["bags"]
		var any_lead := float(held.get("checked_reach", 0.0)) > 0.0
		var any_unstamped := false
		var need_hand := (
			bool(held.get("_has_hand_pose", false)) or int(held.get("checked_hand", -1)) >= 0
		)
		for b: Dictionary in bags:
			if CarryPlace.leading(b, now):
				any_lead = true
				need_hand = true
			if b.get("home", -1) != b.get("place", -2) or RollerPark.restamps(b):
				any_unstamped = true
				need_hand = true
		# Bags first: a new move is stamped there, and the arms follow it.
		held["draw_seq"] = int(held.get("draw_seq", 0)) + 1
		if need_hand:
			held["left_to_pose"] = frame
		else:
			held["left_to_pose"] = -1
			held["posed_seq"] = held["draw_seq"]
		if bool(held.get("_has_not_hand", true)) or any_lead or any_unstamped:
			CarryPlace.place_bags(self, held, body, tray_xf, now, Placing.NOT_HAND)
		_step_hand_bags(id, held, body)
		var body_match: bool = held.get("arm_body") == body
		if any_lead or any_unstamped or not body_match or not bool(held.get("_lead_off", false)):
			CarryArmPose.lead_arms(self, held, body, now)
			var reach_on: Array = held.get("reach_on", [false, false])
			held["_lead_off"] = not bool(reach_on[0]) and not bool(reach_on[1])
		var umb_arm := int(body.get_meta(&"umbrella_arm", -1))
		var arms_idle: bool = (
			bool(held.get("_arms_idle", false))
			and body_match
			and bool(held.get("_lead_off", false))
			and umb_arm < 0
			and float(held.get("weight", 0.0)) == 0.0
			and float(held.get("tuck_weight", 0.0)) == 0.0
		)
		var paused := clock != null and clock.paused
		var fade := (
			(body.get_meta(&"crossfade") as ClipCrossfade) if body.has_meta(&"crossfade") else null
		)
		var clip_now: String = body.get_meta(&"clip", "")
		var arms_ok: bool = (
			not arms_idle
			and body_match
			and not any_lead
			and not any_unstamped
			and umb_arm < 0
			and int(held.get("_arm_umb", -2)) == umb_arm
			and int(held.get("_arm_sync_seq", -1)) == int(held.get("_sync_seq", 0))
			and clip_now == String(held.get("walk_clip", ""))
			and (fade == null or not fade.blending())
		)
		var arms_same_paused: bool = paused and float(held.get("_arm_pause_now", -1.0)) == now
		var arms_steady: bool = (
			not arms_same_paused
			and float(held.get("weight", 0.0)) == float(held.get("_arm_w", -1.0))
			and float(held.get("tuck_weight", 0.0)) == float(held.get("_arm_tw", -1.0))
			and int(held.get("unpack_done", -1)) < 0
			and bool(held.get("_lead_off", false))
			and int(held.get("checked_hand", -1)) < 0
			and not bool(held.get("_arm_dynamic", true))
		)
		if not arms_idle and not (arms_ok and (arms_same_paused or arms_steady)):
			CarryArmPose.pose_arms(self, held, body, now)
			held["_arm_pause_now"] = now
			held["_arm_sync_seq"] = int(held.get("_sync_seq", 0))
			held["_arm_umb"] = umb_arm
			held["_arm_w"] = float(held.get("weight", 0.0))
			held["_arm_tw"] = float(held.get("tuck_weight", 0.0))
			var dyn := bool(held.get("_has_shoulder", false))
			if not dyn:
				var bar_since: Array = held.get("bar_since", [-INF, -INF])
				if (
					now - float(bar_since[0]) < TRANSFER_TICKS
					or now - float(bar_since[1]) < TRANSFER_TICKS
				):
					dyn = true
			if not dyn:
				for b: Dictionary in bags:
					if (
						(
							b.get("swap", false)
							and now - float(b.get("changed", -INF)) < CarryLead.ticks_of(b)
						)
						or RollerPull.tuck_weight(b, now) > 0.0
					):
						dyn = true
						break
			held["_arm_dynamic"] = dyn
			if (
				not bool(held.get("_has_hand_pose", false))
				and int(held.get("checked_hand", -1)) < 0
				and not bool(held.get("front", false))
				and float(held.get("weight", 0.0)) == 0.0
				and float(held.get("tuck_weight", 0.0)) == 0.0
				and not bool(held.get("tuck", false))
				and int(held.get("unpack_done", -1)) < 0
				and umb_arm < 0
				and bool(held.get("_lead_off", false))
				and body.has_meta(&"carry_rig")
			):
				var arms: Array = (body.get_meta(&"carry_rig") as Dictionary)["arms"]
				var both_off := true
				for arm: CarryArm in arms:
					if arm.active or arm.rest_twist_weight != 0.0:
						both_off = false
						break
				held["_arms_idle"] = both_off
			else:
				held["_arms_idle"] = false


func _sync_checked_pose(id: int, held: Dictionary, now: float) -> void:
	var checked_hand := int(held.get("checked_hand", -1))
	if checked_hand < 0 or sim == null:
		held["checked_u"] = 0.0
		held["checked_holds"] = false
		held["checked_reach"] = 0.0
		held["checked_curl"] = 0.0
		return
	var p := sim.get_passenger(id)
	var pose := CheckedSuitcaseViews.handoff_pose(sim, p, now)
	held["checked_u"] = pose["u"]
	held["checked_holds"] = pose["holds"]
	held["checked_curl"] = pose["curl"]
	held["checked_reach"] = pose["reach"]
	var body := views.node_for(id) if views != null else null
	if bool(held.get("checked_is_roller", false)) and body != null:
		held["checked_target"] = CheckedSuitcaseViews.handoff_target(body, checked_hand, pose)
	else:
		held["checked_target"] = pose["target"]


## The once-per-draw part of the bags going to a hand (their moves are stamped
## and the turn weights set in draw() already): each counts the draw, and a
## pulled roller's axle takes its one follower step here (RollerPull.drawn), so
## placing the bag again on a later report of the same frame never moves it on.
## Placing (CarryPlace.place_bags, Placing.HAND) is then a function of the pose alone.
func _step_hand_bags(id: int, held: Dictionary, body: Node3D) -> void:
	var bags: Array = held["bags"]
	for i in bags.size():
		if held["homes"][i] != SecurityLooks.Home.HAND:
			continue
		var bag: Dictionary = bags[i]
		bag["steps"] = int(bag.get("steps", 0)) + 1
		if bag["carry"] == SecurityLooks.Carry.PULL:
			bag["axle_now"] = RollerPull.drawn(self, bag, body, held["scale"], held["hands"][i])
	var checked_hand := int(held.get("checked_hand", -1))
	if checked_hand >= 0 and bool(held.get("checked_is_roller", false)) and sim != null:
		var rec: Dictionary = held.get("checked_bag", {})
		var p := sim.get_passenger(id)
		if (
			not rec.is_empty()
			and rec.get("carry") == SecurityLooks.Carry.PULL
			and CheckedSuitcaseViews.handoff_progress(sim, p, _now()) <= 0.0
		):
			rec["axle_now"] = RollerPull.drawn(
				self, rec, body, CheckedSuitcaseViews.ROLLER_SCALE, checked_hand
			)


## The skeleton of `body` reported a pose: its bags going to a hand are put on
## the hand as it is now. A report before this frame's draw() (a pose set
## before the views draw, such as a seek) is not the final one: the draw moves
## the body and sets the arms, and the skeleton reports again after it, so it
## places nothing. Every report after a draw places them again, from the pose
## it reports, so the frame's last report wins; placing only reads the pose and
## what draw() stepped (_step_hand_bags), so a repeat moves nothing on. A draw
## no report followed has them placed before the frame is drawn (_unposed).
func _on_pose(body: Node3D) -> void:
	var id: int = _body_ids.get(body, 0)
	var held: Dictionary = _held.get(id, {})
	if held.is_empty() or views.node_for(id) != body:
		return
	if held.get("left_to_pose", -1) != Engine.get_process_frames():
		return
	held["posed_seq"] = held["draw_seq"]
	var now := _now()
	var tray_xf := (
		CarryPlace.tray_transform(self, held, body)
		if held["tray"] != null or bool(held.get("_has_tray_bag", false))
		else Transform3D.IDENTITY
	)
	CarryPlace.place_bags(self, held, body, tray_xf, now, Placing.HAND)
	if bool(held.get("_has_shoulder", false)):
		_fit_worn_shoulder_bags(held, body, now)
	if int(held.get("checked_hand", -1)) >= 0 and checked_bags != null:
		checked_bags.place_for_passenger(sim, id, body, self, held, now)


## Where hand `i` (right, then left) of a character grips a bag now.
func grip_of(body: Node3D, i: int) -> Vector3:
	var grips: Array = _rig(body)["grips"]
	var grip: BoneAttachment3D = grips[i % grips.size()]
	return grip.global_position + grip.global_basis.y.normalized() * GRIP_ALONG_M


## Where the Arm bone (shoulder joint) of side `i` of a character is now.
func _shoulder_of(body: Node3D, i: int) -> Vector3:
	return (_rig(body)["shoulders"][i] as Node3D).global_position


## The Spine_03 bone of a character now (world).
func _spine_of(body: Node3D) -> Transform3D:
	return (_rig(body)["spine"] as Node3D).global_transform


func _now() -> float:
	return clock.tick + clock.alpha if clock != null else 0.0


## The sim tick a change seen in sync() happened on.
func _tick() -> float:
	return float(clock.tick) if clock != null else 0.0


## A character's grip, shoulder and spine attachments and CarryArm modifiers,
## made the first time and kept on the pooled character.
func _rig(body: Node3D) -> Dictionary:
	if body.has_meta(&"carry_rig"):
		return body.get_meta(&"carry_rig")
	var skeleton := body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var rig := {"grips": [], "arms": [], "shoulders": [], "spine": _attach(skeleton, SPINE_BONE)}
	# The stoop's pivot as drawn (CarryWorn.stoop_shift).
	rig["pivot"] = _attach(skeleton, "Spine_01")
	# Before the arms: the stoop bends the back and the arms reach from there.
	rig["stoop"] = CarryStoop.new()
	skeleton.add_child(rig["stoop"])
	for side in GRIP_BONES.size():
		rig["grips"].append(_attach(skeleton, GRIP_BONES[side]))
		rig["shoulders"].append(_attach(skeleton, ARM_BONES[side]))
		var arm := CarryArm.new()
		arm.name = "CarryArm%d" % side
		arm.side = side
		arm.active = false
		skeleton.add_child(arm)
		rig["arms"].append(arm)
	# After the attachments (connected when added), so they are current.
	skeleton.skeleton_updated.connect(_on_pose.bind(body))
	body.set_meta(&"carry_rig", rig)
	return rig


func _attach(skeleton: Skeleton3D, bone: String) -> BoneAttachment3D:
	var at := BoneAttachment3D.new()
	at.name = "Carry_" + bone.replace(".", "_")
	at.bone_name = bone
	skeleton.add_child(at)
	return at


## A strap or rod node's position as built (before any stretch).
func _reach_base(node: Node) -> Vector3:
	return node.get_meta(&"base", (node as Node3D).position)


## The strap or rod length of a bag node now (REACH_BUILT_M for a kind with
## none).
func _reach_of(node: Node3D, kind: SecurityLooks.Kind) -> float:
	if not REACH_NODES.has(kind):
		return REACH_BUILT_M
	var reach := _part(node, REACH_NODES[kind][0])
	return reach.scale.z * REACH_BUILT_M


## Stretches a bag's strap or rods to `length` (in the bag's units) along its
## +z and moves the bar or grip to their end. For worn shoulder totes (`worn_share`
## > 0), keeps the strap shoulder-width at 2-bag scale and counter-tilts
## CarryShoulderBag_Body around Strap_Reach so the tote hangs plumb beside the hip.
func _set_reach(
	node: Node3D,
	kind: SecurityLooks.Kind,
	length: float,
	scale_by := 1.0,
	tilt_rad := 0.0,
	worn_share := 0.0
) -> void:
	if not REACH_NODES.has(kind):
		return
	var names: Array = REACH_NODES[kind]
	var reach := _part(node, names[0])
	var top := _part(node, names[1])
	for part: Node3D in [reach, top]:
		if not part.has_meta(&"base"):
			part.set_meta(&"base", part.position)
	var share := clampf(worn_share, 0.0, 1.0)
	var adult_w := lerpf(0.92 / maxf(scale_by, 0.1), 1.0, smoothstep(0.7, 1.0, scale_by))
	var strap_w := lerpf(1.0, adult_w, share)
	reach.scale = Vector3(strap_w, 1.0, length / REACH_BUILT_M)
	top.position = _reach_base(top) + Vector3(0.0, 0.0, length - REACH_BUILT_M)
	if kind == SecurityLooks.Kind.SHOULDER:
		top.scale = Vector3(strap_w, 1.0, strap_w)
		var body_mesh := _part(node, "CarryShoulderBag_Body")
		if body_mesh != null:
			if share > 0.001 and absf(tilt_rad) > 0.0001:
				var pivot := _reach_base(reach)
				var rot := Basis(Vector3.RIGHT, tilt_rad * share)
				body_mesh.transform = Transform3D(rot, pivot - rot * pivot)
			else:
				body_mesh.transform = Transform3D.IDENTITY


## Applies booth/arch inward tuck, vertical hang, and adult strap fit to worn
## Carry.SHOULDER bags on `body` (easing strap fit smoothly onto the shoulder).
func _fit_worn_shoulder_bags(held: Dictionary, body: Node3D, now: float) -> void:
	var bags: Array = held.get("bags", [])
	var homes: Array = held.get("homes", [])
	var scale_by: float = float(held.get("scale", 1.0))
	var tuck: float = float(held.get("tuck_weight", 0.0))
	for i in mini(bags.size(), homes.size()):
		if homes[i] != SecurityLooks.Home.HAND:
			continue
		var bag: Dictionary = bags[i]
		if bag.get("kind", -1) != SecurityLooks.Kind.SHOULDER:
			continue
		if bag.get("carry", -1) != SecurityLooks.Carry.SHOULDER:
			continue
		var node: Node3D = bag["node"]
		if CarryPlace.progress_of(bag, now) < 1.0:
			CarryArmPose.fit_pickup_strap(self, bag, node, scale_by, now)
			continue
		var side := SecurityLooks.worn_side(i)
		var joint := _shoulder_of(body, side)
		var rig := _rig(body)
		var hung := CarryWorn.shoulder(
			joint,
			body.global_position,
			body.rotation.y,
			side,
			scale_by,
			_reach_base(_part(node, "Strap_Reach")),
			CarryWorn.stoop_shift(rig["stoop"], rig["pivot"].global_position, joint),
			0.0,
			body.get_meta(&"body", -1),
			tuck
		)
		node.global_transform = hung[0]
		_set_reach(node, SecurityLooks.Kind.SHOULDER, hung[1], scale_by, hung[2], 1.0)


## A named part of a bag node (a strap or rod node), found once and kept.
func _part(node: Node3D, part: String) -> Node3D:
	var parts: Dictionary = node.get_meta(&"parts", {})
	if not parts.has(part):
		parts[part] = node.find_child(part, true, false)
		node.set_meta(&"parts", parts)
	return parts[part]


func _take(piece: String) -> Node3D:
	var pool: Array = _free_bags.get(piece, [])
	if piece == "security_tray":
		pool = _free_trays
	if not pool.is_empty():
		var reused: Node3D = pool.pop_back()
		reused.visible = true
		return reused
	var node := InteriorKit.instantiate(piece)
	add_child(node)
	return node


func _give(piece: String, node: Node3D) -> void:
	node.visible = false
	for kind in REACH_NODES:
		if SecurityLooks.KIND_PIECES[kind] == piece:
			_set_reach(node, kind, REACH_BUILT_M)
	if piece == "security_tray":
		_free_trays.append(node)
		return
	if not _free_bags.has(piece):
		_free_bags[piece] = []
	_free_bags[piece].append(node)
