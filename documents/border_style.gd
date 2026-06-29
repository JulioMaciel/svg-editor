class_name BorderStyle
extends RefCounted
## One named border style: a stable int id, display name, stroke color, and width (px). Edges
## reference a style by id (EdgeData.style) so editing a style here updates every edge that uses
## it; an edge's own stroke/width stay as the resolved cache for rendering/export. Plain data +
## JSON. Struct left extensible for future dash/cap/hand-drawn-line params (see TODO.md
## "Handmade-like lines").

var id: int
var name: String
var color: Color
var width: int


func _init(p_id: int = 0, p_name: String = "", p_color: Color = Color.WHITE, p_width: int = 2) -> void:
	id = p_id
	name = p_name
	color = p_color
	width = p_width


func to_json() -> Dictionary:
	return {"id": id, "name": name, "color": color.to_html(true), "width": width}


static func from_json(d: Dictionary) -> BorderStyle:
	return BorderStyle.new(
		int(d.get("id", 0)),
		String(d.get("name", "")),
		Color.html(String(d.get("color", "ffffffff"))),
		int(d.get("width", 2)))
