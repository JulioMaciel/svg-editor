class_name ShaderTileExport
extends RefCounted
## Writes the game-side Shader Tiles contract to `dir` (see CLAUDE.md "Shader Tiles" plan): one
## shared `shader_tile.gdshader` (ShaderTileCodegen.tile_shader) plus one shape/color control-texture
## PNG pair per authored ShaderTileAsset, plus `shader_tile_registry.json` — the schema doc the game's own
## runtime-mutation code must stay byte-compatible with (channel meanings, quantization,
## MAX_RADIUS_CELLS, per-asset filenames/dims). Mirrors TextureExport's shader+registry pairing;
## pure string/image building lives in ShaderTileCodegen/ShaderTileGrid, this is the only file-IO
## part.

const SHADER_FILENAME := "shader_tile.gdshader"
const REGISTRY_FILENAME := "shader_tile_registry.json"


static func write(shader_tile_library: ShaderTileLibrary, texture_library: TextureLibrary, dir: String) -> Error:
	if not dir.is_empty() and not DirAccess.dir_exists_absolute(dir):
		var mk_err := DirAccess.make_dir_recursive_absolute(dir)
		if mk_err != OK:
			return mk_err
	var shader_err := _write_text(dir.path_join(SHADER_FILENAME), ShaderTileCodegen.tile_shader(texture_library))
	if shader_err != OK:
		return shader_err
	var assets_json: Array = []
	for asset in shader_tile_library.assets():
		var slug := _slug(asset.name)
		var shape_file := "%d_%s_shape.png" % [asset.id, slug]
		var color_file := "%d_%s_color.png" % [asset.id, slug]
		var shape_err := asset.grid.to_shape_image().save_png(dir.path_join(shape_file))
		if shape_err != OK:
			return shape_err
		var color_err := asset.grid.to_color_image().save_png(dir.path_join(color_file))
		if color_err != OK:
			return color_err
		assets_json.append({
			"id": asset.id,
			"name": asset.name,
			"width": asset.grid.width,
			"height": asset.grid.height,
			"tiling": asset.tiling,
			"shape_texture": shape_file,
			"color_texture": color_file,
		})
	return _write_text(dir.path_join(REGISTRY_FILENAME), JSON.stringify(_registry_json(assets_json), "\t"))


static func _registry_json(assets_json: Array) -> Dictionary:
	return {
		"version": 1,
		"shader": SHADER_FILENAME,
		"assets": assets_json,
		# Byte-for-byte contract ShaderTileCell.encode_shape_texel/encode_color_texel implement — a
		# runtime write into shape_tex/color_tex must follow this exactly to stay in sync with what
		# shader_tile.gdshader decodes.
		"encoding": {
			"max_radius_cells": ShaderTileCell.MAX_RADIUS_CELLS,
			"tiling": "per-asset uniform bool on shader_tile.gdshader's ShaderMaterial; also mirrored in each asset's own registry entry above as the authoritative value for that asset. When false, an out-of-range 3x3 neighbor decodes as empty (shape_id=0) instead of wrapping.",
			"shape_texel": {
				"r": "shape_id / 255.0 (0=none, 1=square, 2=rect, 3=circle)",
				"g": "size_x, 0..1 (radius_x = size_x * max_radius_cells, in grid cells)",
				"b": "size_y, 0..1 (radius_y = size_y * max_radius_cells, in grid cells)",
				"a": "rotation, 0..1 turns",
			},
			"color_texel": {
				"r,g,b": "flat color RGB, used when a < 0.5",
				"a": "mode flag: < 0.5 flat color in r/g/b; >= 1.0 recipe mode, recipe id = round(r * 255.0)",
			},
		},
	}


static func _slug(name: String) -> String:
	var s := name.to_lower().strip_edges()
	var out := ""
	for c in s:
		out += c if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") else "_"
	return out if not out.is_empty() else "untitled"


static func _write_text(path: String, text: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	return OK
