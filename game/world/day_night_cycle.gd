class_name DayNightCycle
extends Node
## Visual-only 24-hour day/night lighting, sky, and night-light controller tied
## to SimClock / GameCalendar. Transitions smoothly from golden dawn through
## bright midday and warm amber dusk into a crisp, readable blue moonlight
## twilight, driving warm indoor terminal lighting and runway/apron night lights.
##
## Disabling the cycle locks the world visually to midday (12:00) without ever
## altering SimClock or GameCalendar schedules (decision
## day-night-cycle-cozy-readable-twilight-with-terminal-and-runway-night-lights).

signal enabled_changed(enabled: bool)

const NOON_HOUR := 12.0
const MIN_SHADOW_PITCH_DEG := 28.0
const NIGHT_AMBIENT_FLOOR := 0.56
const OVERCAST_SUN_ENERGY_SCALE := 0.70
const OVERCAST_SHADOW_SCALE := 0.45
const OVERCAST_AMBIENT_SCALE := 0.90
const OVERCAST_SKY_BLEND := 0.45
const OVERCAST_SKY_TOP_DAY := Color(0.42, 0.49, 0.58)
const OVERCAST_SKY_HORIZON_DAY := Color(0.58, 0.62, 0.67)
const OVERCAST_GROUND_HORIZON_DAY := Color(0.52, 0.56, 0.60)
const OVERCAST_SKY_TOP_NIGHT := Color(0.10, 0.14, 0.24)
const OVERCAST_SKY_HORIZON_NIGHT := Color(0.16, 0.21, 0.33)
const OVERCAST_GROUND_HORIZON_NIGHT := Color(0.14, 0.19, 0.29)

