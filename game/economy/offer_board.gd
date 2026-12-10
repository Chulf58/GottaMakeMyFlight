# gdlint:disable = max-public-methods, max-file-lines
class_name OfferBoard
extends RefCounted
## The airline offers the player can take. Each game day a few offers are drawn
## from the sim RNG (SimClock.rng), starter tier only; the player accepts one,
## which makes it a FlightSim contract with the offer's terms, or declines it,
## which removes it from the open list. Plain data: no nodes, no clock.
##
## An offer is {id, day, <FlightContract.TERM_KEYS>, status}: its terms are
## exactly what a contract needs, and day is the day it was drawn. Offers stay
## on the board with their status (OPEN, ACCEPTED, DECLINED or EXPIRED) and are
## saved that way, so a day that has offers is never drawn again, whether the
## board was opened twice or loaded from a save.
##
## Decision airline-offers-expire-at-the-end-of-their-day: an offer still OPEN
## when a later day starts becomes EXPIRED, so the open list is always today's
## choices. ensure_day does it, being the call made at each day boundary.
##
## Given the FlightSim, ensure_day fits the new day's departures to it (decision
## airline-offers-pick-1-of-3-side-by-side-spin-away-discard): all 3 daily
## offers depart at slots the gates/runway have room for when free slots allow.
## The fitted minute is the offer's saved departure, so a load never fits again.
##
## Each offer carries the term "traits" (OfferTraits): two of a day's offers are
## paired with an upside and a downside, one is plain. The traits come from
## OfferTraits.draw_day, a stream of their own seeded from the rng's seed (the
## run seed) and the day, so `rng` advances exactly as it did without traits.
## The fee and booking traits are folded into the offer's fee_per_passenger and
## booked_passengers when it is drawn; those stored terms are what a contract
## pays and books.
##
## Multi-tier airline loyalty: the board counts, per airline, each distinct
## flown departure day (note_flown, called by OfferDesk: +1 normal, +2 with
## OfferTraits.LOYAL_AIRLINE), advancing through Bronze (3d +5%), Silver
## (7d +10%), and Gold (12d +15%). At Gold + 3.0+ stars, offers may draw as
## Gold Hub Contracts (+10% extra fee bonus, +1 low-rating grace day). Early
## player contract end demotes the airline by 1 tier.

## Fires when offers arrive, one is accepted or declined, or a save is loaded.
signal changed

const OPEN := "open"
const ACCEPTED := "accepted"
const DECLINED := "declined"
const EXPIRED := "expired"
const STATUSES := [OPEN, ACCEPTED, DECLINED, EXPIRED]

## 2: small flights carry 8-16 passengers (was 12-24), so a version 1 save may
## hold a count no small offer can have now.
## 3: tier 2 airlines offer medium planes while large is held back
## (PlaneClasses.max_offer_class), so the offers a board saves changed. A
## version 2 save is refused; there is no migration.
## 4: every offer has its "traits" term (OfferTraits), and a traited fee or
## booking may lie outside the plain draw ranges. A version 3 save is refused;
## there is no migration.
## 5: the Loyal airline count ("loyalty": airline -> {"days", "last_day"}) and
## each offer's "loyal" mark. A version 4 save is refused; there is no migration.
## 6: offers may carry Odd hours (departing at 06:00 or 22:00) and Exit fee, and
## the traits are drawn from OfferTraits seed version 3. A version 5 save is
## refused; there is no migration.
## 7: small offers carry 4-8 passengers and 30-70 base fees (were 8-16 and
## 15-35, ruling small-plane-passenger-count-and-fare-balance-4-8-passengers).
## A version 6 save is refused; there is no migration.
## 8: dedicated "charters" array for same-day one-off charter offers (P4).
## A version 7 save is refused; there is no migration.
## 9: peak-hour rush waves on Day 2+ apply +15% Peak Demand bonus on 07:00-10:00
## and 17:00-20:00 departures; saved peak-slot fees must match apply_peak_bonus.
## A version 8 save is refused; there is no migration.
## 10: multi-tier airline loyalty (Bronze 3d +5%, Silver 7d +10%, Gold 12d +15%),
## loyalty_tier & is_hub on offers, and hub_grace_used tracking.
## A version 9 save is refused; there is no migration.
## 11: required day1_intro_shown bool tracking the one-time Day-1 OfferPanel intro.
## A version 10 save is refused; there is no migration.
const SAVE_VERSION := 11
const SAVE_KEYS := [
	"save_version",
	"offers",
	"loyalty",
	"charters",
	"hub_grace_used",
	"day1_intro_shown",
	"showcase",
]
const SHOWCASE_KEY := "showcase"
const SHOWCASE_PAID := "paid"
const SHOWCASE_STATES := [OPEN, ACCEPTED, DECLINED, SHOWCASE_PAID]
const SHOWCASE_KEYS := [
	"id",
	"day",
	"departure_minute",
	"airline",
	"destination",
	"booked_passengers",
	"fee_per_passenger",
	"bonus",
	"needs_runway",
	"state",
]
const CHARTER_SEED_VERSION := 1
const CHARTER_PREFIX := "CH"
## Cutoff ticks before departure (= FlightTimetable.departure_offset at BASE for
## CHARTER_BOARDING_TICKS = 380, CHARTER_DEBOARDING_TICKS = 60 -> 1880 ticks / 94 min).
const CHARTER_CUTOFF_LEAD_TICKS := 1880
const CHARTER_MIN_LEAD_MINUTES := 100
const CHARTER_MAX_LEAD_MINUTES := 180
const CHARTER_GAP_MARGIN_TICKS := 300
const CHARTER_COOLDOWN_MINUTES := 75
const MAX_CHARTERS_PER_DAY := 4
## Active daytime window for charter offers (06:00..19:30), so overnight fast-
## forward ticks never open or consume daily charter caps before morning.
const CHARTER_FIRST_OFFER_MINUTE := GameCalendar.START_MINUTE
const CHARTER_LAST_OFFER_MINUTE := 19 * 60 + 30
## Sorted, so a saved count's keys can be compared with it.
const LOYALTY_KEYS := ["days", "last_day"]
const LOYAL_KEY := "loyal"
const LOYAL_TIER_KEY := "loyalty_tier"
const HUB_KEY := FlightContract.IS_HUB_KEY
const LOYALTY_BRONZE_DAYS := 3
const LOYALTY_SILVER_DAYS := 7
const LOYALTY_GOLD_DAYS := 12
const LOYALTY_BRONZE_PERCENT := 5
const LOYALTY_SILVER_PERCENT := 10
const LOYALTY_GOLD_PERCENT := 15
const LOYALTY_TIER_NONE := 0
const LOYALTY_TIER_BRONZE := 1
const LOYALTY_TIER_SILVER := 2
const LOYALTY_TIER_GOLD := 3
const HUB_MIN_STARS := 3.0
const HUB_FEE_BONUS_PERCENT := 10
const HUB_OFFER_CHANCE_PERCENT := 50
const HUB_SEED_VERSION := 1
const OFFER_KEYS := [
	"id",
	"day",
	"airline",
	"destination",
	"departure_minute",
	"plane_size",
	"booked_passengers",
	"fee_per_passenger",
	FlightContract.TRAITS_KEY,
	LOYAL_KEY,
	LOYAL_TIER_KEY,
	HUB_KEY,
	"status",
]
const CHARTER_KEYS := [
	"id",
	"day",
	"airline",
	"destination",
	"departure_minute",
	"plane_size",
	"booked_passengers",
	"fee_per_passenger",
	FlightContract.TRAITS_KEY,
	LOYAL_KEY,
	"status",
	FlightContract.ONE_OFF_DAY_KEY,
	"cutoff_tick",
]

