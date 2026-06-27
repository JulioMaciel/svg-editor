class_name TextureRecipe
extends RefCounted
## One texture recipe: a stable int id, display name, the marker fill-color that triggers it in
## the shared game shader (see CLAUDE.md "Texturized colors"), a tiling scale (source pixels per
## pattern repeat), and the node graph defining its look. Plain data + JSON; ShaderCodegen turns
## `graph` into GLSL.

var id: int
var name: String
var marker_color: Color
var tiling: float = 32.0
var graph := TextureGraph.new()


func _init(p_id: int = 0, p_name: String = "", p_marker_color: Color = Color.WHITE, p_tiling: float = 32.0) -> void:
	id = p_id
	name = p_name
	marker_color = p_marker_color
	tiling = p_tiling


func to_json() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"marker_color": marker_color.to_html(true),
		"tiling": tiling,
		"graph": graph.to_json(),
	}


static func from_json(d: Dictionary) -> TextureRecipe:
	var r := TextureRecipe.new(
		int(d.get("id", 0)),
		String(d.get("name", "")),
		Color.html(String(d.get("marker_color", "ffffffff"))),
		float(d.get("tiling", 32.0)))
	r.graph.from_json(d.get("graph", {}))
	return r
