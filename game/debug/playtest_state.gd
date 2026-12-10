class_name PlaytestState
extends RefCounted
## JSON-safe summaries of the sim for the playtest hook's snapshot() and log
## lines: no vectors or objects, only numbers, strings, arrays and dictionaries.

const ENTRANCE_DEF := &"entrance_door"
const EXIT_DEF := &"exit_door"


## The name of an enum value, or the number as a string when it is out of range.
static func enum_name(keys: Array, value: int) -> String:
	if value >= 0 and value < keys.size():
		return keys[value]
	return str(value)


static func cell(at: Vector2i) -> Array[int]:
	return [at.x, at.y]


static func point(at: Vector3) -> Array[float]:
	return [snappedf(at.x, 0.01), snappedf(at.y, 0.01), snappedf(at.z, 0.01)]


## What an edit asks for: its kind and cell, plus the fields that kind uses. A
## room removal names its room id instead of a cell.
static func edit_data(edit: BuildEdit) -> Dictionary:
	var data := {"kind": enum_name(BuildEdit.Kind.keys(), edit.kind), "cell": cell(edit.cell)}
	match edit.kind:
		BuildEdit.Kind.PAINT_FLOOR:
			data["floor_type"] = edit.floor_type
			data["zone"] = edit.zone_id
		BuildEdit.Kind.PLACE_WALL:
			data["side"] = enum_name(BuildGrid.Side.keys(), edit.side)
			data["wall_kind"] = enum_name(BuildGrid.WallKind.keys(), edit.wall_kind)
		BuildEdit.Kind.REMOVE_WALL:
			data["side"] = enum_name(BuildGrid.Side.keys(), edit.side)
		BuildEdit.Kind.PLACE_OBJECT:
			data["def"] = String(edit.def_id)
			data["facing"] = edit.facing
		BuildEdit.Kind.REMOVE_OBJECT:
			data["object_id"] = edit.object_id
		BuildEdit.Kind.PLACE_ROOM:
			data["room_type"] = String(edit.room_type)
			data["rect"] = [edit.cell.x, edit.cell.y, edit.room_size.x, edit.room_size.y]
		BuildEdit.Kind.REMOVE_ROOM:
			data.erase("cell")
			data["room_id"] = edit.room_id
		BuildEdit.Kind.RESIZE_ROOM:
			data["room_id"] = edit.room_id
			data["rect"] = [edit.cell.x, edit.cell.y, edit.room_size.x, edit.room_size.y]
	return data


## Floor cells, walls by kind (each edge counted once), objects by type, the
## entrances and exits with their ids and anchor cells, and the rooms with
## their type, rectangle and RoomRules status.
static func grid_summary(grid: BuildGrid) -> Dictionary:
	var floors := 0
	var walls := {}
	for y in grid.size.y:
		for x in grid.size.x:
			var at := Vector2i(x, y)
			if grid.floor_at(at) != BuildGrid.FLOOR_NONE:
				floors += 1
			var sides: Array[int] = [BuildGrid.Side.NORTH, BuildGrid.Side.WEST]
			if y == grid.size.y - 1:
				sides.append(BuildGrid.Side.SOUTH)
			if x == grid.size.x - 1:
				sides.append(BuildGrid.Side.EAST)
			for side in sides:
				var kind := grid.wall_kind(at, side)
				if kind != BuildGrid.WallKind.NONE:
					var name := enum_name(BuildGrid.WallKind.keys(), kind)
					walls[name] = walls.get(name, 0) + 1
	var objects := {}
	var entrances: Array[Dictionary] = []
	var exits: Array[Dictionary] = []
	for object_id in grid.object_ids():
		var record := grid.get_object(object_id)
		var def := String(record["def"])
		objects[def] = objects.get(def, 0) + 1
		var door := {"id": object_id, "cell": cell(record["anchor"]), "facing": record["facing"]}
		if BuildCatalog.is_entrance_door(record["def"]):
			entrances.append(door)
		elif record["def"] == EXIT_DEF:
			exits.append(door)
	return {
		"size": cell(grid.size),
		"origin": point(grid.origin),
		"floor_cells": floors,
		"walls": walls,
		"objects": objects,
		"entrances": entrances,
		"exits": exits,
		"rooms": _rooms(grid),
	}


static func _rooms(grid: BuildGrid) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for room_id in grid.room_ids():
		var room := grid.get_room(room_id)
		var area: Rect2i = room["rect"]
		var status := RoomRules.status(grid, room_id)
		var entry := {
			"id": room_id,
			"type": String(room["type"]),
			"rect": [area.position.x, area.position.y, area.size.x, area.size.y],
			"ready": status.ok,
			"notes": Array(status.notes),
		}
		out.append(entry)
	return out


## Passenger counts: total listed (settled passengers are retired shortly after
## their outcome), by stage name (stages with none left out), made and missed
## (durable totals), still active and still to spawn.
static func passenger_summary(sim: PassengerSim) -> Dictionary:
	var by_stage := {}
	var ids := sim.passenger_ids()
	for id in ids:
		var name := enum_name(Passenger.Stage.keys(), sim.get_passenger(id).stage)
		by_stage[name] = by_stage.get(name, 0) + 1
	return {
		"total": ids.size(),
		"by_stage": by_stage,
		"made": sim.made_count(),
		"missed": sim.missed_count(),
		"active": sim.active_count(),
		"pending_spawns": sim.pending_spawns(),
	}


