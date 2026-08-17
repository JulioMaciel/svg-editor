class_name HandleAlign
extends RefCounted
## Figma-style smart-align magnet for a single dragged point (curve bend handles and gradient axis
## handles only ever move one point at a time, unlike EditTool's multi-vertex MOVE gesture -- see
## EditTool._apply_alignment for that richer per-vertex version this mirrors). Finds the best x match
## and best y match independently across `candidates` within `tol` (world units), snaps `raw` onto
## them, and returns every candidate lying on the matched line(s) for the guide-highlight overlay.


## Returns {"point": Vector2, "has_x": bool, "x": float, "has_y": bool, "y": float,
## "highlight": Array[Vector2]}. `point` is `raw` unchanged when nothing is within `tol`.
static func snap(raw: Vector2, candidates: Array[Vector2], tol: float) -> Dictionary:
	var empty_highlight: Array[Vector2] = []
	var result := {"point": raw, "has_x": false, "x": 0.0, "has_y": false, "y": 0.0, "highlight": empty_highlight}
	if tol <= 0.0 or candidates.is_empty():
		return result

	var best_dx := INF
	var target_x := 0.0
	var best_dy := INF
	var target_y := 0.0
	for cp in candidates:
		var dx := absf(raw.x - cp.x)
		if dx <= tol and dx < best_dx:
			best_dx = dx
			target_x = cp.x
		var dy := absf(raw.y - cp.y)
		if dy <= tol and dy < best_dy:
			best_dy = dy
			target_y = cp.y

	var has_x := best_dx < INF
	var has_y := best_dy < INF
	if not has_x and not has_y:
		return result

	var snapped := raw
	if has_x:
		snapped.x = target_x
	if has_y:
		snapped.y = target_y

	var highlight: Array[Vector2] = []
	for cp in candidates:
		if (has_x and absf(cp.x - target_x) <= tol) or (has_y and absf(cp.y - target_y) <= tol):
			highlight.append(cp)

	result["point"] = snapped
	result["has_x"] = has_x
	result["x"] = target_x
	result["has_y"] = has_y
	result["y"] = target_y
	result["highlight"] = highlight
	return result
