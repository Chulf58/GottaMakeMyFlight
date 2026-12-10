class_name BuildView
extends Node3D
## Draws a BuildGrid with the interior kit (InteriorKit): floor tiles, walls
## and posts as one multimesh per kit mesh, one node per placed object. Walls
## facing the camera are cut down to a stub (WallCutaway), updated as the
## camera turns. A view only: it holds no state the grid does not have, and
## refresh() redraws from the grid. An entrance or exit door's piece stands
## on its back edge and drops with the cutaway like a door wall.

const WALL_HEIGHT := InteriorKit.WALL_HEIGHT
const WALL_THICKNESS := 0.14
const AREA_COLOR := Color(0.3, 0.42, 0.27)
## The build area plane sits under the floor tiles (their top is at 0, their
## underside at -0.04).
const AREA_Y := -0.05
## Wall and post pieces never cast outdoor sunlight shadows across the indoor
## floor when zoomed in; zoomed-out RoofView casts the building shadow.
const WALL_PIECES := [
	"wall",
	"wall_glass",
	InteriorKit.GLASS_KERB,
	"wall_door",
	InteriorKit.DOOR_KERB,
	InteriorKit.DOUBLE_DOOR_KERB,
	"wall_belt_hatch",
	"wall_post",
]
const INTERIOR_LIGHT_BUCKET_M := 6
const INTERIOR_LIGHT_HEIGHT := 4.4
const INTERIOR_LIGHT_RANGE := 13.5
const INTERIOR_LIGHT_ENERGY := 0.44
const INTERIOR_LIGHT_COLOR := Color(1.0, 0.84, 0.56)
const GLASS_GLOW_COLOR := Color(1.0, 0.82, 0.50)
const DAY_FLOOR_TINT := Color(1.0, 0.95, 0.86)
const NIGHT_FLOOR_TINT := Color(1.06, 0.96, 0.80)
## The kit's kind for each BuildGrid.WallKind that is a wall.
const KIT_WALL_KINDS := {
	BuildGrid.WallKind.PLAIN: InteriorKit.WallKind.PLAIN,
	BuildGrid.WallKind.GLASS: InteriorKit.WallKind.GLASS,
	BuildGrid.WallKind.DOOR: InteriorKit.WallKind.DOOR,
}

## The clear opening of an uncut door wall: half its width, from the jamb
## stubs a cut door keeps (InteriorKit), and the underside of its lintel.
const DOOR_OPENING_HALF := InteriorKit.JAMB_OFFSET - InteriorKit.JAMB_WIDTH / 2.0
const DOOR_OPENING_TOP := 2.24

## Def id -> pick_height(), worked out once from the kit piece.
static var _pick_heights: Dictionary = {}

## Turns walls facing the camera into stubs. Off draws every wall full.
var cutaway_enabled := true:
	set(value):
		cutaway_enabled = value
		_cutaway.reset()
		_draw_walls()
## The InteriorKit.WallKind of the wall on an edge, called as (cell, side)
## with the edge in WallCutaway.wall_edges form, for edges that have a wall.
## By default the grid's own kinds; a caller may supply others.
var wall_kind_source: Callable = grid_wall_kind
var floor_rebuilds := 0
var wall_rebuilds := 0

var _grid: BuildGrid
var _cutaway := WallCutaway.new()
var _batches: Dictionary = {}
## piece -> the transforms it was last drawn at.
var _drawn: Dictionary = {}
var _wall_edges: Array[Vector3i] = []
var _wall_kinds: Dictionary = {}
var _cut_edges: Dictionary = {}
var _area := MeshInstance3D.new()
var _object_nodes: Dictionary = {}
var _stall_nodes: Dictionary = {}
var _bin_nodes: Dictionary = {}
var _arch_nodes: Dictionary = {}
var _drawn_grid_id := 0
var _floor_version := -1
var _zone_version := -1
var _room_version := -1
var _wall_version := -1
var _enclosure_version := -1
var _wall_kind_source := Callable()
var _airside_bytes := PackedByteArray()
var _floor_batches: Dictionary = {}
var _floor_mats: Dictionary = {}
var _door_mats_root := Node3D.new()
var _door_mat_batches: Dictionary = {}
var _door_mat_bundles: Dictionary = {}
var _drawn_mats: Dictionary = {}
var _interior_lights_root := Node3D.new()
var _interior_lights: Array[OmniLight3D] = []
var _contact_shadows: MultiMeshInstance3D
var _cart_vis: Dictionary = {}
var _glass_night_mat: StandardMaterial3D
var _floor_night_mat: ShaderMaterial
var _night_glow := 0.0


## How tall an object type stands as drawn: the top of its kit piece's meshes,
## or the def's height when that is taller or the type has no piece. BuildMode
## picks objects up to this height, so a click on the top of a model finds it.
static func pick_height(def: BuildObjectDef) -> float:
	if _pick_heights.has(def.id):
		return _pick_heights[def.id]
	var top := def.height
	var piece := InteriorKit.object_piece(def.id)
	if piece != "":
		var lift := InteriorKit.object_offset(def.id).y
		for part in InteriorKit.meshes(piece):
			var bounds: AABB = (part[1] as Transform3D) * (part[0] as Mesh).get_aabb()
			top = maxf(top, bounds.end.y + lift)
	_pick_heights[def.id] = top
	return top


