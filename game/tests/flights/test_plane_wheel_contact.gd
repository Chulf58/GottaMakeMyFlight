class_name TestPlaneWheelContact
extends GdUnitTestSuite
## Verifies all 5 aircraft models keep their nose and main tires cleanly seated
## on every airfield surface (runway, taxiways, site ramp, and stand) without
## sinking or hovering across LANDING, TAXI_IN, AT_STAND, TAXI_OUT, and TAKEOFF.

const Kit := preload("res://tests/airside/airside_props_kit.gd")
const STAND := {"exit": 4, "x": 21.5, "wall_z": -98.0}
const MIN_WHEEL_CLEAR_M := -0.015
const MAX_WHEEL_CLEAR_M := 0.025
const MAX_04A_MAIN_CLEAR_M := 0.045

var _airside: Airside


func before() -> void:
	_airside = Kit.airside_from_main()
	add_child(_airside)
	assert_bool(_airside.set_gate_stands({FlightSim.DEFAULT_GATE: STAND})).is_true()


func after() -> void:
	_airside.free()


func test_wheels_stay_seated_on_ground_surfaces_across_phases() -> void:
	var specs := {
		"tp_plane_03a": [PlaneClasses.SMALL, "Gotta Air", 0],
		"tp_plane_04a": [PlaneClasses.MEDIUM, "Meridian Air", 20],
		"tp_plane_05a": [PlaneClasses.MEDIUM, "Nordic Wing", 40],
		"tp_plane_06a": [PlaneClasses.LARGE, "Meridian Air", 60],
		"tp_plane_07a": [PlaneClasses.LARGE, "Nordic Wing", 80],
	}
	var wheel_rx := RegEx.create_from_string("_Wheels?_[FR]([._][LR])?$")
	for model: String in specs:
		var spec: Array = specs[model]
		var sim := auto_free(FlightSim.new()) as FlightSim
		sim.open_airport()
		if spec[0] == PlaneClasses.LARGE:
			sim.runway.size = Runway.LARGE
		elif spec[0] == PlaneClasses.MEDIUM:
			sim.runway.size = Runway.MEDIUM
		var terms := {
			"id": "W" + model.substr(9, 2),
			"airline": spec[1],
			"destination": "Oslo",
			"departure_minute": TestFlightContracts.bootstrap_minute() + int(spec[2]),
			"plane_size": spec[0],
			"booked_passengers": PlaneClasses.passenger_range(spec[0])[0],
			"fee_per_passenger": 20,
		}
		assert_bool(sim.accept_contract(terms)).is_true()
		var fid := ""
		for f in sim.flight_ids():
			if sim.flight_contract_id(f) == terms["id"]:
				fid = f
		var view := PlaneView.new()
		view.sim = sim
		view.clock = auto_free(SimClock.new()) as SimClock
		view.airside = _airside
		view.gate = sim.flight_gate(fid)
		add_child(view)
		view.set_process(false)
		var states := [
			FlightSim.State.LANDING,
			FlightSim.State.TAXI_IN,
			FlightSim.State.AT_STAND,
			FlightSim.State.TAXI_OUT,
		]
		for state in states:
			var t0 := sim.state_start(fid, state)
			var t1 := sim.state_start(fid, state + 1)
			for frac in [0.02, 0.25, 0.5, 0.75, 0.98]:
				var tick := int(lerpf(float(t0), float(t1), frac))
				sim.tick = tick + 1
				view.clock.alpha = 0.0
				view.update_pose()
				var mdl := view.get_node("Pivot").get_child(0) as Node3D
				var gaps := _wheel_gaps(mdl, wheel_rx, sim.runway.size)
				for key: String in gaps:
					var gap: float = gaps[key]
					var max_lim := (
						MAX_04A_MAIN_CLEAR_M
						if (model == "tp_plane_04a" and key.contains("_R"))
						else MAX_WHEEL_CLEAR_M
					)
					var msg := "%s state=%d frac=%.2f %s gap=%.4f" % [model, state, frac, key, gap]
					assert_float(gap).override_failure_message(msg).is_greater_equal(
						MIN_WHEEL_CLEAR_M
					)
					if state == FlightSim.State.LANDING and frac < 0.35 and key.contains("_F"):
						assert_float(gap).override_failure_message(msg).is_greater(0.0)
					else:
						assert_float(gap).override_failure_message(msg).is_less_equal(max_lim)
		# Dense ramp-crossing samples across both 4 m ramps (z in [-214,-210] and [-306,-302]).
		var site_ramp_hits := 0
		var runway_ramp_hits := 0
		for taxi_state in [FlightSim.State.TAXI_IN, FlightSim.State.TAXI_OUT]:
			var t0 := sim.state_start(fid, taxi_state)
			var t1 := sim.state_start(fid, taxi_state + 1)
			for step in 161:
				var frac := float(step) / 160.0
				sim.tick = int(lerpf(float(t0), float(t1), frac)) + 1
				view.clock._accumulator = 0.0
				view.update_pose()
				var pz := view.position.z
				var in_site := pz >= -232.0 and pz <= -196.0
				var in_runway := pz >= -326.0 and pz <= -294.0
				if not in_site and not in_runway:
					continue
				if in_site:
					site_ramp_hits += 1
				if in_runway:
					runway_ramp_hits += 1
				var mdl := view.get_node("Pivot").get_child(0) as Node3D
				var gaps := _wheel_gaps(mdl, wheel_rx, sim.runway.size)
				for key: String in gaps:
					var is_main := key.contains("Wheel_R") or key.contains("Wheels_R")
					var max_lim := (
						MAX_04A_MAIN_CLEAR_M
						if (model == "tp_plane_04a" and is_main)
						else MAX_WHEEL_CLEAR_M
					)
					var msg := (
						"%s ramp state=%d z=%.2f %s gap=%.4f"
						% [model, taxi_state, pz, key, gaps[key]]
					)
					assert_float(gaps[key]).override_failure_message(msg).is_between(
						MIN_WHEEL_CLEAR_M, max_lim
					)
		assert_int(site_ramp_hits).is_greater(4)
		assert_int(runway_ramp_hits).is_greater(4)
		var to0 := sim.state_start(fid, FlightSim.State.TAKEOFF)
		var to1 := sim.state_start(fid, FlightSim.State.DEPARTED)
		var to_fracs := [0.02, 0.35, 0.50]
		if spec[0] != PlaneClasses.SMALL:
			to_fracs.append(0.65)
		for frac: float in to_fracs:
			sim.tick = int(lerpf(float(to0), float(to1), frac)) + 1
			view.clock._accumulator = 0.0
			view.update_pose()
			var mdl := view.get_node("Pivot").get_child(0) as Node3D
			var gaps := _wheel_gaps(mdl, wheel_rx, sim.runway.size)
			for key: String in gaps:
				var is_main := key.contains("Wheel_R") or key.contains("Wheels_R")
				var max_lim := (
					MAX_04A_MAIN_CLEAR_M
					if (model == "tp_plane_04a" and is_main)
					else MAX_WHEEL_CLEAR_M
				)
				var msg := "%s takeoff frac=%.2f %s gap=%.4f" % [model, frac, key, gaps[key]]
				assert_float(gaps[key]).override_failure_message(msg).is_greater_equal(
					MIN_WHEEL_CLEAR_M
				)
				if is_main or frac <= 0.35:
					assert_float(gaps[key]).override_failure_message(msg).is_less_equal(max_lim)
				else:
					assert_float(gaps[key]).override_failure_message(msg).is_greater(0.0)
		view.free()


