class_name UserSettings
extends RefCounted
## Persistent visual/player preferences stored in the shared settings ConfigFile
## (HudFlagSetting.PATH, shielded in script/test runs).

const DEFAULT_PATH := HudFlagSetting.PATH
const DAY_NIGHT_KEY := "day_night_cycle"
const DAY_NIGHT_DEFAULT := true
const WEATHER_KEY := "weather"
const WEATHER_DEFAULT := true
const WHO := "UserSettings"


static func day_night_enabled(path := DEFAULT_PATH) -> bool:
	return HudFlagSetting.load_flag(path, DAY_NIGHT_KEY, DAY_NIGHT_DEFAULT, WHO)


static func set_day_night_enabled(enabled: bool, path := DEFAULT_PATH) -> void:
	HudFlagSetting.save_flag(path, DAY_NIGHT_KEY, enabled, WHO)


static func weather_enabled(path := DEFAULT_PATH) -> bool:
	return HudFlagSetting.load_flag(path, WEATHER_KEY, WEATHER_DEFAULT, WHO)


static func set_weather_enabled(enabled: bool, path := DEFAULT_PATH) -> void:
	HudFlagSetting.save_flag(path, WEATHER_KEY, enabled, WHO)
