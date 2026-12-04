class_name TaxiMarkings
extends RefCounted
## Builds the upgraded painted markings overlay for TaxiPaving: double-yellow
## taxiway shoulder/edge lines along uncovered strip boundaries, enhanced dashed
## hold-short companion bars, and apron stand nose-stop T-bars and safety
## perimeter markings. Pure geometry builder; TaxiPaving lifts it onto the
## site ramp via TaxiPavingSite.lift_overlay() so no line floats or clips.

const EDGE_INSET_INNER_M := 0.55
const EDGE_INSET_OUTER_M := 1.05
const EDGE_LINE_W := 0.24
const COVER_GROW_M := EDGE_INSET_OUTER_M + EDGE_LINE_W * 0.5 + 0.15
const JUNCTION_MOUTH_GROW_M := COVER_GROW_M
const DEFAULT_COVER_GROW_M := 0.35
const WHITE_UV := Vector2(11.5 / 32.0, 14.2 / 16.0)
const RED_UV := Vector2(31.5 / 32.0, 0.45 / 16.0)
const PAD_BORDER_INSET_M := 0.50
const PAD_BORDER_W := 0.30
const DASH_LEN_M := 2.4
const DASH_GAP_M := 2.4
const HOLD_DASH_LEN_M := 1.5
const HOLD_DASH_GAP_M := 1.5
const HOLD_DASH_INSET_M := 1.6
const STOP_BAR_W := 3.8
const STOP_BAR_D := 0.42
const STOP_TICK_W := 2.2
const STOP_TICK_D := 0.28
const STOP_TICK_OFFSETS := [-4.2, 3.8]
const LEAD_IN_W := 0.34
const LEAD_IN_FALLBACK_M := 12.0
const STAND_BOX_INSET_M := 1.05
const STAND_BOX_W := 0.24
const STAND_ENTRY_GAP_HALF_M := 3.2

static var _material: Material = null


## Un-outlined toon material for flat markings painted onto paving.
static func material() -> Material:
	if _material == null:
		_material = preload("res://assets/materials/tp_atlas_simple_toon.tres").duplicate()
		_material.next_pass = null
	return _material


## Builds the overlay ArrayMesh for `strip_list`, `pad_list`, `holds`,
## `stand_pts`, and `runway_south_z` at `y = HEIGHT_M + LINE_LIFT_M`.
static func mesh_of(
	strip_list: Array[Dictionary],
	pad_list: Array[Rect2],
	holds: PackedVector3Array,
	stand_pts: PackedVector3Array,
	runway_south_z: float,
	mat: Material = null
) -> ArrayMesh:
	var out := ArrayMesh.new()
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	var y := TaxiPaving.HEIGHT_M + TaxiPaving.LINE_LIFT_M
	var corner_fillets := fillets(strip_list, runway_south_z, pad_list)

	_add_taxiway_edge_lines(
		strip_list, pad_list, runway_south_z, corner_fillets, y, verts, normals, uvs, index
	)
	_add_fillet_edge_arcs(corner_fillets, runway_south_z, y, verts, normals, uvs, index)
	_add_hold_dashed_bars(holds, strip_list, runway_south_z, y, verts, normals, uvs, index)
	_add_stand_markings(stand_pts, strip_list, pad_list, y, verts, normals, uvs, index)
	_add_pad_safety_borders(
		pad_list, strip_list, stand_pts, runway_south_z, y, verts, normals, uvs, index
	)

	if index.is_empty():
		return out
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = index
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	out.surface_set_material(0, mat if mat != null else material())
	return out


