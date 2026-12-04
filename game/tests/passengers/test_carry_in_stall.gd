class_name TestCarryInStall
extends GdUnitTestSuite
## Carry-on bags drawn on a toilet visit (board item carry-on-bags-in-a-toilet-
## stall-clip; StallCarry): a bag set down on the stall's floor and picked up
## again stays under the stall's 2.22 m partitions (decision toilet-stall-kit-
## piece-1x2-footprint-side-partitions-out-to), no bag goes into a side
## partition or, while the passenger sits down, sits or gets up, into the door,
## and a pulled roller is not drawn over the bowl: it is carried in the hand in
## the stall and trails again only once its walker is out. Checked on the drawn
## bag nodes (CarryOnProps through PassengerViews), frame by frame, from the
## walk to the stall until the walker is AFTER_M past its approach cell.
##
## Each tick: the sim steps (the views sync), the frame is processed (the
## views draw, the skeleton reports and places the bags in hand), the pre-draw
## fallback runs, then each bag's bounds (its eight corners) are measured in
## the stall's frame: x across, y up, z out of the door from the footprint
## centre. A box built from the corners is larger than the bag when it is
## turned, so the checks err toward a clip.

## Every bag in or over the stall stays under this (the partitions are 2.22 m).
const UNDER_M := 2.2
## The stall's column for the height check: its partitions' outer faces and
## its back and door, with a margin.
const COLUMN_HALF_M := 0.6
const COLUMN_BACK_M := -1.0
const COLUMN_DOOR_M := 1.0
## The side partitions' inner and outer faces (and a neighbour's, 1 cm on),
## the back wall and the door's outer face, and the partitions' top.
const PARTITION_M := 0.47
const PARTITION_OUT_M := 0.53
const BACK_M := -0.92
const DOOR_OUT_M := 0.9
const TOP_M := 2.22
## The closed door's leaves: their inner face, their half width and their
## height.
const DOOR_IN_M := 0.881
const DOOR_HALF_M := 0.44
const DOOR_LOW_M := 0.15
const DOOR_HIGH_M := 1.9
## The toilet bowl and cistern: the rear of the stall out to just in front of
## Mount_Use (-0.05), up to the cistern's top.
const BOWL_OUT_M := 0.15
const BOWL_TOP_M := 1.0
## How far the walker walks on after the visit before the check ends (a
## roller in the hand on the stalls' side is pulled only once 1.2 m clear of
## them, StallCarry.LIFT_LEAD_M, and then lands behind the walker).
const AFTER_M := 4.0
## Late in a move to the pull: from here on a roller is on its wheels behind
## the walker (the overhead route lands by CarryPlace.ROLLER_LAND; the swap
## by the grip bar is most of the way back).
const LANDED := 0.85
## A bag settled on a stall floor keeps out of the seated and standing feet,
## which reach about 0.55 m out of the footprint centre.
const FEET_M := 0.6
## A roller going between the hand and the pull by its bar stays lower than
## this (the overhead route crosses over the head at 2.05 m).
const SWAP_TOP_M := 1.6
## Sim ticks per frame: not a whole tick, so the frames fall part-way between
## ticks (a 6-tick move is seen at k = 0.125, 0.25, ..., 0.875) as in a game
## drawn faster than it ticks. FAST_TICKS is a frame at 3x speed.
const FRAME_TICKS := 0.75
const FAST_TICKS := 3.0

var _world: PassengerTestWorld
var _views: PassengerViews
var _world_two: PassengerTestWorld
var _views_two: PassengerViews
var _snap_two: Dictionary
var _world_one: PassengerTestWorld
var _views_one: PassengerViews
var _snap_one: Dictionary
var _frame_cache: Dictionary = {}


func before() -> void:
	PassengerTestWorld.tracker = self
	var prev := PassengerTestWorld.tracker
	PassengerTestWorld.tracker = null
	var built_two := _build_world(false)
	_world_two = built_two[0]
	_views_two = built_two[1]
	_snap_two = built_two[2]
	var built_one := _build_world(true)
	_world_one = built_one[0]
	_views_one = built_one[1]
	_snap_one = built_one[2]
	PassengerTestWorld.tracker = prev


