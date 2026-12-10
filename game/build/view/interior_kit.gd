class_name InteriorKit
extends RefCounted
## The interior kit pieces (game/assets/interior/) the build view draws, and
## which piece and local transform each wall kind and object uses. A piece is
## named by its .glb basename; pieces load once and are cached. A piece named
## with a folder ("decor/tc_bush_1a") loads from that .glb under game/assets/
## instead of game/assets/interior/.
##
## Every piece's pivot is at height 0 on its footprint centre (walls on the
## cell edge, posts on the vertex), front +Z at facing 0, so a piece goes in at
## the grid transform with no offset.

enum WallKind { PLAIN, GLASS, DOOR, BELT_HATCH }

const PIECE_PATH := "res://assets/interior/%s.glb"
const FOLDER_PIECE_PATH := "res://assets/%s.glb"
## The car shown on the prize podium, standing on the podium's Mount_Car.
const PRIZE_CAR_PIECE := "vehicles/tp_suv_01a"
## Pieces that carry another piece: object id -> [the mount it stands on, the
## piece]. attach_mounted() adds it to the object's node.
const OBJECT_MOUNTED := {&"prize_podium": ["Mount_Car", PRIZE_CAR_PIECE]}
## The post a chain hangs from (tc_metal_pole_chain_1a holds the chain only) and
## where each of its two posts stands in the chain piece's frame, 2 m apart on
## the floor, as decor_plates_probe.gd places them. attach_mounted() adds them.
const CHAIN_POST_PIECE := "decor/tc_metal_pole_1a"
const OBJECT_POSTS := {&"metal_pole_chain": [Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, 2.0)]}
## Height of a cut-away wall or post.
const STUB_HEIGHT := 0.3
const WALL_HEIGHT := 2.5
const POST_HEIGHT := 2.54
## Top of the glass wall's trim kerb: matches STUB_HEIGHT so cut glass and
## plain walls align cleanly with no step-down.
const GLASS_KERB_TOP := STUB_HEIGHT
## Piece made at run time from wall_glass: its kerb only.
const GLASS_KERB := "wall_glass_kerb"
## Piece made at run time from wall_door: its threshold, frame posts and cut leaves.
const DOOR_KERB := "wall_door_kerb"
const DOUBLE_DOOR_KERB := "double_entrance_door_kerb"
const DOOR_THRESHOLD_TOP := 0.025
## A cut door keeps two short jambs, each a plain wall stub this wide, centred
## this far either side of the door axis (the 0.8 m opening stays clear).
const JAMB_WIDTH := 0.1
const JAMB_OFFSET := 0.45
## A cut belt hatch keeps narrow jamb stubs outside the 0.844 m belt opening
## so cutaway never clips into the belt's outer rails (+-0.42 m).
const HATCH_JAMB_WIDTH := 0.078
const HATCH_JAMB_OFFSET := 0.461
const OBJECT_PIECES := {
	&"checkin_desk": "checkin_desk",
	&"security_scanner": "security_scanner",
	&"seat_row": "seat_row",
	&"entrance_door": "wall_door",
	&"double_entrance_door": "double_entrance_door",
	&"exit_door": "wall_door",
	&"airside_exit_door": "wall_door",
	&"baggage_bay_door": "baggage_bay_door",
	# The gate desk's own podium with its gate board (gates 2/4,
	# tools/blender/interior/build_gate_kit.py) and the shuttle-accented bus gate desk.
	&"gate_desk": "gate_desk",
	&"bus_gate_desk": "bus_gate_desk",
	&"cafe_counter": "cafe_counter",
	&"cafe_table": "cafe_table",
	&"baggage_belt": "baggage_belt",
	&"baggage_belt_corner": "baggage_belt_corner",
	&"baggage_belt_feed": "baggage_belt_feed",
	&"baggage_belt_end": "baggage_belt_end",
	&"baggage_cart": "baggage_cart",
	&"claim_carousel": "claim_carousel",
	&"security_arch": "security_arch",
	&"tray_table": "tray_table",
	&"xray_belt": "xray_belt",
	&"pickup_table": "pickup_table",
	&"search_table": "security_search_table",
	&"confiscation_bin": "security_confiscation_bin",
	&"toilet_stall": "toilet_stall",
	&"toilet_sink": "toilet_sink",
	&"kiosk_counter": "kiosk_counter",
	&"kiosk_display": "kiosk_display",
	# The boredom screen stand (Boredom 5/5): a TV on a pole, its picture to
	# the front, the way its coverage fan points.
	&"screen_stand": "screen_stand",
	# Decor (Furniture 4/4): the Toon City models, drawn as exported with no
	# rescale (decision oversized-toon-decor-trees-fountain-statue-tree-bench-
	# is-bui).
	&"bench_1a": "decor/tc_bench_1a",
	&"bench_2a_indoor": "decor/tc_bench_2a_indoor",
	&"bush": "decor/tc_bush_1a",
	&"fountain_indoor": "decor/tc_fountain_1a_indoor",
	&"metal_pole": "decor/tc_metal_pole_1a",
	&"metal_pole_chain": "decor/tc_metal_pole_chain_1a",
	&"plant_pot_1a": "decor/tc_plant_pot_1a",
	&"plant_pot_2a": "decor/tc_plant_pot_2a",
	&"statue_indoor": "decor/tc_statue_1b_indoor",
	&"award_trophy": "decor/tc_statue_1b_indoor",
	&"trash_can": "decor/tc_trash_can_1a",
	&"tree_indoor": "decor/tc_tree_3a_indoor",
	# Services and activities kits (Furniture 3/3b); the podium carries its
	# prize car (OBJECT_MOUNTED).
	&"bar_counter": "bar_counter",
	&"grab_and_go_stall": "grab_and_go_stall",
	&"restaurant_table": "restaurant_table",
	&"restaurant_booth": "restaurant_booth",
	&"info_desk": "info_desk",
	&"info_screen": "info_screen",
	&"currency_exchange": "currency_exchange",
	&"atm": "atm",
	&"pharmacy_counter": "pharmacy_counter",
	&"pharmacy_shelf": "pharmacy_shelf",
	&"shower_cubicle": "shower_cubicle",
	&"nap_pod": "nap_pod",
	# Retail kit (F4-R) for the duty free and fashion stores (F4-5).
	&"duty_free_shelf": "duty_free_shelf",
	&"duty_free_till": "duty_free_till",
	&"fashion_rail": "fashion_rail",
	&"fashion_till": "fashion_till",
	&"play_blocks": "play_blocks",
	&"play_slide": "play_slide",
	&"lounge_sofa": "lounge_sofa",
	&"lounge_armchair": "lounge_armchair",
	&"work_desk": "work_desk",
	&"prize_podium": "prize_podium",
}
## Where a piece sits in its object's frame (footprint centre, facing 0), for
## objects whose piece is not centred on the footprint. The entrance and exit
## draw a door on their back edge, the way out.
const OBJECT_OFFSETS := {
	&"entrance_door": Vector3(0.0, 0.0, -0.5),
	&"double_entrance_door": Vector3(0.0, 0.0, -0.5),
	&"exit_door": Vector3(0.0, 0.0, -0.5),
	&"airside_exit_door": Vector3(0.0, 0.0, -0.5),
	&"baggage_bay_door": Vector3(0.0, 0.0, -0.5),
	# A chain is three cells in a row with a post in each outer cell: its piece
	# starts on one post and runs 2 m to the next, so it sits 1 m back of the
	# centre, and the node adds the two posts (OBJECT_POSTS).
	&"metal_pole_chain": Vector3(0.0, 0.0, -1.0),
}
const WALL_PIECES := {
	WallKind.PLAIN: "wall",
	WallKind.GLASS: "wall_glass",
	WallKind.DOOR: "wall_door",
	WallKind.BELT_HATCH: "wall_belt_hatch",
}

