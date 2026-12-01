extends SceneTree
## Windowed GPU plate capture verifying all 16 redesigned ChipDemoView strips
## across Click-to-act and Watch-for archetypes, plus full-dialog close-ups of
## Runway unlock, Runway offers, Major event, and Incident Reward / Risk.

const OUT_DIR := "res://../tools/blender/out/chip_demos_redesign"

var _port: SubViewport
var _stage: Control
var _step := 0
var _settle := 0
var _settle_time := 0.0
var _plates: Array[Dictionary] = []


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	paused = true
	_port = SubViewport.new()
	_port.size = Vector2i(1920, 1080)
	_port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_port)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.20, 0.25, 0.30, 1.0)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_port.add_child(backdrop)
	_plates = [
		{
			"kind": "sheet",
			"name": "sheet_01_intro_and_opening.png",
			"topics": ["checkin", "security_intro", "staff", "first_flight"],
			"phase": 0.45,
		},
		{
			"kind": "sheet",
			"name": "sheet_02_offers_and_runway.png",
			"topics": ["offers", "runway_planes", "runway_offers", "major_event"],
			"phase": 0.45,
		},
		{
			"kind": "sheet",
			"name": "sheet_03_unlocks_1.png",
			"topics": ["unlock_food", "unlock_security", "unlock_baggage", "unlock_comfort"],
			"phase": 0.45,
		},
		{
			"kind": "sheet",
			"name": "sheet_04_unlocks_and_incidents.png",
			"topics": ["unlock_runway", "unlock_more", "incident_reward", "incident_risk"],
			"phase": 0.45,
		},
		{
			"kind": "dialog",
			"name": "closeup_unlock_runway_step0.png",
			"dialog_kind": "unlock",
			"chip": 4,
			"phase": 0.14,
		},
		{
			"kind": "dialog",
			"name": "closeup_unlock_runway_step1.png",
			"dialog_kind": "unlock",
			"chip": 4,
			"phase": 0.48,
		},
		{
			"kind": "dialog",
			"name": "closeup_runway_offers.png",
			"dialog_kind": "runway_first",
			"chip": 1,
			"phase": 0.48,
		},
		{
			"kind": "dialog",
			"name": "closeup_major_event.png",
			"dialog_kind": "incident_first",
			"chip": 0,
			"phase": 0.48,
		},
		{
			"kind": "dialog",
			"name": "closeup_incident_reward.png",
			"dialog_kind": "rush_incident",
			"chip": 0,
			"phase": 0.50,
		},
		{
			"kind": "dialog",
			"name": "closeup_incident_risk.png",
			"dialog_kind": "rush_incident",
			"chip": 1,
			"phase": 0.50,
		},
	]
	_spawn_plate(0)


func _process(delta: float) -> bool:
	_settle_time += delta
	if _settle > 0:
		_settle -= 1
		return false
	if _step >= _plates.size():
		return true
	var spec: Dictionary = _plates[_step]
	if str(spec["kind"]) == "dialog" and _settle_time < 0.35:
		return false
	if not _verify_and_save(spec):
		quit(1)
		return true
	_step += 1
	if _step >= _plates.size():
		if is_instance_valid(_stage):
			_stage.queue_free()
		print("CHIP_DEMO_PLATES_OK count=%d" % _plates.size())
		return true
	_spawn_plate(_step)
	return false


func _spawn_plate(idx: int) -> void:
	if is_instance_valid(_stage):
		_stage.queue_free()
		_stage = null
	var spec: Dictionary = _plates[idx]
	_settle_time = 0.0
	if str(spec["kind"]) == "sheet":
		_stage = _build_contact_sheet(spec["topics"] as Array, float(spec["phase"]))
		_stage.process_mode = Node.PROCESS_MODE_ALWAYS
		_port.add_child(_stage)
		_settle = 16
	else:
		var dlg := _build_dialog_closeup(str(spec["dialog_kind"]))
		_stage = dlg
		_stage.process_mode = Node.PROCESS_MODE_ALWAYS
		_port.add_child(_stage)
		dlg.finish_reveal()
		var btn := dlg.chips_row().get_child(int(spec["chip"])) as Button
		if btn != null:
			btn.pressed.emit()
		dlg.chip_demo_view().set_phase(float(spec["phase"]), true)
		_settle = 20