func after() -> void:
	_free_worlds()
	_frame_cache.clear()
	PassengerTestWorld.tracker = null


func _free_worlds() -> void:
	for pair in [[_views_two, _world_two], [_views_one, _world_one]]:
		if pair[0] != null:
			(pair[0] as PassengerViews).free()
		if pair[1] != null:
			(pair[1] as PassengerTestWorld).free_all()
	_views_two = null
	_world_two = null
	_views_one = null
	_world_one = null
	_views = null
	_world = null


func _build_world(one_scanner := false) -> Array:
	var grid := BuildGrid.new()
	ToiletTestLayout.build(grid)
	if one_scanner:
		var scanners: Array = grid.object_ids().filter(
			func(id: int) -> bool: return grid.get_object(id)["def"] == &"security_scanner"
		)
		scanners.sort()
		for id: int in scanners.slice(1):
			assert_bool(grid.apply(BuildEdit.remove_object(id)).ok).is_true()
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	world.run_to(10)
	var views := PassengerTestWorld.views()
	views.clock = world.clock
	views.sim = world.sim
	add_child(views)
	# The test runs the pre-draw fallback itself at the end of each frame.
	RenderingServer.frame_pre_draw.disconnect(views.carry_on_props()._unposed)
	var snap := {
		"clock": world.clock.to_snapshot(),
		"flights": world.flights.to_snapshot(),
		"sim": world.sim.to_snapshot(),
	}
	return [world, views, snap]


## Restores the hoisted world (each visit starts early in the flight's day,
## with every stall free) and its views.
## With `one_scanner`, the terminal keeps only its first security scanner.
func _use_world(one_scanner := false) -> void:
	var snap: Dictionary
	if one_scanner:
		if _world_one == null:
			var built := _build_world(true)
			_world_one = built[0]
			_views_one = built[1]
			_snap_one = built[2]
		_world = _world_one
		_views = _views_one
		snap = _snap_one
	else:
		if _world_two == null:
			var built := _build_world(false)
			_world_two = built[0]
			_views_two = built[1]
			_snap_two = built[2]
		_world = _world_two
		_views = _views_two
		snap = _snap_two
	# Reset sim first and snap views before rewinding the clock so CarryOnProps
	# _released_at records the old tick, never colliding with tick 10 spawns.
	assert_bool(_world.sim.from_snapshot(snap["sim"])).is_true()
	_views.snap()
	assert_bool(_world.clock.from_snapshot(snap["clock"])).is_true()
	assert_bool(_world.flights.from_snapshot(snap["flights"])).is_true()
	_views.snap()


## A passenger with `count` bags, the first of `kind`, on its way to
## security, sent to a stall in the hoisted world. The kind is a hash of the
## id, so passengers whose first bag is another kind are sent without bags
## until one fits.
func _visitor(kind: SecurityLooks.Kind, count := 1, one_scanner := false) -> Passenger:
	_use_world(one_scanner)
	var p := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.carry_on = count
	while SecurityLooks.bag_kind(p, 0) != kind:
		ToiletTestLayout.calm(p)
		p.carry_on = 0
		p = _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
		p.carry_on = count
	ToiletTestLayout.calm(p)
	p.liquids = false
	p.alarm = false
	p.stage = Passenger.Stage.TO_SECURITY
	p.at = Vector2i(20, 14)
	p.clear_path()
	assert_bool(_world.sim.toilets.try_visit(p)).is_true()
	return p


func _cached_frames(
	kind: SecurityLooks.Kind, count := 1, ticks := FRAME_TICKS, one_scanner := false
) -> Array:
	var key := "%d:%d:%.2f:%s" % [kind, count, ticks, one_scanner]
	if _frame_cache.has(key):
		return _frame_cache[key]
	var frames := await _visit_frames(_visitor(kind, count, one_scanner), ticks)
	_frame_cache[key] = frames
	return frames


## One frame `ticks` sim ticks on, as the game draws them: part of a tick
## (the clock's alpha between ticks), or several (a frame at 2x or 3x).
func _tick(ticks: float) -> void:
	_world.clock.advance(SimClock.STEP * ticks)
	await get_tree().create_timer(0.0, true, false, true).timeout
	_views.carry_on_props()._unposed()


