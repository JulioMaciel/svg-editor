class_name TextureBaker
extends Node
## Bakes a TextureRecipe's procedural pattern to one seamless tile (a small ImageTexture) by
## rendering ShaderCodegen.preview_shader through an offscreen SubViewport — so CanvasView can
## paint a real preview of the texture on a face without a per-face ShaderMaterial. Baking is
## asynchronous (a GPU frame must render): `get_texture` returns the cached bake (or null the first
## time / while a fresh one is in flight) and emits `baked` once it lands, so a caller just
## queue_redraw()s on that signal. One viewport is reused and bakes are serialized (a queue) since
## the editor never needs more than one in flight.

signal baked(recipe_id: int)

const BAKE_SIZE := 128

var _viewport: SubViewport
var _rect: ColorRect
var _cache: Dictionary[int, Dictionary] = {}    # recipe id -> {"hash": int, "texture": ImageTexture}
var _pending: Dictionary[int, int] = {}         # recipe id -> hash currently queued/baking
var _queue: Array[Array] = []                   # [TextureRecipe, int hash] pairs awaiting their turn
var _baking := false


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(BAKE_SIZE, BAKE_SIZE)
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_rect = ColorRect.new()
	_rect.size = Vector2(BAKE_SIZE, BAKE_SIZE)
	_viewport.add_child(_rect)
	add_child(_viewport)


## The cached bake for `recipe`, or null if none is ready yet (a fresh bake is queued the first
## time, or whenever the graph's content hash changes since the last one).
func get_texture(recipe: TextureRecipe) -> ImageTexture:
	var h := _graph_hash(recipe)
	var entry: Dictionary = _cache.get(recipe.id, {})
	if entry.get("hash", -1) == h:
		return entry.get("texture")
	if _pending.get(recipe.id, -1) != h:
		_pending[recipe.id] = h
		_queue.append([recipe, h])
		_drain_queue()
	return null


func invalidate(recipe_id: int) -> void:
	_cache.erase(recipe_id)
	_pending.erase(recipe_id)


func _drain_queue() -> void:
	if _baking or _queue.is_empty():
		return
	_baking = true
	var item: Array = _queue.pop_front()
	_bake(item[0], item[1])


func _bake(recipe: TextureRecipe, h: int) -> void:
	var shader := Shader.new()
	shader.code = ShaderCodegen.preview_shader(recipe)
	var mat := ShaderMaterial.new()
	mat.shader = shader
	_rect.material = mat
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _viewport.get_texture().get_image()
	_cache[recipe.id] = {"hash": h, "texture": ImageTexture.create_from_image(img)}
	_pending.erase(recipe.id)
	_baking = false
	baked.emit(recipe.id)
	_drain_queue()


static func _graph_hash(recipe: TextureRecipe) -> int:
	return hash(JSON.stringify(recipe.graph.to_json()))
