extends SceneTree
## Windowed Vulkan verification probe for Toon Series Batch 1C:
## mounts InteriorDressing onto all 14 dressed terminal fixtures and captures
## close-ups of cafe/shop clutter, restroom mirror/soap/towel/TP, lounge/desk
## props, and RoofView textured rooftop AC units & turbine vents (closed &
## cutaway).
##
## Run under the shared windowed lock:
##   tools/godot.sh --display-driver windows --rendering-driver vulkan \
##     --audio-driver Dummy --path game -s res://spike/toon_batch1c_plates_probe.gd

const OUT_REL := "res://../tools/blender/out/toon_batch1c"
const CAMERA_SCENE := "res://camera/tycoon_camera.tscn"
const MARGIN_PX := 6.0

var _out_dir := ""
var _failed := false


func _initialize() -> void:
	_out_dir = ProjectSettings.globalize_path(OUT_REL).simplify_path()
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_run.call_deferred()


func _run() -> void:
	var site := _studio()
	var shift := _find_roof_detail_shift()
	var grid_size := Vector2i(24 + shift, 18)

	var mode := BuildMode.new()
	mode.grid_size = grid_size
	mode.tool = BuildMode.Tool.NONE
	site.add_child(mode)
	var view := mode.get_node("BuildView") as BuildView

	var rig := load(CAMERA_SCENE).instantiate() as Node3D
	site.add_child(rig)
	var cam := rig.get_node("Camera3D") as Camera3D
	cam.make_current()

	var roof := RoofView.new()
	roof.build_mode = mode
	site.add_child(roof)

	var room := Rect2i(2 + shift, 2, 20, 14)
	var subjects := _build_showcase_terminal(mode.grid, view, room)
	roof.rebuild()
	assert(not roof.detail_cells().is_empty(), "Expected rooftop detail cells")
	print("ROOF_DETAILS count=%d room=%s" % [roof.detail_cells().size(), room])

	var sheet: Array[Image] = []

	# 1. Cafe & shop closeup (cutaway roof hidden, camera close).
	roof.draw_level(1.0)
	view.cutaway_enabled = true
	var cafe_keys := [
		"cafe_counter",
		"bar_counter",
		"cafe_table",
		"restaurant_table",
		"kiosk_display",
		"duty_free_shelf",
		"pharmacy_shelf",
	]
	var cafe_center := _group_center(subjects, cafe_keys)
	_aim_camera(rig, cafe_center, 11.8, 0.35)
	await _frames(8)
	var cafe_ok := _check_group(cam, "01_cafe_shop_closeup", subjects, cafe_keys)
	var img1 := await _grab()
	if cafe_ok:
		_save(img1, "01_cafe_shop_closeup.png")
		sheet.append(img1)

	# 2. Restroom closeup (open second stall door to show toilet paper cleanly).
	StallDoors.apply(subjects["toilet_stall_2"], 1.0)
	var rest_keys := ["toilet_sink", "toilet_stall_1", "toilet_stall_2"]
	var rest_center := _group_center(subjects, rest_keys)
	_aim_camera(rig, rest_center + Vector3(0.0, 0.5, 0.0), 6.0, 0.42)
	await _frames(6)
	var rest_ok := _check_group(cam, "02_restroom_closeup", subjects, rest_keys)
	var img2 := await _grab()
	if rest_ok:
		_save(img2, "02_restroom_closeup.png")
		sheet.append(img2)

	# 3. Lounge & terminal desks closeup.
	var lounge_keys := ["lounge_sofa", "lounge_armchair", "work_desk", "info_desk", "checkin_desk"]
	var lounge_center := _group_center(subjects, lounge_keys)
	_aim_camera(rig, lounge_center, 8.8, 0.38)
	await _frames(6)
	var lounge_ok := _check_group(cam, "03_lounge_desk_closeup", subjects, lounge_keys)
	var img3 := await _grab()
	if lounge_ok:
		_save(img3, "03_lounge_desk_closeup.png")
		sheet.append(img3)

	# 4. Roof closed showing textured AC units & turbine vents.
	roof.draw_level(0.0)
	var roof_cell := room.position + room.size / 2
	var roof_center := mode.grid.cell_to_world(roof_cell) + Vector3(0.0, roof.roof_height, 0.0)
	_aim_camera(rig, roof_center, 28.0, 0.55)
	await _frames(6)
	var details_node := roof.get_node("RoofDetails")
	var detail_corners := _corners(_aabb_of(details_node))
	var roof_ok := _prove_in_frame(cam, "04_roof_closed/RoofDetails", detail_corners)
	print(
		(
			"ROOF_CLOSED visible=%s details_visible=%s"
			% [roof.roof_node().visible, details_node.visible]
		)
	)
	var img4 := await _grab()
	if roof_ok:
		_save(img4, "04_roof_closed.png")
		sheet.append(img4)

	# 5. Roof cutaway proving roof & AC/vents hide completely.
	roof.draw_level(1.0)
	await _frames(6)
	print(
		(
			"ROOF_CUTAWAY visible=%s details_visible=%s"
			% [roof.roof_node().visible, details_node.visible]
		)
	)
	if roof.roof_node().visible or details_node.visible:
		_invalid("05_roof_cutaway: roof or RoofDetails stayed visible at draw_level(1.0)")
	var desk_corners := _corners(_aabb_of(subjects["info_desk"]))
	var cut_ok := _prove_in_frame(cam, "05_roof_cutaway/info_desk", desk_corners)
	var img5 := await _grab()
	if cut_ok and not details_node.visible:
		_save(img5, "05_roof_cutaway.png")
		sheet.append(img5)

	if not sheet.is_empty():
		_save(_contact_sheet(sheet), "contact_sheet.png")
	print("PROBE done failed=%s" % _failed)
	quit(1 if _failed else 0)