## How high the wall drawn on an edge (WallCutaway.wall_edges form) hides what
## is behind it: a full plain or door wall its whole height, a cut one its
## stub, a glass wall only its kerb, and an edge with no wall nothing.
func sight_height(edge: Vector3i) -> float:
	if not _wall_kinds.has(edge):
		return 0.0
	if _wall_kinds[edge] == InteriorKit.WallKind.GLASS:
		return InteriorKit.GLASS_KERB_TOP
	if _cut_edges.has(edge):
		return InteriorKit.STUB_HEIGHT
	return WALL_HEIGHT


## Whether the wall drawn on an edge hides a line of sight crossing it `along`
## metres from the wall's middle and `height` metres up. It hides what
## sight_height() says, except that an uncut door wall has a clear opening
## through its middle: DOOR_OPENING_HALF either side of the door axis, up to
## DOOR_OPENING_TOP (wall_door.glb: the leaves park beside it, the lintel is
## above it).
func sight_blocked(edge: Vector3i, along: float, height: float) -> bool:
	if height >= sight_height(edge):
		return false
	var door: bool = _wall_kinds.get(edge, -1) == InteriorKit.WallKind.DOOR
	var open: bool = door and not _cut_edges.has(edge)
	return not (open and absf(along) < DOOR_OPENING_HALF and height < DOOR_OPENING_TOP)


## The node for an object type, centred on its footprint at facing 0: the
## kit piece with its own materials, or with `material` on every mesh (for a
## ghost, the carried piece too). A type the kit has no piece for gets a
## placeholder box. A piece with an offset (InteriorKit.object_offset) goes
## under a plain root node.
static func make_object_node(def: BuildObjectDef, material: Material) -> Node3D:
	var piece := InteriorKit.object_piece(def.id)
	if piece == "":
		if def.id != RemoteStands.STAND_ID:
			push_warning("BuildView: no kit piece for '%s', drawing a box" % def.id)
		return _placeholder(def, material if material != null else _solid(def.color))
	var root := InteriorKit.instantiate(piece)
	InteriorKit.attach_mounted(root, def.id)
	var offset := InteriorKit.object_offset(def.id)
	if offset != Vector3.ZERO:
		var holder := Node3D.new()
		root.position = offset
		holder.add_child(root)
		root = holder
	root.name = str(def.id)
	if material != null:
		for mesh in root.find_children("*", "MeshInstance3D", true, false):
			(mesh as MeshInstance3D).material_override = material
	return root


## Where an object node goes: the middle of its footprint, turned by facing.
static func object_transform(grid: BuildGrid, cells: Array[Vector2i], facing: int) -> Transform3D:
	var centre := Vector3.ZERO
	for cell in cells:
		centre += grid.cell_to_world(cell)
	centre /= cells.size()
	return Transform3D(Basis(Vector3.UP, -facing * PI / 2.0), centre)


## The frame of a wall piece on an edge: on the edge's midpoint at height 0,
## its length along the edge.
static func wall_transform(grid: BuildGrid, cell: Vector2i, side: int) -> Transform3D:
	var step := BuildGrid.SIDE_STEP[side]
	var centre := grid.cell_to_world(cell) + Vector3(step.x * 0.5, 0.0, step.y * 0.5)
	var turn := PI / 2.0 if step.x != 0 else 0.0
	return Transform3D(Basis(Vector3.UP, turn), centre)


static func _placeholder(def: BuildObjectDef, material: Material) -> Node3D:
	var root := Node3D.new()
	root.name = str(def.id)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(def.size.x - 0.1, def.height, def.size.y - 0.1)
	var box := MeshInstance3D.new()
	box.mesh = mesh
	box.position = Vector3(0.0, def.height / 2.0, 0.0)
	box.material_override = material
	root.add_child(box)
	return root


