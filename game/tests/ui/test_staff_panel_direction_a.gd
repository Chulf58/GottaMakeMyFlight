class_name TestStaffPanelDirectionA
extends GdUnitTestSuite
## Direction A StaffPanel tests: fixed 820x360 geometry (zero resize bounce on
## hire/fire across all 6 roles and UI scales 1.0/1.25/1.5), header totals &
## Close button, overview strip stripes/coverage/active gold tab border, and
## tabbed 2-column member cards (name, quirks, live activity, Tier-2 energy
## gating, Train vs Fixed speed, Locate camera glide, per-person Fire, FOCUS_NONE).

const LAYOUTS := [Vector2i(1920, 1080), Vector2i(1536, 864), Vector2i(1280, 720)]

var _port: SubViewport
var _main: Node
var _cam_path := SaveTestKit.run_path("staff_dir_a_cam")


func before() -> void:
	_port = SubViewport.new()
	_port.size = LAYOUTS[1]
	add_child(_port)
	_main = load(SaveTestKit.MAIN).instantiate()
	(_main.get_node("SimClock") as SimClock).seed_rng(4_070_093)
	(_main.get_node("SimClock") as SimClock).set_paused(true)
	(_main.get_node("TycoonCamera") as TycoonCamera).settings_path = _cam_path
	(_main.get_node("PassengerHud") as PassengerHud).alert_settings_path = SaveTestKit.run_path(
		"staff_dir_a_alerts"
	)
	(_main.get_node("PassengerHud") as PassengerHud).departures_settings_path = (
		SaveTestKit.run_path("staff_dir_a_departures")
	)
	_port.add_child(_main)
	await _settle()