## The wallet balance and the two debts the wallet could not pay (owed wages,
## owed upkeep). Empty without a Finances; the debts read 0 without a
## Settlement.
static func money_summary(finances: Finances, settlement: Settlement) -> Dictionary:
	if finances == null:
		return {}
	return {
		"balance": finances.wallet.balance,
		"wages_owed": settlement.wages_owed() if settlement != null else 0,
		"upkeep_owed": settlement.upkeep_owed() if settlement != null else 0,
	}


## Bags: loaded and missed (durable totals), those still unsettled, and the
## bags listed by state name (states with none left out). Empty without a
## BaggageSim.
static func bag_summary(sim: BaggageSim) -> Dictionary:
	if sim == null:
		return {}
	var by_state := {}
	var in_flight := 0
	for bag in sim.bags():
		var name := enum_name(Bag.State.keys(), bag.state)
		by_state[name] = by_state.get(name, 0) + 1
		if not bag.is_settled():
			in_flight += 1
	return {
		"loaded": sim.loaded_total,
		"missed": sim.missed_total,
		"in_flight": in_flight,
		"by_state": by_state,
	}


## Every flight with its state name.
static func flights_summary(flights: FlightSim) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in flights.flight_ids():
		out.append({"id": id, "state": enum_name(FlightSim.State.keys(), flights.state_of(id))})
	return out


## Calendar day, 24h clock text, and tick within the current day.
static func clock_summary(clock: SimClock) -> Dictionary:
	if clock == null:
		return {"day": 0, "clock_text": "06:00", "day_tick": 0}
	var epoch := SimClock.epoch_of(clock)
	return {
		"day": GameCalendar.day_of(clock.tick, epoch),
		"clock_text": GameCalendar.clock_text(clock.tick, epoch),
		"day_tick": GameCalendar.tick_of_day(clock.tick, epoch),
	}


## Airport star rating (stars, half_stars, quality_percent) or {} without AirportRating.
static func rating_summary(rating: AirportRating) -> Dictionary:
	if rating == null:
		return {}
	var parts := rating.parts()
	var stars_val := float(parts["stars"])
	return {
		"stars": stars_val,
		"half_stars": roundi(stars_val * 2.0),
		"quality_percent": AirportRating.quality_percent(stars_val),
		"has_data": rating.has_data(),
		"base_stars": float(parts["base_stars"]),
		"adjustment": float(parts["adjustment"]),
		"warning": rating.warning(),
		"low_days": rating.low_days(),
	}


## Demo mode switch, tier/land/day caps, and whether the day cap has been reached.
static func demo_summary(clock: SimClock) -> Dictionary:
	var active := DemoMode.is_demo()
	var day := GameCalendar.day_of(clock.tick, SimClock.epoch_of(clock)) if clock != null else 0
	return {
		"active": active,
		"sandbox_allowed": DemoMode.is_sandbox_allowed(),
		"max_playable_tier": DemoMode.MAX_PLAYABLE_TIER if active else BuildUnlocks.TIERS.size(),
		"max_extra_land_plots": DemoMode.MAX_EXTRA_LAND_PLOTS if active else -1,
		"max_day": DemoMode.MAX_DEMO_DAY if active else -1,
		"day_cap_reached": active and day >= DemoMode.MAX_DEMO_DAY,
	}


## Current unlock tier, unlocked tool count and names, or {} without BuildUnlocks.
static func unlocks_summary(unlocks: BuildUnlocks) -> Dictionary:
	if unlocks == null:
		return {}
	var unlocked_ids: Array[String] = []
	for tier_data: Dictionary in BuildUnlocks.TIERS:
		for tool: BuildMode.Tool in tier_data["tools"]:
			if unlocks.allows(tool):
				unlocked_ids.append(enum_name(BuildMode.Tool.keys(), tool))
	return {
		"tier": unlocks.tier(),
		"max_tier": BuildUnlocks.TIERS.size(),
		"unlock_all": unlocks.is_unlock_all(),
		"cafe_open": unlocks.cafe_open(),
		"made_total": unlocks.made_total(),
		"unlocked_count": unlocked_ids.size(),
		"unlocked_ids": unlocked_ids,
	}


## Active and pending incidents, or {} without IncidentDirector.
static func incidents_summary(director: IncidentDirector) -> Dictionary:
	if director == null:
		return {}
	var active: Array[Dictionary] = []
	var pending: Array[Dictionary] = []
	for inc: Dictionary in director.incidents():
		var state := str(inc.get("state", ""))
		var entry := {
			"id": int(inc.get("id", 0)),
			"kind": str(inc.get("kind", "")),
			"state": state,
			"roll_day": int(inc.get("roll_day", 0)),
			"fire_tick": int(inc.get("fire_tick", 0)),
			"place": str(inc.get("place", "")),
			"outcome": str(inc.get("outcome", "")),
		}
		var raw_cell: Variant = inc.get("cell", IncidentSnapshot.NO_CELL)
		if raw_cell is Vector2i and raw_cell != IncidentSnapshot.NO_CELL:
			entry["cell"] = cell(raw_cell as Vector2i)
		if state == IncidentCatalogue.ACTIVE or state == IncidentCatalogue.ACCEPTED:
			active.append(entry)
		elif (
			state
			in [
				IncidentCatalogue.SCHEDULED,
				IncidentCatalogue.ANNOUNCED,
				IncidentCatalogue.OFFERED,
			]
		):
			pending.append(entry)
	return {
		"enabled": director.is_enabled(),
		"forced_kind": director.forced_kind,
		"active": active,
		"pending": pending,
	}


## Active airport goals progress and completed ids, or {} without AirportGoals.
static func goals_summary(goals: AirportGoals) -> Dictionary:
	if goals == null:
		return {}
	var completed := goals.completed_ids()
	return {
		"active": goals.active_goals(),
		"completed": completed,
		"completed_count": completed.size(),
	}