## piece name -> Array of [Mesh, Transform3D relative to the piece root].
static var _meshes: Dictionary = {}


## The piece an object type is drawn with, or "" when the kit has none.
static func object_piece(def_id: StringName) -> String:
	if (
		def_id == BuildCatalog.AIRSIDE_EXIT_ID
		and ResourceLoader.exists(piece_path("airside_exit_door"))
	):
		return "airside_exit_door"
	return OBJECT_PIECES.get(def_id, "")


## The offset of an object's piece in the object's frame (zero for most).
static func object_offset(def_id: StringName) -> Vector3:
	return OBJECT_OFFSETS.get(def_id, Vector3.ZERO)


## The parts a wall edge draws, as [piece, local transform] pairs in the
## edge's own frame (wall_transform). A cut plain wall is the wall scaled to
## STUB_HEIGHT; a cut glass wall is its kerb; a cut door is two jamb stubs.
static func wall_parts(kind: WallKind, cut: bool) -> Array:
	if not cut:
		return [[WALL_PIECES[kind], Transform3D.IDENTITY]]
	var stub := Basis.from_scale(Vector3(1.0, STUB_HEIGHT / WALL_HEIGHT, 1.0))
	match kind:
		WallKind.GLASS:
			return [[GLASS_KERB, Transform3D.IDENTITY]]
		WallKind.DOOR:
			var jamb := Basis.from_scale(Vector3(JAMB_WIDTH, STUB_HEIGHT / WALL_HEIGHT, 1.0))
			return [
				["wall", Transform3D(jamb, Vector3(-JAMB_OFFSET, 0.0, 0.0))],
				["wall", Transform3D(jamb, Vector3(JAMB_OFFSET, 0.0, 0.0))],
			]
		WallKind.BELT_HATCH:
			var hatch_jamb := Basis.from_scale(
				Vector3(HATCH_JAMB_WIDTH, STUB_HEIGHT / WALL_HEIGHT, 1.0)
			)
			return [
				["wall", Transform3D(hatch_jamb, Vector3(-HATCH_JAMB_OFFSET, 0.0, 0.0))],
				["wall", Transform3D(hatch_jamb, Vector3(HATCH_JAMB_OFFSET, 0.0, 0.0))],
			]
	return [["wall", Transform3D(stub, Vector3.ZERO)]]


