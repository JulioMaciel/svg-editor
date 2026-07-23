class_name TextureBaker
extends Node
## Bakes a TextureRecipe's procedural pattern to one seamless tile (a small ImageTexture) by
## rendering ShaderCodegen.preview_shader through an offscreen SubViewport — so CanvasView can
## paint a real preview of the texture on a face without a per-face ShaderMaterial. Baking is
## asynchronous (a GPU frame must render): `get_texture` returns the cached bake (or null the first
## time / while a fresh one is in flight) and emits `baked` once it lands, so a caller just
## queue_redraw()s on that signal. One viewport is reused and bakes are serialized (a queue) since
## the editor never needs more than one in flight.
##
## `get_texture`'s optional `tint` param feeds ShaderCodegen's `paint_color` uniform — the
## hand-painted-texture fill's per-face tint (see CLAUDE.md "Texturized colors" cross-link to the
## hand-painted feature). The cache/pending keys are widened to `"<recipe id>:<tint hex>"` because
## one recipe is routinely reused with many different tints across faces — keying by recipe id
## alone would make two differently-tinted faces sharing a recipe thrash each other's single cache
## entry on every fetch. Callers that never pass a tint (marker-match painting, panel thumbnails)
## get the stable default-white key, unchanged behavior from before this field existed.

signal baked(recipe_id: int)
signal node_baked(recipe_id: int, node_id: int)

const BAKE_SIZE := 128
const _DEFAULT_TINT := Color(1.0, 1.0, 1.0, 1.0)

var _viewport: SubViewport
var _rect: ColorRect
var _cache: Dictionary[String, Dictionary] = {}    # "<id>:<tint hex>" -> {"hash": int, "texture": ImageTexture}
var _pending: Dictionary[String, int] = {}         # "<id>:<tint hex>" -> hash currently queued/baking
var _node_cache: Dictionary[Vector2i, Dictionary] = {}  # (recipe id, node id) -> {"hash","texture"}
var _node_pending: Dictionary[Vector2i, int] = {}       # (recipe id, node id) -> hash currently queued/baking
var _queue: Array[Dictionary] = []              # {"kind": "recipe"|"node", recipe, hash, node_id?, tint?}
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


## The cached bake for `recipe` tinted by `tint`, or null if none is ready yet (a fresh bake is
## queued the first time, or whenever the graph's content hash changes since the last one). `tint`
## defaults to white/no-op — the existing marker-match painting and panel-thumbnail callers don't
## pass one.
func get_texture(recipe: TextureRecipe, tint: Color = _DEFAULT_TINT) -> ImageTexture:
	var key := _key(recipe.id, tint)
	var h := _graph_hash(recipe)
	var entry: Dictionary = _cache.get(key, {})
	if entry.get("hash", -1) == h:
		return entry.get("texture")
	if _pending.get(key, -1) != h:
		_pending[key] = h
		_queue.append({"kind": "recipe", "recipe": recipe, "hash": h, "tint": tint})
		_drain_queue()
	return null


## Renders `recipe` tinted by `tint` right now, uncached and unqueued — for callers (the atlas
## export baker) that need a direct one-shot `await`, not the polling-cache shape `get_texture` is
## built for a redraw loop.
func bake_now(recipe: TextureRecipe, tint: Color = _DEFAULT_TINT) -> Image:
	var shader := Shader.new()
	shader.code = ShaderCodegen.preview_shader(recipe)
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("paint_color", tint)
	_rect.material = mat
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	return _viewport.get_texture().get_image()


## Sweeps every cached/pending tint variant of `recipe_id` — a graph edit invalidates every
## tinted bake's pixels, not just whichever tint happened to be cached most recently.
func invalidate(recipe_id: int) -> void:
	var prefix := "%d:" % recipe_id
	for key: String in _cache.keys().duplicate():
		if key.begins_with(prefix):
			_cache.erase(key)
	for key: String in _pending.keys().duplicate():
		if key.begins_with(prefix):
			_pending.erase(key)


static func _key(recipe_id: int, tint: Color) -> String:
	return "%d:%s" % [recipe_id, tint.to_html(true)]


## The cached bake of one node's own output (standalone, not the whole recipe), or null if none is
## ready yet — same lazily-queued shape as `get_texture`, used for the graph editor's per-node
## preview thumbnails.
func get_node_texture(recipe: TextureRecipe, node_id: int) -> ImageTexture:
	var key := Vector2i(recipe.id, node_id)
	var h := _node_hash(recipe, node_id)
	var entry: Dictionary = _node_cache.get(key, {})
	if entry.get("hash", -1) == h:
		return entry.get("texture")
	if _node_pending.get(key, -1) != h:
		_node_pending[key] = h
		_queue.append({"kind": "node", "recipe": recipe, "hash": h, "node_id": node_id})
		_drain_queue()
	return null


func invalidate_node(recipe_id: int, node_id: int) -> void:
	var key := Vector2i(recipe_id, node_id)
	_node_cache.erase(key)
	_node_pending.erase(key)


## Clears every cached/pending per-node preview for `recipe_id` — call when the graph's node set
## changes shape (add/remove/rewire), since a stale thumbnail could otherwise linger under a reused
## node id.
func invalidate_all_nodes(recipe_id: int) -> void:
	for key: Vector2i in _node_cache.keys().duplicate():
		if key.x == recipe_id:
			_node_cache.erase(key)
	for key: Vector2i in _node_pending.keys().duplicate():
		if key.x == recipe_id:
			_node_pending.erase(key)


func _drain_queue() -> void:
	if _baking or _queue.is_empty():
		return
	_baking = true
	var item: Dictionary = _queue.pop_front()
	if item["kind"] == "node":
		_bake_node(item["recipe"], item["node_id"], item["hash"])
	else:
		_bake(item["recipe"], item["hash"], item["tint"])


func _bake(recipe: TextureRecipe, h: int, tint: Color) -> void:
	var key := _key(recipe.id, tint)
	var img := await bake_now(recipe, tint)
	_cache[key] = {"hash": h, "texture": ImageTexture.create_from_image(img)}
	_pending.erase(key)
	_baking = false
	baked.emit(recipe.id)
	_drain_queue()


func _bake_node(recipe: TextureRecipe, node_id: int, h: int) -> void:
	var shader := Shader.new()
	shader.code = ShaderCodegen.node_preview_shader(recipe, node_id)
	var mat := ShaderMaterial.new()
	mat.shader = shader
	_rect.material = mat
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _viewport.get_texture().get_image()
	var key := Vector2i(recipe.id, node_id)
	_node_cache[key] = {"hash": h, "texture": ImageTexture.create_from_image(img)}
	_node_pending.erase(key)
	_baking = false
	node_baked.emit(recipe.id, node_id)
	_drain_queue()


static func _graph_hash(recipe: TextureRecipe) -> int:
	return hash(JSON.stringify(recipe.graph.to_json()))


static func _node_hash(recipe: TextureRecipe, node_id: int) -> int:
	return hash([_graph_hash(recipe), node_id])
