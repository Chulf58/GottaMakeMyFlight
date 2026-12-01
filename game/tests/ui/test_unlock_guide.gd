# gdlint:disable = max-public-methods
class_name TestUnlockGuide
extends GdUnitTestSuite
## The new-tier dialog and the "New" marks (decision new-unlock-tier-phone-ring-
## and-a-short-per-family-dialog-onc). What was shown and seen belongs to the
## game, so it lives in the BuildUnlocks snapshot, the save's "unlocks" part:
## the dialog shows once per tier when play opens it, never on a load, and a new
## game shows it again; it pauses the clock and gives back the player's speed;
## every unlocked card stays "New" until hovered or picked.

var _port: SubViewport
var _rating: AirportRating
var _pax: PassengerSim
var _clock: SimClock
var _unlocks: BuildUnlocks
var _guide: UnlockGuide
var _save: SaveGame
var _rings: Array[int] = []


func before_test() -> void:
	_rings.clear()
	_port = SubViewport.new()
	_port.size = Vector2i(1280, 720)
	add_child(_port)
	_clock = SimClock.new()
	_port.add_child(_clock)
	_build_world()


func after_test() -> void:
	var audio := get_node_or_null("/root/GameAudio")
	if audio != null and audio.has_method(&"reset_for_test"):
		audio.reset_for_test()
	_port.free()


## A fresh rating, passenger sim, unlocks and guide: a new game, or the
## session that loads a save.
func _build_world(mode := UnlockGuide.Mode.PROFILE) -> void:
	if is_instance_valid(_unlocks):
		_unlocks.queue_free()
	if is_instance_valid(_guide):
		_guide.queue_free()
	if is_instance_valid(_save):
		_save.queue_free()
	_rating = auto_free(AirportRating.new())
	_pax = auto_free(PassengerSim.new())
	_unlocks = BuildUnlocks.new()
	_unlocks.rating = _rating
	_unlocks.passengers = _pax
	_unlocks.manual = true
	_port.add_child(_unlocks)
	_save = SaveGame.new()
	_port.add_child(_save)
	_guide = UnlockGuide.new()
	_guide.mode = mode
	_guide.unlocks = _unlocks
	_guide.clock = _clock
	_guide.save_game = _save
	_port.add_child(_guide)
	_guide.phone_ring.connect(func(tier: int) -> void: _rings.append(tier))


## Makes the airport earn `made` flights, then runs the check.
func _earn(made: int) -> void:
	for i in made + 10:
		_rating.record_passenger(0, true, PassengerSim.MOOD_MAX)
	for i in made:
		_pax.outcome.emit(i, true)
	_unlocks.check()


func _earn_and_answer(made: int) -> void:
	_earn(made)
	_guide.answer_ring()


func test_the_dialog_opens_when_play_opens_a_tier_and_names_the_families() -> void:
	assert_bool(_guide.is_open()).is_false()
	_earn_and_answer(20)
	assert_int(_unlocks.tier()).is_equal(2)
	assert_bool(_guide.is_open()).is_true()
	var body := _guide.dialog().body_text()
	assert_str(body).contains("New builds unlocked")
	var chips := Array(_guide.dialog().chip_texts())
	assert_array(chips).contains(["Food", "Security", "Baggage", "Comfort", "Runway", "More"])
	assert_str(_guide.dialog().footer_text()).contains("The clock goes on")
	assert_bool(_unlocks.dialog_shown(2)).is_true()


func test_the_phone_ring_hook_fires_with_the_dialog() -> void:
	var audio := get_node_or_null("/root/GameAudio")
	if audio != null and audio.has_method(&"reset_for_test"):
		audio.reset_for_test()
	_earn(20)
	assert_array(_rings).is_equal([2])
	assert_bool(_guide.is_ringing()).is_true()
	assert_object(_guide.dialog()).is_null()
	var cue := _guide.ring_cue()
	assert_object(cue).is_not_null()
	assert_bool(cue.is_ringing()).is_true()
	assert_bool(cue.is_visible_in_tree()).is_true()
	if audio != null and audio.has_method(&"sfx_count"):
		assert_int(audio.sfx_count(&"phone_ring")).is_equal(1)
	_guide.answer_ring()
	assert_bool(cue.is_ringing()).is_false()
	assert_object(_guide.dialog()).is_not_null()
	_guide.dismiss()
	assert_bool(_guide.is_open()).is_false()


func test_a_load_opens_no_dialog() -> void:
	(
		assert_bool(
			_unlocks.from_snapshot({"tier": 3, "made": 260, "shown": [], "seen": [], "firsts": []})
		)
		. is_true()
	)
	assert_bool(_guide.is_open()).is_false()
	assert_array(_rings).is_empty()