## Runs `p`'s visit from its walk to the stall until it has walked AFTER_M
## past the stall's approach cell; returns one entry per frame and bag:
## {"tick", "stage", "bag": its index, "kind", "lo" and "hi": its bounds in the
## stall's frame, "body": the body's offset out of the door, "carry", "home",
## "k": its move's progress (1 when settled), "axle_off": a pulled roller's
## axle distance from the body on the ground, or -1, "z_up": its own z axis
## against the vertical, "bar_gap": how far a roller's grip bar is from the
## hand while the hand holds it by the bar, or -1 (CarryOnProps.bar_gap_of),
## "swap": whether a roller is moving between the hand and the pull by its
## bar, "front": the front-carry turn weight}. Each frame runs
## `ticks` sim ticks (FRAME_TICKS: moves are seen part-way between ticks).
func _visit_frames(p: Passenger, ticks := FRAME_TICKS) -> Array:
	var props := _views.carry_on_props()
	var stall := _world.sim.toilets.visit_of(p.id).stall
	var out := SecurityLooks.world_dir(stall["front"])
	var across := out.cross(Vector3.UP)
	var centre: Vector3 = stall["use"] - out * ToiletLayout.USE_M
	var approach := _world.sim.grid.cell_to_world(stall["approach"])
	var frames := []
	var visited := false
	while _world.clock.tick < 20000:
		var sat := _world.clock.tick - p.stage_tick
		if p.stage == Passenger.Stage.TOILET_USE and sat < ToiletSim.USE_TICKS - 4:
			# Sitting with the bags on the floor, nothing moves: no frames.
			_world.step()
			continue
		await _tick(ticks)
		var body := _views.node_for(p.id)
		visited = visited or p.stage == Passenger.Stage.TOILET_EXIT
		if visited and not Passenger.in_toilet(p.stage):
			var away := body.global_position - approach
			if Vector2(away.x, away.z).length() > AFTER_M:
				break
		var held := props.props_of(p.id)
		for b in (held["bags"] as Array).size():
			var node: Node3D = held["bags"][b]
			var lo := Vector3.INF
			var hi := -Vector3.INF
			var box := CarryOnProps.bag_box(held["kinds"][b])
			for i in 8:
				var at := node.global_transform * box.get_endpoint(i) - centre
				var local := Vector3(at.dot(across), at.y, at.dot(out))
				lo = lo.min(local)
				hi = hi.max(local)
			var axle_off := -1.0
			if held["carries"][b] == SecurityLooks.Carry.PULL:
				var axle := node.global_transform * CarryOnProps.ROLLER_AXLE - body.global_position
				axle_off = Vector2(axle.x, axle.z).length()
			(
				frames
				. append(
					{
						"tick": _world.clock.tick,
						"stage": p.stage,
						"bag": b,
						"kind": held["kinds"][b],
						"lo": lo,
						"hi": hi,
						"body": (body.global_position - centre).dot(out),
						"carry": held["carries"][b],
						"home": SecurityLooks.bag_homes(_world.sim, p)[b],
						"k": props.transfer_progress(p.id, b),
						"axle_off": axle_off,
						"z_up": node.global_transform.basis.z.normalized().dot(Vector3.UP),
						"bar_gap": props.bar_gap_of(p.id, b),
						"swap": props.swapping(p.id, b),
						"front": props.front_weight_of(p.id),
					}
				)
			)
	assert_bool(visited).is_true()
	return frames


## Whether a bag's bounds reach into the stall's column.
static func _over_stall(frame: Dictionary) -> bool:
	var lo: Vector3 = frame["lo"]
	var hi: Vector3 = frame["hi"]
	return (
		lo.x < COLUMN_HALF_M
		and hi.x > -COLUMN_HALF_M
		and lo.z < COLUMN_DOOR_M
		and hi.z > COLUMN_BACK_M
	)


## Whether a bag's bounds overlap a side partition (from its inner face to
## its outer one, and a neighbour's 1 cm beyond) below its top, along the
## stall's depth.
static func _in_partition(frame: Dictionary) -> bool:
	var lo: Vector3 = frame["lo"]
	var hi: Vector3 = frame["hi"]
	var right := hi.x > PARTITION_M and lo.x < PARTITION_OUT_M
	var left := lo.x < -PARTITION_M and hi.x > -PARTITION_OUT_M
	return (right or left) and lo.z < DOOR_OUT_M and hi.z > BACK_M and lo.y < TOP_M


