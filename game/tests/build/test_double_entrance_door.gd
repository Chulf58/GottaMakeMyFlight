class_name TestDoubleEntranceDoor
extends GdUnitTestSuite
## Regression tests for the 2x1 Double Entrance Door (double_entrance_door):
## catalog & Building tab Tier-1 availability, PLAIN/GLASS exterior wall
## replacement, 2-cell enclosure/guarding/auto-facing, InteriorKit & cutaway,
## 2-cell midpoint geometry in DoorSteer/CorridorLane/EntranceLine/PullSide,
## and StarterShell spawning + passenger walk-through.

const SITE := preload("res://build/terminal_site.tres")
const SOUTH := BuildGrid.Side.SOUTH
const PLAIN := BuildGrid.WallKind.PLAIN
const GLASS := BuildGrid.WallKind.GLASS


func _enclosed_mode() -> Dictionary:
	var port := SubViewport.new()
	port.size = Vector2i(1280, 720)
	add_child(port)
	var finances := Finances.new()
	finances.wallet.credit(100000, Wallet.Category.FEES)
	port.add_child(finances)
	var mode := BuildMode.new()
	mode.grid_size = Vector2i(16, 16)
	mode.initial_tool = BuildMode.Tool.NONE
	mode.finances = finances
	port.add_child(mode)
	mode.set_process(false)
	var edits: Array[BuildEdit] = []
	for y in range(4, 12):
		for x in range(4, 12):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	mode.grid.apply_batch(edits)
	EnclosureKit.close_floor(mode.grid)
	return {"port": port, "mode": mode}


func test_catalog_price_tier1_and_building_tab_card() -> void:
	var def := BuildCatalog.get_def(BuildCatalog.DOUBLE_ENTRANCE_ID)
	assert_object(def).is_not_null()
	assert_that(def.size).is_equal(Vector2i(2, 1))
	assert_float(def.height).is_equal_approx(2.5, 0.001)
	assert_bool(def.walk_through).is_true()
	assert_bool(def.has_interaction).is_true()
	assert_bool(BuildCatalog.is_door(BuildCatalog.DOUBLE_ENTRANCE_ID)).is_true()
	assert_bool(BuildCatalog.is_entrance_door(BuildCatalog.DOUBLE_ENTRANCE_ID)).is_true()
	assert_bool(BuildCatalog.is_passenger_door(BuildCatalog.DOUBLE_ENTRANCE_ID)).is_true()
	assert_bool(BuildCatalog.is_any_door(BuildCatalog.DOUBLE_ENTRANCE_ID)).is_true()
	assert_bool(BuildCatalog.closes_enclosure(BuildCatalog.DOUBLE_ENTRANCE_ID)).is_true()
	assert_int(BuildCatalog.object_price(BuildCatalog.DOUBLE_ENTRANCE_ID)).is_equal(500)
	assert_int(BuildUnlocks.tier_of(BuildMode.Tool.DOUBLE_ENTRANCE)).is_equal(1)

	var building_idx := BuildMenuCatalog.category_index("building")
	var tools: Array = BuildMenuCatalog.CATEGORIES[building_idx]["tools"]
	var entrance_pos := tools.find(BuildMode.Tool.ENTRANCE)
	var double_pos := tools.find(BuildMode.Tool.DOUBLE_ENTRANCE)
	assert_int(entrance_pos).is_greater_equal(0)
	assert_int(double_pos).is_equal(entrance_pos + 1)

	var entry := BuildMenuCatalog.item(BuildMode.Tool.DOUBLE_ENTRANCE)
	assert_str(str(entry[0])).is_equal("Double entrance")
	assert_str(BuildMenuCatalog.size_text(BuildMode.Tool.DOUBLE_ENTRANCE)).is_equal("2x1")
	var thumb_path := BuildMenuCatalog.THUMBNAIL_DIR % str(entry[1])
	assert_bool(FileAccess.file_exists(thumb_path)).is_true()
	assert_int(ItemInfo.of(BuildMode.Tool.DOUBLE_ENTRANCE).size()).is_equal(3)


