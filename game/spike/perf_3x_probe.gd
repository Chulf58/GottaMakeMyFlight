extends SceneTree
## Headless profiling probe for 1x/2x/3x speed camera-pan performance with
## 40-50+ active passengers, check-in bags, security, cafe, gate, parked/active
## baggage cart, and landside traffic.
##
## Run from repo root:
##   tools/godot.sh --headless --audio-driver Dummy --path game \
##     -s res://spike/perf_3x_probe.gd -- [--seed=N]

const MAIN := "res://main/main.tscn"
const StarterFlight := preload("res://spike/starter_flight.gd")
const IntroClose := preload("res://spike/intro_close.gd")

const BAG_ROOM := Rect2i(15, 13, 3, 3)
const BELT_LINES := [
	[Vector2i(12, 10), Vector2i(12, 9)],
	[Vector2i(12, 9), Vector2i(16, 9)],
	[Vector2i(16, 9), Vector2i(16, 13)],
	[Vector2i(15, 10), Vector2i(15, 9)],
]
const CART_CELL := Vector2i(15, 14)
const CAFE_ROOM := Rect2i(6, 3, 4, 4)
const CAFE_COUNTER_CELL := Vector2i(7, 4)
const CAFE_TABLE_CELL := Vector2i(7, 6)

const FRAMES_PER_RUN := 360
const MIN_ACTIVE_PAX := 40
const TARGET_ACTIVE_PAX := 50
const PAN_STEP := Vector2(0.015, 0.008)
const HANG_LIMIT_MS := 60000

var _frames_per_run := FRAMES_PER_RUN
var _run_filter := PackedStringArray()
var _breakdown := false
var _seed := 0
var _guard := Thread.new()
var _mutex := Mutex.new()
var _beat_ms := 0
var _stage := "boot"
var _done := false

var _main: Node
var _clock: SimClock
var _flights: FlightSim
var _sim: PassengerSim
var _staff: StaffSim
var _desk: OfferDesk
var _build: BuildMode
var _camera: TycoonCamera
var _hud: PassengerHud
var _departures: Node
var _pax_views: PassengerViews
var _staff_views: StaffCharacters
var _bag_views: BaggageViews
var _land_views: LandsideViews
var _bus_view: BusView
var _save_game: SaveGame
var _base_snap := {}

var _phase := 0
var _runs: Array[Dictionary] = []
var _run_idx := 0
var _frame_in_run := 0
var _run_start_pos := Vector3.ZERO
var _run_pan_dist := 0.0
var _run_sim_ms: Array[float] = []
var _run_pax_ms: Array[float] = []
var _run_view_ms: Array[float] = []
var _run_hud_ms: Array[float] = []
var _run_frame_ms: Array[float] = []
var _run_ticks := 0
var _run_max_steps := 0
var _run_pax_sum := 0
var _run_spikes_33 := 0
var _run_spikes_50 := 0
var _results: Array[Dictionary] = []


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--frames="):
			_frames_per_run = maxi(1, int(arg.trim_prefix("--frames=")))
		elif arg.begins_with("--runs="):
			_run_filter = arg.trim_prefix("--runs=").split(",", false)
		elif arg == "--breakdown":
			_breakdown = true
	_beat("boot")
	_guard.start(_watch)
	_seed = IntroClose.seed_or_random()
	print(
		"PROBE world_seed=%d target_pax=%d frames=%d" % [_seed, TARGET_ACTIVE_PAX, _frames_per_run]
	)
	_main = load(MAIN).instantiate()
	_clock = _main.get_node("SimClock")
	_clock.seed_rng(_seed)
	_flights = _main.get_node("FlightSim")
	_sim = _main.get_node("PassengerSim")
	_staff = _main.get_node("Staff")
	_desk = _main.get_node("OfferDesk")
	_build = _main.get_node("BuildMode")
	_camera = _main.get_node("TycoonCamera")
	_hud = _main.get_node("PassengerHud")
	_departures = _hud.find_child("DeparturesBoard", true, false)
	_pax_views = _main.get_node("PassengerViews")
	_staff_views = _main.get_node("StaffCharacters")
	_bag_views = _main.get_node("BaggageViews")
	_land_views = _main.get_node("LandsideViews")
	_bus_view = _main.get_node("BusView")
	root.add_child(_main)
	current_scene = _main
	_clock.set_process(false)
	_clock.set_paused(true)


