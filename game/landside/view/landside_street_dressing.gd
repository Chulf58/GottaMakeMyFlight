class_name LandsideStreetDressing
extends Node3D
## Mounts the 5-segment tiled east/west highway extensions (+-608 m),
## crosswalks, forecourt props, south verge and outer woodland dressing, and the
## SE Toon City backdrop directly under LandsidePlaces so main.tscn stays untouched.

const ROAD_EXT_LENGTH := 113.0
const ROAD_EXT_SEGMENTS := 5
const EXT_END_X := 608.0
const ROAD_HALF_WIDTH := 6.0
const VEHICLE_HALF_LENGTH := 2.6
const ROAD_CENTER_Z := -46.0
const ROAD_Y := 0.10
const SIDEWALK_Y := 0.20
const GROUND_Y := -0.10
const SE_URBAN_MIN_X := 147.0
const SE_URBAN_MAX_X := 333.0
const SE_URBAN_MIN_Z := -2.0
const SE_URBAN_MAX_Z := 122.0

const SCENES := {
	"road_ext": preload("res://assets/landside/landside_road_ext.glb"),
	"crosswalk": preload("res://assets/landside/landside_crosswalk.glb"),
	"bollard": preload("res://assets/landside/landside_bollard.glb"),
	"lamp_ped": preload("res://assets/landside/tc_streetlight_1a.glb"),
	"lamp_hwy": preload("res://assets/landside/tc_streetlight_2a.glb"),
	"signpost": preload("res://assets/landside/tp_signpost_01a.glb"),
	"tree_leaf": preload("res://assets/landside/tc_tree_2d.glb"),
	"tree_planter": preload("res://assets/landside/tc_tree_3a.glb"),
	"pine": preload("res://assets/landside/tp_pine_tree_02a.glb"),
	"bush_pot": preload("res://assets/landside/tc_bush_2a.glb"),
	"bush_hedge": preload("res://assets/decor/tc_bush_1a.glb"),
	"bench": preload("res://assets/decor/tc_bench_1a.glb"),
	"trash": preload("res://assets/decor/tc_trash_can_1a.glb"),
	"tc_umbrella_1a": preload("res://assets/decor/tc_umbrella_1a.glb"),
	"tc_umbrella_2a": preload("res://assets/decor/tc_umbrella_2a.glb"),
	"tc_bicycle_stand_1a": preload("res://assets/decor/tc_bicycle_stand_1a.glb"),
	"tc_hydrant_1a": preload("res://assets/decor/tc_hydrant_1a.glb"),
	"hwy_fence": preload("res://assets/toon_city/tc_highway_fence_1a.glb"),
	"metal_fence": preload("res://assets/toon_city/tc_metal_fence_3a.glb"),
	"barrier": preload("res://assets/toon_city/tc_concrete_barrier_2a.glb"),
	"gantry_1a": preload("res://assets/toon_city/tc_highway_streetsign_1a.glb"),
	"gantry_1b": preload("res://assets/toon_city/tc_highway_streetsign_1b.glb"),
	"billboard_small": preload("res://assets/toon_city/tc_billboard_1a.glb"),
	"billboard_large": preload("res://assets/toon_city/tc_billboard_3a.glb"),
	"tree_1c": preload("res://assets/toon_city/tc_tree_1c.glb"),
	"tree_4a": preload("res://assets/toon_city/tc_tree_4a.glb"),
	"tree_5a": preload("res://assets/toon_city/tc_tree_5a.glb"),
	"tree_5d": preload("res://assets/toon_city/tc_tree_5d.glb"),
	"bush_1b": preload("res://assets/toon_city/tc_bush_1b.glb"),
	"bush_2b": preload("res://assets/toon_city/tc_bush_2b.glb"),
	"brownstone_1a": preload("res://assets/toon_city/tc_brownstone_1a.glb"),
	"brownstone_2a": preload("res://assets/toon_city/tc_brownstone_2a.glb"),
	"building_4a": preload("res://assets/toon_city/tc_building_4a.glb"),
	"building_10a": preload("res://assets/toon_city/tc_building_10a.glb"),
	"building_17a": preload("res://assets/toon_city/tc_building_17a.glb"),
	"skyscraper_1a": preload("res://assets/toon_city/tc_skyscraper_1a.glb"),
	"skyscraper_2a": preload("res://assets/toon_city/tc_skyscraper_2a.glb"),
}