func _find_roof_detail_shift() -> int:
	for s in 30:
		var has_ac := false
		var has_vent := false
		for y in range(4, 14):
			for x in range(4 + s, 20 + s):
				var k := RoofView.detail_kind(Vector2i(x, y))
				if k == RoofView.Detail.AIR_CON:
					has_ac = true
				elif k == RoofView.Detail.VENT:
					has_vent = true
		if has_ac and has_vent:
			return s
	return 0


func _build_showcase_terminal(grid: BuildGrid, view: BuildView, room: Rect2i) -> Dictionary:
	var ox := room.position.x
	var oy := room.position.y
	var door_edge := Vector3i(ox + 9, room.end.y, BuildGrid.Side.NORTH)
	view.wall_kind_source = func(cell: Vector2i, side: int) -> int:
		var edge := Vector3i(cell.x, cell.y, side)
		if edge == door_edge:
			return InteriorKit.WallKind.DOOR
		if (
			edge.y == door_edge.y
			and side == BuildGrid.Side.NORTH
			and absi(cell.x - door_edge.x) <= 2
		):
			return InteriorKit.WallKind.GLASS
		return InteriorKit.WallKind.PLAIN

	var edits: Array[BuildEdit] = []
	for y in range(room.position.y, room.end.y):
		for x in range(room.position.x, room.end.x):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	for r in grid.apply_batch(edits):
		_must(r)
	EnclosureKit.close_floor(grid)

	var placed_ids := {}
	var placements := [
		["cafe_counter", &"cafe_counter", Vector2i(ox + 1, oy + 1), 0],
		["bar_counter", &"bar_counter", Vector2i(ox + 4, oy + 1), 0],
		["cafe_table", &"cafe_table", Vector2i(ox + 1, oy + 4), 0],
		["restaurant_table", &"restaurant_table", Vector2i(ox + 5, oy + 4), 0],
		["kiosk_display", &"kiosk_display", Vector2i(ox + 1, oy + 8), 0],
		["duty_free_shelf", &"duty_free_shelf", Vector2i(ox + 4, oy + 8), 0],
		["pharmacy_shelf", &"pharmacy_shelf", Vector2i(ox + 7, oy + 8), 0],
		["toilet_sink", &"toilet_sink", Vector2i(ox + 10, oy + 1), 0],
		["toilet_stall_1", &"toilet_stall", Vector2i(ox + 12, oy + 1), 0],
		["toilet_stall_2", &"toilet_stall", Vector2i(ox + 14, oy + 1), 0],
		["lounge_sofa", &"lounge_sofa", Vector2i(ox + 10, oy + 5), 0],
		["lounge_armchair", &"lounge_armchair", Vector2i(ox + 13, oy + 5), 0],
		["work_desk", &"work_desk", Vector2i(ox + 10, oy + 7), 0],
		["info_desk", &"info_desk", Vector2i(ox + 13, oy + 7), 0],
		["checkin_desk", &"checkin_desk", Vector2i(ox + 13, oy + 10), 0],
	]
	for p: Array in placements:
		var res := grid.apply(
			BuildEdit.place_object(p[1] as StringName, p[2] as Vector2i, int(p[3]))
		)
		_must(res)
		placed_ids[p[0]] = res.object_id

	view.refresh(grid)
	var subjects := {}
	for key: String in placed_ids:
		var node := view.object_node(int(placed_ids[key]))
		if node == null or node.get_node_or_null("Dressing") == null:
			_invalid("Missing Dressing on %s" % key)
		subjects[key] = node
	return subjects


