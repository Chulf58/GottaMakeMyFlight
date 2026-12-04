class_name TestAirfieldPavingFillets
extends GdUnitTestSuite
## Regression tests for Airfield Surface Zoning & Curved Taxiway Fillets
## (decision e4282328): asphalt taxiways exposed cleanly above OwnedPaving
## concrete slabs, world-space expansion-joint concrete shader on Lot_* slabs
## with kerbs intact, curved corner/runway-throat fillets + 2.5 m asphalt
## shoulders + curved double-yellow edge arcs, and turf infield buffers.

const SITE := preload("res://build/terminal_site.tres")
const SITE_SCENE := preload("res://assets/buildings/tp_airport_site.glb")

var _airside: Airside
var _site: Node3D
var _land: LandPlots
var _paving: OwnedPaving


func before() -> void:
	_airside = TestStandLaneClearance.scene_airside()
	add_child(_airside)
	_site = SITE_SCENE.instantiate()
	_site.position = Vector3(0.0, 0.0, -80.0)
	add_child(_site)
	_land = LandPlots.for_site(SITE)
	_land.own_start(SITE)
	_paving = OwnedPaving.new()
	_paving.bind(_site, _land)


func after() -> void:
	_paving.free()
	_site.free()
	_airside.free()


func after_test() -> void:
	_airside.set_gate_stands({})
	_airside.set_gate_classes({})


func test_asphalt_strips_sit_above_owned_concrete_and_markings_above_asphalt() -> void:
	var at := Vector3(-26.0, 0.0, -120.0)
	var concrete_y := SITE.ground_height
	var asphalt_y := TaxiPavingSite.lift_at(at)
	assert_float(asphalt_y).is_equal_approx(concrete_y + TaxiPavingSite.SITE_LIFT_M, 0.0001)
	assert_float(asphalt_y).is_greater(concrete_y + 0.003)

	var runway_south := Airside.runway_south()
	var layouts: Array[Dictionary] = [
		{},
		{
			"A": StandPlacement.make(1, -22.5, -200.0),
			"B": StandPlacement.make(2, 21.5, -200.0),
		},
		{
			"A": StandPlacement.make(0, 0.0, -149.5, StandPlacement.WEST),
			"B": StandPlacement.make(0, 0.0, -129.5, StandPlacement.EAST),
		},
	]
	for stands in layouts:
		assert_bool(_airside.set_gate_stands(stands)).is_true()
		var raw_marks := TaxiMarkings.mesh_of(
			_airside.paving.shown,
			_airside.paving.pads,
			_airside.hold_points(),
			_airside.stand_points(),
			runway_south
		)
		var raw_verts: PackedVector3Array = raw_marks.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		assert_int(raw_verts.size() % 4).is_equal(0)

		var marks := _airside.paving._markings.mesh as ArrayMesh
		assert_object(marks).is_not_null()
		var arrays := marks.surface_get_arrays(0)
		var m_verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var m_index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		assert_int(m_index.size()).is_greater(0)
		assert_int(m_index.size() % 3).is_equal(0)
		for t in range(0, m_index.size(), 3):
			var a := m_verts[m_index[t]]
			var b := m_verts[m_index[t + 1]]
			var c := m_verts[m_index[t + 2]]
			assert_float((b - a).cross(c - a).y).is_less(0.0)
		var saw_site_mark := false
		for v in m_verts:
			assert_float(v.z).is_greater_equal(runway_south - 0.01)
			if v.z > -205.0 and v.z < -65.0 and absf(v.x) < 124.0:
				saw_site_mark = true
				assert_float(v.y).is_greater(asphalt_y + 0.005)
		assert_bool(saw_site_mark).is_true()


func test_owned_paving_applies_outline_free_world_concrete_shader_to_plots_only() -> void:
	var mat := OwnedPaving.APRON_CONCRETE_MATERIAL as ShaderMaterial
	assert_object(mat).is_not_null()
	assert_object(mat.next_pass).is_null()
	assert_str(mat.resource_path).starts_with("res://assets/airside/materials/")
	assert_str(mat.shader.resource_path).is_equal("res://shaders/apron_concrete_toon.gdshader")
	assert_bool(mat.shader.code.contains("world_pos.xz")).is_true()
	assert_bool(mat.shader.code.contains("slab_size_m")).is_true()

	var plot_meshes := OwnedPaving.plot_meshes(_site)
	assert_int(plot_meshes.size()).is_equal(72)
	for mi: MeshInstance3D in plot_meshes.values():
		assert_object(mi.material_override).is_same(mat)

	var kerb_meshes := OwnedPaving.kerb_meshes(_site)
	assert_int(kerb_meshes.size()).is_equal(252)
	for kerb: MeshInstance3D in kerb_meshes.values():
		assert_object(kerb.material_override).is_same(mat)


func test_curved_fillets_and_shoulders_build_at_corners_and_runway_throats() -> void:
	var runway_south := Airside.runway_south()
	var corner_fillets := TaxiMarkings.fillets(
		_airside.paving.shown, runway_south, _airside.paving.pads
	)
	assert_int(corner_fillets.size()).is_greater_equal(6)
	var saw_throat := false
	var saw_link_corner := false
	for f in corner_fillets:
		var r: float = f["radius"]
		assert_float(r).is_between(7.0 - 0.01, 12.0 + 0.01)
		if bool(f["clip_runway"]):
			saw_throat = true
			assert_float(f["corner"].y).is_equal_approx(runway_south, 0.01)
		elif absf(f["corner"].y - (-269.0)) < 0.1:
			saw_link_corner = true
	assert_bool(saw_throat).is_true()
	assert_bool(saw_link_corner).is_true()

	var shoulders := _airside.paving._shoulders.mesh as ArrayMesh
	assert_object(shoulders).is_not_null()
	assert_int(shoulders.get_surface_count()).is_equal(2)
	var arrays := shoulders.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var saw_shoulder_uv := false
	var saw_fillet_uv := false
	for uv in uvs:
		if is_equal_approx(uv.x, TaxiPaving.SHOULDER_U):
			saw_shoulder_uv = true
		elif is_equal_approx(uv.x, TaxiPaving.ASPHALT_U):
			saw_fillet_uv = true
	assert_bool(saw_shoulder_uv).is_true()
	assert_bool(saw_fillet_uv).is_true()
	for t in range(0, index.size(), 3):
		var a := verts[index[t]]
		var b := verts[index[t + 1]]
		var c := verts[index[t + 2]]
		assert_float((b - a).cross(c - a).y).is_less(0.0)


func test_turf_ground_and_paving_shaders_keep_infield_and_shoulder_bands() -> void:
	var ground_shader := load("res://shaders/airfield_ground_toon.gdshader") as Shader
	assert_object(ground_shader).is_not_null()
	assert_bool(ground_shader.code.contains("infield_band")).is_true()
	assert_bool(ground_shader.code.contains("abs(xz.x)")).is_true()
	assert_bool(ground_shader.code.contains("lane_shoulder")).is_true()
	assert_bool(ground_shader.code.contains("rwy_shoulder")).is_true()

	var paving_shader := load("res://shaders/taxi_paving_toon.gdshader") as Shader
	assert_object(paving_shader).is_not_null()
	assert_bool(paving_shader.code.contains("is_shoulder")).is_true()
