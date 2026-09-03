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


## Rounds `world`'s angle around `origin` to the nearest multiple of `step_deg`, preserving its
## distance from origin. Shared by GradientHandleTool (the p1/direction handle, around p0) and
## EditTool's Curve mode (a bend handle, around its own chord-midpoint/endpoint anchor) -- both
## "snap a dragged point's angle around some pivot" in exactly the same way, just around a
## different pivot each time. `step_deg <= 0` is treated as 1° to avoid a divide-by-zero / infinite
## loop from a degenerate setting.
static func snap_angle(origin: Vector2, world: Vector2, step_deg: float) -> Vector2:
	var delta := world - origin
	if delta.length() < 0.001:
		return world
	var step := deg_to_rad(maxf(step_deg, 1.0))
	var angle: float = round(delta.angle() / step) * step
	return origin + Vector2(cos(angle), sin(angle)) * delta.length()
