class_name BuildStatus
extends RefCounted
## What BuildMode's status line says: the hover key of an edit, the line for the
## current tool and drag, the lane hint under the pointer and the warning for an
## item whose front falls outside its room. Static helpers over the BuildMode
## `mode` that owns the status state; BuildMode keeps one-line delegates.


static func edit_key(edit: BuildEdit) -> String:
	return (
		"%d:%s:%d:%d:%d:%s:%s"
		% [
			edit.kind,
			edit.cell,
			edit.side,
			edit.wall_kind,
			edit.facing,
			edit.object_id,
			edit.room_id
		]
	)


static func show_status(mode: BuildMode, result: BuildResult) -> void:
	if mode._row.active or mode._item_row.active or mode._wall_remove.active:
		mode._set_status(mode._row_label)
		return
	if mode._resize.active:
		mode._set_status(mode._resize.label(mode.grid, mode.wallet()))
		return
	if mode._area.active and BuildMode.TOOL_ROOMS.has(mode.tool):
		var area := mode._area.rect()
		var room_type: StringName = BuildMode.TOOL_ROOMS[mode.tool]
		var extend := RoomResize.auto_extend(mode.grid, area, room_type)
		if not extend.is_empty():
			var ext_id := int(extend["room_id"])
			var ext_rect: Rect2i = extend["rect"]
			var text := RoomResize.extend_label(
				mode.grid, ext_id, room_type, ext_rect, mode.wallet()
			)
			if RoomResize.check(mode.grid, ext_id, ext_rect, mode.wallet()).ok:
				var warn := RoomTool.too_small_note(mode.grid, area, room_type)
				if warn != "":
					text += "  " + warn
			mode._set_status(text)
			return
		mode._set_status(
			RoomTool.drag_label(
				mode.grid, area, room_type, mode.wallet(), mode.unlocks, mode.require_unlocks
			)
		)
		return
	# A UI refusal or undo note shows under the Belt tool too.
	if not mode._area.active:
		if mode._ui_refusal_note != "":
			mode._set_status(mode._ui_refusal_note, true)
			return
		if mode._status_note != "":
			mode._set_status(mode._status_note, mode._status_note_is_refusal)
			return
	if mode.tool == BuildMode.Tool.BELT:
		var text := BuildWords.status(BuildMode.BELT_HINT)
		if mode._area.active and mode._belt_plan != null:
			text = BuildWords.belt_cells(mode._belt_plan.cells.size())
		var belt_refused := result != null and not result.ok
		if belt_refused:
			text += "  " + result.reason_text()
		mode._set_status(text, belt_refused and mode._pointer_on_grid)
		return
	if mode._area.active:
		mode._set_status(mode._area.size_label())
		return
	var text := (
		RoomTool.hint(BuildMode.TOOL_ROOMS[mode.tool])
		if BuildMode.TOOL_ROOMS.has(mode.tool)
		else ""
	)
	var refused := result != null and not result.ok
	# The facing is for an item that can be placed; a refusal shows its reason alone.
	var shows_facing := (
		BuildMode.tool_object(mode.tool) != &"" or mode.tool == BuildMode.Tool.SECURITY_LANE
	)
	if shows_facing and not refused:
		text = BuildWords.facing_text(mode._facing_is_auto(), mode.facing)
	if refused:
		var reason := result.reason_text()
		if BuildMode.DOOR_NAMES.has(mode.tool) and BuildMode.DOOR_HINTS.has(result.reason):
			reason = BuildWords.door_hint(result.reason, BuildMode.DOOR_NAMES[mode.tool])
		text += ("  " if text != "" else "") + reason
	if mode._front_warning != "" and not refused:
		text += ("  " if text != "" else "") + mode._front_warning
	if mode._lane_hint != "":
		text += ("  " if text != "" else "") + mode._lane_hint
	mode._set_status(text, refused and mode._pointer_on_grid)


## What the status line says about the lane part at `cell`: the first thing
## the arch lacks
## (SecurityLanes.status_text) for an incomplete arch or a part of an
## incomplete lane, NOT_IN_LANE for a part no arch counts, and "" for a whole
## lane, any other object and empty floor. The lanes are recognised afresh
## from the grid, and only when the cell holds a lane part.
static func lane_hint(on_grid: BuildGrid, cell: Vector2i) -> String:
	if not on_grid.in_bounds(cell):
		return ""
	var id := on_grid.object_at(cell)
	if id == 0 or not SecurityLanes.is_part(StringName(on_grid.get_object(id)["def"])):
		return ""
	var lanes := SecurityLanes.new()
	lanes.rebuild(on_grid)
	if lanes.is_complete(id) or lanes.lane_of_piece(id) != 0:
		return ""
	if lanes.arches.has(id):
		return lanes.status_words(id)
	for arch in lanes.arches:
		if (lanes.candidate(arch)["parts"] as Dictionary).values().has(id):
			return lanes.status_words(arch)
	return BuildWords.status(BuildMode.NOT_IN_LANE)


## BuildMode.FRONT_OUTSIDE_ROOM for an object edit whose footprint lies wholly in
## a room but whose interaction (front) cell does not: the room would not count
## it (FacilitySlots.piece_inside), so a toilet stall placed so reads "Needs a
## toilet stall". Without one, on the airport site, the site grid's gate
## warning (SiteGrid.edit_warning: "Gate A will then take planes up to
## medium"). "" for any other edit.
static func front_warning(on_grid: BuildGrid, edit: BuildEdit) -> String:
	var room := _room_front_warning(on_grid, edit)
	if room == "" and edit != null and on_grid is SiteGrid:
		return (on_grid as SiteGrid).edit_warning(edit)
	return room


static func _room_front_warning(on_grid: BuildGrid, edit: BuildEdit) -> String:
	if edit == null or edit.kind != BuildEdit.Kind.PLACE_OBJECT:
		return ""
	var def := BuildCatalog.get_def(edit.def_id)
	if def == null or not def.has_interaction:
		return ""
	var room_id := on_grid.room_at(edit.cell)
	if room_id == 0:
		return ""
	var area: Rect2i = on_grid.get_room(room_id)["rect"]
	for cell in def.footprint(edit.cell, edit.facing):
		if not area.has_point(cell):
			return ""
	for spot in def.interaction_cells(edit.cell, edit.facing):
		if not area.has_point(spot):
			return BuildWords.status(BuildMode.FRONT_OUTSIDE_ROOM)
	return ""


## lane_hint() for the cell under the pointer, kept until the pointer moves to
## another cell or the grid changes.
static func lane_hint_at(mode: BuildMode, cell: Vector2i) -> String:
	if not mode._hint_cached or cell != mode._hint_cell:
		mode.lane_hint_scans += 1
		mode._hint_cell = cell
		mode._hint_cache = lane_hint(mode.grid, cell)
		mode._hint_cached = true
	return mode._hint_cache