func test_a_saved_tier_never_shows_again_after_a_reload() -> void:
	_earn(20)
	_guide.dismiss()
	var data := JSON.parse_string(JSON.stringify(_unlocks.to_snapshot())) as Dictionary
	_build_world()
	_rings.clear()
	assert_bool(_unlocks.from_snapshot(data)).is_true()
	assert_bool(_unlocks.dialog_shown(2)).is_true()
	_earn(0)
	assert_bool(_guide.is_open()).is_false()
	assert_array(_rings).is_empty()


func test_a_new_game_shows_the_tier_dialog_again() -> void:
	_earn(20)
	_guide.dismiss()
	_build_world()
	_rings.clear()
	assert_bool(_unlocks.dialog_shown(2)).is_false()
	_earn_and_answer(20)
	assert_bool(_guide.is_open()).is_true()
	assert_array(_rings).is_equal([2])


func test_the_next_tier_still_shows_after_an_earlier_one_was_shown() -> void:
	_earn(20)
	_guide.dismiss()
	_earn_and_answer(250)
	assert_int(_unlocks.tier()).is_equal(3)
	assert_bool(_guide.is_open()).is_true()
	assert_array(Array(_guide.dialog().chip_texts())).not_contains(["Security"])


func test_two_tiers_opened_together_get_one_dialog_with_both_tiers_families() -> void:
	_earn_and_answer(250)
	assert_int(_unlocks.tier()).is_equal(3)
	assert_bool(_guide.is_open()).is_true()
	assert_array(Array(_guide.dialog().chip_texts())).contains(["Security"])
	assert_bool(_unlocks.dialog_shown(2)).is_true()
	assert_bool(_unlocks.dialog_shown(3)).is_true()
	assert_array(_rings).is_equal([3])


func test_a_skip_shows_exactly_the_tiers_not_shown_before() -> void:
	_unlocks.mark_dialog_shown(2)
	_earn_and_answer(250)
	assert_int(_unlocks.tier()).is_equal(3)
	assert_bool(_guide.is_open()).is_true()
	var chips := Array(_guide.dialog().chip_texts())
	assert_array(chips).not_contains(["Security", "Baggage"])
	assert_array(chips).contains(["Runway"])


func test_a_guide_that_is_off_shows_nothing_and_marks_nothing() -> void:
	_build_world(UnlockGuide.Mode.OFF)
	_earn(20)
	assert_int(_unlocks.tier()).is_equal(2)
	assert_bool(_guide.is_open()).is_false()
	assert_bool(_guide.is_new(BuildMode.Tool.CAFE_ROOM)).is_false()
	assert_bool(_unlocks.dialog_shown(2)).is_false()


func test_opening_pauses_and_closing_gives_back_the_players_speed() -> void:
	_clock.set_speed(2)
	_clock.set_paused(false)
	_earn(20)
	assert_bool(_clock.paused).is_true()
	_guide.dismiss()
	assert_bool(_clock.paused).is_false()
	assert_int(_clock.speed).is_equal(2)


func test_a_game_the_player_had_paused_stays_paused_after_the_dialog() -> void:
	_clock.set_paused(true)
	_earn(20)
	assert_bool(_guide.is_open()).is_true()
	_guide.dismiss()
	assert_bool(_clock.paused).is_true()


func test_a_clock_change_made_while_open_is_not_undone_on_close() -> void:
	_clock.set_paused(false)
	_earn(20)
	_clock.set_paused(false)
	_clock.set_speed(3)
	_guide.dismiss()
	assert_bool(_clock.paused).is_false()
	assert_int(_clock.speed).is_equal(3)


func test_leaving_the_tree_with_the_dialog_open_does_not_leave_the_game_paused() -> void:
	_clock.set_paused(false)
	_earn(20)
	assert_bool(_clock.paused).is_true()
	_port.remove_child(_guide)
	assert_bool(_clock.paused).is_false()
	_guide.free()


func test_a_load_with_the_dialog_open_closes_it_and_leaves_the_clock_as_loaded() -> void:
	_clock.set_speed(2)
	_clock.set_paused(false)
	_earn(20)
	assert_bool(_guide.is_open()).is_true()
	var data := JSON.parse_string(JSON.stringify(_unlocks.to_snapshot())) as Dictionary
	assert_bool(_unlocks.from_snapshot(data)).is_true()
	# What SaveGame.load_world() does before it emits loaded (decision loading-a-
	# save-always-comes-back-paused-at-1x-speed-with-hin): a load always waits
	# for the player, at 1x.
	_clock.set_paused(true)
	_clock.set_speed(1)
	_save.loaded.emit(true)
	assert_bool(_guide.is_open()).is_false()
	assert_bool(_clock.paused).is_true()
	assert_int(_clock.speed).is_equal(1)
	assert_array(_rings).is_equal([2])
	# Nothing of the old hold is left to act on a later change of the clock.
	_clock.set_paused(false)
	_clock.set_speed(3)
	_guide.dismiss()
	assert_bool(_clock.paused).is_false()
	assert_int(_clock.speed).is_equal(3)
	_earn(0)
	assert_bool(_guide.is_open()).is_false()
	assert_array(_rings).is_equal([2])