func _process(_delta: float) -> bool:
	_beat("phase=%d run=%d frame=%d tick=%d" % [_phase, _run_idx, _frame_in_run, _clock.tick])
	if _done:
		return true
	match _phase:
		0:
			_setup_world()
		1:
			_step_run()
	return _done


func _setup_world() -> void:
	_clock.set_process(false)
	_clock.set_paused(true)
	var intro_problem := IntroClose.close(_main)
	if intro_problem != "":
		_fail(intro_problem)
		return
	_hud.press_starter_terminal()
	var grid := _build.grid
	var offset := ReferenceTerminal.offset_on(grid)
	var hired := StarterFlight.hire_per_station(_sim, _staff)
	var open_tick := StarterFlight.advance_until_open(_clock, _flights, _staff)
	if hired < 2 or open_tick < 0:
		var gate := _main.get_node_or_null("AirportGate") as AirportGate
		var blocker_str := str(gate.unmet()) if gate != null else "no_gate_node"
		_fail(
			(
				"airport did not open (hired=%d open_tick=%d blocker=%s)"
				% [hired, open_tick, blocker_str]
			)
		)
		return
	var extra := 2
	for offset_min in [65, 110, 155, 200, 260]:
		var later_dep: int = open_tick + offset_min * GameCalendar.TICKS_PER_MINUTE
		var terms := {
			"id": "PERF%d" % extra,
			"airline": "Perf Air",
			"destination": "Berlin",
			"departure_minute": GameCalendar.minute_of_day(later_dep, _clock.epoch),
			"plane_size": "small",
			"booked_passengers": 24,
			"fee_per_passenger": 50,
		}
		if _flights.accept_problem(terms) == "":
			_flights.accept_contract(terms)
			extra += 1
			if extra > 6:
				break
	if not _build_terminal_extras(grid, offset):
		return
	_staff.hire(StaffMember.Role.SHOP)
	_staff.hire(StaffMember.Role.RAMP)
	_staff.hire(StaffMember.Role.CLEANER)

	_accept_all_offers()
	_clock.set_speed(3)
	_clock.set_paused(false)
	_spawn_crowd(60, _seed + 1)
	var warmup := 0
	var bag_sim := _main.get_node("BaggageSim") as BaggageSim
	while warmup < 1200:
		_beat("warmup step=%d tick=%d" % [warmup, _clock.tick])
		_accept_all_offers()
		_dismiss_modals()
		_clock.advance(SimClock.STEP)
		warmup += 1
		if (
			warmup >= 200
			and _sim.active_count() >= TARGET_ACTIVE_PAX
			and (not bag_sim.bags().is_empty() or warmup >= 450)
		):
			break
		if _sim.pending_spawns() < 15 and _sim.active_count() < TARGET_ACTIVE_PAX:
			_spawn_crowd(30, _seed + 2 + warmup)
	if _sim.active_count() < MIN_ACTIVE_PAX:
		var pax_list := _sim.passenger_ids()
		var sample := ""
		if not pax_list.is_empty():
			var p := _sim.get_passenger(pax_list[0])
			sample = "stage=%s stuck=%s" % [p.stage, p.stuck]
		_fail(
			(
				"active_pax=%d < %d (tick=%d pending=%d made=%d missed=%d flights=%s %s)"
				% [
					_sim.active_count(),
					MIN_ACTIVE_PAX,
					_clock.tick,
					_sim.pending_spawns(),
					_sim.made_count(),
					_sim.missed_count(),
					str(_flights.flight_ids()),
					sample,
				]
			)
		)
		return

	print(
		(
			"PROBE ready tick=%d active_pax=%d pax_views=%d bags=%d shuttles=%d vehicles=%d"
			% [
				_clock.tick,
				_sim.active_count(),
				_pax_views.active_count(),
				_main.get_node("BaggageSim").bags().size(),
				_main.get_node("BaggageSim").shuttles().size(),
				_main.get_node("LandsideSim").vehicle_ids().size(),
			]
		)
	)

	_save_game = _main.get_node_or_null("SaveGame") as SaveGame
	if _save_game != null:
		_clock.set_paused(true)
		_base_snap = _save_game.snapshot()
		if _base_snap.is_empty():
			_fail("base snapshot failed")
			return
	_isolate_processes()

	for speed in [1, 2, 3]:
		var label := "%dx_60hz" % speed
		if _run_filter.is_empty() or _run_filter.has(label):
			_runs.append({"speed": speed, "dt": 1.0 / 60.0, "label": label})
	for speed in [1, 2, 3]:
		var label := "%dx_3step" % speed
		if _run_filter.is_empty() or _run_filter.has(label):
			_runs.append({"speed": speed, "dt": SimClock.STEP, "label": label})
	if _runs.is_empty():
		_fail("no matching runs")
		return

	_begin_run(0)
	_phase = 1


