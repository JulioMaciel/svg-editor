class_name EdgeData
extends RefCounted
## One straight edge (continuous line segment) between two vertex ids, with stroke styling and a
## layer assignment. Plain data + JSON (de)serialization. Colors serialize as 8-char rgba hex.

var a: int
var b: int
var layer: int
var stroke: Color
var width: int


func _init(p_a: int = 0, p_b: int = 0, p_layer: int = 0, p_stroke: Color = Color.WHITE, p_width: int = 1) -> void:
	a = p_a
	b = p_b
	layer = p_layer
	stroke = p_stroke
	width = p_width


func has_vertex(v: int) -> bool:
	return a == v or b == v


func to_json() -> Dictionary:
	return {"a": a, "b": b, "layer": layer, "stroke": stroke.to_html(true), "width": width}


static func from_json(d: Dictionary) -> EdgeData:
	return EdgeData.new(
		int(d.get("a", 0)),
		int(d.get("b", 0)),
		int(d.get("layer", 0)),
		Color.html(String(d.get("stroke", "ffffffff"))),
		int(d.get("width", 1)))
