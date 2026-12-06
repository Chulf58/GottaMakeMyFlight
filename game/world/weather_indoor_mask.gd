class_name WeatherIndoorMask
extends RefCounted
## Generates and caches a grid.size.x x grid.size.y FORMAT_R8 ImageTexture from
## BuildGrid.is_indoor(cell) whenever enclosure changes, so rain-streak shaders
## discard fragments inside arbitrary player-built terminals.

const CELL_SIZE_M := 1.0

var _image: Image
var _texture: ImageTexture
var _bytes := PackedByteArray()
var _grid_id := -1
var _enclosure_version := -1
var _grid_size := Vector2i.ZERO
var _grid_origin := Vector2.ZERO
var _grid_inv_size := Vector2.ZERO
var _indoor_count := 0


## Rebuilds the FORMAT_R8 indoor occupancy texture when `grid`'s enclosure
## state or dimensions changed. Returns true when the texture was updated.
func refresh(grid: BuildGrid) -> bool:
	if grid == null or grid.size.x <= 0 or grid.size.y <= 0:
		if _texture == null and _grid_id == -1:
			return false
		_clear()
		return true

	var origin_xz := Vector2(grid.origin.x, grid.origin.z)
	if (
		_texture != null
		and _grid_id == grid.grid_id()
		and _enclosure_version == grid.enclosure_version()
		and _grid_size == grid.size
		and _grid_origin == origin_xz
	):
		return false

	var cols := grid.size.x
	var rows := grid.size.y
	var total := cols * rows
	if _bytes.size() != total:
		_bytes.resize(total)

	var count := 0
	for y in rows:
		var row_offset := y * cols
		for x in cols:
			var indoor := grid.is_indoor(Vector2i(x, y))
			_bytes[row_offset + x] = 255 if indoor else 0
			if indoor:
				count += 1

	_grid_id = grid.grid_id()
	_enclosure_version = grid.enclosure_version()
	_grid_origin = origin_xz
	_grid_inv_size = Vector2(1.0 / (float(cols) * CELL_SIZE_M), 1.0 / (float(rows) * CELL_SIZE_M))
	_indoor_count = count

	if _image == null or _texture == null or _grid_size != grid.size:
		_grid_size = grid.size
		_image = Image.create_from_data(cols, rows, false, Image.FORMAT_R8, _bytes)
		_texture = ImageTexture.create_from_image(_image)
	else:
		_image.set_data(cols, rows, false, Image.FORMAT_R8, _bytes)
		_texture.update(_image)
	return true


func texture() -> ImageTexture:
	return _texture


func image() -> Image:
	return _image


func grid_origin() -> Vector2:
	return _grid_origin


func grid_inv_size() -> Vector2:
	return _grid_inv_size


func grid_size() -> Vector2i:
	return _grid_size


func indoor_count() -> int:
	return _indoor_count


func enclosure_version() -> int:
	return _enclosure_version


## Binds the current R8 indoor mask texture and grid UV parameters to `mat`.
func apply_to_material(mat: ShaderMaterial) -> void:
	if mat == null:
		return
	if _texture == null or _grid_inv_size == Vector2.ZERO:
		mat.set_shader_parameter("mask_enabled", 0.0)
		mat.set_shader_parameter("grid_origin", Vector2.ZERO)
		mat.set_shader_parameter("grid_inv_size", Vector2.ZERO)
		return
	mat.set_shader_parameter("indoor_mask", _texture)
	mat.set_shader_parameter("grid_origin", _grid_origin)
	mat.set_shader_parameter("grid_inv_size", _grid_inv_size)
	mat.set_shader_parameter("mask_enabled", 1.0)


## Samples the cached R8 mask at world XZ using the same UV mapping as
## weather_rain_streak.gdshader.
func sample_indoor(world_xz: Vector2) -> bool:
	if _image == null or _grid_size.x <= 0 or _grid_size.y <= 0 or _grid_inv_size == Vector2.ZERO:
		return false
	var uv := (world_xz - _grid_origin) * _grid_inv_size
	if uv.x < 0.0 or uv.x >= 1.0 or uv.y < 0.0 or uv.y >= 1.0:
		return false
	var px := clampi(int(floor(uv.x * float(_grid_size.x))), 0, _grid_size.x - 1)
	var py := clampi(int(floor(uv.y * float(_grid_size.y))), 0, _grid_size.y - 1)
	return _image.get_pixel(px, py).r > 0.5


func _clear() -> void:
	_image = null
	_texture = null
	_bytes.clear()
	_grid_id = -1
	_enclosure_version = -1
	_grid_size = Vector2i.ZERO
	_grid_origin = Vector2.ZERO
	_grid_inv_size = Vector2.ZERO
	_indoor_count = 0
