class_name InnerBorderGradientBaker
extends RefCounted
## Bakes the editor-preview raster for a face whose gradient is FaceGradient.Kind.INNER_BORDER —
## a constant-width color band hugging the polygon's own boundary (see FaceGradient.axis_t's
## INNER_BORDER branch). That falloff (distance to an arbitrary polygon's nearest edge) is not
## affine, so per-vertex UV interpolation over a triangle mesh would visibly cut corners the same
## way FaceGradient.uv_for's own doc comment describes for a naive RADIAL attempt — and engine
## GradientTexture2D can't express a custom polygon-relative metric at all. Instead this rasterizes
## a small Image covering the face's own world-space bounding box, sampling FaceGradient.axis_t
## per texel — the same "bake a CPU Image, cache by content key, draw as a textured polygon via
## CanvasView._bbox_uvs" pattern features/textured_gradient_baker.gd already uses for its own
## pattern+gradient composite.

const MIN_SIZE := 64
const MAX_SIZE := 512

var _cache: Dictionary[int, Dictionary] = {}  # face_id -> {"key": String, "texture": ImageTexture}


## The cached bake for `face_id`, or a freshly baked one if `fg`/`world_bbox`/`polygon` changed.
## `polygon` is the face's own boundary (world/grid-cell space, same frame as `world_bbox`) —
## required in the cache key too, since axis_t's distance-to-boundary depends on the actual edges,
## not just the bbox (a reshape that doesn't move the bbox extremes must still bust the cache).
func get_texture(face_id: int, fg: FaceGradient, world_bbox: Rect2, polygon: PackedVector2Array, px_per_cell: float) -> ImageTexture:
	var key := _key(fg, world_bbox, polygon, px_per_cell)
	var entry: Dictionary = _cache.get(face_id, {})
	if entry.get("key", "") == key:
		return entry.get("texture")
	var gradient := fg.to_gradient()
	var size := clampi(int(maxf(world_bbox.size.x, world_bbox.size.y) * px_per_cell), MIN_SIZE, MAX_SIZE)
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var uv := Vector2((float(x) + 0.5) / float(size), (float(y) + 0.5) / float(size))
			var world := world_bbox.position + uv * world_bbox.size
			img.set_pixel(x, y, gradient.sample(fg.axis_t(world, polygon)))
	var tex := ImageTexture.create_from_image(img)
	_cache[face_id] = {"key": key, "texture": tex}
	return tex


func invalidate(face_id: int) -> void:
	_cache.erase(face_id)


static func _key(fg: FaceGradient, world_bbox: Rect2, polygon: PackedVector2Array, px_per_cell: float) -> String:
	return "%s:%s:%s:%s" % [JSON.stringify(fg.to_json()), str(world_bbox), str(polygon), px_per_cell]
