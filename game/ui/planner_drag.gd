class_name PlannerDrag
extends Node
## The drag of a flight planner bar (decision flight-planner-a-full-screen-day-
## planner-with-one-row-per-ga, slice 2), as a child of the FlightPlanner. When a
## PlannerBar is picked up (NOTIFICATION_DRAG_BEGIN), each gate row the move
## would be refused on is greyed with the reason in the player's words
## (DeparturesBoard.reason_text). Two rows are "home" and take no drop, and are
## not greyed: the row the bar was picked up from, and the contract's current
## gate. After a move, an issued day's bar stays on its old row, and dropping it
## back there must not move the future days. The message line follows the row
## under the pointer, since Godot shows no tooltip during a drag. A drop calls
## on_drop(contract id, gate), which the planner points at its Move to path. The
## drag ending (NOTIFICATION_DRAG_END) clears the rows; a drop that did not land
## keeps a refusal shown and clears any other message.

## The English msgid of the message while a flight is dragged and the pointer is
## not over a row it fits. Tests compare with it; the message itself is tr() of
## the same literal, because the POT extractor reads only literals.
const DRAG_TEXT := "Drop the flight on another gate's row."

var flights: FlightSim
## The planner's message line.
var message: Label
## Drags start only while this is visible.
var sheet: Control
## Called with (contract id, gate id) for a drop on a row that takes it.
var on_drop: Callable
## Called when a bar drag begins so any open popover can dismiss.
var on_drag_begin: Callable
## The rows drawn now; the planner shares its own list.
var tracks: Array[PlannerTrack] = []

## The bar being dragged ({contract, day, gate}), {} for none, and the gate of the
## row its pointer was last over.
var _drag := {}
var _over := ""


## The text a drag over a row the flight fits shows: "Drop to move Rome to gate C.".
static func drop_text(destination: String, gate_id: String, future_only := false) -> String:
	var is_remote := BusGatePairing.is_remote_stand_id(gate_id)
	var msg := "Drop to move {destination} to gate {gate}."
	if future_only:
		if is_remote:
			# gdlint:ignore = max-line-length
			msg = "Drop to move {destination} to stand {gate} from tomorrow (today's flight is already active)."
		else:
			# gdlint:ignore = max-line-length
			msg = "Drop to move {destination} to gate {gate} from tomorrow (today's flight is already active)."
	elif is_remote:
		msg = "Drop to move {destination} to stand {gate}."
	return TranslationServer.translate(msg).format({"destination": destination, "gate": gate_id})


## Why `contract_id` cannot move to `gate_id` in the player's words, or "".
static func refusal_text(sim: FlightSim, gate_id: String, problem: String) -> String:
	var text := ""
	if problem == "":
		return text
	if not FlightLabel.parse_clash(problem).is_empty():
		text = DeparturesBoard.reason_text(sim, problem, gate_id)
	elif problem.begins_with("gate ") and problem.contains(" takes no "):
		text = _stand_problem_text(sim, gate_id)
	elif problem.begins_with("the taxiway move would strand"):
		text = problem
	elif problem.contains("has no bus gate"):
		text = TranslationServer.translate("Stand {gate} — no free bus gate").format(
			{"gate": gate_id}
		)
	elif (
		problem == FlightContract.ODD_HOURS_NIGHT_TEXT or problem == FlightContract.QUIET_NIGHT_TEXT
	):
		text = TranslationServer.translate("Gate {gate} — departs in quiet night").format(
			{"gate": gate_id}
		)
	elif problem.contains("taxi route"):
		text = TranslationServer.translate("Gate {gate} — taxi route unavailable").format(
			{"gate": gate_id}
		)
	else:
		text = DeparturesBoard.reason_text(sim, problem, gate_id)
	return text


static func _stand_problem_text(sim: FlightSim, gate_id: String) -> String:
	var is_remote := BusGatePairing.is_remote_stand_id(gate_id)
	var ground: Dictionary = sim.stand_grounds().get(gate_id, {})
	var max_class: String = ground.get("max_class", "")
	if max_class == "" and ground.has("next"):
		if str(ground["next"].get("max_class", "")) != "":
			var msg := (
				"Stand {gate} — building taxi spur"
				if is_remote
				else "Gate {gate} — building taxi spur"
			)
			return TranslationServer.translate(msg).format({"gate": gate_id})
	if max_class == "":
		var msg := (
			"Stand {gate} — no usable stand" if is_remote else "Gate {gate} — no usable stand"
		)
		return TranslationServer.translate(msg).format({"gate": gate_id})
	var small_msg := (
		"Stand {gate} — stand too small" if is_remote else "Gate {gate} — stand too small"
	)
	return TranslationServer.translate(small_msg).format({"gate": gate_id})