## Whether a bag's bounds reach into the closed door's leaves.
static func _in_door(frame: Dictionary) -> bool:
	var lo: Vector3 = frame["lo"]
	var hi: Vector3 = frame["hi"]
	return (
		hi.z > DOOR_IN_M
		and lo.z < DOOR_OUT_M
		and hi.x > -DOOR_HALF_M
		and lo.x < DOOR_HALF_M
		and hi.y > DOOR_LOW_M
		and lo.y < DOOR_HIGH_M
	)


## Whether a bag's bounds reach over the bowl, in the stall.
static func _over_bowl(frame: Dictionary) -> bool:
	var lo: Vector3 = frame["lo"]
	var hi: Vector3 = frame["hi"]
	return (
		lo.z < BOWL_OUT_M
		and hi.z > BACK_M
		and lo.x < PARTITION_M
		and hi.x > -PARTITION_M
		and lo.y < BOWL_TOP_M
	)


## A one-line account of a frame for the printout.
static func _line(frame: Dictionary) -> String:
	var lo: Vector3 = frame["lo"]
	var hi: Vector3 = frame["hi"]
	return (
		(
			"t%d %s bag %d kind %d body_out=%.2f carry=%d home=%d k=%.2f"
			+ " across %.2f..%.2f up %.2f..%.2f out %.2f..%.2f axle_off=%.2f"
		)
		% [
			frame["tick"],
			Passenger.Stage.keys()[frame["stage"]],
			frame["bag"],
			frame["kind"],
			frame["body"],
			frame["carry"],
			frame["home"],
			frame["k"],
			lo.x,
			hi.x,
			lo.y,
			hi.y,
			lo.z,
			hi.z,
			frame["axle_off"],
		]
	)


## Counts the frames for which `check` holds, printing the first few when
## there is a `label`.
static func _count(frames: Array, check: Callable, label := "") -> int:
	var count := 0
	for frame: Dictionary in frames:
		if check.call(frame):
			count += 1
			if count <= 4 and label != "":
				print("%s: %s" % [label, _line(frame)])
	return count


## A backpack or roller set down on the stall's floor while its walker sits
## down, and picked up as it steps out, never rises over the partitions while
## any of it is over the stall, with one bag and with two, drawn part-way
## between ticks and (one bag) at 3x speed, several ticks a frame. Controls:
## each bag was seen moving down to the floor and up again over the stall.
func test_a_bag_set_down_and_picked_up_in_a_stall_stays_under_its_partitions() -> void:
	var runs := [
		[SecurityLooks.Kind.BACKPACK, 1, FRAME_TICKS],
		[SecurityLooks.Kind.BACKPACK, 2, FRAME_TICKS],
		[SecurityLooks.Kind.BACKPACK, 1, FAST_TICKS],
		[SecurityLooks.Kind.ROLLER, 1, FRAME_TICKS],
		[SecurityLooks.Kind.CASE, 2, FRAME_TICKS],
		[SecurityLooks.Kind.ROLLER, 1, FAST_TICKS],
	]
	for run: Array in runs:
		var count: int = run[1]
		var frames := await _cached_frames(run[0], count, run[2])
		var top := -INF
		var set_down := [0, 0]
		var picked_up := [0, 0]
		for frame: Dictionary in frames:
			if not _over_stall(frame):
				continue
			top = maxf(top, (frame["hi"] as Vector3).y)
			if frame["k"] < 1.0:
				if frame["home"] == SecurityLooks.Home.FLOOR:
					set_down[frame["bag"]] += 1
				elif frame["stage"] == Passenger.Stage.TOILET_EXIT:
					picked_up[frame["bag"]] += 1
		var high := func(frame: Dictionary) -> bool:
			return _over_stall(frame) and (frame["hi"] as Vector3).y >= UNDER_M
		var over := _count(frames, high, "over the partitions")
		print(
			(
				(
					"%d bags, first kind %d, %.2f ticks a frame: top over the stall %.3f m,"
					+ " frames over %d; moving over the stall per bag: set down %s, picked up %s"
				)
				% [count, run[0], run[2], top, over, set_down, picked_up]
			)
		)
		for b in count:
			assert_int(set_down[b]).is_greater(0)
			assert_int(picked_up[b]).is_greater(0)
		assert_int(over).is_equal(0)
		assert_float(top).is_less(UNDER_M)