func _isolate_processes() -> void:
	# Drive view/HUD _process explicitly so each phase is isolated cleanly.
	_clock.set_process(false)
	_pax_views.set_process(false)
	_staff_views.set_process(false)
	_bag_views.set_process(false)
	_land_views.set_process(false)
	_bus_view.set_process(false)
	_hud.set_process(false)
	if _departures != null:
		_departures.set_process(false)


func _begin_run(idx: int) -> void:
	_run_idx = idx
	_frame_in_run = 0
	if idx > 0 and _save_game != null and not _base_snap.is_empty():
		if not _save_game.load_world(_base_snap):
			_fail("load_world failed before run %d" % idx)
			return
		_isolate_processes()
	var cfg: Dictionary = _runs[idx]
	_clock.set_speed(int(cfg["speed"]))
	_clock.set_paused(false)
	_ensure_crowd()
	_camera.go_home()
	_run_start_pos = _camera.position
	_run_pan_dist = 0.0
	_run_sim_ms.clear()
	_run_pax_ms.clear()
	_run_view_ms.clear()
	_run_hud_ms.clear()
	_run_frame_ms.clear()
	_run_ticks = 0
	_run_max_steps = 0
	_run_pax_sum = 0
	_run_spikes_33 = 0
	_run_spikes_50 = 0


func _ensure_crowd() -> void:
	_accept_all_offers()
	if _sim.active_count() < TARGET_ACTIVE_PAX:
		if _imminent_spawns(30) < 20:
			_spawn_crowd(TARGET_ACTIVE_PAX - _sim.active_count() + 15, _seed + 10 + _run_idx)
		for _i in 240:
			_beat("ensure_crowd run=%d i=%d tick=%d" % [_run_idx, _i, _clock.tick])
			_dismiss_modals()
			_clock.advance(SimClock.STEP)
			if _imminent_spawns(30) < 10 and _sim.active_count() < TARGET_ACTIVE_PAX:
				_spawn_crowd(20, _seed + 20 + _i)
			if _sim.active_count() >= TARGET_ACTIVE_PAX:
				break


func _imminent_spawns(horizon := 30) -> int:
	var n := 0
	var limit := _clock.tick + horizon
	for entry: Dictionary in _sim._schedule:
		if int(entry["tick"]) > limit:
			break
		n += 1
	return n


func _spawn_crowd(count: int, seed_val: int) -> void:
	var best_fid := ""
	var best_close := -1
	for fid in _flights.flight_ids():
		if not _flights.is_doors_closed(fid):
			var close_tick := _flights.doors_close_tick(fid)
			if close_tick > best_close:
				best_close = close_tick
				best_fid = fid
	if best_fid == "":
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	for i in count:
		PassengerLifecycle.add_spawn(_sim, _clock.tick + 1 + i, best_fid, rng.randi_range(0, 1))


