class_name TestLandsideStreetOverhaul
extends GdUnitTestSuite
## Contracts for the tiled highway horizon, dedicated starter bus stop, south
## verge/woodland framing, and SE Toon City backdrop mounted by LandsidePlaces.

const STARTER := preload("res://landside/starter_landside.tres")
const ROAD_EXT_SCENE := preload("res://assets/landside/landside_road_ext.glb")
const CAR_HALF_WIDTH := 1.05
const TERMINAL_CLEAR_Z := -59.5
const CROSSWALK_XS := [-35.5, -2.0, 25.0]
const SE_BUILDING_KINDS := [
	"brownstone_1a",
	"brownstone_2a",
	"building_4a",
	"building_10a",
	"building_17a",
	"skyscraper_1a",
	"skyscraper_2a",
]
const SE_CAR_KINDS := [
	"car_3b",
	"car_6e",
	"car_7d",
	"car_14d",
	"tp_suv_01a",
	"tp_suv_01b",
	"tp_suv_01c",
	"tp_taxi_01a",
	"tp_taxi_01b",
	"tp_taxi_01c",
	"tp_van_01a",
	"tp_van_01b",
	"tp_van_01c",
]
const SE_FURNITURE_KINDS := [
	"lamp_ped",
	"lamp_hwy",
	"bench",
	"trash",
	"tc_umbrella_1a",
	"tc_umbrella_2a",
	"tc_bicycle_stand_1a",
	"tc_hydrant_1a",
	"plant_pot_1a",
	"plant_pot_2a",
	"metal_fence",
	"billboard_small",
	"billboard_large",
	"signpost",
	"tree_4a",
	"tree_5a",
	"tree_5d",
	"tree_1c",
	"bush_1b",
	"bush_2b",
]


func test_vehicle_endpoints_sit_inside_tiled_highway_extensions() -> void:
	var min_clear := LandsideStreetDressing.VEHICLE_HALF_LENGTH
	var end_x := LandsideStreetDressing.EXT_END_X
	var east_in := STARTER.road_in[0]
	var west_out := STARTER.road_out[STARTER.road_out.size() - 1]

	assert_int(LandsideStreetDressing.ROAD_EXT_SEGMENTS).is_equal(5)
	assert_float(end_x).is_equal_approx(608.0, 0.01)
	assert_float(east_in.x).is_greater_equal(150.0)
	assert_float(east_in.x + min_clear).is_less_equal(end_x)
	assert_float(absf(east_in.z - LandsideStreetDressing.ROAD_CENTER_Z) + CAR_HALF_WIDTH).is_less(
		LandsideStreetDressing.ROAD_HALF_WIDTH
	)

	assert_float(west_out.x).is_less_equal(-150.0)
	assert_float(west_out.x - min_clear).is_greater_equal(-end_x)
	assert_float(absf(west_out.z - LandsideStreetDressing.ROAD_CENTER_Z) + CAR_HALF_WIDTH).is_less(
		LandsideStreetDressing.ROAD_HALF_WIDTH
	)

	for i in STARTER.lots.size():
		var lot_end := STARTER.lots[i].exit[STARTER.lots[i].exit.size() - 1]
		assert_float(lot_end.x).override_failure_message("lot %d exit" % i).is_greater_equal(150.0)
		assert_float(lot_end.x + min_clear).is_less_equal(end_x)
		(
			assert_float(absf(lot_end.z - LandsideStreetDressing.ROAD_CENTER_Z) + CAR_HALF_WIDTH)
			. is_less(LandsideStreetDressing.ROAD_HALF_WIDTH)
		)

	var east_segs := 0
	var west_segs := 0
	for spec in LandsideStreetDressing.road_specs():
		assert_str(spec["kind"] as String).is_not_equal("portal")
		var n: String = spec["name"]
		if n.begins_with("RoadExtEast_"):
			east_segs += 1
		elif n.begins_with("RoadExtWest_"):
			west_segs += 1
	assert_int(east_segs).is_equal(5)
	assert_int(west_segs).is_equal(5)


