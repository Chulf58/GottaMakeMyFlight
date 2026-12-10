class_name BuildUnlocks
extends Node
## Which build tools a game has opened (decisions build-unlocks-need-stars-and-
## passengers-served-hunger-cafe-a and build-items-unlock-with-airport-rating-
## stars-and-stay-unlocked). A new game offers the start set; tiers 2 to 4 open
## when the airport rating reaches the tier's stars AND the lifetime count of
## passengers who made their flight reaches its threshold (placeholders,
## tuned by playtest). A tier, once reached, is never lost, and what the player
## built above the tier before a load stays usable (only picking the tool is
## gated). The check runs on every tick (after AirportRating has recorded
## outcomes and finished flights' no-shows, since the scene lists this node
## after the rating), so tiers open live mid-day as soon as both thresholds
## are met.
##
## The cafe tier also starts passenger hunger: CafeSim.hunger_enabled follows
## cafe_open(), so before it no passenger grows hungry, loses mood to food or
## gets the cafe hint. Bins unlock with the cafe.
##
## BuildMode.set_tool() asks lock_text() and a template paste asks
## edits_lock_text() for every room and piece it holds; BuildMenu greys the
## locked cards with the same text. The save keeps the tier and the made-flight count (part
## "unlocks", SaveGame), and with them what UnlockGuide has shown and the player
## has seen (the tiers whose dialog showed, the tools hovered or picked), so a
## new game starts with none and a load restores them.

## The tier changed (a new game, an unlock or a load).
signal tier_changed(tier: int)
## A tier opened by play: the facilities it brings, ready to show.
signal unlocked(tier: int, text: String)
## Tiers `first_tier` to `last_tier` opened together by play (never by a load),
## sent between tier_changed and unlocked; UnlockGuide shows its dialog from it.
signal tiers_opened(first_tier: int, last_tier: int)