func _step_run() -> void:
	var cfg: Dictionary = _runs[_run_idx]
	var dt := float(cfg["dt"])
	if _clock.is_processing():
		_fail("SimClock._process is still active")
		return
	_accept_all_offers()
	_dismiss_modals()
	if _sim.active_count() + _imminent_spawns(30) < TARGET_ACTIVE_PAX + 10:
		_spawn_crowd(20, _seed + 100 + _run_idx * 1000 + _frame_in_run)

	var frame_t0 := Time.get_ticks_usec()
	var tick_before := _clock.tick
	var pax_total_before := _sim.tick_usec_total

	var sim_t0 := Time.get_ticks_usec()
	_clock.advance(dt)
	var sim_t1 := Time.get_ticks_usec()

	var steps := _clock.tick - tick_before
	_run_ticks += steps
	_run_max_steps = maxi(_run_max_steps, steps)
	var pax_usec := _sim.tick_usec_total - pax_total_before

	var view_t0 := Time.get_ticks_usec()
	_pax_views._process(dt)
	_staff_views._process(dt)
	_bag_views._process(dt)
	_land_views._process(dt)
	_bus_view._process(dt)
	var view_t1 := Time.get_ticks_usec()

	var hud_t0 := Time.get_ticks_usec()
	_hud._process(dt)
	if _departures != null:
		_departures._process(dt)
	var hud_t1 := Time.get_ticks_usec()
	if _breakdown and _frame_in_run == 10:
		var t_dep0 := Time.get_ticks_usec()
		_hud._departures_board._late_key = []
		_hud._departures_board._late_counts()
		var t_dep1 := Time.get_ticks_usec()
		_hud._alerts._scanned_tick = -1
		_hud._alerts._late_key = []
		_hud._alerts.refresh()
		var t_al1 := Time.get_ticks_usec()
		var t_goal0 := Time.get_ticks_usec()
		_hud._goals_card.sync()
		var t_goal1 := Time.get_ticks_usec()
		var own_us := 0
		var q_us := 0
		var late_n := 0
		var stages_late := {}
		SecurityForecast.begin_boundary(_sim)
		var t_k0 := Time.get_ticks_usec()
		var k_size := _sim.files.known(_sim).size()
		var known_us := Time.get_ticks_usec() - t_k0
		var rp0 := SecurityForecast.replays_played
		var sp0 := SecurityForecast.steps_played
		for pid in _sim.passenger_ids():
			var lp := _sim.get_passenger(pid)
			if lp == null or lp.is_done() or lp.is_arriving() or not lp.late:
				continue
			late_n += 1
			stages_late[lp.stage] = int(stages_late.get(lp.stage, 0)) + 1
			if StageKinds.leg(lp.stage) != StageKinds.Leg.VISIT:
				var o0 := Time.get_ticks_usec()
				var own := JourneyForecast.own_times(_sim, lp, _sim.tick, false)
				var o1 := Time.get_ticks_usec()
				own_us += o1 - o0
				if not own.is_empty():
					var q0 := Time.get_ticks_usec()
					_sim.files.queued(_sim, lp, own)
					q_us += Time.get_ticks_usec() - q0
		var rp := SecurityForecast.replays_played - rp0
		var sp := SecurityForecast.steps_played - sp0
		SecurityForecast.end_boundary()
		print(
			(
				(
					"HUD_BREAKDOWN tick=%d dep_vis=%s dep_late=%.2fms alerts=%.2fms "
					+ "goals=%.2fms late=%d sim_ms=%.2f pax_sim_ms=%.2f view_ms=%.2f "
					+ "known=%.2fms own=%.2fms queued=%.2fms k_sz=%d replays=%d steps=%d stages=%s"
				)
				% [
					_clock.tick,
					str(_hud._departures_board.is_panel_visible()),
					(t_dep1 - t_dep0) / 1000.0,
					(t_al1 - t_dep1) / 1000.0,
					(t_goal1 - t_goal0) / 1000.0,
					late_n,
					(sim_t1 - sim_t0) / 1000.0,
					pax_usec / 1000.0,
					(view_t1 - view_t0) / 1000.0,
					known_us / 1000.0,
					own_us / 1000.0,
					q_us / 1000.0,
					k_size,
					rp,
					sp,
					str(stages_late),
				]
			)
		)

	var pan_dir := 1.0 if (_frame_in_run / 90) % 2 == 0 else -1.0
	var cam_before := _camera.position
	_camera.pan(PAN_STEP * pan_dir)
	_run_pan_dist += _camera.position.distance_to(cam_before)

	var frame_t1 := Time.get_ticks_usec()

	var sim_ms := (sim_t1 - sim_t0) / 1000.0
	var pax_ms := pax_usec / 1000.0
	var view_ms := (view_t1 - view_t0) / 1000.0
	var hud_ms := (hud_t1 - hud_t0) / 1000.0
	var frame_ms := (frame_t1 - frame_t0) / 1000.0

	_run_sim_ms.append(sim_ms)
	_run_pax_ms.append(pax_ms)
	_run_view_ms.append(view_ms)
	_run_hud_ms.append(hud_ms)
	_run_frame_ms.append(frame_ms)
	_run_pax_sum += _sim.active_count()
	if frame_ms > 33.33:
		_run_spikes_33 += 1
	if frame_ms > 50.0:
		_run_spikes_50 += 1

	_frame_in_run += 1
	if _frame_in_run >= _frames_per_run:
		_finish_run()


