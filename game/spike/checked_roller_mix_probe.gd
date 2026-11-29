extends SceneTree
## Windowed Vulkan probe for decision f86c66c6:
##   1. checking_pull.png   - close-up of checking passenger pulling color-matched checked roller
##   2. checkin_handoff.png - close-up at check-in desk mid-handoff onto belt
##   3. airport_mix.png     - group of departing passengers (60% checking vs 40% non-checking)
##
## Run (one windowed Godot run at a time):
##   tools/godot.sh --display-driver windows --rendering-driver vulkan --audio-driver Dummy \
##     --path game -s res://spike/checked_roller_mix_probe.gd

const StarterFlight := preload("res://spike/starter_flight.gd")
const PlateSight := preload("res://spike/plate_sight.gd")
const OUT_DEFAULT := "C:/Users/chulf/Gotta-make-my-flight/tools/blender/out/checked_roller_mix"
const MARGIN_PX := 8.0
const LIMIT_TICKS := 3500
const GRIP_LIMIT_M := 0.03
const WHEEL_LIMIT_M := 0.015

var _seed := 0
var _out_dir := OUT_DEFAULT
var _failed := false
var _main: Node3D
var _clock: SimClock
var _mode: BuildMode
var _sim: PassengerSim
var _bags: BaggageSim
var _views: PassengerViews
var _cam: Camera3D
var _offset := Vector2i.ZERO
var _saved := 0
var _sheets: Array[Image] = []
var _max_pull_grip := 0.0
var _max_handoff_grip := 0.0
var _max_wheel_err := 0.0
var _pull_samples := 0
var _handoff_samples := 0
var _color_matches := 0


func _initialize() -> void:
	_seed = randi()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			_seed = int(arg.get_slice("=", 1))
		elif arg.begins_with("--out="):
			_out_dir = arg.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	print("PROBE sim_seed=%d out_dir=%s" % [_seed, _out_dir])
	_run.call_deferred()


func _run() -> void:
	if await _boot():
		await _run_mix()
	if not _sheets.is_empty():
		_save_image(_contact_sheet(_sheets), "contact_sheet.png")
	print(
		(
			(
				"PROBE done saved=%d failed=%s pull_samples=%d max_pull_grip_m=%.4f "
				+ "handoff_samples=%d max_handoff_grip_m=%.4f max_wheel_err_m=%.4f color_matches=%d"
			)
			% [
				_saved,
				_failed,
				_pull_samples,
				_max_pull_grip,
				_handoff_samples,
				_max_handoff_grip,
				_max_wheel_err,
				_color_matches,
			]
		)
	)
	var ok := (
		not _failed
		and _saved >= 3
		and _pull_samples > 0
		and _handoff_samples > 0
		and _color_matches > 0
		and _max_pull_grip <= GRIP_LIMIT_M
		and _max_handoff_grip <= GRIP_LIMIT_M
		and _max_wheel_err <= WHEEL_LIMIT_M
	)
	quit(0 if ok else 1)