## The tier a new game starts at, and the one that opens the cafe.
const START_TIER := 1
const CAFE_TIER := 2
## The tier that opens the works for each runway size (RunwayWorks; decision
## runway-upgrade-works-wait-for-a-timetable-gap-passengers-per-plane-class).
const RUNWAY_TIERS := {"medium": 2, "large": 3}
## Needed by a tool no tier lists: never met, so the tool is refused.
const UNLISTED_TIER := 99
## Most made-flight passengers counted (a save above it is refused).
const MAX_MADE := 1000000000
## The English msgids: tests compare against them; lock_text() says tr() of the literals.
const NOT_WIRED_TEXT := "Build unlocks are not wired"
const IN_FULL_GAME_TEXT := "In the full game"
## Each tier in order: the stars and made-flight passengers that open it, what
## to call its facilities in the unlock message, and its tools. Tier 1 is the
## start set. NONE and REMOVE belong to no tier and are always open.
const TIERS := [
	{
		"stars": 0.0,
		"passengers": 0,
		"facilities": "",
		"tools":
		[
			BuildMode.Tool.FLOOR,
			BuildMode.Tool.FOUNDATION,
			BuildMode.Tool.WALL,
			BuildMode.Tool.GLASS,
			BuildMode.Tool.DOOR,
			BuildMode.Tool.AIRSIDE_EXIT,
			BuildMode.Tool.ENTRANCE,
			BuildMode.Tool.DOUBLE_ENTRANCE,
			BuildMode.Tool.EXIT,
			BuildMode.Tool.DESK,
			BuildMode.Tool.SCANNER,
			BuildMode.Tool.GATE_DESK,
			BuildMode.Tool.SEATS,
			BuildMode.Tool.TOILET_ROOM,
			BuildMode.Tool.TOILET_STALL,
			BuildMode.Tool.TOILET_SINK,
			BuildMode.Tool.BUY_LAND,
		],
	},
	{
		"stars": 2.0,
		"passengers": 20,
		"facilities":
		(
			"cafe and bins, security lane, baggage, kiosk, screen, plants, benches, curb bay,"
			+ " surface lot, medium runway"
		),
		"tools":
		[
			BuildMode.Tool.CAFE_ROOM,
			BuildMode.Tool.COUNTER,
			BuildMode.Tool.TABLE,
			BuildMode.Tool.BIN,
			BuildMode.Tool.TRAY_TABLE,
			BuildMode.Tool.XRAY_BELT,
			BuildMode.Tool.ARCH,
			BuildMode.Tool.PICKUP_TABLE,
			BuildMode.Tool.SEARCH_TABLE,
			BuildMode.Tool.CONFISCATION_BIN,
			BuildMode.Tool.SECURITY_LANE,
			BuildMode.Tool.BELT,
			BuildMode.Tool.BAG_ROOM,
			BuildMode.Tool.BAY_DOOR,
			BuildMode.Tool.CART,
			BuildMode.Tool.BAGGAGE_CLAIM,
			BuildMode.Tool.CLAIM_CAROUSEL,
			BuildMode.Tool.KIOSK_ROOM,
			BuildMode.Tool.KIOSK_COUNTER,
			BuildMode.Tool.KIOSK_DISPLAY,
			BuildMode.Tool.SCREEN,
			BuildMode.Tool.BUSH,
			BuildMode.Tool.PLANTER,
			BuildMode.Tool.PLANT_POT,
			BuildMode.Tool.BENCH,
			BuildMode.Tool.POST,
			BuildMode.Tool.CHAIN,
			BuildMode.Tool.CURB,
			BuildMode.Tool.SURFACE_LOT,
			BuildMode.Tool.BREAK_ROOM,
			BuildMode.Tool.SOFA,
			BuildMode.Tool.ARMCHAIR,
			BuildMode.Tool.AWARD_TROPHY,
		],
	},
	{
		"stars": 3.0,
		"passengers": 120,
		"facilities":
		(
			"food and services: bar, restaurant, grab-and-go, info desk, pharmacy,"
			+ " exchange, ATM, lounge, car park gate, large runway"
		),
		"tools":
		[
			BuildMode.Tool.TREE,
			BuildMode.Tool.TREE_BENCH,
			BuildMode.Tool.LOT_GATE,
			BuildMode.Tool.BAR_ROOM,
			BuildMode.Tool.RESTAURANT_ROOM,
			BuildMode.Tool.BAR_COUNTER,
			BuildMode.Tool.GRAB_STALL,
			BuildMode.Tool.DINING_TABLE,
			BuildMode.Tool.BOOTH,
			BuildMode.Tool.INFO_DESK,
			BuildMode.Tool.INFO_SCREEN,
			BuildMode.Tool.PHARMACY_ROOM,
			BuildMode.Tool.PHARMACY_COUNTER,
			BuildMode.Tool.PHARMACY_SHELF,
			BuildMode.Tool.EXCHANGE,
			BuildMode.Tool.ATM,
			BuildMode.Tool.LOUNGE_ROOM,
			BuildMode.Tool.WORK_DESK,
			BuildMode.Tool.BUS_GATE_DESK,
			BuildMode.Tool.REMOTE_STAND,
		],
	},
	{
		"stars": 4.0,
		"passengers": 600,
		"facilities":
		(
			"premium shops and amenities: duty free, fashion, shower, nap pod, play area,"
			+ " fountain, statue, multi-storey"
		),
		"tools":
		[
			BuildMode.Tool.FOUNTAIN,
			BuildMode.Tool.STATUE,
			BuildMode.Tool.MULTI_STOREY,
			BuildMode.Tool.DUTY_FREE_ROOM,
			BuildMode.Tool.DUTY_FREE_TILL,
			BuildMode.Tool.DUTY_FREE_SHELF,
			BuildMode.Tool.FASHION_ROOM,
			BuildMode.Tool.FASHION_TILL,
			BuildMode.Tool.FASHION_RAIL,
			BuildMode.Tool.SHOWER,
			BuildMode.Tool.SHOWER_ROOM,
			BuildMode.Tool.NAP_POD,
			BuildMode.Tool.PLAY_AREA_ROOM,
			BuildMode.Tool.PLAY_BLOCKS,
			BuildMode.Tool.PLAY_SLIDE,
			BuildMode.Tool.PRIZE_PODIUM,
		],
	},
]

## Tool -> the tier that opens it, and the lowest-tier tool that places each
## catalog object and each room type, built on first use.
static var _by_tool: Dictionary = {}
static var _tool_by_def: Dictionary = {}
static var _tool_by_room: Dictionary = {}

## The airport rating the stars are read from and the passenger sim whose
## outcomes are counted and whose cafe hunger follows the cafe tier. The scene
## wires both; a node without them never unlocks.
@export var rating: AirportRating
@export var passengers: PassengerSim
## Ticks the day check; without it only check() unlocks.
@export var clock: SimClock
## True for a test or probe that has no clock on purpose and calls check() itself.
@export var manual := false

