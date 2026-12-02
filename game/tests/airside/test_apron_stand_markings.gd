class_name TestApronStandMarkings
extends GdUnitTestSuite
## Verifies main stands, Remote Stand R1, and apron shuttle bus bays build
## non-empty painted tarmac marking meshes cleanly above the site slab with
## zero Z-fighting and zero orphans on teardown.

const MAIN_SCENE := "res://main/main.tscn"
const SITE := preload("res://build/terminal_site.tres")

var _airside: Airside
var _grid: BuildGrid


func before() -> void:
	var state: SceneState = (load(MAIN_SCENE) as PackedScene).get_state()
	_airside = Airside.new()
	for i in state.get_node_count():
		var props := {}
		for k in state.get_node_property_count(i):
			props[state.get_node_property_name(i, k)] = state.get_node_property_value(i, k)
		if String(state.get_node_path(i, true)) == "./Airside":
			if state.get_node_type(i) == &"Marker3D":
				var marker := Marker3D.new()
				marker.name = state.get_node_name(i)
				marker.transform = props.get(&"transform", Transform3D.IDENTITY)
				_airside.add_child(marker)
		elif String(state.get_node_path(i)) == "./Airside":
			_airside.links = props[&"links"]
	add_child(_airside)
	_grid = BuildGrid.new(SITE.grid_size, SITE.grid_origin)


func after() -> void:
	_airside.free()


func after_test() -> void:
	_airside.set_gate_stands({})
	_airside.set_gate_classes({})
	_airside.set_remote_stands({}, {})
	_airside.set_bus_bays({})


func test_main_and_remote_stand_r1_markings_sit_above_site_slab() -> void:
	var main_stand := StandPlacement.for_cell(_grid, Vector2i(98, 124))
	var r1_stand := RemoteStands.stand_for_cell(_grid, Vector2i(130, 80))
	_airside.set_gate_classes({"A": PlaneClasses.MEDIUM})
	assert_bool(_airside.set_gate_stands({"A": main_stand})).is_true()
	assert_bool(_airside.set_remote_stands({"R1": r1_stand}, {"R1": PlaneClasses.SMALL})).is_true()

	var marks_mesh := _airside.paving._markings.mesh as ArrayMesh
	assert_object(marks_mesh).is_not_null()
	assert_int(marks_mesh.get_surface_count()).is_greater(0)
	var arrays := marks_mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	assert_int(verts.size()).is_greater(20)

	var r1_pt := StandPlacement.stand_point(r1_stand)
	var main_pt := StandPlacement.stand_point(main_stand)
	var saw_main_lead_in := false
	var saw_r1_lead_in := false
	var saw_r1_box := false
	var r1_pad := TaxiPaving.pad_for(r1_stand, [PlaneClasses.SMALL])
	for i in range(0, verts.size(), 4):
		var v0 := verts[i]
		var v2 := verts[i + 2]
		var qx := 0.5 * (v0.x + v2.x)
		var qz := 0.5 * (v0.z + v2.z)
		var qw := absf(v2.x - v0.x)
		var qh := absf(v2.z - v0.z)
		if uvs[i].is_equal_approx(TaxiPaving.MARKING_UV):
			if absf(qx - main_pt.x) < 0.25 and qw < 0.5 and qh > 2.0 and qz < main_pt.z:
				saw_main_lead_in = true
				assert_float(v0.y).is_greater(SITE.ground_height + 0.005)
			if absf(qx - r1_pt.x) < 0.25 and qw < 0.5 and qh > 2.0 and qz < r1_pt.z:
				saw_r1_lead_in = true
				assert_float(v0.y).is_greater(SITE.ground_height + 0.005)
			if r1_pad.has_point(Vector2(qx, qz)) and (qw > 2.0 or qh > 2.0):
				saw_r1_box = true
				assert_float(v0.y).is_greater(SITE.ground_height + 0.005)
	assert_bool(saw_main_lead_in).is_true()
	assert_bool(saw_r1_lead_in).is_true()
	assert_bool(saw_r1_box).is_true()


func test_bus_bay_markings_build_above_slab_with_yellow_box_and_white_crosswalk() -> void:
	var n_stand := StandPlacement.for_cell(_grid, Vector2i(98, 124))
	var w_stand := StandPlacement.for_cell(_grid, Vector2i(85, 130), 0, StandPlacement.WEST)
	var bays := {
		"B1": BusBays.bay_rect(n_stand),
		"B2": BusBays.bay_rect(w_stand),
	}
	_airside.set_bus_bays(bays)
	for gate: String in bays:
		assert_bool(_airside.props.bus_bay_nodes.has(gate)).is_true()
		var node := _airside.props.bus_bay_nodes[gate]["node"] as MeshInstance3D
		assert_object(node).is_not_null()
		var mesh := node.mesh as ArrayMesh
		assert_object(mesh).is_not_null()
		assert_int(mesh.get_surface_count()).is_equal(1)
		assert_object(mesh.surface_get_material(0)).is_same(TaxiMarkings.material())
		var arrays := mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		assert_int(verts.size()).is_greater(24)
		var saw_yellow := false
		var saw_white := false
		for i in verts.size():
			assert_float(verts[i].y).is_greater(SITE.ground_height + 0.005)
			if uvs[i].is_equal_approx(TaxiPaving.MARKING_UV):
				saw_yellow = true
			elif uvs[i].is_equal_approx(TaxiMarkings.WHITE_UV):
				saw_white = true
		assert_bool(saw_yellow).is_true()
		assert_bool(saw_white).is_true()