const HALF_EXTENTS := {
	"bollard": Vector2(0.15, 0.15),
	"lamp_ped": Vector2(0.36, 0.36),
	"lamp_hwy": Vector2(0.42, 0.42),
	"signpost": Vector2(0.80, 0.21),
	"tree_leaf": Vector2(1.65, 1.65),
	"tree_planter": Vector2(1.44, 1.44),
	"pine": Vector2(1.35, 1.35),
	"bush_pot": Vector2(0.56, 0.56),
	"bush_hedge": Vector2(0.90, 0.90),
	"bench": Vector2(0.38, 0.98),
	"trash": Vector2(0.35, 0.35),
	"tc_umbrella_1a": Vector2(0.74, 0.74),
	"tc_umbrella_2a": Vector2(1.07, 1.07),
	"tc_bicycle_stand_1a": Vector2(1.30, 1.30),
	"tc_hydrant_1a": Vector2(0.23, 0.20),
	"hwy_fence": Vector2(0.30, 4.50),
	"metal_fence": Vector2(0.15, 2.05),
	"barrier": Vector2(0.40, 0.95),
	"gantry_1a": Vector2(10.70, 1.35),
	"gantry_1b": Vector2(10.70, 1.35),
	"billboard_small": Vector2(0.81, 0.25),
	"billboard_large": Vector2(1.88, 5.20),
	"tree_1c": Vector2(4.12, 3.96),
	"tree_4a": Vector2(1.67, 1.67),
	"tree_5a": Vector2(2.61, 3.11),
	"tree_5d": Vector2(2.24, 2.12),
	"bush_1b": Vector2(1.05, 0.97),
	"bush_2b": Vector2(1.01, 1.01),
	"brownstone_1a": Vector2(6.09, 12.00),
	"brownstone_2a": Vector2(6.01, 12.00),
	"building_4a": Vector2(6.05, 6.10),
	"building_10a": Vector2(7.00, 11.00),
	"building_17a": Vector2(21.00, 11.00),
	"skyscraper_1a": Vector2(14.00, 14.00),
	"skyscraper_2a": Vector2(14.00, 14.00),
}


func _ready() -> void:
	name = "LandsideStreetDressing"
	for spec in road_specs():
		_spawn_entry(spec)
	for spec in prop_specs():
		_spawn_entry(spec)
	_spawn_woodland_multimeshes()


func _spawn_entry(spec: Dictionary) -> void:
	var kind: String = spec["kind"]
	var packed: PackedScene = SCENES[kind]
	var inst := packed.instantiate() as Node3D
	inst.name = spec["name"]
	inst.position = spec["pos"]
	inst.rotation.y = spec["rot_y"]
	add_child(inst)


func _spawn_woodland_multimeshes() -> void:
	var specs := woodland_multimesh_specs()
	var by_kind: Dictionary = {}
	for spec: Dictionary in specs:
		var kind: String = spec["kind"]
		var list: Array = by_kind.get(kind, [])
		list.append(spec)
		by_kind[kind] = list
	var kinds: Array = by_kind.keys()
	kinds.sort()
	for kind: String in kinds:
		var packed: PackedScene = SCENES[kind]
		var sample := packed.instantiate() as Node3D
		var mesh_node := _first_mesh_instance(sample)
		if mesh_node == null or mesh_node.mesh == null:
			sample.free()
			continue
		var local_xform := _node_local_transform(sample, mesh_node)
		var mesh := mesh_node.mesh
		var mat_override := mesh_node.material_override
		sample.free()
		var items: Array = by_kind[kind]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = items.size()
		for i in items.size():
			var spec: Dictionary = items[i]
			var s := float(spec.get("scale", 1.0))
			var basis := Basis(Vector3.UP, float(spec["rot_y"])) * Basis.from_scale(Vector3.ONE * s)
			mm.set_instance_transform(i, Transform3D(basis, spec["pos"] as Vector3) * local_xform)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "OuterWoodland_%s" % kind
		mmi.multimesh = mm
		if mat_override != null:
			mmi.material_override = mat_override
		add_child(mmi)


