class_name TestUmbrellaProps
extends GdUnitTestSuite
## Verifies UmbrellaProps, CarryOnProps.free_arm_for_umbrella() (SHOULDER-aware,
## codebase 0 = Right preferred / 1 = Left fallback), upright CarryArm grip &
## head/hair clearance on male & female rigs, queue z-fight jitter, and zero
## interference with carry-on bags or checked suitcases.

const CarryContact := preload("res://spike/carry_contact.gd")
const SITE := preload("res://build/terminal_site.tres")

const CHECKED_HEAD_BONES: Array[String] = ["Head", "Neck"]

var _worlds: Array[PassengerTestWorld] = []
var _weather_cfgs: Array[String] = []


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	for world in _worlds:
		world.free_all()
	_worlds.clear()
	for cfg_path in _weather_cfgs:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg_path))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg_path + ".tmp"))
	_weather_cfgs.clear()


func _make_world_with_weather(tag: String) -> Array:
	var grid := BuildGrid.new(Vector2i(16, 16))
	var edits: Array[BuildEdit] = []
	for y in range(4, 9):
		for x in range(4, 9):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	grid.apply_batch(edits)
	EnclosureKit.close_floor(grid)
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(6, 8), 2)
	EnclosureKit.close_floor(grid)
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0), 17)
	_worlds.append(world)

	var cfg := SaveTestKit.run_path(tag).replace(".json", ".cfg")
	_weather_cfgs.append(cfg)
	var weather := auto_free(WeatherCycle.new()) as WeatherCycle
	weather.settings_path = cfg
	weather.clock = world.clock
	add_child(weather)
	world.sim.weather_cycle = weather
	return [world, weather]


func _find_pax_with_kind(
	world: PassengerTestWorld, want_kind: SecurityLooks.Kind, want_hand := -1
) -> Passenger:
	for k in 200:
		var p := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
		world.sim.entrance.forget(p.id)
		p.carry_on = 1
		if SecurityLooks.bag_kind_for(world.sim, p, 0) != want_kind:
			continue
		if want_hand >= 0 and SecurityLooks.hand_of(world.sim, p, 0) != want_hand:
			continue
		return p
	(
		assert_bool(false)
		. override_failure_message("failed to find carry_on kind %d" % want_kind)
		. is_true()
	)
	return null


func _make_views(world: PassengerTestWorld, weather: WeatherCycle) -> PassengerViews:
	var views := auto_free(PassengerViews.new()) as PassengerViews
	views.clock = world.clock
	views.sim = world.sim
	views.weather_cycle = weather
	add_child(views)
	return views


func _max_world_y_of_character(body: Node3D, skeleton: Skeleton3D) -> float:
	var max_y := -INF
	for mi: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		if mi.skin == null:
			var aabb := mi.global_transform * mi.get_aabb()
			max_y = maxf(max_y, aabb.end.y)
			continue
		var bind_bones := PackedInt32Array()
		var bind_poses: Array[Transform3D] = []
		for b in mi.skin.get_bind_count():
			var bname := mi.skin.get_bind_name(b)
			var bid := skeleton.find_bone(bname) if bname != "" else mi.skin.get_bind_bone(b)
			bind_bones.append(bid)
			bind_poses.append(mi.skin.get_bind_pose(b))
		var skel_xf := skeleton.global_transform
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			for v_idx in verts.size():
				var v := verts[v_idx]
				var pos := Vector3.ZERO
				var w_sum := 0.0
				for k in 4:
					var w := weights[v_idx * 4 + k]
					if w <= 0.0001:
						continue
					var skin_idx := bones[v_idx * 4 + k]
					var bid := bind_bones[skin_idx]
					if bid < 0:
						continue
					var xf := skel_xf * skeleton.get_bone_global_pose(bid) * bind_poses[skin_idx]
					pos += (xf * v) * w
					w_sum += w
				if w_sum > 0.0:
					max_y = maxf(max_y, pos.y)
	return max_y


