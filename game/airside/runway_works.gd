class_name RunwayWorks
extends RefCounted
## The works that grow the runway one size: a bought upgrade starts right away
## without blocking the runway (1 game day for a medium runway, 2 for a large
## one), so daily flights keep landing and taking off normally while the visible
## props stand beside the runway (TaxiwayWorksView). When the works end the
## runway takes the new size (Runway.settle()). While the airport is closed
## nothing flies, so FlightSim applies the size at once and books nothing.
##
## One instance per Runway holds the state, which is saved with it: the size the
## works build ("" for none), and the tick they start and end.
##
## The static functions are the player's side: problem() says why the upgrade
## cannot be bought, buy() takes the money and starts the works.

## The English msgids of the card's refusals. Tests and FlightSim's push_error
## compare with these; problem() and buy() return TranslationServer.translate()
## of the same literals, because the POT extractor reads only literals.
const LARGEST_TEXT := "The runway is already the largest size"
const BOOKED_TEXT := "Runway works are already booked"

## Ticks the works take, by the size they build: 1 and 2 game days.
const TICKS := {
	PlaneClasses.MEDIUM: GameCalendar.TICKS_PER_DAY,
	PlaneClasses.LARGE: GameCalendar.TICKS_PER_DAY * 2,
}
const SAVE_KEYS := ["target", "start", "finish"]
const NO_TICK := -1

## The size the works build, "" when none are booked or under way.
var target := ""
## The first and last tick of the works, NO_TICK for none. They stay after the
## works end, until the booking is dropped.
var start := NO_TICK
var finish := NO_TICK


## How many ticks the works that build a `size` runway take, 0 for a size
## nothing builds.
static func ticks(size: String) -> int:
	return TICKS.get(size, 0)


## The size one upgrade builds from a runway of `size`, "" for the largest and
## for an unknown size.
static func next_size(size: String) -> String:
	var at := PlaneClasses.ORDER.find(size)
	if at < 0 or at + 1 >= PlaneClasses.ORDER.size():
		return ""
	return PlaneClasses.ORDER[at + 1]


## What the card says when the wallet is short of the works.
static func short_text(size: String) -> String:
	return (
		TranslationServer
		. translate("Not enough money: the {size} runway works cost ${price}")
		. format({"size": size_word(size), "price": PriceTable.runway_price(size)})
	)


## The refusal for a plane class the runway cannot take (FlightSim's
## RUNWAY_TOO_SHORT_TEXT).
static func too_short_text(plane_size: String) -> String:
	return TranslationServer.translate("the runway is too short for a {size} plane").format(
		{"size": size_word(plane_size)}
	)


## The lowercase name of a runway size, for the middle of a sentence.
static func size_word(size: String) -> String:
	match size:
		PlaneClasses.SMALL:
			return TranslationServer.translate("small", "runway size")
		PlaneClasses.MEDIUM:
			return TranslationServer.translate("medium", "runway size")
		PlaneClasses.LARGE:
			return TranslationServer.translate("large", "runway size")
	return size


## Why the runway of `flights` cannot be upgraded now, or "": the largest runway
## has none, works already booked, the build tier not reached (the unlock text,
## with the stars and passengers the game has), or a short wallet.
static func problem(flights: FlightSim, unlocks: BuildUnlocks, wallet: Wallet) -> String:
	var next := next_size(flights.runway.size)
	var text := ""
	if flights.runway.works.scheduled():
		text = TranslationServer.translate("Runway works are already booked")
	if text == "" and next == "":
		text = TranslationServer.translate("The runway is already the largest size")
	if text == "":
		text = _means_problem(next, unlocks, wallet)
	return text


## The tier and wallet part of problem() for the upgrade to `next`.
static func _means_problem(next: String, unlocks: BuildUnlocks, wallet: Wallet) -> String:
	if unlocks == null:
		return BuildUnlocks.NOT_WIRED_TEXT
	var tier := BuildUnlocks.runway_tier(next)
	if unlocks.tier() < tier:
		return unlocks.tier_text(tier)
	if wallet == null or not wallet.can_afford(PriceTable.runway_price(next)):
		return short_text(next)
	return ""