static func _solid(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	return material


func _ready() -> void:
	_area.name = "BuildArea"
	_area.mesh = PlaneMesh.new()
	_area.material_override = _solid(AREA_COLOR)
	add_child(_area)
	_contact_shadows = ContactShadow.make_batch("ContactShadows")
	add_child(_contact_shadows)
	_interior_lights_root.name = "InteriorLights"
	add_child(_interior_lights_root)
	_door_mats_root.name = "DoorMats"
	add_child(_door_mats_root)
	if _grid != null:
		_rebuild_interior_lights()
		_rebuild_contact_shadows()


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		update_cutaway(camera.global_basis.z)
	if not _cart_vis.is_empty() and _cart_visibility_changed():
		_rebuild_contact_shadows()


## Points the cutaway at a camera whose direction toward the eye is
## `toward_eye`, and redraws the walls when that changes which walls drop.
func update_cutaway(toward_eye: Vector3) -> void:
	if cutaway_enabled and _cutaway.update(toward_eye):
		_draw_walls()


## The kit kind of the grid's wall on an edge that has one.
func grid_wall_kind(cell: Vector2i, side: int) -> int:
	if _grid.has_belt_hatch(cell, side):
		return InteriorKit.WallKind.BELT_HATCH
	return KIT_WALL_KINDS[_grid.wall_kind(cell, side)]


func object_node_count() -> int:
	return _object_nodes.size()


## The node drawing a placed object, or null.
func object_node(object_id: int) -> Node3D:
	return _object_nodes.get(object_id)


## Object ids of the placed toilet_stall nodes currently drawn.
func stall_ids() -> Array[int]:
	var ids: Array[int] = []
	ids.assign(_stall_nodes.keys())
	return ids


## Updates every placed toilet_stall node's inward doors from `sim` and `alpha`.
func sync_stall_doors(sim: PassengerSim, alpha: float) -> void:
	for stall_id: int in _stall_nodes:
		StallDoors.apply(_stall_nodes[stall_id], StallDoors.open_weight(sim, stall_id, alpha))


## Updates confiscation bin prop meshes and security arch beacon strobes from `sim` and `alpha`.
func sync_security(sim: PassengerSim, alpha: float) -> void:
	if sim == null or sim.security == null:
		return
	_sync_bin_props(sim)
	_sync_arch_beacons(sim, alpha)
	for arch_id: int in _arch_nodes:
		_sync_arch_badge(_arch_nodes[arch_id], sim.layout.security_lanes.is_fast_track(arch_id))


func _sync_bin_props(sim: PassengerSim) -> void:
	for bin_id: int in _bin_nodes:
		var bin_node: Node3D = _bin_nodes[bin_id]
		var items: Array[int] = sim.security.bins.items(bin_id)
		if bin_node.has_meta("drawn_items") and bin_node.get_meta("drawn_items") == items:
			continue
		bin_node.set_meta("drawn_items", items.duplicate())
		for i in SecurityRuntime.MAX_BIN_HISTORY:
			var mount := bin_node.find_child("Mount_Prop_%02d" % i, true, false) as Node3D
			if mount == null:
				continue
			for child in mount.get_children():
				mount.remove_child(child)
				child.free()
			if i < items.size():
				var prop := InteriorKit.instantiate(
					SecuritySearchReasons.contraband_piece(items[i])
				)
				if prop != null:
					prop.name = "ContrabandProp"
					mount.add_child(prop)
		if ContactShadow.is_node_indoor(bin_node):
			ContactShadow.set_indoor_shadow(bin_node, true, true)


func _sync_arch_beacons(sim: PassengerSim, alpha: float) -> void:
	var strobe_red := int(floor((float(sim.tick) + alpha) * 0.4)) % 2 == 0
	for arch_id: int in _arch_nodes:
		var arch_node: Node3D = _arch_nodes[arch_id]
		var lamp := arch_node.find_child("Arch_Lamp", true, false) as MeshInstance3D
		if lamp == null:
			lamp = _make_arch_lamp(arch_node)
			if ContactShadow.is_node_indoor(arch_node):
				ContactShadow.set_indoor_shadow(arch_node, true, true)
		var mat := (
			(lamp.get_meta("beacon_mat") as StandardMaterial3D)
			if lamp.has_meta("beacon_mat")
			else null
		)
		if mat == null:
			mat = StandardMaterial3D.new()
			lamp.set_meta("beacon_mat", mat)
			lamp.material_override = mat
		var alarm_active := false
		for pid: int in sim.security.record_of(arch_id).get("admitted", []):
			var pax := sim.get_passenger(pid)
			if pax != null and pax.security_phase == SecurityRuntime.Phase.BODY_CHECK:
				alarm_active = true
				break
		if alarm_active:
			var col := Color(0.95, 0.14, 0.14) if strobe_red else Color(1.0, 0.72, 0.08)
			mat.albedo_color = col
			mat.emission_enabled = true
			mat.emission = col
			mat.emission_energy_multiplier = 1.8
		elif sim.security.is_lane(arch_id) and (sim.staff == null or sim.staff.is_open(arch_id)):
			var clear_col := Color(0.18, 0.85, 0.34)
			mat.albedo_color = clear_col
			mat.emission_enabled = true
			mat.emission = clear_col
			mat.emission_energy_multiplier = 0.8
		else:
			mat.albedo_color = Color(0.35, 0.40, 0.46)
			mat.emission_enabled = false


static func _make_arch_lamp(arch_node: Node3D) -> MeshInstance3D:
	var lamp := MeshInstance3D.new()
	lamp.name = "Arch_Lamp"
	var box := BoxMesh.new()
	box.size = Vector3(0.165, 0.085, 0.03)
	lamp.mesh = box
	# Matches build_security_kit.py Arch_Lamp (-0.08..0.08, -0.34..-0.32, 2.27..2.35).
	lamp.position = Vector3(0.0, 2.31, 0.335)
	arch_node.add_child(lamp)
	return lamp


static func _sync_arch_badge(arch_node: Node3D, fast_track: bool) -> void:
	var existing := arch_node.get_node_or_null("FastTrackBadge") as Node3D
	if not fast_track:
		if existing != null:
			arch_node.remove_child(existing)
			existing.free()
		return
	if existing != null:
		return
	var badge := Node3D.new()
	badge.name = "FastTrackBadge"
	badge.position = Vector3(0.0, 2.48, 0.0)
	var bar := MeshInstance3D.new()
	bar.name = "FastTrackBar"
	var box := BoxMesh.new()
	box.size = Vector3(0.76, 0.14, 0.18)
	bar.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.98, 0.78, 0.16)
	mat.emission_enabled = true
	mat.emission = Color(0.95, 0.72, 0.12)
	mat.emission_energy_multiplier = 0.45
	bar.material_override = mat
	badge.add_child(bar)
	var label_text := TranslationServer.translate("Fast-Track")
	for side in [1.0, -1.0]:
		var label := CaptionFont.apply(Label3D.new())
		label.name = "FastTrackLabel" if side > 0.0 else "FastTrackLabelBack"
		label.text = label_text
		label.font_size = 24
		label.pixel_size = 0.005
		label.modulate = Color(0.14, 0.1, 0.04)
		label.outline_size = 0
		label.position = Vector3(0.0, 0.0, 0.095 * side)
		if side < 0.0:
			label.rotation.y = PI
		badge.add_child(label)
	arch_node.add_child(badge)
	if ContactShadow.is_node_indoor(arch_node):
		ContactShadow.set_indoor_shadow(arch_node, true, true)