func _finish_run() -> void:
	var cfg: Dictionary = _runs[_run_idx]
	var avg_pax := float(_run_pax_sum) / float(_frames_per_run)
	if avg_pax < float(MIN_ACTIVE_PAX):
		_fail("run %s active_pax_avg=%.1f < %d" % [cfg["label"], avg_pax, MIN_ACTIVE_PAX])
		return
	if _run_pan_dist <= 1.0:
		_fail("run %s camera moved only %.2f m <= 1.0 m" % [cfg["label"], _run_pan_dist])
		return

	var sorted := _run_frame_ms.duplicate()
	sorted.sort()
	var sim_avg := _mean(_run_sim_ms)
	var pax_avg := _mean(_run_pax_ms)
	var view_avg := _mean(_run_view_ms)
	var hud_avg := _mean(_run_hud_ms)
	var frame_avg := _mean(_run_frame_ms)
	var p50 := _percentile(sorted, 0.50)
	var p95 := _percentile(sorted, 0.95)
	var max_ms := float(sorted[sorted.size() - 1])
	var avg_ms_per_tick := _sum(_run_sim_ms) / maxf(1.0, float(_run_ticks))

	print(
		(
			(
				"PROBE_METRICS label=%s speed=%d dt=%.4f ticks=%d max_steps_in_frame=%d "
				+ "active_pax_avg=%.1f cam_pan_m=%.1f sim_advance_ms=%.3f pax_sim_ms=%.3f "
				+ "view_draw_ms=%.3f hud_ms=%.3f frame_ms=%.3f avg_ms_per_tick=%.3f "
				+ "p50_ms=%.3f p95_ms=%.3f max_ms=%.3f spikes_33ms=%d spikes_50ms=%d"
			)
			% [
				cfg["label"],
				int(cfg["speed"]),
				float(cfg["dt"]),
				_run_ticks,
				_run_max_steps,
				avg_pax,
				_run_pan_dist,
				sim_avg,
				pax_avg,
				view_avg,
				hud_avg,
				frame_avg,
				avg_ms_per_tick,
				p50,
				p95,
				max_ms,
				_run_spikes_33,
				_run_spikes_50,
			]
		)
	)
	_results.append({"label": cfg["label"], "frame_ms": frame_avg, "p95_ms": p95})

	if _run_idx + 1 < _runs.size():
		_begin_run(_run_idx + 1)
	else:
		print("PROBE_DONE seed=%d runs=%d" % [_seed, _results.size()])
		_finish(0)


func _accept_all_offers() -> void:
	var progressed := true
	while progressed:
		progressed = false
		for offer in _desk.board.open_offers():
			var id: String = offer["id"]
			if _flights.accept_problem(OfferBoard.terms_of(offer)) == "":
				if _desk.board.accept(id, _flights):
					progressed = true
					break