static func _first_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for child in node.get_children():
		var found := _first_mesh_instance(child)
		if found != null:
			return found
	return null


static func _node_local_transform(root: Node3D, target: Node3D) -> Transform3D:
	var chain: Array[Transform3D] = []
	var cur: Node = target
	while cur != null and cur != root:
		if cur is Node3D:
			chain.append((cur as Node3D).transform)
		cur = cur.get_parent()
	var xform := Transform3D.IDENTITY
	for idx in range(chain.size() - 1, -1, -1):
		xform = xform * chain[idx]
	return xform


## Tiled highway extensions (5 x 113 m per side -> +-608 m) and Lot 2 crosswalk.
static func road_specs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in ROAD_EXT_SEGMENTS:
		(
			out
			. append(
				{
					"name": "RoadExtEast_%d" % i,
					"kind": "road_ext",
					"pos": Vector3(43.0 + float(i) * ROAD_EXT_LENGTH, 0.0, ROAD_CENTER_Z),
					"rot_y": 0.0,
				}
			)
		)
	for i in ROAD_EXT_SEGMENTS:
		(
			out
			. append(
				{
					"name": "RoadExtWest_%d" % i,
					"kind": "road_ext",
					"pos": Vector3(-43.0 - float(i) * ROAD_EXT_LENGTH, 0.0, ROAD_CENTER_Z),
					"rot_y": PI,
				}
			)
		)
	(
		out
		. append(
			{
				"name": "CrosswalkLot2",
				"kind": "crosswalk",
				"pos": Vector3(-2.0, ROAD_Y, 0.0),
				"rot_y": 0.0,
			}
		)
	)
	return out


## Street dressing props with world coordinates, yaw, and bounding half-extents.
static func prop_specs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	_append_forecourt_props(out)
	_append_highway_lamps_and_signs(out)
	_append_highway_verge_props(out)
	_append_greenery(out)
	_append_se_city_backdrop(out)
	return out


## Batched outer woodland trees & bushes (|x| in [258, 588]) for smooth highway horizon.
static func woodland_multimesh_specs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261205
	var kinds := ["tree_1c", "tree_4a", "tree_5a", "tree_5d", "bush_1b"]
	var placed: Array[Vector2] = []

	for side in [-1.0, 1.0]:
		var x := 258.0
		while x <= 584.0:
			var step_x := rng.randf_range(12.5, 18.0)
			# North treeline south of z = -88, clearing gantry legs near +-265 / +275.
			for row_z in [-56.8, -66.0, -76.5, -86.5]:
				var wx: float = side * (x + rng.randf_range(-3.0, 3.0))
				var wz: float = row_z + rng.randf_range(-2.2, 2.2)
				if absf(wx) < 258.0 or absf(wx) > 588.0:
					continue
				if wz > -56.4:
					continue
				if _near_gantry(wx, wz):
					continue
				if _too_close_tree(placed, Vector2(wx, wz), 5.6):
					continue
				var kind := _pick_tree_kind(rng, kinds, wz > -60.0)
				_add_woodland_item(out, placed, kind, wx, wz, rng)
			# South woodland: greenbelt corridor north of SE urban edge, dense east/west past x=344.
			var south_rows := [-34.5, -24.0, -14.5]
			if side < 0.0 or x >= 344.0:
				south_rows = [-34.5, -24.5, -14.0, -2.0, 11.0, 25.0, 40.0]
			for row_z in south_rows:
				var wx: float = side * (x + rng.randf_range(-3.2, 3.2))
				var wz: float = row_z + rng.randf_range(-2.2, 2.2)
				if absf(wx) < 258.0 or absf(wx) > 588.0:
					continue
				if wz < -35.8:
					continue
				if wx > 140.0 and wx < 341.0 and wz > -10.5:
					continue
				if _near_gantry(wx, wz):
					continue
				if _too_close_tree(placed, Vector2(wx, wz), 5.6):
					continue
				var kind := _pick_tree_kind(rng, kinds, wz < -32.5)
				_add_woodland_item(out, placed, kind, wx, wz, rng)
			x += step_x
	return out


static func _near_gantry(wx: float, wz: float) -> bool:
	for gx in [-265.0, 275.0]:
		if absf(wx - gx) < 7.0 and wz > -60.0 and wz < -32.0:
			return true
	return false