func test_road_extension_and_bus_stop_assets_have_valid_meshes() -> void:
	var road_ext := auto_free(ROAD_EXT_SCENE.instantiate()) as Node3D
	var road_mesh := road_ext.find_child("Road_Ext", true, false) as MeshInstance3D
	var dashes_mesh := road_ext.find_child("Road_Ext_Dashes", true, false) as MeshInstance3D
	assert_object(road_mesh).is_not_null()
	assert_object(dashes_mesh).is_not_null()
	var aabb := road_mesh.get_aabb()
	assert_float(aabb.size.x).is_equal_approx(113.0, 0.05)
	assert_float(aabb.size.z).is_equal_approx(12.0, 0.05)

	var bay := auto_free(LandsidePlaces.BUS_BAY.instantiate()) as Node3D
	var bay_bounds := _world_mesh_bounds(bay)
	assert_bool(bay_bounds.has("size")).is_true()
	assert_float((bay_bounds["size"] as Vector3).x).is_equal_approx(16.0, 0.05)
	assert_float((bay_bounds["size"] as Vector3).z).is_equal_approx(3.0, 0.05)

	var shelter := auto_free(LandsidePlaces.BUS_SHELTER.instantiate()) as Node3D
	var shelter_bounds := _world_mesh_bounds(shelter)
	assert_float((shelter_bounds["min"] as Vector3).y).is_equal_approx(0.0, 0.01)
	assert_float((shelter_bounds["size"] as Vector3).z).is_less_equal(0.85)


func test_starter_bus_stop_mounts_clear_of_terminal_and_sidewalk() -> void:
	var sim: LandsideSim = auto_free(LandsideSim.new())
	sim.use_definition(STARTER)
	sim.wallet = Wallet.new()
	var places := auto_free(LandsidePlaces.new()) as LandsidePlaces
	places.landside = sim
	add_child(places)
	places.refresh()

	var bay := places.bus_stop_bay()
	var shelter := places.bus_stop_shelter()
	assert_object(bay).is_not_null()
	assert_object(shelter).is_not_null()
	assert_vector(bay.position).is_equal_approx(STARTER.bus_stop.centre, Vector3(0.01, 0.01, 0.01))

	var bay_bounds := _world_mesh_bounds(bay)
	var b_min: Vector3 = bay_bounds["min"]
	var b_max: Vector3 = bay_bounds["max"]
	assert_float(b_min.x).is_equal_approx(-36.0, 0.05)
	assert_float(b_max.x).is_equal_approx(-20.0, 0.05)
	assert_float(b_min.z).is_equal_approx(-58.7, 0.01)
	assert_float(b_max.z).is_equal_approx(-55.7, 0.01)

	var curb_bay0 := places.starter_bay(0)
	assert_object(curb_bay0).is_not_null()
	var curb_bounds := _world_mesh_bounds(curb_bay0)
	var c_min: Vector3 = curb_bounds["min"]
	var c_max: Vector3 = curb_bounds["max"]
	assert_float(b_max.x - b_min.x).is_equal_approx(c_max.x - c_min.x, 0.01)
	assert_float(b_min.z).is_equal_approx(c_min.z, 0.01)
	assert_float(b_max.z).is_equal_approx(c_max.z, 0.01)
	assert_float(b_max.x).is_equal_approx(c_min.x, 0.01)

	var shelter_bounds := _world_mesh_bounds(shelter)
	var s_min: Vector3 = shelter_bounds["min"]
	var s_max: Vector3 = shelter_bounds["max"]
	assert_float(s_min.z).is_greater(TERMINAL_CLEAR_Z)
	assert_float(s_min.z).is_greater(PassengerArrivals.SIDEWALK_Z)
	assert_float(s_max.z).is_less_equal(-58.5)
	assert_float(s_min.y).is_greater_equal(0.19)

	var get_out := STARTER.bus_stop.get_out[0]
	assert_bool(get_out.x > s_max.x or get_out.x < s_min.x).is_true()
	assert_float(get_out.z).is_greater(TERMINAL_CLEAR_Z)
	assert_float(get_out.z).is_greater(PassengerArrivals.SIDEWALK_Z)
	for row_offsets in [
		[PassengerArrivals.BUS_WAIT_ROW0_OFFSETS, PassengerArrivals.BUS_WAIT_ROW0_Z],
		[PassengerArrivals.BUS_WAIT_ROW1_OFFSETS, PassengerArrivals.BUS_WAIT_ROW1_Z],
	]:
		var z_wait: float = row_offsets[1]
		assert_float(z_wait).is_greater(TERMINAL_CLEAR_Z)
		assert_float(z_wait).is_greater(PassengerArrivals.SIDEWALK_Z)
		for off: float in row_offsets[0]:
			var wx: float = get_out.x + off
			assert_bool(wx > s_max.x or wx < s_min.x).is_true()