func _boot() -> bool:
	_main = (load("res://main/main.tscn") as PackedScene).instantiate()
	_clock = _main.get_node("SimClock") as SimClock
	_clock.seed_rng(_seed)
	(_main.get_node("BuildMode") as BuildMode).starter_shell = false
	root.add_child(_main)
	_clock.set_process(false)
	_clock.set_paused(false)
	await _frames(3)
	_mode = _main.get_node("BuildMode") as BuildMode
	_mode.set_process(false)
	_mode.set_tool(BuildMode.Tool.NONE)
	(_mode.get_node("Ghost") as Node3D).visible = false
	_sim = _main.get_node("PassengerSim") as PassengerSim
	_bags = _main.get_node("BaggageSim") as BaggageSim
	_views = _main.get_node("PassengerViews") as PassengerViews
	var rig := _main.get_node("TycoonCamera") as Node
	rig.set_process(false)
	rig.set_physics_process(false)
	ReferenceTerminal.build(_mode.grid)
	_offset = ReferenceTerminal.offset_on(_mode.grid)
	_connect_desk2()
	if not StarterFlight.add_gate_desk(_mode.grid):
		_invalid("gate desk refused")
		return false
	(_mode.get_node("BuildView") as BuildView).refresh(_mode.grid)
	await _frames(4)
	var staff := _main.get_node("Staff") as StaffSim
	var hired := StarterFlight.hire_per_station(_sim, staff)
	var doors := StarterFlight.advance_until_open(
		_clock, _main.get_node("FlightSim") as FlightSim, staff
	)
	print(
		(
			"PROBE hired=%d doors=%d connected_bag_room=%s"
			% [hired, doors, _bags.has_connected_bag_room()]
		)
	)
	if hired == 0 or doors < 0 or not _bags.has_connected_bag_room():
		_invalid("airport did not open with connected bag room")
		return false
	for layer in _main.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	(_views.get_node("MissMarkers") as Node3D).visible = false
	_cam = Camera3D.new()
	_cam.fov = 38.0
	_cam.current = true
	_main.add_child(_cam)
	return true


func _connect_desk2() -> void:
	var room_rect := Rect2i(Vector2i(16, 13) + _offset, Vector2i(6, 3))
	assert(_mode.grid.apply(BuildEdit.place_room(room_rect, &"bag_room")).ok)
	for edit in (
		DoorPlacement
		. edits_for(
			_mode.grid,
			BuildEdit.place_object(&"baggage_bay_door", Vector2i(21, 13) + _offset, 1),
		)
	):
		assert(_mode.grid.apply(edit).ok)
	for seg in [
		[Vector2i(15, 10) + _offset, Vector2i(16, 10) + _offset],
		[Vector2i(16, 10) + _offset, Vector2i(16, 13) + _offset],
	]:
		var plan := BeltShaper.plan_line(_mode.grid, seg[0], seg[1], 0)
		assert(plan.result.ok)
		for applied in _mode.grid.apply_batch(plan.edits):
			assert(applied.ok)
	var cart := BuildEdit.place_object(&"baggage_cart", Vector2i(18, 14) + _offset, 0)
	assert(_mode.grid.apply(cart).ok)


func _spawn_mix() -> Dictionary:
	var flight := StarterFlight.first_flight()
	var ids: Array[int] = []
	var checking_case_id := 0
	var cabin_roller_id := 0
	var checking_total := 0
	for i in 12:
		var id := _sim.spawn_now(flight, i % 2)
		var p := _sim.get_passenger(id)
		p.shop_cooldown = 1000000
		p.cafe_cooldown = 1000000
		p.boredom = 0
		p.hunger = 0
		p.toilet_need = 0
		p.alarm = false
		p.liquids = false
		if Bag.passenger_checks_bag(id):
			checking_total += 1
			if checking_case_id == 0:
				p.carry_on = 1
				checking_case_id = id
			else:
				p.carry_on = i % 3
		elif cabin_roller_id == 0 and SecurityLooks.bag_kind(p, 0) == SecurityLooks.Kind.ROLLER:
			p.carry_on = 1
			cabin_roller_id = id
		else:
			p.carry_on = 1
		ids.append(id)
	# Keep looking if no non-checking passenger hit Kind.ROLLER in the 12 spawns.
	for _extra in 20:
		if cabin_roller_id > 0:
			break
		var id := _sim.spawn_now(flight, 0)
		var p := _sim.get_passenger(id)
		p.carry_on = 1
		p.shop_cooldown = 1000000
		p.cafe_cooldown = 1000000
		if (
			not Bag.passenger_checks_bag(id)
			and SecurityLooks.bag_kind(p, 0) == SecurityLooks.Kind.ROLLER
		):
			cabin_roller_id = id
			ids.append(id)
	var checked_500 := 0
	for id in range(1, 501):
		if Bag.passenger_checks_bag(id):
			checked_500 += 1
	print(
		(
			"PROBE mix spawned=%d checking=%d check_id=%d cabin_roller_id=%d share_500=%.1f%%"
			% [ids.size(), checking_total, checking_case_id, cabin_roller_id, checked_500 / 5.0]
		)
	)
	return {"ids": ids, "check_id": checking_case_id, "roller_id": cabin_roller_id}


