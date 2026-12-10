class_name BottomDocks
extends RefCounted
## Unified bottom-edge and corner clearance coordinator for the HUD (decisions
## hud-grid-and-rails-one-spacing-grid-centred-top-row-right-ra and
## hud-layout-templates-tab-refinement-320-px-right-rail-compac).
## Places the bottom-left and bottom-right docks beside the centred build bar
## (or lifts them a bar height above it when the bar leaves no room), and
## gives LeftColumn, PassengerInspect, FollowCard, DebugPanel and AlertStack
## one shared source of truth for floor and rail stop lines.

## Maximum dock width reserved beside the centred CategoryBar (DebugCorner bottom-right).
const DOCK_W := 112.0
## Minimum readable scroll height reserved for AlertHistoryScroll when open.
const TRAY_MIN_SCROLL_H := 120.0
## Controls that grow up from the bottom-left corner (FollowCard): LeftColumn
## cards stop a GAP above them.
const LEFT_FLOOR_GROUP := &"left_column_floor"
## Controls that grow up from the bottom-right corner (DebugCorner, DebugPanel,
## PassengerInspect, StaffInspect): AlertStack stops GROUP_GAP above them.
const RIGHT_FLOOR_GROUP := &"right_rail_floor"
## Transient bottom-right hover cards (RoomPanel): tooltips stack above them
## via right_corner_position(), while RIGHT_FLOOR_GROUP cards ignore them.
const RIGHT_HOVER_GROUP := &"right_rail_hover"
## Wide bottom-centre popups (StaffCard) that right-floor cards lift above on
## narrow viewports when they overlap horizontally.
const BOTTOM_STACK_GROUP := &"bottom_centre_stack"


## Whether the right dock stands beside a bar `bar_width` wide in a layer `layer_width` wide.
static func beside_bar(layer_width: float, bar_width: float) -> bool:
	var side := (layer_width - bar_width) / 2.0
	return side >= float(HudLayout.MARGIN + HudLayout.GROUP_GAP) + DOCK_W


## Whether a bottom-left panel `left_width` wide at MARGIN clears the centred bar
## `bar_width` wide by at least GROUP_GAP (defaults to left_corner_width).
static func left_beside_bar(layer_width: float, bar_width: float, left_width: float = -1.0) -> bool:
	var side := (layer_width - bar_width) / 2.0
	var card_w := left_corner_width(layer_width, 160.0, 288.0) if left_width < 0.0 else left_width
	return side >= float(HudLayout.MARGIN + HudLayout.GROUP_GAP) + card_w


## How far up from the screen's bottom edge a dock's bottom edge is.
static func bottom(beside: bool) -> float:
	var base := float(HudLayout.MARGIN)
	return base if beside else base + HudLayout.BAR_H + HudLayout.GAP


## The y of the left floor stop in a layer `layer` big (before LEFT_FLOOR_GROUP cards).
static func top(layer: Vector2, bar_width: float) -> float:
	return layer.y - left_floor_bottom(layer.x, bar_width, HudLayout.LIST_W)


## How far up from the bottom edge bottom-left corner cards (FollowCard) start:
## at HudLayout.MARGIN when horizontally clear of CategoryBar, or a GAP above
## CategoryBar when viewport width brings the bar within GROUP_GAP.
static func left_floor_bottom(
	layer_width: float, bar_width: float, left_width: float = -1.0
) -> float:
	var clear := left_beside_bar(layer_width, bar_width, left_width)
	return bottom(clear)


## Maximum width left of BuildMenu's centred column for bottom-left corner cards.
static func left_corner_width(layer_width: float, min_w: float, max_w: float) -> float:
	var room := (
		(layer_width - float(HudLayout.TRAY_W)) / 2.0
		- float(HudLayout.MARGIN + HudLayout.GROUP_GAP)
	)
	return clampf(room, min_w, max_w)


## Lowest y a LeftColumn card starting at `top_y` may reach: a GAP above the
## bottom floor (or lifted bar) and above any visible LEFT_FLOOR_GROUP card under the column.
static func left_floor_y(tree: SceneTree, top_y: float, layer: Vector2, bar_width: float) -> float:
	var floor_y := top(layer, bar_width)
	var column := Rect2(HudLayout.MARGIN, top_y, HudLayout.LIST_W, layer.y)
	for node in tree.get_nodes_in_group(LEFT_FLOOR_GROUP) if tree != null else []:
		var card := node as Control
		if card == null or not card.is_visible_in_tree():
			continue
		var rect := _screen_rect(card)
		if rect.intersects(column):
			floor_y = minf(floor_y, rect.position.y - HudLayout.GAP)
	return floor_y