var _tier := START_TIER
var _made := 0
## Tier -> true once its unlock dialog showed; Tool -> true once the player
## hovered or picked its card (both set by UnlockGuide, kept in the snapshot).
var _shown: Dictionary = {}
var _seen: Dictionary = {}
## The big firsts (BigFirsts) whose dialog showed in this game.
var _firsts: Dictionary = {}
## True in Free-Build Sandbox with All Tiers & Land Unlocked enabled.
var _unlock_all := false


func _ready() -> void:
	if rating == null or passengers == null:
		push_error("BuildUnlocks: rating and passengers must be set; nothing will unlock")
	if clock == null and not manual:
		push_error("BuildUnlocks: no clock is set; nothing unlocks until check() is called")
	if passengers != null:
		passengers.outcome.connect(_on_outcome)
	if clock != null:
		clock.ticked.connect(on_tick)
	tier_changed.connect(_apply_hunger)
	_connect_grid()
	_apply_hunger(_tier)


## The tier a tool needs: 0 for NONE and REMOVE (always open), UNLISTED_TIER for
## a tool no tier lists.
static func tier_of(tool: BuildMode.Tool) -> int:
	if tool == BuildMode.Tool.NONE or tool == BuildMode.Tool.REMOVE:
		return 0
	_index_tools()
	return _by_tool.get(tool, UNLISTED_TIER)


## Why `tool` cannot be picked, or "" when it can. `gate` is the scene's
## BuildUnlocks; none builds with every tool only when `required` is false (a
## test world or probe that builds without a game), and otherwise refuses every
## gated tool, never unlocks them.
static func lock_text(gate: BuildUnlocks, required: bool, tool: BuildMode.Tool) -> String:
	return lock_words(lock_args(gate, required, tool))


## What lock_text() says as values, none of it translated: {} when `tool` can be
## picked, {"unwired": true} for a required gate that is missing, else {"tier"}
## and, once the game is rated, {"quality", "passengers"} as they stand now.
## lock_words() puts the values into the player's words at display time.
static func lock_args(gate: BuildUnlocks, required: bool, tool: BuildMode.Tool) -> Dictionary:
	var needed := tier_of(tool)
	if needed == 0 or not required:
		return {}
	if DemoMode.is_demo() and needed > DemoMode.MAX_PLAYABLE_TIER:
		return {"tier": needed}
	if gate == null:
		return {"unwired": true}
	return {} if gate.allows(tool) else gate.tier_args(needed)


## The player's words for lock_args() values; "" for none.
static func lock_words(args: Dictionary) -> String:
	if args.is_empty():
		return ""
	if args.has("unwired"):
		return Words.new().not_wired()
	var text := requirement_text(args["tier"])
	if not args.has("quality"):
		return text
	return Words.new().requirement_now(text, int(args["quality"]), args["passengers"])


## The tool `wanted` as a mode's starting tool: itself when it may be picked, else
## NONE. A mode that requires unlocks and has no gate is a wiring error.
static func start_tool(
	gate: BuildUnlocks, required: bool, wanted: BuildMode.Tool
) -> BuildMode.Tool:
	if required and gate == null:
		push_error("BuildMode: no BuildUnlocks is wired; every gated tool is refused")
	return wanted if lock_text(gate, required, wanted) == "" else BuildMode.Tool.NONE


## Why a plan cannot be built, or "" when it can: the lock text of the first
## room or catalog object in `edits` whose tool is not open. A room type or
## object no tool places is not gated.
static func edits_lock_text(gate: BuildUnlocks, required: bool, edits: Array[BuildEdit]) -> String:
	return lock_words(edits_lock_args(gate, required, edits))


## The lock_args() of the first room or catalog object in `edits` whose tool is not
## open, {} when the plan can be built.
static func edits_lock_args(
	gate: BuildUnlocks, required: bool, edits: Array[BuildEdit]
) -> Dictionary:
	_index_tools()
	for edit in edits:
		var tool: BuildMode.Tool = BuildMode.Tool.NONE
		if edit.kind == BuildEdit.Kind.PLACE_ROOM:
			tool = _tool_by_room.get(edit.room_type, BuildMode.Tool.NONE)
		elif edit.kind == BuildEdit.Kind.PLACE_OBJECT:
			tool = _tool_by_def.get(edit.def_id, BuildMode.Tool.NONE)
		var args := lock_args(gate, required, tool)
		if not args.is_empty():
			return args
	return {}