func _wheel_gaps(mdl: Node3D, wheel_rx: RegEx, runway_size: String) -> Dictionary:
	var out := {}
	for mi: MeshInstance3D in mdl.find_children("*", "MeshInstance3D", true, false):
		if wheel_rx.search(String(mi.name)) == null or mi.mesh == null:
			continue
		var xf := mi.global_transform
		var min_y := INF
		var min_xz := Vector2.ZERO
		for s in mi.mesh.get_surface_count():
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v in verts:
				var w := xf * v
				if w.y < min_y:
					min_y = w.y
					min_xz = Vector2(w.x, w.z)
		var surface := _expected_surface_y(Vector3(min_xz.x, 0.0, min_xz.y), runway_size)
		out[String(mi.name)] = min_y - surface
	return out


func _expected_surface_y(at: Vector3, runway_size: String) -> float:
	var site_y := PlaneView.ground_height_at(at)
	if site_y > 0.0:
		return site_y
	var half_x := Runway.length_m(runway_size) * 0.5
	var south := Airside.runway_south()
	var north := south - Runway.WIDTH_M
	var flat := Vector2(at.x, at.z)
	var outside := flat.distance_to(flat.clamp(Vector2(-half_x, north), Vector2(half_x, south)))
	return Runway.TOP_Y * clampf(1.0 - outside / PlaneView.PAVING_RAMP_M, 0.0, 1.0)
