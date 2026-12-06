class_name TestVehicleTintedGlass
extends GdUnitTestSuite
## Verifies that all transparent-glass vehicles across LandsideViews, BusView,
## AirfieldOperationsLife, AirfieldBackdrop, and TitleBackdrop override their
## TP_Glass_1A_D surfaces with PlaneView.TINTED_GLASS_MATERIAL while shared
## tp_glass.tres and building/tower/hangar windows stay transparent
## (decisions c46a5df8, fce5f92b).

const VEHICLE_GLBS := [
	"res://assets/vehicles/tp_taxi_01a.glb",
	"res://assets/vehicles/tp_taxi_01b.glb",
	"res://assets/vehicles/tp_taxi_01c.glb",
	"res://assets/vehicles/tp_suv_01a.glb",
	"res://assets/vehicles/tp_suv_01b.glb",
	"res://assets/vehicles/tp_suv_01c.glb",
	"res://assets/airside/landmarks/tp_bus_01a.glb",
	"res://assets/airside/landmarks/tp_bus_01b.glb",
	"res://assets/airside/landmarks/tp_bus_01c.glb",
	"res://assets/airside/landmarks/tp_pick_up_01a.glb",
	"res://assets/airside/landmarks/tp_pick_up_01b.glb",
	"res://assets/airside/landmarks/tp_pick_up_01c.glb",
	"res://assets/airside/landmarks/tp_loading_truck_02a.glb",
	"res://assets/airside/landmarks/tp_loading_truck_02b.glb",
	"res://assets/vehicles/tp_loading_truck_01b.glb",
	"res://assets/vehicles/tp_van_01b.glb",
	"res://assets/vehicles/tp_van_01c.glb",
]
const BUILDING_GLBS := [
	"res://assets/buildings/tp_airport_01a.glb",
	"res://assets/airside/landmarks/tp_control_tower_01a.glb",
	"res://assets/airside/landmarks/tp_hangar_01a.glb",
	"res://assets/airside/landmarks/tp_hangar_02a.glb",
]

var _clock: SimClock
var _landside_views: LandsideViews
var _bus_view: BusView
var _ops_life: AirfieldOperationsLife
var _backdrop: AirfieldBackdrop
var _title_backdrop: TitleBackdrop


func before() -> void:
	_clock = SimClock.new()
	_clock.paused = true
	add_child(_clock)

	_landside_views = LandsideViews.new()
	add_child(_landside_views)

	_bus_view = BusView.new()
	add_child(_bus_view)

	_ops_life = AirfieldOperationsLife.new()
	_ops_life.clock = _clock
	add_child(_ops_life)

	_backdrop = AirfieldBackdrop.new()
	_backdrop.clock = _clock
	add_child(_backdrop)

	_title_backdrop = TitleBackdrop.new()
	add_child(_title_backdrop)


func after() -> void:
	for node in [_title_backdrop, _backdrop, _ops_life, _bus_view, _landside_views, _clock]:
		if node != null:
			node.free()