## Tuning values. A few offers a day; the starter tier has small and medium
## planes only (larger ones wait for reputation). AIRLINES, STARTER_SIZES and
## FEE_MIN..FEE_MAX are tier 0 of the tier tables below (small planes draw
## SMALL_FEE_MIN..SMALL_FEE_MAX). Every size's passenger range sits inside its
## plane class's range (PlaneClasses.CLASSES, decision runway-upgrade-works-wait-
## for-a-timetable-gap-passengers-per-plane-class); FlightContract.problem
## refuses a count outside the class's range.
const OFFERS_PER_DAY := 3
## Mid-day refills on a day (ruling day-1-pacing-fit-day-1-offers-into-same-day-
## afternoon-evenin): at most MAX_REFILLS_PER_DAY batches of OFFERS_PER_DAY
## follow the day's initial draw.
const MAX_REFILLS_PER_DAY := 4
const MAX_DAY_OFFERS := OFFERS_PER_DAY * (1 + MAX_REFILLS_PER_DAY)
const REFILL_SEED_VERSION := 1
const AIRLINES := ["Gotta Air", "Nordic Wing", "Blue Fjord", "Sunhop"]
const DESTINATIONS := ["Oslo", "Berlin", "Lisbon", "Rome", "Dublin", "Athens"]
## Plane size -> [fewest, most] booked passengers.
const STARTER_SIZES := {"small": [6, 8], "medium": [24, 48]}
const FEE_MIN := 15
const FEE_MAX := 35
const SMALL_FEE_MIN := 30
const SMALL_FEE_MAX := 70
## Airline tiers, unlocked by the airport rating (RatingFormula.tier): tier t
## draws from the airlines of tiers 0..t. An airline's own tier decides the
## plane sizes it flies (size -> [fewest, most] booked passengers) and its fee
## per passenger [lowest, highest]: bigger airlines, better offers. TIER_SIZES is
## what a tier's airlines will fly once every class is on offer; what is drawn
## now is offered_sizes(), which PlaneClasses.max_offer_class() limits. Tier 2
## lists medium too, so its airlines stay on the board while large is held back.
const TIER_AIRLINES: Array = [
	AIRLINES, ["Polar Jet", "Aegean Sky"], ["Skyline Global", "Meridian Air"]
]
const TIER_SIZES: Array = [
	STARTER_SIZES,
	{"medium": [24, 48], "large": [48, 96]},
	{"medium": [24, 48], "large": [64, 120]},
]
const TIER_FEES: Array = [[FEE_MIN, FEE_MAX], [25, 45], [40, 60]]
const MAX_TIER := 2
## Scheduled departures fall on a quarter hour from 07:00 to 21:00, the plain
## contract window; an Odd hours offer departs at 06:00 or 22:00, the ends of
## its wider window (FlightContract.window, slots_of). DEPARTURE_SLOTS is the plain window's
## last slot index.
const DEPARTURE_FIRST_MINUTE := FlightContract.FIRST_DEPARTURE_MINUTE
const DEPARTURE_LAST_MINUTE := FlightContract.LAST_DEPARTURE_MINUTE
const DEPARTURE_STEP := 15
@warning_ignore("integer_division")
const DEPARTURE_SLOTS := (DEPARTURE_LAST_MINUTE - DEPARTURE_FIRST_MINUTE) / DEPARTURE_STEP
## Peak rush banks (Stage 2 S2-B): Morning 07:00-10:00 and Evening 17:00-20:00.
## On Day 2+ (day >= 1), ~65% of non-Odd-hours draws land in these two banks and
## carry +15% Peak Demand bonus on fee_per_passenger. Day 1 (day == 0) keeps its
## uniform draw distribution for gentle afternoon/evening pacing, while
## peak_wave() / apply_peak_bonus() stay pure functions of departure_minute.
const MORNING_PEAK_START := 7 * 60
const MORNING_PEAK_END := 10 * 60
const EVENING_PEAK_START := 17 * 60
const EVENING_PEAK_END := 20 * 60
const PEAK_OFFER_CHANCE := 0.65
const PEAK_FARE_BONUS_PERCENT := 15
const PEAK_WAVE_MORNING := "morning"
const PEAK_WAVE_EVENING := "evening"
const NEEDS_BAG_ROOM_TEXT := "Needs Bag Room & belt"
const NEEDS_BAGGAGE_CLAIM_TEXT := "Needs Baggage Claim"
const NEEDS_RAMP_AGENT_TEXT := "Needs Ramp Agent"
## With flights to fit to, a day's first FIT_OFFERS offers depart at distinct
## slots the gates and runway have room for when free slots allow (decision
## airline-offers-pick-1-of-3-side-by-side-spin-away-discard).
const FIT_OFFERS := 3

## Optional live baggage-readiness callback set by OfferDesk. Returns {} when
## unwired (unit tests without BaggageSim), or
## {"bag_room_ok": bool, "claim_ok": bool, "ramp_ok": bool}.
var baggage_source: Callable
## Offers in the order they were drawn.
var _offers: Array[Dictionary] = []
## Dedicated one-off same-day charters in the order they were drawn.
var _charters: Array[Dictionary] = []
## Airline -> {"days": flown days counted (1..LOYALTY_GOLD_DAYS), "last_day": the last}.
var _loyalty: Dictionary = {}
## Contract ids of Hub contracts that already used their +1 low-rating grace day.
var _hub_grace_used: Dictionary = {}
## Whether the Day-1 post-opening OfferPanel intro has been shown for this airport.
var _day1_intro_shown := false
## Optional Day-4 Big Jet Showcase state (DemoMode).
var _showcase: Dictionary = {}
## True while from_snapshot() emits `changed`, so listeners do not treat a load
## as a player action that triggers a refill.
var _loading := false


## True when contracts of `plane_size` require working baggage service.
static func requires_baggage(plane_size: String) -> bool:
	return plane_size != PlaneClasses.SMALL


## The [lowest, highest] base fee per passenger drawn for `plane_size` at `tier`.
static func fee_range_for(tier: int, plane_size: String) -> Array:
	if plane_size == PlaneClasses.SMALL:
		return [SMALL_FEE_MIN, SMALL_FEE_MAX]
	return TIER_FEES[tier]


## The airline tier of `airline` (0 for a starter airline), or -1 if no tier has it.
static func tier_of(airline: String) -> int:
	for tier in TIER_AIRLINES.size():
		if TIER_AIRLINES[tier].has(airline):
			return tier
	return -1


## The plane sizes (size -> [fewest, most] booked passengers) an airline of
## `tier` is offered flying now: its TIER_SIZES without any class above
## PlaneClasses.max_offer_class() or above `runway_class`, the biggest class the
## runway takes (Runway.size_takes). The one place the offer gate is applied. An
## airline whose sizes are all above the runway offers none.
static func offered_sizes(tier: int, runway_class := PlaneClasses.LARGE) -> Dictionary:
	var sizes := {}
	for size: String in TIER_SIZES[tier]:
		if PlaneClasses.is_offered(size) and Runway.size_takes(runway_class, size):
			sizes[size] = TIER_SIZES[tier][size]
	return sizes


## The departure minutes an offer of `traits` may be drawn or fitted at,
## earliest first: the 57 quarter hours from 07:00 to 21:00, or for an Odd hours
## offer only the two ends of its FlightContract.window, 06:00 and 22:00 (user
## ruling odd-hours-and-exit-fee-offer-traits-odd-hours-widens-the-dep: "Odd
## hours offers draw 06:00 or 22:00, and the card says so up front").
static func slots_of(traits: Dictionary) -> Array[int]:
	var span := FlightContract.window(traits)
	var out: Array[int] = []
	if OfferTraits.window_widening(traits) > 0:
		out.append_array([span[0], span[1]])
		return out
	for minute in range(span[0], span[1] + 1, DEPARTURE_STEP):
		out.append(minute)
	return out


## "morning" (07:00-10:00), "evening" (17:00-20:00), or "" for off-peak / Odd hours.
static func peak_wave(departure_minute: int) -> String:
	if departure_minute >= MORNING_PEAK_START and departure_minute <= MORNING_PEAK_END:
		return PEAK_WAVE_MORNING
	if departure_minute >= EVENING_PEAK_START and departure_minute <= EVENING_PEAK_END:
		return PEAK_WAVE_EVENING
	return ""


static func is_peak_minute(departure_minute: int) -> bool:
	return peak_wave(departure_minute) != ""


## Applies the +15% Peak Demand bonus (rounded half up) when departing in a
## peak wave; returns `base_amount` unchanged for off-peak and Odd hours slots.
static func apply_peak_bonus(base_amount: int, departure_minute: int) -> int:
	if not is_peak_minute(departure_minute):
		return base_amount
	@warning_ignore("integer_division")
	return (base_amount * (100 + PEAK_FARE_BONUS_PERCENT) + 50) / 100


static func _peak_slots() -> Array[int]:
	var out: Array[int] = []
	for minute in range(MORNING_PEAK_START, MORNING_PEAK_END + 1, DEPARTURE_STEP):
		out.append(minute)
	for minute in range(EVENING_PEAK_START, EVENING_PEAK_END + 1, DEPARTURE_STEP):
		out.append(minute)
	return out


static func _off_peak_slots() -> Array[int]:
	var out: Array[int] = []
	for minute in range(DEPARTURE_FIRST_MINUTE, DEPARTURE_LAST_MINUTE + 1, DEPARTURE_STEP):
		if not is_peak_minute(minute):
			out.append(minute)
	return out


static func _wave_slots(wave: String) -> Array[int]:
	var out: Array[int] = []
	for minute in range(DEPARTURE_FIRST_MINUTE, DEPARTURE_LAST_MINUTE + 1, DEPARTURE_STEP):
		if peak_wave(minute) == wave:
			out.append(minute)
	return out


## The contract terms of `offer`, its traits included, ready for
## FlightSim.accept_contract.
static func terms_of(offer: Dictionary) -> Dictionary:
	var terms := {}
	for key in FlightContract.TERM_KEYS:
		terms[key] = offer[key]
	terms[FlightContract.TRAITS_KEY] = offer[FlightContract.TRAITS_KEY]
	if offer.has(FlightContract.ONE_OFF_DAY_KEY):
		terms[FlightContract.ONE_OFF_DAY_KEY] = int(offer[FlightContract.ONE_OFF_DAY_KEY])
	if offer.get(HUB_KEY, false):
		terms[FlightContract.IS_HUB_KEY] = true
	return terms


## Starts `day`: every offer still open from an earlier day expires, then the
## offers for `day` are drawn from `rng` and their ids returned, or [] without
## touching `rng` when the day already has offers. `tier` (0..MAX_TIER, the
## airport rating's RatingFormula.tier) picks which airlines the new offers may
## come from; it does not change how far `rng` advances. `runway_class` (the
## runway's size, Runway.size) limits the plane classes the offers may have to
## those the runway takes, and drops the airlines that fly none of them; it
## does not change how far `rng` advances either, so a seed replays whatever
## the runway. With `flights`, the drawn departures are then fitted to it
## (_fit), which does not touch `rng` either; without, they stay as drawn.
## The offers' traits are drawn by OfferTraits.draw_day from `rng`'s seed, at
## levels by `tier`, leaving out traits whose need `live` ({OfferTraits.NEEDS_BAGS:
## bool, OfferTraits.NEEDS_SHOPS: bool}, a missing need is not live) does not
## hold; that does not touch `rng` either.
## `changed` fires once when anything expired or was drawn. A day
## outside 0..FlightContract.MAX_DAY, a tier outside 0..MAX_TIER or a runway
## class that is not a plane class pushes an error and changes nothing.
func ensure_day(
	day: int,
	rng: RandomNumberGenerator,
	tier := 0,
	runway_class := PlaneClasses.LARGE,
	flights: FlightSim = null,
	live := {},
	min_minute := -1,
	stars := -1.0
) -> Array[String]:
	var ids: Array[String] = []
	if not _draw_args_valid(day, tier, runway_class):
		return ids
	var expired := _expire_before(day)
	expired = _expire_charters_before(day) or expired
	var drawn := not _has_day(day)
	if drawn:
		var effective_stars := stars if stars >= 0.0 else (HUB_MIN_STARS if tier >= 1 else 0.0)
		var fresh: Array[Dictionary] = []
		var traits := OfferTraits.draw_day(rng.seed, day, OFFERS_PER_DAY, tier, live)
		for number in range(1, OFFERS_PER_DAY + 1):
			var offer := _draw(day, number, rng, tier, runway_class, traits[number - 1])
			var offer_tier := loyalty_tier(offer["airline"])
			var is_hub := (
				is_hub_eligible(offer["airline"], effective_stars)
				and _hub_roll(rng.seed, day, number)
			)
			_give_traits(offer, traits[number - 1], offer_tier, is_hub)
			fresh.append(offer)
		if flights != null:
			_fit(fresh, flights, min_minute)
		for offer in fresh:
			_offers.append(offer)
			ids.append(offer["id"])
	if expired or drawn:
		changed.emit()
	return ids