## A roller is carried by its handle in the stall and trails again only once
## its walker is out: from the stand-up on no part of it is over the bowl,
## while it is pulled none of it is over the stall, and its axle, once landed
## behind the walker, is never drawn further than a trail and a margin from
## the body (a follower that started from where the roller was last pulled,
## before the stall, would stretch the rods to it). Controls: it is pulled
## again by the end, its axle a trail's length behind the body, and frames
## of the return to the pull after it landed (LANDED <= k < 1) were measured.
func test_a_pulled_roller_trails_only_once_its_walker_is_out_of_the_stall() -> void:
	# One scanner, so the walk on from the stall is the one the frames were
	# built on: with two, the shared station choice (decision hold-line-rebuild-
	# the-security-line-follows-where-people-sta) takes the scanner the walk to
	# is shorter, a tie by the forecast, and the visitor leaves the other way.
	var frames := await _cached_frames(SecurityLooks.Kind.ROLLER, 1, FRAME_TICKS, true)
	var getting_up := false
	var bowl := 0
	var pulled_over := 0
	var landed := 0
	var landing := 0
	var furthest := 0.0
	for frame: Dictionary in frames:
		getting_up = getting_up or frame["stage"] == Passenger.Stage.TOILET_STANDING_UP
		var pulled: bool = (
			frame["carry"] == SecurityLooks.Carry.PULL and frame["home"] == SecurityLooks.Home.HAND
		)
		if getting_up and _over_bowl(frame):
			bowl += 1
			if bowl <= 4:
				print("over the bowl: %s" % _line(frame))
		if pulled and frame["k"] >= LANDED and _over_stall(frame):
			pulled_over += 1
			if pulled_over <= 4:
				print("pulled over the stall: %s" % _line(frame))
		if pulled and frame["k"] >= LANDED and getting_up:
			landed += 1
			landing += 1 if frame["k"] < 1.0 else 0
			furthest = maxf(furthest, frame["axle_off"])
	var last: Dictionary = frames[-1]
	print(
		(
			(
				"roller: frames over the bowl %d, pulled over the stall %d, landed pulled frames"
				+ " after the visit %d (still landing %d), furthest axle %.3f m; last %s"
			)
			% [bowl, pulled_over, landed, landing, furthest, _line(last)]
		)
	)
	assert_int(bowl).is_equal(0)
	assert_int(pulled_over).is_equal(0)
	assert_int(landed).is_greater(0)
	assert_int(landing).is_greater(0)
	assert_int(last["carry"]).is_equal(SecurityLooks.Carry.PULL)
	assert_float(last["axle_off"]).is_greater(RollerPull.TRAIL_BEHIND_MIN_M - 0.05)
	assert_float(furthest).is_less(RollerPull.TRAIL_M + 0.2)


## Every kind, one bag and two: no bag reaches into a side partition on the
## whole visit (the walk in, the stall, the walk out), and none reaches into
## the closed door while its passenger sits down, sits or stands up (walkers
## step through the closed door, so stepping in and out is left out).
## Control: each bag was in the stall's column on some frames.
func test_no_bag_goes_into_a_side_partition_or_the_door() -> void:
	for count in [1, 2]:
		var kinds: Array = (
			SecurityLooks.Kind.values() if count == 1 else SecurityLooks.TWO_BAG_KINDS
		)
		for kind in kinds:
			var frames := await _cached_frames(kind, count)
			var seated := func(frame: Dictionary) -> bool:
				return (
					frame["stage"]
					in [
						Passenger.Stage.TOILET_SITTING_DOWN,
						Passenger.Stage.TOILET_USE,
						Passenger.Stage.TOILET_STANDING_UP
					]
				)
			var sides := _count(frames, _in_partition, "into a partition")
			var door := _count(
				frames,
				func(frame: Dictionary) -> bool: return seated.call(frame) and _in_door(frame),
				"into the door"
			)
			var inside := []
			for b in count:
				var bag_over := func(frame: Dictionary) -> bool:
					return frame["bag"] == b and _over_stall(frame)
				inside.append(_count(frames, bag_over))
			print(
				(
					(
						"%d bags, first kind %d: frames into a partition %d, into the door %d,"
						+ " over the stall per bag %s"
					)
					% [count, kind, sides, door, inside]
				)
			)
			for b in count:
				assert_int(inside[b]).is_greater(0)
			assert_int(sides).is_equal(0)
			assert_int(door).is_equal(0)