## The post at a wall vertex: full height, or scaled to STUB_HEIGHT.
static func post_parts(cut: bool) -> Array:
	if not cut:
		return [["wall_post", Transform3D.IDENTITY]]
	var stub := Basis.from_scale(Vector3(1.0, STUB_HEIGHT / POST_HEIGHT, 1.0))
	return [["wall_post", Transform3D(stub, Vector3.ZERO)]]


## The .glb a piece loads from.
static func piece_path(piece: String) -> String:
	return (FOLDER_PIECE_PATH if "/" in piece else PIECE_PATH) % piece


## Adds the pieces an object carries under `root`, the object's node tree: the
## piece in OBJECT_MOUNTED standing at its mount and turned the way the mount
## points, and the posts in OBJECT_POSTS at their places in the piece's frame.
## An object that carries nothing is left as it is.
static func attach_mounted(root: Node3D, def_id: StringName) -> void:
	if (
		def_id == BuildCatalog.AIRSIDE_EXIT_ID
		and not ResourceLoader.exists(piece_path("airside_exit_door"))
	):
		_attach_airside_exit_sign(root)
	for place in OBJECT_POSTS.get(def_id, []):
		var post := instantiate(CHAIN_POST_PIECE)
		post.position = place
		root.add_child(post)
	var entry: Array = OBJECT_MOUNTED.get(def_id, [])
	if entry.is_empty():
		return
	var mount := root.find_child(entry[0], true, false) as Node3D
	if mount == null:
		push_error("InteriorKit: no %s on the piece of %s" % [entry[0], def_id])
		return
	var frame := mount.transform
	var parent := mount.get_parent()
	while parent != root:
		frame = (parent as Node3D).transform * frame
		parent = parent.get_parent()
	var carried := instantiate(entry[1])
	carried.transform = frame.orthonormalized()
	root.add_child(carried)


