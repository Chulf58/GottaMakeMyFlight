class_name FlightPose
extends RefCounted
## Where a plane is and how it sits, as a pure function of a flight state, the
## progress through that state and the state's path. The plane's local +Z is
## its nose. Used by views only; the sim never reads it. The ground phases'
## distance and heading come from MovementPlan, which the sim may read, so a
## drawn plane is where the plan says; this file adds the pitch, the pushback
## swing and the sky poses.

const APPROACH_PITCH := deg_to_rad(-4.0)
const FLARE_PITCH := deg_to_rad(4.0)
const ROTATE_PITCH := deg_to_rad(7.5)
const CLIMB_PITCH := deg_to_rad(12.0)
const PUSHBACK_SWING_START := 0.3
## Share of PUSHBACK over which a self-taxiing plane pivots 180 degrees in
## place before rolling forward to the pushback end.
const SELF_TAXI_TURN_END := 0.4
## Share of the stand leg (StandPlacement.PUSHBACK_M from the stand point) over
## which model_position() drops the sideways part of a model's door shift:
## MovementPlan.fraction(PUSHBACK_SWING_START), so it is gone before the
## pushback swing begins.
const DOOR_ACROSS_SHARE := 0.216
## The ground phases, whose distance comes from a MovementPlan taxi plan.
const GROUND_STATES: Array[int] = [
	FlightSim.State.TAXI_IN, FlightSim.State.PUSHBACK, FlightSim.State.TAXI_OUT
]
## The sky phases views draw around a flight: the arrival lead-in that ends
## where APPROACH begins and the climb-out that begins where TAKEOFF ends. Each
## flies a flat track (Airside.lead_in_track, climb_out_track) whose height is
## the join's; above it the plane rises toward SKY_CEILING, leaving the join on
## the joining phase's pitch.
const SKY_CEILING := 120.0
## Span on either side of a point over which the sky heading is read.
const SKY_HEADING_SPAN := 2.0
## Span on either side of a point over which the turn rate is read for the
## bank, so the plane rolls into and out of a turn over about 2 * 20 m.
const BANK_SPAN := 20.0
## Bank in radians per radian of heading change per metre: a 160 m turn banks
## about 11 degrees.
const BANK_PER_TURN_RATE := 30.0
const MAX_BANK := deg_to_rad(20.0)


## MovementPlan.path_length(), kept here for the callers that read it here.
static func path_length(points: PackedVector3Array) -> float:
	return MovementPlan.path_length(points)


## MovementPlan.point_at(), kept here for the callers that read it here.
static func point_at(points: PackedVector3Array, distance: float) -> Vector3:
	return MovementPlan.point_at(points, distance)


## MovementPlan.exit_dir(), kept here for the callers that read it here.
static func exit_dir(points: PackedVector3Array) -> Vector3:
	return MovementPlan.exit_dir(points)


## The plane's transform `progress` (0 to 1) through `state` along `points`,
## entering with its nose along `entry_dir`. A ground state (GROUND_STATES)
## may take a MovementPlan `pause` ({"hold_s", "ticks"}) inside a state that
## lasts `budget` ticks: 0, the default, is the state's FlightSim.PHASE_TICKS.
## With no pause the budget does not matter. With `self_taxi` true, PUSHBACK
## pivots 180 degrees in place toward the pilot's right (away from the bridge
## and apron walk) then rolls forward to `points` end without reversing.
static func pose(
	state: int,
	progress: float,
	points: PackedVector3Array,
	entry_dir: Vector3,
	pause := {},
	budget := 0.0,
	self_taxi := false
) -> Transform3D:
	var t := clampf(progress, 0.0, 1.0)
	if state == FlightSim.State.PUSHBACK and self_taxi:
		var roll_t := clampf((t - SELF_TAXI_TURN_END) / (1.0 - SELF_TAXI_TURN_END), 0.0, 1.0)
		var roll_distance := _ground_distance(state, roll_t, points, pause, budget)
		var exit_heading := exit_dir(points)
		var heading := exit_heading
		if t < SELF_TAXI_TURN_END:
			var entry_yaw := _yaw_of(entry_dir)
			var delta := angle_difference(entry_yaw, _yaw_of(exit_heading))
			if absf(absf(delta) - PI) < 1e-3:
				delta = -PI
			var yaw := entry_yaw + delta * smoothstep(0.0, SELF_TAXI_TURN_END, t)
			heading = Vector3(sin(yaw), 0.0, cos(yaw))
		var self_basis := (
			Basis(Vector3.UP, _yaw_of(heading)) * Basis(Vector3.RIGHT, -_pitch(state, t))
		)
		return Transform3D(self_basis, point_at(points, roll_distance))
	var distance := 0.0
	if GROUND_STATES.has(state):
		distance = _ground_distance(state, t, points, pause, budget)
	else:
		if not pause.is_empty():
			push_error("FlightPose: a pause on state %d, which is not a ground state" % state)
		distance = path_length(points) * _distance_fraction(state, t)
	var heading := MovementPlan.heading_at(points, distance, entry_dir)
	if state == FlightSim.State.PUSHBACK:
		var swing := smoothstep(PUSHBACK_SWING_START, 1.0, t)
		var yaw := lerp_angle(_yaw_of(entry_dir), _yaw_of(exit_dir(points)), swing)
		heading = Vector3(sin(yaw), 0.0, cos(yaw))
	var basis := Basis(Vector3.UP, _yaw_of(heading)) * Basis(Vector3.RIGHT, -_pitch(state, t))
	return Transform3D(basis, point_at(points, distance))