func test_landside_places_mounts_dressing_clear_of_protected_footprints() -> void:
	var sim: LandsideSim = auto_free(LandsideSim.new())
	sim.use_definition(STARTER)
	sim.wallet = Wallet.new()
	var places := auto_free(LandsidePlaces.new()) as LandsidePlaces
	places.landside = sim
	add_child(places)
	places.refresh()

	var dressing := places.street_dressing()
	assert_object(dressing).is_not_null()
	assert_bool(dressing.is_inside_tree()).is_true()
	assert_array(dressing.find_children("TunnelPortal*", "", true, false)).is_empty()
	for seg in 5:
		assert_object(dressing.find_child("RoadExtEast_%d" % seg, true, false)).is_not_null()
		assert_object(dressing.find_child("RoadExtWest_%d" % seg, true, false)).is_not_null()

	var woodland := LandsideStreetDressing.woodland_multimesh_specs()
	assert_int(woodland.size()).is_greater(60)
	var bad: Array[String] = []
	for w in woodland:
		var wp: Vector3 = w["pos"]
		if absf(wp.x) < 258.0 or absf(wp.x) > 590.0:
			bad.append("woodland out of corridor x=%.1f" % wp.x)
		if wp.z > -56.4 and wp.z < -35.8:
			bad.append("woodland too close to road at (%.1f, %.1f)" % [wp.x, wp.z])
		if wp.x > 140.0 and wp.x < 465.0 and wp.z > -10.5 and wp.z < 215.0:
			bad.append("woodland inside SE urban zone at (%.1f, %.1f)" % [wp.x, wp.z])

	var specs := LandsideStreetDressing.prop_specs()
	assert_int(specs.size()).is_greater(120)

	var berths := _all_berth_xs()
	var se_buildings := 0
	var se_cars := 0
	var se_tp_cars := 0
	var se_tinted_glass_surfaces := 0
	var se_furniture := 0
	var has_sky1 := false
	var has_sky2 := false
	var raw_glass := load(PlaneView.GLASS_MATERIAL_PATH)
	for i in specs.size():
		var s: Dictionary = specs[i]
		var name_s: String = s["name"]
		var kind_s: String = s["kind"]
		var pos: Vector3 = s["pos"]
		var half_p: Vector2 = s["half"]
		var prop_node := dressing.find_child(name_s, true, false)
		assert_object(prop_node).is_not_null()

		# 1. Terminal buildable zone & SIDEWALK_Z kept clear.
		if pos.z - half_p.y <= TERMINAL_CLEAR_Z:
			bad.append(
				"%s touches z<=%.1f (min_z=%.2f)" % [name_s, TERMINAL_CLEAR_Z, pos.z - half_p.y]
			)
		if absf(pos.z - PassengerArrivals.SIDEWALK_Z) < half_p.y + 0.05:
			bad.append("%s overlaps SIDEWALK_Z" % name_s)

		# 2. Forecourt curb bays, starter bus stop, & crosswalks kept clear.
		if pos.z < -52.0 and absf(pos.x) <= 43.0:
			for bx in berths:
				if absf(pos.x - bx) < 1.8:
					bad.append("%s blocks berth x=%.2f" % [name_s, bx])
			for cx in CROSSWALK_XS:
				if absf(pos.x - cx) < 1.2 + half_p.x * 0.5:
					bad.append("%s blocks crosswalk x=%.1f" % [name_s, cx])
			if _in_rect(pos, half_p, -36.0, -20.0, -58.7, -55.7):
				bad.append("%s enters starter bus bay" % name_s)
			if _in_rect(pos, half_p, -30.0, -24.7, -59.48, -58.6):
				bad.append("%s enters starter bus shelter" % name_s)

		# 3. All 9 south-street parking pad footprints + aprons kept clear.
		for lot: LandsideLotSpot in STARTER.lots:
			if _in_rect(pos, half_p, lot.centre.x - 12.0, lot.centre.x + 12.0, -40.0, 18.0):
				bad.append("%s overlaps lot at x=%.1f" % [name_s, lot.centre.x])
		if pos.z >= -41.5 and pos.z <= -39.5 and pos.x + half_p.x > -3.5 and pos.x - half_p.x < 8.5:
			bad.append("%s blocks lot_2 sidewalk apron" % name_s)

		# 4. Highway asphalt kept clear (gantries straddle outside road curbs past |x| > 140).
		if kind_s == "gantry_1a" or kind_s == "gantry_1b":
			if absf(pos.x) < 140.0:
				bad.append("%s inside inner pad span x=%.1f" % [name_s, pos.x])
		elif _in_rect(pos, half_p, -1000.0, 1000.0, -50.5, -41.5):
			bad.append("%s blocks road asphalt" % name_s)

		# 5. BirdPerches patches + clearance kept open.
		for j in BirdPerches.SPOTS.size():
			var spot := BirdPerches.SPOTS[j]
			var half := BirdPerches.HALVES[j]
			if (
				absf(pos.x - spot.x) < half.x + half_p.x + 0.5
				and absf(pos.z - spot.z) < half.y + half_p.y + 0.5
			):
				bad.append("%s overlaps BirdPerch %d at %s" % [name_s, j, spot])

		# 6. SE urban streets & parcel containment for buildings, parked cars, and furniture.
		if _in_rect(pos, half_p, 166.1, 177.9, -40.5, 168.0):
			bad.append("%s blocks SE collector spur x=172" % name_s)
		for ax in [246.0, 320.0, 394.0]:
			if _in_rect(pos, half_p, ax - 5.15, ax + 5.15, 6.6, 169.4):
				bad.append("%s blocks SE avenue x=%.1f" % [name_s, ax])
		for cz in [12.0, 50.0, 88.0, 126.0, 164.0]:
			if _in_rect(pos, half_p, 150.6, 437.4, cz - 5.4, cz + 5.4):
				bad.append("%s blocks SE cross-street z=%.1f" % [name_s, cz])

		if kind_s in SE_BUILDING_KINDS:
			se_buildings += 1
			if kind_s == "skyscraper_1a":
				has_sky1 = true
			elif kind_s == "skyscraper_2a":
				has_sky2 = true
			if (
				pos.x - half_p.x < LandsideStreetDressing.SE_URBAN_MIN_X
				or pos.x + half_p.x > LandsideStreetDressing.SE_URBAN_MAX_X
				or pos.z - half_p.y < LandsideStreetDressing.SE_URBAN_MIN_Z
				or pos.z + half_p.y > LandsideStreetDressing.SE_URBAN_MAX_Z
			):
				bad.append("%s outside SE urban parcel block" % name_s)
			if not is_equal_approx(pos.y, LandsideStreetDressing.GROUND_Y):
				bad.append("%s not grounded at GROUND_Y (y=%.2f)" % [name_s, pos.y])
		elif kind_s in SE_CAR_KINDS and name_s.begins_with("SE_"):
			se_cars += 1
			if not is_equal_approx(pos.y, LandsideStreetDressing.GROUND_Y):
				bad.append("%s car not grounded at GROUND_Y (y=%.2f)" % [name_s, pos.y])
			if kind_s.begins_with("tp_") and prop_node != null:
				se_tp_cars += 1
				se_tinted_glass_surfaces += _check_tp_vehicle_tinted_glass(
					prop_node, name_s, raw_glass, bad
				)
		elif kind_s in SE_FURNITURE_KINDS and name_s.begins_with("SE_"):
			se_furniture += 1
			if not is_equal_approx(pos.y, LandsideStreetDressing.GROUND_Y):
				bad.append("%s furniture not grounded at GROUND_Y (y=%.2f)" % [name_s, pos.y])

		# 7. Props do not collide with one another.
		for j in range(i + 1, specs.size()):
			var o: Dictionary = specs[j]
			var opos: Vector3 = o["pos"]
			var ohalf: Vector2 = o["half"]
			if (
				absf(pos.x - opos.x) < half_p.x + ohalf.x - 0.05
				and absf(pos.z - opos.z) < half_p.y + ohalf.y - 0.05
			):
				bad.append("%s collides with %s" % [name_s, o["name"]])

	print(
		(
			"LANDSIDE_DRESSING total=%d buildings=%d cars=%d tp_cars=%d glass=%d furniture=%d"
			% [
				specs.size(),
				se_buildings,
				se_cars,
				se_tp_cars,
				se_tinted_glass_surfaces,
				se_furniture,
			]
		)
	)
	assert_array(bad).is_empty()
	assert_int(se_buildings).is_greater_equal(45)
	assert_int(se_cars).is_greater_equal(12)
	assert_int(se_tp_cars).is_greater_equal(12)
	assert_int(se_tinted_glass_surfaces).is_greater_equal(12)
	assert_int(se_furniture).is_greater_equal(40)
	assert_bool(has_sky1).is_true()
	assert_bool(has_sky2).is_true()