func test_places_on_plain_and_glass_walls_closes_enclosure_and_auto_faces() -> void:
	var ctx := _enclosed_mode()
	var port: SubViewport = ctx["port"]
	var mode: BuildMode = ctx["mode"]

	# Place on PLAIN south exterior wall using wall-line click & auto-facing.
	var anchor := Vector2i(8, 11)
	var click_mid := mode.grid.cell_to_world(anchor) + Vector3(-0.5, 0.0, 0.52)
	mode.set_tool(BuildMode.Tool.DOUBLE_ENTRANCE)
	var turned := DoorPlacement.auto_facing(
		mode.grid, BuildCatalog.DOUBLE_ENTRANCE_ID, click_mid, 0
	)
	assert_int(turned).is_equal(2)
	var plain_res := mode.apply_at(click_mid)
	assert_bool(plain_res.ok).override_failure_message(plain_res.reason_text()).is_true()
	assert_int(mode.grid.wall_kind(Vector2i(8, 11), SOUTH)).is_equal(BuildGrid.WallKind.NONE)
	assert_int(mode.grid.wall_kind(Vector2i(7, 11), SOUTH)).is_equal(BuildGrid.WallKind.NONE)
	assert_bool(mode.grid.is_indoor(Vector2i(8, 11))).is_true()
	assert_bool(mode.grid.is_indoor(Vector2i(7, 11))).is_true()
	assert_array(EnclosureGaps.gap_edges(mode.grid)).is_empty()
	assert_int(DoorPlacement.ways_out(mode.grid).size()).is_equal(2)
	assert_bool(DoorPlacement.beyond_a_door(mode.grid, Vector2i(8, 12))).is_true()
	assert_bool(DoorPlacement.beyond_a_door(mode.grid, Vector2i(7, 12))).is_true()
	assert_bool(DoorPlacement.on_a_way_out(mode.grid, Vector2i(8, 11), SOUTH)).is_true()
	assert_bool(DoorPlacement.on_a_way_out(mode.grid, Vector2i(7, 11), SOUTH)).is_true()

	# Both cells route along door axis and block sideways crossing.
	assert_bool(mode.grid.can_route(Vector2i(8, 10), Vector2i(8, 11))).is_true()
	assert_bool(mode.grid.can_route(Vector2i(7, 10), Vector2i(7, 11))).is_true()
	assert_bool(mode.grid.can_route(Vector2i(7, 11), Vector2i(8, 11))).is_false()

	# Undo restores both plain walls.
	assert_bool(mode.undo().ok).is_true()
	assert_int(mode.grid.wall_kind(Vector2i(8, 11), SOUTH)).is_equal(PLAIN)
	assert_int(mode.grid.wall_kind(Vector2i(7, 11), SOUTH)).is_equal(PLAIN)

	# Convert south walls to GLASS and place double_entrance_door over them.
	mode.grid.apply(BuildEdit.place_wall(Vector2i(8, 11), SOUTH, GLASS))
	mode.grid.apply(BuildEdit.place_wall(Vector2i(7, 11), SOUTH, GLASS))
	var glass_res := mode.apply_at(click_mid)
	assert_bool(glass_res.ok).override_failure_message(glass_res.reason_text()).is_true()
	assert_int(mode.grid.wall_kind(Vector2i(8, 11), SOUTH)).is_equal(BuildGrid.WallKind.NONE)
	assert_int(mode.grid.wall_kind(Vector2i(7, 11), SOUTH)).is_equal(BuildGrid.WallKind.NONE)

	# Blocking the second cell's front spot (7, 10) refuses another double_entrance_door.
	mode.grid.apply(BuildEdit.place_object(&"trash_can", Vector2i(5, 10), 0))
	var blocked := DoorPlacement.check(
		mode.grid, BuildEdit.place_object(BuildCatalog.DOUBLE_ENTRANCE_ID, Vector2i(6, 11), 2)
	)
	assert_bool(blocked.ok).is_false()
	assert_int(blocked.reason).is_equal(BuildResult.Reason.DOOR_FRONT_BLOCKED)
	assert_str(blocked.detail).is_equal("bin")

	port.free()


