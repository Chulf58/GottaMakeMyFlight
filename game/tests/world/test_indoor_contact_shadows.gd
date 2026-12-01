class_name TestIndoorContactShadows
extends GdUnitTestSuite
## Verifies indoor Sun shadow suppression (SHADOW_CASTING_SETTING_OFF) and
## contact-shadow batching across BuildView, PassengerViews, StaffCharacters,
## and BaggageViews while keeping outdoor entities casting crisp Sun shadows.

var _world: PassengerTestWorld


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	if _world != null:
		_world.free_all()
		_world = null


static func _enclosed_room_grid() -> BuildGrid:
	var grid := BuildGrid.new(Vector2i(14, 10))
	for y in range(2, 7):
		for x in range(2, 8):
			grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	EnclosureKit.close_floor(grid)
	# Outdoor paving strip outside the enclosed room.
	for y in range(3, 6):
		for x in range(9, 13):
			grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	return grid


static func _all_mesh_cast_modes(root: Node3D) -> Array[int]:
	var modes: Array[int] = []
	for child in root.find_children("*", "MeshInstance3D", true, false):
		modes.append((child as MeshInstance3D).cast_shadow)
	return modes


func test_build_view_toggles_furniture_shadows_and_contact_blobs_on_enclosure_change() -> void:
	var grid := _enclosed_room_grid()
	var door_id := grid.apply(BuildEdit.place_object(&"entrance_door", Vector2i(4, 6), 2)).object_id
	var desk_id := grid.apply(BuildEdit.place_object(&"checkin_desk", Vector2i(3, 3), 0)).object_id
	var chain_id := (
		grid.apply(BuildEdit.place_object(&"metal_pole_chain", Vector2i(6, 3), 0)).object_id
	)
	var out_bench_id := (
		grid.apply(BuildEdit.place_object(&"bench_1a", Vector2i(10, 3), 0)).object_id
	)
	assert_int(out_bench_id).is_greater(0)

	var view := auto_free(BuildView.new()) as BuildView
	add_child(view)
	view.refresh(grid)

	# Door casts no shadow and adds no contact blob.
	for mode in _all_mesh_cast_modes(view.object_node(door_id)):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	# Indoor desk + chain posts disable Sun shadow and receive 1 + 2 = 3 contact blobs.
	for id: int in [desk_id, chain_id]:
		var modes := _all_mesh_cast_modes(view.object_node(id))
		assert_int(modes.size()).is_greater(0)
		for mode in modes:
			assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	# Outdoor bench keeps Sun shadow casting ON and gets no contact blob.
	for mode in _all_mesh_cast_modes(view.object_node(out_bench_id)):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	assert_int(ContactShadow.batch_count(view)).is_equal(3)

	# Opening a wall turns the whole room outdoor: indoor furniture restores Sun shadows.
	assert_bool(grid.apply(BuildEdit.remove_wall(Vector2i(7, 4), BuildGrid.Side.EAST)).ok).is_true()
	view.refresh(grid)
	for mode in _all_mesh_cast_modes(view.object_node(desk_id)):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	assert_int(ContactShadow.batch_count(view)).is_equal(0)

	# Closing the wall again suppresses Sun shadows and restores the 3 contact blobs.
	assert_bool(grid.apply(BuildEdit.place_wall(Vector2i(7, 4), BuildGrid.Side.EAST)).ok).is_true()
	view.refresh(grid)
	for mode in _all_mesh_cast_modes(view.object_node(desk_id)):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_int(ContactShadow.batch_count(view)).is_equal(3)