static func _too_close_tree(placed: Array[Vector2], pt: Vector2, min_dist: float) -> bool:
	for p in placed:
		if p.distance_to(pt) < min_dist:
			return true
	return false


static func _pick_tree_kind(rng: RandomNumberGenerator, kinds: Array, edge_strip: bool) -> String:
	if edge_strip:
		var edge_pool := ["tree_4a", "tree_5a", "tree_5d", "bush_1b"]
		return edge_pool[rng.randi_range(0, edge_pool.size() - 1)]
	return kinds[rng.randi_range(0, kinds.size() - 1)]


static func _add_woodland_item(
	out: Array[Dictionary],
	placed: Array[Vector2],
	kind: String,
	wx: float,
	wz: float,
	rng: RandomNumberGenerator,
) -> void:
	placed.append(Vector2(wx, wz))
	var scale := rng.randf_range(0.88, 1.18) if kind != "bush_1b" else rng.randf_range(0.95, 1.30)
	(
		out
		. append(
			{
				"kind": kind,
				"pos": Vector3(wx, GROUND_Y, wz),
				"rot_y": rng.randf_range(0.0, TAU),
				"scale": scale,
			}
		)
	)


static func _append_forecourt_props(out: Array[Dictionary]) -> void:
	# Protective bollards along forecourt kerb islands, clear of StarterBusStop [-36.0, -20.0]
	# and Lot 6-9 crosswalk at x = -35.5.
	var bollard_xs: Array[float] = [
		-38.2,
		-37.6,
		-19.3,
		-12.5,
		-11.5,
		3.4,
		4.6,
		11.6,
		12.6,
		19.4,
		20.6,
		27.8,
		28.8,
	]
	for i in bollard_xs.size():
		_add_prop(
			out,
			"ForecourtBollard_%d" % i,
			"bollard",
			Vector3(bollard_xs[i], SIDEWALK_Y, -58.72),
			0.0
		)

	# Pedestrian globe streetlights spaced behind kerb line.
	var ped_lamp_xs: Array[float] = [-37.0, -18.8, -6.3, 4.0, 20.0, 30.5]
	for i in ped_lamp_xs.size():
		_add_prop(
			out,
			"ForecourtLamp_%d" % i,
			"lamp_ped",
			Vector3(ped_lamp_xs[i], SIDEWALK_Y, -59.08),
			0.0
		)

	# Forecourt sidewalk benches (facing +Z road) & trash cans, plus south pocket.
	_add_prop(out, "ForecourtBench_West", "bench", Vector3(-4.5, SIDEWALK_Y, -58.98), -PI * 0.5)
	_add_prop(out, "ForecourtBench_East", "bench", Vector3(32.6, SIDEWALK_Y, -58.98), -PI * 0.5)
	_add_prop(out, "ForecourtTrash_West", "trash", Vector3(-31.2, SIDEWALK_Y, -59.10), 0.0)
	_add_prop(out, "ForecourtTrash_Mid", "trash", Vector3(-12.0, SIDEWALK_Y, -59.05), 0.0)
	_add_prop(out, "ForecourtTrash_East", "trash", Vector3(34.4, SIDEWALK_Y, -59.05), 0.0)
	_add_prop(out, "ForecourtBush_East", "bush_pot", Vector3(36.0, SIDEWALK_Y, -58.85), 0.0)
	_add_prop(out, "SouthSidewalkBench", "bench", Vector3(-13.05, SIDEWALK_Y, -40.62), PI * 0.5)
	_add_prop(out, "SouthSidewalkTrash", "trash", Vector3(-10.8, SIDEWALK_Y, -40.62), 0.0)
	_add_prop(
		out, "ForecourtUmbrella_Mid", "tc_umbrella_1a", Vector3(10.2, SIDEWALK_Y, -58.72), 0.0
	)
	_add_prop(
		out,
		"ForecourtUmbrella_East",
		"tc_umbrella_1a",
		Vector3(37.6, SIDEWALK_Y, -58.72),
		PI * 0.5,
	)
	_add_prop(
		out,
		"ForecourtPatioUmbrella_East",
		"tc_umbrella_2a",
		Vector3(39.8, GROUND_Y, -57.4),
		0.3,
	)
	_add_prop(
		out,
		"ForecourtBikeStand_West",
		"tc_bicycle_stand_1a",
		Vector3(-41.0, GROUND_Y, -55.2),
		0.0,
	)
	_add_prop(
		out, "ForecourtHydrant_West", "tc_hydrant_1a", Vector3(-17.4, SIDEWALK_Y, -58.85), 0.0
	)
	_add_prop(out, "ForecourtHydrant_East", "tc_hydrant_1a", Vector3(29.7, SIDEWALK_Y, -58.85), PI)


