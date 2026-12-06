class_name TestToonBatch1bExterior
extends GdUnitTestSuite
## Verifies Toon Series Batch 1B exterior wiring: LandsideViews vehicle axles
## and centering, AirfieldBackdrop cargo/GSE containment and clearances, and
## LandsideStreetDressing forecourt dressing props.


func test_all_landside_models_have_valid_axles_and_buses_center() -> void:
	assert_int(LandsideViews.MODELS[LandsideVehicle.Kind.CAR].size()).is_equal(7)
	assert_int(LandsideViews.MODELS[LandsideVehicle.Kind.BUS].size()).is_equal(3)
	for kind: int in LandsideViews.MODELS:
		for scene: PackedScene in LandsideViews.MODELS[kind]:
			assert_object(scene).is_not_null()
			var inst := auto_free(scene.instantiate()) as Node3D
			var axles := LandsideViews.axles_of(inst)
			var local_box := LandsideViews._local_box(inst)
			assert_bool(is_finite(axles.x) and is_finite(axles.y)).is_true()
			assert_float(axles.x).is_greater(0.5)
			assert_float(axles.y).is_less(-0.5)
			assert_float(axles.x).is_greater(axles.y)
			# Prove axles_of resolved real wheel meshes rather than falling back to local_box ends.
			assert_float(axles.x).is_less(local_box.end.z - 0.05)
			assert_float(axles.y).is_greater(local_box.position.z + 0.05)
			if kind == LandsideVehicle.Kind.CAR:
				assert_str(scene.resource_path).not_contains("tp_van")
			if kind == LandsideVehicle.Kind.BUS:
				var wrapper := auto_free(Node3D.new()) as Node3D
				var body := scene.instantiate() as Node3D
				body.position = Vector3(0.0, 0.0, -LandsideViews.BUS_MID_Z)
				wrapper.add_child(body)
				var box := LandsideViews._local_box(wrapper)
				assert_float(absf(box.position.z + box.end.z)).is_less(0.05)


func test_all_batch1b_backdrop_landmarks_clear_apron_z_and_each_other() -> void:
	var specs := AirfieldBackdrop.landmark_specs()
	var seen_stems := {}
	var boxes: Array[Dictionary] = []
	for spec in specs:
		var stem: String = spec["stem"]
		seen_stems[stem] = true
		var path: String = String(spec["dir"]) + stem + ".glb"
		var packed := load(path) as PackedScene
		assert_object(packed).override_failure_message("missing %s" % path).is_not_null()
		var inst := auto_free(packed.instantiate()) as Node3D
		var s := float(spec.get("scale", 1.0))
		var pos: Vector3 = spec["pos"]
		var xf := Transform3D(
			(
				Basis(Vector3.UP, deg_to_rad(float(spec["yaw_deg"])))
				* Basis.from_scale(Vector3.ONE * s)
			),
			pos
		)
		var box := _transformed_aabb(inst, xf)
		(
			assert_float(absf(box.position.y))
			. override_failure_message("%s not grounded min_y=%.3f" % [stem, box.position.y])
			. is_less_equal(0.05)
		)
		(
			assert_float(box.end.z)
			. override_failure_message("%s exceeds SAFE_Z_LIMIT z=%.2f" % [stem, box.end.z])
			. is_less_equal(AirfieldOperationsLife.SAFE_Z_LIMIT)
		)
		var xz := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
		(
			assert_bool(AirfieldBackdrop.APRON_RECT.encloses(xz))
			. override_failure_message("%s outside APRON_RECT: %s" % [stem, xz])
			. is_true()
		)
		boxes.append({"stem": stem, "rect": xz})

	for expected_stem in [
		"tp_cistern_01b",
		"tp_cistern_01c",
		"tp_pick_up_01b",
		"tp_bus_01b",
		"tp_loading_truck_02b",
		"tp_loading_truck_01b",
		"tp_van_01b",
		"tp_van_01c",
		"ti_container_1a",
		"ti_container_1b",
		"ti_container_1c",
		"ti_forklift_1a",
		"ti_forklift_1b",
		"ti_wooden_pallet_1a",
		"ti_pack_1a",
		"ti_pack_2a",
		"tp_box_01a",
		"tp_box_01b",
		"ti_power_box_1a",
	]:
		(
			assert_bool(seen_stems.has(expected_stem))
			. override_failure_message("missing landmark stem %s" % expected_stem)
			. is_true()
		)

	for i in boxes.size():
		var a: Dictionary = boxes[i]
		var ra: Rect2 = a["rect"]
		for j in range(i + 1, boxes.size()):
			var b: Dictionary = boxes[j]
			var rb: Rect2 = b["rect"]
			(
				assert_bool(ra.intersects(rb))
				. override_failure_message(
					"%s (%s) overlaps %s (%s)" % [a["stem"], ra, b["stem"], rb]
				)
				. is_false()
			)


func test_landside_street_dressing_includes_batch1b_forecourt_props() -> void:
	var seen := {}
	for spec in LandsideStreetDressing.prop_specs():
		seen[spec["kind"]] = true
	for kind in [
		"tc_umbrella_1a",
		"tc_umbrella_2a",
		"tc_bicycle_stand_1a",
		"tc_hydrant_1a",
	]:
		(
			assert_bool(seen.has(kind))
			. override_failure_message("missing forecourt kind %s" % kind)
			. is_true()
		)
		var scene: PackedScene = LandsideStreetDressing.SCENES[kind]
		assert_object(scene).is_not_null()
		var inst := auto_free(scene.instantiate()) as Node3D
		var box := _transformed_aabb(inst, Transform3D.IDENTITY)
		assert_float(absf(box.position.y)).is_less_equal(0.05)


static func _transformed_aabb(root_node: Node3D, base_xf: Transform3D) -> AABB:
	var out := AABB()
	var has := false
	var stack: Array = [[root_node, base_xf]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var node: Node = item[0]
		var xf: Transform3D = item[1]
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			if mi.mesh != null:
				var b := xf * mi.mesh.get_aabb()
				out = b if not has else out.merge(b)
				has = true
		for child in node.get_children():
			var cxf := xf * (child as Node3D).transform if child is Node3D else xf
			stack.append([child, cxf])
	return out