func _run_mix() -> void:
	var mix := _spawn_mix()
	var ids: Array = mix["ids"]
	var check_id: int = mix["check_id"]
	var roller_id: int = mix["roller_id"]
	var props := _views.carry_on_props()
	var got_pull := false
	var got_handoff := false
	var got_mix := false
	var handoff_id := 0
	for _step in LIMIT_TICKS:
		for id in ids:
			var pax := _sim.get_passenger(id)
			if pax != null:
				pax.late = false
		_clock.advance(SimClock.STEP * 0.5)
		await _frames(1)
		_measure_metrics(ids, props)
		for id in ids:
			var p := _sim.get_passenger(id)
			if p == null:
				continue
			var b := _bags.bag_of_passenger(id)
			if b != null and b.color == p.checked_bag_color:
				_color_matches += 1
		if not got_pull and check_id > 0:
			var p := _sim.get_passenger(check_id)
			if (
				p != null
				and p.stage in [Passenger.Stage.TO_CHECKIN, Passenger.Stage.CHECKIN_QUEUE]
				and p.at.y <= 15 + _offset.y
			):
				var body := _views.node_for(check_id)
				var bag := _views.checked_bag_node_for(check_id)
				if body != null and bag != null:
					got_pull = await _capture_subject(
						"checking_pull.png",
						body,
						bag,
						[
							Vector3(-2.0, 1.45, 1.7),
							Vector3(2.0, 1.45, 1.7),
							Vector3(1.8, 1.65, -1.8),
							Vector3(-1.8, 1.65, -1.8),
							Vector3(-2.2, 1.75, 0.2),
							Vector3(2.2, 1.75, 0.2),
						],
					)
		if not got_mix and _step % 8 == 0 and roller_id > 0:
			var pr := _sim.get_passenger(roller_id)
			if (
				pr != null
				and (
					pr.stage
					in [
						Passenger.Stage.TO_CHECKIN,
						Passenger.Stage.CHECKIN_QUEUE,
						Passenger.Stage.CHECKIN,
						Passenger.Stage.TO_SECURITY,
						Passenger.Stage.SECURITY_QUEUE,
					]
				)
			):
				var checking_in_hall := 0
				var non_checking_in_hall := 0
				for pid in ids:
					var pc := _sim.get_passenger(pid)
					if (
						pc == null
						or _views.node_for(pid) == null
						or not _views.node_for(pid).visible
					):
						continue
					if Bag.passenger_checks_bag(pid):
						if (
							pc.stage
							in [
								Passenger.Stage.TO_CHECKIN,
								Passenger.Stage.CHECKIN_QUEUE,
								Passenger.Stage.CHECKIN,
							]
						):
							checking_in_hall += 1
					else:
						non_checking_in_hall += 1
				if checking_in_hall >= 1 and non_checking_in_hall >= 2:
					got_mix = await _capture_mix("airport_mix.png", ids)
		if not got_handoff:
			for id in ids:
				var p := _sim.get_passenger(id)
				if (
					p == null
					or not Bag.passenger_checks_bag(id)
					or p.stage != Passenger.Stage.CHECKIN
				):
					continue
				var u := CheckedSuitcaseViews.handoff_progress(_sim, p, _clock.tick + _clock.alpha)
				if u >= 0.50 and u <= 0.60:
					var body := _views.node_for(id)
					var bag := _views.checked_bag_node_for(id)
					if body != null and bag != null:
						got_handoff = await _capture_subject(
							"checkin_handoff.png",
							body,
							bag,
							[
								Vector3(1.8, 1.65, 1.6),
								Vector3(2.2, 1.9, 0.4),
								Vector3(1.75, 1.55, -1.6),
								Vector3(-1.8, 1.65, 1.7),
							],
						)
						if got_handoff:
							handoff_id = id
						break
		if got_pull and got_handoff and got_mix and handoff_id > 0 and _color_matches > 0:
			break
	if not (got_pull and got_handoff and got_mix):
		_invalid("missing plates pull=%s handoff=%s mix=%s" % [got_pull, got_handoff, got_mix])


