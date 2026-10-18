class_name FaceFillMesh
extends RefCounted
## The pure mesh half of a face fill: the UV per boundary point for a textured / gradient / composite fill
## and the flat / per-vertex-colour triangle batches a linear gradient is submitted as. `CanvasView` owns the
## draw calls (`CanvasDraw.face_polygon`, the cached triangles); nothing here touches a canvas item.
## .claude/docs/CANVAS_PERFORMANCE.md

static func append_linear_regions(verts: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array,
		regions: Dictionary, fg: FaceGradient, gradient: Gradient, dim: float) -> void:
	append_flat(verts, colors, indices, regions["before"], fg.stops[0].color, dim)
	append_gradient(verts, colors, indices, regions["band"], fg, gradient, dim)
	append_flat(verts, colors, indices, regions["after"], fg.stops[fg.stops.size() - 1].color, dim)


## Triangulates `region` (world space) and appends its triangles to the shared `verts`/`colors`/
## `indices` batch, every vertex the same flat `color` (dim-multiplied alpha).
static func append_flat(verts: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array,
		region: PackedVector2Array, color: Color, dim: float) -> void:
	if region.size() < 3:
		return
	var tris := Geometry2D.triangulate_polygon(region)
	if tris.is_empty():
		return
	var base := verts.size()
	var c := Color(color.r, color.g, color.b, color.a * dim)
	verts.append_array(region)
	for p in region:
		colors.append(c)
	for idx in tris:
		indices.append(base + idx)


## Same as `append_flat`, but each vertex gets its own color from `gradient.sample
## (fg.axis_t(world_point))` instead of one flat color -- `region` (the clipped "band") is already
## provably within [0,1] along the axis, so this per-vertex color is exact and the GPU's own
## per-pixel interpolation across it is safe (a true affine ramp, not a clamped one).
static func append_gradient(verts: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array,
		region: PackedVector2Array, fg: FaceGradient, gradient: Gradient, dim: float) -> void:
	if region.size() < 3:
		return
	var tris := Geometry2D.triangulate_polygon(region)
	if tris.is_empty():
		return
	var base := verts.size()
	verts.append_array(region)
	for p in region:
		var c := gradient.sample(fg.axis_t(p))
		colors.append(Color(c.r, c.g, c.b, c.a * dim))
	for idx in tris:
		indices.append(base + idx)


## UV per (world-space) boundary point, in source-pixel units divided by the recipe's tiling period
## — matches ShaderCodegen.library_shader's `pixel_uv / tiling` convention so the editor preview and
## the game render the pattern at the same scale regardless of pan/zoom.
static func face_uvs(pts: PackedVector2Array, recipe: TextureRecipe, px_per_cell: float) -> PackedVector2Array:
	var uvs := PackedVector2Array()
	var tiling := maxf(recipe.tiling, 0.0001)
	for p in pts:
		uvs.append((p * px_per_cell) / tiling)
	return uvs


## UV per (world-space) boundary point for a gradient fill — each point projected through the
## gradient's own axis/center-radius math.
static func gradient_uvs(pts: PackedVector2Array, fg: FaceGradient) -> PackedVector2Array:
	var uvs := PackedVector2Array()
	for p in pts:
		uvs.append(fg.uv_for(p))
	return uvs


## Plain 0..1 UV across `bbox` for world-space `pts` -- used for a TexturedGradientBaker composite,
## since tiling/gradient are already baked into that image at its own resolution; no need for
## face_uvs' tiled-pattern math on top.
static func bbox_uvs(pts: PackedVector2Array, bbox: Rect2) -> PackedVector2Array:
	var uvs := PackedVector2Array()
	var sx := 1.0 / bbox.size.x if bbox.size.x > 0.0 else 0.0
	var sy := 1.0 / bbox.size.y if bbox.size.y > 0.0 else 0.0
	for p in pts:
		uvs.append(Vector2((p.x - bbox.position.x) * sx, (p.y - bbox.position.y) * sy))
	return uvs
