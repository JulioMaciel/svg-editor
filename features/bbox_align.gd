class_name BboxAlign
extends RefCounted
## Figma-style smart-align magnet for a whole BOX rather than a point set: matches the dragged
## selection's bounding-box anchors (left/center/right, top/middle/bottom) against a flat list of
## candidate x/y coordinates, independently per axis. EditTool's Layer mode is the caller -- a
## whole-layer drag moves hundreds of vertices, so the per-vertex pair loop
## `EditTool._apply_alignment` uses for Vertex/Edge/Face/Shape mode (dragged x candidate, every
## frame) is both too slow and the wrong unit: what a user lines a layer up by is its edges and its
## center, not one arbitrary corner point. HandleAlign is the same idea for a single dragged point.
##
## Coordinates are plain floats (world/grid units), not vertex ids -- a candidate x may come from
## another layer's vertex OR from that layer's own bbox anchor, and both snap identically.


## The three x anchors (min, mid, max) and three y anchors of the box `min_v`..`max_v`.
static func anchors(min_v: Vector2, max_v: Vector2) -> Dictionary:
	var xs := PackedFloat64Array([min_v.x, (min_v.x + max_v.x) * 0.5, max_v.x])
	var ys := PackedFloat64Array([min_v.y, (min_v.y + max_v.y) * 0.5, max_v.y])
	return {"xs": xs, "ys": ys}


## `values` without the coordinates off the 0.1 grid -- a match on one would leave the dragged
## layer's vertices off it (`.claude/docs/MOVE_LANDING.md`).
static func on_grid_only(values: PackedFloat64Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for v in values:
		if TopologyOps.on_decimal_grid(v):
			out.append(v)
	return out


## Best (smallest) x match and best y match across every (moving anchor x candidate) pair within
## `tol`, each axis resolved independently -- a drag can land on one candidate's x and a different
## one's y, or on just one axis, or neither. Returns {"has_x": bool, "x": float, "offset_x": float,
## "has_y": ..., "y": ..., "offset_y": ...} where `offset_*` is what the caller adds to its drag
## delta to land on the matched line and `x`/`y` is the matched world coordinate (the guide line).
static func snap(moving_xs: PackedFloat64Array, moving_ys: PackedFloat64Array,
		cand_xs: PackedFloat64Array, cand_ys: PackedFloat64Array, tol: float) -> Dictionary:
	var result := {"has_x": false, "x": 0.0, "offset_x": 0.0, "has_y": false, "y": 0.0, "offset_y": 0.0}
	if tol <= 0.0:
		return result
	var bx := _best_axis(moving_xs, cand_xs, tol)
	if bx["found"]:
		result["has_x"] = true
		result["x"] = bx["target"]
		result["offset_x"] = bx["offset"]
	var by := _best_axis(moving_ys, cand_ys, tol)
	if by["found"]:
		result["has_y"] = true
		result["y"] = by["target"]
		result["offset_y"] = by["offset"]
	return result


static func _best_axis(moving: PackedFloat64Array, candidates: PackedFloat64Array, tol: float) -> Dictionary:
	var best := INF
	var target := 0.0
	var offset := 0.0
	for m in moving:
		for c in candidates:
			var d: float = absf(m - c)
			if d <= tol and d < best:
				best = d
				target = c
				offset = c - m
	return {"found": best < INF, "target": target, "offset": offset}
