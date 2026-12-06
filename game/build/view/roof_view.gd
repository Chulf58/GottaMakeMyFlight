class_name RoofView
extends Node3D
## Draws the roof of the player-built terminal: a flat toon roof over every
## indoor cell (BuildGrid.is_indoor) with an overhang and a fascia band round
## its edge, as one batched mesh (decision player-built-terminal-technical-
## design-site-plot-indoor-mask-passenger-eligibility, point 7). It is rebuilt
## when the grid's graph changes and the indoor cells changed with it, so a
## gap in the outer wall takes the roof off that building and closing it puts
## the roof back. View only: it changes no grid or path.
##
## The roof fades out as the camera zooms in and back as it zooms out
## (RoofCutaway, user ruling toon-terminal-roof-shows-from-far-away-and-fades-
## out-when-th), drawn as the shell roof's dither on the surface and its
## outline. It casts no shadow while it fades or is gone: the dither would run
## in the shadow pass too (anti-pattern a-screen-space-dither-dissolve-also-
## runs-in-the-shadow-pass).
##
## Shape, in the grid's frame: the top sits roof_height above the floor. Each
## outer edge of the indoor cells gets a top strip `overhang` wide outward, a
## soffit under it and a fascia face on its outer line from the top down
## fascia_depth. At a convex corner the north or south strip and both fascia
## faces run on by the overhang; at an inner corner the north or south strip
## and both fascia faces stop short by it, so no two faces overlap. The
## colours are texels of the Toon palette atlas: a slate blue-grey top that
## stands apart from the site's pale paving and a light concrete fascia
## (user ruling player-built-terminal-roof-tall-5-2-m-roof-with-the-facade-f:
## tall 5.2 m roof, the 2.9 m facade band, a contrasting colour).
##
## Rooftop details: textured Toon City air-conditioning units and turbine vents
## stand on cells chosen by a fixed hash (detail_kind()), only where every cell
## within DETAIL_MARGIN is roofed, in a child RoofDetails node that hides cleanly
## during cutaway fade.
##
## Like BuildView it draws in world space, so it sits at the world origin.

enum Detail { NONE, AIR_CON, VENT }

const ROOF_MATERIAL := "res://assets/materials/tp_atlas_toon.tres"
const TOON := "res://shaders/toon.gdshader"
const OUTLINE := "res://shaders/toon_outline.gdshader"
const TOON_DISSOLVE := preload("res://shaders/toon_dissolve.gdshader")
const OUTLINE_DISSOLVE := preload("res://shaders/toon_outline_dissolve.gdshader")
## A detail stands only where every cell this many steps away is roofed.
const DETAIL_MARGIN := 2
## Hash buckets: of every DETAIL_BUCKETS cells, AIR_CON_BUCKETS get an
## air-conditioning box and the next VENT_BUCKETS a vent.
const DETAIL_BUCKETS := 97
const AIR_CON_BUCKETS := 1
const VENT_BUCKETS := 2
const AIR_CON_SCENES := [
	"res://assets/decor/tc_air_conditioner_1a.glb",
	"res://assets/decor/tc_air_conditioner_2a.glb",
]
const VENT_SCENE := "res://assets/decor/tc_air_vent_1a.glb"
const AIR_CON_SCALE := 0.62
const VENT_SCALE := 0.55
const LIGHT_GREY_UV := Vector2(0.172, 0.215)
const DARK_GREY_UV := Vector2(0.109, 0.215)

static var _detail_scenes: Dictionary = {}

## The camera rig whose distance drives the fade. Without one the roof keeps
## whatever level draw_level() last set.
@export var camera: TycoonCamera
## The build mode whose grid the roof covers; main.tscn sets it, and _ready()
## binds its grid. While any roof is drawn its BuildView draws every wall whole
## (BuildView.cutaway_enabled off), so no wall under the roof is cut to a stub.
@export var build_mode: BuildMode
## Shape tuning in metres: the ruled tall roof on 2.5 m kit walls. The low
## option (top 2.8 m, fascia 0.6 m) is still reachable through these.
@export var roof_height := 5.2
@export var fascia_depth := 2.9
@export var overhang := 0.25
@export var roof_uv := Vector2(0.078, 0.33)
@export var fascia_uv := LIGHT_GREY_UV
@export var details := true
@export var roof_hide_below := 100.0
@export var roof_show_above := 120.0
@export var roof_fade_seconds := 0.4