func test_free_arm_for_umbrella_respects_shoulder_hand_checked_and_blocked_poses() -> void:
	var pair := _make_world_with_weather("umb_free_arm")
	var world := pair[0] as PassengerTestWorld
	var weather := pair[1] as WeatherCycle
	var views := _make_views(world, weather)
	var props := views.carry_on_props()

	var zero_bag := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(zero_bag.id)
	zero_bag.carry_on = 0
	zero_bag.stage = Passenger.Stage.TO_ROAD_EXIT
	zero_bag.apron = [Vector3(0.0, 0.0, -25.0), Vector3(0.0, 0.0, 5.0)]
	assert_int(props.free_arm_for_umbrella(zero_bag.id, zero_bag, views)).is_equal(0)

	var pack_pax := _find_pax_with_kind(world, SecurityLooks.Kind.BACKPACK)
	pack_pax.stage = Passenger.Stage.SPAWNED
	assert_int(props.free_arm_for_umbrella(pack_pax.id, pack_pax, views)).is_equal(0)

	var right_case := _find_pax_with_kind(world, SecurityLooks.Kind.CASE, 0)
	assert_int(props.free_arm_for_umbrella(right_case.id, right_case, views)).is_equal(1)

	var left_case := _find_pax_with_kind(world, SecurityLooks.Kind.CASE, 0)
	left_case.at = Vector2i(8, 6)
	left_case.set_path([Vector2i(8, 6), Vector2i(8, 5)])
	assert_int(SecurityLooks.hand_of(world.sim, left_case, 0)).is_equal(1)
	assert_int(props.free_arm_for_umbrella(left_case.id, left_case, views)).is_equal(0)

	# SHOULDER bag on worn_side(0) == 0 marks right arm busy, falling back to left arm 1.
	var shoulder_pax := _find_pax_with_kind(world, SecurityLooks.Kind.SHOULDER)
	assert_int(SecurityLooks.worn_side(0)).is_equal(0)
	assert_int(props.free_arm_for_umbrella(shoulder_pax.id, shoulder_pax, views)).is_equal(1)

	# Arriving passenger with SHOULDER bag on 0 AND checked bag in hand 1 has both arms busy (-1).
	shoulder_pax.direction = Passenger.Direction.ARRIVING
	shoulder_pax.has_claimed_bag = true
	shoulder_pax.arrival_done = false
	assert_int(SecurityLooks.checked_hand(world.sim, shoulder_pax)).is_equal(1)
	assert_int(props.free_arm_for_umbrella(shoulder_pax.id, shoulder_pax, views)).is_equal(-1)

	# Seated, security queue, or airstair climb return -1.
	zero_bag.stage = Passenger.Stage.SEATED
	assert_int(props.free_arm_for_umbrella(zero_bag.id, zero_bag, views)).is_equal(-1)
	zero_bag.stage = Passenger.Stage.SECURITY_QUEUE
	assert_int(props.free_arm_for_umbrella(zero_bag.id, zero_bag, views)).is_equal(-1)
	zero_bag.stage = Passenger.Stage.APRON
	zero_bag.apron = [Vector3(0.0, 2.0, -20.0), Vector3(0.0, 2.0, -25.0)]
	zero_bag.apron_mm = 1000
	assert_int(props.free_arm_for_umbrella(zero_bag.id, zero_bag, views)).is_equal(-1)


func test_umbrella_props_pooling_indoor_transition_visual_toggle_and_jitter() -> void:
	var pair := _make_world_with_weather("umb_pool")
	var world := pair[0] as PassengerTestWorld
	var weather := pair[1] as WeatherCycle
	var views := _make_views(world, weather)

	var p0 := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(p0.id)
	p0.carry_on = 0
	p0.direction = Passenger.Direction.ARRIVING
	p0.stage = Passenger.Stage.TO_ROAD_EXIT
	p0.apron = [Vector3(-1.0, 0.0, -25.0), Vector3(-1.0, 0.0, 5.0)]

	var p1 := _find_pax_with_kind(world, SecurityLooks.Kind.CASE, 0)
	p1.direction = Passenger.Direction.ARRIVING
	p1.stage = Passenger.Stage.WAIT_CURB_PICKUP
	p1.apron = [Vector3(0.0, 0.0, -25.0), Vector3(0.0, 0.0, -25.5)]
	p1.apron_mm = p1.apron_total_mm()

	var p_in := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(p_in.id)
	p_in.carry_on = 0
	p_in.stage = Passenger.Stage.TO_GATE
	p_in.at = Vector2i(6, 6)

	# Sunny -> zero active umbrellas.
	views.snap()
	assert_int(views.umbrellas.active_count()).is_equal(0)

	# Rain -> p0 gets right arm (0), p1 gets left arm (1), indoor p_in gets none.
	weather.set_override(WeatherCycle.State.RAIN, 0.85)
	views.snap()
	var p1_body := views.node_for(p1.id)
	var p1_skel := p1_body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	views.draw()
	await p1_skel.skeleton_updated
	assert_int(views.umbrellas.active_count()).is_equal(2)
	assert_int(views.umbrellas.arm_for(p0.id)).is_equal(0)
	assert_int(views.umbrellas.arm_for(p1.id)).is_equal(1)
	assert_int(views.umbrellas.arm_for(p_in.id)).is_equal(-1)

	# Deterministic vertical jitter bounded within +/-0.05 m, alternating on parity.
	var j0 := UmbrellaProps.lift_jitter_m(10)
	var j1 := UmbrellaProps.lift_jitter_m(11)
	assert_float(absf(j0)).is_between(0.015, 0.05)
	assert_float(absf(j1)).is_between(0.015, 0.05)
	assert_float(j0 * j1).is_less(0.0)
	assert_float(absf(j0 - j1)).is_greater_equal(0.03)

	# Carrying a hard case in right arm (0) + umbrella in left arm (1) leaves bag untouched.
	var props := views.carry_on_props()
	var bag_info := props.props_of(p1.id)
	assert_int(bag_info["bags"].size()).is_equal(1)
	assert_int(bag_info["carries"][0]).is_equal(SecurityLooks.Carry.HAND)
	(
		assert_float(
			props.held_point(p1.id, 0).distance_to(props.grip_of(views.node_for(p1.id), 0))
		)
		. is_less(0.02)
	)

	# Stepping p0 inside an enclosed terminal cell removes its umbrella immediately.
	p0.apron = [world.grid.cell_to_world(Vector2i(6, 6)), world.grid.cell_to_world(Vector2i(6, 7))]
	p0.apron_mm = 0
	views.draw()
	assert_int(views.umbrellas.arm_for(p0.id)).is_equal(-1)
	assert_int(views.umbrellas.active_count()).is_equal(1)
	assert_int(views.umbrellas.free_pool_count()).is_equal(1)

	# Turning weather visuals off detaches p1's umbrella immediately; turning back on reuses pool.
	weather.set_visuals_enabled(false, false)
	views.draw()
	assert_int(views.umbrellas.active_count()).is_equal(0)
	assert_int(views.umbrellas.free_pool_count()).is_equal(2)

	weather.set_visuals_enabled(true, false)
	views.draw()
	assert_int(views.umbrellas.active_count()).is_equal(1)
	assert_int(views.umbrellas.free_pool_count()).is_equal(1)