func _build_contact_sheet(topics: Array, phase_val: float) -> Control:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.theme = BuildMenu.HUD_THEME
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 24)
	grid.position = Vector2(36.0, 36.0)
	grid.size = Vector2(1848.0, 1008.0)

	var tips := _tooltip_lookup()
	for id: String in topics:
		var spec := ChipDemoView.topic_spec(id)
		var is_watch := ChipDemoView.demo_mode(id) == ChipDemoView.Mode.WATCH_FOR
		var tint: Color = spec.get("accent", ChipDemoView.TEAL)
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(912.0, 492.0)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 10)
		card.add_child(vbox)

		var hdr := HBoxContainer.new()
		hdr.add_theme_constant_override("separation", 12)
		vbox.add_child(hdr)
		var mode_lbl := Label.new()
		mode_lbl.theme_type_variation = &"HudTitle"
		mode_lbl.text = (
			"[WATCH-FOR · NO CURSOR]  %s" % id if is_watch else "[CLICK-TO-ACT]  %s" % id
		)
		mode_lbl.add_theme_color_override(
			"font_color", ChipDemoView.CORAL if is_watch else ChipDemoView.TEAL.darkened(0.2)
		)
		hdr.add_child(mode_lbl)

		var tip_lbl := Label.new()
		tip_lbl.theme_type_variation = &"HudSmall"
		tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tip_lbl.text = str(tips.get(id, ""))
		vbox.add_child(tip_lbl)

		var demo := ChipDemoView.new()
		demo.custom_minimum_size = Vector2(874.0, ChipDemoView.DEFAULT_HEIGHT)
		demo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		demo.set_topic(id, tint)
		demo.set_phase(phase_val, true)
		vbox.add_child(demo)

		var steps_row := HBoxContainer.new()
		steps_row.add_theme_constant_override("separation", 12)
		vbox.add_child(steps_row)
		var captions := ChipDemoView.step_captions(id)
		for s in 3:
			var step_lbl := Label.new()
			step_lbl.theme_type_variation = &"HudHint"
			step_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var cur := "cursor" if ChipDemoView.step_has_cursor(id, s) else "no-cursor"
			step_lbl.text = "Step %d (%s): %s" % [s + 1, cur, captions[s]]
			steps_row.add_child(step_lbl)

		# Render Step 1 and Step 3 phases side-by-side underneath for motion inspection.
		var phases_lbl := Label.new()
		phases_lbl.theme_type_variation = &"HudHint"
		phases_lbl.text = "Step 1 (t=0.14) / Step 3 (t=0.82) miniature strip:"
		vbox.add_child(phases_lbl)
		var mini_row := HBoxContainer.new()
		mini_row.add_theme_constant_override("separation", 12)
		vbox.add_child(mini_row)
		for p in [0.14, 0.82]:
			var sub := ChipDemoView.new()
			sub.custom_minimum_size = Vector2(430.0, 96.0)
			sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			sub.set_topic(id, tint)
			sub.set_phase(p, true)
			mini_row.add_child(sub)

		grid.add_child(card)
	return grid


func _build_dialog_closeup(dialog_kind: String) -> IntroDialogue:
	var dlg: IntroDialogue
	if dialog_kind == "unlock":
		var guide := UnlockGuide.new()
		dlg = (
			IntroDialogue
			. new(
				tr("Your airport has grown"),
				"",
				UnlockGuide.BOX_HEIGHT,
				false,
				IntroDialogue.Speaker.TERMINAL_MANAGER,
				{
					"beats": [guide.body_for([2])],
					"chips": guide._family_chips([2]),
					"footer": tr("The clock goes on when you close this."),
				}
			)
		)
		guide.free()
	elif dialog_kind == "runway_first":
		dlg = (
			IntroDialogue
			. new(
				BigFirsts.title_text(),
				"",
				UnlockGuide.BOX_HEIGHT,
				false,
				IntroDialogue.Speaker.TERMINAL_MANAGER,
				{
					"beats": BigFirsts.beats_for([BigFirsts.RUNWAY]),
					"chips": BigFirsts.chips_for([BigFirsts.RUNWAY]),
					"footer": tr("The clock goes on when you close this."),
					"action_label": tr("Open Runway"),
				}
			)
		)
	elif dialog_kind == "incident_first":
		dlg = (
			IntroDialogue
			. new(
				BigFirsts.title_text(),
				"",
				UnlockGuide.BOX_HEIGHT,
				false,
				IntroDialogue.Speaker.TERMINAL_MANAGER,
				{
					"beats": BigFirsts.beats_for([BigFirsts.INCIDENT]),
					"chips": BigFirsts.chips_for([BigFirsts.INCIDENT]),
					"footer": tr("The clock goes on when you close this."),
				}
			)
		)
	else:
		var plan := {
			"flights":
			[
				{"flight": "AM-d2", "extra": 4, "departs": 60_000},
				{"flight": "BM-d2", "extra": 6, "departs": 66_000},
			],
			"total": 10,
			"until": 79_200,
		}
		var filled := IncidentCopy.fill(
			IncidentCatalogue.panel_copy(IncidentCatalogue.RUSH),
			{"kind": IncidentCatalogue.RUSH, "plan": plan},
			0,
			0
		)
		var parts := IncidentPanel.parts_for(filled, false)
		dlg = (
			IntroDialogue
			. new(
				filled["title"],
				"\n".join(parts["beats"]),
				IncidentPanel.BOX_HEIGHT,
				false,
				IntroDialogue.Speaker.TERMINAL_MANAGER,
				{
					"beats": parts["beats"],
					"chips": parts["chips"],
					"footer": parts["footer"],
				}
			)
		)
	return dlg


