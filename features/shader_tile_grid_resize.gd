class_name ShaderTileGridResize
extends RefCounted
## Grid-size change op for Shader Tiles (see CLAUDE.md "Shader Tiles" / `.claude/docs/SHADER_TILES.md")
## — mirrors CanvasResize's neighbors()/apply() shape for the Draw canvas, applied to a
## ShaderTileGrid instead. A separate preset list from CanvasResize.SIZES on purpose: this is a
## different value domain (shape-grid cells, not vertex-canvas cells) — keeps the original 8x8
## reachable for small background chunks, caps at 128 since v1 has no bulk/flood-fill paint tools yet
## (256 is an easy future bump once those exist).

const SIZES: PackedInt32Array = [8, 16, 32, 64, 128]


## The size(s) selectable from `current` — its immediate neighbor(s) in SIZES (one at each end, both
## in the middle). Falls back to the full SIZES list if `current` isn't one of them.
static func neighbors(current: int) -> Array[int]:
	var idx := SIZES.find(current)
	if idx == -1:
		var all: Array[int] = []
		for s in SIZES:
			all.append(s)
		return all
	var out: Array[int] = []
	if idx > 0:
		out.append(SIZES[idx - 1])
	if idx < SIZES.size() - 1:
		out.append(SIZES[idx + 1])
	return out


## Crop/pad `grid` to `new_width`x`new_height`, top-left anchored — existing cells keep their
## position, grown cells default to NONE, shrunk-away cells are dropped. Returns a new grid (cells
## cloned via to_json/from_json, not aliased) rather than mutating in place, mirroring how
## ShaderTileWorkspace already reassigns `asset.grid` wholesale on undo/redo. No-op (returns the same
## instance) when dims are unchanged.
static func apply(grid: ShaderTileGrid, new_width: int, new_height: int) -> ShaderTileGrid:
	if new_width == grid.width and new_height == grid.height:
		return grid
	var out := ShaderTileGrid.new(new_width, new_height)
	for y in mini(grid.height, new_height):
		for x in mini(grid.width, new_width):
			out.set_cell(x, y, ShaderTileCell.from_json(grid.cell(x, y).to_json()))
	return out