## Lowest screen y AlertStack may reach on the right rail: GROUP_GAP above the
## category bar (or the open build tray stack) and GROUP_GAP above any visible
## RIGHT_FLOOR_GROUP control (DebugCorner, DebugPanel, PassengerInspect) inside
## the rail's x-band.
static func right_stop_y(
	tree: SceneTree, layer: Vector2, tray_open: bool, stack_top: float
) -> float:
	var below := stack_top if tray_open else float(HudLayout.MARGIN + HudLayout.BAR_H)
	var stop := layer.y - below - HudLayout.GROUP_GAP
	var rail_band := Rect2(
		layer.x - float(HudLayout.MARGIN + HudLayout.RAIL_W), 0.0, float(HudLayout.RAIL_W), layer.y
	)
	for node in tree.get_nodes_in_group(BOTTOM_STACK_GROUP) if tree != null else []:
		var stack_card := node as Control
		if stack_card == null or not stack_card.is_visible_in_tree():
			continue
		var stack_rect := _screen_rect(stack_card)
		if stack_rect.has_area() and stack_rect.intersects(rail_band):
			stop = minf(stop, stack_rect.position.y - HudLayout.GROUP_GAP)
	for node in tree.get_nodes_in_group(RIGHT_FLOOR_GROUP) if tree != null else []:
		var card := node as Control
		if card == null or not card.is_visible_in_tree():
			continue
		var rect := _screen_rect(card)
		if rect.has_area() and rect.intersects(rail_band):
			stop = minf(stop, rect.position.y - HudLayout.GROUP_GAP)
	return stop


## Bottom offset from viewport bottom for a right-anchored inspect card
## (`card_width` wide at MARGIN from right edge): sits at MARGIN when clear of
## CategoryBar, BuildTray/StatusCard/StaffCard, and any other RIGHT_FLOOR_GROUP
## control (such as DebugCorner/DebugPanel), lifting GAP above whichever sits
## under its x-band.
static func right_floor_bottom(
	tree: SceneTree,
	layer: Vector2,
	card_width: float,
	bar_width: float,
	tray_open: bool,
	stack_top: float,
	ignore: Control = null
) -> float:
	var band_start := layer.x - float(HudLayout.MARGIN) - card_width
	var band_end := layer.x - float(HudLayout.MARGIN)
	return _band_floor_bottom(
		tree, layer, band_start, band_end, bar_width, tray_open, stack_top, ignore
	)


static func _centre_clearance_bottom(
	tree: SceneTree,
	layer: Vector2,
	band_start: float,
	band_end: float,
	bar_width: float,
	tray_open: bool,
	stack_top: float,
	base_bottom: float
) -> float:
	var bottom_y := base_bottom
	if bar_width > 0.0 and _centred_intrudes_band(layer.x, bar_width, band_start, band_end):
		bottom_y = maxf(bottom_y, float(BuildMenu.MARGIN + BuildMenu.BAR_H + HudLayout.GAP))
	if tray_open and _centred_intrudes_band(layer.x, float(HudLayout.TRAY_W), band_start, band_end):
		bottom_y = maxf(bottom_y, stack_top + float(HudLayout.GAP))
	elif (
		stack_top > float(BuildMenu.MARGIN + BuildMenu.BAR_H)
		and _centred_intrudes_band(layer.x, float(BuildMenu.COLUMN_W), band_start, band_end)
	):
		bottom_y = maxf(bottom_y, stack_top + float(HudLayout.GAP))
	for node in tree.get_nodes_in_group(BOTTOM_STACK_GROUP) if tree != null else []:
		var stack_card := node as Control
		if stack_card == null or not stack_card.is_visible_in_tree():
			continue
		var stack_rect := _screen_rect(stack_card)
		if stack_rect.has_area() and _rect_intrudes(stack_rect, band_start, band_end):
			bottom_y = maxf(bottom_y, layer.y - stack_rect.position.y + float(HudLayout.GAP))
	return bottom_y