static func _append_highway_lamps_and_signs(out: Array[Dictionary]) -> void:
	# North sidewalk highway cobra-head lights: +PI/2 overhangs arm +Z onto asphalt.
	var north_xs := [
		-220.0,
		-185.0,
		-150.0,
		-128.0,
		-115.0,
		-90.0,
		-70.0,
		-50.0,
		50.0,
		70.0,
		90.0,
		115.0,
		128.0,
		150.0,
		185.0,
		220.0,
	]
	for x in north_xs:
		var tag := "E" if x > 0.0 else "W"
		_add_prop(
			out,
			"HwyLampN_%s_%d" % [tag, abs(int(x))],
			"lamp_hwy",
			Vector3(x, SIDEWALK_Y, -51.42),
			PI * 0.5
		)

	# South sidewalk highway lights staggered in inter-pad gaps & flanks, clear of x = 172 spur.
	var south_xs := [
		-220.0,
		-185.0,
		-150.0,
		-130.0,
		-101.0,
		-74.0,
		-49.0,
		46.0,
		74.0,
		102.0,
		130.0,
		152.0,
		192.0,
		224.0,
	]
	for x in south_xs:
		var tag := "E" if x > 0.0 else "W"
		_add_prop(
			out,
			"HwyLampS_%s_%d" % [tag, abs(int(x))],
			"lamp_hwy",
			Vector3(x, SIDEWALK_Y, -40.58),
			-PI * 0.5
		)

	# Airport departure/arrival signposts along north boulevard facing camera (+Z).
	for x in [-124.0, -54.0, 54.0, 124.0]:
		var tag := "E" if x > 0.0 else "W"
		_add_prop(
			out,
			"BoulevardSign_%s_%d" % [tag, abs(int(x))],
			"signpost",
			Vector3(x, SIDEWALK_Y, -51.40),
			PI
		)

	# Overhead highway sign gantries outside parking pads & SE spur, legs outside curbs.
	_add_prop(
		out, "HwyGantry_W_Near", "gantry_1a", Vector3(-144.0, GROUND_Y, ROAD_CENTER_Z), PI * 0.5
	)
	_add_prop(
		out, "HwyGantry_W_Far", "gantry_1b", Vector3(-265.0, GROUND_Y, ROAD_CENTER_Z), -PI * 0.5
	)
	_add_prop(
		out, "HwyGantry_E_Near", "gantry_1a", Vector3(144.0, GROUND_Y, ROAD_CENTER_Z), PI * 0.5
	)
	_add_prop(
		out, "HwyGantry_E_Far", "gantry_1b", Vector3(275.0, GROUND_Y, ROAD_CENTER_Z), -PI * 0.5
	)


