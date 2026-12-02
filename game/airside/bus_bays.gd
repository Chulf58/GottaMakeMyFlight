class_name BusBays
extends RefCounted
## The 16 x 6 m parallel-to-wall bus bay outside each bus gate's exit door
## (tp_bus_01a.glb is 3.28 x 13.31 m). Pure: nothing here changes the grid.

const BAY_LENGTH_M := 16.0
const BAY_WIDTH_M := 6.0
const MARKING_LIFT_M := 0.012
const BOX_INSET_M := 0.30
const BOX_LINE_W := 0.26
const STOP_END_INSET_M := 1.40
const STOP_BAR_THICK_M := 0.30
const CURB_STRIPE_W := 0.48
const CURB_STRIPE_DEPTH := 1.05
const CURB_STRIPE_STEP := 0.96
const CURB_STRIPE_GAP_M := 0.38


## World xz rectangle for the bus bay outside `stand`'s exit door, or empty
## Rect2() when `stand` is empty or invalid.
static func bay_rect(stand: Dictionary) -> Rect2:
	if stand.is_empty():
		return Rect2()
	var x := float(stand.get("x", 0.0))
	var z := float(stand.get("wall_z", 0.0))
	match StandPlacement.side_of(stand):
		StandPlacement.NORTH:
			return Rect2(x - 0.5 * BAY_LENGTH_M, z - BAY_WIDTH_M, BAY_LENGTH_M, BAY_WIDTH_M)
		StandPlacement.WEST:
			return Rect2(x - BAY_WIDTH_M, z - 0.5 * BAY_LENGTH_M, BAY_WIDTH_M, BAY_LENGTH_M)
		StandPlacement.EAST:
			return Rect2(x, z - 0.5 * BAY_LENGTH_M, BAY_WIDTH_M, BAY_LENGTH_M)
	return Rect2()


## True when `stand`'s 16 x 6 m bay is on the apron, clear of terminal cells,
## walls extending into the bay, road/lane/runway zones, other bus bays, and
## existing stand envelopes.
static func bay_clear(
	grid: BuildGrid,
	site: SiteDefinition,
	stand: Dictionary,
	other_bays: Array[Rect2] = [],
	blocked_envelopes: Array[Rect2] = []
) -> bool:
	var bay := bay_rect(stand)
	if not bay.has_area():
		return false
	if not _bounds_clear(grid, bay):
		return false
	if not _ground_clear(grid, site, stand, bay):
		return false
	return not _rects_overlap(bay, other_bays) and not _rects_overlap(bay, blocked_envelopes)


## In-bounds cells under `bay`.
static func bay_cells(grid: BuildGrid, bay: Rect2) -> Dictionary:
	return StandPlacement.cells_under(grid, [bay])


## True when `edit` places a wall strictly along the terminal sill edge of
## `stand`'s bus bay (such as closing a removed exit door or extending the
## terminal wall), never protruding into the bay.
static func is_bay_sill_wall(grid: BuildGrid, stand: Dictionary, edit: BuildEdit) -> bool:
	if edit.kind != BuildEdit.Kind.PLACE_WALL or stand.is_empty():
		return false
	var bay := bay_rect(stand)
	if not bay.has_area():
		return false
	var span := StandPlacement._span_under(grid, bay)
	var side := StandPlacement.side_of(stand)
	var other := edit.cell + BuildGrid.SIDE_STEP[edit.side]
	var opp := (edit.side + 2) % 4
	return (
		(span.has_point(edit.cell) and _is_terminal_sill_wall(edit.cell, span, side, edit.side))
		or (span.has_point(other) and _is_terminal_sill_wall(other, span, side, opp))
	)


## Bus gate letter -> bay Rect2 for every bus-gate binding on `grid`.
static func bays_for(grid: BuildGrid, bindings: Array[Dictionary]) -> Dictionary:
	var out := {}
	if grid == null:
		return out
	for binding in bindings:
		if bool(binding.get("is_bus_gate", false)):
			var stand := StandPlacement.for_exit(grid, int(binding["exit"]))
			var bay := bay_rect(stand)
			if bay.has_area():
				out[String(binding["gate"])] = bay
	return out