## Where `model` sits under a ground `pose`: its local position, which
## PlaneView gives the model node, for the stand at `stand` whose parked plane
## faces `stand_dir`. On the stand point the model's front passenger door is
## where the stand's is (PlaneClasses.stand_offset). From StandPlacement.
## PUSHBACK_M away on, its box is centred on the pose point (PlaneModels
## "model_offset"), so it turns within its own swing radius and so within its
## class's swing square (board 13e98b04). In between, the shift follows the
## flat distance from the stand point: the sideways part goes within
## DOOR_ACROSS_SHARE of the leg, the part along the plane over the whole leg,
## easing at both ends. The shift is measured in the parked plane's frame, so
## the pushback turns the box about its own middle.
static func model_position(
	model: String, pose: Transform3D, stand: Vector3, stand_dir: Vector3
) -> Vector3:
	var centred: Vector3 = PlaneModels.PLANES[model]["model_offset"]
	var door := PlaneClasses.stand_offset(model) - centred
	var flat := Vector2(pose.origin.x - stand.x, pose.origin.z - stand.z)
	var leg := flat.length() / StandPlacement.PUSHBACK_M
	var along := 1.0 - smoothstep(0.0, 1.0, leg)
	var across := 1.0 - smoothstep(0.0, DOOR_ACROSS_SHARE, leg)
	var parked := Basis(Vector3.UP, _yaw_of(stand_dir))
	var shift := parked * Vector3(door.x * across, 0.0, door.z * along)
	return centred + pose.basis.inverse() * shift


## The arrival lead-in `distance` along its flat `track`. It ends on the
## track's last point at the approach pitch, descending.
static func lead_in_pose(track: PackedVector3Array, distance: float) -> Transform3D:
	var to_join := path_length(track) - distance
	return _sky_pose(track, distance, to_join, tan(-APPROACH_PITCH), -1.0)


## The climb-out `distance` along its flat `track`. It starts on the track's
## first point at the climb pitch.
static func climb_out_pose(track: PackedVector3Array, distance: float) -> Transform3D:
	return _sky_pose(track, distance, distance, tan(CLIMB_PITCH), 1.0)


## Height above a sky track's join `from_join` metres from it: rises from 0 on
## `join_slope` and eases toward SKY_CEILING. Returns (height, slope).
static func sky_rise(base_height: float, from_join: float, join_slope: float) -> Vector2:
	var room := SKY_CEILING - base_height
	if room <= 0.0:
		return Vector2.ZERO
	var fade := exp(-join_slope * maxf(from_join, 0.0) / room)
	return Vector2(room * (1.0 - fade), join_slope * fade)


## Flat unit heading along a sky track, read across SKY_HEADING_SPAN on either
## side, so it turns smoothly through the sampled arcs.
static func track_heading(track: PackedVector3Array, distance: float) -> Vector3:
	return MovementPlan.flat_dir(
		point_at(track, distance - SKY_HEADING_SPAN), point_at(track, distance + SKY_HEADING_SPAN)
	)


## Heading change in radians per metre around `distance` (positive turns the
## nose toward +X from +Z), read across BANK_SPAN on either side.
static func turn_rate(track: PackedVector3Array, distance: float) -> float:
	var length := path_length(track)
	var from := clampf(distance - BANK_SPAN, 0.0, length)
	var to := clampf(distance + BANK_SPAN, 0.0, length)
	if to <= from:
		return 0.0
	var turn := angle_difference(
		_yaw_of(track_heading(track, from)), _yaw_of(track_heading(track, to))
	)
	return turn / (to - from)