static func _append_highway_verge_props(out: Array[Dictionary]) -> void:
	# Concrete jersey barriers framing outer highway flanks outside pad approaches & spur.
	var barrier_xs := [
		-208.0,
		-205.0,
		-202.0,
		-178.0,
		-175.0,
		-172.0,
		-158.0,
		-155.0,
		-138.0,
		-135.0,
		135.0,
		138.0,
		156.0,
		159.0,
		185.0,
		188.0,
		198.0,
		201.0,
		212.0,
		215.0,
	]
	for x in barrier_xs:
		var tag := "E" if x > 0.0 else "W"
		_add_prop(
			out,
			"HwyBarrier_%s_%d" % [tag, abs(int(x))],
			"barrier",
			Vector3(x, SIDEWALK_Y, -40.55),
			PI * 0.5
		)

	# Acoustic highway sound walls along outer corridors (rot_y = +PI/2 south, -PI/2 north).
	for x in [-225.0, -214.0, -203.0, -192.0, -181.0, 188.0, 199.0, 210.0, 221.0, 232.0]:
		var tag := "E" if x > 0.0 else "W"
		_add_prop(
			out,
			"HwyAcousticS_%s_%d" % [tag, abs(int(x))],
			"hwy_fence",
			Vector3(x, GROUND_Y, -37.5),
			PI * 0.5
		)
	for x in [-225.0, -214.0, -203.0, -192.0, -181.0, 188.0, 199.0, 210.0, 221.0, 232.0]:
		var tag := "E" if x > 0.0 else "W"
		_add_prop(
			out,
			"HwyAcousticN_%s_%d" % [tag, abs(int(x))],
			"hwy_fence",
			Vector3(x, GROUND_Y, -52.6),
			-PI * 0.5
		)

	# Low metal verge fencing east/west of Lot 5/Lot 9 & SE spur threshold.
	for x in [-162.0, -157.0, -152.0, -136.0, 136.0, 152.0, 157.0]:
		var tag := "E" if x > 0.0 else "W"
		_add_prop(
			out,
			"VergeMetalFence_%s_%d" % [tag, abs(int(x))],
			"metal_fence",
			Vector3(x, GROUND_Y, -38.8),
			PI * 0.5
		)

	# Highway billboards: large north-side billboards face +Z (traffic + camera), small south angled.
	for x in [-248.0, -164.0, 164.0, 248.0]:
		var tag := "E" if x > 0.0 else "W"
		_add_prop(
			out,
			"HwyBillboardL_%s_%d" % [tag, abs(int(x))],
			"billboard_large",
			Vector3(x, GROUND_Y, -56.0),
			-PI * 0.5
		)
	_add_prop(
		out, "HwyBillboardS_W_Outer", "billboard_small", Vector3(-138.0, GROUND_Y, -35.5), 2.35
	)
	_add_prop(out, "HwyBillboardS_W_Pad", "billboard_small", Vector3(-42.0, GROUND_Y, -32.8), 2.8)
	_add_prop(out, "HwyBillboardS_E_Pad", "billboard_small", Vector3(74.0, GROUND_Y, -32.8), -2.8)
	_add_prop(
		out, "HwyBillboardS_E_Outer", "billboard_small", Vector3(138.0, GROUND_Y, -35.5), -2.35
	)