func test_interior_kit_spawn_cutaway_and_midpoint_geometry() -> void:
	var ctx := _enclosed_mode()
	var port: SubViewport = ctx["port"]
	var mode: BuildMode = ctx["mode"]
	var anchor := Vector2i(8, 11)
	var click_mid := mode.grid.cell_to_world(anchor) + Vector3(-0.5, 0.0, 0.52)
	mode.set_tool(BuildMode.Tool.DOUBLE_ENTRANCE)
	var placed := mode.apply_at(click_mid)
	assert_bool(placed.ok).is_true()

	assert_str(InteriorKit.object_piece(BuildCatalog.DOUBLE_ENTRANCE_ID)).is_equal(
		"double_entrance_door"
	)
	assert_vector(InteriorKit.object_offset(BuildCatalog.DOUBLE_ENTRANCE_ID)).is_equal(
		Vector3(0.0, 0.0, -0.5)
	)
	var view := mode.get_node("BuildView") as BuildView
	var node := view.object_node(placed.object_id)
	assert_object(node).is_not_null()
	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	assert_int(meshes.size()).is_equal(InteriorKit.meshes("double_entrance_door").size())
	for mi in meshes:
		assert_bool((mi as MeshInstance3D).mesh is BoxMesh).is_false()

	# Cutaway from south drops double_entrance_door and draws DOUBLE_DOOR_KERB.
	view.update_cutaway(Vector3(0.0, 0.6, 0.8))
	assert_bool(node.visible).is_false()
	assert_int(view.piece_counts().get(InteriorKit.DOUBLE_DOOR_KERB, 0)).is_equal(1)
	view.update_cutaway(Vector3(0.0, 0.6, -0.8))
	assert_bool(node.visible).is_true()
	assert_int(view.piece_counts().get(InteriorKit.DOUBLE_DOOR_KERB, 0)).is_equal(0)

	# True 2-cell doorway midpoint (x = 8.0, not anchor center x = 8.5) across pipeline.
	var expected_mid := (
		(mode.grid.cell_to_world(Vector2i(8, 11)) + mode.grid.cell_to_world(Vector2i(7, 11))) * 0.5
		+ Vector3(0.0, 0.0, 0.5)
	)
	var landside_pts := LandsidePlacement.landside_doors(mode.grid)
	assert_int(landside_pts.size()).is_equal(1)
	assert_vector(landside_pts[0]).is_equal_approx(expected_mid, Vector3.ONE * 0.001)

	var near := DoorSteer.doors_near(mode.grid, expected_mid)
	assert_int(near.size()).is_equal(1)
	assert_float(near[0][2]).is_equal_approx(0.0, 0.001)
	assert_float(near[0][3]).is_equal_approx(0.0, 0.001)
	# Lateral pass-through stays full across both cells of the 1.70 m opening.
	var steer_mid := DoorSteer.offset_at(mode.grid, expected_mid, Vector2(0.0, -1.0), 1.0)
	var steer_side := DoorSteer.offset_at(
		mode.grid, expected_mid + Vector3(0.65, 0.0, 0.0), Vector2(0.0, -1.0), 1.0
	)
	assert_float(steer_mid.length()).is_equal_approx(DoorSteer.SIDE_M, 0.001)
	assert_float(steer_side.length()).is_equal_approx(DoorSteer.SIDE_M, 0.001)

	var local_mid := Vector2(
		expected_mid.x - mode.grid.origin.x, expected_mid.z - mode.grid.origin.z
	)
	assert_float(CorridorLane._door_weight(mode.grid, local_mid)).is_equal_approx(
		CorridorLane.DOOR_MIN_WEIGHT, 0.001
	)

	var leaves := PullSide.door_leaves(mode.grid, placed.object_id)
	assert_int(leaves.size()).is_greater_equal(2)
	var leaf_xs: Array[float] = []
	for leaf_box: Array in leaves:
		leaf_xs.append(absf((leaf_box[0] as Vector3).x - expected_mid.x))
	assert_float(leaf_xs.max()).is_greater(0.95)

	port.free()


