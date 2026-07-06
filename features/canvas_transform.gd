class_name CanvasTransform
extends RefCounted
## Pure rigid transform of a whole DocumentCanvas's geometry — rotates/flips an authored canvas to
## derive another variant (a furniture orientation, a mirrored facing) with zero extra art, for
## ExportOutput's Transformed case. Deep-clones the source via its own to_json()/from_json() round
## trip (the same mechanism undo already relies on), then remaps every vertex position, every
## edge's cp1/cp2 (as free vectors, not positions — same idea as TopologyOps._mirror_offset), and
## every FaceGradient's p0/p1 (as absolute points, like vertices). Since canvas_cells is always
## square and the pivot is the exact center, every Kind stays exact-integer for vertex positions —
## no rounding, unlike CanvasResize's rescale. The clone's `reference` (tracing image) is dropped —
## SvgExporter never reads it, so an export-only bundle doesn't need to carry it.
##
## Known v1 gap: a source canvas with `mirror_on = true` AND sketchy/dashed strokes reflects its
## slave-edge wobble across a vertical axis computed from `canvas_cells`/`EdgeData.mirror_of` at
## SvgExporter render time — a 90°/270°-rotated output of such a canvas may render that wobble
## slightly off (rotate + mirror-mode + sketchy is a narrow combination, not solved here).

enum Kind { NONE, ROTATE_90, ROTATE_180, ROTATE_270, FLIP_H, FLIP_V }


static func apply(src: DocumentCanvas, kind: int) -> DocumentCanvas:
	var out := DocumentCanvas.new()
	out.from_json(src.to_json())
	out.reference = ReferenceImage.new()
	if kind == Kind.NONE:
		return out
	var n := out.canvas_cells
	for vid in out.vertices.ids():
		out.vertices.set_pos(vid, _transform_cell(out.vertices.get_pos(vid), n, kind))
	for eid in out.edges.ids():
		var e := out.edges.get_edge(eid)
		e.cp1 = _transform_offset(e.cp1, kind)
		e.cp2 = _transform_offset(e.cp2, kind)
	for fid in out.faces.ids():
		var g := out.faces.get_face(fid).gradient
		if g != null:
			g.p0 = _transform_point(g.p0, float(n), kind)
			g.p1 = _transform_point(g.p1, float(n), kind)
	return out


static func _transform_cell(p: Vector2i, n: int, kind: int) -> Vector2i:
	match kind:
		Kind.ROTATE_90:
			return Vector2i(n - p.y, p.x)
		Kind.ROTATE_180:
			return Vector2i(n - p.x, n - p.y)
		Kind.ROTATE_270:
			return Vector2i(p.y, n - p.x)
		Kind.FLIP_H:
			return Vector2i(n - p.x, p.y)
		Kind.FLIP_V:
			return Vector2i(p.x, n - p.y)
	return p


static func _transform_point(p: Vector2, n: float, kind: int) -> Vector2:
	match kind:
		Kind.ROTATE_90:
			return Vector2(n - p.y, p.x)
		Kind.ROTATE_180:
			return Vector2(n - p.x, n - p.y)
		Kind.ROTATE_270:
			return Vector2(p.y, n - p.x)
		Kind.FLIP_H:
			return Vector2(n - p.x, p.y)
		Kind.FLIP_V:
			return Vector2(p.x, n - p.y)
	return p


## A curve control offset or gradient-axis vector — a free vector, not a position, so it's rotated
## /reflected in place with no translation (same distinction EdgeData's cp1/cp2 docstring draws).
static func _transform_offset(v: Vector2, kind: int) -> Vector2:
	match kind:
		Kind.ROTATE_90:
			return Vector2(-v.y, v.x)
		Kind.ROTATE_180:
			return Vector2(-v.x, -v.y)
		Kind.ROTATE_270:
			return Vector2(v.y, -v.x)
		Kind.FLIP_H:
			return Vector2(-v.x, v.y)
		Kind.FLIP_V:
			return Vector2(v.x, -v.y)
	return v