var cutaway := RoofCutaway.new()
var mask_scans := 0
var mesh_rebuilds := 0

var _grid: BuildGrid
## build_mode's wall view, or null.
var _walls: BuildView
var _roof := MeshInstance3D.new()
var _roof_details := Node3D.new()
var _detail_meshes: Array[MeshInstance3D] = []
## The surface material and its outline pass, both on the dissolve shaders.
var _materials: Array[ShaderMaterial] = []
## The indoor mask the roof was last built from, one byte per cell.
var _indoor := PackedByteArray()
var _enclosure_token: Array = []
var _roofed := 0
var _level := 0.0


func _init() -> void:
	_roof.name = "Roof"
	add_child(_roof)
	_roof_details.name = "RoofDetails"
	add_child(_roof_details)
	var problem := _make_materials()
	if problem != "":
		push_error("RoofView: " + problem)


func _exit_tree() -> void:
	_clear_details()


func _ready() -> void:
	if build_mode != null:
		_walls = build_mode.get_node_or_null("BuildView") as BuildView
		bind(build_mode.grid)
	cutaway.roof_hide_below = roof_hide_below
	cutaway.roof_show_above = roof_show_above
	cutaway.roof_fade_seconds = roof_fade_seconds
	var problem := cutaway.tuning_error()
	if problem != "":
		push_error("RoofView: " + problem)
	if camera != null and problem == "":
		cutaway.snap(camera.distance)
		draw_level(cutaway.roof_level)
	set_process(camera != null and problem == "")


func _process(delta: float) -> void:
	cutaway.step(camera.distance, delta)
	if cutaway.roof_level != _level:
		draw_level(cutaway.roof_level)


## Draws `grid`'s roof and redraws it whenever its indoor cells change.
func bind(grid: BuildGrid) -> void:
	if _grid != null and _grid.graph_changed.is_connected(_on_graph_changed):
		_grid.graph_changed.disconnect(_on_graph_changed)
	_grid = grid
	_enclosure_token = []
	_grid.graph_changed.connect(_on_graph_changed)
	rebuild()


## Builds the roof mesh again from the grid's indoor cells.
func rebuild() -> void:
	mesh_rebuilds += 1
	_enclosure_token = [_grid.grid_id(), _grid.enclosure_version()] if _grid != null else []
	_indoor = _indoor_mask()
	_roofed = 0
	for value in _indoor:
		_roofed += value
	_roof.mesh = _build_mesh() if _roofed > 0 else null
	_rebuild_details()
	draw_level(_level)