func _tooltip_lookup() -> Dictionary:
	var out := {}
	var intro := IntroDialogue.new()
	for entry in intro._intro_chips():
		out[str(entry.get("demo", ""))] = str(entry.get("tooltip", ""))
	intro.free()
	for entry in BigFirsts.chips_for(
		[BigFirsts.OPENING, BigFirsts.RUNWAY, BigFirsts.INCIDENT], "08:13"
	):
		out[str(entry.get("demo", ""))] = str(entry.get("tooltip", ""))
	var guide := UnlockGuide.new()
	for entry in guide._family_chips([2]):
		out[str(entry.get("demo", ""))] = str(entry.get("tooltip", ""))
	guide.free()
	var inc := (
		IncidentPanel
		. parts_for(
			{
				"title": "Holiday rush tomorrow",
				"body":
				(
					"Extra flyers arrive tomorrow.\nReward: extra passenger fees.\n"
					+ "If it fails: queues grow and late passengers lower rating."
				),
			},
			false
		)
	)
	for entry: Dictionary in inc["chips"]:
		out[str(entry.get("demo", ""))] = str(entry.get("tooltip", ""))
	return out


func _verify_and_save(spec: Dictionary) -> bool:
	var file_name := str(spec["name"])
	var reason := _plate_problem(spec)
	if reason != "":
		printerr(reason)
		return false
	var img := _port.get_texture().get_image()
	if img == null or img.is_empty():
		printerr("PROBE_INVALID empty viewport image for %s" % file_name)
		return false
	if str(spec["kind"]) == "dialog":
		var dlg := _stage as IntroDialogue
		var center := Vector2i(dlg.chip_demo_view().get_global_rect().get_center())
		var px := img.get_pixelv(center)
		var bg := Color(0.20, 0.25, 0.30, 1.0)
		var delta_rgb := absf(px.r - bg.r) + absf(px.g - bg.g) + absf(px.b - bg.b)
		if delta_rgb < 0.12:
			printerr(
				"PROBE_INVALID demo pixels missing at %s (px=%s) for %s" % [center, px, file_name]
			)
			return false
	var abs_path := ProjectSettings.globalize_path("%s/%s" % [OUT_DIR, file_name])
	var err := img.save_png(abs_path)
	if err != OK:
		printerr("PROBE_INVALID save error %d for %s" % [err, abs_path])
		return false
	print("SAVED %s ok=1" % abs_path)
	return true


func _plate_problem(spec: Dictionary) -> String:
	var file_name := str(spec["name"])
	if not is_instance_valid(_stage):
		return "PROBE_INVALID missing stage for %s" % file_name
	var vp_rect := Rect2(Vector2.ZERO, Vector2(_port.size))
	if str(spec["kind"]) == "sheet":
		return _sheet_problem(file_name, vp_rect)
	return _dialog_problem(file_name, vp_rect)


func _sheet_problem(file_name: String, vp_rect: Rect2) -> String:
	var demos := _stage.find_children("*", "ChipDemoView", true, false)
	if demos.size() < 4:
		return "PROBE_INVALID expected >=4 demos on sheet %s, got %d" % [file_name, demos.size()]
	for node in demos:
		var d := node as ChipDemoView
		var r := d.get_global_rect()
		if not d.visible or r.size.x < 100.0 or r.size.y < 40.0 or not vp_rect.encloses(r):
			return "PROBE_INVALID sheet demo bounds %s for %s" % [r, file_name]
	return ""


func _dialog_problem(file_name: String, vp_rect: Rect2) -> String:
	var dlg := _stage as IntroDialogue
	var demo := dlg.chip_demo_view()
	var tip := dlg.chip_tip()
	var box_node := dlg.find_child("Box", true, false) as CanvasItem
	var box: Rect2 = dlg.part_rects()["box"]
	var demo_rect := demo.get_global_rect()
	var err := ""
	if box_node == null or box_node.modulate.a < 0.99:
		err = (
			"PROBE_INVALID translucent box alpha=%.2f for %s"
			% [box_node.modulate.a if box_node != null else -1.0, file_name]
		)
	elif not tip.visible or not demo.visible:
		err = "PROBE_INVALID hidden tip/demo for %s" % file_name
	elif demo_rect.size.x < 100.0 or demo_rect.size.y < 60.0:
		err = "PROBE_INVALID demo too small %s for %s" % [demo_rect, file_name]
	elif not vp_rect.encloses(box) or not box.grow(1.0).encloses(demo_rect):
		err = "PROBE_INVALID out of bounds box=%s demo=%s for %s" % [box, demo_rect, file_name]
	else:
		print(
			(
				"IN_FRAME %s topic=%s mode=%d phase=%.2f demo_rect=%s box=%s"
				% [
					file_name,
					demo.topic_id(),
					ChipDemoView.demo_mode(demo.topic_id()),
					demo.phase(),
					demo_rect,
					box
				]
			)
		)
	return err