## Edges (WallCutaway.wall_edges form) drawn as stubs right now.
func cut_edges() -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	result.assign(_cut_edges.keys())
	return result


## How many instances of each kit piece are drawn, keyed by piece name.
func piece_counts() -> Dictionary:
	var counts := {}
	for piece in _batches:
		var batch: Array = _batches[piece]
		counts[piece] = (batch[0] as MultiMeshInstance3D).multimesh.instance_count
	if not _floor_batches.is_empty():
		var floor_total := 0
		for bucket: StringName in _floor_batches:
			var batch: Array = _floor_batches[bucket]
			if not batch.is_empty():
				floor_total += (batch[0] as MultiMeshInstance3D).multimesh.instance_count
		counts["floor_tile"] = floor_total
	return counts


## Where each instance of a piece is drawn, in the piece frame, for checks.
## (Read back from the multimesh, a headless run would give identities.)
func piece_transforms(piece: String) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	result.assign(_drawn.get(piece, []))
	return result


func refresh(grid: BuildGrid) -> void:
	var new_grid := grid.grid_id() != _drawn_grid_id
	var floor_ver := grid.floor_version()
	var zone_ver := grid.zone_version()
	var room_ver := grid.room_version()
	var wall_ver := grid.wall_version()
	var enc_ver := grid.enclosure_version()
	var floor_struct_dirty := new_grid or floor_ver != _floor_version
	var floor_dirty := floor_struct_dirty or zone_ver != _zone_version or room_ver != _room_version
	var wall_dirty := new_grid or wall_ver != _wall_version or wall_kind_source != _wall_kind_source
	var enc_dirty := new_grid or enc_ver != _enclosure_version
	_grid = grid
	_drawn_grid_id = grid.grid_id()
	if new_grid:
		for object_id: int in _object_nodes.keys():
			(_object_nodes[object_id] as Node3D).queue_free()
		_object_nodes.clear()
		_stall_nodes.clear()
		_bin_nodes.clear()
		_arch_nodes.clear()
		_cart_vis.clear()
	if floor_struct_dirty:
		(_area.mesh as PlaneMesh).size = Vector2(grid.size)
		_area.position = grid.origin + Vector3(grid.size.x / 2.0, AREA_Y, grid.size.y / 2.0)
		# On the terminal site the ground is the site's paving on owned plots and
		# grass on the rest (OwnedPaving); the area plane would lie over that grass
		# as a dark slab (decision site-paving-covers-only-the-owned-land-plots-and-
		# grows-as-ea).
		_area.visible = not grid is SiteGrid
	if wall_dirty:
		_wall_edges = WallCutaway.wall_edges(grid)
		_wall_kinds.clear()
		for edge in _wall_edges:
			_wall_kinds[edge] = wall_kind_source.call(Vector2i(edge.x, edge.y), edge.z)
		_wall_version = wall_ver
		_wall_kind_source = wall_kind_source
	var sync_flags := _sync_objects(enc_dirty)
	var doors_changed := bool(sync_flags[0])
	var objects_changed := bool(sync_flags[1])
	_sync_all_arch_badges()
	_enclosure_version = enc_ver
	var airside_check_needed := (
		floor_struct_dirty or wall_dirty or enc_dirty or doors_changed or objects_changed
	)
	if floor_dirty or airside_check_needed:
		var next_airside := _airside_bytes
		if airside_check_needed or next_airside.size() != grid.size.x * grid.size.y:
			next_airside = FloorCoding.airside_display_bytes(grid)
		if floor_dirty or next_airside != _airside_bytes:
			_draw_floors(next_airside)
			_floor_version = floor_ver
			_zone_version = zone_ver
			_room_version = room_ver
			_airside_bytes = next_airside
		else:
			_airside_bytes = next_airside
	if new_grid or doors_changed:
		_draw_door_mats()
	if floor_struct_dirty or wall_dirty or doors_changed:
		_draw_walls()
		_rebuild_interior_lights()
	if enc_dirty or objects_changed:
		_rebuild_contact_shadows()