func test_skeleton_umbrella_grip_is_vertical_and_canopy_clears_head_without_clipping() -> void:
	var pair := _make_world_with_weather("umb_rig")
	var world := pair[0] as PassengerTestWorld
	var weather := pair[1] as WeatherCycle
	weather.set_override(WeatherCycle.State.RAIN, 0.9)
	var views := _make_views(world, weather)

	# Variant 0 = male (tallest body, ~2.006 m), Variant 1 = female (~1.922 m).
	for variant in [0, 1]:
		var p_bare := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
		world.sim.entrance.forget(p_bare.id)
		p_bare.variant = variant
		p_bare.carry_on = 0
		p_bare.direction = Passenger.Direction.ARRIVING
		p_bare.stage = Passenger.Stage.TO_ROAD_EXIT
		p_bare.apron = [Vector3(-2.0, 0.0, -25.0), Vector3(-2.0, 0.0, 5.0)]

		# Force a CASE onto arm 0 so left arm 1 also gets tested on both genders.
		var p_left := _find_pax_with_kind(world, SecurityLooks.Kind.CASE, 0)
		p_left.variant = variant
		p_left.direction = Passenger.Direction.ARRIVING
		p_left.stage = Passenger.Stage.TO_ROAD_EXIT
		p_left.apron = [Vector3(2.0, 0.0, -25.0), Vector3(2.0, 0.0, 5.0)]

		views.snap()
		for p in [p_bare, p_left]:
			var body := views.node_for(p.id)
			var skel := body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
			var player := body.get_node_or_null("AnimationPlayer") as AnimationPlayer
			if player != null:
				player.callback_mode_process = AnimationPlayer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
			views.draw()
			await skel.skeleton_updated

			var umb := views.umbrellas.node_for(p.id)
			assert_object(umb).is_not_null()
			assert_bool(umb.visible).is_true()

			var arm := views.umbrellas.arm_for(p.id)
			var grip := views.carry_on_props().grip_of(body, arm)
			assert_float(umb.global_position.distance_to(grip)).is_less(0.005)
			assert_float(umb.global_basis.y.dot(Vector3.UP)).is_greater(0.9999)

			var max_head_y := _max_world_y_of_character(body, skel)
			var rim_y := umb.global_position.y + 0.45
			assert_float(rim_y).is_greater(max_head_y + 0.03)


