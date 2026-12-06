class_name TestFlightPlannerLabelRoom
extends GdUnitTestSuite
## A planner bar keeps its label clear of the departure tick without touching the
## theme: the HudGate variation's StyleBoxes are shared by every button on that
## gate colour (Departures Gate buttons, Move choices, other bars), so a bar must
## not write its own right margin into them (board bed80bdd). Each bar's label is
## a child Label whose room ends before that bar's own tick.

const GATES: Array[String] = ["A", "B", "C"]
const STATES: Array[StringName] = [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]

var _port: SubViewport
var _planner: FlightPlanner
var _sim: FlightSim
var _clock: SimClock
## The Gate A right margins as the theme has them, read before the planner opens.
var _pristine: Array[float] = []


func after_test() -> void:
	if _port != null:
		_port.free()
		_port = null


func _boot(size: Vector2i) -> Button:
	_sim = auto_free(FlightSim.new()) as FlightSim
	_clock = auto_free(SimClock.new()) as SimClock
	_sim.open_airport()
	_sim.gate_source = func() -> Array[String]: return GATES
	for spec: Array in [["X", 600, "Oslo"], ["Z", 1230, "Paris"]]:
		var terms := TestFlightContracts.terms(spec[0], spec[1])
		terms["destination"] = spec[2]
		assert_bool(_sim.accept_contract(terms)).is_true()
	_port = SubViewport.new()
	_port.size = size
	add_child(_port)
	# A Departures-style Gate A button, built before the planner opens.
	var gate_button := Button.new()
	gate_button.theme = BuildMenu.HUD_THEME
	gate_button.theme_type_variation = GateColours.variation_of("A")
	_port.add_child(gate_button)
	_pristine = _margins(gate_button)
	_planner = FlightPlanner.new()
	_planner.flights = _sim
	_planner.clock = _clock
	_port.add_child(_planner)
	_planner.open()
	await await_idle_frame()
	await await_idle_frame()
	return gate_button


func _rect(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)


func _margins(button: Button) -> Array[float]:
	var margins: Array[float] = []
	for state in STATES:
		margins.append(button.get_theme_stylebox(state).get_content_margin(SIDE_RIGHT))
	return margins


func _assert_label_ends_before_tick(bar: Button) -> float:
	var label := FlightPlanner.bar_label(bar)
	assert_object(label).is_not_null()
	var tick := _rect(bar.find_child("DepartureTick", false, false) as Control)
	var label_end := _rect(label).end.x
	print("  %s label ends %.1f, tick at %.1f" % [bar.name, label_end, tick.position.x])
	assert_float(label_end).is_less(tick.position.x)
	assert_float(_rect(label).position.x).is_greater_equal(_rect(bar).position.x)
	return label_end - _rect(bar).position.x


func test_bars_leave_the_shared_gate_theme_styleboxes_alone() -> void:
	var gate_button := await _boot(Vector2i(1536, 864))
	var x := _planner.bar_button("X", 0)
	var z := _planner.bar_button("Z", 0)
	assert_str(str(x.theme_type_variation)).is_equal(str(z.theme_type_variation))
	assert_str(str(x.theme_type_variation)).is_equal(str(gate_button.theme_type_variation))
	# Narrow bar Z by half: its resize must not leak into the theme.
	z.anchor_right = z.anchor_left + (z.anchor_right - z.anchor_left) * 0.5
	await await_idle_frame()
	await await_idle_frame()
	_port.size = Vector2i(1280, 720)
	await await_idle_frame()
	await await_idle_frame()
	print("gate A right margins before %s after %s" % [_pristine, _margins(gate_button)])
	assert_array(_margins(gate_button)).is_equal(_pristine)
	assert_array(_margins(x)).is_equal(_pristine)
	assert_array(_margins(z)).is_equal(_pristine)


func test_each_bars_label_room_ends_before_its_own_tick() -> void:
	await _boot(Vector2i(1536, 864))
	var x := _planner.bar_button("X", 0)
	var z := _planner.bar_button("Z", 0)
	var x_room := _assert_label_ends_before_tick(x)
	var z_room := _assert_label_ends_before_tick(z)
	# Narrowing Z moves Z's label end and leaves X's where it was.
	z.anchor_right = z.anchor_left + (z.anchor_right - z.anchor_left) * 0.5
	await await_idle_frame()
	await await_idle_frame()
	assert_float(_assert_label_ends_before_tick(x)).is_equal_approx(x_room, 0.5)
	assert_float(_assert_label_ends_before_tick(z)).is_less(z_room - 1.0)
	# A smaller viewport narrows both, and each label still stops short of its tick.
	_port.size = Vector2i(1280, 720)
	await await_idle_frame()
	await await_idle_frame()
	_assert_label_ends_before_tick(x)
	_assert_label_ends_before_tick(z)


