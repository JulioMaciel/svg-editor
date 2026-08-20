class_name VertexColorBaker
extends RefCounted
## Bakes a face's mesh-vertex-color fill into a small Image for the editor-preview canvas, cached by
## content hash (face_id -> corners/colors/bbox) so it only rebuilds when something actually
## changed. See CLAUDE.md "Vertex/edge color paint".
##
## Why a raster bake instead of GPU per-vertex-color triangles (the technique
## `CanvasView._append_gradient_triangles` uses for LINEAR gradient): that technique only produces
## correct results when the underlying color function is affine/linear across the whole shape, so
## ANY triangulation of the fill region samples it correctly. `VertexColorField`'s
## triangulate-once-then-barycentric field is NOT globally linear -- it's piecewise, one affine ramp
## per corner-triangle, with real slope discontinuities at the seams. A first version of this
## feature triangulated the dense, curve-sampled boundary polygon directly and fed per-vertex colors
## into a triangle-array draw call; for a concave/curved shape (many near-collinear boundary sample
## points, few real corners) `Geometry2D.triangulate_polygon` picks long, unstable diagonals there,
## and GPU-interpolating a non-linear field across one of those diagonals produces visible streaking
## that changes with camera zoom (the boundary sampling density, and hence the triangulation, isn't
## stable across zoom levels). RADIAL gradient and `TexturedGradientBaker` already hit this same
## "non-linear color function" problem and solved it the same way this class does: bake to an Image,
## evaluate the true field per pixel, sample the baked texture instead of trusting triangle
## interpolation. The atlas EXPORT path never had this bug -- `PolygonSdf.bake_color` already
## evaluates `VertexColorField`'s sampler once per output pixel directly, no triangulation involved.

const SIZE := 128

var _cache: Dictionary[int, Dictionary] = {}  # face_id -> {"key": String, "texture": ImageTexture}


## The cached bake for `face_id`, rebuilding if its corners/colors/bbox changed.
func get_texture(face_id: int, corners: PackedVector2Array, colors: PackedColorArray, world_bbox: Rect2) -> ImageTexture:
	var key := "%s:%s:%s" % [str(corners), str(colors), str(world_bbox)]
	var entry: Dictionary = _cache.get(face_id, {})
	if entry.get("key", "") == key:
		return entry.get("texture")
	var tex := _bake(corners, colors, world_bbox)
	_cache[face_id] = {"key": key, "texture": tex}
	return tex


func invalidate(face_id: int) -> void:
	_cache.erase(face_id)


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
