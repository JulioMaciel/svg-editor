class_name ShaderTileAsset
extends RefCounted
## One named, authored Shader Tiles chunk (see CLAUDE.md "Shader Tiles"): a stable int id, display
## name, and its ShaderTileGrid. Mirrors TextureRecipe's shape (id/name + one payload object). Plain
## data + JSON.

var id: int
var name: String
var grid: ShaderTileGrid


func _init(p_id: int = 0, p_name: String = "", p_grid: ShaderTileGrid = null) -> void:
	id = p_id
	name = p_name
	grid = p_grid if p_grid != null else ShaderTileGrid.new()


func to_json() -> Dictionary:
	return {"id": id, "name": name, "grid": grid.to_json()}


static func from_json(d: Dictionary) -> ShaderTileAsset:
	var a := ShaderTileAsset.new(int(d.get("id", 0)), String(d.get("name", "")))
	a.grid = ShaderTileGrid.from_json(d.get("grid", {}))
	return a