static func _attach_airside_exit_sign(root: Node3D) -> void:
	var box := BoxMesh.new()
	box.size = Vector3(0.56, 0.16, 0.08)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.14, 0.72, 0.34)
	mat.emission_enabled = true
	mat.emission = Color(0.14, 0.72, 0.34)
	mat.emission_energy_multiplier = 0.65
	var sign_mesh := MeshInstance3D.new()
	sign_mesh.name = "AirsideExitSign"
	sign_mesh.mesh = box
	sign_mesh.material_override = mat
	sign_mesh.position = Vector3(0.0, 2.22, 0.06)
	root.add_child(sign_mesh)


## A fresh node tree of a piece, with its own toon materials.
static func instantiate(piece: String) -> Node3D:
	return (load(piece_path(piece)) as PackedScene).instantiate()


## The meshes of a piece with each one's transform relative to the piece root
## (the door leaves sit on offset nodes), for multimesh drawing.
static func meshes(piece: String) -> Array:
	if _meshes.has(piece):
		return _meshes[piece]
	var parts: Array = []
	if piece == GLASS_KERB:
		for part in meshes(WALL_PIECES[WallKind.GLASS]):
			parts.append([kerb_mesh(part[0], GLASS_KERB_TOP), part[1]])
	elif piece == DOOR_KERB:
		parts = _door_kerb_meshes()
	elif piece == DOUBLE_DOOR_KERB:
		parts = _double_door_kerb_meshes()
	else:
		var root := instantiate(piece)
		for mi in root.find_children("*", "MeshInstance3D", true, false):
			var local: Transform3D = (mi as MeshInstance3D).transform
			var parent := mi.get_parent()
			while parent != root:
				local = (parent as Node3D).transform * local
				parent = parent.get_parent()
			parts.append([(mi as MeshInstance3D).mesh, local])
		root.free()
	_meshes[piece] = parts
	return parts


## Surface arrays holding only the vertices `index` uses, renumbered, so the
## mesh bounds cover just the kept triangles.
static func _compact(arrays: Array, index: PackedInt32Array) -> Array:
	var remap := {}
	var order: Array[int] = []
	var new_index := PackedInt32Array()
	for i in index:
		if not remap.has(i):
			remap[i] = order.size()
			order.append(i)
		new_index.append(remap[i])
	var count: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for k in Mesh.ARRAY_MAX:
		if k == Mesh.ARRAY_INDEX or arrays[k] == null:
			continue
		var source: Variant = arrays[k]
		var stride: int = source.size() / count
		var picked: Variant = source.slice(0, 0)
		for i in order:
			picked.append_array(source.slice(i * stride, i * stride + stride))
		out[k] = picked
	out[Mesh.ARRAY_INDEX] = new_index
	return out


## A copy of `mesh` holding only the triangles at or below `top`, less any
## downward face lying flat on `top` (the bottoms of the parts above it).
## Vertex data and surface materials are kept as they are.
static func kerb_mesh(mesh: Mesh, top: float) -> ArrayMesh:
	const EPS := 0.002
	var out := ArrayMesh.new()
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var kept := PackedInt32Array()
		for t in range(0, index.size(), 3):
			var ys := [verts[index[t]].y, verts[index[t + 1]].y, verts[index[t + 2]].y]
			if ys.max() > top + EPS:
				continue
			var down := normals[index[t]].y + normals[index[t + 1]].y + normals[index[t + 2]].y
			if ys.min() >= top - EPS and down < 0.0:
				continue
			kept.append_array([index[t], index[t + 1], index[t + 2]])
		if kept.is_empty():
			continue
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _compact(arrays, kept))
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(i))
	return out


