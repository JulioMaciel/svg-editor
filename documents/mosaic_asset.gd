class_name MosaicAsset
extends RefCounted
## One named, authored Mosaic Tiles chunk (see CLAUDE.md "Mosaic Tiles"): a stable int id, display
## name, and its MosaicGrid. Mirrors TextureRecipe's shape (id/name + one payload object). Plain
## data + JSON.

var id: int
var name: String
var grid: MosaicGrid


func _init(p_id: int = 0, p_name: String = "", p_grid: MosaicGrid = null) -> void:
	id = p_id
	name = p_name
	grid = p_grid if p_grid != null else MosaicGrid.new()


func to_json() -> Dictionary:
	return {"id": id, "name": name, "grid": grid.to_json()}


static func from_json(d: Dictionary) -> MosaicAsset:
	var a := MosaicAsset.new(int(d.get("id", 0)), String(d.get("name", "")))
	a.grid = MosaicGrid.from_json(d.get("grid", {}))
	return a