func _measure_metrics(ids: Array, props: CarryOnProps) -> void:
	for id in ids:
		var p := _sim.get_passenger(id)
		var body := _views.node_for(id)
		var bag := _views.checked_bag_node_for(id)
		if p == null or body == null or bag == null or p.is_arriving():
			continue
		var held := props._held.get(id, {}) as Dictionary
		var ch := int(held.get("checked_hand", -1))
		if ch < 0:
			continue
		var top := bag.find_child("Pull_Top", true, false) as Node3D
		if top == null:
			continue
		var bar := top.global_transform * Vector3(0.0, 0.0, CarryOnProps.ROLLER_GRIP_PAST_TOP_M)
		var gap := bar.distance_to(props.grip_of(body, ch))
		var u := CheckedSuitcaseViews.handoff_progress(_sim, p, _clock.tick + _clock.alpha)
		if u <= 0.0:
			_pull_samples += 1
			_max_pull_grip = maxf(_max_pull_grip, gap)
			var axle := bag.global_transform * CarryOnProps.ROLLER_AXLE
			var werr := absf(axle.y - (body.global_position.y + CarryOnProps.ROLLER_AXLE.y))
			_max_wheel_err = maxf(_max_wheel_err, werr)
		elif bool(held.get("checked_holds", false)):
			_handoff_samples += 1
			_max_handoff_grip = maxf(_max_handoff_grip, gap)


func _capture_subject(name: String, body: Node3D, bag: Node3D, offsets: Array[Vector3]) -> bool:
	var focus := (body.global_position + bag.global_position) * 0.5 + Vector3(0.0, 0.72, 0.0)
	var points: Array[Vector3] = [
		body.global_position + Vector3(0.0, 0.1, 0.0),
		body.global_position + Vector3(0.0, 1.6, 0.0),
		bag.global_position,
	]
	var build_view := _mode.get_node("BuildView") as Node
	var owners: Array[Node] = [build_view, _views, _main.get_node("BaggageViews")]
	var holder := PlateSight.colliders(root, owners, {body: "body", bag: "bag"})
	await _frames(2)
	var space := _cam.get_world_3d().direct_space_state
	var bag_mi := bag.find_child("CarryRoller_Body", true, false) as MeshInstance3D
	var bag_aim := (
		bag_mi.global_transform * bag_mi.mesh.get_aabb().get_center()
		if bag_mi != null and bag_mi.mesh != null
		else bag.global_position + Vector3(0.0, 0.2, 0.0)
	)
	var chosen := false
	for off in offsets:
		_cam.global_position = focus + off
		_cam.look_at(focus, Vector3.UP)
		await _frames(2)
		if not _points_in_frame(points):
			continue
		var body_hit := (
			PlateSight
			. sight_lines(
				space,
				_cam.global_position,
				[
					body.global_position + Vector3(0.0, 0.45, 0.0),
					body.global_position + Vector3(0.0, 1.0, 0.0),
				],
				"body",
			)
		)
		var bag_hit := PlateSight.sight_lines(space, _cam.global_position, [bag_aim], "bag")
		if (
			(body_hit["blockers"] as Array).is_empty()
			and (bag_hit["blockers"] as Array).is_empty()
			and not (body_hit["on_subject"] as Array).is_empty()
			and not (bag_hit["on_subject"] as Array).is_empty()
		):
			chosen = true
			break
	holder.free()
	if not chosen:
		return false
	if not _in_frame(points, name):
		return false
	var view := root.get_viewport()
	var img := view.get_texture().get_image()
	_save_image(img, name)
	_sheets.append(img)
	_saved += 1
	return true