func test_passenger_views_toggle_shadows_and_contact_blobs_on_crossing() -> void:
	var grid := _enclosed_room_grid()
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(4, 6), 2)
	PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(3, 3), 0)
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(30, 40))
	var views := auto_free(PassengerViews.new()) as PassengerViews
	views.clock = _world.clock
	views.sim = _world.sim
	add_child(views)

	var pid := _world.sim.spawn_now(PassengerTestWorld.FLIGHT)
	_world.step()
	var p := _world.passenger(pid)
	var node := views.node_for(pid)
	assert_object(node).is_not_null()

	# Place passenger outdoors at (10, 4) -> Sun shadow ON, no contact blob.
	p.stage = Passenger.Stage.TO_CHECKIN
	p.at = Vector2i(10, 4)
	p.clear_path()
	views.snap()
	for mode in _all_mesh_cast_modes(node):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	assert_int(ContactShadow.batch_count(views)).is_equal(0)

	# Move passenger indoors to (4, 4) -> Sun shadow OFF, 1 circular contact blob.
	p.at = Vector2i(4, 4)
	views.snap()
	for mode in _all_mesh_cast_modes(node):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_int(ContactShadow.batch_count(views)).is_equal(1)

	# Seated passenger indoors keeps Sun shadow OFF and suppresses extra contact blob.
	node.set_meta(&"seated", true)
	views.draw()
	assert_int(ContactShadow.batch_count(views)).is_equal(0)

	# Standing again indoors restores the contact blob, then walking outdoors restores Sun shadow.
	node.set_meta(&"seated", false)
	views.draw()
	assert_int(ContactShadow.batch_count(views)).is_equal(1)
	p.at = Vector2i(11, 4)
	views.snap()
	for mode in _all_mesh_cast_modes(node):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	assert_int(ContactShadow.batch_count(views)).is_equal(0)


func test_staff_characters_toggle_sun_shadows_and_hide_blob_when_elevated_on_belt() -> void:
	var grid := _enclosed_room_grid()
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(4, 6), 2)
	var desk_id := PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(3, 3), 0)
	var belt_cell := Vector2i(4, 2)
	grid.apply(BuildEdit.place_object(&"baggage_belt", belt_cell, 0))
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(30, 40))
	_world.auto_staff = false

	var chars := auto_free(StaffCharacters.new()) as StaffCharacters
	chars.clock = _world.clock
	chars.staff = _world.staff
	add_child(chars)

	var sid := _world.staff.hire(StaffMember.Role.CHECKIN)
	var m := _world.staff.get_member(sid)
	m.station = desk_id
	m.at = _world.staff.spot_of(desk_id)
	m.clear_path()
	m.state = StaffMember.State.ON_DUTY
	_world.staff.rederive()
	chars.sync(true)
	chars.draw()

	var node := chars.node_for(sid)
	assert_object(node).is_not_null()
	for mode in _all_mesh_cast_modes(node):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_int(ContactShadow.batch_count(chars)).is_equal(1)

	# Stepping onto a baggage belt elevates the staff member -> contact blob hides (no float).
	m.at = belt_cell
	chars.sync(true)
	chars.draw()
	assert_int(ContactShadow.batch_count(chars)).is_equal(0)

	# Moving outdoors restores Sun shadow casting and keeps contact blob hidden.
	m.state = StaffMember.State.WALKING_OUT
	m.at = Vector2i(10, 4)
	chars.sync(true)
	chars.draw()
	for mode in _all_mesh_cast_modes(node):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	assert_int(ContactShadow.batch_count(chars)).is_equal(0)


func test_baggage_views_disable_sun_shadows_indoors_and_keep_apron_cart_shadows() -> void:
	var bag_world := BagTestWorld.make(self, 600)
	var desk := bag_world.line()
	# Enclose the check-in desk and belt inside walls so the belt is indoor.
	EnclosureKit.close_floor(bag_world.grid)
	var views := auto_free(BaggageViews.new()) as BaggageViews
	views.clock = bag_world.clock
	views.sim = bag_world.sim
	add_child(views)

	var bag := bag_world.sim.check_in(1, BagTestWorld.FLIGHT, desk)
	bag_world.step()
	views.draw()
	var bag_node := views.node_for(bag.id)
	assert_object(bag_node).is_not_null()
	for mode in _all_mesh_cast_modes(bag_node):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	# Elevated belt bags get no floating floor contact shadow.
	assert_int(ContactShadow.batch_count(views)).is_equal(0)

	# Remove walls to expose the bag outdoors -> Sun shadow casting returns.
	(
		assert_bool(
			bag_world.grid.apply(BuildEdit.remove_wall(Vector2i(1, 0), BuildGrid.Side.NORTH)).ok
		)
		. is_true()
	)
	(
		assert_bool(
			bag_world.grid.apply(BuildEdit.remove_wall(Vector2i(1, 1), BuildGrid.Side.NORTH)).ok
		)
		. is_true()
	)
	views.draw()
	for mode in _all_mesh_cast_modes(bag_node):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)