func set_night_glow(strength: float) -> void:
	_night_glow = clampf(strength, 0.0, 1.0)
	_apply_night_glow()


func night_glow() -> float:
	return _night_glow


func wall_batch_instances() -> Array[MultiMeshInstance3D]:
	var out: Array[MultiMeshInstance3D] = []
	for piece: String in WALL_PIECES:
		if _batches.has(piece):
			for inst in _batches[piece]:
				if inst is MultiMeshInstance3D:
					out.append(inst as MultiMeshInstance3D)
	return out


func _sync_all_arch_badges() -> void:
	if _grid == null or _arch_nodes.is_empty():
		return
	var lanes := _grid.recognised_lanes()
	for arch_id: int in _arch_nodes:
		_sync_arch_badge(_arch_nodes[arch_id], lanes.is_fast_track(arch_id))


func _draw_floors(airside_bytes: PackedByteArray) -> void:
	floor_rebuilds += 1
	var all_transforms: Array[Transform3D] = []
	var by_bucket: Dictionary = {}
	for y in _grid.size.y:
		for x in _grid.size.x:
			var cell := Vector2i(x, y)
			if _grid.floor_at(cell) == BuildGrid.FLOOR_NONE:
				continue
			var at := Transform3D(Basis.IDENTITY, _grid.cell_to_world(cell))
			all_transforms.append(at)
			var bucket := FloorCoding.bucket_for(_grid, cell, airside_bytes)
			if not by_bucket.has(bucket):
				by_bucket[bucket] = []
			(by_bucket[bucket] as Array).append(at)
	_drawn["floor_tile"] = all_transforms
	_ensure_floor_batch(&"landside")
	for bucket: StringName in by_bucket:
		_ensure_floor_batch(bucket)
	var parts := InteriorKit.meshes("floor_tile")
	for bucket: StringName in _floor_batches:
		var list: Array = by_bucket.get(bucket, [])
		var batch: Array = _floor_batches[bucket]
		for i in parts.size():
			var mmi := batch[i] as MultiMeshInstance3D
			mmi.multimesh.instance_count = list.size()
			mmi.visible = not list.is_empty()
			for k in list.size():
				mmi.multimesh.set_instance_transform(k, list[k] * parts[i][1])


func _ensure_floor_batch(bucket: StringName) -> Array:
	if _floor_batches.has(bucket):
		return _floor_batches[bucket]
	var batch := []
	for part in InteriorKit.meshes("floor_tile"):
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = part[0]
		var instance := MultiMeshInstance3D.new()
		instance.name = "FloorBatch_%s_%d" % [bucket, batch.size()]
		instance.multimesh = multimesh
		if part[0] is Mesh:
			var fmesh := part[0] as Mesh
			if fmesh.get_surface_count() > 0:
				var fmat := fmesh.surface_get_material(0)
				if fmat is ShaderMaterial:
					var bmat := (
						(
							_floor_mats.get(bucket) as ShaderMaterial
							if _floor_mats.has(bucket)
							else (fmat as ShaderMaterial).duplicate()
						)
						as ShaderMaterial
					)
					_floor_mats[bucket] = bmat
					if bucket == &"landside" and _floor_night_mat == null:
						_floor_night_mat = bmat
					instance.material_override = bmat
		add_child(instance)
		batch.append(instance)
	_floor_batches[bucket] = batch
	_apply_night_glow()
	return batch


func _draw_door_mats() -> void:
	if _door_mats_root.get_parent() == null:
		add_child(_door_mats_root)
	var by_door: Dictionary = {}
	for door_id: StringName in FloorCoding.MAT_DOOR_IDS:
		by_door[door_id] = [] as Array[Transform3D]
	if _grid != null:
		for object_id: int in _object_nodes:
			var record: Dictionary = (_object_nodes[object_id] as Node3D).get_meta("record")
			var def_id := StringName(record["def"])
			if not FloorCoding.is_mat_door(def_id):
				continue
			var xf := FloorCoding.door_mat_transform(_grid, record["anchor"], record["facing"])
			(by_door[def_id] as Array[Transform3D]).append(xf)
	for door_id: StringName in FloorCoding.MAT_DOOR_IDS:
		var list: Array[Transform3D] = by_door[door_id]
		_drawn_mats[door_id] = list
		if list.is_empty() and not _door_mat_batches.has(door_id):
			continue
		var mmi := _ensure_door_mat_batch(door_id)
		mmi.multimesh.instance_count = list.size()
		mmi.visible = not list.is_empty()
		for k in list.size():
			mmi.multimesh.set_instance_transform(k, list[k])


