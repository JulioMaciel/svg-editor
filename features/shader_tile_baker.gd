class_name ShaderTileBaker
extends Node
## Bakes a ShaderTileAsset's live grid to a real deformed-shape Image by rendering
## ShaderTileCodegen's shader through an offscreen SubViewport — same idiom as TextureBaker,
## so ShaderTileGridView can show a live authoring preview without a per-view ShaderMaterial. The
## compiled Shader only depends on the TextureLibrary (which recipes exist), not on any one grid's
## content, so it's rebuilt only when the library's content hash changes (`_ensure_shader`) —
## a grid edit just swaps the two control-texture uniforms, no shader recompile. Baking is
## asynchronous (a GPU frame must render): `get_texture` returns the cached bake (or null the first
## time / while a fresh one is in flight) and emits `baked` once it lands. One viewport is reused
## and bakes are serialized (a queue) since the editor never needs more than one in flight.

signal baked(asset_id: int)

const DEFAULT_PX_PER_CELL := 32

var _viewport: SubViewport
var _rect: ColorRect
var _shader: Shader
var _shader_library_hash: int = -100000
var _cache: Dictionary[int, Dictionary] = {}   # asset id -> {"hash": int, "texture": ImageTexture}
var _pending: Dictionary[int, int] = {}        # asset id -> hash currently queued/baking
var _queue: Array[Dictionary] = []             # {"asset", "library", "px_per_cell", "hash"}
var _baking := false


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_rect = ColorRect.new()
	_viewport.add_child(_rect)
	add_child(_viewport)


## The cached bake for `asset`, or null if none is ready yet (a fresh bake is queued the first time,
## or whenever the grid's content or the library changes since the last one).
func get_texture(asset: ShaderTileAsset, library: TextureLibrary, px_per_cell: int = DEFAULT_PX_PER_CELL) -> ImageTexture:
	var h := _asset_hash(asset, library, px_per_cell)
	var entry: Dictionary = _cache.get(asset.id, {})
	if entry.get("hash", -1) == h:
		return entry.get("texture")
	if _pending.get(asset.id, -1) != h:
		_pending[asset.id] = h
		_queue.append({"asset": asset, "library": library, "px_per_cell": px_per_cell, "hash": h})
		_drain_queue()
	return null


func invalidate(asset_id: int) -> void:
	_cache.erase(asset_id)
	_pending.erase(asset_id)


func _drain_queue() -> void:
	if _baking or _queue.is_empty():
		return
	_baking = true
	var item: Dictionary = _queue.pop_front()
	_bake(item["asset"], item["library"], item["px_per_cell"], item["hash"])


func _bake(asset: ShaderTileAsset, library: TextureLibrary, px_per_cell: int, h: int) -> void:
	_ensure_shader(library)
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.set_shader_parameter("shape_tex", ImageTexture.create_from_image(asset.grid.to_shape_image()))
	mat.set_shader_parameter("color_tex", ImageTexture.create_from_image(asset.grid.to_color_image()))
	mat.set_shader_parameter("pattern_scale", 1.0)
	mat.set_shader_parameter("tiling", asset.tiling)
	_rect.material = mat
	var px_size := Vector2(asset.grid.width * px_per_cell, asset.grid.height * px_per_cell)
	_rect.size = px_size
	_viewport.size = Vector2i(px_size)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _viewport.get_texture().get_image()
	_cache[asset.id] = {"hash": h, "texture": ImageTexture.create_from_image(img)}
	_pending.erase(asset.id)
	_baking = false
	baked.emit(asset.id)
	_drain_queue()


func _ensure_shader(library: TextureLibrary) -> void:
	var lib_hash := _library_hash(library)
	if _shader != null and lib_hash == _shader_library_hash:
		return
	_shader = Shader.new()
	_shader.code = ShaderTileCodegen.tile_shader(library)
	_shader_library_hash = lib_hash


static func _library_hash(library: TextureLibrary) -> int:
	return hash(JSON.stringify(library.to_json()))


static func _asset_hash(asset: ShaderTileAsset, library: TextureLibrary, px_per_cell: int) -> int:
	return hash([JSON.stringify(asset.grid.to_json()), asset.tiling, _library_hash(library), px_per_cell])