func test_site_apron_ground_height_and_indoor_doorway_umbrella_exclusions() -> void:
	var pair := _make_world_with_weather("umb_exclusions")
	var world := pair[0] as PassengerTestWorld
	var weather := pair[1] as WeatherCycle
	world.sim.site = SITE
	weather.set_override(WeatherCycle.State.RAIN, 0.9)
	var views := _make_views(world, weather)
	var props := views.carry_on_props()

	# Bug 1: CarryOnProps._umbrella_pose_blocked() uses SiteDefinition.ground_height
	# without hitting an Invalid access script error for apron_height.
	var apron_pax := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(apron_pax.id)
	apron_pax.carry_on = 0
	apron_pax.stage = Passenger.Stage.APRON
	apron_pax.apron = [
		Vector3(0.0, SITE.ground_height, -25.0),
		Vector3(0.0, SITE.ground_height, -30.0),
	]
	apron_pax.apron_mm = 1000
	assert_int(props.free_arm_for_umbrella(apron_pax.id, apron_pax, views)).is_equal(0)

	# Elevated airstair still blocks umbrella.
	apron_pax.apron = [
		Vector3(0.0, SITE.ground_height + 0.8, -25.0),
		Vector3(0.0, SITE.ground_height + 0.8, -30.0),
	]
	apron_pax.apron_mm = 1000
	assert_int(props.free_arm_for_umbrella(apron_pax.id, apron_pax, views)).is_equal(-1)

	# Bug 2a: Indoor TO_ROAD_EXIT passenger at an indoor non-door cell (security)
	# with populated outdoor apron leg must NOT expose outdoors or open an umbrella.
	var indoor_exit := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(indoor_exit.id)
	indoor_exit.carry_on = 0
	indoor_exit.direction = Passenger.Direction.ARRIVING
	indoor_exit.stage = Passenger.Stage.TO_ROAD_EXIT
	indoor_exit.at = Vector2i(6, 5)
	indoor_exit.apron = [
		Vector3(-1.0, SITE.ground_height, -25.0),
		Vector3(-1.0, SITE.ground_height, 5.0),
	]
	indoor_exit.apron_mm = 0
	assert_bool(world.grid.is_indoor(indoor_exit.at)).is_true()
	assert_bool(world.sim.is_exposed_outdoors(indoor_exit)).is_false()

	# Also when actively walking an indoor path while apron is populated.
	indoor_exit.at = Vector2i(6, 8)
	indoor_exit.set_path([Vector2i(6, 8), Vector2i(6, 7), Vector2i(6, 6)])
	assert_bool(world.sim.is_exposed_outdoors(indoor_exit)).is_false()

	# Bug 2b: Indoor MISSED passenger with populated apron leg stays dry indoors.
	var missed_in := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(missed_in.id)
	missed_in.carry_on = 0
	missed_in.stage = Passenger.Stage.MISSED
	missed_in.missed_phase = Passenger.MissedPhase.TO_ROAD
	missed_in.at = Vector2i(6, 5)
	missed_in.apron = [
		Vector3(-1.0, SITE.ground_height, -25.0),
		Vector3(-1.0, SITE.ground_height, 5.0),
	]
	missed_in.apron_mm = 0
	assert_bool(world.sim.is_exposed_outdoors(missed_in)).is_false()

	# Bug 2c: SPAWNED passenger entering through entrance_door folds umbrella at
	# doorway threshold, while outdoor EntranceLine waiter keeps umbrella open.
	var door_id: int = world.sim.layout.passenger_entrances[0]
	var door_cell := world.sim.layout.door_cell(world.grid, door_id)
	var out := world.sim.layout.door_outward(world.grid, door_id)
	var door_center := world.grid.cell_to_world(door_cell)
	var door_edge := door_center + Vector3(out.x, 0.0, out.y) * 0.5
	var just_outside := door_edge + Vector3(out.x, 0.0, out.y) * 0.25

	var threshold_pax := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(threshold_pax.id)
	threshold_pax.carry_on = 0
	threshold_pax.stage = Passenger.Stage.SPAWNED
	threshold_pax.apron = [just_outside, door_edge, door_center]
	threshold_pax.apron_mm = 0
	assert_bool(world.sim.is_exposed_outdoors(threshold_pax)).is_false()

	var waiter_pt := door_center + Vector3(out.x, 0.0, out.y) * 2.0 + Vector3(-out.y, 0.0, out.x)
	var waiter_pax := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	waiter_pax.carry_on = 0
	waiter_pax.stage = Passenger.Stage.SPAWNED
	waiter_pax.apron = [waiter_pt] as Array[Vector3]
	waiter_pax.apron_mm = 0
	if not world.sim.entrance.waiting(waiter_pax.id):
		world.sim.entrance.order.append(waiter_pax.id)
	assert_bool(world.sim.is_exposed_outdoors(waiter_pax)).is_true()

	apron_pax.stage = Passenger.Stage.TO_GATE
	apron_pax.at = Vector2i(6, 5)
	views.snap()
	views.draw()
	assert_int(views.umbrellas.arm_for(indoor_exit.id)).is_equal(-1)
	assert_int(views.umbrellas.arm_for(missed_in.id)).is_equal(-1)
	assert_int(views.umbrellas.arm_for(threshold_pax.id)).is_equal(-1)
	assert_int(views.umbrellas.arm_for(waiter_pax.id)).is_greater_equal(0)