## Array of bay Rect2s for every bus-gate binding on `grid`.
static func bay_rects_for(grid: BuildGrid, bindings: Array[Dictionary]) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for bay: Rect2 in bays_for(grid, bindings).values():
		out.append(bay)
	return out


## Nearest free N/W/E exit within GateDesks.LINK_CELLS of `footprint` with a
## clear 16 x 6 m bus bay, or 0 for none.
static func nearest_bus_exit(
	grid: BuildGrid,
	footprint: Array[Vector2i],
	taken: Dictionary,
	other_bays: Array[Rect2],
	blocked_envelopes: Array[Rect2]
) -> int:
	var site := (grid as SiteGrid).site if grid is SiteGrid else null
	for exit_id in GateDesks.exits_in_reach(grid, footprint):
		if taken.has(exit_id):
			continue
		var stand := StandPlacement.for_exit(grid, exit_id)
		if bay_clear(grid, site, stand, other_bays, blocked_envelopes):
			return exit_id
	return 0


## Yellow/white painted bus-bay stop box outline and crosswalk-style boarding
## strip lifted cleanly above the apron slab for a bus bay rectangle.
static func make_marking_mesh(bay: Rect2) -> MeshInstance3D:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	var c := bay.get_center()
	var y := PlaneView.ground_height_at(Vector3(c.x, 0.0, c.y)) + MARKING_LIFT_M
	var min_x := bay.position.x + BOX_INSET_M
	var max_x := bay.end.x - BOX_INSET_M
	var min_z := bay.position.y + BOX_INSET_M
	var max_z := bay.end.y - BOX_INSET_M
	_add_quad(
		verts,
		normals,
		uvs,
		index,
		min_x,
		min_z,
		max_x,
		min_z + BOX_LINE_W,
		y,
		TaxiPaving.MARKING_UV
	)
	_add_quad(
		verts,
		normals,
		uvs,
		index,
		min_x,
		max_z - BOX_LINE_W,
		max_x,
		max_z,
		y,
		TaxiPaving.MARKING_UV
	)
	_add_quad(
		verts,
		normals,
		uvs,
		index,
		min_x,
		min_z + BOX_LINE_W,
		min_x + BOX_LINE_W,
		max_z - BOX_LINE_W,
		y,
		TaxiPaving.MARKING_UV
	)
	_add_quad(
		verts,
		normals,
		uvs,
		index,
		max_x - BOX_LINE_W,
		min_z + BOX_LINE_W,
		max_x,
		max_z - BOX_LINE_W,
		y,
		TaxiPaving.MARKING_UV
	)
	if bay.size.x >= bay.size.y:
		var sx0 := bay.position.x + STOP_END_INSET_M
		var sx1 := bay.end.x - STOP_END_INSET_M
		var sz0 := min_z + 0.95
		var sz1 := max_z - 0.95
		_add_quad(
			verts,
			normals,
			uvs,
			index,
			sx0,
			sz0,
			sx0 + STOP_BAR_THICK_M,
			sz1,
			y,
			TaxiMarkings.WHITE_UV
		)
		_add_quad(
			verts,
			normals,
			uvs,
			index,
			sx1 - STOP_BAR_THICK_M,
			sz0,
			sx1,
			sz1,
			y,
			TaxiMarkings.WHITE_UV
		)
		var stripe_z1 := max_z - BOX_LINE_W - CURB_STRIPE_GAP_M
		var stripe_z0 := stripe_z1 - CURB_STRIPE_DEPTH
		var x := sx0 + 1.0
		while x + CURB_STRIPE_W <= sx1 - 0.8:
			_add_quad(
				verts,
				normals,
				uvs,
				index,
				x,
				stripe_z0,
				x + CURB_STRIPE_W,
				stripe_z1,
				y,
				TaxiMarkings.WHITE_UV
			)
			x += CURB_STRIPE_STEP
	else:
		var sz0 := bay.position.y + STOP_END_INSET_M
		var sz1 := bay.end.y - STOP_END_INSET_M
		var sx0 := min_x + 0.95
		var sx1 := max_x - 0.95
		_add_quad(
			verts,
			normals,
			uvs,
			index,
			sx0,
			sz0,
			sx1,
			sz0 + STOP_BAR_THICK_M,
			y,
			TaxiMarkings.WHITE_UV
		)
		_add_quad(
			verts,
			normals,
			uvs,
			index,
			sx0,
			sz1 - STOP_BAR_THICK_M,
			sx1,
			sz1,
			y,
			TaxiMarkings.WHITE_UV
		)
		var stripe_x0 := min_x + BOX_LINE_W + CURB_STRIPE_GAP_M
		var stripe_x1 := stripe_x0 + CURB_STRIPE_DEPTH
		var rstripe_x1 := max_x - BOX_LINE_W - CURB_STRIPE_GAP_M
		var rstripe_x0 := rstripe_x1 - CURB_STRIPE_DEPTH
		var z := sz0 + 1.0
		while z + CURB_STRIPE_W <= sz1 - 0.8:
			_add_quad(
				verts,
				normals,
				uvs,
				index,
				stripe_x0,
				z,
				stripe_x1,
				z + CURB_STRIPE_W,
				y,
				TaxiMarkings.WHITE_UV
			)
			_add_quad(
				verts,
				normals,
				uvs,
				index,
				rstripe_x0,
				z,
				rstripe_x1,
				z + CURB_STRIPE_W,
				y,
				TaxiMarkings.WHITE_UV
			)
			z += CURB_STRIPE_STEP
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = index
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, TaxiMarkings.material())
	var node := MeshInstance3D.new()
	node.name = "BusBayMarking"
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.mesh = mesh
	return node