func _ensure_door_mat_batch(door_id: StringName) -> MultiMeshInstance3D:
	if _door_mat_batches.has(door_id):
		return _door_mat_batches[door_id] as MultiMeshInstance3D
	var bundle := FloorCoding.make_view_mat_bundle(door_id)
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = bundle["mesh"] as ArrayMesh
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "DoorMat_%s" % door_id
	mmi.multimesh = multimesh
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_door_mats_root.add_child(mmi)
	_door_mat_batches[door_id] = mmi
	_door_mat_bundles[door_id] = bundle
	_apply_night_glow()
	return mmi


func _draw_walls() -> void:
	if _grid == null:
		return
	wall_rebuilds += 1
	_cut_edges.clear()
	for edge in _wall_edges:
		if _cutaway.is_cut(_grid, Vector2i(edge.x, edge.y), edge.z):
			_cut_edges[edge] = true
	# A door's leaves park over the walls beside it, so it drops with them.
	for edge in _wall_edges:
		if _wall_kinds[edge] == InteriorKit.WallKind.DOOR:
			for beside in WallCutaway.inline_neighbours(edge):
				if _cut_edges.has(beside):
					_cut_edges[edge] = true
	var placed := {}
	_draw_door_objects(placed)
	var full := {}
	for edge in _wall_edges:
		var cut := _cut_edges.has(edge)
		full[edge] = not cut
		var frame := wall_transform(_grid, Vector2i(edge.x, edge.y), edge.z)
		for part in InteriorKit.wall_parts(_wall_kinds[edge], cut):
			_place(placed, part[0], frame * part[1])
		if cut and _wall_kinds[edge] == InteriorKit.WallKind.DOOR:
			_place(placed, InteriorKit.DOOR_KERB, frame)
	var posts := WallCutaway.posts(_wall_edges, full)
	for vertex in posts:
		var at := _grid.origin + Vector3(vertex.x, 0.0, vertex.y)
		for part in InteriorKit.post_parts(not posts[vertex]):
			_place(placed, part[0], Transform3D(Basis.IDENTITY, at) * part[1])
	_fill(placed, WALL_PIECES)


## Entrance and exit doors: their piece hides and two jambs are drawn on the
## back edge when that edge, or a wall in line with it, is cut.
func _draw_door_objects(placed: Dictionary) -> void:
	for object_id in _object_nodes:
		# The record the node was drawn from: the grid may have changed since
		# the last refresh().
		var record: Dictionary = (_object_nodes[object_id] as Node3D).get_meta("record")
		var def_id := StringName(record["def"])
		if not BuildCatalog.is_any_door(def_id):
			continue
		if def_id == BuildCatalog.AIRSIDE_EXIT_ID or BuildCatalog.is_bay_door(def_id):
			(_object_nodes[object_id] as Node3D).visible = true
			continue
		var anchor: Vector2i = record["anchor"]
		var out := BuildObjectDef.rotate_offset(Vector2i(0, -1), record["facing"])
		var side := BuildGrid.SIDE_STEP.find(out)
		var edges: Array[Vector3i] = []
		var cut := false
		for dc: Vector2i in DoorPlacement.door_cells(def_id, anchor, record["facing"]):
			var e := _edge_key(dc, side)
			edges.append(e)
			cut = cut or _cutaway.is_cut(_grid, dc, side)
			for beside in WallCutaway.inline_neighbours(e):
				cut = cut or _cut_edges.has(beside)
		(_object_nodes[object_id] as Node3D).visible = not cut
		if not cut:
			continue
		for e in edges:
			_cut_edges[e] = true
		if def_id == BuildCatalog.DOUBLE_ENTRANCE_ID:
			var cells := DoorPlacement.door_cells(def_id, anchor, record["facing"])
			var centre := Vector3.ZERO
			for c: Vector2i in cells:
				centre += _grid.cell_to_world(c)
			centre = centre / float(cells.size()) + Vector3(out.x * 0.5, 0.0, out.y * 0.5)
			var door_frame := Transform3D(
				Basis(Vector3.UP, -float(record["facing"]) * PI / 2.0), centre
			)
			var jamb := Basis.from_scale(Vector3(0.11, InteriorKit.STUB_HEIGHT / WALL_HEIGHT, 1.0))
			_place(placed, "wall", door_frame * Transform3D(jamb, Vector3(-0.945, 0.0, 0.0)))
			_place(placed, "wall", door_frame * Transform3D(jamb, Vector3(0.945, 0.0, 0.0)))
			_place(placed, InteriorKit.DOUBLE_DOOR_KERB, door_frame)
		else:
			var frame := wall_transform(_grid, anchor, side)
			for part in InteriorKit.wall_parts(InteriorKit.WallKind.DOOR, true):
				_place(placed, part[0], frame * part[1])
			var door_frame := Transform3D(
				Basis(Vector3.UP, -float(record["facing"]) * PI / 2.0), frame.origin
			)
			_place(placed, InteriorKit.DOOR_KERB, door_frame)


