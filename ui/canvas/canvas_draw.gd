class_name CanvasDraw
extends RefCounted
## Draw primitives shared by the canvas painters (CanvasView's passes, CanvasFacePainter, ...). Pure statics: each takes the
## CanvasItem to draw on -- the pass's `_ci`, never a bare `draw_*`. .claude/docs/CANVAS_PERFORMANCE.md


## Switches `ci` to world space: 1 world unit = one cell, panned and zoomed by `cam`. Pair with `end_world`.
static func begin_world(ci: CanvasItem, cam: CanvasCamera) -> void:
	var unit := cam.base_cell_px * cam.zoom
	ci.draw_set_transform(cam.pan, 0.0, Vector2(unit, unit))


static func end_world(ci: CanvasItem) -> void:
	ci.draw_set_transform(Vector2.ZERO)


## Traces each closed ring in `rings` (world space, under `begin_world`).
static func world_outline(ci: CanvasItem, rings: Array, color: Color, width: float, closed: bool = true) -> void:
	for ring: PackedVector2Array in rings:
		if ring.size() < 2:
			continue
		if not closed:
			ci.draw_polyline(ring, color, width)
			continue
		var loop := ring.duplicate()
		loop.append(ring[0])
		ci.draw_polyline(loop, color, width)


## `draw_colored_polygon`'s cached equivalent, and the reason `CanvasPolyCache.faces` stores a
## triangulation at all: `draw_colored_polygon` re-triangulates its polygon on the CPU on EVERY
## call (RenderingServer.canvas_item_add_polygon -> Geometry2D.triangulate_polygon, ear clipping,
## quadratic in the point count), which on a curve-sampled face is the single most expensive thing
## in a redraw -- and `_draw` runs on every motion event of every drag. This submits the same
## triangles directly, reusing the indices cached alongside the face's own points. Same
## `canvas_item_add_triangle_array` idiom `CanvasFacePainter.linear_gradient_fill` already uses; a one-entry
## `colors` array is the engine's own "one flat color for every vertex" form.
static func face_polygon(ci: CanvasItem, polys: CanvasPolyCache, fid: int, pts: PackedVector2Array, color: Color,
		uvs: PackedVector2Array = PackedVector2Array(), tex: Texture2D = null) -> void:
	indexed_polygon(ci, polys.face_indices(fid, pts), pts, color, uvs, tex)


## The shared submit step behind every cached polygon fill, grid faces and SVG nodes alike: hand
## RenderingServer a triangle list we already have indices for. Never route a filled polygon through
## `draw_colored_polygon` -- it re-runs ear clipping on the CPU on EVERY call (see CLAUDE.md "Face
## polygons are tessellated and triangulated once").
static func indexed_polygon(ci: CanvasItem, idx: PackedInt32Array, pts: PackedVector2Array, color: Color,
		uvs: PackedVector2Array = PackedVector2Array(), tex: Texture2D = null) -> void:
	if idx.is_empty():
		return  # degenerate/self-intersecting: draw_colored_polygon would have failed the same way
	var tex_rid := tex.get_rid() if tex != null else RID()
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), idx, pts,
		PackedColorArray([color]), uvs, PackedInt32Array(), PackedFloat32Array(), tex_rid)
