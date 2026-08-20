class_name VertexColorBaker
extends RefCounted
## Bakes a face's mesh-vertex-color fill into a small Image for the editor-preview canvas, cached by
## content hash (face_id -> a CHEAP key -> texture) so it only rebuilds when something actually
## changed. See CLAUDE.md "Vertex/edge color paint".
##
## Why a raster bake instead of GPU per-vertex-color triangles (the technique
## `CanvasView._append_gradient_triangles` uses for LINEAR gradient): that technique only produces
## correct results when the underlying color function is affine/linear across the whole shape, so
## ANY triangulation of the fill region samples it correctly. `VertexColorField`'s mean-value-
## coordinate field is NOT globally linear. RADIAL gradient and `TexturedGradientBaker` already hit
## this same "non-linear color function" problem and solved it the same way this class does: bake to
## an Image, evaluate the true field per pixel, sample the baked texture instead of trusting triangle
## interpolation. The atlas EXPORT path never had this bug -- `PolygonSdf.bake_color` already
## evaluates `VertexColorField`'s sampler once per output pixel directly, no triangulation involved.
##
## Cache key is deliberately CHEAP (2026-08-19 (5) perf fix): it reads only `f.loop`'s own vertex
## positions/colors + each boundary edge's raw curve fields (`to_json()`, same idiom `GradientBaker`
## already hashes a `FaceGradient` by) -- no bezier sampling, no dense point array, no stringifying
## hundreds of floats. `get_texture` is called on every single canvas redraw for every vertex-color
## face in the document (any hover, pan, or unrelated edit triggers a full-canvas repaint), so the
## MISS path (rebuild via `VertexColorField.boundary_corners_and_colors`, which DOES densely sample
## every curved edge, then bakes `SIZE`x`SIZE` pixels through mean value coordinates) must never run
## on a cache HIT. An earlier version keyed off the dense (corners, colors) arrays themselves --
## correct, but building AND stringifying that dense array happened unconditionally on every redraw
## regardless of whether anything changed, which is what made the whole app feel heavy once vertex-
## color faces existed in a document (every idle redraw was paying full boundary-resampling cost for
## every such face, not just the one actually being edited).

const SIZE := 128

var _cache: Dictionary[int, Dictionary] = {}  # face_id -> {"key": String, "texture": ImageTexture}


## The cached bake for `face_id`, rebuilding only if its cheap content key changed.
func get_texture(face_id: int, doc: AssetDocument, f: FaceData, world_bbox: Rect2) -> ImageTexture:
	var key := _key(doc, f, world_bbox)
	var entry: Dictionary = _cache.get(face_id, {})
	if entry.get("key", "") == key:
		return entry.get("texture")
	var bc := VertexColorField.boundary_corners_and_colors(doc, f)
	var corners: PackedVector2Array = bc["corners"]
	var colors: PackedColorArray = bc["colors"]
	var tex := _bake(corners, colors, world_bbox)
	_cache[face_id] = {"key": key, "texture": tex}
	return tex


func invalidate(face_id: int) -> void:
	_cache.erase(face_id)


## O(loop size) -- every loop vertex's own position + resolved color, plus each boundary edge's raw
## curve fields (covers curve kind, cp1/cp2, and any multi-handle extra_cp1/extra_cp2 -- to_json()
## already serializes all of them, so nothing curve-shape-relevant can be missed). Deliberately never
## walks a curve's own sampled points -- that's exactly the expensive work this key exists to avoid
## paying for on a cache hit.
static func _key(doc: AssetDocument, f: FaceData, world_bbox: Rect2) -> String:
	var parts := PackedStringArray()
	var n := f.loop.size()
	for i in n:
		var va := int(f.loop[i])
		var p := doc.vertices.get_pos(va)
		var c: Color = doc.vertices.get_color(va) if doc.vertices.has_color(va) else f.fill
		parts.append("%s:%s" % [p, c.to_html(true)])
		var vb := int(f.loop[(i + 1) % n])
		var eid := doc.edges.find_between(va, vb)
		if eid != -1:
			parts.append(JSON.stringify(doc.edges.get_edge(eid).to_json()))
	parts.append(str(world_bbox))
	return "|".join(parts)


func _bake(corners: PackedVector2Array, colors: PackedColorArray, world_bbox: Rect2) -> ImageTexture:
	var sampler := VertexColorField.build_sampler(corners, colors)
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var uv := Vector2((float(x) + 0.5) / float(SIZE), (float(y) + 0.5) / float(SIZE))
			var world: Vector2 = world_bbox.position + uv * world_bbox.size
			var c: Color = sampler.call(world)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)
