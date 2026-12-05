class_name TestLandsideLanesOnRoad
extends GdUnitTestSuite
## Board 0169bc4b ("Cars drive over the grass and curb, not on the actual
## street"): a car driving any lane along the road keeps all four corners of
## its footprint on the drawn asphalt, never on a sidewalk, a kerb nose or the
## lawn. The asphalt is the airport site's Road mesh at road height (y 0.1, or
## 0.107 on paint), read as main.tscn places it at z -80: the through road
## runs the full width (x -43 to 43) between z -50.5 and -41.25, and the
## drop-off forecourt on the terminal side (z -58.5 to -50.5) is closed by kerb
## noses east of x 38.7 and west of x -38.7. Lanes that cross the far sidewalk
## into a car park are checked only on the road (z -43.5 and nearer the
## terminal); the climb onto the sidewalk is theirs by design. A berth path
## is checked at its middle and both sides (see its test for why).

const STARTER := preload("res://landside/starter_landside.tres")
const SITE_SCENE := preload("res://assets/buildings/tp_airport_site.glb")
const ROAD_EXT_SCENE := preload("res://assets/landside/landside_road_ext.glb")
## main.tscn's Airside/Terminal.
const SITE_AT := Vector3(0.0, 0.0, -80.0)
const AREA := Rect2(-608.0, -62.0, 1216.0, 24.0)
## A car's footprint about its origin: half its width and half its length.
## The landside models' boxes (LandsideViews' "box" meta) are 2.12 to 2.47 m
## wide with the mirrors and 4.99 to 5.20 m long; the body without mirrors
## is taken as 2.1 m wide, and the longest box rounded up.
const HALF_WIDTH := 1.05
const HALF_LENGTH := 2.6
## Asphalt is under this; the sidewalk tops are at 0.2.
const ROAD_TOP := 0.15
## The extended road ends here at the tunnel backstops.
const ROAD_END_X := 607.95
## Lot lanes are on the road while every corner is nearer the terminal than
## the far sidewalk's kerb (z -41.26).
const LOT_LANE_MAX_Z := -43.5
## The far carriageway's asphalt runs to here (the far sidewalk's kerb).
const FAR_KERB_Z := -41.3
## A car running along a carriageway keeps this far from the centre line, so
## its side clears the dashes drawn on it.
const CENTRE_LINE_CLEARANCE := 1.35
const STEP_MM := 250

var _map: LandsideSurfaceMap


func before() -> void:
	_map = LandsideSurfaceMap.new(AREA)
	_map.add_scene(SITE_SCENE, Transform3D(Basis(), SITE_AT))
	for k in 5:
		var offset := float(k) * 113.0
		_map.add_scene(ROAD_EXT_SCENE, Transform3D(Basis(), Vector3(43.0 + offset, 0.0, -46.0)))
		_map.add_scene(
			ROAD_EXT_SCENE, Transform3D(Basis(Vector3.UP, PI), Vector3(-43.0 - offset, 0.0, -46.0))
		)


func test_every_car_on_a_road_lane_has_its_corners_on_the_asphalt() -> void:
	var off: Array[String] = []
	var checked := _check("road_in", STARTER.road_in, INF, HALF_LENGTH, off)
	checked += _check("road_out", STARTER.road_out, INF, HALF_LENGTH, off)
	for i in STARTER.lots.size():
		var lot: LandsideLotSpot = STARTER.lots[i]
		checked += _check("lot %d access" % i, lot.access, LOT_LANE_MAX_Z, HALF_LENGTH, off)
		checked += _check("lot %d exit" % i, lot.exit, LOT_LANE_MAX_Z, HALF_LENGTH, off)
		# The run east along the far carriageway is all road, to the kerb.
		var run := lot.exit.slice(lot.exit.size() - 2)
		checked += _check("lot %d exit run" % i, run, FAR_KERB_Z, HALF_LENGTH, off)
	print(
		"corners checked %d, off the asphalt %d, first: %s" % [checked, off.size(), off.slice(0, 8)]
	)
	assert_array(off).is_empty()
	# Control: the lanes were walked end to end (road_in alone is 50 m, 200
	# samples of four corners).
	assert_int(checked).is_greater(1500)