const KEYFRAMES := [
	{
		"hour": 0.0,
		"sun_pitch_deg": 48.0,
		"sun_yaw_deg": -35.0,
		"sun_color": Color(0.54, 0.68, 0.96),
		"sun_energy": 0.31,
		"shadow_opacity": 0.0,
		"sky_top": Color(0.09, 0.15, 0.32),
		"sky_horizon": Color(0.18, 0.28, 0.50),
		"ground_horizon": Color(0.15, 0.22, 0.36),
		"ambient_color": Color(0.42, 0.56, 0.84),
		"ambient_sky_contribution": 0.48,
		"ambient_energy": 0.56,
		"night_glow": 1.0,
	},
	{
		"hour": 4.75,
		"sun_pitch_deg": 38.0,
		"sun_yaw_deg": -52.0,
		"sun_color": Color(0.58, 0.69, 0.94),
		"sun_energy": 0.34,
		"shadow_opacity": 0.0,
		"sky_top": Color(0.12, 0.19, 0.37),
		"sky_horizon": Color(0.26, 0.33, 0.52),
		"ground_horizon": Color(0.19, 0.24, 0.38),
		"ambient_color": Color(0.46, 0.57, 0.82),
		"ambient_sky_contribution": 0.52,
		"ambient_energy": 0.60,
		"night_glow": 1.0,
	},
	{
		"hour": 5.5,
		"sun_pitch_deg": 30.0,
		"sun_yaw_deg": -55.0,
		"sun_color": Color(0.96, 0.70, 0.54),
		"sun_energy": 0.68,
		"shadow_opacity": 0.35,
		"sky_top": Color(0.26, 0.36, 0.58),
		"sky_horizon": Color(0.84, 0.58, 0.50),
		"ground_horizon": Color(0.54, 0.44, 0.46),
		"ambient_color": Color(0.84, 0.76, 0.76),
		"ambient_sky_contribution": 0.56,
		"ambient_energy": 0.80,
		"night_glow": 0.65,
	},
	{
		"hour": 6.5,
		"sun_pitch_deg": 31.0,
		"sun_yaw_deg": -50.0,
		"sun_color": Color(1.0, 0.78, 0.54),
		"sun_energy": 0.86,
		"shadow_opacity": 0.78,
		"sky_top": Color(0.34, 0.45, 0.68),
		"sky_horizon": Color(0.95, 0.72, 0.54),
		"ground_horizon": Color(0.68, 0.57, 0.50),
		"ambient_color": Color(0.95, 0.87, 0.78),
		"ambient_sky_contribution": 0.55,
		"ambient_energy": 0.90,
		"night_glow": 0.32,
	},
	{
		"hour": 8.5,
		"sun_pitch_deg": 39.0,
		"sun_yaw_deg": -15.0,
		"sun_color": Color(1.0, 0.96, 0.90),
		"sun_energy": 0.98,
		"shadow_opacity": 0.98,
		"sky_top": Color(0.385, 0.454, 0.55),
		"sky_horizon": Color(0.70, 0.69, 0.68),
		"ground_horizon": Color(0.66, 0.66, 0.66),
		"ambient_color": Color(0.96, 0.94, 0.90),
		"ambient_sky_contribution": 0.52,
		"ambient_energy": 1.0,
		"night_glow": 0.0,
	},
	{
		"hour": 12.0,
		"sun_pitch_deg": 45.0,
		"sun_yaw_deg": 30.0,
		"sun_color": Color(1.0, 1.0, 1.0),
		"sun_energy": 1.0,
		"shadow_opacity": 1.0,
		"sky_top": Color(0.385, 0.454, 0.55),
		"sky_horizon": Color(0.646, 0.656, 0.67),
		"ground_horizon": Color(0.646, 0.656, 0.67),
		"ambient_color": Color(0.96, 0.95, 0.92),
		"ambient_sky_contribution": 0.52,
		"ambient_energy": 1.0,
		"night_glow": 0.0,
	},
	{
		"hour": 16.5,
		"sun_pitch_deg": 38.0,
		"sun_yaw_deg": 70.0,
		"sun_color": Color(1.0, 0.94, 0.86),
		"sun_energy": 0.96,
		"shadow_opacity": 0.98,
		"sky_top": Color(0.385, 0.454, 0.55),
		"sky_horizon": Color(0.72, 0.67, 0.62),
		"ground_horizon": Color(0.65, 0.63, 0.60),
		"ambient_color": Color(0.96, 0.92, 0.86),
		"ambient_sky_contribution": 0.52,
		"ambient_energy": 0.98,
		"night_glow": 0.0,
	},
	{
		"hour": 18.75,
		"sun_pitch_deg": 29.5,
		"sun_yaw_deg": 98.0,
		"sun_color": Color(1.0, 0.64, 0.42),
		"sun_energy": 0.78,
		"shadow_opacity": 0.62,
		"sky_top": Color(0.28, 0.31, 0.54),
		"sky_horizon": Color(0.96, 0.58, 0.40),
		"ground_horizon": Color(0.62, 0.46, 0.44),
		"ambient_color": Color(0.88, 0.72, 0.68),
		"ambient_sky_contribution": 0.55,
		"ambient_energy": 0.84,
		"night_glow": 0.58,
	},
	{
		"hour": 20.25,
		"sun_pitch_deg": 36.0,
		"sun_yaw_deg": 60.0,
		"sun_color": Color(0.62, 0.68, 0.90),
		"sun_energy": 0.45,
		"shadow_opacity": 0.0,
		"sky_top": Color(0.14, 0.20, 0.40),
		"sky_horizon": Color(0.34, 0.36, 0.58),
		"ground_horizon": Color(0.22, 0.27, 0.43),
		"ambient_color": Color(0.48, 0.58, 0.84),
		"ambient_sky_contribution": 0.54,
		"ambient_energy": 0.66,
		"night_glow": 0.92,
	},
	{
		"hour": 21.25,
		"sun_pitch_deg": 48.0,
		"sun_yaw_deg": -35.0,
		"sun_color": Color(0.54, 0.68, 0.96),
		"sun_energy": 0.31,
		"shadow_opacity": 0.0,
		"sky_top": Color(0.09, 0.15, 0.32),
		"sky_horizon": Color(0.18, 0.28, 0.50),
		"ground_horizon": Color(0.15, 0.22, 0.36),
		"ambient_color": Color(0.42, 0.56, 0.84),
		"ambient_sky_contribution": 0.48,
		"ambient_energy": 0.56,
		"night_glow": 1.0,
	},
]