func _check_tp_vehicle_tinted_glass(
	vehicle: Node, vehicle_name: String, raw_glass: Material, bad: Array[String]
) -> int:
	var count := 0
	for child in vehicle.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi.mesh == null:
			continue
		for surface in mi.mesh.get_surface_count():
			var base_mat := mi.mesh.surface_get_material(surface)
			if base_mat == null:
				continue
			if (
				base_mat.resource_name == PlaneView.GLASS_MATERIAL_NAME
				or base_mat.resource_path == PlaneView.GLASS_MATERIAL_PATH
			):
				count += 1
				var active := mi.get_active_material(surface)
				var over := mi.get_surface_override_material(surface)
				if over != PlaneView.TINTED_GLASS_MATERIAL:
					bad.append(
						"%s missing tinted glass override on surf %d" % [vehicle_name, surface]
					)
				if active != PlaneView.TINTED_GLASS_MATERIAL or active == raw_glass:
					bad.append("%s retains raw glass on surf %d" % [vehicle_name, surface])
	if count == 0:
		bad.append("%s expected >=1 TP_Glass_1A_D surface" % vehicle_name)
	return count


func _all_berth_xs() -> Array[float]:
	var xs: Array[float] = []
	for p in STARTER.curb.berths:
		xs.append(p.x)
	for bay: LandsideCurbSpot in STARTER.curb_spots:
		for p in bay.berths:
			xs.append(p.x)
	return xs


func _in_rect(pos: Vector3, half: Vector2, x0: float, x1: float, z0: float, z1: float) -> bool:
	return (
		pos.x + half.x > x0 and pos.x - half.x < x1 and pos.z + half.y > z0 and pos.z - half.y < z1
	)


func _world_mesh_bounds(root: Node3D) -> Dictionary:
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	var found := false
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var aabb := mi.get_aabb()
		var xform := _rel_transform(root, mi)
		for cx in [aabb.position.x, aabb.end.x]:
			for cy in [aabb.position.y, aabb.end.y]:
				for cz in [aabb.position.z, aabb.end.z]:
					var p := xform * Vector3(cx, cy, cz)
					lo = lo.min(p)
					hi = hi.max(p)
					found = true
	if not found:
		return {}
	return {"min": lo, "max": hi, "size": hi - lo}


func _rel_transform(root: Node3D, node: Node3D) -> Transform3D:
	var xform := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null:
		if cur is Node3D:
			xform = (cur as Node3D).transform * xform
		if cur == root:
			break
		cur = cur.get_parent()
	return xform
