class_name TestSlice12CarryStartShoulder
extends GdUnitTestSuite
## Regression test for CarryLead start_shoulder_y when a backpack off_back / on_back
## move or hand-to-pull roller swap starts on a body without &"carry_rig" yet.


func _make_body(variant := 0) -> Node3D:
	var body: Node3D = auto_free(PassengerLooks.SCENES[variant].instantiate())
	add_child(body)
	var player := body.get_node("AnimationPlayer") as AnimationPlayer
	player.play("idle")
	player.seek(0.0, true)
	body.set_meta(&"body", variant)
	return body


func _make_pack() -> Node3D:
	var pack: Node3D = auto_free(
		InteriorKit.instantiate(SecurityLooks.KIND_PIECES[SecurityLooks.Kind.BACKPACK])
	)
	add_child(pack)
	return pack


func _assert_valid_plan(
	bag: Dictionary, held: Dictionary, body: Node3D, props: CarryOnProps
) -> void:
	assert_bool(bag.has("start_shoulder_y")).is_true()
	var shoulder_y := float(bag["start_shoulder_y"])
	assert_bool(is_finite(shoulder_y)).is_true()
	assert_float(shoulder_y).is_between(1.0, 2.0)
	assert_bool(bag.has("lead")).is_true()
	var plan: Dictionary = bag["lead"]
	assert_bool(plan.has("holder")).is_true()
	assert_bool(plan.has("xf")).is_true()
	assert_bool(plan.has("weights")).is_true()
	assert_bool(plan.has("targets")).is_true()
	var targets: Array = plan["targets"]
	assert_int(targets.size()).is_equal(2)
	for pt: Vector3 in targets:
		assert_bool(pt.is_finite()).is_true()
	CarryLeadArms.apply(held, [plan], props._rig(body))
	var reach_on: Array = held.get("reach_on", [])
	assert_bool(bool(reach_on[0]) or bool(reach_on[1])).is_true()


func test_off_back_move_without_carry_rig_stamps_start_shoulder_y_and_plans() -> void:
	var props := auto_free(CarryOnProps.new()) as CarryOnProps
	add_child(props)
	var body := _make_body(0)
	var pack := _make_pack()
	assert_bool(body.has_meta(&"carry_rig")).is_false()
	pack.global_position = Vector3(0.0, 1.1, -0.15)
	var bag := {
		"node": pack,
		"kind": SecurityLooks.Kind.BACKPACK,
		"home": SecurityLooks.Home.HAND * 4,
		"place": SecurityLooks.Home.TRAY * 4,
		"changed": 10.0,
		"carry": SecurityLooks.Carry.BACK,
		"carry_placed": SecurityLooks.Carry.BACK,
		"settled": true,
	}
	var held := {
		"bags": [bag],
		"homes": [SecurityLooks.Home.TRAY],
		"hands": [0],
		"scale": 1.0,
	}
	var tray_xf := Transform3D(Basis.IDENTITY, Vector3(0.55, 0.84, 0.35))
	CarryPlace.place_bags(props, held, body, tray_xf, 10.5, CarryOnProps.Placing.NOT_HAND)
	_assert_valid_plan(bag, held, body, props)


func test_on_back_move_without_carry_rig_stamps_start_shoulder_y_and_plans() -> void:
	var props := auto_free(CarryOnProps.new()) as CarryOnProps
	add_child(props)
	var body := _make_body(PassengerLooks.PER_VARIANT)
	var pack := _make_pack()
	assert_bool(body.has_meta(&"carry_rig")).is_false()
	var tray_xf := Transform3D(Basis.IDENTITY, Vector3(-0.55, 0.84, 0.35))
	pack.global_transform = tray_xf
	var bag := {
		"node": pack,
		"kind": SecurityLooks.Kind.BACKPACK,
		"home": SecurityLooks.Home.TRAY * 4,
		"place": SecurityLooks.Home.HAND * 4,
		"changed": 10.0,
		"carry": SecurityLooks.Carry.BACK,
		"carry_placed": SecurityLooks.Carry.BACK,
		"settled": true,
	}
	var held := {
		"bags": [bag],
		"homes": [SecurityLooks.Home.HAND],
		"hands": [0],
		"scale": 1.0,
	}
	CarryPlace.place_bags(props, held, body, tray_xf, 10.5, CarryOnProps.Placing.NOT_HAND)
	_assert_valid_plan(bag, held, body, props)