## The tool that places catalog object `def_id`, or NONE for a piece no tool places.
## The Belt tool places all of BuildCatalog.BELT_IDS.
static func tool_for_object(def_id: StringName) -> BuildMode.Tool:
	_index_tools()
	return _tool_by_def.get(def_id, BuildMode.Tool.NONE)


## The tier that opens the works for a runway of `size`, UNLISTED_TIER for a
## size nothing builds.
static func runway_tier(size: String) -> int:
	return RUNWAY_TIERS.get(size, UNLISTED_TIER)


## What tier `tier` asks for: "Unlocks at 60% quality and 120 passengers", or
## "In the full game" above MAX_PLAYABLE_TIER in demo builds.
static func requirement_text(tier: int) -> String:
	if DemoMode.is_demo() and tier > DemoMode.MAX_PLAYABLE_TIER and tier <= TIERS.size():
		return Words.new().in_full_game()
	if tier < 2 or tier > TIERS.size():
		return Words.new().not_available()
	var need: Dictionary = TIERS[tier - 1]
	var quality := AirportRating.quality_percent(float(need["stars"]))
	return Words.new().requirement(quality, need["passengers"])


func set_unlock_all(on: bool) -> void:
	var next := on and not DemoMode.is_demo()
	if next == _unlock_all:
		return
	_unlock_all = next
	_apply_hunger(tier())
	tier_changed.emit(tier())


func is_unlock_all() -> bool:
	return _unlock_all and not DemoMode.is_demo()


func tier() -> int:
	if is_unlock_all():
		return DemoMode.MAX_PLAYABLE_TIER if DemoMode.is_demo() else TIERS.size()
	return _tier


## Passengers counted as having made their flight, over the whole game.
func made_total() -> int:
	return _made


func allows(tool: BuildMode.Tool) -> bool:
	if is_unlock_all():
		return tier_of(tool) <= TIERS.size()
	var cap := mini(_tier, DemoMode.MAX_PLAYABLE_TIER) if DemoMode.is_demo() else _tier
	return tier_of(tool) <= cap


## True from the cafe tier on, or once any food room/counter is built: hunger,
## the food mood penalty and the cafe hint start with it.
func cafe_open() -> bool:
	return tier() >= CAFE_TIER or _has_food_built()


## The requirement of the tier `tool` needs, and how far the game is from it.
func unlock_text(tool: BuildMode.Tool) -> String:
	return tier_text(tier_of(tool))


## The requirement of tier `needed`, and how far the game is from it.
func tier_text(needed: int) -> String:
	return lock_words(tier_args(needed))


## The values tier_text() puts into words: the tier, and the quality % and
## made-flight passengers as they stand now when the tier is one the game rates.
func tier_args(needed: int) -> Dictionary:
	var args := {"tier": needed}
	if DemoMode.is_demo() and needed > DemoMode.MAX_PLAYABLE_TIER:
		return args
	if needed >= 2 and needed <= TIERS.size() and rating != null:
		args["quality"] = AirportRating.quality_percent(rating.stars())
		args["passengers"] = _made
	return args


## Evaluates unlocks on every tick (after AirportRating has recorded outcomes
## and no-shows). Demo builds stop unlocking once day >= MAX_DEMO_DAY.
func on_tick(tick: int) -> void:
	_connect_grid()
	var day := GameCalendar.day_of(tick, SimClock.epoch_of(clock))
	if DemoMode.is_demo() and day >= DemoMode.MAX_DEMO_DAY:
		return
	check()


## Opens every tier whose stars and passengers are both met; one that is open
## stays open. Demo builds cap playable unlocks at MAX_PLAYABLE_TIER.
func check() -> void:
	if rating == null or is_unlock_all():
		return
	var max_tier := DemoMode.MAX_PLAYABLE_TIER if DemoMode.is_demo() else TIERS.size()
	if _tier >= max_tier or _made < TIERS[_tier]["passengers"]:
		return
	var stars := rating.stars()
	var reached := _tier
	for i in range(_tier, max_tier):
		var need: Dictionary = TIERS[i]
		if stars < need["stars"] or _made < need["passengers"]:
			break
		reached = i + 1
	if reached > _tier:
		_open_to(reached)


## One more passenger made their flight.
func note_made() -> void:
	_made = mini(_made + 1, MAX_MADE)


## True once the unlock dialog of `tier` has shown in this game.
func dialog_shown(for_tier: int) -> bool:
	return is_unlock_all() or _shown.has(for_tier)


func mark_dialog_shown(for_tier: int) -> void:
	_shown[for_tier] = true