## How many offers have been drawn for `day` so far (initial plus refills).
func day_offer_count(day: int) -> int:
	var count := 0
	for offer in _offers:
		if offer["day"] == day:
			count += 1
	return count


## Re-fits the still-open offers of `day` against `flights` (used when the
## airport opens so Day-1 offers fit behind the starter contract at slots >=
## `min_minute`). Touches no RNG; returns true and emits `changed` when any
## open offer's departure moved.
func refit_day(day: int, flights: FlightSim, min_minute := -1) -> bool:
	if flights == null:
		return false
	var open: Array[Dictionary] = []
	var before: Array[int] = []
	for offer in _offers:
		if offer["day"] == day and offer["status"] == OPEN:
			open.append(offer)
			before.append(int(offer["departure_minute"]))
	if open.is_empty():
		return false
	_fit(open, flights, min_minute)
	var moved := false
	for i in open.size():
		if int(open[i]["departure_minute"]) != before[i]:
			moved = true
			break
	if moved:
		changed.emit()
	return moved


## True when `flights` has at least one plain departure slot at or after
## `min_minute` for any plane size drawable at `tier` on `runway_class`.
static func has_fitting_slot(
	flights: FlightSim, tier: int, runway_class := PlaneClasses.LARGE, min_minute := -1
) -> bool:
	if not _draw_args_valid(0, tier, runway_class) or flights == null:
		return false
	var sizes := {}
	for unlocked in range(tier + 1):
		for size: String in offered_sizes(unlocked, runway_class):
			sizes[size] = true
	if sizes.is_empty():
		return false
	var slots := slots_of({})
	for size: String in sizes:
		var terms := {
			"id": "FITCHECK",
			"airline": AIRLINES[0],
			"destination": DESTINATIONS[0],
			"departure_minute": slots[0],
			"plane_size": size,
			"booked_passengers": PlaneClasses.passenger_range(size)[0],
			"fee_per_passenger": FEE_MIN,
			FlightContract.TRAITS_KEY: {},
		}
		var effective_min := _offer_min_minute(flights, terms, min_minute)
		for minute: int in slots:
			if effective_min >= 0 and minute < effective_min:
				continue
			terms["departure_minute"] = minute
			if flights.free_gates(terms).is_empty():
				continue
			if FlightFit.fits(flights, terms):
				return true
	return false


## Draws one mid-day refill batch of OFFERS_PER_DAY offers on `day` from a
## deterministic stream keyed by (`world_seed`, `day`, wave) without mutating
## SimClock.rng, expiring any leftover open offers on `day`. Refused (returns [])
## when `day` has no initial draw yet, reached MAX_REFILLS_PER_DAY, or no free
## slot >= `min_minute` remains on `flights`.
func refill_day(
	day: int,
	world_seed: int,
	tier := 0,
	runway_class := PlaneClasses.LARGE,
	flights: FlightSim = null,
	live := {},
	min_minute := -1,
	stars := -1.0
) -> Array[String]:
	var ids: Array[String] = []
	if not _draw_args_valid(day, tier, runway_class) or flights == null or not _has_day(day):
		return ids
	var count := day_offer_count(day)
	@warning_ignore("integer_division")
	var wave := count / OFFERS_PER_DAY
	if count % OFFERS_PER_DAY != 0 or wave < 1 or wave > MAX_REFILLS_PER_DAY:
		return ids
	if not has_fitting_slot(flights, tier, runway_class, min_minute):
		return ids
	_expire_day(day)
	var effective_stars := stars if stars >= 0.0 else (HUB_MIN_STARS if tier >= 1 else 0.0)
	var refill_seed := _refill_seed(world_seed, day, wave)
	var refill_rng := RandomNumberGenerator.new()
	refill_rng.seed = refill_seed
	var traits := OfferTraits.draw_day(refill_seed, day, OFFERS_PER_DAY, tier, live)
	var fresh: Array[Dictionary] = []
	for offset in range(1, OFFERS_PER_DAY + 1):
		var offer := _draw(day, count + offset, refill_rng, tier, runway_class, traits[offset - 1])
		var offer_tier := loyalty_tier(offer["airline"])
		var is_hub := (
			is_hub_eligible(offer["airline"], effective_stars)
			and _hub_roll(refill_seed, day, count + offset)
		)
		_give_traits(offer, traits[offset - 1], offer_tier, is_hub)
		fresh.append(offer)
	_fit(fresh, flights, min_minute)
	for offer in fresh:
		_offers.append(offer)
		ids.append(offer["id"])
	changed.emit()
	return ids


## Copies of the offers still waiting for an answer, in the order drawn.
func open_offers() -> Array[Dictionary]:
	var open: Array[Dictionary] = []
	for offer in _offers:
		if offer["status"] == OPEN:
			open.append(offer.duplicate())
	return open


## Copies of the one-off charters still waiting for an answer, in the order drawn.
func open_charters() -> Array[Dictionary]:
	var open: Array[Dictionary] = []
	for charter in _charters:
		if charter["status"] == OPEN:
			open.append(charter.duplicate())
	return open


## A copy of the offer with this id, whatever its status, or {} if unknown.
func offer_of(id: String) -> Dictionary:
	var index := _index_of(id)
	return _offers[index].duplicate() if index >= 0 else {}


## A copy of the charter with this id, whatever its status, or {} if unknown.
func charter_of(id: String) -> Dictionary:
	var index := _charter_index_of(id)
	return _charters[index].duplicate() if index >= 0 else {}


## A copy of the daily offer or charter with this id, or {} if unknown.
func any_offer_of(id: String) -> Dictionary:
	var found := offer_of(id)
	return found if not found.is_empty() else charter_of(id)


## How many charters have been drawn for `day` so far.
func day_charter_count(day: int) -> int:
	var count := 0
	for charter in _charters:
		if charter["day"] == day:
			count += 1
	return count


## True when `minute` of day (0..1439) lies in the active daytime charter window.
static func is_charter_offer_minute(minute: int) -> bool:
	return minute >= CHARTER_FIRST_OFFER_MINUTE and minute <= CHARTER_LAST_OFFER_MINUTE


## Opens at most one small-plane same-day charter on `day` if the airport is open,
## now is within active daytime hours, no charter is currently open, and at least
## one gate has a quiet daytime gap with enough lead time before departure. Uses
## an independent deterministic seed path so SimClock.rng never advances. Returns
## the new charter id or "".
func ensure_charter_for_gap(
	day: int, now: int, epoch: int, world_seed: int, runway_class: String, flights: FlightSim
) -> String:
	if (
		not _draw_args_valid(day, 0, runway_class)
		or flights == null
		or flights.opened_tick < 0
		or not is_charter_offer_minute(GameCalendar.minute_of_day(now, epoch))
		or not Runway.size_takes(runway_class, PlaneClasses.SMALL)
		or not open_charters().is_empty()
	):
		return ""
	var count := day_charter_count(day)
	if count >= MAX_CHARTERS_PER_DAY:
		return ""
	var candidates := _quiet_gap_slots(day, now, epoch, flights)
	if candidates.is_empty():
		return ""
	var rng := RandomNumberGenerator.new()
	rng.seed = _charter_seed(world_seed, day, count + 1)
	var minute: int = candidates[rng.randi_range(0, candidates.size() - 1)]
	var airline: String = AIRLINES[rng.randi_range(0, AIRLINES.size() - 1)]
	var destination: String = DESTINATIONS[rng.randi_range(0, DESTINATIONS.size() - 1)]
	var pax_range: Array = STARTER_SIZES[PlaneClasses.SMALL]
	var fees: Array = fee_range_for(0, PlaneClasses.SMALL)
	var charter := {
		"id": "%s%dN%d" % [CHARTER_PREFIX, day, count + 1],
		"day": day,
		FlightContract.ONE_OFF_DAY_KEY: day,
		"cutoff_tick": GameCalendar.tick_at(day, minute, epoch) - CHARTER_CUTOFF_LEAD_TICKS,
		"airline": airline,
		"destination": destination,
		"departure_minute": minute,
		"plane_size": PlaneClasses.SMALL,
		"booked_passengers": rng.randi_range(pax_range[0], pax_range[1]),
		"fee_per_passenger": rng.randi_range(fees[0], fees[1]),
		FlightContract.TRAITS_KEY: OfferTraits.frozen({}),
		LOYAL_KEY: false,
		"status": OPEN,
	}
	_charters.append(charter)
	changed.emit()
	return charter["id"]


## Expires any open charter whose day has passed or whose cutoff tick passed.
func expire_charters(now: int, day: int) -> bool:
	var any := false
	for charter in _charters:
		if charter["status"] != OPEN:
			continue
		if int(charter["day"]) < day or now > int(charter["cutoff_tick"]):
			charter["status"] = EXPIRED
			any = true
	if any:
		changed.emit()
	return any


## Current baggage-readiness status from `baggage_source`, or {} when unwired.
func current_baggage_status() -> Dictionary:
	if not baggage_source.is_valid():
		return {}
	return baggage_source.call()