func test_hand_pull_swap_without_carry_rig_stamps_start_shoulder_y() -> void:
	var props := auto_free(CarryOnProps.new()) as CarryOnProps
	add_child(props)
	var body := _make_body(0)
	var roller := (
		auto_free(InteriorKit.instantiate(SecurityLooks.KIND_PIECES[SecurityLooks.Kind.ROLLER]))
		as Node3D
	)
	add_child(roller)
	assert_bool(body.has_meta(&"carry_rig")).is_false()
	var grip_r := Vector3(-0.26, 0.80, 0.02)
	var grip_l := Vector3(0.26, 0.80, 0.02)
	var start := CarryHand.carried(grip_r, Vector3.ZERO, 0.0, 1.0, SecurityLooks.Kind.ROLLER)
	roller.global_transform = start
	var want := RollerPull.pulled(grip_l, Vector3(0.35, 0.04, -0.8), 1.0)
	var bag := {
		"node": roller,
		"kind": SecurityLooks.Kind.ROLLER,
		"home": (SecurityLooks.Home.HAND * 2 + 0) * 2 + 1,
		"place": (SecurityLooks.Home.HAND * 2 + 1) * 2,
		"changed": 10.0,
		"carry": SecurityLooks.Carry.PULL,
		"carry_placed": SecurityLooks.Carry.HAND,
		"settled": true,
	}
	var held := {
		"bags": [bag],
		"homes": [SecurityLooks.Home.HAND],
		"hands": [1],
		"scale": 1.0,
	}
	CarryPlace._stamp(props, held, bag, body, want, 0)
	assert_bool(bag.has("start_shoulder_y")).is_true()
	assert_float(float(bag["start_shoulder_y"])).is_between(1.0, 2.0)
	assert_bool(CarryLead.is_hand_pull_swap(bag, false)).is_true()
	var flags := {
		"in_stall": false,
		"hand_carry": false,
		"hand": 0,
		"yaw": 0.0,
		"clear": CarryOnProps.TRANSFER_CLEAR_M,
	}
	var dims := {
		"hand": 0,
		"grips": [grip_r, grip_l],
		"shoulders_y": [1.42, 1.42],
		"bar_z": 0.3,
		"scale": 1.0,
		"strap_top": Vector3.ZERO,
	}
	var plan := CarryLead.plan(bag, 0.5, start, want, body.global_transform, flags, dims)
	assert_bool(plan.has("holder")).is_true()
	assert_bool(plan.has("xf")).is_true()
	CarryLeadArms.apply(held, [plan], props._rig(body))


func test_bare_mock_body_without_skeleton_omits_start_shoulder_y_safely() -> void:
	var props := auto_free(CarryOnProps.new()) as CarryOnProps
	add_child(props)
	var body := auto_free(Node3D.new()) as Node3D
	var pack := auto_free(Node3D.new()) as Node3D
	add_child(body)
	add_child(pack)
	var bag := {
		"node": pack,
		"kind": SecurityLooks.Kind.BACKPACK,
		"home": SecurityLooks.Home.TRAY * 4,
		"place": SecurityLooks.Home.HAND * 4,
		"changed": 10.0,
		"carry": SecurityLooks.Carry.BACK,
		"carry_placed": SecurityLooks.Carry.BACK,
	}
	var held := {"homes": [SecurityLooks.Home.HAND], "scale": 1.0}
	CarryPlace._stamp(props, held, bag, body, Transform3D.IDENTITY, 0)
	assert_bool(bag.has("start_shoulder_y")).is_false()