static func _add_taxiway_edge_lines(
	strip_list: Array[Dictionary],
	pad_list: Array[Rect2],
	runway_south_z: float,
	corner_fillets: Array[Dictionary],
	y: float,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	for strip in strip_list:
		if strip.has("quad"):
			continue
		var rect: Rect2 = strip["rect"]
		var across_x: bool = strip["across_x"]
		if across_x:
			for sign_x: float in [-1.0, 1.0]:
				var base_x := rect.position.x if sign_x < 0.0 else rect.end.x
				for inset: float in [EDGE_INSET_INNER_M, EDGE_INSET_OUTER_M]:
					var cx := base_x - sign_x * inset
					var spans := _uncovered_spans(
						rect.position.y,
						rect.end.y,
						cx,
						base_x,
						sign_x,
						false,
						strip,
						strip_list,
						pad_list,
						runway_south_z,
						corner_fillets
					)
					for span in spans:
						_add_rect(
							Rect2(cx - EDGE_LINE_W * 0.5, span.x, EDGE_LINE_W, span.y - span.x),
							y,
							TaxiPaving.MARKING_UV,
							verts,
							normals,
							uvs,
							index
						)
		else:
			for sign_z: float in [-1.0, 1.0]:
				var base_z := rect.position.y if sign_z < 0.0 else rect.end.y
				for inset: float in [EDGE_INSET_INNER_M, EDGE_INSET_OUTER_M]:
					var cz := base_z - sign_z * inset
					var spans := _uncovered_spans(
						rect.position.x,
						rect.end.x,
						cz,
						base_z,
						sign_z,
						true,
						strip,
						strip_list,
						pad_list,
						runway_south_z,
						corner_fillets
					)
					for span in spans:
						_add_rect(
							Rect2(span.x, cz - EDGE_LINE_W * 0.5, span.y - span.x, EDGE_LINE_W),
							y,
							TaxiPaving.MARKING_UV,
							verts,
							normals,
							uvs,
							index
						)


static func _uncovered_spans(
	from_s: float,
	to_s: float,
	fixed_coord: float,
	edge_coord: float,
	out_sign: float,
	horizontal: bool,
	owner_strip: Dictionary,
	strip_list: Array[Dictionary],
	pad_list: Array[Rect2],
	runway_south_z: float,
	corner_fillets: Array[Dictionary]
) -> Array[Vector2]:
	var intervals: Array[Vector2] = [Vector2(from_s, to_s)]
	var owner_rect: Rect2 = owner_strip["rect"]
	var owner_across: bool = owner_strip["across_x"]
	if not horizontal and runway_south_z > -INF:
		intervals = _subtract_interval(intervals, -INF, runway_south_z + 0.15)
	if horizontal and fixed_coord <= runway_south_z + 0.15:
		return []
	for other in strip_list:
		if other == owner_strip or other.has("quad"):
			continue
		var or_rect: Rect2 = other["rect"]
		var abuts := _rects_touch_or_overlap(owner_rect, or_rect, TaxiPaving.SAME_M)
		var perp_abut := abuts and (bool(other["across_x"]) != owner_across)
		var gx := (
			COVER_GROW_M if (abuts and (not horizontal or not perp_abut)) else DEFAULT_COVER_GROW_M
		)
		var gy := (
			COVER_GROW_M if (abuts and (horizontal or not perp_abut)) else DEFAULT_COVER_GROW_M
		)
		var r := Rect2(
			or_rect.position.x - gx,
			or_rect.position.y - gy,
			or_rect.size.x + 2.0 * gx,
			or_rect.size.y + 2.0 * gy
		)
		if horizontal:
			if fixed_coord >= r.position.y and fixed_coord <= r.end.y:
				intervals = _subtract_interval(intervals, r.position.x, r.end.x)
		else:
			if fixed_coord >= r.position.x and fixed_coord <= r.end.x:
				intervals = _subtract_interval(intervals, r.position.y, r.end.y)
	for pad in pad_list:
		var abuts := _rects_touch_or_overlap(owner_rect, pad, TaxiPaving.SAME_M)
		var grow := COVER_GROW_M if abuts else DEFAULT_COVER_GROW_M
		var pr := Rect2(
			pad.position.x - grow,
			pad.position.y - grow,
			pad.size.x + 2.0 * grow,
			pad.size.y + 2.0 * grow
		)
		if horizontal:
			if fixed_coord >= pr.position.y and fixed_coord <= pr.end.y:
				intervals = _subtract_interval(intervals, pr.position.x, pr.end.x)
		else:
			if fixed_coord >= pr.position.x and fixed_coord <= pr.end.x:
				intervals = _subtract_interval(intervals, pr.position.y, pr.end.y)
	for f in corner_fillets:
		var fc: Vector2 = f["corner"]
		var fr: float = f["radius"]
		var fu: Vector2 = f["dir_u"]
		var fv: Vector2 = f["dir_v"]
		for arm_pair: Array in [[fu, fv], [fv, fu]]:
			var along: Vector2 = arm_pair[0]
			var perp: Vector2 = arm_pair[1]
			var h_hit := (
				horizontal
				and absf(along.x) > 0.5
				and absf(fc.y - edge_coord) < TaxiPaving.SAME_M
				and perp.y * out_sign > 0.5
			)
			var v_hit := (
				not horizontal
				and absf(along.y) > 0.5
				and absf(fc.x - edge_coord) < TaxiPaving.SAME_M
				and perp.x * out_sign > 0.5
			)
			if h_hit:
				var lo := minf(fc.x, fc.x + along.x * fr)
				var hi := maxf(fc.x, fc.x + along.x * fr)
				intervals = _subtract_interval(intervals, lo, hi, 0.01)
			elif v_hit:
				var lo := minf(fc.y, fc.y + along.y * fr)
				var hi := maxf(fc.y, fc.y + along.y * fr)
				intervals = _subtract_interval(intervals, lo, hi, 0.01)
	return intervals


static func _add_fillet_edge_arcs(
	corner_fillets: Array[Dictionary],
	runway_south_z: float,
	y: float,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var half_w := EDGE_LINE_W * 0.5
	var segs := TaxiPaving.FILLET_SEGMENTS
	for f in corner_fillets:
		var corner: Vector2 = f["corner"]
		var du: Vector2 = f["dir_u"]
		var dv: Vector2 = f["dir_v"]
		var r: float = f["radius"]
		var center := corner + (du + dv) * r
		for inset: float in [EDGE_INSET_INNER_M, EDGE_INSET_OUTER_M]:
			var r_in := r + inset - half_w
			var r_out := r + inset + half_w
			for i in segs:
				var a0 := (PI * 0.5) * float(i) / float(segs)
				var a1 := (PI * 0.5) * float(i + 1) / float(segs)
				var n0 := du * cos(a0) + dv * sin(a0)
				var n1 := du * cos(a1) + dv * sin(a1)
				var p0_in := center - n0 * r_in
				var p0_out := center - n0 * r_out
				var p1_in := center - n1 * r_in
				var p1_out := center - n1 * r_out
				if runway_south_z > -INF:
					var min_z := runway_south_z + 0.15
					if maxf(maxf(p0_in.y, p0_out.y), maxf(p1_in.y, p1_out.y)) <= min_z:
						continue
					p0_in.y = maxf(p0_in.y, min_z)
					p0_out.y = maxf(p0_out.y, min_z)
					p1_in.y = maxf(p1_in.y, min_z)
					p1_out.y = maxf(p1_out.y, min_z)
				_add_quad_points(
					p0_in,
					p1_in,
					p1_out,
					p0_out,
					y,
					TaxiPaving.MARKING_UV,
					verts,
					normals,
					uvs,
					index
				)


static func _add_quad_points(
	p0: Vector2,
	p1: Vector2,
	p2: Vector2,
	p3: Vector2,
	y: float,
	uv: Vector2,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var pts: Array[Vector2] = [p0, p1, p2, p3]
	var area := 0.0
	for i in 4:
		var nxt := pts[(i + 1) % 4]
		area += pts[i].x * nxt.y - nxt.x * pts[i].y
	if absf(area) < 0.0001:
		return
	if area < 0.0:
		pts.reverse()
	var base := verts.size()
	for p in pts:
		verts.append(Vector3(p.x, y, p.y))
		normals.append(Vector3.UP)
		uvs.append(uv)
	index.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))


static func _rects_touch_or_overlap(a: Rect2, b: Rect2, tol: float) -> bool:
	return (
		b.position.x <= a.end.x + tol
		and b.end.x >= a.position.x - tol
		and b.position.y <= a.end.y + tol
		and b.end.y >= a.position.y - tol
	)


static func _subtract_interval(
	intervals: Array[Vector2], cut_a: float, cut_b: float, min_keep := 0.25
) -> Array[Vector2]:
	if cut_b <= cut_a:
		return intervals
	var out: Array[Vector2] = []
	for seg in intervals:
		if cut_b <= seg.x or cut_a >= seg.y:
			out.append(seg)
			continue
		if cut_a > seg.x + min_keep:
			out.append(Vector2(seg.x, cut_a))
		if cut_b < seg.y - min_keep:
			out.append(Vector2(cut_b, seg.y))
	return out


static func _add_hold_dashed_bars(
	holds: PackedVector3Array,
	strip_list: Array[Dictionary],
	runway_south_z: float,
	y: float,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var reach := TaxiPaving.HOLD_GAP_M * 0.5 + TaxiPaving.HOLD_LINE_M
	var step := HOLD_DASH_LEN_M + HOLD_DASH_GAP_M
	var half_w := TaxiPaving.WIDTH_M * 0.5 - HOLD_DASH_INSET_M
	for at in holds:
		var ew := _is_east_west_hold(strip_list, at)
		if ew:
			var hx := TaxiPaving.clamp_ew_hold_x(at.x, at, strip_list, reach)
			var dir := -1.0 if at.x < 0.0 else 1.0
			var bx := hx + dir * (reach + TaxiPaving.HOLD_GAP_M)
			var z := at.z - half_w
			while z + HOLD_DASH_LEN_M <= at.z + half_w + 0.05:
				_add_rect(
					Rect2(
						bx - TaxiPaving.HOLD_LINE_M * 0.5,
						z,
						TaxiPaving.HOLD_LINE_M,
						HOLD_DASH_LEN_M
					),
					y,
					TaxiPaving.MARKING_UV,
					verts,
					normals,
					uvs,
					index
				)
				z += step
		else:
			var z := TaxiPaving.clamp_ns_hold_z(at.z, at, runway_south_z, strip_list, reach)
			var bz := z - (reach + TaxiPaving.HOLD_GAP_M)
			if bz - TaxiPaving.HOLD_LINE_M * 0.5 <= runway_south_z + 0.05:
				bz = z + reach + TaxiPaving.HOLD_GAP_M
			var x := at.x - half_w
			while x + HOLD_DASH_LEN_M <= at.x + half_w + 0.05:
				_add_rect(
					Rect2(
						x,
						bz - TaxiPaving.HOLD_LINE_M * 0.5,
						HOLD_DASH_LEN_M,
						TaxiPaving.HOLD_LINE_M
					),
					y,
					TaxiPaving.MARKING_UV,
					verts,
					normals,
					uvs,
					index
				)
				x += step


static func _is_east_west_hold(strip_list: Array[Dictionary], at: Vector3) -> bool:
	var ew := false
	for strip in strip_list:
		if strip.has("quad"):
			continue
		var rect: Rect2 = strip["rect"]
		var centre := rect.get_center()
		if strip["across_x"]:
			var on_col := (
				at.z >= rect.position.y - TaxiPaving.SAME_M
				and at.z <= rect.end.y + TaxiPaving.SAME_M
			)
			if absf(at.x - centre.x) < TaxiPaving.SAME_M and on_col:
				return false
		elif absf(at.z - centre.y) < TaxiPaving.SAME_M:
			ew = ew or (at.x >= rect.position.x and at.x <= rect.end.x)
	return ew


static func _add_stand_markings(
	stand_pts: PackedVector3Array,
	strip_list: Array[Dictionary],
	pad_list: Array[Rect2],
	y: float,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	for pt in stand_pts:
		var pad := _pad_for_stand(pt, pad_list)
		var wall := _pad_wall_edge(pad, strip_list, stand_pts) if pad.has_area() else ""
		var side_stand := wall == "W" or wall == "E" or _is_side_stand(pt, strip_list, pad_list)
		if side_stand:
			_add_rect(
				Rect2(pt.x - STOP_BAR_D * 0.5, pt.z - STOP_BAR_W * 0.5, STOP_BAR_D, STOP_BAR_W),
				y,
				TaxiPaving.MARKING_UV,
				verts,
				normals,
				uvs,
				index
			)
			for off: float in STOP_TICK_OFFSETS:
				_add_rect(
					Rect2(
						pt.x + off - STOP_TICK_D * 0.5,
						pt.z - STOP_TICK_W * 0.5,
						STOP_TICK_D,
						STOP_TICK_W
					),
					y,
					WHITE_UV,
					verts,
					normals,
					uvs,
					index
				)
			if wall == "W":
				var x1 := (
					pad.end.x - STAND_BOX_INSET_M if pad.has_area() else pt.x + LEAD_IN_FALLBACK_M
				)
				var x0 := pt.x + STOP_BAR_D * 0.5
				_add_rect(
					Rect2(x0, pt.z - LEAD_IN_W * 0.5, x1 - x0, LEAD_IN_W),
					y,
					TaxiPaving.MARKING_UV,
					verts,
					normals,
					uvs,
					index
				)
			else:
				var x0 := (
					pad.position.x + STAND_BOX_INSET_M
					if pad.has_area()
					else pt.x - LEAD_IN_FALLBACK_M
				)
				var x1 := pt.x - STOP_BAR_D * 0.5
				_add_rect(
					Rect2(x0, pt.z - LEAD_IN_W * 0.5, x1 - x0, LEAD_IN_W),
					y,
					TaxiPaving.MARKING_UV,
					verts,
					normals,
					uvs,
					index
				)
		else:
			_add_rect(
				Rect2(pt.x - STOP_BAR_W * 0.5, pt.z - STOP_BAR_D * 0.5, STOP_BAR_W, STOP_BAR_D),
				y,
				TaxiPaving.MARKING_UV,
				verts,
				normals,
				uvs,
				index
			)
			for off: float in STOP_TICK_OFFSETS:
				_add_rect(
					Rect2(
						pt.x - STOP_TICK_W * 0.5,
						pt.z + off - STOP_TICK_D * 0.5,
						STOP_TICK_W,
						STOP_TICK_D
					),
					y,
					WHITE_UV,
					verts,
					normals,
					uvs,
					index
				)
			var z0 := (
				pad.position.y + STAND_BOX_INSET_M if pad.has_area() else pt.z - LEAD_IN_FALLBACK_M
			)
			var z1 := pt.z - STOP_BAR_D * 0.5
			_add_rect(
				Rect2(pt.x - LEAD_IN_W * 0.5, z0, LEAD_IN_W, z1 - z0),
				y,
				TaxiPaving.MARKING_UV,
				verts,
				normals,
				uvs,
				index
			)
		if pad.has_area():
			_add_stand_inner_box(pad, pt, wall, y, verts, normals, uvs, index)


static func _pad_for_stand(pt: Vector3, pad_list: Array[Rect2]) -> Rect2:
	var best := Rect2()
	var best_area := INF
	var p2 := Vector2(pt.x, pt.z)
	for pad in pad_list:
		if pad.has_point(p2) and pad.get_area() < best_area:
			best = pad
			best_area = pad.get_area()
	return best


static func _add_stand_inner_box(
	pad: Rect2,
	pt: Vector3,
	wall: String,
	y: float,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var min_x := pad.position.x + STAND_BOX_INSET_M
	var max_x := pad.end.x - STAND_BOX_INSET_M
	var min_z := pad.position.y + STAND_BOX_INSET_M
	var max_z := pad.end.y - STAND_BOX_INSET_M
	if max_x <= min_x + 2.0 or max_z <= min_z + 2.0:
		return
	var half_w := STAND_BOX_W * 0.5
	var gap_lo_x := pt.x - STAND_ENTRY_GAP_HALF_M
	var gap_hi_x := pt.x + STAND_ENTRY_GAP_HALF_M
	var gap_lo_z := pt.z - STAND_ENTRY_GAP_HALF_M
	var gap_hi_z := pt.z + STAND_ENTRY_GAP_HALF_M
	if wall != "N":
		if wall == "S":
			_add_rect(
				Rect2(min_x, min_z - half_w, maxf(0.0, gap_lo_x - min_x), STAND_BOX_W),
				y,
				TaxiPaving.MARKING_UV,
				verts,
				normals,
				uvs,
				index
			)
			_add_rect(
				Rect2(gap_hi_x, min_z - half_w, maxf(0.0, max_x - gap_hi_x), STAND_BOX_W),
				y,
				TaxiPaving.MARKING_UV,
				verts,
				normals,
				uvs,
				index
			)
		else:
			_add_rect(
				Rect2(min_x, min_z - half_w, max_x - min_x, STAND_BOX_W),
				y,
				TaxiPaving.MARKING_UV,
				verts,
				normals,
				uvs,
				index
			)
	if wall != "S":
		_add_rect(
			Rect2(min_x, max_z - half_w, max_x - min_x, STAND_BOX_W),
			y,
			TaxiPaving.MARKING_UV,
			verts,
			normals,
			uvs,
			index
		)
	if wall != "W":
		if wall == "E":
			_add_rect(
				Rect2(min_x - half_w, min_z, STAND_BOX_W, maxf(0.0, gap_lo_z - min_z)),
				y,
				TaxiPaving.MARKING_UV,
				verts,
				normals,
				uvs,
				index
			)
			_add_rect(
				Rect2(min_x - half_w, gap_hi_z, STAND_BOX_W, maxf(0.0, max_z - gap_hi_z)),
				y,
				TaxiPaving.MARKING_UV,
				verts,
				normals,
				uvs,
				index
			)
		else:
			_add_rect(
				Rect2(min_x - half_w, min_z, STAND_BOX_W, max_z - min_z),
				y,
				TaxiPaving.MARKING_UV,
				verts,
				normals,
				uvs,
				index
			)
	if wall != "E":
		if wall == "W":
			_add_rect(
				Rect2(max_x - half_w, min_z, STAND_BOX_W, maxf(0.0, gap_lo_z - min_z)),
				y,
				TaxiPaving.MARKING_UV,
				verts,
				normals,
				uvs,
				index
			)
			_add_rect(
				Rect2(max_x - half_w, gap_hi_z, STAND_BOX_W, maxf(0.0, max_z - gap_hi_z)),
				y,
				TaxiPaving.MARKING_UV,
				verts,
				normals,
				uvs,
				index
			)
		else:
			_add_rect(
				Rect2(max_x - half_w, min_z, STAND_BOX_W, max_z - min_z),
				y,
				TaxiPaving.MARKING_UV,
				verts,
				normals,
				uvs,
				index
			)


static func _is_side_stand(
	pt: Vector3, strip_list: Array[Dictionary], pad_list: Array[Rect2]
) -> bool:
	for strip in strip_list:
		if strip.get("row", false):
			var r: Rect2 = (strip["rect"] as Rect2).grow(1.0)
			if r.has_point(Vector2(pt.x, pt.z)):
				return true
	for pad in pad_list:
		if pad.has_point(Vector2(pt.x, pt.z)):
			return pad.size.x > pad.size.y * 1.15
	return false


static func _add_pad_safety_borders(
	pad_list: Array[Rect2],
	strip_list: Array[Dictionary],
	stand_pts: PackedVector3Array,
	runway_south_z: float,
	y: float,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var pad_y := y - 0.002
	for idx in pad_list.size():
		var pad := pad_list[idx]
		var wall := _pad_wall_edge(pad, strip_list, stand_pts)
		var edges: Array[Dictionary] = []
		if wall != "N":
			(
				edges
				. append(
					{
						"a": pad.position.x + PAD_BORDER_INSET_M,
						"b": pad.end.x - PAD_BORDER_INSET_M,
						"fixed": pad.position.y + PAD_BORDER_INSET_M,
						"horiz": true,
					}
				)
			)
		if wall != "S":
			(
				edges
				. append(
					{
						"a": pad.position.x + PAD_BORDER_INSET_M,
						"b": pad.end.x - PAD_BORDER_INSET_M,
						"fixed": pad.end.y - PAD_BORDER_INSET_M,
						"horiz": true,
					}
				)
			)
		if wall != "W":
			(
				edges
				. append(
					{
						"a": pad.position.y + PAD_BORDER_INSET_M,
						"b": pad.end.y - PAD_BORDER_INSET_M,
						"fixed": pad.position.x + PAD_BORDER_INSET_M,
						"horiz": false,
					}
				)
			)
		if wall != "E":
			(
				edges
				. append(
					{
						"a": pad.position.y + PAD_BORDER_INSET_M,
						"b": pad.end.y - PAD_BORDER_INSET_M,
						"fixed": pad.end.x - PAD_BORDER_INSET_M,
						"horiz": false,
					}
				)
			)
		for e in edges:
			var spans: Array[Vector2] = [Vector2(e["a"], e["b"])]
			var fixed: float = e["fixed"]
			var horiz: bool = e["horiz"]
			if not horiz and runway_south_z > -INF:
				spans = _subtract_interval(spans, -INF, runway_south_z + 0.15)
			for strip in strip_list:
				if strip.has("quad"):
					continue
				var sr: Rect2 = (strip["rect"] as Rect2).grow(0.3)
				if horiz and fixed >= sr.position.y and fixed <= sr.end.y:
					spans = _subtract_interval(spans, sr.position.x, sr.end.x)
				elif not horiz and fixed >= sr.position.x and fixed <= sr.end.x:
					spans = _subtract_interval(spans, sr.position.y, sr.end.y)
			for other_idx in pad_list.size():
				if other_idx == idx:
					continue
				var pr := pad_list[other_idx].grow(0.3)
				if horiz and fixed >= pr.position.y and fixed <= pr.end.y:
					spans = _subtract_interval(spans, pr.position.x, pr.end.x)
				elif not horiz and fixed >= pr.position.x and fixed <= pr.end.x:
					spans = _subtract_interval(spans, pr.position.y, pr.end.y)
			for span in spans:
				_add_dashed_segment(span.x, span.y, fixed, horiz, pad_y, verts, normals, uvs, index)


static func _pad_wall_edge(
	pad: Rect2, strip_list: Array[Dictionary], stand_pts: PackedVector3Array
) -> String:
	var reach := StandPlacement.NOSE_GAP_M + StandPlacement.NOSE_M
	for pt in stand_pts:
		if pad.has_point(Vector2(pt.x, pt.z)):
			if absf(pad.end.y - pt.z - reach) < 0.25:
				return "S"
			if absf(pad.end.x - pt.x - reach) < 0.25:
				return "E"
			if absf(pt.x - pad.position.x - reach) < 0.25:
				return "W"
	for strip in strip_list:
		if strip.has("quad"):
			continue
		var sr: Rect2 = strip["rect"]
		if strip.get("row", false):
			var cy := sr.get_center().y
			if cy >= pad.position.y and cy <= pad.end.y:
				if (
					not strip.get("east_cut", false)
					and absf(sr.end.x - pad.end.x) < 0.25
					and sr.position.x < pad.position.x + 1.0
				):
					return "E"
				if (
					not strip.get("west_cut", false)
					and absf(sr.position.x - pad.position.x) < 0.25
					and sr.end.x > pad.end.x - 1.0
				):
					return "W"
		elif strip["across_x"]:
			var cx := sr.get_center().x
			if cx >= pad.position.x and cx <= pad.end.x:
				if absf(sr.end.y - pad.end.y) < 0.25 and sr.position.y < pad.position.y + 1.0:
					return "S"
	return "S"


static func _add_dashed_segment(
	s0: float,
	s1: float,
	fixed: float,
	horiz: bool,
	y: float,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var cur := s0
	var toggle := 0
	while cur < s1 - 0.3:
		var end_s := minf(cur + DASH_LEN_M, s1)
		var uv := RED_UV if toggle % 2 == 0 else WHITE_UV
		if horiz:
			_add_rect(
				Rect2(cur, fixed - PAD_BORDER_W * 0.5, end_s - cur, PAD_BORDER_W),
				y,
				uv,
				verts,
				normals,
				uvs,
				index
			)
		else:
			_add_rect(
				Rect2(fixed - PAD_BORDER_W * 0.5, cur, PAD_BORDER_W, end_s - cur),
				y,
				uv,
				verts,
				normals,
				uvs,
				index
			)
		cur += DASH_LEN_M + DASH_GAP_M
		toggle += 1


static func _add_rect(
	rect: Rect2,
	y: float,
	uv: Vector2,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	if rect.size.x <= 0.001 or rect.size.y <= 0.001:
		return
	var base := verts.size()
	verts.append(Vector3(rect.position.x, y, rect.position.y))
	verts.append(Vector3(rect.end.x, y, rect.position.y))
	verts.append(Vector3(rect.end.x, y, rect.end.y))
	verts.append(Vector3(rect.position.x, y, rect.end.y))
	for _i in 4:
		normals.append(Vector3.UP)
		uvs.append(uv)
	index.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))


## Curved fillets at 90-degree corners, T-junctions, and runway-exit throats:
## {"corner", "dir_u", "dir_v", "radius", "clip_runway"}.
static func fillets(
	strip_list: Array[Dictionary], runway_south_z := -INF, pad_list: Array[Rect2] = []
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen := {}
	for h in strip_list:
		if h.has("quad") or h["across_x"]:
			continue
		var hr: Rect2 = h["rect"]
		for v in strip_list:
			if v.has("quad") or not v["across_x"]:
				continue
			_collect_hv_fillets(out, seen, hr, v["rect"], strip_list, pad_list, runway_south_z)
	if runway_south_z > -INF:
		for v in strip_list:
			if v.has("quad") or not v["across_x"]:
				continue
			var vr: Rect2 = v["rect"]
			if (
				vr.position.y >= runway_south_z - TaxiPaving.SAME_M
				or vr.end.y <= runway_south_z + TaxiPaving.SAME_M
			):
				continue
			for sign_x: float in [-1.0, 1.0]:
				var cx := vr.position.x if sign_x < 0.0 else vr.end.x
				_try_add_fillet(
					out,
					seen,
					Vector2(cx, runway_south_z),
					Vector2(sign_x, 0.0),
					Vector2(0.0, 1.0),
					true,
					strip_list,
					pad_list,
					runway_south_z
				)
	return out


## Builds the curved corner fillets and dark paved asphalt shoulders outside
## exposed taxiway boundaries (clipped clear of abutting strips, stand pads, and
## runway_south_z). Returns an empty ArrayMesh if nothing is built.
static func shoulders_mesh_of(
	strip_list: Array[Dictionary], pad_list: Array[Rect2] = [], runway_south_z := -INF
) -> ArrayMesh:
	var out := ArrayMesh.new()
	if strip_list.is_empty():
		return out
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	var corner_fillets := fillets(strip_list, runway_south_z, pad_list)
	var fillet_uv := Vector2(TaxiPaving.ASPHALT_U, TaxiPaving.ASPHALT_V_FROM)
	for f in corner_fillets:
		_add_fillet_geometry(f, fillet_uv, verts, normals, uvs, index)
	_add_straight_shoulders(
		strip_list, pad_list, runway_south_z, corner_fillets, verts, normals, uvs, index
	)
	_add_convex_shoulder_caps(strip_list, pad_list, runway_south_z, verts, normals, uvs, index)
	if index.is_empty():
		return out
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = index
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	out.surface_set_material(0, TaxiPaving.MATERIAL)
	return out


static func _collect_hv_fillets(
	out: Array[Dictionary],
	seen: Dictionary,
	hr: Rect2,
	vr: Rect2,
	strip_list: Array[Dictionary],
	pad_list: Array[Rect2],
	runway_south_z: float
) -> void:
	var tol := TaxiPaving.SAME_M
	if vr.end.x > hr.position.x + tol and vr.position.x < hr.end.x - tol:
		if absf(vr.end.y - hr.position.y) < tol:
			for du in [Vector2(-1.0, 0.0), Vector2(1.0, 0.0)]:
				var cx := vr.position.x if du.x < 0.0 else vr.end.x
				_try_add_fillet(
					out,
					seen,
					Vector2(cx, hr.position.y),
					du,
					Vector2(0.0, -1.0),
					false,
					strip_list,
					pad_list,
					runway_south_z
				)
		elif absf(vr.position.y - hr.end.y) < tol:
			for du in [Vector2(-1.0, 0.0), Vector2(1.0, 0.0)]:
				var cx := vr.position.x if du.x < 0.0 else vr.end.x
				_try_add_fillet(
					out,
					seen,
					Vector2(cx, hr.end.y),
					du,
					Vector2(0.0, 1.0),
					false,
					strip_list,
					pad_list,
					runway_south_z
				)
	if hr.end.y > vr.position.y + tol and hr.position.y < vr.end.y - tol:
		if absf(hr.end.x - vr.position.x) < tol:
			for dv in [Vector2(0.0, -1.0), Vector2(0.0, 1.0)]:
				var cz := hr.position.y if dv.y < 0.0 else hr.end.y
				_try_add_fillet(
					out,
					seen,
					Vector2(vr.position.x, cz),
					Vector2(-1.0, 0.0),
					dv,
					false,
					strip_list,
					pad_list,
					runway_south_z
				)
		elif absf(hr.position.x - vr.end.x) < tol:
			for dv in [Vector2(0.0, -1.0), Vector2(0.0, 1.0)]:
				var cz := hr.position.y if dv.y < 0.0 else hr.end.y
				_try_add_fillet(
					out,
					seen,
					Vector2(vr.end.x, cz),
					Vector2(1.0, 0.0),
					dv,
					false,
					strip_list,
					pad_list,
					runway_south_z
				)


static func _try_add_fillet(
	out: Array[Dictionary],
	seen: Dictionary,
	corner: Vector2,
	dir_u: Vector2,
	dir_v: Vector2,
	clip_runway: bool,
	strip_list: Array[Dictionary],
	pad_list: Array[Rect2],
	runway_south_z: float
) -> void:
	var key := (
		"%d|%d|%d|%d|%d|%d"
		% [
			roundi(corner.x * 100.0),
			roundi(corner.y * 100.0),
			roundi(dir_u.x),
			roundi(dir_u.y),
			roundi(dir_v.x),
			roundi(dir_v.y),
		]
	)
	if seen.has(key):
		return
	var max_u := _arm_clearance(
		corner, dir_u, dir_v, strip_list, pad_list, runway_south_z, clip_runway
	)
	var max_v := _arm_clearance(
		corner, dir_v, dir_u, strip_list, pad_list, runway_south_z, clip_runway
	)
	var cap := TaxiPaving.RUNWAY_THROAT_RADIUS_M if clip_runway else TaxiPaving.FILLET_RADIUS_M
	var r := minf(cap, minf(max_u, max_v))
	if r < TaxiPaving.SHOULDER_WIDTH_M + 1.5:
		return
	var pocket := corner + (dir_u + dir_v) * (r * 0.25)
	if _pocket_occupied(pocket, strip_list, pad_list, runway_south_z):
		return
	if _fillet_conflicts(out, corner, dir_u, dir_v, r):
		return
	seen[key] = true
	(
		out
		. append(
			{
				"corner": corner,
				"dir_u": dir_u,
				"dir_v": dir_v,
				"radius": r,
				"clip_runway": clip_runway,
			}
		)
	)


static func _arm_clearance(
	corner: Vector2,
	dir: Vector2,
	other_dir: Vector2,
	strip_list: Array[Dictionary],
	pad_list: Array[Rect2],
	runway_south_z: float,
	clip_runway: bool
) -> float:
	var tol := TaxiPaving.SAME_M
	var limit := TaxiPaving.RUNWAY_THROAT_RADIUS_M if clip_runway else TaxiPaving.FILLET_RADIUS_M
	if dir.y < -0.5 and runway_south_z > -INF:
		limit = minf(limit, corner.y - runway_south_z)
	if not clip_runway and dir.y > 0.5 and runway_south_z > -INF and corner.y < runway_south_z:
		limit = minf(limit, runway_south_z - corner.y)
	var on_runway := clip_runway and absf(dir.y) < 0.5 and absf(corner.y - runway_south_z) < tol
	if not on_runway:
		limit = minf(limit, _edge_support_len(corner, dir, other_dir, strip_list, limit))
	var origin := corner + dir * 0.25 + other_dir * 0.25
	if TaxiPaving.covers(strip_list, Vector3(origin.x, 0.0, origin.y)):
		return 0.0
	for pad in pad_list:
		if pad.grow(tol).has_point(origin):
			return 0.0
	for strip in strip_list:
		if strip.has("quad"):
			continue
		var d := _ray_rect_dist(origin, dir, strip["rect"])
		if d > 0.0:
			limit = minf(limit, (d + 0.25) * 0.5 - 0.1)
	for pad in pad_list:
		var d := _ray_rect_dist(origin, dir, pad)
		if d > 0.0:
			limit = minf(limit, d + 0.15)
	return maxf(0.0, limit)


static func _edge_support_len(
	corner: Vector2, dir: Vector2, other_dir: Vector2, strip_list: Array[Dictionary], max_len: float
) -> float:
	var tol := TaxiPaving.SAME_M
	var reached := 0.0
	while reached < max_len:
		var probe := corner + dir * (reached + 0.1) - other_dir * 0.5
		var best := reached
		for strip in strip_list:
			if strip.has("quad"):
				continue
			var rect: Rect2 = strip["rect"]
			if rect.grow(tol).has_point(probe):
				best = maxf(best, _dist_to_exit(rect, corner, dir))
		if best <= reached + tol:
			break
		reached = best
	return reached


static func _dist_to_exit(rect: Rect2, pt: Vector2, dir: Vector2) -> float:
	if dir.x > 0.5:
		return rect.end.x - pt.x
	if dir.x < -0.5:
		return pt.x - rect.position.x
	if dir.y > 0.5:
		return rect.end.y - pt.y
	return pt.y - rect.position.y


static func _ray_rect_dist(origin: Vector2, dir: Vector2, rect: Rect2) -> float:
	var tol := TaxiPaving.SAME_M
	if absf(dir.x) > 0.5:
		if origin.y < rect.position.y - tol or origin.y > rect.end.y + tol:
			return -1.0
		if dir.x > 0.0 and rect.position.x >= origin.x - tol:
			return maxf(0.0, rect.position.x - origin.x)
		if dir.x < 0.0 and rect.end.x <= origin.x + tol:
			return maxf(0.0, origin.x - rect.end.x)
		return -1.0
	if origin.x < rect.position.x - tol or origin.x > rect.end.x + tol:
		return -1.0
	if dir.y > 0.0 and rect.position.y >= origin.y - tol:
		return maxf(0.0, rect.position.y - origin.y)
	if dir.y < 0.0 and rect.end.y <= origin.y + tol:
		return maxf(0.0, origin.y - rect.end.y)
	return -1.0


static func _pocket_occupied(
	pt: Vector2, strip_list: Array[Dictionary], pad_list: Array[Rect2], runway_south_z: float
) -> bool:
	if runway_south_z > -INF and pt.y < runway_south_z - TaxiPaving.SAME_M:
		return true
	return _any_covers(strip_list, pad_list, pt)


static func _any_covers(strip_list: Array[Dictionary], pad_list: Array[Rect2], pt: Vector2) -> bool:
	if TaxiPaving.covers(strip_list, Vector3(pt.x, 0.0, pt.y)):
		return true
	for pad in pad_list:
		if pad.grow(TaxiPaving.SAME_M).has_point(pt):
			return true
	return false


static func _fillet_conflicts(
	existing: Array[Dictionary], corner: Vector2, dir_u: Vector2, dir_v: Vector2, r: float
) -> bool:
	for f in existing:
		var fc: Vector2 = f["corner"]
		var fr: float = f["radius"]
		var fu: Vector2 = f["dir_u"]
		var fv: Vector2 = f["dir_v"]
		for pair: Array in [[dir_u, fu], [dir_u, fv], [dir_v, fu], [dir_v, fv]]:
			var my_d: Vector2 = pair[0]
			var their_d: Vector2 = pair[1]
			if my_d.dot(their_d) < -0.9 and absf((fc - corner).dot(Vector2(-my_d.y, my_d.x))) < 0.5:
				var span := (fc - corner).dot(my_d)
				if span > 0.0 and span < r + fr - 0.1:
					return true
	return false


static func _add_fillet_geometry(
	f: Dictionary,
	fillet_uv: Vector2,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var corner: Vector2 = f["corner"]
	var du: Vector2 = f["dir_u"]
	var dv: Vector2 = f["dir_v"]
	var r: float = f["radius"]
	var clip_runway: bool = f["clip_runway"]
	var sw := TaxiPaving.SHOULDER_WIDTH_M
	var center := corner + (du + dv) * r
	var sh_center := corner + du * (r + sw) + dv * r if clip_runway else center
	var sh_r := r if clip_runway else (r - sw)
	var sh_y := TaxiPaving.HEIGHT_M - TaxiPaving.SHOULDER_DROP_M
	var segs := TaxiPaving.FILLET_SEGMENTS
	for i in segs:
		var a0 := (PI * 0.5) * float(i) / float(segs)
		var a1 := (PI * 0.5) * float(i + 1) / float(segs)
		var n0 := du * cos(a0) + dv * sin(a0)
		var n1 := du * cos(a1) + dv * sin(a1)
		var p0 := center - n0 * r
		var p1 := center - n1 * r
		_add_flat_tri(corner, p0, p1, TaxiPaving.HEIGHT_M, fillet_uv, verts, normals, uvs, index)
		var s0 := sh_center - n0 * sh_r
		var s1 := sh_center - n1 * sh_r
		_add_flat_quad(p0, p1, s1, s0, sh_y, TaxiPaving.SHOULDER_UV, verts, normals, uvs, index)


static func _add_straight_shoulders(
	strip_list: Array[Dictionary],
	pad_list: Array[Rect2],
	runway_south_z: float,
	corner_fillets: Array[Dictionary],
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var sw := TaxiPaving.SHOULDER_WIDTH_M
	var sh_y := TaxiPaving.HEIGHT_M - TaxiPaving.SHOULDER_DROP_M
	var sh_uv := TaxiPaving.SHOULDER_UV
	for strip in strip_list:
		if strip.has("quad"):
			var quad: Array[Vector2] = strip["quad"]
			var a := (quad[0] + quad[3]) * 0.5
			var b := (quad[1] + quad[2]) * 0.5
			var dir := (b - a).normalized()
			var side := Vector2(-dir.y, dir.x)
			for s_sign: float in [-1.0, 1.0]:
				var n := side * s_sign
				var h := TaxiPaving.WIDTH_M * 0.5
				var p0 := a + n * h
				var p1 := b + n * h
				_add_flat_quad(
					p0, p1, p1 + n * sw, p0 + n * sw, sh_y, sh_uv, verts, normals, uvs, index
				)
			continue
		var rect: Rect2 = strip["rect"]
		for sign_x: float in [-1.0, 1.0]:
			var edge_x := rect.position.x if sign_x < 0.0 else rect.end.x
			var spans := _shoulder_spans(
				rect.position.y,
				rect.end.y,
				edge_x,
				sign_x,
				false,
				strip,
				strip_list,
				pad_list,
				runway_south_z,
				corner_fillets
			)
			var x0 := edge_x - sw if sign_x < 0.0 else edge_x
			for span in spans:
				_add_rect(
					Rect2(x0, span.x, sw, span.y - span.x), sh_y, sh_uv, verts, normals, uvs, index
				)
		for sign_z: float in [-1.0, 1.0]:
			var edge_z := rect.position.y if sign_z < 0.0 else rect.end.y
			var spans := _shoulder_spans(
				rect.position.x,
				rect.end.x,
				edge_z,
				sign_z,
				true,
				strip,
				strip_list,
				pad_list,
				runway_south_z,
				corner_fillets
			)
			var z0 := edge_z - sw if sign_z < 0.0 else edge_z
			for span in spans:
				_add_rect(
					Rect2(span.x, z0, span.y - span.x, sw), sh_y, sh_uv, verts, normals, uvs, index
				)


static func _shoulder_spans(
	from_s: float,
	to_s: float,
	edge_coord: float,
	out_sign: float,
	horizontal: bool,
	owner_strip: Dictionary,
	strip_list: Array[Dictionary],
	pad_list: Array[Rect2],
	runway_south_z: float,
	corner_fillets: Array[Dictionary]
) -> Array[Vector2]:
	var tol := TaxiPaving.SAME_M
	var intervals: Array[Vector2] = [Vector2(from_s, to_s)]
	var probe := edge_coord + out_sign * 0.25
	if not horizontal and runway_south_z > -INF:
		intervals = _subtract_interval(intervals, -INF, runway_south_z, tol)
	if horizontal and edge_coord <= runway_south_z + tol and out_sign < 0.0:
		return []
	if horizontal and probe <= runway_south_z:
		return []
	for other in strip_list:
		if other == owner_strip or other.has("quad"):
			continue
		var or_rect: Rect2 = other["rect"].grow(tol)
		if horizontal and probe >= or_rect.position.y and probe <= or_rect.end.y:
			intervals = _subtract_interval(intervals, or_rect.position.x, or_rect.end.x, tol)
		elif not horizontal and probe >= or_rect.position.x and probe <= or_rect.end.x:
			intervals = _subtract_interval(intervals, or_rect.position.y, or_rect.end.y, tol)
	for pad in pad_list:
		var pr := pad.grow(tol)
		if horizontal and probe >= pr.position.y and probe <= pr.end.y:
			intervals = _subtract_interval(intervals, pr.position.x, pr.end.x, tol)
		elif not horizontal and probe >= pr.position.x and probe <= pr.end.x:
			intervals = _subtract_interval(intervals, pr.position.y, pr.end.y, tol)
	return _trim_fillet_arms(intervals, edge_coord, out_sign, horizontal, corner_fillets, tol)


static func _trim_fillet_arms(
	intervals: Array[Vector2],
	edge_coord: float,
	out_sign: float,
	horizontal: bool,
	corner_fillets: Array[Dictionary],
	min_keep: float
) -> Array[Vector2]:
	var tol := TaxiPaving.SAME_M
	for f in corner_fillets:
		var fc: Vector2 = f["corner"]
		var fr: float = f["radius"]
		var fu: Vector2 = f["dir_u"]
		var fv: Vector2 = f["dir_v"]
		for arm_pair: Array in [[fu, fv], [fv, fu]]:
			var along: Vector2 = arm_pair[0]
			var perp: Vector2 = arm_pair[1]
			var h_hit := (
				horizontal
				and absf(along.x) > 0.5
				and absf(fc.y - edge_coord) < tol
				and perp.y * out_sign > 0.5
			)
			var v_hit := (
				not horizontal
				and absf(along.y) > 0.5
				and absf(fc.x - edge_coord) < tol
				and perp.x * out_sign > 0.5
			)
			if h_hit:
				intervals = _subtract_interval(
					intervals,
					minf(fc.x, fc.x + along.x * fr),
					maxf(fc.x, fc.x + along.x * fr),
					min_keep
				)
			elif v_hit:
				intervals = _subtract_interval(
					intervals,
					minf(fc.y, fc.y + along.y * fr),
					maxf(fc.y, fc.y + along.y * fr),
					min_keep
				)
	return intervals


static func _add_convex_shoulder_caps(
	strip_list: Array[Dictionary],
	pad_list: Array[Rect2],
	runway_south_z: float,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var sh_y := TaxiPaving.HEIGHT_M - TaxiPaving.SHOULDER_DROP_M
	var sw := TaxiPaving.SHOULDER_WIDTH_M
	var seen := {}
	for strip in strip_list:
		if strip.has("quad"):
			continue
		var rect: Rect2 = strip["rect"]
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var corner := Vector2(
					rect.position.x if sx < 0.0 else rect.end.x,
					rect.position.y if sz < 0.0 else rect.end.y
				)
				if runway_south_z > -INF and corner.y <= runway_south_z + TaxiPaving.SAME_M:
					continue
				var key := "%d|%d" % [roundi(corner.x * 100.0), roundi(corner.y * 100.0)]
				if seen.has(key):
					continue
				var free := true
				for probe: Vector2 in [
					corner + Vector2(sx * 0.25, 0.0),
					corner + Vector2(0.0, sz * 0.25),
					corner + Vector2(sx * 0.25, sz * 0.25),
				]:
					if _any_covers(strip_list, pad_list, probe):
						free = false
						break
				if not free:
					continue
				seen[key] = true
				var du := Vector2(sx, 0.0)
				var dv := Vector2(0.0, sz)
				for i in 4:
					var a0 := (PI * 0.5) * float(i) / 4.0
					var a1 := (PI * 0.5) * float(i + 1) / 4.0
					var p0 := corner + (du * cos(a0) + dv * sin(a0)) * sw
					var p1 := corner + (du * cos(a1) + dv * sin(a1)) * sw
					_add_flat_tri(
						corner, p0, p1, sh_y, TaxiPaving.SHOULDER_UV, verts, normals, uvs, index
					)


static func _add_flat_tri(
	a: Vector2,
	b: Vector2,
	c: Vector2,
	y: float,
	uv: Vector2,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var tri: Array[Vector2] = [a, b, c]
	var area := _signed_area(tri)
	if absf(area) < TaxiPaving.SAME_M * TaxiPaving.SAME_M:
		return
	if area < 0.0:
		tri = [a, c, b]
	var base := verts.size()
	for p in tri:
		verts.append(Vector3(p.x, y, p.y))
		normals.append(Vector3.UP)
		uvs.append(uv)
	index.append_array(PackedInt32Array([base, base + 1, base + 2]))


static func _add_flat_quad(
	a: Vector2,
	b: Vector2,
	c: Vector2,
	d: Vector2,
	y: float,
	uv: Vector2,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	_add_flat_tri(a, b, c, y, uv, verts, normals, uvs, index)
	_add_flat_tri(a, c, d, y, uv, verts, normals, uvs, index)


static func _signed_area(corners: Array[Vector2]) -> float:
	var total := 0.0
	for i in corners.size():
		var next := corners[(i + 1) % corners.size()]
		total += corners[i].x * next.y - next.x * corners[i].y
	return total