## True once the player hovered or picked the card of `tool` in this game.
func tool_seen(tool: BuildMode.Tool) -> bool:
	return is_unlock_all() or _seen.has(tool)


func mark_tool_seen(tool: BuildMode.Tool) -> void:
	_seen[tool] = true


## True once the dialog of the big first `kind` (BigFirsts) has shown in this game.
func first_shown(kind: String) -> bool:
	return _firsts.has(kind)


func mark_first_shown(kind: String) -> void:
	_firsts[kind] = true


## JSON-safe state for a save: the highest tier, the made-flight count, the
## tiers whose dialog showed, the names of the tools the player has seen and the
## big firsts whose dialog showed.
func to_snapshot() -> Dictionary:
	var shown := _shown.keys()
	shown.sort()
	var seen := []
	for tool in _seen:
		seen.append(String(BuildMode.Tool.find_key(tool)))
	seen.sort()
	var firsts := _firsts.keys()
	firsts.sort()
	return {"tier": _tier, "made": _made, "shown": shown, "seen": seen, "firsts": firsts}


## Restores a to_snapshot() dictionary, including one that went through JSON.
## Pushes an error and returns false, leaving the state unchanged, when
## anything is missing, mistyped or out of range.
func from_snapshot(data: Dictionary) -> bool:
	var problem := _snapshot_problem(data)
	if problem != "":
		push_error("BuildUnlocks.from_snapshot: %s" % problem)
		return false
	var max_tier := DemoMode.MAX_PLAYABLE_TIER if DemoMode.is_demo() else TIERS.size()
	_tier = mini(int(data["tier"]), max_tier)
	_made = int(data["made"])
	_shown.clear()
	for tier in data["shown"]:
		if int(tier) <= _tier:
			_shown[int(tier)] = true
	_seen.clear()
	for tool_name in data["seen"]:
		if tier_of(BuildMode.Tool[tool_name]) <= _tier:
			_seen[BuildMode.Tool[tool_name]] = true
	_firsts.clear()
	for kind in data["firsts"]:
		_firsts[kind] = true
	tier_changed.emit(tier())
	return true


static func _snapshot_problem(data: Dictionary) -> String:
	for key in data.keys():
		if not key in ["tier", "made", "shown", "seen", "firsts"]:
			return "unknown key '%s'" % key
	for key in ["tier", "made"]:
		if not data.has(key) or not WholeNumber.is_whole(data[key]):
			return "'%s' must be a whole number" % key
	if int(data["tier"]) < START_TIER or int(data["tier"]) > TIERS.size():
		return "tier %d is outside %d to %d" % [int(data["tier"]), START_TIER, TIERS.size()]
	if int(data["made"]) < 0 or int(data["made"]) > MAX_MADE:
		return "made %d is outside 0 to %d" % [int(data["made"]), MAX_MADE]
	var need: int = TIERS[int(data["tier"]) - 1]["passengers"]
	if int(data["made"]) < need:
		return (
			"tier %d needs %d passengers made, not %d"
			% [int(data["tier"]), need, int(data["made"])]
		)
	return _marks_problem(data)


## "shown" and "seen" are required lists (save version 15). Each shown tier is
## an open tier above the start one, each seen entry the name of a card tool of
## an open tier above the start one (NONE, REMOVE and the start set are not
## cards that can be new), and neither list repeats an entry.
static func _marks_problem(data: Dictionary) -> String:
	for key in ["shown", "seen"]:
		if not data.has(key) or not data[key] is Array:
			return "'%s' must be a list" % key
	var tier := int(data["tier"])
	var shown := {}
	for entry in data["shown"]:
		if not WholeNumber.is_whole(entry) or int(entry) <= START_TIER or int(entry) > tier:
			return "shown tier %s is not an open tier above the start" % str(entry)
		if shown.has(int(entry)):
			return "shown tier %s is listed twice" % str(entry)
		shown[int(entry)] = true
	var seen := {}
	for entry in data["seen"]:
		if not entry is String or not BuildMode.Tool.has(entry):
			return "seen entry %s is not a tool name" % str(entry)
		var tool_tier := tier_of(BuildMode.Tool[entry])
		if tool_tier <= START_TIER or tool_tier > tier:
			return "seen tool %s is not a card of an open tier above the start" % entry
		if seen.has(entry):
			return "seen tool %s is listed twice" % entry
		seen[entry] = true
	return _firsts_problem(data)