func test_shuttle_cart_toggles_sun_shadow_and_contact_blob_across_bay_door() -> void:
	var bag_world := BagTestWorld.make(self, 600)
	var desk := bag_world.line()
	var cart_id := bag_world.cart()
	EnclosureKit.close_floor(bag_world.grid)

	var mode := auto_free(BuildMode.new()) as BuildMode
	mode.starter_shell = false
	add_child(mode)
	mode.set_process(false)
	var build_view := mode.get_node("BuildView") as BuildView
	build_view.refresh(bag_world.grid)
	bag_world.sim.build_mode = mode

	var views := auto_free(BaggageViews.new()) as BaggageViews
	views.clock = bag_world.clock
	views.sim = bag_world.sim
	add_child(views)

	var parked_before := ContactShadow.batch_count(build_view)
	var bag := bag_world.sim.check_in(1, BagTestWorld.FLIGHT, desk)
	bag_world.run_to(bag.cutoff_tick)
	assert_int(bag_world.sim.shuttles().size()).is_equal(1)
	views.draw()
	# Parked cart hides so BuildView drops its contact shadow; indoor shuttle gets one.
	assert_bool(build_view.object_node(cart_id).visible).is_false()
	build_view._process(0.016)
	assert_int(ContactShadow.batch_count(build_view)).is_less(parked_before)

	var shuttle_node: Node3D = null
	for child in views.get_children():
		if child is Node3D and (child as Node3D).visible and child.name != "ContactShadows":
			if child.find_child("Cart_Bags_Mesh", true, false) != null:
				shuttle_node = child
				break
	assert_object(shuttle_node).is_not_null()
	for mode_val in _all_mesh_cast_modes(shuttle_node):
		assert_int(mode_val).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_int(ContactShadow.batch_count(views)).is_equal(1)

	# Advance until the shuttle exits through the bay door onto the outdoor apron.
	var saw_outdoor := false
	for _i in 200:
		bag_world.step()
		views.draw()
		var cell := bag_world.grid.world_to_cell(shuttle_node.position)
		if not bag_world.grid.is_indoor(cell):
			saw_outdoor = true
			for mode_val in _all_mesh_cast_modes(shuttle_node):
				assert_int(mode_val).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
			assert_int(ContactShadow.batch_count(views)).is_equal(0)
			break
	assert_bool(saw_outdoor).is_true()


static func _bag_blob_positions(owner: Node) -> Array[Vector3]:
	if ContactShadow.batch_count(owner) <= 0:
		return []
	return ContactShadow.last_circle_positions(ContactShadow.BAG_DIAMETER)


