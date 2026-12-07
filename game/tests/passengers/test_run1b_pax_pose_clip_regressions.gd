class_name TestRun1bPaxPoseClipRegressions
extends GdUnitTestSuite
## Regression coverage for Run 1B passenger pose, clip, and grip defects:
## 3) Bar stools & gate seat_row sync sit_down and sit_idle when clock is paused
##    (never leaving CAFE_SEATED / SEATED standing upright at Hips ~ 1.1 m).
## 4) Nap Pod PodRecline sits after ClipCrossfade, blocks PassengerFidgetPose,
##    and produces a clear visible reclined back angle without shell clipping.
## 5) Case hand swaps & check-in handoff targets stay below shoulder/head height
##    in front of the torso (never lifted overhead).

var _worlds: Array[PassengerTestWorld] = []
var _nodes: Array[Node] = []


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	for n in _nodes:
		if n != null and is_instance_valid(n):
			n.free()
	_nodes.clear()
	for w in _worlds:
		if w != null:
			w.free_all()
	_worlds.clear()
	await get_tree().process_frame


func _attach(node: Node) -> void:
	add_child(node)
	_nodes.append(node)


func _bone_world_origins(node: Node3D, bones: Array[String]) -> Dictionary:
	var sk := node.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var out := {}
	var cb := func() -> void:
		for b: String in bones:
			out[b] = sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b)).origin
	sk.skeleton_updated.connect(cb)
	await get_tree().process_frame
	await get_tree().process_frame
	await sk.skeleton_updated
	sk.skeleton_updated.disconnect(cb)
	return out


func _paused_step(w: PassengerTestWorld) -> void:
	w.clock.set_paused(false)
	w.step()
	w.clock.set_paused(true)


func test_bar_stool_and_gate_seat_row_sync_sit_idle_and_sit_down_when_paused() -> void:
	# Part A: Bar stools under paused clock (mirrors Run 1B step-and-pause capture).
	var grid := BuildGrid.new()
	CafeTestLayout.build(grid, false, &"bar", false, &"bar_counter", &"bar_counter")
	var w := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(w)
	var views := PassengerTestWorld.views()
	views.clock = w.clock
	views.sim = w.sim
	_attach(views)
	w.run_to(10)
	w.clock.set_paused(true)

	# Verify bar counter queue cells never overlap either bar stool cell.
	for cafe in w.sim.cafes.layout.cafes:
		var seat_cells := {}
		for s in cafe["seats"]:
			seat_cells[s["cell"]] = true
		for c in cafe["counters"]:
			for cell: Vector2i in c["lane"]:
				assert_bool(seat_cells.has(cell)).is_false()

	var p := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.hunger = 30
	p.mood = 50
	p.cafe_cooldown = 1000000
	var forced_visit := false
	var sit_draw_ticks := 0
	var saw_mid_sit := false
	var saw_seated := false
	for _t in 1200:
		_paused_step(w)
		if not forced_visit and p.stage == Passenger.Stage.TO_GATE:
			forced_visit = true
			assert_bool(w.sim.cafes.try_visit(p)).is_true()
		if p.stage == Passenger.Stage.CAFE_SITTING_DOWN and not saw_mid_sit:
			views.draw()
			sit_draw_ticks += 1
			if w.clock.tick - p.stage_tick >= 12:
				await get_tree().process_frame
				var bn := views.node_for(p.id)
				var ap := bn.get_meta(&"_anim_player") as AnimationPlayer
				assert_float(ap.current_animation_position).is_greater(0.25)
				saw_mid_sit = true
		elif p.stage == Passenger.Stage.CAFE_SEATED:
			views.draw()
			var bn := views.node_for(p.id)
			var bones := await _bone_world_origins(bn, ["Hips"])
			var hips_y := float((bones["Hips"] as Vector3).y)
			(
				assert_float(hips_y - bn.global_position.y)
				. override_failure_message(
					(
						"CAFE_SEATED patron still standing at local hips_y=%.3f"
						% (hips_y - bn.global_position.y)
					)
				)
				. is_less(0.75)
			)
			saw_seated = true
			break
	assert_int(sit_draw_ticks).is_greater_equal(12)
	assert_bool(saw_mid_sit).is_true()
	assert_bool(saw_seated).is_true()

	# Part B: Gate seat_row centering and paused SEATED pose clear of inner armrests.
	var offset_chk := Vector3(GateChairs.CHAIR_OFFSET_M[0], 0.0, GateChairs.CHAIR_OFFSET_M[2])
	assert_vector(offset_chk).is_equal_approx(Vector3(0.08, 0.0, -0.08), Vector3.ONE * 0.001)
	var gate_grid := BuildGrid.new()
	ReferenceTerminal.build(gate_grid)
	var gw := PassengerTestWorld.make(gate_grid, FlightSim.schedule_starts(0))
	_worlds.append(gw)
	var gviews := PassengerTestWorld.views()
	gviews.clock = gw.clock
	gviews.sim = gw.sim
	_attach(gviews)
	gw.run_to(10)
	gw.clock.set_paused(true)
	var gp := gw.passenger(gw.sim.spawn_now(PassengerTestWorld.FLIGHT))
	gp.hunger = 100
	gp.toilet_need = 100
	gp.boredom = 100
	var gate_seated := false
	for _t in 1200:
		_paused_step(gw)
		if gp.stage == Passenger.Stage.SEATED and gp.seat_object != 0:
			gviews.draw()
			var gn := gviews.node_for(gp.id)
			var gbones := await _bone_world_origins(gn, ["Hips"])
			var ghips_y := float((gbones["Hips"] as Vector3).y)
			assert_float(ghips_y - gn.global_position.y).is_less(0.75)
			gate_seated = true
			break
	assert_bool(gate_seated).is_true()