## Flat speed in metres per tick `progress` through `state` along `points`,
## when the state lasts `ticks`: what a sky phase must fly at to join it.
static func flat_speed(
	state: int, progress: float, points: PackedVector3Array, ticks: float
) -> float:
	if ticks <= 0.0:
		return 0.0
	var t := clampf(progress, 0.0, 1.0)
	var length := path_length(points)
	var distance := length * _distance_fraction(state, t)
	return _fraction_rate(state, t) * length / ticks * _flat_share(points, distance)


## Metres along `points` `t` (0 to 1) through ground state `state`, from its
## MovementPlan taxi plan. A pause whose plan MovementPlan.is_valid() refuses
## is reported and left out, so the plane still covers its route.
static func _ground_distance(
	state: int, t: float, points: PackedVector3Array, pause: Dictionary, budget: float
) -> float:
	if pause.is_empty():
		return MovementPlan.distance_at(MovementPlan.taxi(points, 1.0), t)
	# Only an exact 0 means "the state's fixed budget"; a negative or non-finite
	# budget is a caller's defect, never read as that default.
	if budget < 0.0 or not is_finite(budget):
		push_error("FlightPose: budget %s is not 0 or more; drawn without the pause" % budget)
		return MovementPlan.distance_at(MovementPlan.taxi(points, 1.0), t)
	var ticks := budget if budget != 0.0 else float(FlightSim.PHASE_TICKS[state])
	var plan := MovementPlan.taxi(points, ticks, pause)
	if not MovementPlan.is_valid(plan):
		push_error(
			"FlightPose: pause %s does not fit %d ticks; drawn without it" % [pause, int(ticks)]
		)
		return MovementPlan.distance_at(MovementPlan.taxi(points, 1.0), t)
	return MovementPlan.distance_at(plan, t * ticks)


static func _sky_pose(
	track: PackedVector3Array, distance: float, from_join: float, join_slope: float, climb: float
) -> Transform3D:
	var at := clampf(distance, 0.0, path_length(track))
	var rise := sky_rise(track[0].y, from_join, join_slope)
	var yaw := _yaw_of(track_heading(track, at))
	var pitch := climb * atan(rise.y)
	var roll := -clampf(BANK_PER_TURN_RATE * turn_rate(track, at), -MAX_BANK, MAX_BANK)
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch) * Basis(Vector3.BACK, roll)
	return Transform3D(basis, point_at(track, at) + Vector3.UP * rise.x)


## Share of the path's length that is flat, on the segment `distance` lies on.
static func _flat_share(points: PackedVector3Array, distance: float) -> float:
	var remaining := maxf(distance, 0.0)
	for i in range(1, points.size()):
		var length := points[i - 1].distance_to(points[i])
		if length <= 0.0:
			continue
		if remaining <= length or i == points.size() - 1:
			var flat := Vector2(points[i].x - points[i - 1].x, points[i].z - points[i - 1].z)
			return flat.length() / length
		remaining -= length
	return 1.0


## Rate of _distance_fraction over progress.
static func _fraction_rate(state: int, t: float) -> float:
	match state:
		FlightSim.State.LANDING:
			return 2.0 * (1.0 - t)
		FlightSim.State.TAXI_IN, FlightSim.State.TAXI_OUT, FlightSim.State.PUSHBACK:
			return MovementPlan.fraction_rate(t)
		FlightSim.State.TAKEOFF:
			return 2.0 * t
	return 1.0


static func _distance_fraction(state: int, t: float) -> float:
	match state:
		FlightSim.State.LANDING:
			return 1.0 - (1.0 - t) * (1.0 - t)
		FlightSim.State.TAXI_IN, FlightSim.State.TAXI_OUT, FlightSim.State.PUSHBACK:
			return MovementPlan.fraction(t)
		FlightSim.State.TAKEOFF:
			return t * t
	return t


## Nose-up angle in radians: nose-down on approach, a flare on landing, a
## rotation after the takeoff roll.
static func _pitch(state: int, t: float) -> float:
	match state:
		FlightSim.State.APPROACH:
			if t > 0.70:
				return lerpf(APPROACH_PITCH, FLARE_PITCH, smoothstep(0.70, 1.0, t))
			return APPROACH_PITCH
		FlightSim.State.LANDING:
			return lerpf(FLARE_PITCH, 0.0, smoothstep(0.0, 0.35, t))
		FlightSim.State.TAKEOFF:
			if t < 0.65:
				return ROTATE_PITCH * smoothstep(0.35, 0.62, t)
			return lerpf(ROTATE_PITCH, CLIMB_PITCH, smoothstep(0.75, 0.92, t))
	return 0.0


static func _yaw_of(dir: Vector3) -> float:
	return MovementPlan.yaw_of(dir)