## A car pulling into or out of a curb berth keeps its middle, both sides and
## its nose and tail corners on the asphalt. On the old straight diagonal taper
## (4750 mm in, 1500 mm straight) the kerb-side nose corner of a 5.2 m car
## reached about 1 m over the kerb where the sidewalk is widened for the
## get-out points (berths 1 to 3, 6 and 7): 60 samples (board 5fb27ab3).
func test_every_car_on_a_berth_path_keeps_its_corners_on_the_asphalt() -> void:
	var paths := LandsidePaths.new(STARTER)
	var checked := 0
	var off: Array[String] = []
	var corners: Array[String] = []
	for i in paths.berth_path.size():
		checked += _check("berth %d" % i, paths.berth_path[i], INF, 0.0, off)
		checked += _check("berth %d" % i, paths.berth_path[i], INF, HALF_LENGTH, corners)
	print(
		(
			"berth corners checked %d, off the asphalt %d, first: %s"
			% [checked, off.size() + corners.size(), (off + corners).slice(0, 8)]
		)
	)
	assert_array(off).is_empty()
	assert_array(corners).is_empty()
	assert_int(checked).is_greater(2000)


func test_every_car_on_a_berth_path_clears_forecourt_bollards() -> void:
	var paths := LandsidePaths.new(STARTER)
	var bollards: Array[Vector2] = []
	var bollard_r := 0.15
	for spec in LandsideStreetDressing.prop_specs():
		if spec["kind"] == "bollard":
			var p: Vector3 = spec["pos"]
			bollards.append(Vector2(p.x, p.z))
			bollard_r = float((spec["half"] as Vector2).x)
	assert_int(bollards.size()).is_greater(10)
	var min_clear := INF
	var hits: Array[String] = []
	for i in paths.berth_path.size():
		var points := paths.berth_path[i]
		var total := LandsideDefinition.length_mm(points)
		for mm in range(0, total + 1, 100):
			var poly := _suv_footprint(points, mm)
			for corner in poly:
				for bp in bollards:
					var clear := corner.distance_to(bp) - bollard_r
					min_clear = minf(min_clear, clear)
					if clear < 0.04:
						hits.append(
							(
								"berth %d %dmm corner %s near bollard %s (%.3f m)"
								% [i, mm, corner, bp, clear]
							)
						)
	print("berth bollard min_clear=%.3f m hits=%s" % [min_clear, hits.slice(0, 4)])
	assert_array(hits).is_empty()
	assert_float(min_clear).is_greater_equal(0.04)


func test_every_airport_bus_on_a_bay_path_keeps_its_corners_on_the_asphalt() -> void:
	var paths := LandsidePaths.new(STARTER)
	var checked := 0
	var off: Array[String] = []
	checked += _check_bus_polyline("bus_road_in", paths.bus_road_in, off)
	checked += _check_bus_polyline("bus_road_out", paths.bus_road_out, off)
	for k in paths.bay_path.size():
		checked += _check_bus_polyline("bay %d" % k, paths.bay_path[k], off)
	print(
		(
			"bus full corners checked %d, off asphalt %d, first: %s"
			% [checked, off.size(), off.slice(0, 8)]
		)
	)
	assert_array(off).is_empty()
	assert_int(checked).is_greater(10000)