func test_every_unlocked_card_is_new_until_picked() -> void:
	assert_bool(_guide.is_new(BuildMode.Tool.FLOOR)).is_false()
	_earn(20)
	assert_bool(_guide.is_new(BuildMode.Tool.CAFE_ROOM)).is_true()
	assert_bool(_guide.is_new(BuildMode.Tool.TREE)).is_false()
	assert_bool(_guide.is_new(BuildMode.Tool.FLOOR)).is_false()
	var marks := [0]
	_guide.changed.connect(func() -> void: marks[0] += 1)
	_guide.mark_seen(BuildMode.Tool.CAFE_ROOM)
	assert_bool(_guide.is_new(BuildMode.Tool.CAFE_ROOM)).is_false()
	assert_bool(_guide.is_new(BuildMode.Tool.COUNTER)).is_true()
	assert_int(marks[0]).is_equal(1)


func test_older_unseen_cards_stay_new_when_a_later_tier_opens() -> void:
	_earn(20)
	_guide.dismiss()
	_guide.mark_seen(BuildMode.Tool.CAFE_ROOM)
	_earn(250)
	assert_int(_unlocks.tier()).is_equal(3)
	assert_bool(_guide.is_new(BuildMode.Tool.COUNTER)).is_true()
	assert_bool(_guide.is_new(BuildMode.Tool.TREE)).is_true()
	assert_bool(_guide.is_new(BuildMode.Tool.CAFE_ROOM)).is_false()


func test_a_reload_keeps_seen_cards_seen_and_unseen_ones_new() -> void:
	_earn(20)
	_guide.mark_seen(BuildMode.Tool.CAFE_ROOM)
	var data := JSON.parse_string(JSON.stringify(_unlocks.to_snapshot())) as Dictionary
	_build_world()
	assert_bool(_unlocks.from_snapshot(data)).is_true()
	assert_bool(_guide.is_new(BuildMode.Tool.CAFE_ROOM)).is_false()
	assert_bool(_guide.is_new(BuildMode.Tool.COUNTER)).is_true()
	assert_bool(_guide.is_open()).is_false()


func test_a_new_game_marks_nothing_seen() -> void:
	_earn(20)
	_guide.mark_seen(BuildMode.Tool.CAFE_ROOM)
	_build_world()
	_earn(20)
	assert_bool(_guide.is_new(BuildMode.Tool.CAFE_ROOM)).is_true()


func test_runway_unlock_copy_points_to_top_bar_runway_and_offers() -> void:
	var with_runway := _guide.body_for([2])
	assert_str(with_runway).contains("New builds unlocked")
	assert_str(with_runway).contains("build bar below")
	assert_str(with_runway).contains("Runway at the top")

	var without_runway := _guide.body_for([4])
	assert_str(without_runway).is_equal("New builds unlocked! Pick them up in the build bar below.")
	assert_str(without_runway).not_contains("Runway at the top")

	var runway_line := UnlockFamilies.Words.new().line(UnlockFamilies.RUNWAY, "")
	assert_str(runway_line).contains("Runway at the top")
	assert_str(runway_line).contains("Offers")


func test_tier_3_runway_chip_and_unlock_families_include_remote_stand() -> void:
	assert_str(UnlockFamilies.family_of(BuildMode.Tool.REMOTE_STAND)).is_equal(
		UnlockFamilies.RUNWAY
	)
	assert_str(UnlockFamilies.family_of(BuildMode.Tool.BUS_GATE_DESK)).is_equal(
		UnlockFamilies.RUNWAY
	)
	var tier2_chips := _guide._family_chips([2])
	for chip: Dictionary in tier2_chips:
		if str(chip.get("demo", "")) == "unlock_runway":
			assert_str(str(chip.get("tooltip", ""))).not_contains("Remote stand")
	var tier3_chips := _guide._family_chips([3])
	var found_runway := false
	for chip: Dictionary in tier3_chips:
		if str(chip.get("demo", "")) == "unlock_runway":
			found_runway = true
			var tip := str(chip.get("tooltip", ""))
			assert_str(tip).contains("Runway at the top")
			assert_str(tip).contains("Remote stand")
			assert_str(tip).contains("Bus gate")
			assert_str(tip).contains("Offers")
	assert_bool(found_runway).is_true()