func _dismiss_modals() -> void:
	var save_game := _main.get_node_or_null("SaveGame") as SaveGame
	var ceremony: AwardsCeremony = save_game.awards_ceremony if save_game != null else null
	if ceremony == null:
		ceremony = _main.get_node_or_null("AwardsCeremony") as AwardsCeremony
	while ceremony != null and ceremony.is_open():
		ceremony.close()


static func _sum(values: Array[float]) -> float:
	var total := 0.0
	for v in values:
		total += v
	return total


static func _mean(values: Array[float]) -> float:
	return _sum(values) / maxf(1.0, float(values.size()))


static func _percentile(sorted: Array[float], q: float) -> float:
	if sorted.is_empty():
		return 0.0
	var idx := clampi(int(floor(q * float(sorted.size() - 1))), 0, sorted.size() - 1)
	return sorted[idx]


func _fail(reason: String) -> void:
	print("PROBE_INVALID %s" % reason)
	_finish(1)


func _finish(code: int) -> void:
	_mutex.lock()
	_done = true
	_mutex.unlock()
	if _guard.is_started():
		_guard.wait_to_finish()
	if _main != null:
		_main.queue_free()
	quit(code)


func _beat(stage: String) -> void:
	_mutex.lock()
	_beat_ms = Time.get_ticks_msec()
	_stage = stage
	_mutex.unlock()


func _watch() -> void:
	while true:
		OS.delay_msec(500)
		_mutex.lock()
		var done := _done
		var beat := _beat_ms
		var stage := _stage
		_mutex.unlock()
		if done:
			return
		var now := Time.get_ticks_msec()
		if now - beat > HANG_LIMIT_MS:
			print("PROBE_INVALID hang in stage '%s': %d ms since beat" % [stage, now - beat])
			OS.crash("perf 3x probe hung")


func _build_terminal_extras(grid: BuildGrid, offset: Vector2i) -> bool:
	var bag_rect := Rect2i(BAG_ROOM.position + offset, BAG_ROOM.size)
	var bag_res := RoomTool.mark(grid, bag_rect, &"bag_room", _build.wallet())
	var wall_res := grid.apply(BuildEdit.place_wall(Vector2i(15, 10) + offset, BuildGrid.Side.EAST))
	if not bag_res.ok or not wall_res.ok:
		_fail("baggage setup refused")
		return false
	_build.set_tool(BuildMode.Tool.BELT)
	for line in BELT_LINES:
		var belt_res := _build.lay_belt(line[0] + offset, line[1] + offset)
		if not belt_res.ok:
			_build.set_tool(BuildMode.Tool.NONE)
			_fail("belt layout refused: %s" % belt_res.reason_text())
			return false
	_build.set_tool(BuildMode.Tool.NONE)
	var cart_res := grid.apply(BuildEdit.place_object(&"baggage_cart", CART_CELL + offset, 0))
	var cafe_rect := Rect2i(CAFE_ROOM.position + offset, CAFE_ROOM.size)
	var cafe_res := RoomTool.mark(grid, cafe_rect, &"cafe", _build.wallet())
	var cafe_door := grid.apply(BuildEdit.remove_wall(Vector2i(9, 4) + offset, BuildGrid.Side.EAST))
	if not cart_res.ok or not cafe_res.ok or not cafe_door.ok:
		_fail("cart/cafe build refused")
		return false
	if not RepairPlan.has_working_path(grid, _sim.layout):
		_fail("layout has no working path")
		return false
	var counter_res := grid.apply(
		BuildEdit.place_object(&"cafe_counter", CAFE_COUNTER_CELL + offset, 0)
	)
	var table_res := grid.apply(BuildEdit.place_object(&"cafe_table", CAFE_TABLE_CELL + offset, 0))
	if not counter_res.ok or not table_res.ok:
		_fail("cafe furniture refused")
		return false
	var build_view := _build.get_node("BuildView") as BuildView
	build_view.refresh(grid)
	return true