static func _band_floor_bottom(
	tree: SceneTree,
	layer: Vector2,
	band_start: float,
	band_end: float,
	bar_width: float,
	tray_open: bool,
	stack_top: float,
	ignore: Control = null,
	include_hover := false
) -> float:
	var bottom_y := _centre_clearance_bottom(
		tree, layer, band_start, band_end, bar_width, tray_open, stack_top, float(HudLayout.MARGIN)
	)
	var groups: Array[StringName] = [RIGHT_FLOOR_GROUP]
	if include_hover:
		groups.append(RIGHT_HOVER_GROUP)
	for group in groups:
		for node in tree.get_nodes_in_group(group) if tree != null else []:
			var other := node as Control
			if other == null or other == ignore or not other.is_visible_in_tree():
				continue
			var rect := _screen_rect(other)
			if rect.has_area() and rect.end.x > band_start and rect.position.x < band_end:
				bottom_y = maxf(bottom_y, layer.y - rect.position.y + float(HudLayout.GAP))
	return bottom_y


static func _screen_rect(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)


static func _centred_intrudes_band(
	layer_x: float, strip_w: float, band_start: float, band_end: float
) -> bool:
	var half := strip_w / 2.0
	var center := layer_x / 2.0
	return (
		center + half + float(HudLayout.GROUP_GAP) > band_start
		and band_end + float(HudLayout.GROUP_GAP) > center - half
	)


static func _rect_intrudes(rect: Rect2, band_start: float, band_end: float) -> bool:
	return (
		rect.end.x + float(HudLayout.GROUP_GAP) > band_start
		and band_end + float(HudLayout.GROUP_GAP) > rect.position.x
	)


## Computes bottom-right (or left-of-rail fallback) placement and available
## vertical height for a card of `card_size` (natural unconstrained size).
## Returns {"position": Vector2, "avail_h": float, "floor_y": float, "left_of_rail": bool}.
static func right_corner_placement(
	tree: SceneTree,
	layer: Vector2,
	card_size: Vector2,
	bar_width: float,
	tray_open: bool,
	stack_top: float,
	ignore: Control = null
) -> Dictionary:
	var band_end := layer.x - float(HudLayout.MARGIN)
	var band_start := band_end - card_size.x
	var bottom_y := _band_floor_bottom(
		tree, layer, band_start, band_end, bar_width, tray_open, stack_top, ignore, true
	)
	var max_x := maxf(layer.x - card_size.x, 0.0)
	var min_x := minf(float(HudLayout.MARGIN), max_x)
	var x := clampf(layer.x - float(HudLayout.MARGIN) - card_size.x, min_x, max_x)
	var max_y := maxf(layer.y - card_size.y, 0.0)
	var min_y := minf(float(HudLayout.MARGIN), max_y)
	var floor_y := layer.y - bottom_y
	var right_ceiling_y := _right_tooltip_ceiling(tree)
	var raw_y := floor_y - card_size.y
	if raw_y >= right_ceiling_y:
		return {
			"position": Vector2(x, clampf(raw_y, min_y, max_y)),
			"avail_h": maxf(0.0, floor_y - right_ceiling_y),
			"floor_y": floor_y,
			"left_of_rail": false,
		}
	var left_x := clampf(
		layer.x - float(HudLayout.MARGIN + HudLayout.RAIL_W + HudLayout.GROUP_GAP) - card_size.x,
		min_x,
		max_x
	)
	var left_bottom := _band_floor_bottom(
		tree, layer, left_x, left_x + card_size.x, bar_width, tray_open, stack_top, ignore, true
	)
	var left_floor_y := layer.y - left_bottom
	var left_min_y := minf(TopRow.SHEET_TOP, max_y)
	var left_avail_h := maxf(0.0, left_floor_y - TopRow.SHEET_TOP)
	var left_y := clampf(left_floor_y - card_size.y, left_min_y, max_y)
	return {
		"position": Vector2(left_x, left_y),
		"avail_h": left_avail_h,
		"floor_y": left_floor_y,
		"left_of_rail": true,
	}


## Places a card of `card_size` inside the already-chosen slot (`floor_y`, `left_of_rail`),
## enforcing TopRow.SHEET_TOP clearance on the left-of-rail fallback.
static func right_corner_place_sized(
	layer: Vector2, card_size: Vector2, floor_y: float, left_of_rail: bool
) -> Vector2:
	var max_x := maxf(layer.x - card_size.x, 0.0)
	var min_x := minf(float(HudLayout.MARGIN), max_x)
	var max_y := maxf(layer.y - card_size.y, 0.0)
	if left_of_rail:
		var left_x := clampf(
			(
				layer.x
				- float(HudLayout.MARGIN + HudLayout.RAIL_W + HudLayout.GROUP_GAP)
				- card_size.x
			),
			min_x,
			max_x
		)
		var left_min_y := minf(TopRow.SHEET_TOP, max_y)
		return Vector2(left_x, clampf(floor_y - card_size.y, left_min_y, max_y))
	var x := clampf(layer.x - float(HudLayout.MARGIN) - card_size.x, min_x, max_x)
	var min_y := minf(float(HudLayout.MARGIN), max_y)
	return Vector2(x, clampf(floor_y - card_size.y, min_y, max_y))