func test_airport_bus_never_overlaps_dwell_berth_cars() -> void:
	var paths := LandsidePaths.new(STARTER)
	var overlaps: Array[String] = []
	for k in paths.bay_path.size():
		var points := paths.bay_path[k]
		var total := paths.bay_end[k]
		for mm in range(0, total + 1, STEP_MM):
			var bus_poly := _bus_footprint(points, mm)
			for j in STARTER.berth_count():
				@warning_ignore("integer_division")
				if j / 2 == k:
					continue
				var at := STARTER.berth_position(j)
				var suv_poly: Array[Vector2] = [
					Vector2(at.x - 2.6, at.z - 1.202),
					Vector2(at.x + 2.6, at.z - 1.202),
					Vector2(at.x + 2.6, at.z + 1.202),
					Vector2(at.x - 2.6, at.z + 1.202),
				]
				if _polys_overlap(bus_poly, suv_poly):
					overlaps.append("bay %d %d mm overlaps berth %d SUV" % [k, mm, j])
	assert_array(overlaps).is_empty()


func test_moving_bus_and_car_never_overlap_on_road_in_or_road_out() -> void:
	var paths := LandsidePaths.new(STARTER)
	var gap := LandsideSim.BUS_CAR_GAP_MM
	var bus_in_len := LandsideDefinition.length_mm(paths.bus_road_in)
	var road_in_len := LandsideDefinition.length_mm(STARTER.road_in)
	var bus_out_len := LandsideDefinition.length_mm(paths.bus_road_out)
	var road_out_len := LandsideDefinition.length_mm(STARTER.road_out)
	var overlaps: Array[String] = []
	var checked := 0

	# 1. road_in: CAR trailing BUS and BUS trailing CAR at exact 11250 mm gap.
	for b_mm in range(0, bus_in_len + 1, STEP_MM):
		var c_mm := paths.bus_in_to_axis(b_mm) - gap
		if c_mm < 0 or c_mm > road_in_len:
			continue
		checked += 1
		if _polys_overlap(
			_bus_footprint(paths.bus_road_in, b_mm), _suv_footprint(STARTER.road_in, c_mm)
		):
			overlaps.append("road_in car@%d behind bus@%d" % [c_mm, b_mm])
	for c_mm in range(0, road_in_len + 1, STEP_MM):
		var b_mm := paths.axis_to_bus_in(c_mm - gap)
		if b_mm < 0 or b_mm > bus_in_len:
			continue
		checked += 1
		if _polys_overlap(
			_suv_footprint(STARTER.road_in, c_mm), _bus_footprint(paths.bus_road_in, b_mm)
		):
			overlaps.append("road_in bus@%d behind car@%d" % [b_mm, c_mm])

	# 2. road_out: BUS trailing CAR (from enter_axis + gap) and CAR trailing BUS at 11250 mm gap.
	var bus_enter_axis := paths.road_out_axis(0, true)
	for c_mm in range(bus_enter_axis + gap, road_out_len + 1, STEP_MM):
		var b_mm := paths.axis_to_road_out(c_mm - gap, true)
		if b_mm < 0 or b_mm > bus_out_len:
			continue
		checked += 1
		if _polys_overlap(
			_suv_footprint(STARTER.road_out, c_mm), _bus_footprint(paths.bus_road_out, b_mm)
		):
			overlaps.append("road_out bus@%d behind car@%d" % [b_mm, c_mm])
	for b_mm in range(0, bus_out_len + 1, STEP_MM):
		var c_mm := paths.road_out_axis(b_mm, true) - gap
		if c_mm < 0 or c_mm > road_out_len:
			continue
		checked += 1
		if _polys_overlap(
			_bus_footprint(paths.bus_road_out, b_mm), _suv_footprint(STARTER.road_out, c_mm)
		):
			overlaps.append("road_out car@%d behind bus@%d" % [c_mm, b_mm])

	assert_array(overlaps).is_empty()
	assert_int(checked).is_greater(1800)


