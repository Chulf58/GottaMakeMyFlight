class_name ContactShadow
extends RefCounted
## Helpers for toggling outdoor directional Sun shadows indoors and batching
## soft circular / rounded-rectangle floor contact shadows underneath indoor
## characters, furniture, carts, and floor-resting bags.

const SHADER_PATH := "res://shaders/contact_shadow.gdshader"
const CONTACT_Y := 0.006
const RENDER_PRIORITY := -1
const CHAR_DIAMETER := 0.56
const BAG_DIAMETER := 0.42
const FURNITURE_OUTSET := 0.24
const FURNITURE_FEATHER := 0.20
const FLOOR_MESH_Y_CUTOFF := 0.25
const ELEVATED_CUTOFF_M := 0.05
const FLOOR_BAG_CUTOFF_M := 0.20
const META_INDOOR := &"_cs_indoor"
const META_MESHES := &"_cs_meshes"
const ROUND_FURNITURE := {
	&"metal_pole": true,
	&"metal_pole_chain": true,
	&"trash_can": true,
	&"confiscation_bin": true,
	&"fountain_indoor": true,
	&"tree_indoor": true,
	&"bush": true,
	&"plant_pot_2a": true,
	&"bench_2a_indoor": true,
	&"statue_indoor": true,
	&"award_trophy": true,
}

static var batch_uploads := 0
static var _quad_mesh: PlaneMesh
static var _material: ShaderMaterial
## def_id -> Array of {"center": Vector2, "size": Vector2, "feather": float, "alpha": float}
static var _furniture_specs: Dictionary = {}
static var _circle_pos: Array[Vector3] = []
static var _circle_diam: Array[float] = []
static var _last_circle_count := 0
static var _char_basis := Basis.from_scale(Vector3(CHAR_DIAMETER, 1.0, CHAR_DIAMETER))
static var _char_custom := Color(CHAR_DIAMETER, CHAR_DIAMETER, CHAR_DIAMETER * 0.5, 1.0)
static var _bag_basis := Basis.from_scale(Vector3(BAG_DIAMETER, 1.0, BAG_DIAMETER))
static var _bag_custom := Color(BAG_DIAMETER, BAG_DIAMETER, BAG_DIAMETER * 0.5, 1.0)


static func make_batch(batch_name: String = "ContactShadows") -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _get_quad_mesh()
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.name = batch_name
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.material_override = _get_material()
	mmi.custom_aabb = AABB(Vector3(-500.0, -5.0, -500.0), Vector3(1000.0, 10.0, 1000.0))
	mmi.visible = false
	return mmi


static func circle_entry(
	world_pos: Vector3, diameter: float = CHAR_DIAMETER, alpha_mul: float = 1.0
) -> Dictionary:
	return {
		"pos": world_pos,
		"yaw": 0.0,
		"w": diameter,
		"d": diameter,
		"feather": diameter * 0.5,
		"alpha": alpha_mul,
	}


static func rect_entry(
	world_pos: Vector3,
	yaw: float,
	width: float,
	depth: float,
	feather: float = FURNITURE_FEATHER,
	alpha_mul: float = 1.0,
) -> Dictionary:
	return {
		"pos": world_pos,
		"yaw": yaw,
		"w": width,
		"d": depth,
		"feather": minf(feather, minf(width, depth) * 0.5),
		"alpha": alpha_mul,
	}


static func append_furniture_entries(
	entries: Array[Dictionary],
	def_id: StringName,
	origin: Vector3,
	yaw: float,
	floor_y: float,
) -> void:
	var specs := furniture_specs(def_id)
	if specs.is_empty():
		return
	var basis := Basis(Vector3.UP, yaw)
	for spec in specs:
		var c: Vector2 = spec["center"]
		var world_off := basis * Vector3(c.x, 0.0, c.y)
		var sz: Vector2 = spec["size"]
		entries.append(
			rect_entry(
				Vector3(origin.x + world_off.x, floor_y, origin.z + world_off.z),
				yaw,
				sz.x,
				sz.y,
				float(spec["feather"]),
				float(spec["alpha"])
			)
		)