func _aim_camera(rig: Node3D, focus: Vector3, dist: float, yaw_val: float) -> void:
	rig.position = focus
	rig.distance = dist
	rig.yaw = yaw_val
	rig.zoom(1.0)


func _group_center(subjects: Dictionary, keys: Array) -> Vector3:
	var box := AABB()
	var first := true
	for k: String in keys:
		var b := _aabb_of(subjects[k] as Node)
		box = b if first else box.merge(b)
		first = false
	return box.get_center()


func _check_group(cam: Camera3D, shot: String, subjects: Dictionary, keys: Array) -> bool:
	var ok := true
	for k: String in keys:
		var node := subjects[k] as Node
		var dressing := node.get_node_or_null("Dressing")
		if dressing == null:
			_invalid("%s/%s: no Dressing child" % [shot, k])
			return false
		ok = _prove_in_frame(cam, "%s/%s" % [shot, k], _corners(_aabb_of(dressing))) and ok
	return ok


func _must(result: BuildResult) -> void:
	if not result.ok:
		_invalid("grid edit refused: %s" % result.reason_text())


func _aabb_of(node: Node) -> AABB:
	var box := AABB()
	var first := true
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi.mesh == null:
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _corners(box: AABB) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in 8:
		out.append(box.get_endpoint(i))
	return out


func _prove_in_frame(cam: Camera3D, label: String, points: Array[Vector3]) -> bool:
	var rect := Rect2(Vector2.ZERO, root.get_visible_rect().size).grow(-MARGIN_PX)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in points:
		if cam.is_position_behind(p):
			_invalid("%s: point %s is behind camera" % [label, p])
			return false
		var s := cam.unproject_position(p)
		lo = lo.min(s)
		hi = hi.max(s)
	var ok := rect.has_point(lo) and rect.has_point(hi)
	print("IN_FRAME %s screen=(%.0f,%.0f)-(%.0f,%.0f) ok=%s" % [label, lo.x, lo.y, hi.x, hi.y, ok])
	if not ok:
		_invalid("%s: projected bounds leave viewport" % label)
	return ok


func _grab() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _save(img: Image, name: String) -> void:
	var path := _out_dir.path_join(name)
	img.save_png(path)
	print("SAVED ", path)


func _contact_sheet(images: Array[Image]) -> Image:
	var w := images[0].get_width()
	var h := images[0].get_height()
	var cols := mini(3, images.size())
	var rows := ceili(float(images.size()) / float(cols))
	var cell_w := w / 2
	var cell_h := h / 2
	var sheet := Image.create(cols * cell_w, rows * cell_h, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.12, 0.14, 0.16))
	for i in images.size():
		var tile := images[i].duplicate() as Image
		if tile.get_format() != Image.FORMAT_RGBA8:
			tile.convert(Image.FORMAT_RGBA8)
		tile.resize(cell_w, cell_h, Image.INTERPOLATE_BILINEAR)
		var dst := Vector2i((i % cols) * cell_w, (i / cols) * cell_h)
		sheet.blit_rect(tile, Rect2i(Vector2i.ZERO, Vector2i(cell_w, cell_h)), dst)
	return sheet


func _frames(count: int) -> void:
	for _i in count:
		await process_frame


func _invalid(msg: String) -> void:
	_failed = true
	print("PROBE_INVALID ", msg)


func _studio() -> Node3D:
	var studio := Node3D.new()
	var env := Environment.new()
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	studio.add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.transform = Transform3D(
		Basis(
			Vector3(0.866025, 0, -0.5),
			Vector3(-0.353553, 0.707107, -0.612372),
			Vector3(0.353553, 0.707107, 0.612372)
		),
		Vector3(0, 20, 0)
	)
	sun.shadow_enabled = true
	studio.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(700, 700)
	ground.mesh = plane
	var ground_mat := StandardMaterial3D.new()
	ground_mat.albedo_color = Color(0.36, 0.5, 0.3)
	ground_mat.roughness = 1.0
	ground.material_override = ground_mat
	ground.position.y = -0.1
	studio.add_child(ground)
	root.add_child(studio)
	return studio