func _glass_surfaces(root: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi.mesh == null:
			continue
		for surface in mi.mesh.get_surface_count():
			var base_mat := mi.mesh.surface_get_material(surface)
			if base_mat == null:
				continue
			if (
				base_mat.resource_name == PlaneView.GLASS_MATERIAL_NAME
				or base_mat.resource_path == PlaneView.GLASS_MATERIAL_PATH
			):
				(
					out
					. append(
						{
							"mesh": mi,
							"surface": surface,
							"active": mi.get_active_material(surface),
							"override": mi.get_surface_override_material(surface),
						}
					)
				)
	return out


func _assert_all_glass_tinted(root: Node, label: String, require_at_least_one := true) -> void:
	var surfaces := _glass_surfaces(root)
	if require_at_least_one:
		(
			assert_int(surfaces.size())
			. override_failure_message("%s expected >=1 TP_Glass_1A_D surface" % label)
			. is_greater(0)
		)
	for item in surfaces:
		(
			assert_object(item["active"])
			. override_failure_message(
				"%s surface %d active material should be tinted" % [label, item["surface"]]
			)
			. is_same(PlaneView.TINTED_GLASS_MATERIAL)
		)


func _assert_all_glass_transparent(root: Node, label: String, require_at_least_one := true) -> void:
	var surfaces := _glass_surfaces(root)
	if require_at_least_one:
		(
			assert_int(surfaces.size())
			. override_failure_message("%s expected >=1 TP_Glass_1A_D surface" % label)
			. is_greater(0)
		)
	var shared := load(PlaneView.GLASS_MATERIAL_PATH)
	for item in surfaces:
		(
			assert_object(item["override"])
			. override_failure_message(
				"%s surface %d must not have tinted override" % [label, item["surface"]]
			)
			. is_null()
		)
		(
			assert_object(item["active"])
			. override_failure_message(
				(
					"%s surface %d must stay shared transparent tp_glass.tres"
					% [label, item["surface"]]
				)
			)
			. is_same(shared)
		)


func test_shared_tp_glass_material_remains_transparent() -> void:
	var shared := load(PlaneView.GLASS_MATERIAL_PATH) as StandardMaterial3D
	assert_object(shared).is_not_null()
	assert_object(shared).is_not_same(PlaneView.TINTED_GLASS_MATERIAL)
	assert_int(shared.transparency).is_equal(BaseMaterial3D.TRANSPARENCY_ALPHA)
	assert_float(shared.albedo_color.a).is_less(0.5)


func test_landside_views_tints_all_taxi_suv_and_bus_models() -> void:
	var specs := [
		[LandsideVehicle.Kind.TAXI, 0, true],
		[LandsideVehicle.Kind.TAXI, 1, true],
		[LandsideVehicle.Kind.TAXI, 2, true],
		[LandsideVehicle.Kind.CAR, 0, true],
		[LandsideVehicle.Kind.CAR, 1, true],
		[LandsideVehicle.Kind.CAR, 2, true],
		# TC_Car_* use opaque Toon City car atlases with no TP_Glass_1A_D surface.
		[LandsideVehicle.Kind.CAR, 3, false],
		[LandsideVehicle.Kind.CAR, 4, false],
		[LandsideVehicle.Kind.CAR, 5, false],
		[LandsideVehicle.Kind.CAR, 6, false],
		[LandsideVehicle.Kind.BUS, 0, true],
		[LandsideVehicle.Kind.BUS, 1, true],
		[LandsideVehicle.Kind.BUS, 2, true],
	]
	for spec in specs:
		var v := LandsideVehicle.new()
		v.kind = spec[0]
		v.id = spec[1]
		var node := _landside_views._take(v)
		_assert_all_glass_tinted(
			node, "LandsideViews(kind=%d,id=%d)" % [v.kind, v.id], bool(spec[2])
		)


func test_bus_view_tints_shuttle_bus_glass() -> void:
	var bus := _bus_view._ensure_node("B1")
	_assert_all_glass_tinted(bus, "BusView(B1)")


func test_airfield_operations_life_tints_patrol_vehicles() -> void:
	var patrol_root := _ops_life.get_node("PatrolVehicles")
	assert_int(patrol_root.get_child_count()).is_equal(2)
	for child in patrol_root.get_children():
		_assert_all_glass_tinted(child, "OperationsLife/%s" % child.name)


func test_airfield_backdrop_tints_vehicles_and_keeps_buildings_transparent() -> void:
	var landmarks := _backdrop.get_node("Landmarks")
	var tinted_vehicles := 0
	var transparent_buildings := 0
	for child in landmarks.get_children():
		var path := child.scene_file_path
		if VEHICLE_GLBS.has(path):
			_assert_all_glass_tinted(child, "AirfieldBackdrop(%s)" % path)
			tinted_vehicles += 1
		elif path.contains("tp_cistern_01"):
			_assert_all_glass_tinted(child, "AirfieldBackdrop(%s)" % path, false)
		elif BUILDING_GLBS.has(path):
			_assert_all_glass_transparent(
				child, "AirfieldBackdrop(%s)" % path, path.ends_with("tp_control_tower_01a.glb")
			)
			transparent_buildings += 1
	assert_int(tinted_vehicles).is_equal(8)
	assert_int(transparent_buildings).is_equal(3)


func test_title_backdrop_tints_vehicles_while_terminal_and_landmarks_stay_transparent() -> void:
	var world := _title_backdrop.diorama_root()
	var landmarks := world.get_node("AirportLandmarks")
	for building_name in ["TerminalBuilding", "ControlTower", "WestHangar", "EastHangar"]:
		var needs_glass: bool = building_name in ["TerminalBuilding", "ControlTower"]
		_assert_all_glass_transparent(
			landmarks.get_node(building_name), "TitleBackdrop/%s" % building_name, needs_glass
		)
	_assert_all_glass_tinted(
		landmarks.get_node("EastParkedPlane/EastFuelTruck"), "TitleBackdrop/EastFuelTruck", false
	)

	var actors := world.get_node("AnimatedActors")
	_assert_all_glass_tinted(actors.get_node("WestApronPickup"), "TitleBackdrop/WestApronPickup")
	_assert_all_glass_tinted(actors.get_node("EastServiceTruck"), "TitleBackdrop/EastServiceTruck")
	for i in 5:
		var car := actors.get_node("RoadVehicle_%d" % i)
		_assert_all_glass_tinted(car, "TitleBackdrop/RoadVehicle_%d" % i)