static func _append_greenery(out: Array[Dictionary]) -> void:
	# Corner stone-planter pines clear of relocated BirdPerches SPOTS[0..1].
	_add_prop(out, "PlanterPine_NW", "tree_planter", Vector3(-52.2, GROUND_Y, -54.2), 0.2)
	_add_prop(out, "PlanterPine_NE", "tree_planter", Vector3(45.2, GROUND_Y, -54.0), -0.4)
	_add_prop(out, "PlanterPine_SW", "tree_planter", Vector3(-70.0, GROUND_Y, -36.5), 0.0)
	_add_prop(out, "PlanterPine_SE", "tree_planter", Vector3(45.8, GROUND_Y, -37.2), -0.9)

	# Boulevard & inter-pad verge greenery (z > -59.5, strictly clear of pads & BirdPerches).
	var verge_specs := [
		[-130.5, -55.4, "pine", 0.3],
		[-130.5, -36.0, "pine", 1.1],
		[-118.0, -55.8, "tree_leaf", 0.8],
		[-102.0, -56.2, "bush_hedge", 1.9],
		[-98.0, -36.0, "bush_hedge", 0.4],
		[-84.0, -55.8, "tree_leaf", 0.1],
		[-66.0, -55.2, "pine", 2.7],
		[-134.0, -54.8, "bush_hedge", 1.5],
		[-42.0, -36.0, "bush_1b", 0.7],
		[-14.0, -36.0, "bush_hedge", 2.1],
		[16.0, -36.0, "bush_hedge", 0.9],
		[16.0, -30.5, "tree_4a", 1.4],
		[15.8, -24.5, "bush_2b", 0.3],
		[45.8, -30.0, "bush_1b", 2.2],
		[45.8, -24.5, "bush_1b", 1.1],
		[53.5, -54.0, "bush_hedge", 0.6],
		[66.0, -55.2, "pine", 0.5],
		[74.0, -36.0, "bush_hedge", 1.2],
		[74.0, -29.0, "bush_1b", 2.5],
		[84.0, -55.8, "tree_leaf", 2.9],
		[102.0, -56.2, "bush_hedge", 2.0],
		[102.0, -36.0, "bush_hedge", 1.3],
		[102.0, -31.0, "bush_1b", 0.5],
		[118.0, -55.8, "tree_leaf", 2.5],
		[130.5, -55.4, "pine", 0.2],
		[130.5, -36.0, "pine", 1.7],
		# Flank woodland transition past |x| > 132 up to |x| = 248 (north & south).
		[-244.0, -32.0, "tree_1c", 0.4],
		[-234.0, -18.0, "tree_5a", 1.9],
		[-228.0, -56.0, "tree_4a", 0.8],
		[-224.0, -28.0, "tree_5d", 2.1],
		[-214.0, -56.2, "tree_5d", 1.2],
		[-210.0, -16.0, "tree_1c", 2.6],
		[-202.0, -56.0, "bush_1b", 0.5],
		[-196.0, -29.0, "tree_5a", 1.5],
		[-190.0, -56.0, "tree_5d", 2.9],
		[-182.0, -15.0, "tree_1c", 0.2],
		[-176.0, -55.8, "tree_4a", 1.7],
		[-170.0, -29.0, "tree_5a", 2.4],
		[-158.0, -22.0, "tree_1c", 1.0],
		[-154.0, -55.8, "tree_5d", 0.6],
		[-148.0, -31.0, "tree_4a", 2.8],
		[-136.0, -26.0, "tree_5a", 1.4],
		[136.0, -26.0, "tree_5a", 2.1],
		[141.0, -14.0, "tree_1c", 0.7],
		[152.0, -55.8, "tree_5d", 1.3],
		[154.0, -31.0, "tree_4a", 2.5],
		[156.0, -22.0, "bush_2b", 0.9],
		[176.0, -55.8, "tree_4a", 2.0],
		[190.0, -56.0, "tree_5d", 0.4],
		[190.0, -28.0, "tree_1c", 1.8],
		[196.0, -14.0, "tree_5a", 2.9],
		[204.0, -56.0, "bush_1b", 1.6],
		[210.0, -28.0, "tree_5d", 0.3],
		[214.0, -56.2, "tree_5d", 2.2],
		[222.0, -16.0, "tree_1c", 1.1],
		[228.0, -56.0, "tree_4a", 2.7],
		[234.0, -28.0, "tree_5a", 0.6],
		[242.0, -18.0, "tree_5d", 1.9],
	]
	for i in verge_specs.size():
		var item: Array = verge_specs[i]
		_add_prop(
			out, "BoulevardFlora_%d" % i, item[2], Vector3(item[0], GROUND_Y, item[1]), item[3]
		)


