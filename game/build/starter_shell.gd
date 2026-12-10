class_name StarterShell
extends RefCounted
## The player-owned terminal shell a new game starts with (decision terminal-
## growth-and-starter-building-move-the-airside-north, point 2): floor, outer
## walls, one entrance and one exit on ReferenceTerminal's 16x16 footprint, no
## desks. BuildMode places it once, when it enters the tree for a new game;
## a load replaces the whole grid (BuildMode.load_snapshot), so a loaded game
## never gets a second shell. The player owns it: it costs nothing, but every
## piece is saved at its list price (BuildEdit.paid), so demolishing one
## refunds PriceTable.REFUND_SHARE_PERCENT of it like any piece
## (BuildTransaction). The roof is generated from the walls (RoofView). On the
## airport site's grid (SiteGrid) it is moved by SiteDefinition.starter_offset,
## so the shell keeps its world place on the grown site grid.


## What the shell's edits are, moved by `offset`: ReferenceTerminal's floor and
## outer walls, with the 2x1 double_entrance_door replacing the 1x1 entrance_door.
static func edits(offset := Vector2i.ZERO) -> Array[BuildEdit]:
	var out: Array[BuildEdit] = []
	var door_cell := ReferenceTerminal.ENTRANCE_CELL + offset
	var second_cell := door_cell + Vector2i(-1, 0)
	for edit in ReferenceTerminal.shell_edits(offset):
		if (
			edit.kind == BuildEdit.Kind.PLACE_WALL
			and edit.cell == second_cell
			and edit.side == BuildGrid.Side.SOUTH
		):
			continue
		if edit.kind == BuildEdit.Kind.PLACE_OBJECT and edit.def_id == &"entrance_door":
			out.append(
				BuildEdit.place_object(BuildCatalog.DOUBLE_ENTRANCE_ID, door_cell, edit.facing)
			)
			continue
		out.append(edit)
	return out


## What the shell's pieces cost together, in the order PriceTable lists them.
static func price() -> int:
	var total := 0
	for edit in edits():
		total += _price_of(edit)
	return total


## Places the shell on `grid`, moved by `offset` (null: the grid's own,
## ReferenceTerminal.offset_on()), every piece saved at its price and no wallet
## touched. The edits go onto a copy first, so when one is
## refused (a grid too small for the footprint) it pushes an error, returns
## false and leaves `grid` untouched.
static func place(grid: BuildGrid, offset: Variant = null) -> bool:
	var shell := edits(ReferenceTerminal.offset_on(grid, offset))
	for edit in shell:
		edit.paid = _price_of(edit)
	var trial := BuildUndo.trial_copy_of(grid)
	if trial == null:
		push_error("StarterShell: the grid could not be copied for a trial placement")
		return false
	var result := trial.apply_sequence(shell, Callable())
	if not result.ok:
		push_error("StarterShell: a piece was refused: %s" % result.reason_text())
		return false
	return grid.apply_sequence(shell, Callable()).ok


static func _price_of(edit: BuildEdit) -> int:
	match edit.kind:
		BuildEdit.Kind.PAINT_FLOOR:
			return PriceTable.price_of_floor()
		BuildEdit.Kind.PLACE_WALL:
			return PriceTable.price_of_wall(edit.wall_kind)
		BuildEdit.Kind.PLACE_OBJECT:
			return BuildCatalog.object_price(edit.def_id)
	return 0