func test_pulled_checked_roller_contact_blob_threshold_and_elevated_exclusion() -> void:
	_world = PassengerTestWorld.reference_world(7)
	BagRoomKit.connect_reference_desk2(_world.grid)
	var bags := auto_free(BaggageSim.new()) as BaggageSim
	bags.bind(_world.clock, _world.flights, _world.grid, _world.sim)
	var views := auto_free(PassengerViews.new()) as PassengerViews
	views.clock = _world.clock
	views.sim = _world.sim
	add_child(views)
	RenderingServer.frame_pre_draw.disconnect(views.carry_on_props()._unposed)

	var pid := 0
	for _try in 40:
		if Bag.passenger_checks_bag(_world.sim._next_id):
			pid = _world.sim.spawn_now(PassengerTestWorld.FLIGHT, 0)
			break
		_world.sim._next_id += 1
	assert_int(pid).is_greater(0)
	var p := _world.passenger(pid)
	p.carry_on = 0

	var pulled_checked := false
	var floor_y := _world.grid.origin.y
	for _t in 260:
		_world.step()
		views.draw()
		views.carry_on_props()._unposed()
		views._on_frame_pre_draw()
		var bag_node := views.checked_bag_node_for(pid)
		if bag_node == null or not _world.grid.is_indoor(p.at):
			continue
		var bag_cell := _world.grid.world_to_cell(bag_node.position)
		if (
			_world.grid.is_indoor(bag_cell)
			and p.stage == Passenger.Stage.TO_CHECKIN
			and bag_node.position.y > floor_y + 0.15
		):
			assert_bool(bool(bag_node.get_meta(&"is_roller", false))).is_true()
			assert_float(bag_node.position.y).is_between(
				floor_y + 0.155, floor_y + ContactShadow.FLOOR_BAG_CUTOFF_M
			)
			for mode in _all_mesh_cast_modes(bag_node):
				assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
			assert_int(ContactShadow.batch_count(views)).is_equal(2)
			var bag_blobs := _bag_blob_positions(views)
			assert_int(bag_blobs.size()).is_equal(1)
			(
				assert_float(
					Vector2(bag_blobs[0].x, bag_blobs[0].z).distance_to(
						Vector2(bag_node.position.x, bag_node.position.z)
					)
				)
				. is_less(0.001)
			)
			pulled_checked = true
			break
	assert_bool(pulled_checked).is_true()

	# Once lifted during check-in handoff above FLOOR_BAG_CUTOFF_M, the contact blob hides.
	var lifted_excluded := false
	for _t in 260:
		_world.step()
		views.draw()
		views.carry_on_props()._unposed()
		views._on_frame_pre_draw()
		var bag_node := views.checked_bag_node_for(pid)
		if (
			bag_node != null
			and p.stage == Passenger.Stage.CHECKIN
			and bag_node.position.y > floor_y + ContactShadow.FLOOR_BAG_CUTOFF_M
		):
			assert_int(ContactShadow.batch_count(views)).is_equal(1)
			assert_int(_bag_blob_positions(views).size()).is_equal(0)
			lifted_excluded = true
			break
	assert_bool(lifted_excluded).is_true()

	# Direct boundary verification: 0.175 m (typical pulled min_y) included; 0.21 m excluded.
	var bag_node_b := views.checked_bag_node_for(pid)
	assert_object(bag_node_b).is_not_null()
	var p_pos := views.node_for(pid).position
	bag_node_b.position = Vector3(p_pos.x, floor_y + 0.175, p_pos.z)
	(
		ContactShadow
		. sync_passengers(
			_world.grid,
			views.get("_nodes"),
			views.get("_cur"),
			views.carry_on_props(),
			views.get("_checked_bags"),
			views.ghosts,
			views.get_node("ContactShadows") as MultiMeshInstance3D,
			true,
		)
	)
	assert_int(_bag_blob_positions(views).size()).is_equal(1)
	bag_node_b.position = Vector3(p_pos.x, floor_y + 0.21, p_pos.z)
	(
		ContactShadow
		. sync_passengers(
			_world.grid,
			views.get("_nodes"),
			views.get("_cur"),
			views.carry_on_props(),
			views.get("_checked_bags"),
			views.ghosts,
			views.get_node("ContactShadows") as MultiMeshInstance3D,
			true,
		)
	)
	assert_int(_bag_blob_positions(views).size()).is_equal(0)