func test_the_label_gets_its_look_from_the_theme_and_the_button_keeps_its_name() -> void:
	await _boot(Vector2i(1536, 864))
	var x := _planner.bar_button("X", 0)
	var label := FlightPlanner.bar_label(x)
	assert_str(x.text).is_empty()
	assert_str(label.text).is_equal(x.get_meta(FlightPlanner.FULL_TEXT))
	# No per-node look: the theme's Label type carries it.
	assert_bool(label.has_theme_color_override("font_color")).is_false()
	assert_bool(label.has_theme_font_size_override("font_size")).is_false()
	assert_bool(label.has_theme_font_override("font")).is_false()
	# An enabled bar's label resolves to the button's own text colour. The gate
	# buttons' disabled text is a softer navy now, so it is no longer the same
	# colour; a disabled bar's label takes that one through its own variation
	# (test_a_disabled_bars_label_takes_the_disabled_text_from_the_theme).
	assert_bool(x.disabled).is_false()
	assert_str(str(label.theme_type_variation)).is_empty()
	assert_object(label.get_theme_color("font_color")).is_equal(x.get_theme_color("font_color"))
	assert_int(label.get_theme_font_size("font_size")).is_equal(x.get_theme_font_size("font_size"))
	assert_object(label.get_theme_font("font")).is_same(x.get_theme_font("font"))
	assert_int(label.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	# Clearing the button's text leaves it named for assistive tools.
	assert_str(x.accessibility_name).is_equal(x.get_meta(FlightPlanner.FULL_TEXT))


## A bar that cannot be acted on (X's issued flight after its contract ended) is
## disabled, and its label shows the gate button's disabled text, softer than the
## navy of an enabled bar, from the theme and with no per-node override.
func test_a_disabled_bars_label_takes_the_disabled_text_from_the_theme() -> void:
	await _boot(Vector2i(1536, 864))
	for t in range(_sim.tick + 1, GameCalendar.tick_at(0, 7 * 60, 0) + 1):
		_sim.on_tick(t)
	assert_bool(_sim.end_contract("X")).is_true()
	_planner.refresh()
	await await_idle_frame()
	var x := _planner.bar_button("X", 0)
	var z := _planner.bar_button("Z", 0)
	assert_bool(x.disabled).is_true()
	# Control: Z's contract still runs, so its bar and label keep the navy.
	assert_bool(z.disabled).is_false()
	assert_object(FlightPlanner.bar_label(z).get_theme_color("font_color")).is_equal(
		z.get_theme_color("font_color")
	)
	var label := FlightPlanner.bar_label(x)
	assert_object(label).is_not_null()
	var off := x.get_theme_color("font_disabled_color")
	print(
		(
			"disabled label %s, button disabled text %s, normal text %s"
			% [label.get_theme_color("font_color"), off, x.get_theme_color("font_color")]
		)
	)
	assert_str(str(label.theme_type_variation)).is_equal(str(FlightPlanner.DISABLED_LABEL))
	assert_bool(label.has_theme_color_override("font_color")).is_false()
	assert_object(label.get_theme_color("font_color")).is_equal(off)
	assert_object(off).is_not_equal(x.get_theme_color("font_color"))


func test_narrow_pre_tick_bar_expands_label_past_tick_for_destination() -> void:
	await _boot(Vector2i(1280, 720))
	var rome_terms := TestFlightContracts.terms("R", 660)
	rome_terms["destination"] = "Rome"
	assert_bool(_sim.accept_contract(rome_terms)).is_true()
	_planner.refresh()
	await await_idle_frame()
	await await_idle_frame()

	var bar := _planner.bar_button("R", 0)
	assert_object(bar).is_not_null()
	assert_str(bar.gate).is_equal("B")
	var tick := bar.find_child("DepartureTick", false, false) as Control
	var label := FlightPlanner.bar_label(bar)
	assert_object(tick).is_not_null()
	assert_object(label).is_not_null()

	# Move the departure tick early on a narrow bar so pre-tick room cannot fit "Rome".
	tick.anchor_left = 0.14
	tick.anchor_right = 0.14
	bar.anchor_right = bar.anchor_left + 0.09
	await await_idle_frame()
	await await_idle_frame()

	assert_str(label.text).is_equal("Rome")
	assert_float(label.anchor_right).is_equal_approx(1.0, 0.01)
	var font := label.get_theme_font("font")
	var font_size := label.get_theme_font_size("font_size")
	var rome_w := font.get_string_size("Rome", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	assert_float(label.size.x).is_greater_equal(rome_w)

	# Hub-bar case: expanded label stays clear of a visible HubTag chip.
	var hub_terms := TestFlightContracts.terms("H", 900)
	hub_terms["destination"] = "Rome"
	hub_terms[FlightContract.IS_HUB_KEY] = true
	assert_bool(_sim.accept_contract(hub_terms)).is_true()
	_planner.refresh()
	await await_idle_frame()
	await await_idle_frame()

	var hub_bar := _planner.bar_button("H", 0)
	assert_object(hub_bar).is_not_null()
	var hub_tick := hub_bar.find_child("DepartureTick", false, false) as Control
	var hub_label := FlightPlanner.bar_label(hub_bar)
	var hub_tag := hub_bar.find_child("HubTag", false, false) as Control
	assert_object(hub_tick).is_not_null()
	assert_object(hub_label).is_not_null()
	assert_object(hub_tag).is_not_null()
	hub_tick.anchor_left = 0.14
	hub_tick.anchor_right = 0.14
	hub_bar.anchor_right = hub_bar.anchor_left + 0.12
	await await_idle_frame()
	await await_idle_frame()

	assert_bool(hub_tag.visible).is_true()
	assert_str(hub_label.text).is_equal("Rome")
	assert_float(hub_label.anchor_right).is_equal_approx(1.0, 0.01)
	assert_float(_rect(hub_label).end.x).is_less_equal(_rect(hub_tag).position.x)