## Draws a fade level: 0 drawn, 1 gone.
func draw_level(level: float) -> void:
	_level = level
	for mat in _materials:
		mat.set_shader_parameter("dissolve", level)
	_roof.visible = _roofed > 0 and level < 1.0
	_roof_details.visible = _roof.visible and level < 0.05
	if _walls != null and _walls.cutaway_enabled == _roof.visible:
		_walls.cutaway_enabled = not _roof.visible
	var shadow_mode := (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if level == 0.0
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	_roof.cast_shadow = shadow_mode
	for mi in _detail_meshes:
		if is_instance_valid(mi):
			mi.cast_shadow = shadow_mode


func roofed_cell_count() -> int:
	return _roofed


func roof_node() -> MeshInstance3D:
	return _roof


## The roof surface's material (its outline is its next_pass).
func surface_material() -> ShaderMaterial:
	return _materials[0] if not _materials.is_empty() else null


## The roof mesh's bounds in world space; empty with no roof.
func roof_box() -> AABB:
	return _roof.mesh.get_aabb() if _roof.mesh != null else AABB()


## The area of the roof's upward faces in square metres.
func top_area() -> float:
	if _roof.mesh == null:
		return 0.0
	var verts: PackedVector3Array = _roof.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var area := 0.0
	for i in range(0, verts.size(), 3):
		var normal := (verts[i + 1] - verts[i]).cross(verts[i + 2] - verts[i])
		if absf(normal.y) > 0.5 * normal.length() and _is_top(verts[i].y):
			area += normal.length() * 0.5
	return area


func _is_top(y: float) -> bool:
	return is_equal_approx(y, _grid.origin.y + roof_height)


func _on_graph_changed(_cells: Array[Vector2i]) -> void:
	if _grid == null:
		return
	var token := [_grid.grid_id(), _grid.enclosure_version()]
	if token == _enclosure_token:
		return
	if _indoor_mask() != _indoor:
		rebuild()
	else:
		_enclosure_token = token


func _indoor_mask() -> PackedByteArray:
	mask_scans += 1
	var mask := PackedByteArray()
	if _grid == null:
		return mask
	mask.resize(_grid.size.x * _grid.size.y)
	for y in _grid.size.y:
		for x in _grid.size.x:
			mask[x + y * _grid.size.x] = 1 if _grid.is_indoor(Vector2i(x, y)) else 0
	return mask


func _roofed_at(cell: Vector2i) -> bool:
	return _grid.in_bounds(cell) and _indoor[cell.x + cell.y * _grid.size.x] == 1


func _build_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := roof_height
	var bottom := roof_height - fascia_depth
	for y in _grid.size.y:
		for x in _grid.size.x:
			var cell := Vector2i(x, y)
			if not _roofed_at(cell):
				continue
			var lo := Vector2(x, y)
			_flat(st, lo, lo + Vector2.ONE, top, Vector3.UP, roof_uv)
			for side in 4:
				if not _roofed_at(cell + BuildGrid.SIDE_STEP[side]):
					_edge(st, cell, side, top, bottom)
	var mesh := st.commit()
	_bake_outline_normals(mesh)
	if not _materials.is_empty():
		mesh.surface_set_material(0, _materials[0])
	return mesh


## Bakes position-welded smooth outline normals into ARRAY_CUSTOM0 on the
## single-surface generated roof mesh so 90-degree overhang, fascia, and
## rooftop detail box corners close cleanly without changing face lighting.
static func _bake_outline_normals(mesh: ArrayMesh) -> void:
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	if verts.is_empty() or normals.size() != verts.size():
		return
	var pos_keys: Array[Vector3i] = []
	pos_keys.resize(verts.size())
	var sum_by_pos := {}
	var weight_by_pos := {}
	for vi in verts.size():
		var v := verts[vi]
		var g := 10000.0
		pos_keys[vi] = Vector3i(roundi(v.x * g), roundi(v.y * g), roundi(v.z * g))
	for base in range(0, verts.size(), 3):
		var p := [verts[base], verts[base + 1], verts[base + 2]]
		for k in 3:
			var ea: Vector3 = p[(k + 1) % 3] - p[k]
			var eb: Vector3 = p[(k + 2) % 3] - p[k]
			var la := ea.length()
			var lb := eb.length()
			if la < 1e-6 or lb < 1e-6:
				continue
			var angle := acos(clampf(ea.dot(eb) / (la * lb), -1.0, 1.0))
			if angle <= 1e-6:
				continue
			var ci := base + k
			var key := pos_keys[ci]
			sum_by_pos[key] = sum_by_pos.get(key, Vector3.ZERO) + normals[ci].normalized() * angle
			weight_by_pos[key] = float(weight_by_pos.get(key, 0.0)) + angle
	var smooth_by_pos := {}
	for key: Vector3i in sum_by_pos:
		var total_w := float(weight_by_pos[key])
		var sum_n: Vector3 = sum_by_pos[key]
		if total_w > 0.0 and sum_n.length() > 0.15 * total_w:
			smooth_by_pos[key] = sum_n.normalized()
	var min_dot_by_pos := {}
	for vi in verts.size():
		var key := pos_keys[vi]
		if smooth_by_pos.has(key):
			var d: float = (smooth_by_pos[key] as Vector3).dot(normals[vi].normalized())
			min_dot_by_pos[key] = minf(float(min_dot_by_pos.get(key, 1.0)), d)
	var custom := PackedByteArray()
	custom.resize(verts.size() * 4)
	for vi in verts.size():
		var key := pos_keys[vi]
		var n := normals[vi].normalized()
		var miter := 1.0
		if smooth_by_pos.has(key):
			n = smooth_by_pos[key]
			var min_d := float(min_dot_by_pos[key])
			if min_d > 0.2:
				miter = clampf(1.0 / min_d, 1.0, 1.5)
		var off := vi * 4
		custom[off] = clampi(roundi((n.x * 0.5 + 0.5) * 255.0), 0, 255)
		custom[off + 1] = clampi(roundi((n.y * 0.5 + 0.5) * 255.0), 0, 255)
		custom[off + 2] = clampi(roundi((n.z * 0.5 + 0.5) * 255.0), 0, 255)
		var a_f := 0.6 + 0.4 * clampf((miter - 1.0) / 0.5, 0.0, 1.0)
		custom[off + 3] = clampi(roundi(a_f * 255.0), 0, 255)
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	mesh.clear_surfaces()
	var flags := Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)