## Settled on a stall's floor, every bag of a case, roller or backpack
## visitor, one bag and two, stands upright on its end (a roller on its
## wheels) with its back face against the inside of the door leaves, its
## lowest point on the floor, at one spot fixed in the stall while the body
## shuffles back to the seat and forward again under it, out of the feet.
## Control: each bag was seen settled there.
func test_a_bag_on_a_stall_floor_stands_upright_against_the_door() -> void:
	var face := DOOR_IN_M - StallCarry.DOOR_GAP_M
	for count in [1, 2]:
		var kinds := (
			[SecurityLooks.Kind.CASE, SecurityLooks.Kind.ROLLER, SecurityLooks.Kind.BACKPACK]
			if count == 1
			else [SecurityLooks.Kind.CASE, SecurityLooks.Kind.BACKPACK]
		)
		for kind in kinds:
			var frames := await _cached_frames(kind, count)
			for b in count:
				var door := Vector2(INF, -INF)
				var settled := 0
				var off := 0
				for frame: Dictionary in frames:
					if (
						frame["bag"] != b
						or frame["home"] != SecurityLooks.Home.FLOOR
						or frame["k"] < 1.0
					):
						continue
					settled += 1
					var hi: Vector3 = frame["hi"]
					var lo: Vector3 = frame["lo"]
					door = Vector2(minf(door.x, hi.z), maxf(door.y, hi.z))
					var upright: bool = frame["z_up"] > 0.999
					if not upright or absf(lo.y) > 0.003 or lo.z < FEET_M:
						off += 1
						if off <= 3:
							print("not upright by the door: %s" % _line(frame))
				print(
					(
						"%d bags, first kind %d, bag %d: settled frames %d, off %d, door face %.4f..%.4f"
						% [count, kind, b, settled, off, door.x, door.y]
					)
				)
				assert_int(settled).is_greater(0)
				assert_int(off).is_equal(0)
				assert_float(door.x).is_greater(face - 0.003)
				assert_float(door.y).is_less(face + 0.003)


## A roller taken in hand at a stall is held by its grip bar with its rods in,
## and goes between the pull and the hand by that bar: on every frame the hand
## holds it (in the pull, hung from the hand, and through both swaps) the bar
## is in the hand (within the palm, CarryHand.BAR_PALM_M), no swap goes up
## over the head, and each swap happens with
## the bag at the side (the front-carry turn not under way). Controls: frames
## of both swaps were measured.
func test_a_roller_keeps_its_grip_bar_in_the_hand_through_the_swaps() -> void:
	# One scanner, for the walk on from the stall the swaps were counted on
	# (see test_a_pulled_roller_trails_only_once_its_walker_is_out_of_the_stall).
	var frames := await _cached_frames(SecurityLooks.Kind.ROLLER, 1, FRAME_TICKS, true)
	var swaps := [0, 0]
	var held := 0
	var loose := 0
	var high := 0
	var turning := 0
	var widest := 0.0
	for frame: Dictionary in frames:
		# A pulled roller changing hands (a wall comes up on its side) takes
		# the overhead route (decision carry-on-bag-kinds-as-built, point 5),
		# not a swap at the stall: that move is left out.
		var other_move: bool = frame["k"] < 1.0 and not frame["swap"]
		if frame["bar_gap"] >= 0.0 and not other_move:
			held += 1
			widest = maxf(widest, frame["bar_gap"])
			if frame["bar_gap"] > CarryHand.BAR_PALM_M + 0.005:
				loose += 1
				if loose <= 3:
					print("bar off the hand by %.3f: %s" % [frame["bar_gap"], _line(frame)])
		if not frame["swap"]:
			continue
		swaps[int(frame["carry"] == SecurityLooks.Carry.PULL)] += 1
		if (frame["hi"] as Vector3).y > SWAP_TOP_M:
			high += 1
		if frame["front"] > 0.0:
			turning += 1
			if turning <= 3:
				print("swap during the front turn (%.2f): %s" % [frame["front"], _line(frame)])
	print(
		(
			(
				"roller: frames held by the bar %d, off it %d (widest %.4f m); swap frames to the"
				+ " hand %d, to the pull %d, over %.1f m %d, during the front turn %d"
			)
			% [held, loose, widest, swaps[0], swaps[1], SWAP_TOP_M, high, turning]
		)
	)
	assert_int(swaps[0]).is_greater(0)
	assert_int(swaps[1]).is_greater(0)
	assert_int(held).is_greater(swaps[0] + swaps[1])
	assert_int(loose).is_equal(0)
	assert_int(high).is_equal(0)
	assert_int(turning).is_equal(0)