func test_leaving_bus_on_bay_path_never_overlaps_road_out_car() -> void:
	var sim: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(sim.use_definition(STARTER)).is_true()
	assert_bool(sim.build_curb(0)).is_true()
	assert_bool(sim.build_curb(1)).is_true()
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var overlaps: Array[String] = []
	var checked := 0

	# Sweep bay 0 (starter), bay 1 (bay_0), and BUS_STOP leaving BUS vs CAR on road_out.
	var starts: Array[int] = [0, 2000, 6000, 10000, 14000]
	for bay in [0, 1, -1]:
		for start_car_mm in starts:
			sim.use_definition(STARTER)
			sim.build_curb(0)
			sim.build_curb(1)
			var car_id := sim.add_vehicle(
				LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, [] as Array[int]
			)
			var car := sim.get_vehicle(car_id)
			car.lane = LandsideVehicle.Lane.ROAD_OUT
			car.pos_mm = start_car_mm
			var bus_id := sim.add_vehicle(
				LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int], bay < 0
			)
			var bus := sim.get_vehicle(bus_id)
			if bay < 0:
				bus.lane = LandsideVehicle.Lane.BUS_STOP
				bus.pos_mm = sim.paths.bus_stop_stand
			else:
				bus.lane = LandsideVehicle.Lane.BERTH
				bus.stop = bay * 2
				bus.pos_mm = sim.paths.bay_stand[bay]
			bus.stage = LandsideVehicle.Stage.LEAVE
			sim._rederive()

			for t in 180:
				sim.step(t, true, rng)
				var c_now := sim.get_vehicle(car_id)
				var b_now := sim.get_vehicle(bus_id)
				if c_now == null or b_now == null:
					break
				checked += 1
				var c_poly := _suv_footprint(
					sim.paths.path(c_now.lane, c_now.lot, c_now.stop, false), c_now.pos_mm
				)
				var b_poly := _bus_footprint(
					sim.paths.path(b_now.lane, b_now.lot, b_now.stop, true), b_now.pos_mm
				)
				if _polys_overlap(c_poly, b_poly):
					overlaps.append(
						(
							"bay %d start=%d t=%d bus@%d(%d) car@%d"
							% [bay, start_car_mm, t, b_now.pos_mm, b_now.lane, c_now.pos_mm]
						)
					)

	assert_array(overlaps).is_empty()
	assert_int(checked).is_greater(1000)


func test_bus_stop_path_keeps_all_four_corners_on_asphalt_and_clears_berths() -> void:
	var paths := LandsidePaths.new(STARTER)
	assert_bool(paths.bus_stop_path.is_empty()).is_false()
	var off: Array[String] = []
	var checked := _check_bus_polyline("bus_stop_path", paths.bus_stop_path, off)
	print(
		(
			"bus_stop_path corners checked %d, off asphalt %d, first: %s"
			% [checked, off.size(), off.slice(0, 8)]
		)
	)
	assert_array(off).is_empty()
	assert_int(checked).is_greater(2000)
	var overlaps: Array[String] = []
	for mm in range(0, paths.bus_stop_end + 1, STEP_MM):
		var bus_poly := _bus_footprint(paths.bus_stop_path, mm)
		for j in STARTER.berth_count():
			var at := STARTER.berth_position(j)
			var suv_poly: Array[Vector2] = [
				Vector2(at.x - 2.6, at.z - 1.202),
				Vector2(at.x + 2.6, at.z - 1.202),
				Vector2(at.x + 2.6, at.z + 1.202),
				Vector2(at.x - 2.6, at.z + 1.202),
			]
			if _polys_overlap(bus_poly, suv_poly):
				overlaps.append("bus_stop %d mm overlaps berth %d SUV" % [mm, j])
	assert_array(overlaps).is_empty()


