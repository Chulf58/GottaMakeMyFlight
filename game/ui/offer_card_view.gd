class_name OfferCardView
extends RefCounted
## Visual builders and hover-tooltip helpers for OfferPanel cards.

const HEADER_BLEND := 0.32
const HEADER_BORDER := Color(0.1, 0.13, 0.26, 0.55)
const UP_FILL := Color(0.84, 0.94, 0.85, 1.0)
const UP_FILL_HOVER := Color(0.76, 0.91, 0.78, 1.0)
const UP_BORDER := Color(0.20, 0.56, 0.28, 0.90)
const DOWN_FILL := Color(0.99, 0.87, 0.82, 1.0)
const DOWN_FILL_HOVER := Color(0.98, 0.80, 0.73, 1.0)
const DOWN_BORDER := Color(0.76, 0.26, 0.20, 0.90)
const PLAIN_FILL := Color(0.92, 0.90, 0.84, 1.0)
const PLAIN_FILL_HOVER := Color(0.87, 0.85, 0.78, 1.0)
const PLAIN_BORDER := Color(0.34, 0.37, 0.50, 0.55)
const LOYAL_FILL := Color(0.98, 0.94, 0.74, 1.0)
const LOYAL_FILL_HOVER := Color(0.98, 0.90, 0.62, 1.0)
const LOYAL_BORDER := Color(0.68, 0.52, 0.12, 0.90)
const CLASS_PILL_FILL := Color(0.99, 0.97, 0.92, 0.92)
const CLASS_PILL_HOVER := Color(1.0, 0.99, 0.96, 1.0)
const CLASS_PILL_BORDER := Color(0.1, 0.13, 0.26, 0.70)
const SCHEDULE_FILL := Color(0.95, 0.92, 0.85, 1.0)
const SCHEDULE_BORDER := Color(0.1, 0.13, 0.26, 0.18)
const HOVER_BORDER := Color(0.1, 0.13, 0.26, 0.95)
const TOOLTIP_MAX_W := 300.0


class TraitPill:
	extends Label

	var tip_title := ""

	func _make_custom_tooltip(for_text: String) -> Object:
		return OfferCardView.make_tooltip_card(tip_title, for_text)


class ChipPanel:
	extends PanelContainer

	var tip_title := ""

	func _make_custom_tooltip(for_text: String) -> Object:
		return OfferCardView.make_tooltip_card(tip_title, for_text)


static func format_thousands(amount: int) -> String:
	var sign_prefix := "-" if amount < 0 else ""
	var raw := str(absi(amount))
	if raw.length() <= 3:
		return sign_prefix + raw
	var out := ""
	var count := 0
	for i in range(raw.length() - 1, -1, -1):
		if count > 0 and count % 3 == 0:
			out = "," + out
		out = raw[i] + out
		count += 1
	return sign_prefix + out


static func plane_class_name(offer: Dictionary) -> String:
	if FlightContract.is_charter(offer):
		return TranslationServer.translate("Charter")
	match String(offer.get("plane_size", "")):
		PlaneClasses.SMALL:
			return TranslationServer.translate("Small")
		PlaneClasses.MEDIUM:
			return TranslationServer.translate("Medium")
		PlaneClasses.LARGE:
			return TranslationServer.translate("Large")
	return ""


static func plane_class_tooltip(offer: Dictionary) -> String:
	if FlightContract.is_charter(offer):
		return OfferTraits.tooltip_for("charter", offer)
	match String(offer.get("plane_size", "")):
		PlaneClasses.SMALL:
			return TranslationServer.translate(
				"Small plane: Fits Small, Medium, and Large runways."
			)
		PlaneClasses.MEDIUM:
			return TranslationServer.translate(
				"Medium plane: Needs at least a Medium runway and stand."
			)
		PlaneClasses.LARGE:
			return TranslationServer.translate("Large plane: Needs a Large runway and stand.")
	return ""


