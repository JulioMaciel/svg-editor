class_name CanvasCamera
extends RefCounted
## The canvas's view transform: `pan` (screen px of world origin), `zoom` and `base_cell_px` (on-screen px per
## cell at zoom 1.0), plus the world <-> screen conversions and the framing math built on them. Pure data and
## arithmetic: `CanvasView` owns the redraw and `view_changed` side of every change.

const BASE_CELL_PX := 24.0  # default on-screen px per cell; overridable via CanvasView.set_base_cell_px()
const MIN_ZOOM := 0.001
const MAX_ZOOM := 64.0

var pan := Vector2(60, 60)
var zoom := 1.0
var base_cell_px := BASE_CELL_PX


## On-screen px per world cell at the current zoom.
func unit() -> float:
	return base_cell_px * zoom


func cell_at(screen: Vector2) -> Vector2i:
	return GridSnapper.screen_to_cell(screen, pan, zoom, base_cell_px)


func cell_screen(cell: Vector2i) -> Vector2:
	return GridSnapper.cell_to_screen(cell, pan, zoom, base_cell_px)


## Screen position of a fractional grid-space point (e.g. a sampled curve point or a bezier control handle,
## which can sit off-grid) -- the `cell_screen` of `GridSnapper.world_to_screen`.
func world_screen(world: Vector2) -> Vector2:
	return GridSnapper.world_to_screen(world, pan, zoom, base_cell_px)


## Inverse of `world_screen` / `cell_screen`: the fractional grid-space point under a screen position.
func screen_to_world(screen: Vector2) -> Vector2:
	var u := unit()
	if u <= 0.0:
		return Vector2.ZERO
	return (screen - pan) / u


## The world rect (grid cells) a control of `size` shows.
func visible_world_rect(size: Vector2) -> Rect2:
	var top_left := screen_to_world(Vector2.ZERO)
	var bottom_right := screen_to_world(size)
	return Rect2(top_left, bottom_right - top_left)


## `px` screen pixels converted to fractional grid cells at the current zoom (0 when degenerate).
func px_to_world(px: float) -> float:
	var u := unit()
	if u <= 0.0:
		return 0.0
	return px / u


## The world point at the centre of a control of `size` (ZERO when degenerate).
func view_center_cell(size: Vector2) -> Vector2:
	var u := unit()
	if u <= 0.0:
		return Vector2.ZERO
	return (size * 0.5 - pan) / u


func set_zoom(z: float) -> void:
	zoom = clampf(z, MIN_ZOOM, MAX_ZOOM)


## Puts world point `center_cell` at the centre of a control of `size` at `z`.
func set_view_center(center_cell: Vector2, z: float, size: Vector2) -> void:
	zoom = clampf(z, MIN_ZOOM, MAX_ZOOM)
	pan = size * 0.5 - center_cell * base_cell_px * zoom


## Zooms toward `screen`, keeping the world point under it fixed.
func zoom_at(screen: Vector2, factor: float) -> void:
	var world := screen_to_world(screen)
	zoom = clampf(zoom * factor, MIN_ZOOM, MAX_ZOOM)
	pan = screen - world * (base_cell_px * zoom)


func pan_to_bounds_center(host_size: Vector2, bounds: Rect2) -> void:
	var center_cell := bounds.position + bounds.size * 0.5
	pan = host_size * 0.5 - center_cell * unit()


## Frames `world_rect` in `host_size`, padded by `margin_cells` on every side: the tighter axis wins, the rect
## ends up centred. A degenerate rect frames a nominal span. False (nothing changed) for a degenerate host.
func frame_rect(host_size: Vector2, world_rect: Rect2, margin_cells: float) -> bool:
	if base_cell_px <= 0.0 or host_size.x <= 0.0 or host_size.y <= 0.0:
		return false
	var span := world_rect.grow(maxf(margin_cells, 0.0)).size
	span = Vector2(maxf(span.x, 1.0), maxf(span.y, 1.0))
	zoom = clampf(minf(host_size.x / (span.x * base_cell_px), host_size.y / (span.y * base_cell_px)),
		MIN_ZOOM, MAX_ZOOM)
	pan_to_bounds_center(host_size, world_rect)
	return true
