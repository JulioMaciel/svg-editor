class_name TexturedVertexColorBaker
extends RefCounted
## Bakes the editor-preview composite for a face that has BOTH mesh-vertex-color paint AND a linked
## hand-painted texture -- the one combination the vertex-color feature originally shipped without
## (reported: the game runtime correctly showed the texture under the vertex-color blend, the editor
## canvas didn't). Mirrors `TexturedGradientBaker` exactly -- same "bake the recipe's pattern
## NEUTRAL/white once, then multiply it component-wise by the tint's own per-pixel color" technique,
## just with `VertexColorField`'s sampler as the tint instead of a `FaceGradient`'s
## `axis_t`/`sample`. See CLAUDE.md "Vertex/edge color paint" / .claude/docs/VERTEX_COLORS.md.
##
## The tint half is baked/keyed in the SAME translation-invariant LOCAL frame `VertexColorBaker`
## uses (2026-08-19 (8), same reasoning as that class's own (7) fix) -- moving this combo's shape
## must not force a rebake either. The PATTERN half is intentionally NOT given that same treatment:
## a linked texture's tiling is anchored to the world grid (`ShaderCodegen`'s `pixel_uv / tiling`
## convention, same as the plain flat-tint pattern case's `FaceFillMesh.face_uvs`), so its correct
## phase genuinely does depend on the shape's absolute position. Accepted tradeoff: this composite's
## PATTERN phase is effectively frozen to wherever the shape was at its last actual bake (a genuine
## reshape/recolor/re-link, not a plain move) rather than staying perfectly world-anchored during a
## drag -- a minor, editor-preview-only cosmetic approximation. The atlas EXPORT bake is unaffected
## either way (`PolygonSdf.bake_color`'s existing composite branch already handles this combination
## correctly, per-pixel, with no such approximation -- see .claude/docs/VERTEX_COLORS.md).
##
## **2026-08-19 (9) — uses `TextureBaker.get_texture`, not `bake_now`.** v1 (2026-08-19 (8)) called
## `TextureBaker.bake_now()`, mirroring `TexturedGradientBaker` at the time -- but `bake_now`'s own
## doc comment scopes it to "a direct one-shot `await`... not the polling-cache shape `get_texture`
## is built for a redraw loop." Called from an async `_bake()` invoked on every redraw, it bypassed
## `TextureBaker`'s own queue/`_baking` serialization entirely, racing against whatever else that
## queue was doing to the one shared `_rect`/`_viewport` -- the composite never reliably appeared at
## all (reported: still not visible in the editor canvas after v1 shipped). Fixed by calling
## `TextureBaker.get_texture(recipe, Color.WHITE)` instead -- the real queued/cached/redraw-loop-safe
## entry point. This makes the whole class synchronous: no more `_pending`/`baked` signal of its
## own -- CanvasView already redraws on `TextureBaker.baked` (`_on_texture_baked`), so once the
## underlying pattern lands, the very next redraw naturally re-polls `get_texture` here and
## composites synchronously, same frame. `TexturedGradientBaker` had the identical defect (its own
## doc comment even claimed the shared-cache behavior this fix actually delivers) -- fixed alongside
## this one rather than left as a second, still-broken copy of the same mistake.
##
## **2026-08-20 (10) — pattern UV missing `* px_per_cell`.** (9) fixed the composite never
## appearing at all; once it did appear, the pattern was still wrong -- visibly stretched/smoothed
## into big blobs in the editor vs. the correctly-scaled, compact dots the exported game asset
## shows for the same recipe. `pat_uv` was computed as `world / tiling`, with `world` in GRID-CELL
## units -- but `tiling` is defined in real PIXELS (`ShaderCodegen`'s `pixel_uv / tiling`
## convention, same one `FaceFillMesh.face_uvs` already converts for: `(world * px_per_cell) /
## tiling`). Missing that conversion made the pattern repeat `px_per_cell` times less often than it
## should, i.e. each tile stretched `px_per_cell`x too large. `PolygonSdf.bake_color`'s own export
## composite branch never had this bug -- its `p` is already in real pixel coordinates by
## construction, so no separate conversion was ever needed there. `TexturedGradientBaker` had the
## identical bug, fixed alongside this one -- see its own doc comment.
##
## **2026-08-20 (11) — bake resolution scales with the shape's real size, not a fixed 128².** Even
## after (10)'s UV fix, the pattern still looked softer/lower-frequency than Godot's own live
## per-pixel shader (reported: "much more 'dots' effect" in the Godot screenshot vs. the editor).
## This composite pre-rasterizes into a fixed-size `Image` once and stretches it over the shape via
## UVs, unlike `library_shader`, which evaluates the recipe function fresh per SCREEN pixel every
## frame -- a shape with many tile repeats across its real pixel extent only got a fixed 128 texels
## to represent all of them, well under the live shader's effective resolution, worse still at
## higher editor zoom. `size` is now derived from the shape's own real-pixel extent (`local_bbox
## .size * px_per_cell`), clamped to `[MIN_SIZE, MAX_SIZE]` to bound memory/CPU cost -- still an
## approximation (fixed at bake time, not re-derived per zoom level), but tracks actual content size
## instead of an arbitrary constant. No cache-key change needed: `size` is purely derived from data
## the key already covers (vertex positions via `local_bbox`). `TexturedGradientBaker` had the
## identical fix applied alongside this one.