## Missing baggage requirement labels for `offer`, or empty when small, ready,
## or baggage gating is unwired.
func missing_baggage_tags(offer: Dictionary) -> PackedStringArray:
	var missing := PackedStringArray()
	if not requires_baggage(String(offer.get("plane_size", ""))):
		return missing
	var status := current_baggage_status()
	if status.is_empty():
		return missing
	if not bool(status.get("bag_room_ok", false)):
		missing.append(TranslationServer.translate(NEEDS_BAG_ROOM_TEXT))
	if not bool(status.get("claim_ok", false)):
		missing.append(TranslationServer.translate(NEEDS_BAGGAGE_CLAIM_TEXT))
	if not bool(status.get("ramp_ok", false)):
		missing.append(TranslationServer.translate(NEEDS_RAMP_AGENT_TEXT))
	return missing


## Non-empty refusal reason when `offer` requires baggage service that is not ready.
func baggage_problem(offer: Dictionary) -> String:
	var missing := missing_baggage_tags(offer)
	if missing.is_empty():
		return ""
	return ", ".join(missing)


## Turns an open offer or charter into a contract in `sim`. False (with an error)
## for an unknown or settled offer, or when the sim or baggage gate refuses the
## terms; a refused offer stays open. Accepting a daily offer immediately closes
## out any other open daily offers from the same day as DECLINED (1 pick per day).
func accept(id: String, sim: FlightSim) -> bool:
	var index := _index_of(id)
	if index >= 0:
		return _accept_daily(index, id, sim)
	var charter_index := _charter_index_of(id)
	if charter_index < 0 or _charters[charter_index]["status"] != OPEN:
		push_error("OfferBoard.accept: '%s' is not an open offer" % id)
		return false
	if (
		baggage_problem(_charters[charter_index]) != ""
		or not sim.accept_contract(terms_of(_charters[charter_index]))
	):
		return false
	_charters[charter_index]["status"] = ACCEPTED
	QuitLog.note("charter_accepted")
	changed.emit()
	return true


func _accept_daily(index: int, id: String, sim: FlightSim) -> bool:
	if _offers[index]["status"] != OPEN:
		push_error("OfferBoard.accept: '%s' is not an open offer" % id)
		return false
	if baggage_problem(_offers[index]) != "" or not sim.accept_contract(terms_of(_offers[index])):
		return false
	_offers[index]["status"] = ACCEPTED
	var accepted_day: int = _offers[index]["day"]
	for i in _offers.size():
		if i != index and _offers[i]["day"] == accepted_day and _offers[i]["status"] == OPEN:
			_offers[i]["status"] = DECLINED
	QuitLog.note("offer_accepted")
	changed.emit()
	return true


## Declines every open daily offer (used by the "Pass" action). Leaves
## one-off charters untouched. Returns true when at least one offer was open.
func pass_open_offers() -> bool:
	var any := false
	for offer in _offers:
		if offer["status"] == OPEN:
			offer["status"] = DECLINED
			any = true
	if any:
		changed.emit()
	return any


## True when a daily offer drawn for `day` has already been accepted.
func has_accepted_on_day(day: int) -> bool:
	for offer in _offers:
		if offer["day"] == day and offer["status"] == ACCEPTED:
			return true
	return false


## Removes an open offer or charter from the open list. False (with an error)
## for an unknown or settled offer.
func decline(id: String) -> bool:
	var index := _index_of(id)
	if index >= 0:
		if _offers[index]["status"] != OPEN:
			push_error("OfferBoard.decline: '%s' is not an open offer" % id)
			return false
		_offers[index]["status"] = DECLINED
		changed.emit()
		return true
	var charter_index := _charter_index_of(id)
	if charter_index < 0 or _charters[charter_index]["status"] != OPEN:
		push_error("OfferBoard.decline: '%s' is not an open offer" % id)
		return false
	_charters[charter_index]["status"] = DECLINED
	changed.emit()
	return true


## Counts `day` as a flown departure day for `airline` (+1 normal, +2 for LOYAL_AIRLINE),
## capped at LOYALTY_GOLD_DAYS. True when counted; false if `day` already counted or at cap.
func note_flown(airline: String, day: int, days_to_add := 1) -> bool:
	if tier_of(airline) < 0:
		push_error("OfferBoard.note_flown: '%s' is not an airline the board draws" % airline)
		return false
	if days_to_add < 1:
		push_error("OfferBoard.note_flown: days_to_add %d must be >= 1" % days_to_add)
		return false
	var entry: Dictionary = _loyalty.get(airline, {"days": 0, "last_day": -1})
	if day <= entry["last_day"] or entry["days"] >= LOYALTY_GOLD_DAYS:
		return false
	_loyalty[airline] = {
		"days": mini(int(entry["days"]) + days_to_add, LOYALTY_GOLD_DAYS), "last_day": day
	}
	return true


## Loyalty days counted for `airline`, 0 to LOYALTY_GOLD_DAYS.
func loyal_days(airline: String) -> int:
	return _loyalty.get(airline, {"days": 0})["days"]


static func loyalty_tier_for_days(days: int) -> int:
	if days >= LOYALTY_GOLD_DAYS:
		return LOYALTY_TIER_GOLD
	if days >= LOYALTY_SILVER_DAYS:
		return LOYALTY_TIER_SILVER
	if days >= LOYALTY_BRONZE_DAYS:
		return LOYALTY_TIER_BRONZE
	return LOYALTY_TIER_NONE


static func loyalty_percent_for_tier(tier: int) -> int:
	match tier:
		LOYALTY_TIER_BRONZE:
			return LOYALTY_BRONZE_PERCENT
		LOYALTY_TIER_SILVER:
			return LOYALTY_SILVER_PERCENT
		LOYALTY_TIER_GOLD:
			return LOYALTY_GOLD_PERCENT
	return 0


func loyalty_tier(airline: String) -> int:
	return loyalty_tier_for_days(loyal_days(airline))


func loyalty_fee_percent(airline: String) -> int:
	return loyalty_percent_for_tier(loyalty_tier(airline))


func is_loyal(airline: String) -> bool:
	return loyalty_tier(airline) >= LOYALTY_TIER_BRONZE


func is_hub_eligible(airline: String, stars: float) -> bool:
	return loyalty_tier(airline) == LOYALTY_TIER_GOLD and stars >= HUB_MIN_STARS


## Cozy 1-tier demotion on early contract end: Gold -> Silver (7), Silver -> Bronze (3),
## Bronze -> None (0), None -> 0.
func demote_loyalty(airline: String) -> void:
	if tier_of(airline) < 0:
		push_error("OfferBoard.demote_loyalty: '%s' is not an airline the board draws" % airline)
		return
	var current := loyalty_tier(airline)
	if current == LOYALTY_TIER_GOLD:
		_loyalty[airline]["days"] = LOYALTY_SILVER_DAYS
	elif current == LOYALTY_TIER_SILVER:
		_loyalty[airline]["days"] = LOYALTY_BRONZE_DAYS
	else:
		_loyalty.erase(airline)


func has_hub_grace_used(contract_id: String) -> bool:
	return _hub_grace_used.has(contract_id)


func note_hub_grace_used(contract_id: String) -> void:
	if contract_id != "":
		_hub_grace_used[contract_id] = true


func clear_hub_grace_used(contract_id := "") -> void:
	if contract_id == "":
		_hub_grace_used.clear()
	else:
		_hub_grace_used.erase(contract_id)


## JSON-safe state for a save: every offer, loyalty counts, charters, and Hub grace flags.
func to_snapshot() -> Dictionary:
	var list := []
	for offer in _offers:
		list.append(offer.duplicate())
	var charter_list := []
	for charter in _charters:
		charter_list.append(charter.duplicate())
	var grace_list := _hub_grace_used.keys()
	grace_list.sort()
	var out := {
		"save_version": SAVE_VERSION,
		"offers": list,
		"loyalty": _loyalty.duplicate(true),
		"charters": charter_list,
		"hub_grace_used": grace_list,
		"day1_intro_shown": _day1_intro_shown,
	}
	if not _showcase.is_empty():
		out[SHOWCASE_KEY] = _showcase.duplicate()
	return out


func has_showcase() -> bool:
	return not _showcase.is_empty()


func showcase() -> Dictionary:
	return _showcase.duplicate()


func has_pending_showcase() -> bool:
	return _showcase.get("state", "") == OPEN


func set_showcase(info: Dictionary) -> void:
	_showcase = info.duplicate()
	changed.emit()


func set_showcase_state(next_state: String) -> void:
	if _showcase.is_empty() or not SHOWCASE_STATES.has(next_state):
		return
	_showcase["state"] = next_state
	changed.emit()


## True while from_snapshot() is emitting `changed`.
func is_loading() -> bool:
	return _loading


## True once the Day-1 post-opening OfferPanel intro has been shown for this airport.
func is_day1_intro_shown() -> bool:
	return _day1_intro_shown


## Latches that the Day-1 OfferPanel intro has been shown so it never re-pops.
func mark_day1_intro_shown() -> void:
	_day1_intro_shown = true


## Restores a to_snapshot() dictionary, including one that went through JSON.
func from_snapshot(data: Dictionary) -> bool:
	var loaded: Array[Dictionary] = []
	var loaded_charters: Array[Dictionary] = []
	var loaded_grace := {}
	var loaded_showcase := {}
	var loyalty := {}
	var problem := _load_problem(data, loaded, loaded_charters, loaded_grace, loaded_showcase)
	if problem == "":
		problem = _loyalty_problem(data["loyalty"], loyalty)
	if problem == "":
		problem = _loyal_marks_problem(loaded, loyalty)
	if problem != "":
		push_error("OfferBoard.from_snapshot: %s" % problem)
		return false
	_loading = true
	_offers = loaded
	_charters = loaded_charters
	_loyalty = loyalty
	_hub_grace_used = loaded_grace
	_showcase = loaded_showcase
	_day1_intro_shown = bool(data["day1_intro_shown"])
	changed.emit()
	_loading = false
	return true


