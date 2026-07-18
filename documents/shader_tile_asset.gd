class_name ShaderTileAsset
extends RefCounted
## One named, authored Shader Tiles asset (see CLAUDE.md "Shader Tiles"): a stable int id, display
## name, its ShaderTileGrid, and whether cross-edge blending wraps (`tiling`, for a repeating
## background chunk) or not (a standalone creature/object asset, whose content shouldn't bleed into
## itself at the grid edges). Mirrors TextureRecipe's shape (id/name + one payload object). Plain
## data + JSON.

var id: int
var name: String
var grid: ShaderTileGrid
var tiling: bool


func _init(p_id: int = 0, p_name: String = "", p_grid: ShaderTileGrid = null, p_tiling: bool = false) -> void:
	id = p_id
	name = p_name
	grid = p_grid if p_grid != null else ShaderTileGrid.new()
	tiling = p_tiling


func to_json() -> Dictionary:
	return {"id": id, "name": name, "grid": grid.to_json(), "tiling": tiling}


static func from_json(d: Dictionary) -> ShaderTileAsset:
	var a := ShaderTileAsset.new(int(d.get("id", 0)), String(d.get("name", "")))
	a.grid = ShaderTileGrid.from_json(d.get("grid", {}))
	a.tiling = bool(d.get("tiling", true))  # missing key: a pre-tiling-flag file was always wrapping
	return a
