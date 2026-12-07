class_name TestBusShuttleClearance
extends GdUnitTestSuite
## Regression suite for Slice 8 remote-stand bus-to-aircraft 2D OBB clearance:
## verifies >= 1.0 m static and dynamic (DRIVING_TO_PLANE + DRIVING_BACK)
## clearance across all 5 aircraft models (tp_plane_03a..07a) from both west
## and east Bus Gates, plus adjacent-stand and hard-blocked corridor guards.

const SITE := preload("res://build/terminal_site.tres")
const BUS_SCENE := preload("res://assets/airside/landmarks/tp_bus_01a.glb")
const MODELS: Array[String] = [
	"tp_plane_03a",
	"tp_plane_04a",
	"tp_plane_05a",
	"tp_plane_06a",
	"tp_plane_07a",
]
const BUS_X_MIN := -1.4672
const BUS_X_MAX := 1.8568
const BUS_Z_MIN := -5.9795
const BUS_Z_MAX := 7.3267
const MIN_CLEARANCE_M := 1.0

var _plane_tris: Dictionary = {}
var _bus_bounds := Rect2()


func before() -> void:
	_bus_bounds = _measure_scene_xz_bounds(BUS_SCENE)
	for model in MODELS:
		var path := String(PlaneModels.PLANES[model]["path"])
		var scene := load(path) as PackedScene
		assert_object(scene).is_not_null()
		_plane_tris[model] = _extract_xz_triangles(scene)


func _measure_scene_xz_bounds(scene: PackedScene) -> Rect2:
	var root := scene.instantiate() as Node3D
	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for child in cur.get_children():
			stack.append(child)
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh == null:
				continue
			var xf := _relative_xf(root, mi)
			for s in mi.mesh.get_surface_count():
				var arrays := mi.mesh.surface_get_arrays(s)
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				for v in verts:
					var p := xf * v
					min_x = minf(min_x, p.x)
					max_x = maxf(max_x, p.x)
					min_z = minf(min_z, p.z)
					max_z = maxf(max_z, p.z)
	root.free()
	return Rect2(min_x, min_z, max_x - min_x, max_z - min_z)


func _extract_xz_triangles(scene: PackedScene) -> Array:
	var root := scene.instantiate() as Node3D
	var tris: Array = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for child in cur.get_children():
			stack.append(child)
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh == null:
				continue
			var xf := _relative_xf(root, mi)
			for s in mi.mesh.get_surface_count():
				var arrays := mi.mesh.surface_get_arrays(s)
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				if indices.is_empty():
					for i in range(0, verts.size(), 3):
						tris.append(_tri_xz(xf, verts[i], verts[i + 1], verts[i + 2]))
				else:
					for i in range(0, indices.size(), 3):
						tris.append(
							_tri_xz(
								xf, verts[indices[i]], verts[indices[i + 1]], verts[indices[i + 2]]
							)
						)
	root.free()
	return tris


static func _relative_xf(root: Node3D, node: Node3D) -> Transform3D:
	var chain: Array[Node3D] = []
	var cur: Node = node
	while cur != null and cur != root:
		if cur is Node3D:
			chain.append(cur as Node3D)
		cur = cur.get_parent()
	var xf := Transform3D.IDENTITY
	for i in range(chain.size() - 1, -1, -1):
		xf = xf * chain[i].transform
	return xf


static func _tri_xz(xf: Transform3D, a: Vector3, b: Vector3, c: Vector3) -> PackedVector2Array:
	var va := xf * a
	var vb := xf * b
	var vc := xf * c
	return PackedVector2Array([Vector2(va.x, va.z), Vector2(vb.x, vb.z), Vector2(vc.x, vc.z)])


static func _transformed_hull(tris: Array, offset: Vector3) -> Dictionary:
	var ox := offset.x
	var oz := offset.z
	var out: Array = []
	out.resize(tris.size())
	var boxes := PackedFloat32Array()
	boxes.resize(tris.size() * 4)
	var px0 := INF
	var px1 := -INF
	var pz0 := INF
	var pz1 := -INF
	for i in tris.size():
		var t: PackedVector2Array = tris[i]
		var p0 := Vector2(t[0].x + ox, t[0].y + oz)
		var p1 := Vector2(t[1].x + ox, t[1].y + oz)
		var p2 := Vector2(t[2].x + ox, t[2].y + oz)
		out[i] = PackedVector2Array([p0, p1, p2])
		var tx0 := minf(p0.x, minf(p1.x, p2.x))
		var tx1 := maxf(p0.x, maxf(p1.x, p2.x))
		var tz0 := minf(p0.y, minf(p1.y, p2.y))
		var tz1 := maxf(p0.y, maxf(p1.y, p2.y))
		var bi := i * 4
		boxes[bi] = tx0
		boxes[bi + 1] = tx1
		boxes[bi + 2] = tz0
		boxes[bi + 3] = tz1
		px0 = minf(px0, tx0)
		px1 = maxf(px1, tx1)
		pz0 = minf(pz0, tz0)
		pz1 = maxf(pz1, tz1)
	return {"tris": out, "boxes": boxes, "aabb": [px0, px1, pz0, pz1]}


