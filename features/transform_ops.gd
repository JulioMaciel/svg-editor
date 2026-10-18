class_name TransformOps
extends RefCounted
## Whole-shape reflection helpers: the mirror axis offset, a vertex set's extent, which gradient faces lie fully inside a
## move set, and Flip Shape (every vertex reflected about its own bounding-box centre). Pure statics over a document.
## .claude/docs/MIRROR.md

## A curve control offset `v` reflected across an axis — negates the axis component (x for a
## vertical axis, y for horizontal). Shared by `mirror_edge_curves`/`flip_shape` (ShapeMirror keeps
## its own copy).
static func mirror_offset(v: Vector2, axis_vertical: bool) -> Vector2:
	return Vector2(-v.x, v.y) if axis_vertical else Vector2(v.x, -v.y)


## Reflects an ABSOLUTE world position `p` about the line `axis2` (a doubled coordinate -- see
## `flip_shape`'s own `axis2 := min+max` -- not a true single-coordinate axis, so the reflection is
## `axis2 - p.<axis>`, not `-p.<axis>` the way `_mirror_offset` treats a vertex-relative offset).
static func _mirror_point(p: Vector2, axis2: float, axis_vertical: bool) -> Vector2:
	return Vector2(axis2 - p.x, p.y) if axis_vertical else Vector2(p.x, axis2 - p.y)


## Which side of a selection mirrors onto which -- ShapeMirror (Mirror Shape, which picks its own
## axis) and `mirror_edge_curves` (the Copy Curve shortcuts, about the selection's bbox midline).
enum MirrorShapeDir { LEFT_TO_RIGHT, RIGHT_TO_LEFT, TOP_TO_BOTTOM, BOTTOM_TO_TOP }


## Which axis a Shape-mode selection flips across, in place, about its own bounding-box center --
## see `flip_shape`. Distinct from `MirrorShapeDir`: a flip has no "which side wins" (every vertex
## moves, not just one half), so there are only 2 values, not 4. HORIZONTAL reflects X (mirrors
## left<->right, `axis_vertical=true` in `_mirror_offset`'s convention); VERTICAL reflects Y
## (mirrors top<->bottom).
enum FlipDir { HORIZONTAL, VERTICAL }


## Axis-aligned min/max over a set of vertex ids -- unlike `ScaleOps.centroid_and_radius` (center +
## radius), `mirror_edge_curves`/`flip_shape` need the actual extent to derive their axis from.
static func vertex_bbox(doc: AssetDocument, vertex_ids: Array) -> Dictionary:
	var first := doc.vertices.get_pos(int(vertex_ids[0]))
	var min_v := first
	var max_v := first
	for v in vertex_ids:
		var p := doc.vertices.get_pos(int(v))
		min_v.x = minf(min_v.x, p.x)
		min_v.y = minf(min_v.y, p.y)
		max_v.x = maxf(max_v.x, p.x)
		max_v.y = maxf(max_v.y, p.y)
	return {"min": min_v, "max": max_v}


## Face ids in `doc` whose ENTIRE loop is contained in `vset` (a Dictionary/Set of vertex ids, or
## anything else with a fast `.has(int)`) AND carry a gradient fill -- the "whole shape moved, not
## just reshaped" test both `EditTool`'s drag and `EditCommandsController.nudge`'s WASD move share, since a
## `FaceGradient`'s `p0`/`p1` are absolute world points with no vertex anchor of their own (see
## FaceGradient's own header comment) and only a true whole-shape translation should carry them
## along.
static func gradient_faces_fully_in(doc: AssetDocument, vset: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.gradient == null:
			continue
		var fully := true
		for ring in f.rings():
			for v in ring:
				if not vset.has(int(v)):
					fully = false
					break
			if not fully:
				break
		if fully:
			out.append(fid)
	return out


## Flips (mirrors in place) every vertex + curved-edge control offset in `target` about the
## selection's OWN bounding-box center -- a true in-place reflection. Distinct from Mirror Shape
## (replaces one half with a mirrored copy of the other, creating new ids) -- `flip_shape` never
## creates or destroys a vertex/edge/face id, it only moves/updates the ones already in `target`.
## One shared axis over the WHOLE selection (same "one bbox, not per-shape" convention
## `mirror_edge_curves` already uses via `TopologyQueries.selection_target`) -- flipping several
## shapes at once moves them as one rigid unit, not each one flipping about its own separate
## center. No-op if `target` has fewer than 2 vertices, or a zero-width/height extent on the
## flipped axis (nothing to flip against).
## A reflection inverts a polygon's winding (CW<->CCW) -- each affected face's own loop is reversed
## in place afterward (nothing currently reads a face's winding directly -- fill,
## export, and hand-drawn outline inset all recompute signed area from the live loop instead of
## assuming a direction -- but every other whole-shape reflection in this codebase treats "stays
## canonically wound" as an invariant, so this keeps flip_shape consistent rather than the one
## silent exception). A FaceGradient's axis (p0/p1) is deliberately left untouched, same as plain
## vertex-dragging already leaves it -- see FaceGradient's own doc comment.
static func flip_shape(doc: AssetDocument, target: Dictionary, axis: int) -> void:
	var vertex_ids: Array = target.get("vertices", [])
	if vertex_ids.size() < 2:
		return
	var axis_vertical := axis == FlipDir.HORIZONTAL
	var bbox := vertex_bbox(doc, vertex_ids)
	var min_v: Vector2 = bbox["min"]
	var max_v: Vector2 = bbox["max"]
	var axis2 := (min_v.x + max_v.x) if axis_vertical else (min_v.y + max_v.y)
	var extent := (max_v.x - min_v.x) if axis_vertical else (max_v.y - min_v.y)
	if is_equal_approx(extent, 0.0):
		return

	for v in vertex_ids:
		var vid := int(v)
		var p := doc.vertices.get_pos(vid)
		var np := Vector2(axis2 - p.x, p.y) if axis_vertical else Vector2(p.x, axis2 - p.y)
		doc.vertices.set_pos(vid, np)

	for e_id in target.get("edges", []):
		var e := doc.edges.get_edge(int(e_id))
		if e != null and e.is_curved():
			e.cp1 = mirror_offset(e.cp1, axis_vertical)
			e.cp2 = mirror_offset(e.cp2, axis_vertical)
			for i in e.extra_cp1.size():
				e.extra_cp1[i] = mirror_offset(e.extra_cp1[i], axis_vertical)
			for i in e.extra_cp2.size():
				e.extra_cp2[i] = mirror_offset(e.extra_cp2[i], axis_vertical)

	for f_id in target.get("faces", []):
		var f := doc.faces.get_face(int(f_id))
		if f != null:
			var reversed_loop := f.loop.duplicate()
			reversed_loop.reverse()
			doc.faces.set_loop(int(f_id), reversed_loop)
			if f.has_holes():
				var reversed_holes: Array[PackedInt32Array] = []
				for ring in f.holes:
					var reversed_ring := ring.duplicate()
					reversed_ring.reverse()
					reversed_holes.append(reversed_ring)
				doc.faces.set_holes(int(f_id), reversed_holes)
			if f.gradient != null:
				# p0/p1 are ABSOLUTE world positions (see FaceGradient's own header comment), unlike
				# a vertex-relative cp1/cp2 offset -- mirror them with the same axis2-reflection
				# formula the vertices above just got, not _mirror_offset's negation-about-zero.
				f.gradient.p0 = _mirror_point(f.gradient.p0, axis2, axis_vertical)
				f.gradient.p1 = _mirror_point(f.gradient.p1, axis2, axis_vertical)