## Top-left viewport position for a lower-right corner card of `card_size`:
## right-aligned at HudLayout.MARGIN from the right edge and bottom-aligned via
## right_floor_bottom() (clearing CategoryBar, BuildTray, StaffCard, and visible
## RIGHT_FLOOR_GROUP cards such as DebugCorner/PassengerInspect/StaffInspect).
## When stacking vertically cannot fit below the top-right rail ceiling, docks
## immediately left of the right rail at the bottom floor clearing BuildMenu
## and TopRow, clamped inside `layer`.
static func right_corner_position(
	tree: SceneTree,
	layer: Vector2,
	card_size: Vector2,
	bar_width: float,
	tray_open: bool,
	stack_top: float,
	ignore: Control = null
) -> Vector2:
	var placement := right_corner_placement(
		tree, layer, card_size, bar_width, tray_open, stack_top, ignore
	)
	return placement["position"] as Vector2


static func _right_tooltip_ceiling(tree: SceneTree) -> float:
	var ceiling := right_ceiling(tree)
	if tree == null:
		return ceiling
	var stack := tree.get_first_node_in_group(AlertStack.GROUP) as AlertStack
	if stack != null and stack.is_inside_tree() and stack.is_visible_in_tree():
		var room := stack.room_rect()
		if room.has_area():
			ceiling = maxf(ceiling, room.end.y + float(HudLayout.GAP))
	return ceiling


## Reads bar_w, tray_open, and stack_top from `menu` in `layer` coordinates.
static func menu_clearance(
	menu: BuildMenu, layer: Vector2, include_staff_open := false
) -> Dictionary:
	if not is_instance_valid(menu) or not menu.is_node_ready():
		return {
			"bar_w": 0.0,
			"tray_open": false,
			"stack_top": float(BuildMenu.MARGIN + BuildMenu.BAR_H),
		}
	var menu_scale := menu.scale
	var bar_w := menu.bar().get_combined_minimum_size().x * menu_scale.x
	var has_tray := menu.is_tray_open()
	var has_status := menu.status_card() != null and menu.status_card().visible
	var tray_open := has_tray or (include_staff_open and menu.staff_open)
	var unscaled_top := (
		menu.stack_top() if (has_tray or has_status) else float(BuildMenu.MARGIN + BuildMenu.BAR_H)
	)
	var stack_top := unscaled_top
	if (has_tray or has_status) and not menu_scale.is_equal_approx(Vector2.ONE):
		var screen_y := (layer.y - unscaled_top) * menu_scale.y
		stack_top = maxf(0.0, layer.y - screen_y)
	return {"bar_w": bar_w, "tray_open": tray_open, "stack_top": stack_top}


## Connects `callback` to BuildMenu and BOTTOM_STACK_GROUP controls that affect bottom clearance.
static func connect_menu_clearance(menu: BuildMenu, callback: Callable) -> void:
	if menu == null:
		return
	if menu.bar() != null and not menu.bar().minimum_size_changed.is_connected(callback):
		menu.bar().minimum_size_changed.connect(callback)
	for ctrl in [menu.tray(), menu.status_card()]:
		if ctrl != null:
			_connect_box_signals(ctrl, callback)
	var unbind_cb := callback.unbind(1)
	if not menu.staff_toggled.is_connected(unbind_cb):
		menu.staff_toggled.connect(unbind_cb)
	connect_staff_panel(menu.get_node_or_null("../StaffPanel") as StaffPanel, callback)
	var tree := menu.get_tree() if menu.is_inside_tree() else null
	for node in tree.get_nodes_in_group(BOTTOM_STACK_GROUP) if tree != null else []:
		_connect_box_signals(node as Control, callback)


## Connects `callback` to `staff_panel`'s card visibility and resize signals.
static func connect_staff_panel(staff_panel: StaffPanel, callback: Callable) -> void:
	if staff_panel != null:
		_connect_box_signals(staff_panel.card(), callback)


static func _connect_box_signals(ctrl: Control, callback: Callable) -> void:
	if ctrl == null:
		return
	if not ctrl.visibility_changed.is_connected(callback):
		ctrl.visibility_changed.connect(callback)
	if not ctrl.resized.is_connected(callback):
		ctrl.resized.connect(callback)