## Which detail a cell's fixed hash picks, before the margin rule.
static func detail_kind(cell: Vector2i) -> Detail:
	var bucket := posmod(cell.x * 92821 + cell.y * 68917, DETAIL_BUCKETS)
	if bucket < AIR_CON_BUCKETS:
		return Detail.AIR_CON
	if bucket < AIR_CON_BUCKETS + VENT_BUCKETS:
		return Detail.VENT
	return Detail.NONE


## The cells that carry a detail, with their kind: {Vector2i: Detail}.
func detail_cells() -> Dictionary:
	var out := {}
	if _grid == null or not details:
		return out
	for y in _grid.size.y:
		for x in _grid.size.x:
			var cell := Vector2i(x, y)
			var kind := detail_kind(cell)
			if kind != Detail.NONE and _roofed_at(cell) and _clear_of_edge(cell):
				out[cell] = kind
	return out


func _clear_of_edge(cell: Vector2i) -> bool:
	for dy in range(-DETAIL_MARGIN, DETAIL_MARGIN + 1):
		for dx in range(-DETAIL_MARGIN, DETAIL_MARGIN + 1):
			if not _roofed_at(cell + Vector2i(dx, dy)):
				return false
	return true


func _clear_details() -> void:
	_detail_meshes.clear()
	for child in _roof_details.get_children():
		_roof_details.remove_child(child)
		child.free()


func _rebuild_details() -> void:
	_clear_details()
	if _grid == null or _roofed <= 0 or not details:
		return
	for cell: Vector2i in detail_cells():
		var kind: Detail = detail_kind(cell)
		var path := (
			str(AIR_CON_SCENES[posmod(cell.x * 31 + cell.y * 17, AIR_CON_SCENES.size())])
			if kind == Detail.AIR_CON
			else VENT_SCENE
		)
		var prop := _instantiate_detail(path)
		if prop == null:
			continue
		var prop_scale := AIR_CON_SCALE if kind == Detail.AIR_CON else VENT_SCALE
		prop.scale = Vector3.ONE * prop_scale
		prop.rotation.y = float(posmod(cell.x * 7 + cell.y * 13, 4)) * PI * 0.5
		prop.position = _world(Vector2(cell) + Vector2(0.5, 0.5), roof_height)
		_roof_details.add_child(prop)
		for mi in prop.find_children("*", "MeshInstance3D", true, false):
			_detail_meshes.append(mi as MeshInstance3D)


static func _instantiate_detail(path: String) -> Node3D:
	if not _detail_scenes.has(path):
		_detail_scenes[path] = load(path) as PackedScene
	var scene := _detail_scenes[path] as PackedScene
	if scene == null:
		return null
	return scene.instantiate() as Node3D