func test_build_view_enclosure_flip_force_refreshes_dynamic_meshes_and_fast_track_badge() -> void:
	var grid := BuildGrid.new(Vector2i(17, 11))
	for y in range(1, 10):
		for x in range(1, 8):
			grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(1, 9), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(1, 1), 0)
	EnclosureKit.close_floor(grid)
	var lane_in := SecurityLaneBuilder.build(grid, Vector2i(4, 5), 0, SecurityLanes.RIGHT)
	var arch_in: int = lane_in[SecurityLanes.ARCH]

	# Separate outdoor paving patch holding a security lane whose dynamic meshes mount outdoors.
	for y in range(1, 10):
		for x in range(9, 16):
			grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	var lane_out := SecurityLaneBuilder.build(grid, Vector2i(11, 5), 0, SecurityLanes.RIGHT)
	var arch_out: int = lane_out[SecurityLanes.ARCH]
	var geom_out := SecurityLanes.geometry(Vector2i(11, 5), 0, SecurityLanes.RIGHT)
	var bin_out := PassengerTestWorld.place(
		grid, SecurityLanes.CONFISCATION_BIN, geom_out["confiscation_bin_cell"], 0
	)
	assert_bool(grid.set_object_fast_track(arch_out, true)).is_true()

	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(30, 40))
	var view := auto_free(BuildView.new()) as BuildView
	add_child(view)
	view.refresh(grid)

	var arch_in_node := view.object_node(arch_in)
	var arch_out_node := view.object_node(arch_out)
	var bin_out_node := view.object_node(bin_out)
	assert_bool(ContactShadow.is_node_indoor(arch_in_node)).is_true()
	assert_bool(ContactShadow.is_node_indoor(arch_out_node)).is_false()
	assert_object(arch_in_node.get_node_or_null("FastTrackBadge")).is_null()

	# FastTrackBadge added dynamically via sync_security (without refresh) turns off Sun shadows.
	assert_bool(grid.set_object_fast_track(arch_in, true)).is_true()
	view.sync_security(_world.sim, 0.0)
	var in_badge := arch_in_node.get_node_or_null("FastTrackBadge") as Node3D
	assert_object(in_badge).is_not_null()
	for mode in _all_mesh_cast_modes(in_badge):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# Mount Arch_Lamp and ContrabandProp while lane_out is still OUTDOOR (FastTrackBadge already
	# mounted after initial META_MESHES caching without refresh).
	_world.sim.security.bins.record(bin_out, 0)
	view.sync_security(_world.sim, 0.0)
	var out_badge := arch_out_node.get_node_or_null("FastTrackBadge") as Node3D
	assert_object(out_badge).is_not_null()
	assert_object(arch_out_node.find_child("Arch_Lamp", true, false)).is_not_null()
	assert_object(bin_out_node.find_child("ContrabandProp", true, false)).is_not_null()
	for mode in _all_mesh_cast_modes(arch_out_node):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	for mode in _all_mesh_cast_modes(bin_out_node):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)

	# Enclosing lane_out flips enc_dirty -> force_refresh=true re-collects dynamic meshes too.
	var before_blobs := ContactShadow.batch_count(view)
	EnclosureKit.close_floor(grid)
	assert_bool(grid.is_indoor(Vector2i(11, 5))).is_true()
	view.refresh(grid)
	assert_object(view.object_node(arch_out)).is_same(arch_out_node)
	assert_object(view.object_node(bin_out)).is_same(bin_out_node)
	for mode in _all_mesh_cast_modes(arch_out_node):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	for mode in _all_mesh_cast_modes(bin_out_node):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_int(ContactShadow.batch_count(view)).is_greater(before_blobs)

	# Re-opening a wall restores Sun shadows on every mesh including dynamic children.
	(
		assert_bool(grid.apply(BuildEdit.remove_wall(Vector2i(15, 5), BuildGrid.Side.EAST)).ok)
		. is_true()
	)
	view.refresh(grid)
	for mode in _all_mesh_cast_modes(arch_out_node):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	for mode in _all_mesh_cast_modes(bin_out_node):
		assert_int(mode).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	assert_int(ContactShadow.batch_count(view)).is_equal(before_blobs)