func test_nap_pod_recline_modifier_order_fidget_block_and_back_angle() -> void:
	var grid := BuildGrid.new()
	ActivityTestLayout.build(grid, &"nap_pod")
	var w := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(w)
	w.sim.shops.wishes = func(_p: Passenger) -> StringName: return WishTable.NONE
	w.auto_staff_roles = [StaffMember.Role.CHECKIN, StaffMember.Role.SECURITY]
	var views := PassengerTestWorld.views()
	views.clock = w.clock
	views.sim = w.sim
	_attach(views)
	w.run_to(10)
	var p := ShopTestLayout.airside_guest(w, 80, ShopTestLayout.AIRSIDE_CELL)
	p.boredom = 0

	var checked := false
	for _t in 300:
		w.step()
		if p.stage == Passenger.Stage.SHOP_BROWSE and ActivityPoses.recline(w.sim, p) >= 0.99:
			views.draw()
			var node := views.node_for(p.id)
			var fade := node.get_meta(&"crossfade") as ClipCrossfade
			var recline := node.get_meta(&"recline") as PodRecline
			var fidget: PassengerFidgetPose = (
				node.get_meta(&"fidget_pose") if node.has_meta(&"fidget_pose") else null
			)
			assert_object(recline).is_not_null()
			assert_int(recline.get_index()).is_greater(fade.get_index())
			assert_bool(fidget == null or not fidget.active).is_true()

			var bones := await _bone_world_origins(node, ["Spine_01", "Head"])
			var sp1 := node.to_local(bones["Spine_01"])
			var hd := node.to_local(bones["Head"])
			var back_deg := rad_to_deg(atan2(-(hd.z - sp1.z), hd.y - sp1.y))
			(
				assert_float(back_deg)
				. override_failure_message("Nap pod torso remained upright at %.1f deg" % back_deg)
				. is_greater_equal(15.0)
			)
			assert_float(hd.z).is_greater(-0.78)
			checked = true
			break
	assert_bool(checked).is_true()