const MIN_SIZE := 64
const MAX_SIZE := 512

var _baker: TextureBaker  # shared with CanvasView's other pattern bakes
var _cache: Dictionary[int, Dictionary] = {}  # face_id -> {"key": String, "texture": ImageTexture, "local_bbox": Rect2}


func set_baker(baker: TextureBaker) -> void:
	_baker = baker


## The cached composite for `face_id`, or null if the underlying pattern hasn't baked yet (or no
## baker is set, or `f` has no loop) -- `TextureBaker.baked` is already wired to redraw the canvas,
## so this gets re-polled and resolved on a later frame automatically.
func get_texture(face_id: int, doc: AssetDocument, f: FaceData, recipe: TextureRecipe) -> ImageTexture:
	if _baker == null or f.loop.is_empty():
		return null
	var pattern_tex := _baker.get_texture(recipe, Color.WHITE)
	if pattern_tex == null:
		return null
	var origin := doc.vertices.get_pos(int(f.loop[0]))
	var key := _key(doc, f, recipe, pattern_tex, origin)
	var entry: Dictionary = _cache.get(face_id, {})
	if entry.get("key", "") == key:
		return entry.get("texture")
	var pattern := pattern_tex.get_image()
	var bc := VertexColorField.boundary_corners_and_colors(doc, f)
	var world_corners: PackedVector2Array = bc["corners"]
	var colors: PackedColorArray = bc["colors"]
	var local_corners := PackedVector2Array()
	local_corners.resize(world_corners.size())
	for i in world_corners.size():
		local_corners[i] = world_corners[i] - origin
	var local_bbox := VertexColorField.bbox_of(local_corners)
	var sampler := VertexColorField.build_sampler(local_corners, colors)
	var tiling := maxf(recipe.tiling, 0.0001)
	var px_per_cell := float(doc.px_per_cell)
	var size := clampi(int(maxf(local_bbox.size.x, local_bbox.size.y) * px_per_cell), MIN_SIZE, MAX_SIZE)
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var uv := Vector2((float(x) + 0.5) / float(size), (float(y) + 0.5) / float(size))
			var local: Vector2 = local_bbox.position + uv * local_bbox.size
			var world := local + origin  # pattern tiling is anchored to the world grid, not the shape
			var pat_uv := (world * px_per_cell) / tiling
			var px := clampi(int(fposmod(pat_uv.x, 1.0) * pattern.get_width()), 0, pattern.get_width() - 1)
			var py := clampi(int(fposmod(pat_uv.y, 1.0) * pattern.get_height()), 0, pattern.get_height() - 1)
			var pat_c := pattern.get_pixel(px, py)
			var tint_c: Color = sampler.call(local)
			img.set_pixel(x, y, Color(pat_c.r * tint_c.r, pat_c.g * tint_c.g, pat_c.b * tint_c.b, pat_c.a * tint_c.a))
	var tex := ImageTexture.create_from_image(img)
	_cache[face_id] = {"key": key, "texture": tex, "local_bbox": local_bbox}
	return tex


## The CURRENT world-space rect the last-baked composite for `face_id` covers -- cheap every call,
## same idiom as `VertexColorBaker.get_bbox`.
func get_bbox(face_id: int, doc: AssetDocument, f: FaceData) -> Rect2:
	var entry: Dictionary = _cache.get(face_id, {})
	if not entry.has("local_bbox") or f.loop.is_empty():
		return Rect2()
	var origin := doc.vertices.get_pos(int(f.loop[0]))
	var local_bbox: Rect2 = entry["local_bbox"]
	return Rect2(local_bbox.position + origin, local_bbox.size)


func invalidate(face_id: int) -> void:
	_cache.erase(face_id)


## `pattern_tex`'s own identity stands in for "recipe id + tint + current graph content" (see
## `TexturedGradientBaker._key`'s own comment for why) -- combined with the translation-invariant
## vertex/edge data `VertexColorBaker._key` already uses.
static func _key(doc: AssetDocument, f: FaceData, recipe: TextureRecipe, pattern_tex: ImageTexture, origin: Vector2) -> String:
	var parts := PackedStringArray()
	parts.append("%d:%d:%d" % [recipe.id, pattern_tex.get_instance_id(), doc.px_per_cell])
	var n := f.loop.size()
	for i in n:
		var va := int(f.loop[i])
		var p := doc.vertices.get_pos(va) - origin
		var c: Color = doc.vertices.get_color(va) if doc.vertices.has_color(va) else f.fill
		parts.append("%s:%s" % [p, c.to_html(true)])
		var vb := int(f.loop[(i + 1) % n])
		var eid := doc.edges.find_between(va, vb)
		if eid != -1:
			parts.append(JSON.stringify(doc.edges.get_edge(eid).to_json()))
	return "|".join(parts)