func _points_in_frame(points: Array[Vector3]) -> bool:
	var rect := root.get_viewport().get_visible_rect()
	var inner := rect.grow(-MARGIN_PX)
	for pt in points:
		if (pt - _cam.global_position).dot(-_cam.global_basis.z) <= _cam.near:
			return false
		if not inner.has_point(_cam.unproject_position(pt)):
			return false
	return true


func _capture_mix(name: String, ids: Array) -> bool:
	var visible_pts: Array[Vector3] = []
	var sum := Vector3.ZERO
	var count := 0
	for id in ids:
		var body := _views.node_for(id)
		if body != null and body.visible:
			var pos := body.global_position
			visible_pts.append(pos)
			visible_pts.append(pos + Vector3(0.0, 1.75, 0.0))
			sum += pos
			count += 1
	if count < 6:
		return false
	var center := sum / float(count)
	var framed := false
	for off in [
		Vector3(0.0, 9.5, 11.0),
		Vector3(0.0, 12.5, 14.5),
		Vector3(0.0, 16.0, 18.0),
		Vector3(0.0, 20.0, 22.5),
		Vector3(0.0, 25.0, 28.0),
	]:
		_cam.global_position = center + off
		_cam.look_at(center, Vector3.UP)
		await _frames(2)
		if _points_in_frame(visible_pts):
			framed = true
			break
	if not framed:
		return false
	var sample_pts: Array[Vector3] = []
	for k in mini(8, visible_pts.size()):
		sample_pts.append(visible_pts[k])
	if not _in_frame(sample_pts, name):
		return false
	var img := root.get_viewport().get_texture().get_image()
	_save_image(img, name)
	_sheets.append(img)
	_saved += 1
	return true


func _in_frame(points: Array[Vector3], label: String) -> bool:
	var rect := root.get_viewport().get_visible_rect()
	var inner := rect.grow(-MARGIN_PX)
	var coords: Array[String] = []
	for pt in points:
		if (pt - _cam.global_position).dot(-_cam.global_basis.z) <= _cam.near:
			_invalid("%s behind camera" % label)
			return false
		var px := _cam.unproject_position(pt)
		coords.append("(%.0f,%.0f)" % [px.x, px.y])
		if not inner.has_point(px):
			_invalid("%s out of frame %s in %s" % [label, px, inner])
			return false
	print("PLATE_IN_FRAME %s pts=%s" % [label, ", ".join(coords)])
	return true


func _save_image(img: Image, name: String) -> void:
	var path := _out_dir.path_join(name)
	var err := img.save_png(path)
	if err != OK:
		_invalid("failed saving %s err=%d" % [path, err])


func _contact_sheet(images: Array[Image]) -> Image:
	var w := 640
	var h := 360
	var cols := 2
	var rows := ceili(images.size() / float(cols))
	var sheet := Image.create(w * cols, h * rows, false, Image.FORMAT_RGBA8)
	sheet.fill(Color8(24, 26, 30))
	for i in images.size():
		var tile := images[i].duplicate() as Image
		if tile.get_format() != Image.FORMAT_RGBA8:
			tile.convert(Image.FORMAT_RGBA8)
		tile.resize(w, h, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(tile, Rect2i(0, 0, w, h), Vector2i((i % cols) * w, (i / cols) * h))
	return sheet


func _frames(count: int) -> void:
	for i in count:
		await process_frame
	await RenderingServer.frame_post_draw


func _invalid(msg: String) -> void:
	print("PROBE_INVALID ", msg)
	_failed = true