## Why `contract_id` cannot be dropped on each of `gates` now, in the words a
## Move to refusal uses: gate -> text, "" where it fits. Read-only.
static func refusals(sim: FlightSim, contract_id: String, gates: Array[String]) -> Dictionary:
	var out := {}
	for gate_id in gates:
		var problem := sim.reassign_problem(contract_id, gate_id)
		out[gate_id] = "" if problem == "" else refusal_text(sim, gate_id, problem)
	return out


func is_dragging() -> bool:
	return not _drag.is_empty()


## Hooks a new row up to the drag.
func watch(track: PlannerTrack) -> void:
	track.drag_hovered.connect(_on_hovered)
	track.dropped.connect(_on_dropped)


## Greys each row the dragged flight cannot go to and marks the home rows, or,
## with nothing dragged, clears every row. The planner runs it again after a
## rebuild mid-drag.
func show_rows() -> void:
	var refused := {}
	var homes: Array[String] = []
	if is_dragging():
		refused = refusals(flights, _drag["contract"], flights.all_stand_ids())
		var current := BusGatePairing.stand_id_of(flights.contract_of(_drag["contract"]))
		homes = [_drag["gate"], current]
	for track in tracks:
		track.clear_drag()
		if not is_dragging():
			continue
		track.home = homes.has(track.gate)
		if not track.home:
			track.refusal = refused.get(track.gate, "")


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_BEGIN:
		var drag := PlannerBar.drag_of(get_viewport().gui_get_drag_data())
		if drag.is_empty() or sheet == null or not sheet.visible or flights == null:
			return
		_drag = drag
		_over = ""
		if on_drag_begin.is_valid():
			on_drag_begin.call()
		message.text = tr("Drop the flight on another gate's row.")
		show_rows()
	elif what == NOTIFICATION_DRAG_END and is_dragging():
		var landed := get_viewport().gui_is_drag_successful()
		var refusal := _refusal_of(_over)
		_drag = {}
		_over = ""
		show_rows()
		if not landed and refusal == "":
			message.text = ""


func _refusal_of(gate_id: String) -> String:
	for track in tracks:
		if track.gate == gate_id:
			return track.refusal
	return ""


func _on_hovered(track: PlannerTrack) -> void:
	if not is_dragging():
		return
	_over = track.gate
	var text := track.refusal
	if text == "":
		var contract_id := String(_drag["contract"])
		var contract := flights.contract_of(contract_id)
		var current := BusGatePairing.stand_id_of(contract)
		var bar_gate := String(_drag["gate"])
		if track.home:
			if bar_gate != current and track.gate == current:
				text = _already_future_text(track.gate)
			elif bar_gate != current and track.gate == bar_gate:
				text = _active_split_text(bar_gate, current)
			else:
				text = tr("Drop the flight on another gate's row.")
		else:
			var destination := String(contract["destination"])
			var today := GameCalendar.day_of(flights.tick, flights.epoch)
			var occ := FlightTimetable.occurrence_id(contract_id, today)
			var future_only := flights.state_of(occ) > FlightSim.State.SCHEDULED
			text = drop_text(destination, track.gate, future_only)
	if message.text != text:
		message.text = text


func _already_future_text(gate_id: String) -> String:
	var msg := (
		"Stand {gate} is already this flight's future stand."
		if BusGatePairing.is_remote_stand_id(gate_id)
		else "Gate {gate} is already this flight's future gate."
	)
	return tr(msg).format({"gate": gate_id})


func _active_split_text(today_gate: String, future_gate: String) -> String:
	var today_lbl := (
		tr("Remote {gate}", "remote stand name").format({"gate": today_gate})
		if BusGatePairing.is_remote_stand_id(today_gate)
		else tr("Gate {gate}", "gate name").format({"gate": today_gate})
	)
	var future_lbl := (
		tr("Remote {gate}", "remote stand name").format({"gate": future_gate})
		if BusGatePairing.is_remote_stand_id(future_gate)
		else tr("Gate {gate}", "gate name").format({"gate": future_gate})
	)
	# gdlint:ignore = max-line-length
	return tr("Today's flight is active at {today}; future days use {future}.").format(
		{"today": today_lbl, "future": future_lbl}
	)


func _on_dropped(track: PlannerTrack, drag: Dictionary) -> void:
	on_drop.call(drag["contract"], track.gate)