func test_road_out_passing_lane_clears_bus_stopped_at_bus_stop() -> void:
	var paths := LandsidePaths.new(STARTER)
	var bus_poly := _bus_footprint(paths.bus_stop_path, paths.bus_stop_stand)
	var out_len := LandsideDefinition.length_mm(STARTER.road_out)
	var road_overlaps: Array[String] = []
	for mm in range(0, out_len + 1, 250):
		var at := LandsideDefinition.point_at(STARTER.road_out, mm)
		if at.x < -50.0:
			break
		var car_poly := _suv_footprint(STARTER.road_out, mm)
		if _polys_overlap(car_poly, bus_poly):
			road_overlaps.append("road_out x=%.2f z=%.2f mm=%d" % [at.x, at.z, mm])
	assert_array(road_overlaps).is_empty()

	var berth0_overlaps: Array[String] = []
	for mm in range(paths.berth_stand[0], paths.berth_end[0] + 1, 250):
		var car_poly := _suv_footprint(paths.berth_path[0], mm)
		if _polys_overlap(car_poly, bus_poly):
			berth0_overlaps.append("berth0 mm=%d" % mm)
	assert_array(berth0_overlaps).is_empty()

	# CurbBay0 berth 1 physically crosses x in [-22.0, -18.5] where north kerb prevents
	# pulling south earlier; _merge_clear() gates berth 1 while BUS_STOP holds a bus,
	# leaving berth 0 unblocked and runtime overlaps at 0.
	var sim: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(sim.use_definition(STARTER)).is_true()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var bus_id := sim.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int], true
	)
	var bus := sim.get_vehicle(bus_id)
	bus.lane = LandsideVehicle.Lane.BUS_STOP
	bus.pos_mm = sim.paths.bus_stop_stand
	bus.stage = LandsideVehicle.Stage.DWELL
	bus.stage_tick = 0
	var c0_id := sim.add_vehicle(
		LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, [] as Array[int]
	)
	var c0 := sim.get_vehicle(c0_id)
	c0.lane = LandsideVehicle.Lane.BERTH
	c0.stop = 0
	c0.pos_mm = sim.paths.berth_stand[0]
	c0.stage = LandsideVehicle.Stage.DWELL
	c0.stage_tick = -LandsideSim.DWELL_TICKS
	var c1_id := sim.add_vehicle(
		LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, [] as Array[int]
	)
	var c1 := sim.get_vehicle(c1_id)
	c1.lane = LandsideVehicle.Lane.BERTH
	c1.stop = 1
	c1.pos_mm = sim.paths.berth_stand[1]
	c1.stage = LandsideVehicle.Stage.DWELL
	c1.stage_tick = -LandsideSim.DWELL_TICKS
	sim._rederive()

	sim.step(1, true, rng)
	assert_int(c0.stage).is_equal(LandsideVehicle.Stage.LEAVE)
	assert_int(c1.stage).is_equal(LandsideVehicle.Stage.DWELL)
	var runtime_overlaps: Array[String] = []
	for t in range(2, 800):
		sim.step(t, true, rng)
		var b_now := sim.get_vehicle(bus_id)
		var c1_now := sim.get_vehicle(c1_id)
		if b_now == null or c1_now == null:
			continue
		if _polys_overlap(
			_bus_footprint(sim.paths.path(b_now.lane, b_now.lot, b_now.stop, true), b_now.pos_mm),
			_suv_footprint(
				sim.paths.path(c1_now.lane, c1_now.lot, c1_now.stop, false), c1_now.pos_mm
			)
		):
			runtime_overlaps.append("t=%d" % t)
	assert_array(runtime_overlaps).is_empty()
	assert_object(sim.get_vehicle(c1_id)).is_null()


func _check_bus_polyline(label: String, points: PackedVector3Array, off: Array[String]) -> int:
	var checked := 0
	var total := LandsideDefinition.length_mm(points)
	for mm in range(0, total + 1, STEP_MM):
		var at := LandsideDefinition.point_at(points, mm)
		var fwd := LandsideDefinition.heading_at(points, mm)
		var side := Vector3(fwd.z, 0.0, -fwd.x)
		for s in [-1.467, 1.857]:
			for f in [-6.650, 6.657]:
				var corner: Vector3 = at + side * s + fwd * f
				if absf(corner.x) > ROAD_END_X:
					continue
				checked += 1
				var top := _map.top(corner)
				if (
					not (top[1] in ["Road", "Road_Ext", "Road_Ext_Dashes"])
					or float(top[0]) >= ROAD_TOP
				):
					off.append(
						(
							"%s %d mm corner (%.2f, %.2f) on %s %.3f"
							% [label, mm, corner.x, corner.z, top[1], top[0]]
						)
					)
	return checked


