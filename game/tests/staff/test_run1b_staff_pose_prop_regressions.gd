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


func test_active_cleaner_sweep_places_broom_bristles_near_floor_and_forward() -> void:
	var chars := auto_free(StaffCharacters.new()) as StaffCharacters
	add_child(chars)
	var cleaner := chars._take(StaffMember.Role.CLEANER)
	var sk := _skeleton_of(cleaner)
	var player := cleaner.get_node("AnimationPlayer") as AnimationPlayer
	player.play("idle")
	player.seek(0.0, true)
	player.speed_scale = 0.0

	for weight_val in [0.50, 0.75, 1.0]:
		for sub_val in [
			StaffStationPose.SubMode.CLEANER_SWEEP,
			StaffStationPose.SubMode.CLEANER_MOP,
		]:
			for sim_t in [20.0, 22.0, 24.0]:
				(
					StaffStationPose
					. pose(
						cleaner,
						StaffStationPose.Mode.CLEANER,
						weight_val,
						sim_t,
						Vector2.ZERO,
						1,
						sub_val,
					)
				)
				(
					StaffHandProps
					. update(
						cleaner,
						StaffStationPose.Mode.CLEANER,
						sub_val,
						weight_val,
						sim_t,
						1,
						false,
						false,
						StaffMember.Role.CLEANER,
						false,
						true,
						false,
					)
				)
				await get_tree().process_frame
				await get_tree().process_frame
				await sk.skeleton_updated
				var broom := StaffHandProps.prop_node(cleaner, StaffHandProps.PropKind.BROOM)
				assert_bool(broom != null and broom.visible).is_true()
				var head := broom.get_node("Head") as MeshInstance3D
				var bristles := broom.get_node("Bristles") as MeshInstance3D
				var pole := broom.get_node("Pole") as MeshInstance3D
				var pole_bot := pole.global_transform * Vector3(0.0, -0.72, 0.0)
				var top_pos := pole.global_transform * Vector3(0.0, 0.72, 0.0)
				var hips_idx := sk.find_bone("Hips")
				var hips_pos := sk.global_transform * sk.get_bone_global_pose(hips_idx).origin
				var hr_pos := (
					sk.global_transform * sk.get_bone_global_pose(sk.find_bone("Hand.R")).origin
				)
				var hl_pos := (
					sk.global_transform * sk.get_bone_global_pose(sk.find_bone("Hand.L")).origin
				)
				var hr_pole := hr_pos.distance_to(
					Geometry3D.get_closest_point_to_segment(hr_pos, pole_bot, top_pos)
				)
				var hl_pole := hl_pos.distance_to(
					Geometry3D.get_closest_point_to_segment(hl_pos, pole_bot, top_pos)
				)
				var head_y := head.global_position.y
				var bris_y := bristles.global_position.y
				(
					assert_float(head_y)
					. override_failure_message(
						"w=%.2f sub=%d t=%.1f head_y=%.3f" % [weight_val, sub_val, sim_t, head_y]
					)
					. is_between(-0.05, 0.22)
				)
				(
					assert_float(bris_y)
					. override_failure_message(
						"w=%.2f sub=%d t=%.1f bris_y=%.3f" % [weight_val, sub_val, sim_t, bris_y]
					)
					. is_between(-0.05, 0.22)
				)
				assert_float(top_pos.y).is_greater(1.10)
				assert_float(bristles.global_position.z).is_greater(hips_pos.z + 0.15)
				assert_float(hr_pole).is_less_equal(0.14)
				assert_float(hl_pole).is_less_equal(0.14)