func test_passenger_views_syncs_pulled_bag_contact_blobs_after_unposed() -> void:
	_world = PassengerTestWorld.reference_world(13)
	BagRoomKit.connect_reference_desk2(_world.grid)
	var bags := auto_free(BaggageSim.new()) as BaggageSim
	bags.bind(_world.clock, _world.flights, _world.grid, _world.sim)
	var views := auto_free(PassengerViews.new()) as PassengerViews
	views.clock = _world.clock
	views.sim = _world.sim
	add_child(views)

	var props := views.carry_on_props()
	var unposed_idx := -1
	var shadow_idx := -1
	var conns := RenderingServer.frame_pre_draw.get_connections()
	for i in conns.size():
		var cb: Callable = conns[i]["callable"]
		if cb == Callable(props, "_unposed"):
			unposed_idx = i
		elif cb == Callable(views, "_on_frame_pre_draw"):
			shadow_idx = i
	assert_int(unposed_idx).is_greater_equal(0)
	assert_int(shadow_idx).is_greater(unposed_idx)

	RenderingServer.frame_pre_draw.disconnect(props._unposed)

	# 1) Carry-on pulled roller: draw() leaves Placing.HAND bags to _on_pose/_unposed();
	#    _on_frame_pre_draw() eliminates the 1-frame blob lag after _unposed().
	var probe := Passenger.new()
	probe.carry_on = 1
	var roller_pid := 0
	for _try in 80:
		var cand := _world.sim._next_id
		probe.id = cand
		if (
			not Bag.passenger_checks_bag(cand)
			and SecurityLooks.bag_kind(probe, 0) == SecurityLooks.Kind.ROLLER
		):
			roller_pid = _world.sim.spawn_now(PassengerTestWorld.FLIGHT, 0)
			break
		_world.sim._next_id += 1
	assert_int(roller_pid).is_greater(0)
	_world.passenger(roller_pid).carry_on = 1

	var carry_bag_node: Node3D = null
	for _t in 260:
		_world.step()
		views.draw()
		props._unposed()
		views._on_frame_pre_draw()
		var held: Dictionary = props._held.get(roller_pid, {})
		var bag_list: Array = held.get("bags", [])
		if not bag_list.is_empty():
			var bnode := (bag_list[0] as Dictionary).get("node") as Node3D
			if (
				bnode != null
				and _world.grid.is_indoor(_world.grid.world_to_cell(bnode.position))
				and bnode.position != Vector3.ZERO
			):
				carry_bag_node = bnode
				break
	assert_object(carry_bag_node).is_not_null()

	# Step forward so the passenger moves, then run draw() only (before _unposed()).
	var stale_pos := carry_bag_node.position
	for _s in 3:
		_world.step()
	views.draw()
	assert_float(carry_bag_node.position.distance_to(stale_pos)).is_less(0.001)
	var pre_blobs := _bag_blob_positions(views)
	assert_int(pre_blobs.size()).is_equal(1)
	(
		assert_float(
			Vector2(pre_blobs[0].x, pre_blobs[0].z).distance_to(Vector2(stale_pos.x, stale_pos.z))
		)
		. is_less(0.001)
	)

	# Now _unposed() moves the pulled roller to this frame's final world transform,
	# and _on_frame_pre_draw() updates the contact blob immediately with zero 1-frame lag.
	props._unposed()
	views._on_frame_pre_draw()
	var final_pos := carry_bag_node.position
	var delta_xz := Vector2(final_pos.x, final_pos.z).distance_to(Vector2(stale_pos.x, stale_pos.z))
	assert_float(delta_xz).is_greater(0.05)
	var post_blobs := _bag_blob_positions(views)
	assert_int(post_blobs.size()).is_equal(1)
	(
		assert_float(
			Vector2(post_blobs[0].x, post_blobs[0].z).distance_to(Vector2(final_pos.x, final_pos.z))
		)
		. is_less(0.001)
	)

	# 2) Checked pulled roller: if the skeleton hand moves between draw() and _unposed(),
	#    _on_frame_pre_draw() updates the checked-roller contact blob to the final transform.
	_world.passenger(roller_pid).stage = Passenger.Stage.MADE
	_world.step()
	var chk_pid := 0
	for _try in 40:
		if Bag.passenger_checks_bag(_world.sim._next_id):
			chk_pid = _world.sim.spawn_now(PassengerTestWorld.FLIGHT, 0)
			break
		_world.sim._next_id += 1
	assert_int(chk_pid).is_greater(0)
	_world.passenger(chk_pid).carry_on = 0

	var chk_bag: Node3D = null
	for _t in 260:
		_world.step()
		views.draw()
		props._unposed()
		views._on_frame_pre_draw()
		var bn := views.checked_bag_node_for(chk_pid)
		if (
			bn != null
			and _world.grid.is_indoor(_world.passenger(chk_pid).at)
			and _world.grid.is_indoor(_world.grid.world_to_cell(bn.position))
		):
			chk_bag = bn
			break
	assert_object(chk_bag).is_not_null()

	_world.step()
	views.draw()
	var pre_chk_pos := chk_bag.position
	var pax_body := views.node_for(chk_pid)
	var sk := pax_body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	pax_body.position += Vector3(0.35, 0.0, 0.0)
	pax_body.rotation.y += 0.8
	sk.notification(Skeleton3D.NOTIFICATION_UPDATE_SKELETON)
	props._unposed()
	views._on_frame_pre_draw()
	var post_chk_pos := chk_bag.position
	(
		assert_float(
			Vector2(post_chk_pos.x, post_chk_pos.z).distance_to(
				Vector2(pre_chk_pos.x, pre_chk_pos.z)
			)
		)
		. is_greater(0.01)
	)
	var chk_blobs := _bag_blob_positions(views)
	assert_int(chk_blobs.size()).is_equal(1)
	(
		assert_float(
			Vector2(chk_blobs[0].x, chk_blobs[0].z).distance_to(
				Vector2(post_chk_pos.x, post_chk_pos.z)
			)
		)
		. is_less(0.001)
	)