func test_toilet_enter_tucks_free_arm_and_centers_doorway() -> void:
	# Both a 0-bag visitor and a SHOULDER-bag visitor tuck through TOILET_ENTER,
	# untuck while seated in TOILET_USE, tuck again through TOILET_EXIT, and keep
	# corridor_offset at Vector3.ZERO across TOILET_ENTER.
	_use_world(true)
	var bare := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	bare.carry_on = 0
	ToiletTestLayout.calm(bare)
	bare.stage = Passenger.Stage.TO_SECURITY
	bare.at = Vector2i(20, 14)
	bare.clear_path()
	assert_bool(_world.sim.toilets.try_visit(bare)).is_true()

	var props := _views.carry_on_props()
	var enter_tuck_max := 0.0
	var use_tuck_min := 1.0
	var exit_tuck_max := 0.0
	var saw_enter := false
	var saw_use := false
	var saw_exit := false
	for _t in 400:
		_world.step()
		_views.draw()
		if bare.stage == Passenger.Stage.TOILET_ENTER:
			saw_enter = true
			assert_vector(_views.corridor_offset(bare.id)).is_equal(Vector3.ZERO)
			enter_tuck_max = maxf(enter_tuck_max, props.tuck_of(bare.id))
		elif bare.stage == Passenger.Stage.TOILET_USE:
			saw_use = true
			use_tuck_min = minf(use_tuck_min, props.tuck_of(bare.id))
		elif bare.stage == Passenger.Stage.TOILET_EXIT:
			saw_exit = true
			exit_tuck_max = maxf(exit_tuck_max, props.tuck_of(bare.id))
		elif saw_exit and not Passenger.in_toilet(bare.stage):
			break
	assert_bool(saw_enter and saw_use and saw_exit).is_true()
	assert_float(enter_tuck_max).is_equal_approx(1.0, 0.001)
	assert_float(use_tuck_min).is_equal_approx(0.0, 0.001)
	assert_float(exit_tuck_max).is_equal_approx(1.0, 0.001)

	var shoulder := _visitor(SecurityLooks.Kind.SHOULDER, 1, true)
	var bag_enter_tuck := 0.0
	var bag_use_tuck := 1.0
	var bag_saw_enter := false
	var bag_saw_use := false
	for _t in 400:
		_world.step()
		_views.draw()
		if shoulder.stage == Passenger.Stage.TOILET_ENTER:
			bag_saw_enter = true
			assert_vector(_views.corridor_offset(shoulder.id)).is_equal(Vector3.ZERO)
			bag_enter_tuck = maxf(bag_enter_tuck, props.tuck_of(shoulder.id))
		elif shoulder.stage == Passenger.Stage.TOILET_USE:
			bag_saw_use = true
			bag_use_tuck = minf(bag_use_tuck, props.tuck_of(shoulder.id))
		elif bag_saw_use and shoulder.stage == Passenger.Stage.TOILET_EXIT:
			break
	assert_bool(bag_saw_enter and bag_saw_use).is_true()
	assert_float(bag_enter_tuck).is_equal_approx(1.0, 0.001)
	assert_float(bag_use_tuck).is_equal_approx(0.0, 0.001)