func test_case_hand_swap_and_checked_handoff_stay_at_waist_height_below_head() -> void:
	var body := PassengerLooks.SCENES[0].instantiate() as Node3D
	body.set_meta(&"body", 0)
	_attach(body)
	var ap := body.get_node("AnimationPlayer") as AnimationPlayer
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	ap.play("idle")
	ap.seek(0.0, true)
	var props := CarryOnProps.new()
	_attach(props)
	var kase := InteriorKit.instantiate(SecurityLooks.KIND_PIECES[SecurityLooks.Kind.CASE])
	_attach(kase)
	await get_tree().process_frame

	var start := CarryHand.carried_in_front(
		Vector3(-0.10, 1.24, 0.25), 0.0, 1.0, SecurityLooks.Kind.CASE
	)
	var want := CarryHand.carried_in_front(
		Vector3(0.10, 1.24, 0.25), 0.0, 1.0, SecurityLooks.Kind.CASE
	)
	var bag := {
		"node": kase,
		"kind": SecurityLooks.Kind.CASE,
		"carry": SecurityLooks.Carry.HAND,
		"carry_from": SecurityLooks.Carry.HAND,
		"was": 4,
		"place": 6,
		"home": 6,
		"from": start,
		"anchor_from": CarryLead.anchor(SecurityLooks.Kind.CASE, CarryOnProps.REACH_BUILT_M),
		"start_body": Transform3D.IDENTITY,
		"start_shoulder_y": 1.48,
		"led": true,
		"since": 0.0,
		"move_at": 0.0,
		"move_end": 10.0,
	}
	var held := {
		"scale": 1.0,
		"hands": [1],
		"homes": [SecurityLooks.Home.HAND],
		"bags": [bag],
		"weight": 1.0,
		"bag_weight": 1.0,
		"tuck_weight": 0.0,
		"tuck": false,
		"body_check": false,
		"security": false,
		"in_stall": false,
	}
	var b_info := {
		"hand": 1,
		"grips": [props.grip_of(body, 0), props.grip_of(body, 1)],
		"shoulders_y": [1.48, 1.48],
		"bar_z": CarryOnProps.REACH_BUILT_M,
		"scale": 1.0,
		"strap_top": Vector3.ZERO,
	}
	var rig := props._rig(body)
	for k in [0.25, 0.5, 0.75]:
		var lead: Dictionary = CarryLead.plan(
			bag, k, start, want, Transform3D.IDENTITY, {"yaw": 0.0}, b_info
		)
		var raw_targets: Array = (lead["targets"] as Array).duplicate()
		bag["lead"] = lead
		CarryArmPose.lead_arms(props, held, body, k * 10.0)
		var lead_targets: Array = bag["lead"]["targets"]
		assert_int(lead_targets.size()).is_equal(raw_targets.size())
		for side in raw_targets.size():
			assert_vector(lead_targets[side]).is_equal_approx(
				raw_targets[side], Vector3.ONE * 0.0001
			)
		CarryArmPose.pose_arms(props, held, body, k * 10.0)
		for side in 2:
			var arm := rig["arms"][side] as CarryArm
			if arm.reach_weight > 0.0:
				(
					assert_float(arm.reach_target.y)
					. override_failure_message(
						(
							"CASE swap k=%.2f arm %d target %.3f too high"
							% [k, side, arm.reach_target.y]
						)
					)
					. is_less_equal(body.global_position.y + 1.15)
				)
		var bones := await _bone_world_origins(body, ["Hand.R", "Hand.L", "Head"])
		var hd_y := float((bones["Head"] as Vector3).y)
		assert_float((bones["Hand.R"] as Vector3).y).is_less(hd_y - 0.35)
		assert_float((bones["Hand.L"] as Vector3).y).is_less(hd_y - 0.35)

	# In toilet stalls (cb714924), high CASE targets pass through unclamped.
	held["in_stall"] = true
	var stall_lead: Dictionary = CarryLead.plan(
		bag, 0.5, start, want, Transform3D.IDENTITY, {"yaw": 0.0}, b_info
	)
	var stall_raw: Array = (stall_lead["targets"] as Array).duplicate()
	bag["lead"] = stall_lead
	CarryArmPose.lead_arms(props, held, body, 5.0)
	var saw_unclamped_stall := false
	for side in 2:
		var arm := rig["arms"][side] as CarryArm
		if (
			arm.reach_weight > 0.0
			and (
				(stall_raw[side] as Vector3).y
				> (body.global_position.y + CarryArmPose.MAX_CASE_CARRY_HEIGHT_M)
			)
		):
			assert_float(arm.reach_target.y).is_equal_approx((stall_raw[side] as Vector3).y, 0.001)
			saw_unclamped_stall = true
	assert_bool(saw_unclamped_stall).is_true()

	held["in_stall"] = false
	held["bags"] = []
	held["homes"] = []
	held["hands"] = []
	held["checked_hand"] = 0
	held["checked_reach"] = 1.0
	held["checked_target"] = Vector3(0.0, 2.0, 0.3)
	CarryArmPose.lead_arms(props, held, body, 5.0)
	var chk_arm := rig["arms"][0] as CarryArm
	assert_float(chk_arm.reach_target.y).is_less_equal(body.global_position.y + 1.15)