## Starts the upgrade and takes its price, or returns what problem() says and
## changes nothing.
static func buy(flights: FlightSim, unlocks: BuildUnlocks, wallet: Wallet) -> String:
	var refusal := problem(flights, unlocks, wallet)
	if refusal != "":
		return refusal
	var next := next_size(flights.runway.size)
	if not flights.start_works(next):
		return TranslationServer.translate("Runway works are already booked")
	if not wallet.spend(PriceTable.runway_price(next), Wallet.Category.BUILD):
		push_error("RunwayWorks.buy: the wallet refused the price it had just afforded")
	return ""


## What the card says about the works: "" when none are booked, else when they
## start and end, as a clock time (with the day when it is not today).
static func schedule_text(works: RunwayWorks, now: int, epoch: int) -> String:
	if not works.scheduled():
		return ""
	var words := {
		"size": size_word(works.target),
		"start": when_text(works.start, now, epoch),
		"finish": when_text(works.finish, now, epoch),
	}
	if works.start >= now:
		return (
			TranslationServer
			. translate("Works on the {size} runway start {start} and end {finish}")
			. format(words)
		)
	return (
		TranslationServer
		. translate("Works on the {size} runway started {start} and end {finish}")
		. format(words)
	)


## "at 22:05", "tomorrow at 00:05" or "on Day 4 at 00:05" (the HUD's day number).
static func when_text(tick: int, now: int, epoch: int) -> String:
	var ahead := GameCalendar.day_of(tick, epoch) - GameCalendar.day_of(now, epoch)
	var time := GameCalendar.clock_text(tick, epoch)
	if ahead <= 0:
		return TranslationServer.translate("at {time}").format({"time": time})
	if ahead == 1:
		return TranslationServer.translate("tomorrow at {time}").format({"time": time})
	return TranslationServer.translate("on Day {day} at {time}").format(
		{"day": GameCalendar.day_of(tick, epoch) + 1, "time": time}
	)


## Books works that build `size` from tick `from`.
func begin(size: String, from: int) -> void:
	target = size
	start = from
	finish = from + ticks(size)


## Forgets the works and their booking.
func clear() -> void:
	target = ""
	start = NO_TICK
	finish = NO_TICK


## Whether works are booked or under way (their size not yet built).
func scheduled() -> bool:
	return target != ""


## Non-blocking runway works take no exclusive GroundPlanner booking, so daily
## flights keep operating normally during construction.
func fixed_bookings() -> Array[Dictionary]:
	return []


func to_snapshot() -> Dictionary:
	return {"target": target, "start": start, "finish": finish}


## Restores a to_snapshot() dictionary, including one that went through JSON.
## Pushes an error and returns false, leaving the works unchanged, when
## anything is missing, mistyped or inconsistent.
func from_snapshot(data: Dictionary) -> bool:
	var refusal := snapshot_problem(data)
	if refusal != "":
		push_error("RunwayWorks.from_snapshot: %s" % refusal)
		return false
	target = data["target"]
	start = int(data["start"])
	finish = int(data["finish"])
	return true


## "" when `data` is exactly SAVE_KEYS and either holds no works, or booked
## works of a size that takes ticks(target) from start.
func snapshot_problem(data: Dictionary) -> String:
	var shape := _shape_problem(data)
	if shape != "":
		return shape
	var from := int(data["start"])
	var to := int(data["finish"])
	var size: String = data["target"]
	var none := from == NO_TICK and to == NO_TICK
	if size == "":
		return "" if none else "idle works need start and finish of -1"
	if not TICKS.has(size):
		return "target must be one of %s or empty" % [TICKS.keys()]
	if from < 0 or to != from + ticks(size):
		return "works of a %s runway run %d ticks from a start of 0 or more" % [size, ticks(size)]
	return ""


## What is wrong with the keys and types of `data`, or "".
func _shape_problem(data: Dictionary) -> String:
	for key in data.keys():
		if not SAVE_KEYS.has(key):
			return "unknown key '%s'" % key
	for key in SAVE_KEYS:
		if not data.has(key):
			return "missing key '%s'" % key
	if typeof(data["target"]) != TYPE_STRING:
		return "target must be a string"
	for key in ["start", "finish"]:
		if not WholeNumber.is_whole(data[key]):
			return "%s must be a whole number" % key
	return ""