static func _door_kerb_swatches() -> Dictionary:
	var src := meshes(WALL_PIECES[WallKind.DOOR])
	var body: Mesh = null
	for part in src:
		if (part[1] as Transform3D).origin.is_zero_approx():
			body = part[0] as Mesh
			break
	if body == null:
		push_warning("InteriorKit: wall_door has no centred body mesh for DOOR_KERB")
		return {}
	var atlas_mat := body.surface_get_material(0)
	var arrays := body.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = (
		arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	)
	var tri_count := verts.size() if indices.is_empty() else indices.size()
	var dark_uv := Vector2.ZERO
	var frame_uv := Vector2.ZERO
	var has_dark := false
	var has_frame := false
	for t in range(0, tri_count - 2, 3):
		var i0 := t if indices.is_empty() else indices[t]
		var i1 := t + 1 if indices.is_empty() else indices[t + 1]
		var i2 := t + 2 if indices.is_empty() else indices[t + 2]
		if not (uvs[i0].is_equal_approx(uvs[i1]) and uvs[i0].is_equal_approx(uvs[i2])):
			continue
		var c := (verts[i0] + verts[i1] + verts[i2]) / 3.0
		if not has_dark and absf(c.x) < 0.35 and c.y < 0.02:
			dark_uv = uvs[i0]
			has_dark = true
		elif not has_frame and absf(c.x) > 0.405 and absf(c.x) < 0.435 and c.y > 0.2:
			frame_uv = uvs[i0]
			has_frame = true
		if has_dark and has_frame:
			break
	if not has_dark or not has_frame:
		push_warning(
			(
				"InteriorKit: wall_door missing UV swatches for DOOR_KERB (dark=%s, frame=%s)"
				% [has_dark, has_frame]
			)
		)
	var glass_mat: Material = null
	var glass_uv := Vector2.ZERO
	for part in src:
		var leaf := part[0] as Mesh
		for s in leaf.get_surface_count():
			var mat := leaf.surface_get_material(s)
			if mat != atlas_mat:
				glass_mat = mat
				var g_uvs: PackedVector2Array = leaf.surface_get_arrays(s)[Mesh.ARRAY_TEX_UV]
				if not g_uvs.is_empty():
					glass_uv = g_uvs[0]
				break
		if glass_mat != null:
			break
	return {
		"atlas_mat": atlas_mat,
		"dark_uv": dark_uv,
		"frame_uv": frame_uv,
		"glass_mat": glass_mat,
		"glass_uv": glass_uv,
	}


## Low-profile doorway frame from wall_door's materials and swatches: threshold
## sill, cut frame posts and cut open-parked sliding glass leaves.
static func _door_kerb_meshes() -> Array:
	var sw := _door_kerb_swatches()
	if sw.is_empty():
		return []
	var atlas_mat: Material = sw["atlas_mat"]
	var dark_uv: Vector2 = sw["dark_uv"]
	var frame_uv: Vector2 = sw["frame_uv"]
	var glass_mat: Material = sw["glass_mat"]
	var glass_uv: Vector2 = sw["glass_uv"]
	var frame_st := SurfaceTool.new()
	frame_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_uv_box(
		frame_st, Vector3(-0.36, 0.0, -0.075), Vector3(0.36, DOOR_THRESHOLD_TOP, 0.075), dark_uv
	)
	_add_uv_box(
		frame_st, Vector3(-0.40, 0.0, -0.075), Vector3(-0.355, STUB_HEIGHT, 0.075), frame_uv
	)
	_add_uv_box(frame_st, Vector3(0.355, 0.0, -0.075), Vector3(0.40, STUB_HEIGHT, 0.075), frame_uv)
	for sign_x: float in [-1.0, 1.0]:
		var cx := sign_x * 0.61
		_add_uv_box(
			frame_st,
			Vector3(cx - 0.21, 0.02, 0.108),
			Vector3(cx - 0.17, STUB_HEIGHT, 0.132),
			frame_uv
		)
		_add_uv_box(
			frame_st,
			Vector3(cx + 0.17, 0.02, 0.108),
			Vector3(cx + 0.21, STUB_HEIGHT, 0.132),
			frame_uv
		)
		_add_uv_box(
			frame_st, Vector3(cx - 0.17, 0.02, 0.108), Vector3(cx + 0.17, 0.10, 0.132), frame_uv
		)
	var frame_mesh := frame_st.commit()
	frame_mesh.surface_set_material(0, atlas_mat)
	var glass_st := SurfaceTool.new()
	glass_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sign_x: float in [-1.0, 1.0]:
		var cx := sign_x * 0.61
		_add_uv_box(
			glass_st,
			Vector3(cx - 0.17, 0.10, 0.112),
			Vector3(cx + 0.17, STUB_HEIGHT, 0.128),
			glass_uv
		)
	var glass_mesh := glass_st.commit()
	if glass_mat != null:
		glass_mesh.surface_set_material(0, glass_mat)
	return [[frame_mesh, Transform3D.IDENTITY], [glass_mesh, Transform3D.IDENTITY]]