## The overhang strip, its soffit and its fascia face on one outer edge.
func _edge(st: SurfaceTool, cell: Vector2i, side: int, top: float, bottom: float) -> void:
	var out_step: Vector2i = BuildGrid.SIDE_STEP[side]
	var along_step := EnclosureGaps.Run.along_of(side)
	var out := Vector2(out_step)
	var along := Vector2(along_step)
	var north_south := along_step.x == 1
	var strip_ends := PackedFloat32Array([0.0, 0.0])
	var face_ends := PackedFloat32Array([0.0, 0.0])
	for k in 2:
		var next := cell + along_step * (-1 if k == 0 else 1)
		var turn := 0.0
		if not _roofed_at(next):
			turn = overhang
		elif _roofed_at(next + out_step):
			turn = -overhang
		face_ends[k] = turn
		strip_ends[k] = turn if north_south else 0.0
	var mid := Vector2(cell) + Vector2(0.5, 0.5) + out * 0.5
	var a := mid - along * (0.5 + strip_ends[0])
	var b := mid + along * (0.5 + strip_ends[1]) + out * overhang
	_flat(st, a, b, top, Vector3.UP, roof_uv)
	_flat(st, a, b, bottom, Vector3.DOWN, fascia_uv)
	var line := mid + out * overhang
	var f0 := line - along * (0.5 + face_ends[0])
	var f1 := line + along * (0.5 + face_ends[1])
	var normal := Vector3(out.x, 0.0, out.y)
	_quad(
		st,
		[_world(f0, bottom), _world(f1, bottom), _world(f1, top), _world(f0, top)],
		normal,
		fascia_uv
	)


## A horizontal rectangle between grid-frame corners `a` and `b` at `height`.
func _flat(
	st: SurfaceTool, a: Vector2, b: Vector2, height: float, normal: Vector3, uv: Vector2
) -> void:
	var lo := a.min(b)
	var hi := a.max(b)
	_quad(
		st,
		[
			_world(lo, height),
			_world(Vector2(hi.x, lo.y), height),
			_world(hi, height),
			_world(Vector2(lo.x, hi.y), height),
		],
		normal,
		uv
	)


## Two triangles over the loop `corners`, wound so `normal` is their front
## (Godot's front faces wind clockwise as seen from the front).
func _quad(st: SurfaceTool, corners: Array, normal: Vector3, uv: Vector2) -> void:
	var loop: Array = corners
	if (loop[1] - loop[0]).cross(loop[2] - loop[0]).dot(normal) > 0.0:
		loop = [corners[3], corners[2], corners[1], corners[0]]
	st.set_normal(normal)
	st.set_uv(uv)
	for i in [0, 1, 2, 0, 2, 3]:
		st.add_vertex(loop[i])


## World position of a grid-frame point (cells, x east and y south) at
## `height` above the floor.
func _world(point: Vector2, height: float) -> Vector3:
	return _grid.origin + Vector3(point.x, height, point.y)


## The roof's own copies of the Toon atlas material and its outline on the
## dissolve shaders. Returns what is wrong, or "".
func _make_materials() -> String:
	var source := load(ROOF_MATERIAL) as ShaderMaterial
	if source == null or source.shader == null or source.shader.resource_path != TOON:
		return "%s is not the toon material" % ROOF_MATERIAL
	var outline := source.next_pass as ShaderMaterial
	if outline == null or outline.shader == null or outline.shader.resource_path != OUTLINE:
		return "%s has no toon outline pass" % ROOF_MATERIAL
	var surface := _copy(source, TOON_DISSOLVE)
	surface.next_pass = _copy(outline, OUTLINE_DISSOLVE)
	_materials = [surface, surface.next_pass as ShaderMaterial]
	return ""


## A new material on `shader` holding every parameter value `source` has set
## (as the Toon shell's roof materials were copied).
static func _copy(source: ShaderMaterial, shader: Shader) -> ShaderMaterial:
	var made := ShaderMaterial.new()
	made.shader = shader
	made.render_priority = source.render_priority
	for uniform in source.shader.get_shader_uniform_list():
		var key: String = uniform["name"]
		var value: Variant = source.get_shader_parameter(key)
		if value != null:
			made.set_shader_parameter(key, value)
	return made