@export var clock: SimClock
@export var world_environment: WorldEnvironment
@export var sun: DirectionalLight3D
@export var airfield_backdrop: AirfieldBackdrop
@export var build_mode: BuildMode
@export var build_view: BuildView
@export var weather_cycle: WeatherCycle

var settings_path := UserSettings.DEFAULT_PATH
var _enabled := true
var _preview_hour := -1.0
var _last_sample: Dictionary = {}


static func sample(hour: float) -> Dictionary:
	var h := fposmod(hour, 24.0)
	var count := KEYFRAMES.size()
	var idx := 0
	while idx + 1 < count and float(KEYFRAMES[idx + 1]["hour"]) <= h:
		idx += 1
	var a: Dictionary = KEYFRAMES[idx]
	var b: Dictionary = KEYFRAMES[(idx + 1) % count]
	var ha := float(a["hour"])
	var hb := float(b["hour"])
	if hb <= ha:
		hb += 24.0
	var span := hb - ha
	var t := clampf((h - ha) / span, 0.0, 1.0) if span > 0.0001 else 0.0
	var w := t * t * (3.0 - 2.0 * t)
	var yaw_rad := lerp_angle(
		deg_to_rad(float(a["sun_yaw_deg"])), deg_to_rad(float(b["sun_yaw_deg"])), w
	)
	return {
		"hour": h,
		"sun_pitch_deg":
		maxf(MIN_SHADOW_PITCH_DEG, lerpf(float(a["sun_pitch_deg"]), float(b["sun_pitch_deg"]), w)),
		"sun_yaw_deg": rad_to_deg(yaw_rad),
		"sun_color": (a["sun_color"] as Color).lerp(b["sun_color"] as Color, w),
		"sun_energy": lerpf(float(a["sun_energy"]), float(b["sun_energy"]), w),
		"shadow_opacity": lerpf(float(a["shadow_opacity"]), float(b["shadow_opacity"]), w),
		"sky_top": (a["sky_top"] as Color).lerp(b["sky_top"] as Color, w),
		"sky_horizon": (a["sky_horizon"] as Color).lerp(b["sky_horizon"] as Color, w),
		"ground_horizon": (a["ground_horizon"] as Color).lerp(b["ground_horizon"] as Color, w),
		"ambient_color": (a["ambient_color"] as Color).lerp(b["ambient_color"] as Color, w),
		"ambient_sky_contribution":
		lerpf(float(a["ambient_sky_contribution"]), float(b["ambient_sky_contribution"]), w),
		"ambient_energy": lerpf(float(a["ambient_energy"]), float(b["ambient_energy"]), w),
		"night_glow": lerpf(float(a["night_glow"]), float(b["night_glow"]), w),
	}


static func hour_from_clock(sim_clock: SimClock) -> float:
	if sim_clock == null:
		return NOON_HOUR
	var tod := float(GameCalendar.tick_of_day(sim_clock.tick, sim_clock.epoch))
	if not sim_clock.calendar_held and not sim_clock.paused:
		tod += clampf(sim_clock.alpha, 0.0, 1.0)
	return fposmod(tod / float(GameCalendar.TICKS_PER_MINUTE * 60), 24.0)


func _ready() -> void:
	_enabled = UserSettings.day_night_enabled(settings_path)
	apply_now()


func _process(_delta: float) -> void:
	apply_now()


func is_enabled() -> bool:
	return _enabled


func set_enabled(on: bool, persist := true) -> void:
	var changed := _enabled != on
	_enabled = on
	if persist:
		UserSettings.set_day_night_enabled(on, settings_path)
	apply_now()
	if changed:
		enabled_changed.emit(on)


func preview_hour() -> float:
	return _preview_hour


## Sets a deterministic time-of-day preview hour in [0, 24), or -1 to follow SimClock.
func set_preview_hour(hour: float) -> void:
	_preview_hour = -1.0 if hour < 0.0 else fposmod(hour, 24.0)
	apply_now()


