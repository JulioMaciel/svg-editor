class_name TexturedGradientBaker
extends RefCounted
## Bakes the editor-preview composite for a face that has BOTH a gradient tint AND a linked
## hand-painted texture (2026-08-18, see CLAUDE.md "Hand-painted texture fill") — the one
## combination flat-tint-over-texture's existing shader-uniform bake can't handle, since the tint
## has to vary per pixel across the shape instead of being one constant. Bakes the recipe's pattern
## NEUTRAL (white) once via the shared TextureBaker, then rasterizes an output Image the size of the
## face's own world-space bounding box, multiplying each texel's wrapped pattern sample by the
## gradient's color at that same world position (the same `fg.axis_t(world)` +
## `fg.to_gradient().sample(t)` idiom features/stroke_boundary_sampler.gd's atlas-export "paint"
## callable already uses) — component-wise, straight (non-premultiplied) alpha, since this feeds an
## ordinary `draw_colored_polygon` call, not the analytic-SDF export path (that one's own
## compositing, in features/polygon_sdf.gd, premultiplies on write for its own reasons).
##
## **2026-08-19 (9) — actually uses `TextureBaker.get_texture`, not `bake_now`.** This class's own
## original doc comment claimed the neutral pattern bake was "via the shared TextureBaker so the two
## share one cache/queue" — but the code called `TextureBaker.bake_now()`, a low-level primitive
## `TextureBaker`'s OWN doc comment explicitly scopes to "a direct one-shot `await`... not the
## polling-cache shape `get_texture` is built for a redraw loop." Calling it from THIS class's own
## async `_bake`, itself invoked every redraw, is exactly the "redraw loop" `bake_now` says it's
## NOT meant for — it bypasses `TextureBaker`'s own queue/`_baking` serialization entirely, racing
## against whatever else that queue is doing to the one shared `_rect`/`_viewport`. Root-caused while
## fixing the identical, newer bug in the vertex-color sibling `TexturedVertexColorBaker` (reported:
## the composite never actually appeared in the editor canvas at all). Fixed by calling
## `TextureBaker.get_texture(recipe, Color.WHITE)` instead — the REAL queued/cached/redraw-loop-safe
## entry point, which also genuinely shares its cache with every other white-tint request now,
## fulfilling what the original comment claimed. This makes the whole class synchronous: no more
## `_pending`/`baked` signal of its own — CanvasView already redraws on `TextureBaker.baked`
## (`_on_texture_baked`), so once the underlying pattern lands, the very next redraw naturally
## re-polls `get_texture` here and composites synchronously, same frame.
##
## **2026-08-20 (10) — pattern UV missing `* px_per_cell`.** Root-caused while fixing the identical
## bug in the vertex-color sibling `TexturedVertexColorBaker` (reported: once (9) made the composite
## actually appear, it was visibly stretched into big smooth blobs in the editor vs. the correctly-
## scaled compact pattern the exported game asset shows). `pat_uv` was `world / tiling`, with
## `world` in GRID-CELL units -- but `tiling` is defined in real PIXELS (`ShaderCodegen`'s
## `pixel_uv / tiling` convention, same one `CanvasView._face_uvs` already converts for:
## `(world * px_per_cell) / tiling`). `get_texture` gained a `px_per_cell` param as a result (this
## class has no `AssetDocument` reference of its own, unlike the vertex-color sibling).
## `PolygonSdf.bake_color`'s own export composite branch never had this bug -- its `p` is already in
## real pixel coordinates by construction.
##
## **2026-08-20 (11) — bake resolution scales with the shape's real size, not a fixed 128².** Even
## after (10)'s UV fix, the pattern still looked visibly softer/lower-frequency in the editor than
## Godot's own live per-pixel shader (reported: "much more 'dots' effect" in the Godot screenshot).
## Root cause: this composite pre-rasterizes into a fixed-size `Image` once and stretches it over
## the shape via UVs, unlike Godot's `library_shader`, which evaluates the recipe function fresh
## per SCREEN pixel every frame -- so a shape with many tile repeats across its real pixel extent
## (e.g. ~17 repeats of an 18px-tiling pattern across a 300px-wide shape) only got a fixed 128 texels
## to represent all of them, well under Godot's effective per-pixel resolution, especially once the
## editor's own zoom multiplies the on-screen size further. `size` is now derived from the shape's
## own real-pixel extent (`world_bbox.size * px_per_cell`), clamped to `[MIN_SIZE, MAX_SIZE]` to
## bound memory/CPU cost -- still an approximation (fixed at bake time, not re-derived per zoom
## level the way the live shader is), but tracks actual content size instead of an arbitrary
## constant. No cache-key change needed: `size` is purely derived from `world_bbox`, which the key
## already covers.