func test_starter_shell_spawns_double_entrance_and_passenger_walks_through() -> void:
	PassengerTestWorld.tracker = self
	var grid := BuildGrid.new(SITE.grid_size, SITE.grid_origin)
	assert_bool(StarterShell.place(grid, SITE.starter_offset)).is_true()
	assert_bool(ReferenceTerminal.fill_interior(grid, SITE.starter_offset).ok).is_true()
	var ids := ReferenceTerminal.object_ids(grid)
	assert_int((ids["entrances"] as Array).size()).is_equal(1)
	var entrance_id: int = ids["entrances"][0]
	assert_str(String(grid.get_object(entrance_id)["def"])).is_equal(
		String(BuildCatalog.DOUBLE_ENTRANCE_ID)
	)

	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	world.sim.site = SITE
	assert_array(world.sim.layout.passenger_entrances).contains_exactly([entrance_id])
	assert_bool(RepairPlan.has_working_path(grid, world.sim.layout)).is_true()

	var walk_in := OutsideWalks.arrival(world.sim, entrance_id)
	var expected_mid := world.sim.layout.door_center(grid, entrance_id)
	assert_vector(walk_in[-1]).is_equal_approx(expected_mid, Vector3.ONE * 0.001)
	world.sim.entrance.derive(world.sim)
	var door_out := world.sim.layout.door_outward(grid, entrance_id)
	assert_vector(world.sim.entrance._door).is_equal_approx(expected_mid, Vector3.ONE * 0.001)
	assert_vector(world.sim.entrance._edge).is_equal_approx(
		expected_mid + Vector3(door_out.x, 0.0, door_out.y) * 0.5, Vector3.ONE * 0.001
	)
	assert_int(world.sim.entrance.capacity()).is_greater(0)
	var place0_cell := grid.world_to_cell(world.sim.entrance.places[0])
	var door_xs: Array[int] = []
	for dc in world.sim.layout.door_cells(grid, entrance_id):
		door_xs.append(dc.x)
	assert_bool(door_xs.has(place0_cell.x)).is_false()

	var p := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	assert_int(p.apron_total_mm()).is_greater(0)
	world.run_to(FlightSim.schedule_starts(0)[FlightSim.State.DOORS_CLOSED])
	assert_int(p.stage).is_equal(Passenger.Stage.MADE)
	assert_int(world.sim.made_count()).is_equal(1)

	world.free_all()
	PassengerTestWorld.tracker = null


