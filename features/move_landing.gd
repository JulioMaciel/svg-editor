class_name MoveLanding
extends RefCounted
## Where a hand move (drag, nudge) lands relative to the 0.1 grid -- pure, no UI. Moves add a delta
## to the start position, so a vertex that starts OFF the grid (a Subtract junction) would otherwise
## stay off it forever. `.claude/docs/MOVE_LANDING.md`.
##
## A move whose every start is ONE position -- a lone vertex plus any seam twins stacked on it -- is a
## PLACEMENT: its delta is replaced by the one that lands that point on the grid. Anything else is a
## rigid translation and keeps its delta, so a dragged shape keeps its own junction geometry.

const ONE_POINT_EPS_SQ := 1e-8


## True when every start position is the same point (and there is at least one).
static func is_one_point(starts: Array) -> bool:
	if starts.is_empty():
		return false
	var p0: Vector2 = starts[0]
	for p: Vector2 in starts:
		if p.distance_squared_to(p0) > ONE_POINT_EPS_SQ:
			return false
	return true


## The delta that puts `start + delta` on the 0.1 grid: `delta` itself when the start is already on
## it (a whole-cell or 0.1 step keeps its size), else the step to the nearest grid point.
static func landing_delta(start: Vector2, delta: Vector2) -> Vector2:
	return TopologyOps.snap_decimal(start + delta) - start
