class_name TestRun1bStaffPosePropRegressions
extends GdUnitTestSuite
## Regression coverage for Run 1B staff pose/prop mismatches:
## 1) Cleaner ON_DUTY in "idle" or fade-in must keep upright broom carry instead
##    of tilting horizontal BROOM_SWEEP_ROT_DEG through the pelvis.
## 2) Break Room staff must never hold a raised coffee-sipping / curled-finger
##    pose when COFFEE_MUG is hidden (walking, <= WEIGHT_MIN, or fading out).

var _worlds: Array = []


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	for w in _worlds:
		if w != null:
			w.free_all()
	_worlds.clear()
	await get_tree().process_frame


func _skeleton_of(node: Node3D) -> Skeleton3D:
	return node.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _attach_staff_views(w: PassengerTestWorld) -> StaffCharacters:
	var views := auto_free(StaffCharacters.new()) as StaffCharacters
	views.clock = w.clock
	views.staff = w.staff
	views.flights = w.flights
	add_child(views)
	views.sync(true)
	views.draw()
	return views


func _sample_arm_pose(node: Node3D, mod: StaffStationPose, views: StaffCharacters) -> Dictionary:
	views.set_process(false)
	var sk := _skeleton_of(node)
	var player := node.get_node("AnimationPlayer") as AnimationPlayer
	var prev_speed := player.speed_scale
	player.speed_scale = 0.0
	var bones := ["Arm.R", "Forearm.R", "Hand.R", "Fingers.R"]
	var was_active := mod.active
	var snap := {}
	var read := func() -> void:
		for b: String in bones:
			snap[b] = sk.get_bone_global_pose(sk.find_bone(b)).basis.get_rotation_quaternion()
	sk.skeleton_updated.connect(read)
	await get_tree().process_frame
	await get_tree().process_frame
	await sk.skeleton_updated
	var active_quats := snap.duplicate()
	mod.active = false
	await get_tree().process_frame
	await get_tree().process_frame
	await sk.skeleton_updated
	var rest_quats := snap.duplicate()
	mod.active = was_active
	sk.skeleton_updated.disconnect(read)
	player.speed_scale = prev_speed
	views.set_process(true)
	var worst := 0.0
	for b: String in bones:
		worst = maxf(worst, (rest_quats[b] as Quaternion).angle_to(active_quats[b]))
	return {"delta": worst}


func test_cleaner_keeps_upright_carry_until_active_sweep_pose_blends_in() -> void:
	var w := MessTestKit.open_world(1)
	CleanerTestKit.reset(w)
	_worlds.append(w)
	var m := CleanerTestKit.cleaner_at(w, Vector2i(19, 10))
	var views := _attach_staff_views(w)
	var cid := m.id
	w.sim.messes.add(MessSim.Kind.LITTER, Vector2i(20, 10))

	var saw_transition := false
	var saw_active_sweep := false
	for _t in 300:
		w.step()
		views.draw()
		var node := views.node_for(cid)
		if node == null or m.state != StaffMember.State.ON_DUTY:
			continue
		var prop := views.hand_prop_of(cid)
		var broom := StaffHandProps.prop_node(node, StaffHandProps.PropKind.BROOM)
		var carry_arm := StaffHandProps.broom_carry_arm_of(node)
		var rec: Dictionary = views._poses.get(cid, {})
		var w_now := (
			StaffStationPose.weight_of(rec, float(w.clock.tick))
			* StaffStationPose.crossfade_in(rec, float(w.clock.tick))
		)
		if w_now <= StaffHandProps.WEIGHT_MIN or m.is_moving():
			if not m.job_bin and m.bag_carry == StaffMember.BagCarry.NONE:
				assert_int(prop).is_equal(StaffHandProps.PropKind.BROOM)
				assert_bool(broom != null and broom.visible).is_true()
			if prop == StaffHandProps.PropKind.BROOM and broom != null and broom.visible:
				saw_transition = true
				(
					assert_bool(carry_arm != null and carry_arm.active)
					. override_failure_message(
						(
							"Cleaner in idle/blend-in (w=%.2f) must keep upright carry arm active"
							% w_now
						)
					)
					. is_true()
				)
				(
					assert_bool(
						broom.rotation_degrees.is_equal_approx(StaffHandProps.BROOM_SWEEP_ROT_DEG)
					)
					. override_failure_message(
						"Cleaner in idle/blend-in (w=%.2f) must not tilt broom horizontally" % w_now
					)
					. is_false()
				)
		elif (
			StaffStationPose.mode_of(rec) == StaffStationPose.Mode.CLEANER
			and StaffStationPose.sub_mode_of(rec) == StaffStationPose.SubMode.CLEANER_SWEEP
		):
			saw_active_sweep = true
			assert_int(prop).is_equal(StaffHandProps.PropKind.BROOM)
			assert_bool(carry_arm == null or not carry_arm.active).is_true()
			(
				assert_bool(
					broom.rotation_degrees.is_equal_approx(StaffHandProps.BROOM_SWEEP_ROT_DEG)
				)
				. is_true()
			)
			break
	assert_bool(saw_transition).is_true()
	assert_bool(saw_active_sweep).is_true()


