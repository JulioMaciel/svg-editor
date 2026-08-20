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
## convention, same as the plain flat-tint pattern case's `CanvasView._face_uvs`), so its correct
## phase genuinely does depend on the shape's absolute position. Accepted tradeoff: this composite's
## PATTERN phase is effectively frozen to wherever the shape was at its last actual bake (a genuine
## reshape/recolor/re-link, not a plain move) rather than staying perfectly world-anchored during a
## drag -- a minor, editor-preview-only cosmetic approximation. The atlas EXPORT bake is unaffected
## either way (`PolygonSdf.bake_color`'s existing composite branch already handles this combination
## correctly, per-pixel, with no such approximation -- see .claude/docs/VERTEX_COLORS.md).
##
## Lazily queued + cached, same async polling-cache shape `TextureBaker`/`TexturedGradientBaker`
## use: `get_texture` returns null the first ask (or while a fresh bake's in flight) and emits
## `baked` once ready, so `CanvasView` just `queue_redraw()`s on that signal.

signal baked(face_id: int)

const SIZE := 128

var _baker: TextureBaker  # shared with CanvasView's other pattern bakes
var _cache: Dictionary[int, Dictionary] = {}  # face_id -> {"key": String, "texture": ImageTexture, "local_bbox": Rect2}
var _pending: Dictionary[int, String] = {}    # face_id -> key currently baking


func set_baker(baker: TextureBaker) -> void:
	_baker = baker


## The cached composite for `face_id`, or null if none is ready yet.
func get_texture(face_id: int, doc: AssetDocument, f: FaceData, recipe: TextureRecipe) -> ImageTexture:
	if _baker == null or f.loop.is_empty():
		return null
	var origin := doc.vertices.get_pos(int(f.loop[0]))
	var key := _key(doc, f, recipe, origin)
	var entry: Dictionary = _cache.get(face_id, {})
	if entry.get("key", "") == key:
		return entry.get("texture")
	if _pending.get(face_id, "") == key:
		return null
	_pending[face_id] = key
	_bake(face_id, doc, f, recipe, origin, key)
	return null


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
	_pending.erase(face_id)


static func _key(doc: AssetDocument, f: FaceData, recipe: TextureRecipe, origin: Vector2) -> String:
	var parts := PackedStringArray()
	parts.append("%d:%s" % [recipe.id, str(recipe.tiling)])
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


func _bake(face_id: int, doc: AssetDocument, f: FaceData, recipe: TextureRecipe, origin: Vector2, key: String) -> void:
	var pattern: Image = await _baker.bake_now(recipe, Color.WHITE)  # neutral -- tint applied per-pixel below
	if pattern == null:
		_pending.erase(face_id)
		return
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
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var uv := Vector2((float(x) + 0.5) / float(SIZE), (float(y) + 0.5) / float(SIZE))
			var local: Vector2 = local_bbox.position + uv * local_bbox.size
			var world := local + origin  # pattern tiling is anchored to the world grid, not the shape
			var pat_uv := world / tiling
			var px := clampi(int(fposmod(pat_uv.x, 1.0) * pattern.get_width()), 0, pattern.get_width() - 1)
			var py := clampi(int(fposmod(pat_uv.y, 1.0) * pattern.get_height()), 0, pattern.get_height() - 1)
			var pat_c := pattern.get_pixel(px, py)
			var tint_c: Color = sampler.call(local)
			img.set_pixel(x, y, Color(pat_c.r * tint_c.r, pat_c.g * tint_c.g, pat_c.b * tint_c.b, pat_c.a * tint_c.a))
	_cache[face_id] = {"key": key, "texture": ImageTexture.create_from_image(img), "local_bbox": local_bbox}
	_pending.erase(face_id)
	baked.emit(face_id)
