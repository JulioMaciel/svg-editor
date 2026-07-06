class_name Palette
extends RefCounted
## An entity's own named paint definitions — colors a face's fill can link to (see
## FaceData.palette_color_id/FaceStore.link_palette_color), so editing one entry updates every
## canvas/variant using it, plus a curated shortlist of which of the game-wide TextureLibrary/
## BorderStyleLibrary entries this entity actually uses (a display filter over those existing
## libraries, not a new one — see CLAUDE.md "Multi-canvas assets + variant outputs"). Lives on
## AssetDocument (per-entity, shared across every DocumentCanvas), not its own IO file — mirrors
## BorderStyleLibrary's id-keyed-collection idiom, scoped down to one document instead of game-wide.

class ColorEntry extends RefCounted:
	var id: int = 0
	var name: String = ""
	var color: Color = Color.WHITE


	func to_json() -> Dictionary:
		return {"id": id, "name": name, "color": color.to_html(true)}


	func from_json(d: Dictionary) -> void:
		id = int(d.get("id", 0))
		name = String(d.get("name", ""))
		color = Color.html(String(d.get("color", "ffffffff")))


var colors: Array[ColorEntry] = []
var next_color_id: int = 0
var texture_recipe_ids: Array[int] = []  # curated shortlist into the game-wide TextureLibrary
var border_style_ids: Array[int] = []    # curated shortlist into the game-wide BorderStyleLibrary


func add_color(color_name: String, color: Color) -> ColorEntry:
	var e := ColorEntry.new()
	e.id = next_color_id
	next_color_id += 1
	e.name = color_name if not color_name.is_empty() else "Color %d" % (e.id + 1)
	e.color = color
	colors.append(e)
	return e


func remove_color(id: int) -> void:
	for i in colors.size():
		if colors[i].id == id:
			colors.remove_at(i)
			return


func get_color(id: int) -> ColorEntry:
	for e in colors:
		if e.id == id:
			return e
	return null


func has_color(id: int) -> bool:
	return get_color(id) != null


func rename_color(id: int, new_name: String) -> void:
	var e := get_color(id)
	if e != null:
		e.name = new_name


## Updates the entry's own color value only — re-resolving any linked faces is AssetDocument's job
## (it's the one that can see every canvas), see AssetDocument.set_palette_color.
func set_color(id: int, color: Color) -> void:
	var e := get_color(id)
	if e != null:
		e.color = color


func to_json() -> Dictionary:
	var colors_json: Array = []
	for e in colors:
		colors_json.append(e.to_json())
	return {
		"colors": colors_json,
		"next_color_id": next_color_id,
		"texture_recipe_ids": texture_recipe_ids,
		"border_style_ids": border_style_ids,
	}


func from_json(d: Dictionary) -> void:
	var loaded: Array[ColorEntry] = []
	for ed: Dictionary in d.get("colors", []):
		var e := ColorEntry.new()
		e.from_json(ed)
		loaded.append(e)
	colors = loaded
	next_color_id = int(d.get("next_color_id", 0))
	var tex_ids: Array[int] = []
	for v in d.get("texture_recipe_ids", []):
		tex_ids.append(int(v))
	texture_recipe_ids = tex_ids
	var border_ids: Array[int] = []
	for v in d.get("border_style_ids", []):
		border_ids.append(int(v))
	border_style_ids = border_ids
