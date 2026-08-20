class_name VertexColorBaker
extends RefCounted
## Bakes a face's mesh-vertex-color fill into a small Image for the editor-preview canvas, cached by
## content hash (face_id -> a CHEAP key -> texture) so it only rebuilds when something actually
## changed. See CLAUDE.md "Vertex/edge color paint".
##
## Why a raster bake instead of GPU per-vertex-color triangles: same reasoning `TexturedGradientBaker`
## already documents for its own case -- `VertexColorField`'s mean-value-coordinate field isn't
## globally linear, so GPU triangle interpolation isn't safe; bake to an Image and sample it instead.
##
## **2026-08-19 (7) -- baked in a translation-invariant LOCAL frame, not world space.** Two earlier
## fixes ((5) cheap redraw-frequency key, (6) internally-computed zoom-stable bbox) each patched one
## reported trigger without addressing the actual design flaw: the bake was keyed AND rasterized
## against each vertex's ABSOLUTE world position, so moving a shape -- dragging it, the single most
## common gesture on any shape -- looked exactly like "the content changed" and forced a full
## dense-boundary-resample-plus-128x128-mean-value-coordinate-bake on every single drag frame. That's
## not how the closest sibling feature does it: `GradientBaker` bakes a POSITION-INDEPENDENT pattern
## once (a plain 0..1 ramp) and positions it via cheap per-vertex UV math at draw time
## (`CanvasView._gradient_uvs`) -- moving a gradient-filled shape never touches `GradientBaker` at
## all. This class now follows that same shape: `_key`/the actual bake both work in a LOCAL frame
## (every position relative to `f.loop[0]`'s own current position, the "origin"), so a rigid
## translation -- every vertex shifting by the same delta, exactly what Shape/Face-mode drag does --
## leaves every relative position identical, which is a cache HIT with zero rebake. `get_bbox`
## reconstructs the CURRENT world-space rect cheaply (one vertex read + an add) from the cached
## LOCAL bbox and the CURRENT origin, every call, so the drawn position is always correct even
## between rebakes. Only an actual reshape (a vertex moving relative to the others) or a recolor
## still triggers a real rebake -- which is unavoidable, since the field genuinely did change.
##
## Cache key stays otherwise cheap (2026-08-19 (5)): loop vertex positions (now relative)/colors +
## each boundary edge's raw curve fields (`to_json()`, same idiom `GradientBaker` hashes a
## `FaceGradient` by -- and note `EdgeData.cp1`/`cp2` are already fractional OFFSETS, not absolute
## positions, per the domain model, so they're translation-invariant with no extra work here). No
## bezier sampling, no dense point array, no stringifying hundreds of floats on the cheap path.

const SIZE := 128

var _cache: Dictionary[int, Dictionary] = {}  # face_id -> {"key": String, "texture": ImageTexture, "local_bbox": Rect2}


## The cached bake for `face_id`, rebuilding only if its (translation-invariant) content key
## changed. Call `get_bbox` right after for the current world-space rect this texture covers.
func get_texture(face_id: int, doc: AssetDocument, f: FaceData) -> ImageTexture:
	if f.loop.is_empty():
		return null
	var origin := doc.vertices.get_pos(int(f.loop[0]))
	var key := _key(doc, f, origin)
	var entry: Dictionary = _cache.get(face_id, {})
	if entry.get("key", "") == key:
		return entry.get("texture")
	var bc := VertexColorField.boundary_corners_and_colors(doc, f)
	var world_corners: PackedVector2Array = bc["corners"]
	var colors: PackedColorArray = bc["colors"]
	var local_corners := PackedVector2Array()
	local_corners.resize(world_corners.size())
	for i in world_corners.size():
		local_corners[i] = world_corners[i] - origin
	var local_bbox := _bbox_of(local_corners)
	var tex := _bake(local_corners, colors, local_bbox)
	_cache[face_id] = {"key": key, "texture": tex, "local_bbox": local_bbox}
	return tex


## The CURRENT world-space rect the last-baked texture for `face_id` covers -- cheap every call (one
## vertex position read), so it's always correct even on a frame where get_texture was a cache hit
## and the shape has since translated.
func get_bbox(face_id: int, doc: AssetDocument, f: FaceData) -> Rect2:
	var entry: Dictionary = _cache.get(face_id, {})
	if not entry.has("local_bbox") or f.loop.is_empty():
		return Rect2()
	var origin := doc.vertices.get_pos(int(f.loop[0]))
	var local_bbox: Rect2 = entry["local_bbox"]
	return Rect2(local_bbox.position + origin, local_bbox.size)


func invalidate(face_id: int) -> void:
	_cache.erase(face_id)


## O(loop size), translation-invariant -- every loop vertex's position relative to `origin`
## (`f.loop[0]`'s own current world position) + its resolved color, plus each boundary edge's raw
## curve fields. A rigid translation of the whole face shifts `origin` by the same delta as every
## other vertex, so every relative position -- and hence this whole key -- is unchanged.
static func _key(doc: AssetDocument, f: FaceData, origin: Vector2) -> String:
	var parts := PackedStringArray()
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


static func _bbox_of(pts: PackedVector2Array) -> Rect2:
	if pts.is_empty():
		return Rect2()
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	return r


func _bake(local_corners: PackedVector2Array, colors: PackedColorArray, local_bbox: Rect2) -> ImageTexture:
	var sampler := VertexColorField.build_sampler(local_corners, colors)
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var uv := Vector2((float(x) + 0.5) / float(SIZE), (float(y) + 0.5) / float(SIZE))
			var local: Vector2 = local_bbox.position + uv * local_bbox.size
			var c: Color = sampler.call(local)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)