const MIN_SIZE := 64
const MAX_SIZE := 512

var _baker: TextureBaker  # shared with CanvasView's own flat-tint pattern bakes
var _cache: Dictionary[int, Dictionary] = {}  # face_id -> {"key": String, "texture": ImageTexture}


func set_baker(baker: TextureBaker) -> void:
	_baker = baker


## The cached composite for `face_id`, or null if the underlying pattern hasn't baked yet (or no
## baker is set) — `TextureBaker.baked` is already wired to redraw the canvas, so this gets
## re-polled and resolved on a later frame automatically. `px_per_cell` converts `world_bbox`'s
## grid-cell units to the real pixels `recipe.tiling` is defined in (2026-08-20 (10) fix — see this
## class's own header comment).
func get_texture(face_id: int, recipe: TextureRecipe, fg: FaceGradient, world_bbox: Rect2, polygon: PackedVector2Array, px_per_cell: float) -> ImageTexture:
	if _baker == null:
		return null
	var pattern_tex := _baker.get_texture(recipe, Color.WHITE)
	if pattern_tex == null:
		return null
	var key := _key(recipe, pattern_tex, fg, world_bbox, polygon, px_per_cell)
	var entry: Dictionary = _cache.get(face_id, {})
	if entry.get("key", "") == key:
		return entry.get("texture")
	var pattern := pattern_tex.get_image()
	var tiling := maxf(recipe.tiling, 0.0001)
	var gradient := fg.to_gradient()
	var size := clampi(int(maxf(world_bbox.size.x, world_bbox.size.y) * px_per_cell), MIN_SIZE, MAX_SIZE)
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var uv := Vector2((float(x) + 0.5) / float(size), (float(y) + 0.5) / float(size))
			var world := world_bbox.position + uv * world_bbox.size
			var pat_uv := (world * px_per_cell) / tiling
			var px := clampi(int(fposmod(pat_uv.x, 1.0) * pattern.get_width()), 0, pattern.get_width() - 1)
			var py := clampi(int(fposmod(pat_uv.y, 1.0) * pattern.get_height()), 0, pattern.get_height() - 1)
			var pat_c := pattern.get_pixel(px, py)
			var tint_c := gradient.sample(fg.axis_t(world, polygon))
			img.set_pixel(x, y, Color(pat_c.r * tint_c.r, pat_c.g * tint_c.g, pat_c.b * tint_c.b, pat_c.a * tint_c.a))
	var tex := ImageTexture.create_from_image(img)
	_cache[face_id] = {"key": key, "texture": tex}
	return tex


func invalidate(face_id: int) -> void:
	_cache.erase(face_id)


## `pattern_tex`'s own identity stands in for "recipe id + tint + current graph content" —
## `TextureBaker.get_texture` returns the SAME object while its own cache entry is unchanged, and a
## fresh object only once the recipe's graph (or the requested tint) actually changed, so this key
## can't go stale even if the recipe's own pattern is edited after this class last composited it.
static func _key(recipe: TextureRecipe, pattern_tex: ImageTexture, fg: FaceGradient, world_bbox: Rect2, polygon: PackedVector2Array, px_per_cell: float) -> String:
	return "%d:%d:%s:%s:%s:%s" % [recipe.id, pattern_tex.get_instance_id(), JSON.stringify(fg.to_json()), str(world_bbox), str(polygon), px_per_cell]