static func _bus_footprint(points: PackedVector3Array, mm: int) -> Array[Vector2]:
	return _obb_footprint(points, mm, -1.467, 1.857, -6.650, 6.657)


static func _suv_footprint(points: PackedVector3Array, mm: int) -> Array[Vector2]:
	return _obb_footprint(points, mm, -1.202, 1.202, -2.508, 2.692)


static func _obb_footprint(
	points: PackedVector3Array, mm: int, s0: float, s1: float, f0: float, f1: float
) -> Array[Vector2]:
	var at := LandsideDefinition.point_at(points, mm)
	var fwd := LandsideDefinition.heading_at(points, mm)
	var side := Vector3(fwd.z, 0.0, -fwd.x)
	var out: Array[Vector2] = []
	for pair in [[s0, f0], [s1, f0], [s1, f1], [s0, f1]]:
		var c := at + side * float(pair[0]) + fwd * float(pair[1])
		out.append(Vector2(c.x, c.z))
	return out


static func _polys_overlap(a: Array[Vector2], b: Array[Vector2]) -> bool:
	for poly in [a, b]:
		for i in poly.size():
			var p1: Vector2 = poly[i]
			var p2: Vector2 = poly[(i + 1) % poly.size()]
			var axis := Vector2(-(p2.y - p1.y), p2.x - p1.x)
			var a_min := INF
			var a_max := -INF
			for p in a:
				var d := p.dot(axis)
				a_min = minf(a_min, d)
				a_max = maxf(a_max, d)
			var b_min := INF
			var b_max := -INF
			for p in b:
				var d := p.dot(axis)
				b_min = minf(b_min, d)
				b_max = maxf(b_max, d)
			if a_max <= b_min or b_max <= a_min:
				return false
	return true


## The control: the old straight diagonal taper, rebuilt here from the berth
## positions, is found with corners over the kerb at the widened sidewalk
## (berths 1, 4 and 5: 36 samples).
func test_the_old_straight_taper_is_found_over_the_kerb() -> void:
	var paths := LandsidePaths.new(STARTER)
	var off: Array[String] = []
	for i in paths.berth_path.size():
		var road := STARTER.road_in
		var b := STARTER.berth_mm(i)
		var at := STARTER.berth_position(i)
		var dir := LandsideDefinition.heading_at(road, b)
		var old := LandsidePaths._prefix(road, b - 4750)
		old.append(at - dir * 1.5)
		old.append(at)
		old.append(at + dir * 1.5)
		old.append(LandsideDefinition.point_on(road, b + 4750))
		_check("old berth %d" % i, old, INF, HALF_LENGTH, off)
	print("old taper: corners off the asphalt %d, first: %s" % [off.size(), off.slice(0, 4)])
	assert_int(off.size()).is_greater_equal(30)


## Board 5fb27ab3: a car appears at a lane's start and vanishes at its end
## (road_in's start, road_out's end, a lot exit's end) with all four corners on
## the drawn road, not half on the lawn past the Road mesh's end at x +-43.
func test_a_car_at_a_lane_end_is_wholly_on_the_asphalt() -> void:
	var ends: Array = [
		[STARTER.road_in, 0],
		[STARTER.road_out, LandsideDefinition.length_mm(STARTER.road_out)],
	]
	for lot: LandsideLotSpot in STARTER.lots:
		ends.append([lot.exit, LandsideDefinition.length_mm(lot.exit)])
	var off: Array[String] = []
	for end: Array in ends:
		var points: PackedVector3Array = end[0]
		var at := LandsideDefinition.point_at(points, end[1])
		var fwd := LandsideDefinition.heading_at(points, end[1])
		var side := Vector3(fwd.z, 0.0, -fwd.x)
		for s in [-1.0, 1.0]:
			for f in [-1.0, 1.0]:
				var corner: Vector3 = at + side * s * HALF_WIDTH + fwd * f * HALF_LENGTH
				# 5 cm in from the mesh's edge, which a corner on it may graze.
				corner.x -= signf(corner.x) * 0.05
				var top := _map.top(corner)
				if (
					not (top[1] in ["Road", "Road_Ext", "Road_Ext_Dashes"])
					or float(top[0]) >= ROAD_TOP
				):
					off.append(
						"end %s corner (%.2f, %.2f) on %s" % [at, corner.x, corner.z, top[1]]
					)
	print("lane ends checked %d, off the asphalt %d: %s" % [ends.size() * 4, off.size(), off])
	assert_array(off).is_empty()


