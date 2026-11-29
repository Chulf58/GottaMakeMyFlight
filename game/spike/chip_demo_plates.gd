extends SceneTree
## Windowed GPU plate capture proving dialog help chip hover-cue separation,
## animated 2D mini-demos inside ChipTip across IntroDialogue / BigFirsts /
## UnlockGuide, and visible multi-frame motion while paused.

const OUT_DIR := "res://../tools/blender/out/chip_demos"

var _port: SubViewport
var _step := 0
var _settle := 0
var _dialog: IntroDialogue
var _plates: Array[Dictionary] = []


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	paused = true
	_port = SubViewport.new()
	_port.size = Vector2i(1920, 1080)
	_port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_port)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.24, 0.30, 0.34, 1.0)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_port.add_child(backdrop)
	_plates = [
		{"name": "intro_staff_open.png", "kind": "intro", "chip": 2, "phase": -1.0},
		{"name": "intro_checkin_open.png", "kind": "intro", "chip": 0, "phase": -1.0},
		{"name": "opening_offers_open.png", "kind": "opening", "chip": 1, "phase": -1.0},
		{"name": "unlock_baggage_open.png", "kind": "unlock", "chip": 2, "phase": -1.0},
		{"name": "staff_t0.png", "kind": "intro", "chip": 2, "phase": 0.12},
		{"name": "staff_t1.png", "kind": "intro", "chip": 2, "phase": 0.48},
		{"name": "staff_t2.png", "kind": "intro", "chip": 2, "phase": 0.82},
	]
	_spawn_plate(0)


func _process(_delta: float) -> bool:
	if _settle > 0:
		_settle -= 1
		return false
	if _step >= _plates.size():
		return true
	var spec: Dictionary = _plates[_step]
	if not _verify_and_save(str(spec["name"])):
		quit(1)
		return true
	_step += 1
	if _step >= _plates.size():
		if is_instance_valid(_dialog):
			_dialog.queue_free()
		print("CHIP_DEMO_PLATES_OK count=%d" % _plates.size())
		return true
	_spawn_plate(_step)
	return false


func _spawn_plate(idx: int) -> void:
	if is_instance_valid(_dialog):
		_dialog.queue_free()
		_dialog = null
	var spec: Dictionary = _plates[idx]
	var kind := str(spec["kind"])
	if kind == "intro":
		_dialog = IntroDialogue.new()
	elif kind == "opening":
		_dialog = (
			IntroDialogue
			. new(
				BigFirsts.opening_title_text(),
				"",
				UnlockGuide.BOX_HEIGHT,
				false,
				IntroDialogue.Speaker.GOTTA_AIR,
				{
					"beats": BigFirsts.beats_for([BigFirsts.OPENING], "08:13"),
					"chips": BigFirsts.chips_for([BigFirsts.OPENING], "08:13"),
					"footer": tr("The clock goes on when you close this."),
					"action_label": tr("Open Offers"),
				}
			)
		)
	else:
		var guide := UnlockGuide.new()
		_dialog = (
			IntroDialogue
			. new(
				tr("Terminal expansion"),
				"",
				UnlockGuide.BOX_HEIGHT,
				false,
				IntroDialogue.Speaker.TERMINAL_MANAGER,
				{
					"beats":
					[tr("New builds unlocked: Cafe, Security lane, Baggage, Seats, Runway.")],
					"chips": guide._family_chips([2]),
					"footer": tr("The clock goes on when you close this."),
				}
			)
		)
		guide.free()
	_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	_port.add_child(_dialog)
	_dialog.finish_reveal()
	var chip_idx := int(spec["chip"])
	var btn := _dialog.chips_row().get_child(chip_idx) as Button
	if btn != null:
		btn.pressed.emit()
	var phase := float(spec["phase"])
	_dialog.chip_demo_view().set_phase(phase if phase >= 0.0 else 0.45, true)
	_settle = 16


func _verify_and_save(file_name: String) -> bool:
	var reason := _plate_problem(file_name)
	if reason != "":
		printerr(reason)
		return false
	var img := _port.get_texture().get_image()
	if img == null or img.is_empty():
		printerr("PROBE_INVALID empty viewport image for %s" % file_name)
		return false
	var abs_path := ProjectSettings.globalize_path("%s/%s" % [OUT_DIR, file_name])
	var err := img.save_png(abs_path)
	if err != OK:
		printerr("PROBE_INVALID save error %d for %s" % [err, abs_path])
		return false
	var demo := _dialog.chip_demo_view()
	var msg := "SAVED %s demo=%s topic=%s phase=%.2f"
	print(msg % [file_name, demo.get_global_rect(), demo.topic_id(), demo.phase()])
	return true


func _plate_problem(file_name: String) -> String:
	if not is_instance_valid(_dialog):
		return "PROBE_INVALID missing dialog for %s" % file_name
	var demo := _dialog.chip_demo_view()
	var tip := _dialog.chip_tip()
	var box: Rect2 = _dialog.part_rects()["box"]
	var vp_rect := Rect2(Vector2.ZERO, Vector2(_port.size))
	var demo_rect := demo.get_global_rect()
	if not tip.visible or not demo.visible:
		return "PROBE_INVALID hidden tip/demo for %s" % file_name
	if demo_rect.size.x < 100.0 or demo_rect.size.y < 60.0:
		return "PROBE_INVALID demo too small %s for %s" % [demo_rect, file_name]
	if not vp_rect.encloses(box) or not box.grow(1.0).encloses(demo_rect):
		return "PROBE_INVALID out of bounds box=%s demo=%s for %s" % [box, demo_rect, file_name]
	return ""