func test_second_front_cell_is_reserved_both_ways() -> void:
	var ctx := _enclosed_mode()
	var port: SubViewport = ctx["port"]
	var grid: BuildGrid = ctx["mode"].grid

	var door_edit := BuildEdit.place_object(BuildCatalog.DOUBLE_ENTRANCE_ID, Vector2i(8, 11), 2)
	var door := grid.apply_sequence(DoorPlacement.edits_for(grid, door_edit), Callable())
	assert_bool(door.ok).override_failure_message(door.reason_text()).is_true()

	# Both front cells (8, 10) and (7, 10) are reserved: overlapping object & floor removal fail.
	var on_second_front := grid.apply(BuildEdit.place_object(&"trash_can", Vector2i(7, 10), 0))
	assert_bool(on_second_front.ok).is_false()
	assert_int(on_second_front.reason).is_equal(BuildResult.Reason.INTERACTION_RESERVED)

	var remove_second_floor := grid.validate(BuildEdit.remove_floor(Vector2i(7, 10)))
	assert_bool(remove_second_floor.ok).is_false()

	# Removing the door clears reservation on cell 1's front cell too.
	var door_id: int = grid.object_at(Vector2i(8, 11))
	assert_bool(grid.apply(BuildEdit.remove_object(door_id)).ok).is_true()
	assert_bool(grid.apply(BuildEdit.place_object(&"trash_can", Vector2i(7, 10), 0)).ok).is_true()

	# Reserving cell 1's front cell (7, 10) via another object blocks double_entrance_door.
	var ctx2 := _enclosed_mode()
	var port2: SubViewport = ctx2["port"]
	var grid2: BuildGrid = ctx2["mode"].grid
	var sink := grid2.apply(BuildEdit.place_object(&"toilet_sink", Vector2i(7, 9), 0))
	assert_bool(sink.ok).override_failure_message(sink.reason_text()).is_true()
	var blocked_door := DoorPlacement.check(
		grid2, BuildEdit.place_object(BuildCatalog.DOUBLE_ENTRANCE_ID, Vector2i(8, 11), 2)
	)
	assert_bool(blocked_door.ok).is_false()
	assert_int(blocked_door.reason).is_equal(BuildResult.Reason.INTERACTION_RESERVED)

	port2.free()
	port.free()


func test_blocked_anchor_flank_and_outside_cell_route_via_cell_one() -> void:
	PassengerTestWorld.tracker = self
	var site := SITE.duplicate() as SiteDefinition
	site.obstacles = SITE.obstacles.duplicate()
	var grid := BuildGrid.new(site.grid_size, site.grid_origin)
	assert_bool(StarterShell.place(grid, site.starter_offset)).is_true()
	assert_bool(ReferenceTerminal.fill_interior(grid, site.starter_offset).ok).is_true()
	var ids := ReferenceTerminal.object_ids(grid)
	var entrance_id: int = ids["entrances"][0]
	var door_rec := grid.get_object(entrance_id)
	var def := BuildCatalog.get_def(BuildCatalog.DOUBLE_ENTRANCE_ID)
	var cells := def.footprint(door_rec["anchor"], door_rec["facing"])
	assert_int(cells.size()).is_equal(2)
	var out := DoorPlacement.back_step(door_rec["facing"])
	var flank0: Vector2i = cells[0] - cells[1]

	# Unobstructed baseline on SITE (road depth allows 7 places along the wall).
	var base_world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	base_world.sim.site = site
	base_world.sim.entrance.derive(base_world.sim)
	var base_cap := base_world.sim.entrance.capacity()
	assert_int(base_cap).is_greater(0)
	base_world.free_all()

	# Case 1: block only the anchor's outer flank while outside_routes still starts at cells[0].
	site.obstacles.append(cells[0] + out * EntranceLine.START_STEPS + flank0)
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	world.sim.site = site
	assert_that(world.sim.layout.outside_routes[entrance_id][0]).is_equal(cells[0])
	world.sim.entrance.derive(world.sim)
	assert_int(world.sim.entrance.capacity()).is_equal(base_cap)
	assert_vector(world.sim.entrance._axis_origin).is_equal(grid.cell_to_world(cells[1]))
	for pt in world.sim.entrance.places:
		assert_bool(world.sim.entrance._in_column(pt)).is_true()
		assert_int(grid.world_to_cell(pt).x).is_equal(cells[1].x - flank0.x)
	world.free_all()

	# Case 2: also block the cell directly outside cell 0 so routing & walk use cell 1.
	site.obstacles.append(cells[0] + out)
	var grid2 := BuildGrid.new(site.grid_size, site.grid_origin)
	assert_bool(StarterShell.place(grid2, site.starter_offset)).is_true()
	assert_bool(ReferenceTerminal.fill_interior(grid2, site.starter_offset).ok).is_true()
	var world2 := PassengerTestWorld.make(grid2, FlightSim.schedule_starts(0))
	world2.sim.site = site
	assert_array(world2.sim.layout.passenger_entrances).contains_exactly([entrance_id])
	assert_bool(world2.sim.layout.outside_routes.has(entrance_id)).is_true()
	assert_that(world2.sim.layout.outside_routes[entrance_id][0]).is_equal(cells[1])
	assert_bool(RepairPlan.has_working_path(grid2, world2.sim.layout)).is_true()

	world2.sim.entrance.derive(world2.sim)
	assert_int(world2.sim.entrance.capacity()).is_equal(base_cap)
	assert_vector(world2.sim.entrance._axis_origin).is_equal(grid2.cell_to_world(cells[1]))
	world2.sim._ensure_door_cache()
	assert_bool(world2.sim._door_cell_set.has(cells[0])).is_true()
	assert_bool(world2.sim._door_cell_set.has(cells[1])).is_true()

	var p := world2.passenger(world2.sim.spawn_now(PassengerTestWorld.FLIGHT))
	assert_int(p.apron_total_mm()).is_greater(0)
	world2.run_to(FlightSim.schedule_starts(0)[FlightSim.State.DOORS_CLOSED])
	assert_int(p.stage).is_equal(Passenger.Stage.MADE)

	world2.free_all()

	# Case 3: deeper site allows a full 16-place waiting column beside cell 1.
	var deep := SITE.duplicate() as SiteDefinition
	deep.grid_size = Vector2i(SITE.grid_size.x, SITE.grid_size.y + 12)
	deep.obstacles = [cells[0] + out * EntranceLine.START_STEPS + flank0]
	var grid3 := BuildGrid.new(deep.grid_size, deep.grid_origin)
	assert_bool(StarterShell.place(grid3, deep.starter_offset)).is_true()
	assert_bool(ReferenceTerminal.fill_interior(grid3, deep.starter_offset).ok).is_true()
	var world3 := PassengerTestWorld.make(grid3, FlightSim.schedule_starts(0))
	world3.sim.site = deep
	world3.sim.entrance.derive(world3.sim)
	assert_int(world3.sim.entrance.capacity()).is_equal(EntranceLine.MAX_PLACES)
	assert_vector(world3.sim.entrance._axis_origin).is_equal(grid3.cell_to_world(cells[1]))
	world3.free_all()
	PassengerTestWorld.tracker = null