func test_paused_break_seated_immediately_seeks_sit_idle_and_drops_hips_onto_sofa() -> void:
	var grid := BuildGrid.new()
	ReferenceTerminal.build(grid)
	var rect := Rect2i(11, 13, 6, 4)
	var edits: Array[BuildEdit] = []
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if grid.floor_at(Vector2i(x, y)) == BuildGrid.FLOOR_NONE:
				edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	edits.append(BuildEdit.place_room(rect, &"break_room"))
	edits.append(BuildEdit.place_object(&"lounge_sofa", rect.position + Vector2i(2, 0), 0))
	for res: BuildResult in grid.apply_batch(edits):
		assert_bool(res.ok).override_failure_message(res.reason_text()).is_true()

	var w := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(w)
	w.auto_staff = false
	assert_bool(w.flights.open_airport()).is_true()
	w.run_to(5)
	var mug_sid := 0
	for _i in 6:
		var cand := w.staff.hire(StaffMember.Role.SHOP)
		if StaffHandProps.break_prop_for(cand) == StaffHandProps.PropKind.COFFEE_MUG:
			mug_sid = cand
			break
	assert_int(mug_sid).is_greater(0)
	var m := w.staff.get_member(mug_sid)
	var views := _attach_staff_views(w)
	m.energy = 5

	var on_break := false
	for _t in 700:
		w.step()
		views.draw()
		if m.state == StaffMember.State.ON_BREAK:
			on_break = true
			break
	assert_bool(on_break).is_true()

	var node := views.node_for(mug_sid)
	assert_object(node).is_not_null()
	var sk := _skeleton_of(node)
	var hips_idx := sk.find_bone("Hips")
	var fade := node.get_meta(&"crossfade") as ClipCrossfade
	w.clock.set_paused(true)
	views.draw()
	assert_str(String(node.get_meta(&"clip", ""))).is_equal("idle")
	var hips_standing := (sk.global_transform * sk.get_bone_global_pose(hips_idx).origin).y
	assert_float(hips_standing).is_greater(0.95)

	# Stepping break shuffle + sit_down while paused lowers Hips without a frozen crossfade.
	for _t in StaffCharacters.BREAK_SHUFFLE_TICKS + 16:
		w.clock.tick += 1
		w.clock.ticked.emit(w.clock.tick)
		views.draw()
		await get_tree().process_frame
	assert_str(String(node.get_meta(&"clip", ""))).is_equal(StaffCharacters.BREAK_SIT_DOWN_CLIP)
	assert_bool(fade.blending()).is_false()
	var hips_mid_sit := (sk.global_transform * sk.get_bone_global_pose(hips_idx).origin).y
	assert_float(hips_mid_sit).is_less(0.92)

	# Completing sit_down while paused transitions to sit_idle at seated Hips.y immediately.
	for _t in 10:
		w.clock.tick += 1
		w.clock.ticked.emit(w.clock.tick)
		views.draw()
		await get_tree().process_frame
	assert_str(String(node.get_meta(&"clip", ""))).is_equal(StaffCharacters.BREAK_SIT_IDLE_CLIP)
	assert_bool(fade.blending()).is_false()
	assert_int(views.station_pose_mode(mug_sid)).is_equal(StaffStationPose.Mode.BREAK_SEATED)
	assert_int(views.hand_prop_of(mug_sid)).is_equal(StaffHandProps.PropKind.COFFEE_MUG)
	var mug := StaffHandProps.prop_node(node, StaffHandProps.PropKind.COFFEE_MUG)
	assert_bool(mug != null and mug.visible).is_true()
	var hips_paused_idle := (sk.global_transform * sk.get_bone_global_pose(hips_idx).origin).y
	assert_float(hips_paused_idle).is_less(0.78)

	# Snapped sync while paused also keeps sit_idle seated immediately on draw.
	views.sync(true)
	views.draw()
	assert_str(String(node.get_meta(&"clip", ""))).is_equal(StaffCharacters.BREAK_SIT_IDLE_CLIP)
	assert_bool(fade.blending()).is_false()
	var hips_snapped := (sk.global_transform * sk.get_bone_global_pose(hips_idx).origin).y
	assert_float(hips_snapped).is_less(0.78)
	await get_tree().process_frame
	await sk.skeleton_updated
	assert_float((sk.global_transform * sk.get_bone_global_pose(hips_idx).origin).y).is_less(0.78)

	# Unpausing and waking staff still triggers live ClipCrossfade cleanly.
	w.clock.set_paused(false)
	m.energy = StaffMember.BREAK_DONE_THRESHOLD + 5
	var transitioned := false
	for _t in 10:
		w.step()
		if String(node.get_meta(&"clip", "")) != StaffCharacters.BREAK_SIT_IDLE_CLIP:
			transitioned = true
			views.draw()
			break
		views.draw()
	assert_bool(transitioned).is_true()
	assert_bool(fade.blending()).is_true()
	w.clock.advance(StaffCharacters.CROSSFADE_SECONDS * 0.5)
	views.draw()
	assert_bool(fade.blending()).is_true()
	assert_float(fade.weight).is_greater(0.1)
	assert_float(fade.weight).is_less(0.9)