## Every draw is made for every offer, in this order, so the RNG advances by
## the same amount whatever the values turn out to be. Day 0 draws uniformly
## over slots_of(traits) (one call); Day 1+ makes one peak-wave roll first and
## then draws from peak/off-peak (or Odd hours' 2 slots), two calls either way.
func _draw(
	day: int,
	number: int,
	rng: RandomNumberGenerator,
	tier: int,
	runway_class: String,
	traits: Dictionary
) -> Dictionary:
	var airlines: Array = []
	for unlocked in range(tier + 1):
		# A tier whose airlines fly nothing the runway takes stays off the board;
		# the pick below is still one draw.
		if not offered_sizes(unlocked, runway_class).is_empty():
			airlines.append_array(TIER_AIRLINES[unlocked])
	var airline: String = airlines[rng.randi_range(0, airlines.size() - 1)]
	var own := tier_of(airline)
	var sizes := offered_sizes(own, runway_class)
	var destination: String = DESTINATIONS[rng.randi_range(0, DESTINATIONS.size() - 1)]
	var slots := slots_of(traits)
	var minute := _draw_departure_minute(day, rng, traits, slots)
	# A pick among one size would skip its draw, so the range is never below two and
	# the RNG advances the same whatever the offered sizes are.
	var size: String = sizes.keys()[rng.randi_range(0, maxi(sizes.size(), 2) - 1) % sizes.size()]
	var booked_range: Array = sizes[size]
	var fees: Array = fee_range_for(own, size)
	return {
		"id": "O%dN%d" % [day, number],
		"day": day,
		"airline": airline,
		"destination": destination,
		"departure_minute": minute,
		"plane_size": size,
		"booked_passengers": rng.randi_range(booked_range[0], booked_range[1]),
		"fee_per_passenger": rng.randi_range(fees[0], fees[1]),
		"status": OPEN,
	}


static func _draw_departure_minute(
	day: int, rng: RandomNumberGenerator, traits: Dictionary, slots: Array[int]
) -> int:
	if day == 0:
		return slots[rng.randi_range(0, slots.size() - 1)]
	var peak_roll := rng.randi_range(0, 99)
	if OfferTraits.window_widening(traits) > 0:
		return slots[rng.randi_range(0, slots.size() - 1)]
	var target_peak := peak_roll < int(round(PEAK_OFFER_CHANCE * 100.0))
	var pool := _peak_slots() if target_peak else _off_peak_slots()
	return pool[rng.randi_range(0, pool.size() - 1)]


static func _hub_roll(world_seed: int, day: int, number: int) -> bool:
	var text := (
		"gmmf-hub-offer|%s|%s|%s|%s"
		% [str(HUB_SEED_VERSION), str(world_seed), str(day), str(number)]
	)
	var value := IncidentRoll.fnv1a_32(text.to_utf8_buffer())
	var stream := IncidentRoll.new(value if value != 0 else 1)
	return stream.below(100) < HUB_OFFER_CHANCE_PERCENT


## Gives a freshly drawn `offer` its frozen `traits`, loyalty tier, and Hub flag,
## folding traits, loyalty + Hub bonuses, and peak demand into its fee and bookings.
static func _give_traits(
	offer: Dictionary, traits: Dictionary, offer_tier: int, is_hub := false
) -> void:
	var booked_range: Array = TIER_SIZES[tier_of(offer["airline"])][offer["plane_size"]]
	offer[FlightContract.TRAITS_KEY] = traits
	offer[LOYAL_TIER_KEY] = offer_tier
	offer[LOYAL_KEY] = offer_tier > LOYALTY_TIER_NONE
	offer[HUB_KEY] = is_hub
	var bonus := loyalty_percent_for_tier(offer_tier) + (HUB_FEE_BONUS_PERCENT if is_hub else 0)
	var base_fee := _fee_of(offer["fee_per_passenger"], traits, bonus)
	offer["fee_per_passenger"] = apply_peak_bonus(base_fee, int(offer["departure_minute"]))
	offer["booked_passengers"] = OfferTraits.booked_of(
		offer["booked_passengers"], booked_range[1], traits
	)


## Moves `offer` to `new_minute`, adding or stripping the +15% peak bonus when
## crossing the peak/off-peak boundary.
static func _set_departure_minute(offer: Dictionary, new_minute: int) -> void:
	var old_minute := int(offer["departure_minute"])
	if old_minute == new_minute:
		return
	if is_peak_minute(old_minute) != is_peak_minute(new_minute):
		var base := _base_fee_before_peak(int(offer["fee_per_passenger"]), old_minute)
		offer["fee_per_passenger"] = apply_peak_bonus(base, new_minute)
	offer["departure_minute"] = new_minute


static func _base_fee_before_peak(fee: int, departure_minute: int) -> int:
	if not is_peak_minute(departure_minute):
		return fee
	@warning_ignore("integer_division")
	var base := (fee * 100 + 50 + PEAK_FARE_BONUS_PERCENT - 1) / (100 + PEAK_FARE_BONUS_PERCENT)
	if apply_peak_bonus(base, departure_minute) == fee:
		return base
	return int(round(float(fee) * 100.0 / float(100 + PEAK_FARE_BONUS_PERCENT)))


## Moves the departures of a day's freshly drawn `offers` (in draw order) onto
## distinct slots `flights` has room for now (decision
## airline-offers-pick-1-of-3-side-by-side-spin-away-discard). Day 2+ (day >= 1)
## orders candidate slots wave-aware (same wave -> other peak bank -> remaining
## slots); Day 1 (day == 0) preserves uniform _pick ordering for gentle
## afternoon/evening pacing. Any offer for which fewer than FIT_OFFERS distinct
## fitting slots exist falls back to a push slot (needs another gate) or keeps
## its drawn slot. Moving across the peak/off-peak boundary always updates fee.
static func _fit(offers: Array[Dictionary], flights: FlightSim, min_minute := -1) -> void:
	if offers.is_empty():
		return
	var wave_aware := int(offers[0].get("day", 0)) >= 1
	var cache := {}
	var used_minutes := {}
	var chosen_terms: Array[Dictionary] = []
	var fit_limit := mini(FIT_OFFERS, offers.size())
	for index in fit_limit:
		var offer: Dictionary = offers[index]
		var slots := slots_of(offer[FlightContract.TRAITS_KEY])
		var drawn := [maxi(slots.find(int(offer["departure_minute"])), 0), slots.size()]
		var fitting := _slots_where(flights, offer, cache, true, min_minute)
		var ordered := (
			_wave_ordered_slots(fitting, offer)
			if wave_aware
			else _rotate_from(fitting, _pick(drawn, fitting.size()))
		)
		var minute := _pick_distinct_fit_minute(flights, offer, ordered, used_minutes, chosen_terms)
		if minute >= 0:
			_set_departure_minute(offer, minute)
			used_minutes[minute] = true
			chosen_terms.append(_terms_at(offer, minute))
			continue
		var pushes := _slots_where(flights, offer, cache, false, min_minute)
		var ordered_pushes := (
			_wave_ordered_slots(pushes, offer)
			if wave_aware
			else _rotate_from(pushes, _pick(drawn, pushes.size()))
		)
		var push_minute := _first_unused_minute(ordered_pushes, used_minutes)
		if push_minute >= 0:
			_set_departure_minute(offer, push_minute)
			used_minutes[push_minute] = true
		elif (
			min_minute >= 0
			and not ordered.is_empty()
			and int(offer["departure_minute"]) < _offer_min_minute(flights, offer, min_minute)
		):
			_set_departure_minute(offer, ordered[0])
	for index in range(fit_limit, offers.size()):
		var offer: Dictionary = offers[index]
		var slots := slots_of(offer[FlightContract.TRAITS_KEY])
		var drawn := [maxi(slots.find(int(offer["departure_minute"])), 0), slots.size()]
		var pushes := _slots_where(flights, offer, cache, false, min_minute)
		var ordered_pushes := (
			_wave_ordered_slots(pushes, offer)
			if wave_aware
			else _rotate_from(pushes, _pick(drawn, pushes.size()))
		)
		if not ordered_pushes.is_empty():
			_set_departure_minute(offer, ordered_pushes[0])


static func _wave_ordered_slots(candidates: Array[int], offer: Dictionary) -> Array[int]:
	if candidates.is_empty():
		return []
	var traits: Dictionary = offer[FlightContract.TRAITS_KEY]
	var target := int(offer["departure_minute"])
	var slots := slots_of(traits)
	var drawn := [maxi(slots.find(target), 0), slots.size()]
	if OfferTraits.window_widening(traits) > 0:
		return _rotate_from(candidates, _pick(drawn, candidates.size()))
	var target_wave := peak_wave(target)
	var same: Array[int] = []
	var other_peak: Array[int] = []
	var rest: Array[int] = []
	for minute in candidates:
		var wave := peak_wave(minute)
		if wave == target_wave:
			same.append(minute)
		elif target_wave != "" and wave != "":
			other_peak.append(minute)
		else:
			rest.append(minute)
	var out: Array[int] = []
	if not same.is_empty():
		var same_start := same.find(target)
		if same_start < 0:
			var wave_pool := _wave_slots(target_wave)
			var wave_idx := maxi(wave_pool.find(target), 0)
			same_start = _pick([wave_idx, wave_pool.size()], same.size())
		out.append_array(_rotate_from(same, same_start))
	if not other_peak.is_empty():
		var wave_pool := _wave_slots(target_wave)
		var wave_idx := maxi(wave_pool.find(target), 0)
		var other_start := _pick([wave_idx, maxi(wave_pool.size(), 1)], other_peak.size())
		out.append_array(_rotate_from(other_peak, other_start))
	if not rest.is_empty():
		out.append_array(_rotate_from(rest, _pick(drawn, rest.size())))
	return out


static func _rotate_from(items: Array[int], start: int) -> Array[int]:
	var out: Array[int] = []
	var count := items.size()
	for step in count:
		out.append(items[(start + step) % count])
	return out


static func _slot_key(offer: Dictionary, min_minute: int) -> String:
	var traits: Dictionary = offer[FlightContract.TRAITS_KEY]
	return "%s|%s|%d" % [offer["plane_size"], FlightContract.window(traits), min_minute]