## Board 5fb27ab3: a lot exit's run east along the far carriageway keeps its
## car's side clear of the centre line's dashes (it ran at z -45, 1 m from the
## line at z -46, under the 1.05 m half width).
func test_a_lot_exit_runs_clear_of_the_centre_line() -> void:
	for lot: LandsideLotSpot in STARTER.lots:
		var run := lot.exit.slice(lot.exit.size() - 2)
		assert_float(run[0].z).is_equal(run[1].z)
		assert_float(run[0].x).is_less(run[1].x)
		var gap := absf(run[0].z - STARTER.centre_line_z)
		print("exit run z %.2f, %.2f m from the centre line" % [run[0].z, gap])
		assert_float(gap).is_greater_equal(CENTRE_LINE_CLEARANCE)
		# It is still on the far (eastbound) carriageway.
		assert_float(run[0].z).is_greater(STARTER.centre_line_z)


## The control: the lanes as they were before board 0169bc4b, road_in from
## (43, -55) and road_out to (-43, -55) straight along the forecourt line,
## are found with corners on the kerb noses and the lawn at both ends.
func test_the_old_forecourt_line_to_the_road_ends_is_found_off_the_asphalt() -> void:
	var off: Array[String] = []
	var old_in := PackedVector3Array([Vector3(43, 0.1, -55), Vector3(-4, 0.1, -55)])
	var old_out := PackedVector3Array([Vector3(-36, 0.1, -55), Vector3(-43, 0.1, -55)])
	var checked := _check("old road_in", old_in, INF, HALF_LENGTH, off)
	checked += _check("old road_out", old_out, INF, HALF_LENGTH, off)
	print(
		(
			"old lanes: corners checked %d, off the asphalt %d, first: %s"
			% [checked, off.size(), off.slice(0, 4)]
		)
	)
	assert_int(checked).is_greater(500)
	assert_int(off.size()).is_greater_equal(20)


## Samples `points` every STEP_MM; at each sample on the road (z at most
## `max_z`) checks the four footprint corners and appends each one off the
## asphalt to `off`. Returns how many corners it checked.
func _check(
	lane_name: String,
	points: PackedVector3Array,
	max_z: float,
	half_length: float,
	off: Array[String]
) -> int:
	var checked := 0
	var total := LandsideDefinition.length_mm(points)
	for mm in range(0, total + 1, STEP_MM):
		var at := LandsideDefinition.point_at(points, mm)
		var fwd := LandsideDefinition.heading_at(points, mm)
		var side := Vector3(fwd.z, 0.0, -fwd.x)
		for s in [-1.0, 1.0]:
			for f in [-1.0, 1.0]:
				var corner: Vector3 = at + side * s * HALF_WIDTH + fwd * f * half_length
				if absf(corner.x) > ROAD_END_X or at.z > max_z or corner.z > max_z:
					continue
				checked += 1
				var top := _map.top(corner)
				if (
					not (top[1] in ["Road", "Road_Ext", "Road_Ext_Dashes"])
					or float(top[0]) >= ROAD_TOP
				):
					off.append(
						(
							"%s %d mm corner (%.2f, %.2f) on %s %.3f"
							% [lane_name, mm, corner.x, corner.z, top[1], top[0]]
						)
					)
	return checked