func test_deskless_starter_shell_entry_cell_and_entrance_line_derive() -> void:
	PassengerTestWorld.tracker = self
	var grid := BuildGrid.new(SITE.grid_size, SITE.grid_origin)
	assert_bool(StarterShell.place(grid, SITE.starter_offset)).is_true()
	var ids := ReferenceTerminal.object_ids(grid)
	assert_int((ids["entrances"] as Array).size()).is_equal(1)
	var entrance_id: int = ids["entrances"][0]
	var door_rec := grid.get_object(entrance_id)
	var def := BuildCatalog.get_def(BuildCatalog.DOUBLE_ENTRANCE_ID)
	var cells := def.footprint(door_rec["anchor"], door_rec["facing"])
	assert_int(cells.size()).is_equal(2)

	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	world.sim.site = SITE
	assert_array(world.sim.layout.desks).is_empty()
	assert_array(world.sim.layout.passenger_entrances).contains_exactly([entrance_id])

	var entry := world.sim.layout.entry_cell(grid, entrance_id)
	assert_that(entry).is_equal(cells[0])
	world.sim.entrance.derive(world.sim)
	assert_that(world.sim.entrance._door_cell).is_equal(cells[0])
	assert_int(world.sim.entrance.capacity()).is_greater(0)

	# Both front interaction cells are reserved against hold/line placement in RepairPlan.
	var out := DoorPlacement.back_step(door_rec["facing"])
	var plan := RepairPlan.new()
	plan._grid = grid
	plan._layout.rebuild(grid)
	plan._refresh_sets(RepairPlan.Leg.DESK)
	for dc in cells:
		assert_bool(plan._reserved.has(dc - out)).is_true()

	world.free_all()
	PassengerTestWorld.tracker = null