static func _pick_distinct_fit_minute(
	flights: FlightSim,
	offer: Dictionary,
	ordered: Array[int],
	used_minutes: Dictionary,
	chosen_terms: Array[Dictionary]
) -> int:
	var first_distinct := -1
	for minute in ordered:
		if used_minutes.has(minute):
			continue
		if first_distinct < 0:
			first_distinct = minute
		if chosen_terms.is_empty():
			return minute
		if FlightFit.fits(flights, _terms_at(offer, minute), chosen_terms):
			return minute
	return first_distinct


static func _first_unused_minute(ordered: Array[int], used_minutes: Dictionary) -> int:
	for minute in ordered:
		if not used_minutes.has(minute):
			return minute
	return ordered[0] if not ordered.is_empty() else -1


## The departure minutes, earliest first, at which `offer` fits `flights` now
## (`fitting`), or at which only a free gate is missing (not `fitting`).
## `cache` keeps the FlightFit assessments per minute for each plane size and
## departure window: an offer's fit depends only on its plane size, its
## departure and the window its traits allow (FlightContract.window), not its
## other terms. The second look at a gate blocker is taken only when a push slot
## is asked for.
static func _offer_min_minute(flights: FlightSim, offer: Dictionary, min_minute: int) -> int:
	if min_minute < 0:
		return -1
	if flights == null:
		return min_minute
	var day := int(offer.get("day", GameCalendar.day_of(flights.tick, flights.epoch)))
	var min_tick := flights.tick + FlightTimetable.issue_lead(offer)
	var since_day := min_tick - GameCalendar.day_start(day, flights.epoch)
	var class_min := (
		0 if since_day <= 0 else -GameCalendar.floor_div(-since_day, GameCalendar.TICKS_PER_MINUTE)
	)
	return maxi(min_minute, class_min)


static func _slots_where(
	flights: FlightSim, offer: Dictionary, cache: Dictionary, fitting: bool, min_minute := -1
) -> Array[int]:
	var traits: Dictionary = offer[FlightContract.TRAITS_KEY]
	var effective_min := _offer_min_minute(flights, offer, min_minute)
	var key := _slot_key(offer, effective_min)
	if not cache.has(key):
		var by_minute := {}
		for minute in slots_of(traits):
			if effective_min >= 0 and minute < effective_min:
				continue
			by_minute[minute] = FlightFit.assess(flights, _terms_at(offer, minute), [], false)
		cache[key] = by_minute
	var out: Array[int] = []
	for minute: int in cache[key]:
		var assessment: Dictionary = cache[key][minute]
		if fitting:
			if assessment["fits"]:
				out.append(minute)
		elif assessment["blocker"] == FlightSim.BLOCKER_GATE:
			if not assessment.has("looked_again"):
				assessment["looked_again"] = true
				assessment["another_gate_helps"] = FlightFit.another_gate_helps(
					flights, _terms_at(offer, minute)
				)
			if assessment["another_gate_helps"]:
				out.append(minute)
	return out


## The candidate of `count` that drawn slot `drawn` ([r, d]: index r of the d
## slots the offer was drawn from) maps to: floor(r * count / d), which spreads
## the draws evenly over the candidates (a remainder would favour the first
## ones), and reaches the last candidate from the last slot of either window.
static func _pick(drawn: Array, count: int) -> int:
	@warning_ignore("integer_division")
	return int(drawn[0]) * count / int(drawn[1])


## The contract terms of `offer` departing at `minute` instead.
static func _terms_at(offer: Dictionary, minute: int) -> Dictionary:
	var terms := terms_of(offer)
	terms["departure_minute"] = minute
	return terms


## Marks every open offer drawn before `day` expired; true if any was.
func _expire_before(day: int) -> bool:
	var any := false
	for offer in _offers:
		if offer["status"] == OPEN and offer["day"] < day:
			offer["status"] = EXPIRED
			any = true
	return any


## Marks every open charter drawn before `day` expired; true if any was.
func _expire_charters_before(day: int) -> bool:
	var any := false
	for charter in _charters:
		if charter["status"] == OPEN and int(charter["day"]) < day:
			charter["status"] = EXPIRED
			any = true
	return any


func _quiet_gap_slots(day: int, now: int, epoch: int, flights: FlightSim) -> Array[int]:
	var out: Array[int] = []
	var min_tick := now + CHARTER_MIN_LEAD_MINUTES * GameCalendar.TICKS_PER_MINUTE
	var max_tick := now + CHARTER_MAX_LEAD_MINUTES * GameCalendar.TICKS_PER_MINUTE
	for minute in slots_of({}):
		var dep_tick := GameCalendar.tick_at(day, minute, epoch)
		if dep_tick < min_tick or dep_tick > max_tick:
			continue
		if _near_existing_charter(day, minute):
			continue
		if _is_quiet_gap_slot(flights, day, minute, epoch):
			out.append(minute)
	return out


func _near_existing_charter(day: int, minute: int) -> bool:
	for charter in _charters:
		if int(charter["day"]) == day:
			if absi(int(charter["departure_minute"]) - minute) < CHARTER_COOLDOWN_MINUTES:
				return true
	return false


static func _is_quiet_gap_slot(flights: FlightSim, day: int, minute: int, epoch: int) -> bool:
	var terms := {
		"id": "CHGAPCHECK",
		"airline": AIRLINES[0],
		"destination": DESTINATIONS[0],
		"departure_minute": minute,
		"plane_size": PlaneClasses.SMALL,
		"booked_passengers": STARTER_SIZES[PlaneClasses.SMALL][0],
		"fee_per_passenger": SMALL_FEE_MIN,
		FlightContract.TRAITS_KEY: {},
		FlightContract.ONE_OFF_DAY_KEY: day,
	}
	var grounds := flights.stand_grounds()
	for stand_id: String in flights.all_stand_ids():
		var ground: Dictionary = grounds.get(stand_id, {})
		if ground.is_empty():
			continue
		var candidate := FlightContract.assigned(
			terms.merged({"first_day": day}), stand_id, ground["stand"], stand_id
		)
		if candidate.is_empty():
			continue
		var c_starts := FlightTimetable.starts_for(candidate, day, epoch)
		var c_hold := FlightTimetable.gate_hold_span(c_starts, PlaneClasses.SMALL)
		var win_start := c_hold[0] - CHARTER_GAP_MARGIN_TICKS
		var win_end := c_hold[1] + CHARTER_GAP_MARGIN_TICKS
		if not _gate_quiet_over(flights, stand_id, day, epoch, win_start, win_end):
			continue
		if flights.trial_assignment(terms, [], false, stand_id).get("stand", "") == stand_id:
			return true
	return false


static func _gate_quiet_over(
	flights: FlightSim, gate: String, day: int, epoch: int, win_start: int, win_end: int
) -> bool:
	for fid in flights.flight_ids():
		if flights.flight_gate(fid) != gate and flights.flight_stand_id(fid) != gate:
			continue
		var starts: Array[int] = []
		for s in FlightSim.STATE_COUNT:
			starts.append(flights.state_start(fid, s))
		var cid := flights.flight_contract_id(fid)
		var p_size: String = (
			flights.contract_of(cid).get("plane_size", PlaneClasses.MEDIUM)
			if cid != ""
			else PlaneClasses.MEDIUM
		)
		var hold := FlightTimetable.gate_hold_span(starts, p_size)
		if FlightTimetable.holds_overlap(hold[0], hold[1], win_start, win_end):
			return false
	var start_days := flights.start_days
	for cid in flights.contract_ids():
		var other := flights.contract_of(cid)
		var other_stand := BusGatePairing.stand_id_of(other)
		if (other["gate"] != gate and other_stand != gate) or flights.contract_end_day(cid) >= 0:
			continue
		var check_days: Array[int] = [day - 1, day, day + 1]
		if FlightContract.is_charter(other):
			check_days = [FlightContract.one_off_day(other)]
		for d in check_days:
			if d < int(start_days.get(cid, 0)):
				continue
			if flights.state_of(FlightTimetable.occurrence_id(cid, d)) >= 0:
				continue
			var hold := FlightTimetable.gate_hold_span(
				FlightTimetable.starts_for(other, d, epoch), other["plane_size"]
			)
			if FlightTimetable.holds_overlap(hold[0], hold[1], win_start, win_end):
				return false
	return true


static func _charter_seed(world_seed: int, day: int, number: int) -> int:
	var text := (
		"gmmf-charter|%s|%s|%s|%s"
		% [str(CHARTER_SEED_VERSION), str(world_seed), str(day), str(number)]
	)
	var value := IncidentRoll.fnv1a_32(text.to_utf8_buffer())
	return value if value != 0 else 1


static func _charter_number(id: String) -> int:
	var split := id.find("N")
	if split < 3 or not id.begins_with(CHARTER_PREFIX):
		return -1
	var number_text := id.substr(split + 1)
	return number_text.to_int() if number_text.is_valid_int() else -1


func _charter_index_of(id: String) -> int:
	for i in _charters.size():
		if _charters[i]["id"] == id:
			return i
	return -1


## Marks every open offer on `day` expired when a mid-day refill replaces them.
func _expire_day(day: int) -> void:
	for offer in _offers:
		if offer["status"] == OPEN and offer["day"] == day:
			offer["status"] = EXPIRED


static func _draw_args_valid(day: int, tier: int, runway_class: String) -> bool:
	if day < 0 or day > FlightContract.MAX_DAY:
		push_error("OfferBoard: day %d is outside 0..%d" % [day, FlightContract.MAX_DAY])
		return false
	if tier < 0 or tier > MAX_TIER:
		push_error("OfferBoard: tier %d is outside 0..%d" % [tier, MAX_TIER])
		return false
	if not PlaneClasses.is_plane_class(runway_class):
		push_error("OfferBoard: runway class '%s' is not a plane class" % runway_class)
		return false
	return true


