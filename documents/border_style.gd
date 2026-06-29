class_name BorderStyle
extends RefCounted
## One named border style: a stable int id, display name, stroke color, width (px), and an optional
## hand-drawn "sketchy" look (roughness/bowing/passes — see SketchStroke). Edges reference a style
## by id (EdgeData.style) so editing a style here updates every edge that uses it; an edge's own
## stroke/width/roughness/bowing/sketch_passes stay as the resolved cache for rendering/export.
## Plain data + JSON.

var id: int
var name: String
var color: Color
var width: int
var roughness: float = 0.0  # 0 = solid line; >0 = hand-drawn jitter amount, in grid cells
var bowing: float = 0.0  # perpendicular bend across the whole edge, in grid cells
var sketch_passes: int = 1  # >1 redraws the stroke with a diverging seed for a doubled sketchy look


func _init(p_id: int = 0, p_name: String = "", p_color: Color = Color.WHITE, p_width: int = 2,
		p_roughness: float = 0.0, p_bowing: float = 0.0, p_sketch_passes: int = 1) -> void:
	id = p_id
	name = p_name
	color = p_color
	width = p_width
	roughness = p_roughness
	bowing = p_bowing
	sketch_passes = p_sketch_passes


func is_sketchy() -> bool:
	return roughness > 0.0 or bowing > 0.0


func to_json() -> Dictionary:
	var d := {"id": id, "name": name, "color": color.to_html(true), "width": width}
	if roughness != 0.0:
		d["roughness"] = roughness
	if bowing != 0.0:
		d["bowing"] = bowing
	if sketch_passes != 1:
		d["sketch_passes"] = sketch_passes
	return d


static func from_json(d: Dictionary) -> BorderStyle:
	return BorderStyle.new(
		int(d.get("id", 0)),
		String(d.get("name", "")),
		Color.html(String(d.get("color", "ffffffff"))),
		int(d.get("width", 2)),
		float(d.get("roughness", 0.0)),
		float(d.get("bowing", 0.0)),
		int(d.get("sketch_passes", 1)))
