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
## Cache key is deliberately CHEAP (2026-08-19 (5)): it reads only `f.loop`'s own vertex
## positions/colors + each boundary edge's raw curve fields (`to_json()`, same idiom `GradientBaker`
## already hashes a `FaceGradient` by) -- no bezier sampling, no dense point array, no stringifying
## hundreds of floats. `get_texture` is called on every single canvas redraw for every vertex-color
## face in the document (any hover, pan, or unrelated edit triggers a full-canvas repaint), so the
## MISS path (rebuild via `VertexColorField.boundary_corners_and_colors`, which DOES densely sample
## every curved edge, then bakes `SIZE`x`SIZE` pixels through mean value coordinates) must never run
## on a cache HIT.
##
## The bbox this bakes over is computed INTERNALLY, from the same dense world-space boundary corners
## the bake already needs -- never passed in from the caller (2026-08-19 (6)). A first version took
## `world_bbox` as a param, computed by the caller (`CanvasView._world_bbox(pts)`) from the currently
## on-screen `pts` -- but a curved face's screen-space boundary is sampled at a ZOOM-DEPENDENT
## density (`_curve_screen_points`'s own doc comment: "finely enough... to look smooth at any zoom"),
## so that bbox's exact floating-point extent shifted slightly on every zoom tick, changing the cache
## key (`str(world_bbox)` was part of it) and forcing a full expensive rebake continuously while
## zooming -- reported as "still quite broken on zooming" after the (5) perf fix. Bboxing off this
## class's own fixed-density world-space sample instead makes it depend only on actual face geometry
## (positions/colors/curve fields), never on the current camera pan/zoom.

const SIZE := 128

var _cache: Dictionary[int, Dictionary] = {}  # face_id -> {"key": String, "texture": ImageTexture, "bbox": Rect2}


## The cached bake for `face_id`, rebuilding only if its cheap content key changed. Call `get_bbox`
## right after to read back the world-space rect this texture covers (needed for UV-mapping the
## draw call) -- it reads the same cache entry this just wrote/confirmed, no recomputation.
func get_texture(face_id: int, doc: AssetDocument, f: FaceData) -> ImageTexture:
	var key := _key(doc, f)
	var entry: Dictionary = _cache.get(face_id, {})
	if entry.get("key", "") == key:
		return entry.get("texture")
	var bc := VertexColorField.boundary_corners_and_colors(doc, f)
	var corners: PackedVector2Array = bc["corners"]
	var colors: PackedColorArray = bc["colors"]
	var bbox := _bbox_of(corners)
	var tex := _bake(corners, colors, bbox)
	_cache[face_id] = {"key": key, "texture": tex, "bbox": bbox}
	return tex


## The world-space rect the last-baked texture for `face_id` covers. Only meaningful right after a
## `get_texture` call for the same `face_id` in the same draw pass.
func get_bbox(face_id: int) -> Rect2:
	var entry: Dictionary = _cache.get(face_id, {})
	return entry.get("bbox", Rect2())


func invalidate(face_id: int) -> void:
	_cache.erase(face_id)


## O(loop size) -- every loop vertex's own position + resolved color, plus each boundary edge's raw
## curve fields (covers curve kind, cp1/cp2, and any multi-handle extra_cp1/extra_cp2 -- to_json()
## already serializes all of them, so nothing curve-shape-relevant can be missed). Deliberately never
## walks a curve's own sampled points, and deliberately excludes anything view-dependent (camera
## pan/zoom) -- both are exactly the expensive/unstable inputs this key exists to avoid.
static func _key(doc: AssetDocument, f: FaceData) -> String:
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
	return "|".join(parts)


static func _bbox_of(pts: PackedVector2Array) -> Rect2:
	if pts.is_empty():
		return Rect2()
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	return r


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
