class_name GridSnapper
extends RefCounted
## Pure conversion between screen pixels and integer grid cells, given the canvas view (pan
## offset + zoom) and the base cell pixel size. No state, no UI — static functions only.
##
## Screen mapping: screen = pan + cell * (cell_px * zoom). The inverse rounds to the nearest
## integer cell, which is how every tool snaps the cursor to the grid.

static func screen_to_cell(screen: Vector2, pan: Vector2, zoom: float, cell_px: float) -> Vector2i:
	var unit := cell_px * zoom
	if unit <= 0.0:
		return Vector2i.ZERO
	var c := (screen - pan) / unit
	return Vector2i(roundi(c.x), roundi(c.y))


static func cell_to_screen(cell: Vector2i, pan: Vector2, zoom: float, cell_px: float) -> Vector2:
	var unit := cell_px * zoom
	return pan + Vector2(cell.x, cell.y) * unit


## Same mapping as `cell_to_screen` but for a fractional grid-space point (e.g. a bezier control
## point, which can sit off-grid) instead of an integer cell.
static func world_to_screen(world: Vector2, pan: Vector2, zoom: float, cell_px: float) -> Vector2:
	var unit := cell_px * zoom
	return pan + world * unit