## Calls fit() on each live, in-tree control in `controls`.
static func refit_controls(controls: Array) -> void:
	for item in controls:
		var ctrl := item as Control
		if is_instance_valid(ctrl) and ctrl.is_inside_tree() and ctrl.has_method(&"fit"):
			ctrl.call(&"fit")


## Wires `place_docks` to viewport/menu/staff-card clearance signals and
## refits `inspectors` when `dock` resizes.
static func wire_debug_docks(
	menu: BuildMenu, dock: Control, place_docks: Callable, inspectors: Array
) -> void:
	place_docks.call()
	var vp := dock.get_viewport()
	if vp != null and not vp.size_changed.is_connected(place_docks):
		vp.size_changed.connect(place_docks)
	connect_menu_clearance(menu, place_docks)
	var refit := refit_controls.bind(inspectors)
	if not dock.resized.is_connected(refit):
		dock.resized.connect(refit)


## Returns Vector2(corner_bottom, panel_bottom) for DebugCorner and DebugPanelDock:
## DebugCorner sits beside CategoryBar (or lifts a GAP above it when narrow),
## while DebugPanelDock lifts above the open BuildTray, StatusCard or
## BOTTOM_STACK_GROUP when `panel_w` overlaps them horizontally.
static func debug_dock_bottoms(
	tree: SceneTree, menu: BuildMenu, layer: Vector2, panel_w: float
) -> Vector2:
	var clearance := menu_clearance(menu, layer)
	var beside := beside_bar(layer.x, clearance["bar_w"])
	var corner_bottom := bottom(beside)
	var min_panel := float(BuildMenu.MARGIN + BuildMenu.BAR_H + HudLayout.GAP)
	if not beside:
		min_panel = corner_bottom + float(HudLayout.BUTTON_H + HudLayout.GAP)
	var band_end := layer.x - float(HudLayout.MARGIN)
	var band_start := band_end - panel_w
	var panel_bottom := _centre_clearance_bottom(
		tree,
		layer,
		band_start,
		band_end,
		clearance["bar_w"],
		clearance["tray_open"],
		clearance["stack_top"],
		min_panel
	)
	return Vector2(corner_bottom, panel_bottom)


## Minimum screen y occupied by the top-right rail (FlightPanel, QuietNightChip,
## and AlertStack header / +N more / history chrome) plus GROUP_GAP: bottom-right
## inspect cards clamp their upward growth at this line.
static func right_ceiling(tree: SceneTree) -> float:
	var y := float(HudLayout.MARGIN)
	if tree == null:
		return y
	var stack := tree.get_first_node_in_group(AlertStack.GROUP) as AlertStack
	if stack == null:
		return y
	if (
		stack.above != null
		and is_instance_valid(stack.above)
		and stack.above.is_inside_tree()
		and stack.above.is_visible_in_tree()
	):
		y = maxf(y, stack.above.get_global_rect().end.y + float(HudLayout.GROUP_GAP))
	if not stack.is_inside_tree() or not stack.is_visible_in_tree():
		return y
	var header := stack.get_node_or_null("AlertsHeader") as Control
	var sep := float(stack.get_theme_constant("separation"))
	if header != null:
		y += header.get_combined_minimum_size().y
	if stack.is_tray_open():
		var tray := stack.get_node_or_null("AlertHistory") as Control
		var scroll := stack.find_child("AlertHistoryScroll", true, false) as Control
		var lines := stack.find_child("AlertHistoryLines", true, false) as Control
		var tray_h := 0.0
		if tray != null:
			var scroll_h := scroll.custom_minimum_size.y if scroll != null else 0.0
			tray_h = maxf(0.0, tray.get_combined_minimum_size().y - scroll_h)
		var content_h := lines.get_combined_minimum_size().y if lines != null else 0.0
		var reserve := minf(content_h, TRAY_MIN_SCROLL_H)
		y += 2.0 * sep + tray_h + reserve
	elif _stack_has_drawable_cards(stack):
		y += 2.0 * sep + float(HudLayout.BUTTON_H)
	return y + float(HudLayout.GROUP_GAP)


static func _stack_has_drawable_cards(stack: AlertStack) -> bool:
	var cards := stack.get_node_or_null("AlertCards")
	if cards == null:
		return false
	var board := stack.board()
	for child in cards.get_children():
		if child.is_queued_for_deletion():
			continue
		var key: Variant = child.get_meta(AlertStack.META_KEY, &"")
		if stack.cards_on() or (board != null and board.alert(key).is_empty()):
			return true
	return false