## An edge in WallCutaway.wall_edges form: north or west of a cell, or south
## of the last row, east of the last column.
func _edge_key(cell: Vector2i, side: int) -> Vector3i:
	if side == BuildGrid.Side.SOUTH and cell.y + 1 < _grid.size.y:
		return Vector3i(cell.x, cell.y + 1, BuildGrid.Side.NORTH)
	if side == BuildGrid.Side.EAST and cell.x + 1 < _grid.size.x:
		return Vector3i(cell.x + 1, cell.y, BuildGrid.Side.WEST)
	return Vector3i(cell.x, cell.y, side)


func _place(placed: Dictionary, piece: String, at: Transform3D) -> void:
	if not placed.has(piece):
		placed[piece] = []
	placed[piece].append(at)


func _sync_objects(enc_dirty: bool) -> Array[bool]:
	var doors_changed := false
	var objects_changed := false
	var live := _grid.object_ids()
	for object_id in _object_nodes.keys():
		var node: Node3D = _object_nodes[object_id]
		if not live.has(object_id) or node.get_meta("record") != _grid.get_object(object_id):
			var rec_def := StringName(node.get_meta("record")["def"])
			if BuildCatalog.is_any_door(rec_def):
				doors_changed = true
			node.queue_free()
			_object_nodes.erase(object_id)
			_stall_nodes.erase(object_id)
			_bin_nodes.erase(object_id)
			_arch_nodes.erase(object_id)
			_cart_vis.erase(object_id)
			objects_changed = true
		elif enc_dirty:
			var existing_rec: Dictionary = node.get_meta("record")
			var existing_id := StringName(existing_rec["def"])
			if not BuildCatalog.is_any_door(existing_id):
				var edef := BuildCatalog.get_def(existing_id)
				ContactShadow.set_indoor_shadow(node, _is_record_indoor(existing_rec, edef), true)
	for object_id in live:
		if _object_nodes.has(object_id):
			continue
		var record := _grid.get_object(object_id)
		var def_id := StringName(record["def"])
		if BuildCatalog.is_any_door(def_id):
			doors_changed = true
		var def := BuildCatalog.get_def(def_id)
		var created := make_object_node(def, null)
		InteriorDressing.dress_object(created, def_id, object_id)
		created.set_meta("record", record)
		created.transform = object_transform(
			_grid, def.footprint(record["anchor"], record["facing"]), record["facing"]
		)
		if BuildCatalog.is_any_door(def_id):
			_disable_door_shadows_and_bind_glass(created)
		else:
			ContactShadow.set_indoor_shadow(created, _is_record_indoor(record, def))
		if def_id == &"toilet_stall":
			StallDoors.apply(created, 0.0)
			_stall_nodes[object_id] = created
		elif def_id == SecurityLanes.CONFISCATION_BIN:
			_bin_nodes[object_id] = created
		elif def_id == SecurityLanes.ARCH:
			_arch_nodes[object_id] = created
		elif def_id == BaggageSim.CART_DEF:
			_cart_vis[object_id] = created.visible
		add_child(created)
		_object_nodes[object_id] = created
		objects_changed = true
	return [doors_changed, objects_changed]


func _is_record_indoor(record: Dictionary, def: BuildObjectDef) -> bool:
	if _grid == null or def == null:
		return false
	for cell in def.footprint(record["anchor"], record["facing"]):
		if _grid.is_indoor(cell):
			return true
	return false


func _cart_visibility_changed() -> bool:
	var changed := false
	for cart_id: int in _cart_vis.keys():
		var node: Node3D = _object_nodes.get(cart_id)
		if node == null or not is_instance_valid(node):
			_cart_vis.erase(cart_id)
			changed = true
			continue
		if bool(_cart_vis[cart_id]) != node.visible:
			_cart_vis[cart_id] = node.visible
			changed = true
	return changed


func _rebuild_contact_shadows() -> void:
	if _contact_shadows == null or _grid == null:
		return
	var entries: Array[Dictionary] = []
	var floor_y := _grid.origin.y + ContactShadow.CONTACT_Y
	for object_id in _object_nodes:
		var node: Node3D = _object_nodes[object_id]
		if not is_instance_valid(node) or not node.visible:
			continue
		var record: Dictionary = node.get_meta("record")
		var def_id := StringName(record["def"])
		var def := BuildCatalog.get_def(def_id)
		if not _is_record_indoor(record, def):
			continue
		var yaw := -float(record["facing"]) * PI / 2.0
		ContactShadow.append_furniture_entries(entries, def_id, node.transform.origin, yaw, floor_y)
	ContactShadow.apply_batch(_contact_shadows, entries)