static func _refill_seed(world_seed: int, day: int, wave: int) -> int:
	var text := (
		"gmmf-offer-refill|%s|%s|%s|%s"
		% [str(REFILL_SEED_VERSION), str(world_seed), str(day), str(wave)]
	)
	var value := IncidentRoll.fnv1a_32(text.to_utf8_buffer())
	return value if value != 0 else 1


static func _offer_number(id: String) -> int:
	var split := id.find("N")
	if split < 2 or not id.begins_with("O"):
		return -1
	var number_text := id.substr(split + 1)
	return number_text.to_int() if number_text.is_valid_int() else -1


func _has_day(day: int) -> bool:
	for offer in _offers:
		if offer["day"] == day:
			return true
	return false


func _index_of(id: String) -> int:
	for i in _offers.size():
		if _offers[i]["id"] == id:
			return i
	return -1


## "" and `into` filled with the saved offers, `into_charters` with saved
## charters, and `into_grace` with Hub grace flags, or what is wrong with `data`.
func _load_problem(
	data: Dictionary,
	into: Array[Dictionary],
	into_charters: Array[Dictionary],
	into_grace: Dictionary,
	into_showcase: Dictionary
) -> String:
	var problem := _top_problem(data)
	if problem != "":
		return problem
	var seen := {}
	var per_day := {}
	for entry in data["offers"]:
		problem = _offer_problem(entry)
		if problem != "":
			return problem
		var offer := {}
		for key in OFFER_KEYS:
			var value: Variant = entry[key]
			offer[key] = int(value) if typeof(value) == TYPE_FLOAT else value
		offer[FlightContract.TRAITS_KEY] = OfferTraits.frozen(entry[FlightContract.TRAITS_KEY])
		if seen.has(offer["id"]):
			return "offer id '%s' appears twice" % offer["id"]
		seen[offer["id"]] = true
		per_day[offer["day"]] = per_day.get(offer["day"], 0) + 1
		into.append(offer)
	# Ids are unique and canonical for their day, so a contiguous multiple of
	# OFFERS_PER_DAY holds every batch of that day.
	for day in per_day:
		var count := int(per_day[day])
		if count % OFFERS_PER_DAY != 0 or count > MAX_DAY_OFFERS:
			return "day %d must hold a whole set of %d offers" % [day, OFFERS_PER_DAY]
		for number in range(1, count + 1):
			if not seen.has("O%dN%d" % [day, number]):
				return "day %d is missing offer O%dN%d" % [day, day, number]
	problem = _status_problem(into, per_day)
	if problem == "":
		problem = _charters_load_problem(data.get("charters", []), into, into_charters)
	if problem == "":
		problem = _grace_load_problem(data.get("hub_grace_used", []), into_grace)
	if problem == "" and data.has(SHOWCASE_KEY):
		problem = _showcase_load_problem(data[SHOWCASE_KEY], into_showcase)
	return problem


static func _showcase_load_problem(entry: Variant, into: Dictionary) -> String:
	if typeof(entry) != TYPE_DICTIONARY:
		return "showcase must be a dictionary"
	var raw: Dictionary = entry
	for key in raw.keys():
		if not SHOWCASE_KEYS.has(key):
			return "unknown showcase key '%s'" % key
	for key in SHOWCASE_KEYS:
		if not raw.has(key):
			return "missing showcase key '%s'" % key
	if not SHOWCASE_STATES.has(raw["state"]):
		return "showcase state '%s' is invalid" % str(raw["state"])
	for text_key in ["id", "airline", "destination"]:
		if typeof(raw[text_key]) != TYPE_STRING or String(raw[text_key]) == "":
			return "showcase %s must be a non-empty string" % text_key
	if typeof(raw["needs_runway"]) != TYPE_BOOL:
		return "showcase needs_runway must be a bool"
	var pax_range := PlaneClasses.passenger_range(PlaneClasses.MEDIUM)
	var bounds := {
		"day": [0, FlightContract.MAX_DAY],
		"departure_minute": [0, GameCalendar.MINUTES_PER_DAY - 1],
		"booked_passengers": [int(pax_range[0]), int(pax_range[1])],
		"fee_per_passenger": [1, FlightContract.MAX_FEE],
		"bonus": [0, FlightContract.MAX_FEE],
	}
	for int_key: String in bounds:
		var val: Variant = raw[int_key]
		var lo: int = bounds[int_key][0]
		var hi: int = bounds[int_key][1]
		if not WholeNumber.is_whole(val) or int(val) < lo or int(val) > hi:
			return "showcase %s must be a whole number in %d..%d" % [int_key, lo, hi]
	for key in SHOWCASE_KEYS:
		var value: Variant = raw[key]
		into[key] = int(value) if typeof(value) == TYPE_FLOAT else value
	return ""


static func _grace_load_problem(entries: Array, into: Dictionary) -> String:
	for entry: Variant in entries:
		if typeof(entry) != TYPE_STRING or entry == "":
			return "hub_grace_used entries must be non-empty strings"
		if into.has(entry):
			return "hub_grace_used names '%s' twice" % entry
		into[entry] = true
	return ""


func _charters_load_problem(
	entries: Array, offers: Array[Dictionary], into: Array[Dictionary]
) -> String:
	var seen := {}
	var per_day := {}
	var latest_offer_day := -1
	for offer in offers:
		latest_offer_day = maxi(latest_offer_day, int(offer["day"]))
	var open_count := 0
	var problem := ""
	for entry in entries:
		problem = _charter_problem(entry)
		if problem != "":
			break
		var charter := {}
		for key in CHARTER_KEYS:
			var value: Variant = entry[key]
			charter[key] = int(value) if typeof(value) == TYPE_FLOAT else value
		charter[FlightContract.TRAITS_KEY] = OfferTraits.frozen(entry[FlightContract.TRAITS_KEY])
		if seen.has(charter["id"]):
			problem = "charter id '%s' appears twice" % charter["id"]
			break
		seen[charter["id"]] = true
		per_day[charter["day"]] = per_day.get(charter["day"], 0) + 1
		if charter["status"] == OPEN:
			open_count += 1
			if latest_offer_day >= 0 and int(charter["day"]) < latest_offer_day:
				problem = (
					"charter %s is open but day %d has started" % [charter["id"], latest_offer_day]
				)
				break
		into.append(charter)
	if problem == "" and open_count > 1:
		problem = "at most one charter may be open"
	if problem == "":
		problem = _charter_days_problem(per_day, seen)
	return problem


func _charter_days_problem(per_day: Dictionary, seen: Dictionary) -> String:
	for day in per_day:
		var count := int(per_day[day])
		if count > MAX_CHARTERS_PER_DAY:
			return "day %d has more than %d charters" % [day, MAX_CHARTERS_PER_DAY]
		for number in range(1, count + 1):
			if not seen.has("%s%dN%d" % [CHARTER_PREFIX, day, number]):
				return "day %d is missing charter %s%dN%d" % [day, CHARTER_PREFIX, day, number]
	return ""


func _charter_problem(entry: Variant) -> String:
	if typeof(entry) != TYPE_DICTIONARY:
		return "a charter must be a dictionary"
	var problem := ""
	for key in entry.keys():
		if not CHARTER_KEYS.has(key):
			problem = "unknown charter key '%s'" % key
			break
	for key in CHARTER_KEYS:
		if problem == "" and not entry.has(key):
			problem = "missing charter key '%s'" % key
	if problem == "" and not STATUSES.has(entry["status"]):
		problem = "status must be one of %s" % [STATUSES]
	var day: Variant = entry.get("day")
	if (
		problem == ""
		and (not WholeNumber.is_whole(day) or int(day) < 0 or int(day) > FlightContract.MAX_DAY)
	):
		problem = "day must be a whole number from 0 to %d" % FlightContract.MAX_DAY
	if problem == "" and int(entry[FlightContract.ONE_OFF_DAY_KEY]) != int(day):
		problem = "charter %s one_off_day must match day" % entry["id"]
	if (
		problem == ""
		and (not WholeNumber.is_whole(entry["cutoff_tick"]) or int(entry["cutoff_tick"]) < 0)
	):
		problem = "charter %s cutoff_tick must be a non-negative whole number" % entry["id"]
	if problem == "":
		problem = FlightContract.problem(terms_of(entry), FlightContract.TERM_KEYS)
	if problem == "":
		problem = _charter_drawable_problem(entry)
	return problem


func _charter_drawable_problem(entry: Dictionary) -> String:
	var day := int(entry["day"])
	var number := _charter_number(str(entry["id"]))
	var problem := ""
	if str(entry["id"]) != "%s%dN%d" % [CHARTER_PREFIX, day, number] or number < 1:
		problem = "charter id '%s' is not a valid id for day %d" % [entry["id"], day]
	elif number > MAX_CHARTERS_PER_DAY:
		problem = "charter id '%s' exceeds daily cap" % entry["id"]
	elif not AIRLINES.has(entry["airline"]) or not DESTINATIONS.has(entry["destination"]):
		problem = "charter %s has an airline or destination the board never draws" % entry["id"]
	elif entry["plane_size"] != PlaneClasses.SMALL:
		problem = "charter %s must be a small plane" % entry["id"]
	elif typeof(entry[LOYAL_KEY]) != TYPE_BOOL or entry[LOYAL_KEY]:
		problem = "charter %s loyal must be false" % entry["id"]
	elif not (entry[FlightContract.TRAITS_KEY] as Dictionary).is_empty():
		problem = "charter %s must have plain traits" % entry["id"]
	return problem if problem != "" else _charter_range_problem(entry)


static func _charter_range_problem(entry: Dictionary) -> String:
	var pax_range: Array = STARTER_SIZES[PlaneClasses.SMALL]
	var booked := int(entry["booked_passengers"])
	if booked < int(pax_range[0]) or booked > int(pax_range[1]):
		return "charter %s books %d passengers outside small range" % [entry["id"], booked]
	var fees: Array = fee_range_for(0, PlaneClasses.SMALL)
	var fee := int(entry["fee_per_passenger"])
	if fee < int(fees[0]) or fee > int(fees[1]):
		return "charter %s fee %d is outside small range" % [entry["id"], fee]
	if not slots_of({}).has(int(entry["departure_minute"])):
		return "charter %s departs off the board's departure slots" % entry["id"]
	return ""