func effective_hour() -> float:
	if not _enabled:
		return NOON_HOUR
	if _preview_hour >= 0.0:
		return _preview_hour
	return hour_from_clock(clock)


func last_sample() -> Dictionary:
	return _last_sample


func apply_now() -> void:
	var s := _modulated_sample(sample(effective_hour()))
	_last_sample = s
	if is_instance_valid(sun):
		var pitch := maxf(MIN_SHADOW_PITCH_DEG, float(s["sun_pitch_deg"]))
		sun.rotation_degrees = Vector3(-pitch, float(s["sun_yaw_deg"]), 0.0)
		sun.light_color = s["sun_color"]
		sun.light_energy = float(s["sun_energy"])
		sun.shadow_opacity = float(s["shadow_opacity"])
	if is_instance_valid(world_environment) and world_environment.environment != null:
		var env := world_environment.environment
		env.ambient_light_color = s["ambient_color"]
		env.ambient_light_sky_contribution = float(s["ambient_sky_contribution"])
		env.ambient_light_energy = maxf(NIGHT_AMBIENT_FLOOR, float(s["ambient_energy"]))
		if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
			var sky_mat := env.sky.sky_material as ProceduralSkyMaterial
			sky_mat.sky_top_color = s["sky_top"]
			sky_mat.sky_horizon_color = s["sky_horizon"]
			sky_mat.ground_horizon_color = s["ground_horizon"]
	var glow := float(s["night_glow"])
	if (
		is_instance_valid(airfield_backdrop)
		and not is_equal_approx(airfield_backdrop.night_glow(), glow)
	):
		airfield_backdrop.set_night_glow(glow)
	var view := _resolve_build_view()
	if is_instance_valid(view) and not is_equal_approx(view.night_glow(), glow):
		view.set_night_glow(glow)


func _overcast_factor() -> float:
	if not is_instance_valid(weather_cycle):
		return 0.0
	return clampf((weather_cycle.cloud_cover() - 0.30) / 0.48, 0.0, 1.0)


func _modulated_sample(base: Dictionary) -> Dictionary:
	var overcast := _overcast_factor()
	if overcast <= 0.0:
		return base
	var out := base.duplicate()
	var night_glow := float(base["night_glow"])
	var blend := OVERCAST_SKY_BLEND * overcast
	var target_top := OVERCAST_SKY_TOP_DAY.lerp(OVERCAST_SKY_TOP_NIGHT, night_glow)
	var target_hor := OVERCAST_SKY_HORIZON_DAY.lerp(OVERCAST_SKY_HORIZON_NIGHT, night_glow)
	var target_gnd := OVERCAST_GROUND_HORIZON_DAY.lerp(OVERCAST_GROUND_HORIZON_NIGHT, night_glow)
	out["sun_pitch_deg"] = maxf(MIN_SHADOW_PITCH_DEG, float(base["sun_pitch_deg"]))
	out["sun_energy"] = float(base["sun_energy"]) * lerpf(1.0, OVERCAST_SUN_ENERGY_SCALE, overcast)
	out["shadow_opacity"] = (
		float(base["shadow_opacity"]) * lerpf(1.0, OVERCAST_SHADOW_SCALE, overcast)
	)
	out["ambient_energy"] = maxf(
		NIGHT_AMBIENT_FLOOR,
		float(base["ambient_energy"]) * lerpf(1.0, OVERCAST_AMBIENT_SCALE, overcast)
	)
	out["sky_top"] = (base["sky_top"] as Color).lerp(target_top, blend)
	out["sky_horizon"] = (base["sky_horizon"] as Color).lerp(target_hor, blend)
	out["ground_horizon"] = (base["ground_horizon"] as Color).lerp(target_gnd, blend)
	return out


func _resolve_build_view() -> BuildView:
	if is_instance_valid(build_view):
		return build_view
	if is_instance_valid(build_mode):
		build_view = build_mode.get_node_or_null("BuildView") as BuildView
	return build_view
