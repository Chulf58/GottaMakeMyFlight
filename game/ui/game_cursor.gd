extends Node
## Registers the custom Toon mouse cursors (arrow and pointing hand) at startup
## while staying safe under --headless test runs.

const ARROW_PATH := "res://assets/ui/cursor_arrow.png"
const HAND_PATH := "res://assets/ui/cursor_hand.png"
const ARROW_HOTSPOT := Vector2(5, 4)
const HAND_HOTSPOT := Vector2(14, 4)

var _applied := false


func _ready() -> void:
	apply_cursors()


func apply_cursors() -> bool:
	var arrow := load_arrow_texture()
	var hand := load_hand_texture()
	if arrow == null or hand == null:
		return false
	if DisplayServer.get_name() == "headless":
		_applied = false
		return false
	Input.set_custom_mouse_cursor(arrow, Input.CURSOR_ARROW, ARROW_HOTSPOT)
	Input.set_custom_mouse_cursor(hand, Input.CURSOR_POINTING_HAND, HAND_HOTSPOT)
	_applied = true
	return true


func is_applied() -> bool:
	return _applied


static func load_arrow_texture() -> Texture2D:
	return ResourceLoader.load(ARROW_PATH) as Texture2D


static func load_hand_texture() -> Texture2D:
	return ResourceLoader.load(HAND_PATH) as Texture2D