static func _bus_obb_corners(origin: Vector3, yaw: float) -> PackedVector2Array:
	var basis := Basis(Vector3.UP, yaw)
	var local_pts := [
		Vector3(BUS_X_MIN, 0.0, BUS_Z_MIN),
		Vector3(BUS_X_MAX, 0.0, BUS_Z_MIN),
		Vector3(BUS_X_MAX, 0.0, BUS_Z_MAX),
		Vector3(BUS_X_MIN, 0.0, BUS_Z_MAX),
	]
	var out := PackedVector2Array()
	for lp: Vector3 in local_pts:
		var wp := origin + basis * lp
		out.append(Vector2(wp.x, wp.z))
	return out


static func _pt_seg_dist_sq(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 <= 1e-12:
		return p.distance_squared_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_squared_to(a + ab * t)


static func _seg_seg_dist_sq(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> float:
	var d1 := (d - c).cross(a - c)
	var d2 := (d - c).cross(b - c)
	var d3 := (b - a).cross(c - a)
	var d4 := (b - a).cross(d - a)
	if (
		((d1 > 0.0 and d2 < 0.0) or (d1 < 0.0 and d2 > 0.0))
		and ((d3 > 0.0 and d4 < 0.0) or (d3 < 0.0 and d4 > 0.0))
	):
		return 0.0
	return minf(
		minf(_pt_seg_dist_sq(a, c, d), _pt_seg_dist_sq(b, c, d)),
		minf(_pt_seg_dist_sq(c, a, b), _pt_seg_dist_sq(d, a, b))
	)


static func _pt_in_tri(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> bool:
	if absf((b - a).cross(c - a)) <= 1e-10:
		return false
	var s1 := (b - a).cross(p - a)
	var s2 := (c - b).cross(p - b)
	var s3 := (a - c).cross(p - c)
	return (s1 >= 0.0 and s2 >= 0.0 and s3 >= 0.0) or (s1 <= 0.0 and s2 <= 0.0 and s3 <= 0.0)


static func _pt_in_quad(p: Vector2, quad: PackedVector2Array) -> bool:
	var pos := false
	var neg := false
	for i in 4:
		var a := quad[i]
		var b := quad[(i + 1) % 4]
		var s := (b - a).cross(p - a)
		if s > 0.0:
			pos = true
		elif s < 0.0:
			neg = true
	return not (pos and neg)


static func _obb_tri_dist_sq(obb: PackedVector2Array, tri: PackedVector2Array) -> float:
	for p in obb:
		if _pt_in_tri(p, tri[0], tri[1], tri[2]):
			return 0.0
	for p in tri:
		if _pt_in_quad(p, obb):
			return 0.0
	var md := INF
	for i in 4:
		var e0 := obb[i]
		var e1 := obb[(i + 1) % 4]
		for j in 3:
			md = minf(md, _seg_seg_dist_sq(e0, e1, tri[j], tri[(j + 1) % 3]))
	return md


static func _obb_plane_clearance(
	origin: Vector3, yaw: float, hull: Dictionary, skip_above := INF
) -> float:
	var obb := _bus_obb_corners(origin, yaw)
	var bx0 := minf(minf(obb[0].x, obb[1].x), minf(obb[2].x, obb[3].x))
	var bx1 := maxf(maxf(obb[0].x, obb[1].x), maxf(obb[2].x, obb[3].x))
	var bz0 := minf(minf(obb[0].y, obb[1].y), minf(obb[2].y, obb[3].y))
	var bz1 := maxf(maxf(obb[0].y, obb[1].y), maxf(obb[2].y, obb[3].y))
	var aabb: Array = hull["aabb"]
	var adx := maxf(0.0, maxf(float(aabb[0]) - bx1, bx0 - float(aabb[1])))
	var adz := maxf(0.0, maxf(float(aabb[2]) - bz1, bz0 - float(aabb[3])))
	var aabb_dist_sq := adx * adx + adz * adz
	if skip_above < INF and aabb_dist_sq >= skip_above * skip_above:
		return sqrt(aabb_dist_sq)
	var world_tris: Array = hull["tris"]
	var boxes: PackedFloat32Array = hull["boxes"]
	var md_sq := INF
	for i in world_tris.size():
		var bi := i * 4
		var dx := maxf(0.0, maxf(boxes[bi] - bx1, bx0 - boxes[bi + 1]))
		var dz := maxf(0.0, maxf(boxes[bi + 2] - bz1, bz0 - boxes[bi + 3]))
		if dx * dx + dz * dz >= md_sq:
			continue
		md_sq = minf(md_sq, _obb_tri_dist_sq(obb, world_tris[i]))
	return sqrt(md_sq)


func _build_test_grid() -> Dictionary:
	var grid := SiteGrid.new(SITE)
	var o := ReferenceTerminal.offset_on(grid)
	var edits: Array[BuildEdit] = ReferenceTerminal.edits(o)
	for x in range(-44, ReferenceTerminal.FLOOR_MIN.x):
		for y in range(2, 18):
			edits.append(BuildEdit.paint_floor(o + Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	for x in range(ReferenceTerminal.FLOOR_MAX.x + 1, 60):
		for y in range(2, 18):
			edits.append(BuildEdit.paint_floor(o + Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	for y in range(2, 18):
		edits.append(
			BuildEdit.remove_wall(
				o + Vector2i(ReferenceTerminal.FLOOR_MIN.x, y), BuildGrid.Side.WEST
			)
		)
		edits.append(
			BuildEdit.remove_wall(
				o + Vector2i(ReferenceTerminal.FLOOR_MAX.x, y), BuildGrid.Side.EAST
			)
		)
	for x in range(-44, ReferenceTerminal.FLOOR_MIN.x):
		if x != -30:
			edits.append(BuildEdit.place_wall(o + Vector2i(x, 2), BuildGrid.Side.NORTH))
		edits.append(BuildEdit.place_wall(o + Vector2i(x, 17), BuildGrid.Side.SOUTH))
	for x in range(ReferenceTerminal.FLOOR_MAX.x + 1, 60):
		if x != 50:
			edits.append(BuildEdit.place_wall(o + Vector2i(x, 2), BuildGrid.Side.NORTH))
		edits.append(BuildEdit.place_wall(o + Vector2i(x, 17), BuildGrid.Side.SOUTH))
	for y in range(2, 18):
		edits.append(BuildEdit.place_wall(o + Vector2i(-44, y), BuildGrid.Side.WEST))
		edits.append(BuildEdit.place_wall(o + Vector2i(59, y), BuildGrid.Side.EAST))
	assert_bool(grid.apply_sequence(edits, Callable()).ok).is_true()

	(
		assert_bool(grid.apply(BuildEdit.place_object(&"exit_door", o + Vector2i(-30, 2), 0)).ok)
		. is_true()
	)
	(
		assert_bool(grid.apply(BuildEdit.place_object(&"exit_door", o + Vector2i(50, 2), 0)).ok)
		. is_true()
	)
	(
		assert_bool(
			grid.apply(BuildEdit.place_object(GateDesks.BUS_DESK, o + Vector2i(-30, 5), 0)).ok
		)
		. is_true()
	)
	(
		assert_bool(
			grid.apply(BuildEdit.place_object(GateDesks.BUS_DESK, o + Vector2i(50, 5), 0)).ok
		)
		. is_true()
	)

	var r1_cell := o + Vector2i(-12, -45)
	var r2_cell := o + Vector2i(-56, -45)
	assert_bool(grid.apply(BuildEdit.place_object(RemoteStands.STAND_ID, r1_cell, 0)).ok).is_true()
	assert_bool(grid.apply(BuildEdit.place_object(RemoteStands.STAND_ID, r2_cell, 0)).ok).is_true()

	var reg_exit_id := grid.object_at(o + ReferenceTerminal.EXIT_CELL)
	var reg_stand := StandPlacement.for_exit(grid, reg_exit_id)
	var west_exit_id := grid.object_at(o + Vector2i(-30, 2))
	var east_exit_id := grid.object_at(o + Vector2i(50, 2))
	return {
		"grid": grid,
		"west_stand": StandPlacement.for_exit(grid, west_exit_id),
		"east_stand": StandPlacement.for_exit(grid, east_exit_id),
		"reg_stands": [reg_stand] as Array[Dictionary],
		"rem_stands":
		{
			"R1": RemoteStands.stand_for_cell(grid, r1_cell),
			"R2": RemoteStands.stand_for_cell(grid, r2_cell),
		},
	}


func test_tp_bus_01a_aabb_matches_measured_footprint() -> void:
	assert_float(_bus_bounds.position.x).is_equal_approx(BUS_X_MIN, 0.01)
	assert_float(_bus_bounds.end.x).is_equal_approx(BUS_X_MAX, 0.01)
	assert_float(_bus_bounds.position.y).is_equal_approx(BUS_Z_MIN, 0.01)
	assert_float(_bus_bounds.end.y).is_equal_approx(BUS_Z_MAX, 0.01)


func test_static_and_dynamic_obb_clearance_all_models_west_and_east_gates() -> void:
	var env := _build_test_grid()
	var grid: SiteGrid = env["grid"]
	var r1: Dictionary = env["rem_stands"]["R1"]
	var gy := AirstairsPose.ground_y(r1)
	var reg_stands: Array[Dictionary] = env["reg_stands"]
	var rem_stands: Dictionary = env["rem_stands"]
	var gate_bays := {
		"west": BusShuttleRoutes.bay_pose_for(env["west_stand"], SITE),
		"east": BusShuttleRoutes.bay_pose_for(env["east_stand"], SITE),
	}

	for model in MODELS:
		var stop_pose := BusShuttleRoutes.stop_pose_for(r1, model, gy)
		var plane_pos := StandPlacement.stand_point(r1) + PlaneClasses.stand_offset(model)
		var hull := _transformed_hull(_plane_tris[model], plane_pos)
		var static_clear := _obb_plane_clearance(stop_pose["origin"], float(stop_pose["yaw"]), hull)
		var skip_thresh := maxf(static_clear + 0.5, 4.0)
		var min_out := INF
		var min_back := INF
		var worst_info := ""

		for gate_side: String in ["west", "east"]:
			var bay_pose: Dictionary = gate_bays[gate_side]
			var route := BusShuttleRoutes.plan_route(
				grid, bay_pose["origin"], stop_pose["origin"], reg_stands, rem_stands, "R1", model
			)
			(
				assert_int(route.size())
				. override_failure_message("%s %s route" % [model, gate_side])
				. is_greater_equal(3)
			)
			var route_len := BusShuttleRoutes.route_length(route)
			var drive_ticks := maxi(1, ceili(route_len / BusShuttleSim.SPEED_M_PER_TICK))
			var bus := {
				"route": route,
				"route_len": route_len,
				"start_tick": 0,
				"arrive_tick": drive_ticks,
			}
			var samples := drive_ticks * 2
			var last_seg := (
				Vector2(
					route[route.size() - 1].x - route[route.size() - 2].x,
					route[route.size() - 1].z - route[route.size() - 2].z
				)
				. length()
			)
			var t_app_out := (route_len - last_seg) / maxf(route_len, 1e-4) * float(drive_ticks)
			var t_app_back := last_seg / maxf(route_len, 1e-4) * float(drive_ticks)
			var out_exact := BusShuttleSim._driving_pose(bus, t_app_out, false, bay_pose, stop_pose)
			var back_exact := BusShuttleSim._driving_pose(
				bus, t_app_back, true, stop_pose, bay_pose
			)
			(
				assert_float(
					absf(angle_difference(float(out_exact["yaw"]), float(stop_pose["yaw"])))
				)
				. override_failure_message("%s %s out t_exact yaw" % [model, gate_side])
				. is_less(0.01)
			)
			(
				assert_float(
					absf(angle_difference(float(back_exact["yaw"]), float(stop_pose["yaw"])))
				)
				. override_failure_message("%s %s back t_exact yaw" % [model, gate_side])
				. is_less(0.01)
			)
			var prev_out_yaw := NAN
			var prev_back_yaw := NAN
			for s in range(samples + 1):
				var t := float(s) * 0.5
				var out_pose := BusShuttleSim._driving_pose(bus, t, false, bay_pose, stop_pose)
				var out_yaw := float(out_pose["yaw"])
				if not is_nan(prev_out_yaw) and absf(t - t_app_out) <= 2.0:
					(
						assert_float(absf(angle_difference(prev_out_yaw, out_yaw)))
						. override_failure_message(
							"%s %s out corner yaw step at t=%.1f" % [model, gate_side, t]
						)
						. is_less_equal(0.30)
					)
				prev_out_yaw = out_yaw
				min_out = minf(
					min_out, _obb_plane_clearance(out_pose["origin"], out_yaw, hull, skip_thresh)
				)
				var back_pose := BusShuttleSim._driving_pose(bus, t, true, stop_pose, bay_pose)
				var back_yaw := float(back_pose["yaw"])
				if not is_nan(prev_back_yaw) and absf(t - t_app_back) <= 2.0:
					(
						assert_float(absf(angle_difference(prev_back_yaw, back_yaw)))
						. override_failure_message(
							"%s %s back corner yaw step at t=%.1f" % [model, gate_side, t]
						)
						. is_less_equal(0.30)
					)
				prev_back_yaw = back_yaw
				var d_back := _obb_plane_clearance(back_pose["origin"], back_yaw, hull, skip_thresh)
				if d_back < min_back:
					min_back = d_back
					worst_info = (
						"%s t=%.1f/%d pos=%s yaw=%.2f route=%s"
						% [
							gate_side,
							t,
							drive_ticks,
							str(back_pose["origin"]),
							back_yaw,
							str(route),
						]
					)

		print(
			(
				"CLEARANCE %s: static=%.3fm driving_to_plane=%.3fm driving_back=%.3fm"
				% [model, static_clear, min_out, min_back]
			)
		)
		assert_float(static_clear).override_failure_message("%s static" % model).is_greater_equal(
			MIN_CLEARANCE_M
		)
		(
			assert_float(min_out)
			. override_failure_message("%s DRIVING_TO_PLANE" % model)
			. is_greater_equal(MIN_CLEARANCE_M)
		)
		(
			assert_float(min_back)
			. override_failure_message("%s DRIVING_BACK (%s)" % [model, worst_info])
			. is_greater_equal(MIN_CLEARANCE_M)
		)


func test_carve_curb_corridor_never_breaches_plane_rect() -> void:
	var bounds := Rect2(-20.0, -20.0, 40.0, 40.0)
	var cols := 21
	var rows := 21
	var start := Vector2i(2, 2)
	var goal := Vector2i(10, 10)
	var plane_block := [Rect2(-20.0, -20.0, 40.0, 40.0)]
	var occ := BusShuttleRoutes._blocked_grid(
		bounds, cols, rows, start, goal, plane_block, plane_block
	)
	for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n := goal + step
		assert_int(occ[n.y * cols + n.x]).is_equal(1)


func test_bus_unload_walk_clears_bus_footprint_and_reaches_airstairs() -> void:
	var env := _build_test_grid()
	var r1: Dictionary = env["rem_stands"]["R1"]
	var gy := AirstairsPose.ground_y(r1)
	for model in MODELS:
		var stop_pose := BusShuttleRoutes.stop_pose_for(r1, model, gy)
		var origin: Vector3 = stop_pose["origin"]
		var yaw := float(stop_pose["yaw"])
		var xf_inv := Transform3D(Basis(Vector3.UP, yaw), origin).affine_inverse()
		for door_idx in 4:
			var walk := BusShuttleRoutes.bus_unload_walk(stop_pose, door_idx)
			assert_int(walk.size()).is_greater_equal(3)
			var curb_local := xf_inv * walk[1]
			assert_float(curb_local.x).is_less(BUS_X_MIN)
			if AirstairsPose.docks(model):
				var stair := AirstairsPose.pose_for(r1, model, gy)
				var top_door: Vector3 = stair["top_door"]
				assert_float(walk[walk.size() - 1].distance_to(top_door)).is_less(0.35)


func test_route_succeeds_across_adjacent_stands_and_west_east_gates() -> void:
	var env := _build_test_grid()
	var grid: SiteGrid = env["grid"]
	var o := ReferenceTerminal.offset_on(grid)
	var adj_cell := o + Vector2i(-37, -45)
	assert_bool(grid.apply(BuildEdit.place_object(RemoteStands.STAND_ID, adj_cell, 0)).ok).is_true()
	var rem_stands: Dictionary = env["rem_stands"]
	rem_stands["R3"] = RemoteStands.stand_for_cell(grid, adj_cell)
	var reg_stands: Array[Dictionary] = env["reg_stands"]
	var gate_bays := {
		"west": BusShuttleRoutes.bay_pose_for(env["west_stand"], SITE),
		"east": BusShuttleRoutes.bay_pose_for(env["east_stand"], SITE),
	}
	for sid: String in ["R1", "R2", "R3"]:
		var stand: Dictionary = rem_stands[sid]
		var gy := AirstairsPose.ground_y(stand)
		for model in MODELS:
			var stop_pose := BusShuttleRoutes.stop_pose_for(stand, model, gy)
			var expected_app := BusShuttleRoutes.approach_point_for(stop_pose, SITE)
			for gate_side: String in ["west", "east"]:
				var bay_pose: Dictionary = gate_bays[gate_side]
				var route := BusShuttleRoutes.plan_route(
					grid,
					bay_pose["origin"],
					stop_pose["origin"],
					reg_stands,
					rem_stands,
					sid,
					model
				)
				(
					assert_int(route.size())
					. override_failure_message("%s %s %s" % [sid, gate_side, model])
					. is_greater_equal(3)
				)
				var app_pt := route[route.size() - 2]
				var end_pt := route[route.size() - 1]
				(
					assert_float(
						Vector2(app_pt.x - expected_app.x, app_pt.z - expected_app.z).length()
					)
					. is_less(0.05)
				)
				(
					assert_float(
						(
							Vector2(
								end_pt.x - stop_pose["origin"].x, end_pt.z - stop_pose["origin"].z
							)
							. length()
						)
					)
					. is_less(0.05)
				)

	# East-edge legal stand (centre.x < 124.0): approach.x > 144.0 must not clamp.
	var east_edge_cell := Vector2i(249, 80)
	var east_stand := RemoteStands.stand_for_cell(grid, east_edge_cell)
	var east_gy := AirstairsPose.ground_y(east_stand)
	var east_stop := BusShuttleRoutes.stop_pose_for(east_stand, "tp_plane_07a", east_gy)
	var east_app := BusShuttleRoutes.approach_point_for(east_stop, SITE)
	assert_float(east_app.x).is_greater(144.0)
	var east_route := BusShuttleRoutes.plan_route(
		grid,
		gate_bays["east"]["origin"],
		east_stop["origin"],
		reg_stands,
		{"R4": east_stand},
		"R4",
		"tp_plane_07a"
	)
	assert_int(east_route.size()).is_greater_equal(3)
	assert_float(east_route[east_route.size() - 2].x).is_equal_approx(east_app.x, 0.05)


func test_pier_blocks_nominal_approach_without_terminal_clip() -> void:
	var env := _build_test_grid()
	var grid: SiteGrid = env["grid"]
	var o := ReferenceTerminal.offset_on(grid)
	var pier_edits: Array[BuildEdit] = []
	for px in range(-3, 2):
		for py in range(-42, -22):
			pier_edits.append(BuildEdit.paint_floor(o + Vector2i(px, py), BuildGrid.FLOOR_TILE, 1))
	assert_bool(grid.apply_sequence(pier_edits, Callable()).ok).is_true()

	# Legal MEDIUM stand 21 m west of north terminal pier (nominal 11 m approach lands in pier).
	var r_cell := o + Vector2i(-25, -45)
	var stand := RemoteStands.stand_for_cell(grid, r_cell)
	var gy := AirstairsPose.ground_y(stand)
	var east_bay := BusShuttleRoutes.bay_pose_for(env["east_stand"], SITE)
	var reg_stands: Array[Dictionary] = env["reg_stands"]
	var rem_stands := {"R1": stand}

	for model in ["tp_plane_04a", "tp_plane_05a"]:
		var stop_pose := BusShuttleRoutes.stop_pose_for(stand, model, gy)
		var route := BusShuttleRoutes.plan_route(
			grid, east_bay["origin"], stop_pose["origin"], reg_stands, rem_stands, "R1", model
		)
		assert_int(route.size()).is_greater_equal(3)
		var floor_hits := 0
		for i in range(1, route.size()):
			var a := route[i - 1]
			var b := route[i]
			var dist := Vector2(b.x - a.x, b.z - a.z).length()
			var steps := maxi(1, int(ceil(dist / 0.5)))
			for s in range(steps + 1):
				var pt := a.lerp(b, float(s) / float(steps))
				var cell := grid.world_to_cell(pt)
				if grid.in_bounds(cell) and grid.floor_at(cell) != BuildGrid.FLOOR_NONE:
					floor_hits += 1
		(
			assert_int(floor_hits)
			. override_failure_message(
				"%s crossed terminal floor (%d hits): %s" % [model, floor_hits, str(route)]
			)
			. is_equal(0)
		)