## "" when the statuses are ones a run could have saved: offers expire when a
## later day starts, and on the latest day an earlier batch may expire when a
## refill replaces it while only the latest batch may remain open.
func _status_problem(offers: Array[Dictionary], per_day: Dictionary) -> String:
	var latest := -1
	for offer in offers:
		latest = maxi(latest, offer["day"])
	if latest < 0:
		return ""
	var latest_batch_start := int(per_day[latest]) - OFFERS_PER_DAY + 1
	for offer in offers:
		if offer["day"] < latest:
			if offer["status"] == OPEN:
				return "offer %s is open but day %d has started" % [offer["id"], latest]
		else:
			var number := _offer_number(offer["id"])
			if offer["status"] == OPEN and number < latest_batch_start:
				return "offer %s is open from an earlier batch on day %d" % [offer["id"], latest]
			if offer["status"] == EXPIRED and number >= latest_batch_start:
				return "offer %s is expired but no later day is recorded" % offer["id"]
	return ""


## "" when `data` holds SAVE_KEYS ("charters" and "hub_grace_used" optional).
func _top_problem(data: Dictionary) -> String:
	for key in data.keys():
		if not SAVE_KEYS.has(key):
			return "unknown key '%s'" % key
	for key in ["save_version", "offers", "loyalty", "day1_intro_shown"]:
		if not data.has(key):
			return "missing key '%s'" % key
	if not WholeNumber.is_whole(data["save_version"]) or data["save_version"] != SAVE_VERSION:
		return "save_version must be %d" % SAVE_VERSION
	var problem := ""
	if typeof(data["offers"]) != TYPE_ARRAY:
		problem = "offers must be an array"
	elif typeof(data["day1_intro_shown"]) != TYPE_BOOL:
		problem = "day1_intro_shown must be a bool"
	elif data.has("charters") and typeof(data["charters"]) != TYPE_ARRAY:
		problem = "charters must be an array"
	elif data.has("hub_grace_used") and typeof(data["hub_grace_used"]) != TYPE_ARRAY:
		problem = "hub_grace_used must be an array"
	return problem


## "" when `entry` is exactly OFFER_KEYS with valid values.
func _offer_problem(entry: Variant) -> String:
	if typeof(entry) != TYPE_DICTIONARY:
		return "an offer must be a dictionary"
	for key in entry.keys():
		if not OFFER_KEYS.has(key):
			return "unknown offer key '%s'" % key
	for key in OFFER_KEYS:
		if not entry.has(key):
			return "missing offer key '%s'" % key
	if not STATUSES.has(entry["status"]):
		return "status must be one of %s" % [STATUSES]
	var day: Variant = entry["day"]
	if not WholeNumber.is_whole(day) or day < 0 or day > FlightContract.MAX_DAY:
		return "day must be a whole number from 0 to %d" % FlightContract.MAX_DAY
	var problem := FlightContract.problem(terms_of(entry), FlightContract.TERM_KEYS)
	if problem == "":
		problem = _undrawable_problem(entry)
	return problem


## "" when `entry`, already valid as a contract, is something _draw could have
## made: a canonical id for its day, and every term inside the draw's ranges.
## Reads the same constants _draw does, so the two cannot drift apart.
func _undrawable_problem(entry: Dictionary) -> String:
	var day := int(entry["day"])
	var number := _offer_number(entry["id"])
	if str(entry["id"]) != "O%dN%d" % [day, number] or number < 1 or number > MAX_DAY_OFFERS:
		return "offer id '%s' is not a valid id for day %d" % [entry["id"], day]
	var tier := tier_of(entry["airline"])
	if tier < 0 or not DESTINATIONS.has(entry["destination"]):
		return "offer %s has an airline or destination the board never draws" % entry["id"]
	if not TIER_SIZES[tier].has(entry["plane_size"]):
		return "offer %s has a plane size the board never draws" % entry["id"]
	var problem := _loyalty_fields_problem(entry)
	return problem if problem != "" else _range_problem(entry)


static func _loyalty_fields_problem(entry: Dictionary) -> String:
	if typeof(entry[LOYAL_KEY]) != TYPE_BOOL:
		return "'%s' must be true or false" % LOYAL_KEY
	var offer_tier: Variant = entry[LOYAL_TIER_KEY]
	if (
		not WholeNumber.is_whole(offer_tier)
		or int(offer_tier) < LOYALTY_TIER_NONE
		or int(offer_tier) > LOYALTY_TIER_GOLD
	):
		return "'%s' must be 0 to %d" % [LOYAL_TIER_KEY, LOYALTY_TIER_GOLD]
	if typeof(entry[HUB_KEY]) != TYPE_BOOL:
		return "'%s' must be true or false" % HUB_KEY
	if bool(entry[LOYAL_KEY]) != (int(offer_tier) > LOYALTY_TIER_NONE):
		return "offer %s loyal and loyalty_tier disagree" % entry["id"]
	if bool(entry[HUB_KEY]) and int(offer_tier) != LOYALTY_TIER_GOLD:
		return "offer %s cannot be a Hub contract without Gold loyalty" % entry["id"]
	return ""


## "" when the passengers, fee and departure are values _draw and its traits
## (_give_traits) can produce for the entry's airline tier.
func _range_problem(entry: Dictionary) -> String:
	var tier := tier_of(entry["airline"])
	var traits: Dictionary = entry[FlightContract.TRAITS_KEY]
	var booked_range: Array = TIER_SIZES[tier][entry["plane_size"]]
	var fewest := OfferTraits.fewest_booked(booked_range[0], booked_range[1], traits)
	var booked := int(entry["booked_passengers"])
	if booked < fewest or booked > booked_range[1]:
		return "offer %s books %d passengers outside its size's range" % [entry["id"], booked]
	var fee := int(entry["fee_per_passenger"])
	var minute := int(entry["departure_minute"])
	if not _fee_drawable(
		fee,
		fee_range_for(tier, entry["plane_size"]),
		traits,
		int(entry[LOYAL_TIER_KEY]),
		bool(entry[HUB_KEY]),
		minute
	):
		return "offer %s has a fee no drawn fee of its tier gives" % entry["id"]
	if not slots_of(traits).has(minute):
		return "offer %s departs off the board's departure slots" % entry["id"]
	return ""


## The fee an offer of drawn fee `fee` pays with `traits` and `bonus_percent`.
static func _fee_of(fee: int, traits: Dictionary, bonus_percent: int) -> int:
	return OfferTraits.fee_with_bonus(OfferTraits.fee_of(fee, traits), bonus_percent)


## Whether some drawn fee in `fees` ([lowest, highest]) gives `fee` through
## _fee_of and apply_peak_bonus at `departure_minute`.
static func _fee_drawable(
	fee: int, fees: Array, traits: Dictionary, offer_tier: int, is_hub: bool, departure_minute := -1
) -> bool:
	var bonus := loyalty_percent_for_tier(offer_tier) + (HUB_FEE_BONUS_PERCENT if is_hub else 0)
	for drawn in range(fees[0], fees[1] + 1):
		if apply_peak_bonus(_fee_of(drawn, traits, bonus), departure_minute) == fee:
			return true
	return false


## "" when every offer's loyalty_tier is valid given the saved count: day <= 1
## initial offers cannot already be loyal, and any offer drawn after an airline's
## last_day must carry at least its current loyalty_tier (demoted airlines may
## keep higher historical offer tiers).
static func _loyal_marks_problem(offers: Array[Dictionary], loyalty: Dictionary) -> String:
	for offer in offers:
		var offer_tier := int(offer[LOYAL_TIER_KEY])
		if offer["day"] <= 1 and _offer_number(offer["id"]) <= OFFERS_PER_DAY and offer_tier > 0:
			return (
				"offer %s is marked loyalty tier %d too early on day %d"
				% [offer["id"], offer_tier, offer["day"]]
			)
		var entry: Dictionary = loyalty.get(offer["airline"], {"days": 0, "last_day": -1})
		var required_tier := loyalty_tier_for_days(int(entry["days"]))
		if required_tier > LOYALTY_TIER_NONE and offer["day"] > entry["last_day"]:
			if offer_tier < required_tier:
				return (
					"offer %s has loyalty tier %d below %s's tier %d on day %d"
					% [offer["id"], offer_tier, offer["airline"], required_tier, offer["day"]]
				)
	return ""


## "" and `into` filled with the saved airline loyalty counts, or what is wrong.
static func _loyalty_problem(saved: Variant, into: Dictionary) -> String:
	if typeof(saved) != TYPE_DICTIONARY:
		return "loyalty must be a dictionary"
	for airline: Variant in saved:
		if typeof(airline) != TYPE_STRING or tier_of(airline) < 0:
			return "loyalty names '%s', not an airline the board draws" % [airline]
		var entry: Variant = saved[airline]
		if typeof(entry) != TYPE_DICTIONARY:
			return "loyalty of %s must be a dictionary" % airline
		var keys: Array = (entry as Dictionary).keys()
		keys.sort()
		if keys != LOYALTY_KEYS:
			return "loyalty of %s holds exactly %s, not %s" % [airline, LOYALTY_KEYS, keys]
		var days: Variant = entry["days"]
		if not WholeNumber.is_whole(days) or days < 1 or days > LOYALTY_GOLD_DAYS:
			return "loyalty days of %s must be 1 to %d" % [airline, LOYALTY_GOLD_DAYS]
		var last: Variant = entry["last_day"]
		@warning_ignore("integer_division")
		var min_last := (int(days) - 1) / 2
		if not WholeNumber.is_whole(last) or last < min_last or last > FlightContract.MAX_DAY:
			return "loyalty last_day of %s must be a day from %d" % [airline, min_last]
		into[airline] = {"days": int(days), "last_day": int(last)}
	return ""