## Low-profile 2x1 doorway frame for a cut double_entrance_door: threshold, mats,
## frame posts, and cut open-parked telescoping glass leaves at STUB_HEIGHT.
static func _double_door_kerb_meshes() -> Array:
	var sw := _door_kerb_swatches()
	if sw.is_empty():
		return []
	var atlas_mat: Material = sw["atlas_mat"]
	var dark_uv: Vector2 = sw["dark_uv"]
	var frame_uv: Vector2 = sw["frame_uv"]
	var glass_mat: Material = sw["glass_mat"]
	var glass_uv: Vector2 = sw["glass_uv"]
	var frame_st := SurfaceTool.new()
	frame_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_uv_box(frame_st, Vector3(-0.85, 0.0, -0.18), Vector3(0.85, 0.012, 0.18), dark_uv)
	_add_uv_box(frame_st, Vector3(-0.89, 0.0, -0.08), Vector3(-0.85, STUB_HEIGHT, 0.08), frame_uv)
	_add_uv_box(frame_st, Vector3(0.85, 0.0, -0.08), Vector3(0.89, STUB_HEIGHT, 0.08), frame_uv)
	for sign_x: float in [-1.0, 1.0]:
		var cx := sign_x * 1.07
		_add_uv_box(
			frame_st,
			Vector3(cx - 0.22, 0.02, 0.10),
			Vector3(cx - 0.184, STUB_HEIGHT, 0.155),
			frame_uv
		)
		_add_uv_box(
			frame_st,
			Vector3(cx + 0.184, 0.02, 0.10),
			Vector3(cx + 0.22, STUB_HEIGHT, 0.155),
			frame_uv
		)
		_add_uv_box(
			frame_st, Vector3(cx - 0.184, 0.02, 0.10), Vector3(cx + 0.184, 0.12, 0.155), frame_uv
		)
	var frame_mesh := frame_st.commit()
	frame_mesh.surface_set_material(0, atlas_mat)
	var glass_st := SurfaceTool.new()
	glass_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sign_x: float in [-1.0, 1.0]:
		var cx := sign_x * 1.07
		_add_uv_box(
			glass_st,
			Vector3(cx - 0.184, 0.12, 0.106),
			Vector3(cx + 0.184, STUB_HEIGHT, 0.148),
			glass_uv
		)
	var glass_mesh := glass_st.commit()
	if glass_mat != null:
		glass_mesh.surface_set_material(0, glass_mat)
	return [[frame_mesh, Transform3D.IDENTITY], [glass_mesh, Transform3D.IDENTITY]]


static func _add_uv_box(st: SurfaceTool, lo: Vector3, hi: Vector3, uv: Vector2) -> void:
	var box := BoxMesh.new()
	box.size = hi - lo
	var arrays := box.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var center := (lo + hi) * 0.5
	for k in idx:
		st.set_normal(normals[k])
		st.set_uv(uv)
		st.add_vertex(verts[k] + center)