static func apply_batch(mmi: MultiMeshInstance3D, entries: Array[Dictionary]) -> void:
	if mmi == null or mmi.multimesh == null:
		return
	var mm := mmi.multimesh
	var count := entries.size()
	if count == 0:
		if mm.visible_instance_count == 0 and not mmi.visible:
			return
		mm.visible_instance_count = 0
		mmi.visible = false
		mmi.remove_meta(&"_cs_batch")
		batch_uploads += 1
		return
	var prev: Array = mmi.get_meta(&"_cs_batch", [])
	if mmi.visible and mm.visible_instance_count == count and _batch_matches(prev, entries):
		return
	if mm.instance_count < count:
		mm.instance_count = maxi(count * 2, 16)
	var snap: Array = []
	snap.resize(count)
	for i in count:
		var e := entries[i]
		var pos: Vector3 = e["pos"]
		var yaw := float(e["yaw"])
		var w := float(e["w"])
		var d := float(e["d"])
		var feather := float(e["feather"])
		var alpha := float(e["alpha"])
		snap[i] = [pos, yaw, w, d, feather, alpha]
		var basis := Basis(Vector3.UP, yaw).scaled_local(Vector3(w, 1.0, d))
		mm.set_instance_transform(i, Transform3D(basis, pos))
		mm.set_instance_custom_data(i, Color(w, d, feather, alpha))
	mmi.set_meta(&"_cs_batch", snap)
	mm.visible_instance_count = count
	mmi.visible = true
	batch_uploads += 1


static func _batch_matches(prev: Array, entries: Array[Dictionary]) -> bool:
	if prev.size() != entries.size():
		return false
	for i in entries.size():
		var a: Array = prev[i]
		var e := entries[i]
		if (
			a[0] != e["pos"]
			or float(a[1]) != float(e["yaw"])
			or float(a[2]) != float(e["w"])
			or float(a[3]) != float(e["d"])
			or float(a[4]) != float(e["feather"])
			or float(a[5]) != float(e["alpha"])
		):
			return false
	return true


static func batch_count(owner: Node, batch_name: String = "ContactShadows") -> int:
	if owner == null:
		return 0
	var mmi := owner.get_node_or_null(batch_name) as MultiMeshInstance3D
	if mmi == null or not mmi.visible or mmi.multimesh == null:
		return 0
	return mmi.multimesh.visible_instance_count


