class_name ShaderTileGrid
extends RefCounted
## A small tileable chunk of ShaderTileCells (see CLAUDE.md "Shader Tiles" plan) — the game's TileMap
## repeats this chunk across the world, so neighbor lookups wrap (`wrapped_cell`) rather than
## clamp: a shape near one edge must blend seamlessly with the shape near the opposite edge.
## Row-major flat storage; cells default to `Shape.NONE` (empty).

var width: int
var height: int
var _cells: Array[ShaderTileCell] = []


func _init(p_width: int = 8, p_height: int = 8) -> void:
	width = maxi(1, p_width)
	height = maxi(1, p_height)
	_cells.resize(width * height)
	for i in _cells.size():
		_cells[i] = ShaderTileCell.new()


func _index(x: int, y: int) -> int:
	return y * width + x


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and x < width and y >= 0 and y < height


func cell(x: int, y: int) -> ShaderTileCell:
	return _cells[_index(x, y)]


func set_cell(x: int, y: int, c: ShaderTileCell) -> void:
	_cells[_index(x, y)] = c


## Wraps (x, y) into the grid before reading — used for neighbor sampling so a blob shape reads as
## seamless when the chunk repeats edge-to-edge.
func wrapped_cell(x: int, y: int) -> ShaderTileCell:
	var wx := ((x % width) + width) % width
	var wy := ((y % height) + height) % height
	return _cells[_index(wx, wy)]


## GDScript-side parity for the GLSL shader's per-asset tiling gate (see ShaderTileCodegen): wraps
## via `wrapped_cell` when `tiling`, else returns an empty NONE cell for an out-of-range neighbor
## instead of wrapping. Reference/test parity only — the real 3x3 blend runs in the GLSL shader.
func neighbor_cell(x: int, y: int, tiling: bool) -> ShaderTileCell:
	if tiling:
		return wrapped_cell(x, y)
	if in_bounds(x, y):
		return cell(x, y)
	return ShaderTileCell.new()


## Encodes every cell's shape texel (see ShaderTileCell) into a `width`x`height` RGBA8 Image — the
## control texture ShaderTileBaker/ShaderTileExport feed into ShaderTileCodegen's shader as `shape_tex`.
func to_shape_image() -> Image:
	var img := Image.create(width, height, false, Image.FORMAT_RGBA8)
	for y in height:
		for x in width:
			img.set_pixel(x, y, cell(x, y).encode_shape_texel())
	return img


## Same as `to_shape_image` for the paired `color_tex` control texture.
func to_color_image() -> Image:
	var img := Image.create(width, height, false, Image.FORMAT_RGBA8)
	for y in height:
		for x in width:
			img.set_pixel(x, y, cell(x, y).encode_color_texel())
	return img


func to_json() -> Dictionary:
	var items: Array = []
	for c in _cells:
		items.append(c.to_json())
	return {"version": 1, "width": width, "height": height, "cells": items}


static func from_json(d: Dictionary) -> ShaderTileGrid:
	var w := int(d.get("width", 8))
	var h := int(d.get("height", 8))
	var grid := ShaderTileGrid.new(w, h)
	var items: Array = d.get("cells", [])
	for i in mini(items.size(), grid._cells.size()):
		grid._cells[i] = ShaderTileCell.from_json(items[i])
	return grid
