class_name ShaderTileSdf
extends RefCounted
## Pure signed-distance-field math for Shader Tiles (see CLAUDE.md "Shader Tiles" plan) — a
## reference GDScript implementation validated by unit tests before the same formulas are
## reproduced in GLSL by ShaderTileCodegen, so a shader bug is distinguishable from a math bug.
## `local` is always in the cell's own unrotated grid-cell space (already offset by the neighbor
## cell's center); zero-dependency, no Node/Settings access.

const NO_SHAPE := 1e20  # stand-in for "infinitely far" — ShaderTileCell.Shape.NONE contributes this


## Axis-aligned box SDF, negative inside. `half_extents` per-axis (a uniform square passes equal
## x/y).
static func sdf_rect(local: Vector2, half_extents: Vector2) -> float:
	var d := Vector2(absf(local.x), absf(local.y)) - half_extents
	var outside := Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0)).length()
	var inside := minf(maxf(d.x, d.y), 0.0)
	return outside + inside


static func sdf_square(local: Vector2, half_size: float) -> float:
	return sdf_rect(local, Vector2(half_size, half_size))


static func sdf_circle(local: Vector2, radius: float) -> float:
	return local.length() - radius


## Evaluates `cell`'s shape SDF at `local` (cell-local space, already offset by the cell's grid
## position) — rotates into the shape's own unrotated frame first. Returns `NO_SHAPE` for
## `Shape.NONE` so it never wins a union/nearest pick.
static func sdf_for_cell(cell: ShaderTileCell, local: Vector2) -> float:
	if cell.shape == ShaderTileCell.Shape.NONE:
		return NO_SHAPE
	var rotated := local.rotated(-cell.rotation * TAU)
	match cell.shape:
		ShaderTileCell.Shape.SQUARE:
			return sdf_square(rotated, cell.radius_x())
		ShaderTileCell.Shape.RECT:
			return sdf_rect(rotated, Vector2(cell.radius_x(), cell.radius_y()))
		ShaderTileCell.Shape.CIRCLE:
			return sdf_circle(rotated, cell.radius_x())
		_:
			return NO_SHAPE


## Polynomial smooth-min (Quilez) — blends two distances over a `k`-wide seam instead of a hard
## corner at equal distance. `k <= 0.0` degrades to a plain `minf`.
static func smooth_union(a: float, b: float, k: float) -> float:
	if k <= 0.0:
		return minf(a, b)
	var h := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerp(b, a, h) - k * h * (1.0 - h)


## Folds `smooth_union` across every distance in order — the blended surface used to decide
## "is this pixel inside any shape" (`result <= 0.0`). Order doesn't affect the final value (smin
## is associative/commutative up to floating-point noise).
static func combine(distances: Array[float], k: float) -> float:
	var result := NO_SHAPE
	for d in distances:
		result = smooth_union(result, d, k)
	return result


## Index of the nearest (hard-minimum) distance — used to pick which cell's *color* wins a pixel,
## kept separate from the smooth-blended surface distance so the blob boundary can be soft while
## the fill color still reads as one shape's flat/recipe color, not an average of two. Returns -1
## for an empty list.
static func nearest_index(distances: Array[float]) -> int:
	var best_i := -1
	var best_d := NO_SHAPE
	for i in distances.size():
		if distances[i] < best_d:
			best_d = distances[i]
			best_i = i
	return best_i