static func last_circle_positions(diameter: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in _last_circle_count:
		if is_equal_approx(_circle_diam[i], diameter):
			out.append(_circle_pos[i])
	return out


## Toggles cast_shadow on all non-excluded MeshInstance3D descendants of `node`
## when `indoor` changes (or when `force_refresh` is true for newly added children).
static func set_indoor_shadow(node: Node3D, indoor: bool, force_refresh: bool = false) -> bool:
	if node == null:
		return false
	if (
		not force_refresh
		and node.has_meta(META_INDOOR)
		and bool(node.get_meta(META_INDOOR)) == indoor
	):
		return false
	var meshes: Array[MeshInstance3D]
	if not force_refresh and node.has_meta(META_MESHES):
		meshes = node.get_meta(META_MESHES) as Array[MeshInstance3D]
	else:
		meshes = _collect_shadow_meshes(node)
		node.set_meta(META_MESHES, meshes)
	var mode := (
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if indoor
		else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	)
	for mi in meshes:
		if is_instance_valid(mi):
			mi.cast_shadow = mode
	node.set_meta(META_INDOOR, indoor)
	return true


static func is_node_indoor(node: Node3D) -> bool:
	return node != null and bool(node.get_meta(META_INDOOR, false))


## Returns local-frame contact-shadow specs for `def_id`, cached once per def.
## Doors and outdoor remote_stand return an empty list.
static func furniture_specs(def_id: StringName) -> Array[Dictionary]:
	if _furniture_specs.has(def_id):
		return _furniture_specs[def_id]
	var specs: Array[Dictionary] = []
	if BuildCatalog.is_any_door(def_id) or def_id == RemoteStands.STAND_ID:
		_furniture_specs[def_id] = specs
		return specs
	var def := BuildCatalog.get_def(def_id)
	if def == null:
		_furniture_specs[def_id] = specs
		return specs
	var is_round := ROUND_FURNITURE.has(def_id)
	if InteriorKit.OBJECT_POSTS.has(def_id):
		var off := InteriorKit.object_offset(def_id)
		var post_specs := _measure_piece_specs(InteriorKit.CHAIN_POST_PIECE, true)
		for post_pos: Vector3 in InteriorKit.OBJECT_POSTS[def_id]:
			for ps in post_specs:
				(
					specs
					. append(
						{
							"center":
							(
								(ps["center"] as Vector2)
								+ Vector2(post_pos.x + off.x, post_pos.z + off.z)
							),
							"size": ps["size"],
							"feather": ps["feather"],
							"alpha": ps["alpha"],
						}
					)
				)
		_furniture_specs[def_id] = specs
		return specs
	var node := BuildView.make_object_node(def, null)
	specs = _measure_node_specs(node, is_round)
	node.free()
	_furniture_specs[def_id] = specs
	return specs


static func _measure_piece_specs(piece: String, is_round: bool) -> Array[Dictionary]:
	var node := InteriorKit.instantiate(piece)
	var specs := _measure_node_specs(node, is_round)
	node.free()
	return specs


static func _measure_node_specs(root: Node3D, is_round: bool) -> Array[Dictionary]:
	var merged := AABB()
	var has_floor := false
	var fallback := AABB()
	var has_any := false
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := _relative_transform(mi, root)
		var box := xf * mi.mesh.get_aabb()
		fallback = box if not has_any else fallback.merge(box)
		has_any = true
		if box.position.y < FLOOR_MESH_Y_CUTOFF:
			merged = box if not has_floor else merged.merge(box)
			has_floor = true
	if not has_any:
		return []
	var chosen := merged if has_floor else fallback
	var pad := FURNITURE_OUTSET * 0.7 if is_round else FURNITURE_OUTSET
	var w := maxf(chosen.size.x + pad, 0.30)
	var d := maxf(chosen.size.z + pad, 0.30)
	if is_round:
		var side := maxf(w, d)
		w = side
		d = side
	var feather := minf(w, d) * 0.5 if is_round else minf(FURNITURE_FEATHER, minf(w, d) * 0.5)
	return [
		{
			"center":
			Vector2(
				chosen.position.x + chosen.size.x * 0.5, chosen.position.z + chosen.size.z * 0.5
			),
			"size": Vector2(w, d),
			"feather": feather,
			"alpha": 1.0,
		}
	]


static func sync_passengers(
	grid: BuildGrid,
	nodes: Dictionary,
	cur: Dictionary,
	props: CarryOnProps,
	checked_bags: CheckedSuitcaseViews,
	ghosts: RelocationGhosts,
	batch: MultiMeshInstance3D,
	build_batch: bool,
) -> void:
	var floor_y := grid.origin.y if grid != null else 0.0
	var count := 0
	for id in nodes:
		var node: Node3D = nodes[id]
		var pos: Vector3 = node.position if build_batch else (cur.get(id, node.position) as Vector3)
		var indoor := grid != null and grid.is_indoor(grid.world_to_cell(pos))
		set_indoor_shadow(node, indoor)
		if (
			build_batch
			and indoor
			and node.visible
			and not bool(node.get_meta(&"seated", false))
			and pos.y <= floor_y + ELEVATED_CUTOFF_M
		):
			count = _push_circle(count, Vector3(pos.x, floor_y + CONTACT_Y, pos.z), CHAR_DIAMETER)
		count = _sync_passenger_bags(
			id, pos, indoor, grid, floor_y, props, checked_bags, build_batch, count
		)
	if ghosts != null:
		for ghost in ghosts.get_children():
			if ghost is Node3D:
				var gnode := ghost as Node3D
				var g_in := grid != null and grid.is_indoor(grid.world_to_cell(gnode.position))
				set_indoor_shadow(gnode, g_in)
	if build_batch:
		_apply_circle_batch(batch, count)


static func _push_circle(count: int, pos: Vector3, diameter: float) -> int:
	if count < _circle_pos.size():
		_circle_pos[count] = pos
		_circle_diam[count] = diameter
	else:
		_circle_pos.append(pos)
		_circle_diam.append(diameter)
	return count + 1


static func _apply_circle_batch(mmi: MultiMeshInstance3D, count: int) -> void:
	_last_circle_count = count
	if mmi == null or mmi.multimesh == null:
		return
	var mm := mmi.multimesh
	if count == 0:
		if mm.visible_instance_count == 0 and not mmi.visible:
			return
		mm.visible_instance_count = 0
		mmi.visible = false
		mmi.remove_meta(&"_cs_cpos")
		mmi.remove_meta(&"_cs_cdiam")
		batch_uploads += 1
		return
	var prev_pos: PackedVector3Array = mmi.get_meta(&"_cs_cpos", PackedVector3Array())
	var prev_diam: PackedFloat64Array = mmi.get_meta(&"_cs_cdiam", PackedFloat64Array())
	if (
		mmi.visible
		and mm.visible_instance_count == count
		and prev_pos.size() == count
		and prev_diam.size() == count
	):
		var same := true
		for i in count:
			if prev_pos[i] != _circle_pos[i] or prev_diam[i] != _circle_diam[i]:
				same = false
				break
		if same:
			return
	if mm.instance_count < count:
		mm.instance_count = maxi(count * 2, 16)
	prev_pos.resize(count)
	prev_diam.resize(count)
	for i in count:
		var diam := _circle_diam[i]
		var pos := _circle_pos[i]
		prev_pos[i] = pos
		prev_diam[i] = diam
		var basis: Basis
		var custom: Color
		if diam == CHAR_DIAMETER:
			basis = _char_basis
			custom = _char_custom
		elif diam == BAG_DIAMETER:
			basis = _bag_basis
			custom = _bag_custom
		else:
			basis = Basis.from_scale(Vector3(diam, 1.0, diam))
			custom = Color(diam, diam, diam * 0.5, 1.0)
		mm.set_instance_transform(i, Transform3D(basis, pos))
		mm.set_instance_custom_data(i, custom)
	mmi.set_meta(&"_cs_cpos", prev_pos)
	mmi.set_meta(&"_cs_cdiam", prev_diam)
	mm.visible_instance_count = count
	mmi.visible = true
	batch_uploads += 1


static func _sync_passenger_bags(
	id: int,
	pax_pos: Vector3,
	pax_indoor: bool,
	grid: BuildGrid,
	floor_y: float,
	props: CarryOnProps,
	checked_bags: CheckedSuitcaseViews,
	build_batch: bool,
	count: int,
) -> int:
	var bag_node := checked_bags.node_for(id) if checked_bags != null else null
	if bag_node != null:
		var is_roller := bool(bag_node.get_meta(&"is_roller", false))
		var bpos := bag_node.position if build_batch else pax_pos
		var bag_in := (
			pax_indoor
			if not build_batch or not is_roller or bpos == Vector3.ZERO
			else (grid != null and grid.is_indoor(grid.world_to_cell(bpos)))
		)
		set_indoor_shadow(bag_node, bag_in)
		if (
			build_batch
			and bag_in
			and bag_node.visible
			and is_roller
			and bpos != Vector3.ZERO
			and bpos.y <= floor_y + FLOOR_BAG_CUTOFF_M
		):
			count = _push_circle(count, Vector3(bpos.x, floor_y + CONTACT_Y, bpos.z), BAG_DIAMETER)
	if props == null or not props._held.has(id):
		return count
	var held: Dictionary = props._held[id]
	if held.is_empty():
		return count
	var tray := held.get("tray") as Node3D
	if tray != null:
		var tpos := tray.position if build_batch else pax_pos
		var tray_in := (
			pax_indoor
			if not build_batch or tpos == Vector3.ZERO
			else (grid != null and grid.is_indoor(grid.world_to_cell(tpos)))
		)
		set_indoor_shadow(tray, tray_in)
	if not held.has("bags"):
		return count
	var bags: Array = held["bags"]
	var homes: Array = held["homes"] if held.has("homes") else []
	for i in bags.size():
		var bag_rec := bags[i] as Dictionary
		var bnode := bag_rec.get("node") as Node3D
		if bnode == null:
			continue
		var home := int(homes[i]) if i < homes.size() else -1
		var carry := int(bag_rec.get("carry", -1))
		var is_pull := home == SecurityLooks.Home.HAND and carry == SecurityLooks.Carry.PULL
		var is_floor := home == SecurityLooks.Home.FLOOR
		var cpos := bnode.position if build_batch else pax_pos
		var c_in := (
			pax_indoor
			if (
				not build_batch
				or (home == SecurityLooks.Home.HAND and not is_pull)
				or cpos == Vector3.ZERO
			)
			else (grid != null and grid.is_indoor(grid.world_to_cell(cpos)))
		)
		set_indoor_shadow(bnode, c_in)
		if (
			build_batch
			and c_in
			and bnode.visible
			and (is_floor or is_pull)
			and cpos != Vector3.ZERO
			and cpos.y <= floor_y + FLOOR_BAG_CUTOFF_M
		):
			count = _push_circle(count, Vector3(cpos.x, floor_y + CONTACT_Y, cpos.z), BAG_DIAMETER)
	return count


static func _relative_transform(node: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != root:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


static func _collect_shadow_meshes(root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for child in root.find_children("*", "MeshInstance3D", true, false):
		if _inside_excluded_subtree(child, root):
			continue
		out.append(child as MeshInstance3D)
	return out


static func _inside_excluded_subtree(node: Node, root: Node) -> bool:
	var cur: Node = node
	while cur != null and cur != root:
		if cur.name == "ShowerFoam":
			return true
		cur = cur.get_parent()
	return false


static func _get_quad_mesh() -> PlaneMesh:
	if _quad_mesh == null:
		_quad_mesh = PlaneMesh.new()
		_quad_mesh.size = Vector2.ONE
	return _quad_mesh


static func _get_material() -> ShaderMaterial:
	if _material == null:
		var shader := load(SHADER_PATH) as Shader
		_material = ShaderMaterial.new()
		_material.shader = shader
		_material.render_priority = RENDER_PRIORITY
	return _material