static func _bounds_clear(grid: BuildGrid, bay: Rect2) -> bool:
	var rects: Array[Rect2] = [bay]
	if StandPlacement.reaches_road(grid, rects):
		return false
	var shrunk := bay.grow(-0.01)
	if shrunk.intersects(StandPlacement.lane_zone()):
		return false
	if shrunk.intersects(StandPlacement.runway_zone()):
		return false
	return true


static func _ground_clear(
	grid: BuildGrid, site: SiteDefinition, stand: Dictionary, bay: Rect2
) -> bool:
	var span := StandPlacement._span_under(grid, bay)
	var side := StandPlacement.side_of(stand)
	for y in range(span.position.y, span.end.y):
		for x in range(span.position.x, span.end.x):
			var cell := Vector2i(x, y)
			if not _cell_clear(grid, site, cell, span, side):
				return false
	return true


static func _cell_clear(
	grid: BuildGrid, site: SiteDefinition, cell: Vector2i, span: Rect2i, side: String
) -> bool:
	if grid.floor_at(cell) != BuildGrid.FLOOR_NONE or grid.object_at(cell) != 0:
		return false
	if site != null and site.is_obstacle(cell):
		return false
	for wall_side in 4:
		if not grid.has_wall(cell, wall_side):
			continue
		if _is_terminal_sill_wall(cell, span, side, wall_side):
			continue
		return false
	return true


static func _is_terminal_sill_wall(
	cell: Vector2i, span: Rect2i, side: String, wall_side: int
) -> bool:
	match side:
		StandPlacement.NORTH:
			return cell.y == span.end.y - 1 and wall_side == BuildGrid.Side.SOUTH
		StandPlacement.WEST:
			return cell.x == span.end.x - 1 and wall_side == BuildGrid.Side.EAST
		StandPlacement.EAST:
			return cell.x == span.position.x and wall_side == BuildGrid.Side.WEST
	return false


static func _rects_overlap(bay: Rect2, others: Array[Rect2]) -> bool:
	var shrunk := bay.grow(-0.01)
	for other in others:
		if shrunk.intersects(other):
			return true
	return false


static func _add_quad(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array,
	x0: float,
	z0: float,
	x1: float,
	z1: float,
	y: float,
	uv: Vector2
) -> void:
	if x1 <= x0 + 0.001 or z1 <= z0 + 0.001:
		return
	var base := verts.size()
	verts.append(Vector3(x0, y, z0))
	verts.append(Vector3(x1, y, z0))
	verts.append(Vector3(x1, y, z1))
	verts.append(Vector3(x0, y, z1))
	for _i in 4:
		normals.append(Vector3.UP)
		uvs.append(uv)
	index.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