## "firsts" is a required list (save version 23) of BigFirsts kinds, none twice.
static func _firsts_problem(data: Dictionary) -> String:
	if not data.has("firsts") or not data["firsts"] is Array:
		return "'firsts' must be a list"
	var firsts := {}
	for entry in data["firsts"]:
		if not entry is String or not BigFirsts.is_kind(entry):
			return "firsts entry %s is not a big first" % str(entry)
		if firsts.has(entry):
			return "firsts entry %s is listed twice" % entry
		firsts[entry] = true
	return ""


static func _index_tools() -> void:
	if not _by_tool.is_empty():
		return
	for i in TIERS.size():
		for listed: BuildMode.Tool in TIERS[i]["tools"]:
			_by_tool[listed] = i + 1
			var def := BuildMode.tool_object(listed)
			if def != &"" and not _tool_by_def.has(def):
				_tool_by_def[def] = listed
			if listed == BuildMode.Tool.BELT:
				for belt_id in BuildCatalog.BELT_IDS:
					if not _tool_by_def.has(belt_id):
						_tool_by_def[belt_id] = listed
			var room: StringName = BuildMode.TOOL_ROOMS.get(listed, &"")
			if room != &"" and not _tool_by_room.has(room):
				_tool_by_room[room] = listed


func _open_to(reached: int) -> void:
	var opened := []
	for i in range(_tier, reached):
		opened.append(tr(TIERS[i]["facilities"]))
	var first := _tier + 1
	_tier = reached
	tier_changed.emit(_tier)
	tiers_opened.emit(first, reached)
	unlocked.emit(_tier, tr("Unlocked: {facilities}").format({"facilities": "; ".join(opened)}))


func _on_outcome(id: int, made: bool) -> void:
	if passengers != null:
		var p := passengers.get_passenger(id)
		if p != null and p.is_arriving():
			return
	if made:
		note_made()


func _apply_hunger(_new_tier: int) -> void:
	_connect_grid()
	if passengers != null:
		passengers.cafes.hunger_enabled = cafe_open()


func _connect_grid() -> void:
	if passengers != null and passengers.grid != null:
		if not passengers.grid.edit_applied.is_connected(_on_grid_edit):
			passengers.grid.edit_applied.connect(_on_grid_edit)


func _on_grid_edit(_edit: BuildEdit, _result: BuildResult) -> void:
	_apply_hunger(_tier)


func _has_food_built() -> bool:
	if passengers == null or passengers.grid == null:
		return false
	var grid := passengers.grid
	for room_id in grid.room_ids():
		var room := grid.get_room(room_id)
		var type := RoomTypes.get_type(room.get("type", &""))
		if type != null and type.food:
			return true
	for obj_id in grid.object_ids():
		var obj := grid.get_object(obj_id)
		var svc := ServiceTypes.by_piece(StringName(obj.get("def", &"")))
		if svc != null and svc.food:
			return true
	return false


## tr() is an instance method, so the static functions of this file ask a Words.
class Words:
	extends RefCounted

	func not_wired() -> String:
		return tr("Build unlocks are not wired")

	func not_available() -> String:
		return tr("Not available yet")

	func in_full_game() -> String:
		return tr("In the full game")

	func requirement(quality: int, passengers: int) -> String:
		return (
			tr_n(
				"Unlocks at {quality}% quality and {passengers} passenger",
				"Unlocks at {quality}% quality and {passengers} passengers",
				passengers
			)
			. format({"quality": quality, "passengers": passengers})
		)

	func requirement_now(requirement_str: String, quality: int, passengers: int) -> String:
		return (
			tr_n(
				"{requirement} (now {quality}% quality, {passengers} passenger)",
				"{requirement} (now {quality}% quality, {passengers} passengers)",
				passengers
			)
			. format({"requirement": requirement_str, "quality": quality, "passengers": passengers})
		)

	## Never called: each tier's facilities text inside tr(), so POT generation
	## finds it (TIERS holds the English; _open_to() translates it). A test checks
	## that each tier's text is here.
	func facilities() -> Array[String]:
		return [
			tr(
				# gdlint:ignore = max-line-length
				"cafe and bins, security lane, baggage, kiosk, screen, plants, benches, curb bay, surface lot, medium runway"
			),
			tr(
				# gdlint:ignore = max-line-length
				"food and services: bar, restaurant, grab-and-go, info desk, pharmacy, exchange, ATM, lounge, car park gate, large runway"
			),
			tr(
				# gdlint:ignore = max-line-length
				"premium shops and amenities: duty free, fashion, shower, nap pod, play area, fountain, statue, multi-storey"
			),
		]