static func build_header_band(
	offer: Dictionary, title_text: String, compact: bool, badge: PanelContainer
) -> PanelContainer:
	var id := String(offer["id"])
	var airline := String(offer.get("airline", ""))
	var band := PanelContainer.new()
	band.name = "HeaderBand_%s" % id
	band.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = OfferPanel.airline_color(airline).lerp(
		Color(0.99, 0.97, 0.92, 1.0), HEADER_BLEND
	)
	style.border_color = HEADER_BORDER
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 2
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 4
	style.corner_radius_bottom_right = 4
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 5.0
	style.content_margin_bottom = 5.0
	band.add_theme_stylebox_override("panel", style)

	var header := HBoxContainer.new()
	header.name = "Header_%s" % id
	header.add_theme_constant_override("separation", 6 if compact else 8)
	header.add_child(badge)

	var title_label := Label.new()
	title_label.name = "Title_%s" % id
	title_label.text = title_text
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.theme_type_variation = &"HudTitle"
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if compact:
		title_label.add_theme_font_size_override("font_size", HudLayout.BODY)
	header.add_child(title_label)

	var class_name_text := plane_class_name(offer)
	if class_name_text != "":
		var pill := make_chip(
			"ClassPill_%s" % id,
			"ClassLabel",
			class_name_text,
			CLASS_PILL_FILL,
			CLASS_PILL_HOVER,
			CLASS_PILL_BORDER,
			plane_class_tooltip(offer),
			class_name_text,
			true
		)
		pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		header.add_child(pill)

	band.add_child(header)
	return band


static func build_schedule_box(id: String) -> PanelContainer:
	var box := PanelContainer.new()
	box.name = "ScheduleBox_%s" % id
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = SCHEDULE_FILL
	style.border_color = SCHEDULE_BORDER
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	box.add_theme_stylebox_override("panel", style)
	return box


static func style_trait_pill(pill: TraitPill, kind: StringName, tip_title: String) -> void:
	pill.tip_title = tip_title
	var fill := PLAIN_FILL
	var hover_fill := PLAIN_FILL_HOVER
	var border := PLAIN_BORDER
	match kind:
		&"up":
			fill = UP_FILL
			hover_fill = UP_FILL_HOVER
			border = UP_BORDER
		&"down":
			fill = DOWN_FILL
			hover_fill = DOWN_FILL_HOVER
			border = DOWN_BORDER
		&"loyal":
			fill = LOYAL_FILL
			hover_fill = LOYAL_FILL_HOVER
			border = LOYAL_BORDER
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	pill.add_theme_stylebox_override("normal", style)
	_bind_hover_style(pill, style, fill, hover_fill, border)


static func make_chip(
	chip_name: String,
	label_name: String,
	text: String,
	fill: Color,
	hover_fill: Color,
	border: Color,
	tooltip: String,
	tip_title := "",
	mark_badge_meta := false
) -> ChipPanel:
	var chip := ChipPanel.new()
	chip.name = chip_name
	chip.tip_title = tip_title if tip_title != "" else text
	chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	chip.mouse_filter = Control.MOUSE_FILTER_PASS
	chip.tooltip_text = tooltip
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	chip.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.name = label_name
	label.text = text
	if mark_badge_meta:
		label.set_meta(OfferPanel.BADGE_META, true)
	label.theme_type_variation = &"HudSmall"
	if mark_badge_meta:
		label.add_theme_font_size_override("font_size", HudLayout.CAPTION)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", OfferPanel.BADGE_BORDER)
	chip.add_child(label)
	_bind_hover_style(chip, style, fill, hover_fill, border)
	return chip


static func style_payout_label(label: Label, is_charter: bool) -> void:
	label.theme_type_variation = &"HudMoney"
	label.add_theme_font_size_override(
		"font_size", HudLayout.BODY if is_charter else HudLayout.TITLE - 2
	)


static func make_tooltip_card(title: String, body: String) -> PanelContainer:
	if body == "":
		return null
	var card := PanelContainer.new()
	card.theme = BuildMenu.HUD_THEME
	card.theme_type_variation = &"HudTopCard"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(col)
	if title != "":
		var head := Label.new()
		head.text = title
		head.theme_type_variation = &"HudCardName"
		head.add_theme_font_size_override("font_size", HudLayout.BODY - 2)
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(head)
	var copy := Label.new()
	copy.text = body
	copy.theme_type_variation = &"HudSmall"
	copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var font := copy.get_theme_font("font")
	var font_size := copy.get_theme_font_size("font_size")
	var text_w := (
		font.get_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if font != null
		else TOOLTIP_MAX_W
	)
	if text_w > TOOLTIP_MAX_W:
		copy.custom_minimum_size = Vector2(TOOLTIP_MAX_W, 0.0)
		copy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(copy)
	return card


static func _bind_hover_style(
	ctrl: Control, style: StyleBoxFlat, fill: Color, hover_fill: Color, border: Color
) -> void:
	ctrl.mouse_entered.connect(
		func() -> void:
			style.bg_color = hover_fill
			style.border_color = HOVER_BORDER
	)
	ctrl.mouse_exited.connect(
		func() -> void:
			style.bg_color = fill
			style.border_color = border
	)