func after() -> void:
	if _port != null:
		_port.free()
		_port = null
	_main = null
	for suffix in ["staff_dir_a_cam", "staff_dir_a_alerts", "staff_dir_a_departures"]:
		var path := SaveTestKit.run_path(suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		if FileAccess.file_exists(path + ".tmp"):
			DirAccess.remove_absolute(path + ".tmp")


func after_test() -> void:
	var staff := _main.get_node("Staff") as StaffSim
	for id in staff.member_ids():
		var m := staff.get_member(id)
		if m != null:
			m.leaving = false
			m.ramp_job = StaffMember.RampJob.NONE
			m.state = StaffMember.State.IDLE
			m.at = StaffMember.NO_CELL
			staff.fire_member(id)
	var mode := _main.get_node("BuildMode") as BuildMode
	mode.require_unlocks = true
	var unlocks := _main.get_node("BuildUnlocks") as BuildUnlocks
	unlocks.from_snapshot({"tier": 1, "made": 0, "shown": [], "seen": [], "firsts": []})
	var menu := _main.get_node("BuildMenu") as BuildMenu
	if menu.staff_open:
		menu.press_staff()
	var sp := _main.get_node("StaffPanel") as StaffPanel
	sp.select_role(StaffMember.Role.CHECKIN)
	_port.size = LAYOUTS[1]
	await _settle()


func _settle(frames := 3) -> void:
	for i in frames:
		await get_tree().process_frame


func test_fixed_size_across_hires_fires_roles_and_ui_scales_with_zero_overlaps() -> void:
	var menu := _main.get_node("BuildMenu") as BuildMenu
	var mode := _main.get_node("BuildMode") as BuildMode
	var sp := _main.get_node("StaffPanel") as StaffPanel
	var staff := _main.get_node("Staff") as StaffSim
	mode.require_unlocks = false
	menu.press_staff()
	await _settle()

	for layout: Vector2i in LAYOUTS:
		_port.size = layout
		await _settle()
		var card := sp.card()
		var expected := card.size
		assert_float(expected.y).is_equal_approx(StaffPanelRoster.CARD_H, 0.5)
		if layout.x >= 1536:
			assert_float(expected.x).is_equal_approx(StaffPanelRoster.CARD_W, 0.5)
		else:
			assert_float(expected.x).is_greater_equal(574.0 - 0.5)
			assert_float(expected.x).is_less_equal(StaffPanelRoster.CARD_W + 0.5)

		# Hire 1 -> 5 -> 10 across roles, switch tabs, and fire: zero width/height bounce!
		var ids: Array[int] = []
		ids.append(staff.hire(StaffMember.Role.CHECKIN))
		await _settle(2)
		assert_vector(card.size).is_equal_approx(expected, Vector2(0.5, 0.5))

		for i in 4:
			ids.append(staff.hire(StaffMember.Role.CHECKIN))
		await _settle(2)
		assert_vector(card.size).is_equal_approx(expected, Vector2(0.5, 0.5))

		for r_idx in range(5):
			var role: StaffMember.Role = StaffPanel.ROLES[(r_idx + 1) % StaffPanel.ROLES.size()]
			ids.append(staff.hire(role))
			sp.select_role(role)
			await _settle(2)
			assert_vector(card.size).is_equal_approx(expected, Vector2(0.5, 0.5))

		for id in ids:
			staff.fire_member(id)
		sp.select_role(StaffMember.Role.CHECKIN)
		await _settle(2)
		assert_vector(card.size).is_equal_approx(expected, Vector2(0.5, 0.5))

		# Zero overlap against CategoryBar, TopRow, LeftColumn toggles, and StaffHintCard.
		var card_rect := card.get_global_rect()
		assert_bool(Rect2(Vector2.ZERO, Vector2(layout)).encloses(card_rect)).is_true()
		assert_float(card_rect.position.y).is_greater_equal(TopRow.SHEET_TOP - 0.5)
		var blockers := [
			"CategoryBar",
			"BuildModeSign",
			"RunwayButton",
			"OffersButton",
			"MoodToggle",
			"DeparturesToggle",
			"PlannerToggle",
			"StaffHintCard",
		]
		for bname: String in blockers:
			var ctrl := _main.find_child(bname, true, false) as Control
			if ctrl == null or not ctrl.is_visible_in_tree():
				continue
			(
				assert_bool(card_rect.intersects(ctrl.get_global_rect()))
				. override_failure_message(
					(
						"At %s StaffCard %s intersects %s %s"
						% [layout, card_rect, bname, ctrl.get_global_rect()]
					)
				)
				. is_false()
			)

	# Clamping on a smaller viewport keeps StaffCard inside viewport margins and above CategoryBar.
	_port.size = Vector2i(760, 480)
	await _settle()
	var small_rect := sp.card().get_global_rect()
	assert_bool(Rect2(Vector2.ZERO, Vector2(760, 480)).encloses(small_rect)).is_true()
	assert_float(small_rect.size.x).is_less_equal(760.0 - 2.0 * float(HudLayout.MARGIN) + 0.5)
	assert_float(small_rect.position.y).is_greater_equal(TopRow.SHEET_TOP - 0.5)


func test_header_payroll_close_button_and_role_tabs_with_uniform_stripes() -> void:
	var menu := _main.get_node("BuildMenu") as BuildMenu
	var mode := _main.get_node("BuildMode") as BuildMode
	var sp := _main.get_node("StaffPanel") as StaffPanel
	var staff := _main.get_node("Staff") as StaffSim
	mode.require_unlocks = false
	menu.press_staff()
	await _settle()

	assert_str(sp.header_summary_text()).is_equal("0 staff · Payroll: $0/day")
	var expected_payroll := 0
	for role in StaffPanel.ROLES:
		sp.hire_button(role).pressed.emit()
		expected_payroll += PriceTable.wage_of(role)
	await _settle()
	assert_str(sp.header_summary_text()).is_equal(
		"%d staff · Payroll: $%d/day" % [StaffPanel.ROLES.size(), expected_payroll]
	)

	# Switch through all 6 role tabs: active gold border moves, matching roster grid shows.
	for role in StaffPanel.ROLES:
		var tab_btn := sp.role_tab_button(role)
		assert_object(tab_btn).is_not_null()
		assert_int(tab_btn.focus_mode).is_equal(Control.FOCUS_NONE)
		tab_btn.pressed.emit()
		await _settle(1)
		assert_int(sp.selected_role()).is_equal(role)
		var card := sp.role_column(role) as PanelContainer
		var sb := card.get_theme_stylebox(&"panel") as StyleBoxFlat
		assert_bool(sb.border_color.is_equal_approx(StaffPanelRoster.ACTIVE_BORDER_COLOR)).is_true()
		var stripe := (
			card.find_child("%sStripe" % StaffPanel.ROLE_KEYS[role], true, false) as ColorRect
		)
		assert_object(stripe).is_not_null()
		assert_bool(stripe.color.is_equal_approx(StaffPanelRoster.UNIFORM_COLORS[role])).is_true()
		for other in StaffPanel.ROLES:
			var grid := (
				sp.card().find_child("%sRosterGrid" % StaffPanel.ROLE_KEYS[other], true, false)
				as GridContainer
			)
			assert_bool(grid.visible).is_equal(other == role)

	# Empty-role prompt shows after firing all members without collapsing card height.
	var height_before := sp.card().size.y
	sp.select_role(StaffMember.Role.CLEANER)
	assert_str(sp.role_coverage_text(StaffMember.Role.CLEANER)).is_equal("1/0 cleaning")
	sp.fire_button(StaffMember.Role.CLEANER).pressed.emit()
	await _settle(2)
	var empty_box := sp.card().find_child("EmptyRosterState", true, false) as Control
	assert_bool(empty_box.visible).is_true()
	assert_float(sp.card().size.y).is_equal_approx(height_before, 0.5)

	# Close button closes the panel cleanly and is FOCUS_NONE.
	var close_btn := sp.close_button()
	assert_object(close_btn).is_not_null()
	assert_int(close_btn.focus_mode).is_equal(Control.FOCUS_NONE)
	close_btn.pressed.emit()
	await _settle(1)
	assert_bool(menu.staff_open).is_false()
	assert_bool(sp.card().visible).is_false()


func test_member_cards_show_details_locate_glides_camera_and_per_person_fire_works() -> void:
	var menu := _main.get_node("BuildMenu") as BuildMenu
	var mode := _main.get_node("BuildMode") as BuildMode
	var sp := _main.get_node("StaffPanel") as StaffPanel
	var staff := _main.get_node("Staff") as StaffSim
	var cam := _main.get_node("TycoonCamera") as TycoonCamera
	var unlocks := _main.get_node("BuildUnlocks") as BuildUnlocks
	mode.require_unlocks = true
	menu.press_staff()
	await _settle()

	var ci1 := staff.hire(StaffMember.Role.CHECKIN)
	var ci2 := staff.hire(StaffMember.Role.CHECKIN)
	var gate_id := staff.hire(StaffMember.Role.GATE)
	await _settle()

	# Tier 1: energy bar hidden, quirks & activity shown, Train shown on CHECKIN, Fixed speed on GATE.
	var m1 := staff.get_member(ci1)
	assert_object(sp.card().find_child("EnergyBar%d" % ci1, true, false)).is_null()
	var quirk_lbl := sp.card().find_child("Quirks%d" % ci1, true, false) as Label
	assert_str(quirk_lbl.text).contains(StaffNames.translate_quirk(m1.quirks[0]))
	var act_lbl := sp.card().find_child("Activity%d" % ci1, true, false) as Label
	assert_str(act_lbl.text).is_equal("Waiting for assignment")
	assert_object(sp.train_button(ci1)).is_not_null()
	assert_object(sp.card().find_child("FixedSpeed%d" % gate_id, true, false)).is_not_null()

	# Tier 2 unlock reveals Energy bar and label cleanly.
	unlocks.from_snapshot({"tier": 2, "made": 20, "shown": [], "seen": [], "firsts": []})
	unlocks.tier_changed.emit(2)
	await _settle()
	assert_object(sp.card().find_child("EnergyBar%d" % ci1, true, false)).is_not_null()
	assert_object(sp.card().find_child("EnergyLabel%d" % ci1, true, false)).is_not_null()

	# Leaving / Off shift activity readouts.
	m1.leaving = true
	sp.refresh()
	await _settle(1)
	act_lbl = sp.card().find_child("Activity%d" % ci1, true, false) as Label
	assert_str(act_lbl.text).starts_with("Leaving · ")
	assert_bool(sp.member_fire_button(ci1).disabled).is_true()
	m1.leaving = false
	m1.state = StaffMember.State.OFF_SHIFT
	sp.refresh()
	await _settle(1)
	act_lbl = sp.card().find_child("Activity%d" % ci1, true, false) as Label
	assert_str(act_lbl.text).is_equal("Off shift")
	m1.state = StaffMember.State.IDLE
	sp.refresh()
	await _settle(1)

	# Locate button glides camera and emits locate_requested + member_selected, and is FOCUS_NONE.
	var locate_btn := sp.member_locate_button(ci1)
	assert_object(locate_btn).is_not_null()
	assert_int(locate_btn.focus_mode).is_equal(Control.FOCUS_NONE)
	var located: Array[int] = []
	var selected: Array[int] = []
	sp.locate_requested.connect(func(id: int) -> void: located.append(id))
	sp.member_selected.connect(func(id: int) -> void: selected.append(id))
	cam.glide_to(Vector3(100.0, 0.0, 100.0), 80.0)
	locate_btn.pressed.emit()
	assert_array(located).is_equal([ci1])
	assert_array(selected).is_equal([ci1])
	assert_bool(cam.is_gliding()).is_true()

	# Per-person Fire button removes the exact targeted member (`ci1`) while leaving `ci2` hired.
	var fire_btn := sp.member_fire_button(ci1)
	assert_object(fire_btn).is_not_null()
	assert_int(fire_btn.focus_mode).is_equal(Control.FOCUS_NONE)
	fire_btn.pressed.emit()
	await _settle(1)
	assert_object(staff.get_member(ci1)).is_null()
	assert_object(staff.get_member(ci2)).is_not_null()
	assert_int(staff.count(StaffMember.Role.CHECKIN)).is_equal(1)

	# Every button currently inside StaffPanel has FOCUS_NONE.
	for node in sp.find_children("*", "BaseButton", true, false):
		assert_int((node as BaseButton).focus_mode).is_equal(Control.FOCUS_NONE)