static func _append_se_city_backdrop(out: Array[Dictionary]) -> void:
	# Curated Toon City suburb/skyline inside Slice 2's SE urban parcel grid:
	# x in [147, 333], z in [-2, 122], strictly off spur x=172, street x=246, cross-streets z=12/50/88.
	var buildings := [
		["SE_Brownstone_W_N", "brownstone_1a", Vector3(155.5, GROUND_Y, 31.0), 0.0],
		["SE_Brownstone_W_S", "brownstone_2a", Vector3(155.5, GROUND_Y, 69.0), 0.0],
		["SE_Brownstone_CW_1", "brownstone_1a", Vector3(191.0, GROUND_Y, 31.0), PI],
		["SE_Shop_CW_1", "building_10a", Vector3(211.0, GROUND_Y, 31.0), -PI * 0.5],
		["SE_Midrise_CW_1", "building_4a", Vector3(231.0, GROUND_Y, 27.0), 0.0],
		["SE_Brownstone_CW_2", "brownstone_2a", Vector3(186.5, GROUND_Y, 69.0), 0.0],
		["SE_RowBlock_CW_2", "building_17a", Vector3(219.0, GROUND_Y, 69.0), PI],
		["SE_Shop_EC_1", "building_10a", Vector3(264.0, GROUND_Y, 31.0), 0.0],
		["SE_Midrise_EC_1", "building_4a", Vector3(282.0, GROUND_Y, 27.0), PI],
		["SE_Brownstone_EC_1", "brownstone_1a", Vector3(301.0, GROUND_Y, 31.0), 0.0],
		["SE_Midrise_Far_E", "building_4a", Vector3(323.0, GROUND_Y, 35.0), 0.0],
		["SE_Midrise_EC_2", "building_4a", Vector3(261.0, GROUND_Y, 65.0), 0.0],
		["SE_Brownstone_EC_2", "brownstone_1a", Vector3(278.0, GROUND_Y, 69.0), 0.0],
		["SE_Shop_EC_2", "building_10a", Vector3(298.0, GROUND_Y, 69.0), -PI * 0.5],
		["SE_Brownstone_Far_E2", "brownstone_2a", Vector3(322.0, GROUND_Y, 69.0), 0.0],
		["SE_Brownstone_Sky_W", "brownstone_2a", Vector3(158.0, GROUND_Y, 107.0), 0.0],
		["SE_Midrise_Sky_CW", "building_4a", Vector3(186.0, GROUND_Y, 106.0), 0.0],
		["SE_Shop_Sky_C", "building_10a", Vector3(213.0, GROUND_Y, 107.0), -PI * 0.5],
		["SE_Brownstone_Sky_CE", "brownstone_1a", Vector3(239.0, GROUND_Y, 107.0), PI],
		["SE_Skyscraper_1", "skyscraper_1a", Vector3(268.0, GROUND_Y, 107.7), 0.0],
		["SE_Skyscraper_2", "skyscraper_2a", Vector3(306.0, GROUND_Y, 107.7), PI * 0.5],
	]
	for entry in buildings:
		_add_prop(out, entry[0], entry[1], entry[2], entry[3])

	# Street & courtyard foliage framing the SE urban blocks & spur threshold.
	var city_flora := [
		["SE_Tree_N_0", "tree_4a", Vector3(154.0, GROUND_Y, 2.0), 0.4],
		["SE_Bush_N_1", "bush_1b", Vector3(160.0, GROUND_Y, 2.0), 1.1],
		["SE_Tree_N_2", "tree_4a", Vector3(188.0, GROUND_Y, 2.0), 2.3],
		["SE_Tree_N_3", "tree_1c", Vector3(204.0, GROUND_Y, 0.0), 0.9],
		["SE_Tree_N_4", "tree_5a", Vector3(224.0, GROUND_Y, 2.0), 1.7],
		["SE_Bush_N_5", "bush_2b", Vector3(242.0, GROUND_Y, 2.0), 0.2],
		["SE_Tree_N_6", "tree_4a", Vector3(264.0, GROUND_Y, 2.0), 2.8],
		["SE_Tree_N_7", "tree_1c", Vector3(286.0, GROUND_Y, 0.0), 1.4],
		["SE_Tree_N_8", "tree_5d", Vector3(308.0, GROUND_Y, 2.0), 0.6],
		["SE_Tree_Courtyard_1", "tree_4a", Vector3(209.0, GROUND_Y, 41.5), 1.9],
		["SE_Bush_Courtyard_2", "bush_2b", Vector3(231.0, GROUND_Y, 39.5), 0.8],
		["SE_Tree_Courtyard_3", "tree_4a", Vector3(261.0, GROUND_Y, 77.0), 2.1],
		["SE_Bush_Courtyard_4", "bush_1b", Vector3(282.0, GROUND_Y, 39.0), 1.2],
		["SE_Tree_Courtyard_5", "tree_5a", Vector3(326.0, GROUND_Y, 107.0), 0.5],
	]
	for entry in city_flora:
		_add_prop(out, entry[0], entry[1], entry[2], entry[3])


static func _add_prop(
	out: Array[Dictionary],
	prop_name: String,
	kind: String,
	pos: Vector3,
	rot_y: float,
) -> void:
	var base: Vector2 = HALF_EXTENTS[kind]
	var c := absf(cos(rot_y))
	var s := absf(sin(rot_y))
	var half := Vector2(c * base.x + s * base.y, s * base.x + c * base.y)
	out.append({"name": prop_name, "kind": kind, "pos": pos, "rot_y": rot_y, "half": half})