func test_cleaner_on_duty_idle_without_mess_never_stabs_horizontal_broom() -> void:
	var w := MessTestKit.open_world(1)
	CleanerTestKit.reset(w)
	_worlds.append(w)
	var m := CleanerTestKit.cleaner_at(w, Vector2i(19, 10))
	var views := _attach_staff_views(w)
	var cid := m.id
	views.sync(false)
	m.state = StaffMember.State.ON_DUTY
	m.job = 0
	m.job_bin = false
	m.bag_carry = StaffMember.BagCarry.NONE
	views.draw()
	var node := views.node_for(cid)
	var broom := StaffHandProps.prop_node(node, StaffHandProps.PropKind.BROOM)
	var carry_arm := StaffHandProps.broom_carry_arm_of(node)
	assert_int(views.hand_prop_of(cid)).is_equal(StaffHandProps.PropKind.BROOM)
	assert_bool(carry_arm != null and carry_arm.active).is_true()
	(
		assert_bool(broom.rotation_degrees.is_equal_approx(StaffHandProps.BROOM_CARRY_ROT_DEG))
		. is_true()
	)


func test_break_coffee_arm_pose_never_activates_when_coffee_mug_is_hidden() -> void:
	var grid := BuildGrid.new()
	ReferenceTerminal.build(grid)
	var rect := Rect2i(11, 13, 6, 4)
	var edits: Array[BuildEdit] = []
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if grid.floor_at(Vector2i(x, y)) == BuildGrid.FLOOR_NONE:
				edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	edits.append(BuildEdit.place_room(rect, &"break_room"))
	edits.append(BuildEdit.place_object(&"lounge_armchair", rect.position + Vector2i(3, 0), 0))
	for res: BuildResult in grid.apply_batch(edits):
		assert_bool(res.ok).override_failure_message(res.reason_text()).is_true()

	var w := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(w)
	w.auto_staff = false
	assert_bool(w.flights.open_airport()).is_true()
	w.run_to(5)
	var views := _attach_staff_views(w)
	var mug_sid := 0
	for _i in 6:
		var cand := w.staff.hire(StaffMember.Role.SHOP)
		if StaffHandProps.break_prop_for(cand) == StaffHandProps.PropKind.COFFEE_MUG:
			mug_sid = cand
			break
	assert_int(mug_sid).is_greater(0)
	var m := w.staff.get_member(mug_sid)
	m.energy = 5

	var saw_mug_and_pose := false
	for _t in 700:
		w.step()
		views.draw()
		if m.state == StaffMember.State.ON_BREAK:
			var rec: Dictionary = views._poses.get(mug_sid, {})
			var w_now := (
				StaffStationPose.weight_of(rec, float(w.clock.tick))
				* StaffStationPose.crossfade_in(rec, float(w.clock.tick))
			)
			if (
				(
					StaffStationPose.mode_of(rec)
					in [StaffStationPose.Mode.BREAK_SEATED, StaffStationPose.Mode.BREAK_CHAT]
				)
				and w_now > StaffHandProps.WEIGHT_MIN
			):
				assert_int(views.hand_prop_of(mug_sid)).is_equal(StaffHandProps.PropKind.COFFEE_MUG)
				var node := views.node_for(mug_sid)
				var mug := StaffHandProps.prop_node(node, StaffHandProps.PropKind.COFFEE_MUG)
				assert_bool(mug != null and mug.visible).is_true()
				var mod := node.get_meta(&"station_pose") as StaffStationPose
				var sample := await _sample_arm_pose(node, mod, views)
				assert_float(float(sample["delta"])).is_greater(0.20)
				saw_mug_and_pose = true
				break
	assert_bool(saw_mug_and_pose).is_true()

	# Leaving break -> TO_STATION: arm must not pose raised sip while COFFEE_MUG is NONE.
	m.energy = StaffMember.BREAK_DONE_THRESHOLD + 5
	var saw_exit_hidden_check := false
	for _t in 10:
		w.step()
		views.draw()
		var node := views.node_for(mug_sid)
		var prop := views.hand_prop_of(mug_sid)
		var mod := node.get_meta(&"station_pose", null) as StaffStationPose
		if prop == StaffHandProps.PropKind.NONE and mod != null:
			var sample := await _sample_arm_pose(node, mod, views)
			var delta := float(sample["delta"])
			(
				assert_float(delta)
				. override_failure_message(
					"Tick %d: arm posed (%.3f rad) while COFFEE_MUG hidden" % [w.clock.tick, delta]
				)
				. is_less(0.05)
			)
			saw_exit_hidden_check = true
	assert_bool(saw_exit_hidden_check).is_true()

	# Low-weight idle entry <= WEIGHT_MIN: prop hidden, arm must not lift.
	var node := views.node_for(mug_sid)
	var low_rec := {}
	(
		StaffStationPose
		. update(
			low_rec,
			StaffStationPose.Mode.NONE,
			Vector2.ZERO,
			float(w.clock.tick - 10),
			StaffStationPose.SubMode.NONE,
			false,
			mug_sid,
		)
	)
	(
		StaffStationPose
		. update(
			low_rec,
			StaffStationPose.Mode.BREAK_SEATED,
			Vector2.ZERO,
			float(w.clock.tick),
			StaffStationPose.SubMode.BREAK_COFFEE,
			false,
			mug_sid,
		)
	)
	views._poses[mug_sid] = low_rec
	m.state = StaffMember.State.ON_BREAK
	m.path.clear()
	views.draw()
	assert_int(views.hand_prop_of(mug_sid)).is_equal(StaffHandProps.PropKind.NONE)
	var low_mod := node.get_meta(&"station_pose", null) as StaffStationPose
	if low_mod != null:
		var low_sample := await _sample_arm_pose(node, low_mod, views)
		assert_float(float(low_sample["delta"])).is_less(0.05)
