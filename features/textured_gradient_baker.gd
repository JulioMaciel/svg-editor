class_name TexturedGradientBaker
extends RefCounted
## Bakes the editor-preview composite for a face that has BOTH a gradient tint AND a linked
## hand-painted texture (2026-08-18, see CLAUDE.md "Hand-painted texture fill") — the one
## combination flat-tint-over-texture's existing shader-uniform bake can't handle, since the tint
## has to vary per pixel across the shape instead of being one constant. Bakes the recipe's pattern
## NEUTRAL (white, via the shared TextureBaker so the two share one cache/queue) once, then
## rasterizes an output Image the size of the face's own world-space bounding box, multiplying each
## texel's wrapped pattern sample by the gradient's color at that same world position (the same
## `fg.axis_t(world)` + `fg.to_gradient().sample(t)` idiom features/stroke_boundary_sampler.gd's
## atlas-export "paint" callable already uses) — component-wise, straight (non-premultiplied) alpha,
## since this feeds an ordinary `draw_colored_polygon` call, not the analytic-SDF export path (that
## one's own compositing, in features/polygon_sdf.gd, premultiplies on write for its own reasons).
##
## Lazily queued + cached by content hash, same polling-cache shape TextureBaker/GradientBaker use:
## get_texture returns null the first ask (or while a fresh bake's in flight) and emits `baked`
## once ready, so CanvasView just queue_redraw()s on that signal.

signal baked(face_id: int)

const SIZE := 128

var _baker: TextureBaker  # shared with CanvasView's own flat-tint pattern bakes
var _cache: Dictionary[int, Dictionary] = {}   # face_id -> {"key": String, "texture": ImageTexture}
var _pending: Dictionary[int, String] = {}     # face_id -> key currently baking


func set_baker(baker: TextureBaker) -> void:
	_baker = baker


## The cached composite for `face_id`, or null if none is ready yet.
func get_texture(face_id: int, recipe: TextureRecipe, fg: FaceGradient, world_bbox: Rect2) -> ImageTexture:
	if _baker == null:
		return null
	var key := _key(recipe, fg, world_bbox)
	var entry: Dictionary = _cache.get(face_id, {})
	if entry.get("key", "") == key:
		return entry.get("texture")
	if _pending.get(face_id, "") == key:
		return null
	_pending[face_id] = key
	_bake(face_id, recipe, fg, world_bbox, key)
	return null


func invalidate(face_id: int) -> void:
	_cache.erase(face_id)
	_pending.erase(face_id)


func _bake(face_id: int, recipe: TextureRecipe, fg: FaceGradient, world_bbox: Rect2, key: String) -> void:
	var pattern: Image = await _baker.bake_now(recipe, Color.WHITE)  # neutral -- tint applied per-pixel below
	if pattern == null:
		_pending.erase(face_id)
		return
	var tiling := maxf(recipe.tiling, 0.0001)
	var gradient := fg.to_gradient()
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var uv := Vector2((float(x) + 0.5) / float(SIZE), (float(y) + 0.5) / float(SIZE))
			var world := world_bbox.position + uv * world_bbox.size
			var pat_uv := world / tiling
			var px := clampi(int(fposmod(pat_uv.x, 1.0) * pattern.get_width()), 0, pattern.get_width() - 1)
			var py := clampi(int(fposmod(pat_uv.y, 1.0) * pattern.get_height()), 0, pattern.get_height() - 1)
			var pat_c := pattern.get_pixel(px, py)
			var tint_c := gradient.sample(fg.axis_t(world))
			img.set_pixel(x, y, Color(pat_c.r * tint_c.r, pat_c.g * tint_c.g, pat_c.b * tint_c.b, pat_c.a * tint_c.a))
	_cache[face_id] = {"key": key, "texture": ImageTexture.create_from_image(img)}
	_pending.erase(face_id)
	baked.emit(face_id)


static func _key(recipe: TextureRecipe, fg: FaceGradient, world_bbox: Rect2) -> String:
	return "%d:%s:%s" % [recipe.id, JSON.stringify(fg.to_json()), str(world_bbox)]