## Sets the instances of each named piece from `placed` (piece -> transforms
## in the piece's frame); a piece missing from `placed` draws none.
func _fill(placed: Dictionary, pieces: Array) -> void:
	for piece in pieces:
		var transforms: Array = placed.get(piece, [])
		_drawn[piece] = transforms
		var batch := _batch(piece)
		var parts := InteriorKit.meshes(piece)
		for i in parts.size():
			var multimesh := (batch[i] as MultiMeshInstance3D).multimesh
			multimesh.instance_count = transforms.size()
			for k in transforms.size():
				multimesh.set_instance_transform(k, transforms[k] * parts[i][1])


## The multimesh instances of a piece, one per mesh in it, made on first use.
func _batch(piece: String) -> Array:
	if _batches.has(piece):
		return _batches[piece]
	var batch := []
	var disable_shadows := WALL_PIECES.has(piece)
	for part in InteriorKit.meshes(piece):
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = part[0]
		var instance := MultiMeshInstance3D.new()
		instance.name = "%s_%d" % [piece, batch.size()]
		instance.multimesh = multimesh
		if disable_shadows:
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if (
			(
				piece == "wall_glass"
				or piece == InteriorKit.DOOR_KERB
				or piece == InteriorKit.DOUBLE_DOOR_KERB
			)
			and part[0] is Mesh
		):
			var mesh := part[0] as Mesh
			if mesh.get_surface_count() > 0:
				var mat := mesh.surface_get_material(0)
				if _is_glass_material(mat):
					instance.material_override = _ensure_glass_night_mat(mat as StandardMaterial3D)
		add_child(instance)
		batch.append(instance)
	_batches[piece] = batch
	_apply_night_glow()
	return batch


func _disable_door_shadows_and_bind_glass(door_root: Node3D) -> void:
	for child in door_root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh == null:
			continue
		for surface in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(surface)
			if _is_glass_material(mat):
				mi.set_surface_override_material(
					surface, _ensure_glass_night_mat(mat as StandardMaterial3D)
				)


static func _is_glass_material(mat: Material) -> bool:
	if not mat is StandardMaterial3D:
		return false
	return mat.resource_name == "TP_Glass_1A_D" or mat.resource_path.ends_with("tp_glass.tres")


func _ensure_glass_night_mat(base: StandardMaterial3D) -> StandardMaterial3D:
	if _glass_night_mat == null and base != null:
		_glass_night_mat = base.duplicate() as StandardMaterial3D
	return _glass_night_mat


func _rebuild_interior_lights() -> void:
	if _interior_lights_root == null:
		return
	for child in _interior_lights_root.get_children():
		_interior_lights_root.remove_child(child)
		child.free()
	_interior_lights.clear()
	if _grid == null:
		return
	var buckets := {}
	for y in _grid.size.y:
		for x in _grid.size.x:
			var cell := Vector2i(x, y)
			if not _grid.is_indoor(cell):
				continue
			@warning_ignore("integer_division")
			var key := Vector2i(x / INTERIOR_LIGHT_BUCKET_M, y / INTERIOR_LIGHT_BUCKET_M)
			if not buckets.has(key):
				buckets[key] = []
			buckets[key].append(_grid.cell_to_world(cell))
	for key: Vector2i in buckets:
		var pts: Array = buckets[key]
		var sum := Vector3.ZERO
		for pt: Vector3 in pts:
			sum += pt
		var center := sum / float(pts.size())
		var omni := OmniLight3D.new()
		omni.position = Vector3(center.x, _grid.origin.y + INTERIOR_LIGHT_HEIGHT, center.z)
		omni.light_color = INTERIOR_LIGHT_COLOR
		omni.omni_range = INTERIOR_LIGHT_RANGE
		omni.omni_attenuation = 0.55
		omni.shadow_enabled = false
		_interior_lights_root.add_child(omni)
		_interior_lights.append(omni)
	_apply_night_glow()


func _apply_night_glow() -> void:
	var lit := _night_glow > 0.005
	for omni in _interior_lights:
		if is_instance_valid(omni):
			omni.visible = lit
			omni.light_energy = INTERIOR_LIGHT_ENERGY * _night_glow
	if _glass_night_mat != null:
		_glass_night_mat.emission_enabled = lit
		_glass_night_mat.emission = GLASS_GLOW_COLOR
		_glass_night_mat.emission_energy_multiplier = 0.85 * _night_glow
		_glass_night_mat.albedo_color = Color(0.85, 0.85, 0.85, 0.29).lerp(
			Color(1.0, 0.90, 0.68, 0.48), _night_glow
		)
	var floor_base := DAY_FLOOR_TINT.lerp(NIGHT_FLOOR_TINT, _night_glow * 0.70)
	var floor_gain := 1.0 + 0.32 * _night_glow
	for bucket: StringName in _floor_mats:
		var fmat := _floor_mats[bucket] as ShaderMaterial
		if fmat != null:
			fmat.set_shader_parameter("albedo_tint", FloorCoding.bucket_tint(bucket) * floor_base)
			fmat.set_shader_parameter("light_gain", floor_gain)
	for door_id: StringName in _door_mat_bundles:
		FloorCoding.apply_mat_night_glow(_door_mat_bundles[door_id], door_id, _night_glow)
