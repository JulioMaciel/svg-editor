class_name FaceData
extends RefCounted
## One filled face: an ordered closed loop of vertex ids, a layer, and a fill color. Plain data
## + JSON (de)serialization. Colors serialize as 8-char rgba hex.
##
## `gradient` (null: none) is a FaceGradient overriding the flat fill — when set, `fill` is kept
## as a resolved-cache color (the gradient's first stop), same convention as BorderStyle-linked
## EdgeData fields, since some code (ghost-copy preview, texture-marker matching) reads `fill`
## directly and would otherwise see a stale/meaningless color.

var loop: PackedInt32Array
var layer: int
var fill: Color
var gradient: FaceGradient = null


func _init(p_loop: PackedInt32Array = PackedInt32Array(), p_layer: int = 0, p_fill: Color = Color.WHITE) -> void:
	loop = p_loop
	layer = p_layer
	fill = p_fill


func has_vertex(v: int) -> bool:
	return loop.has(v)


func to_json() -> Dictionary:
	var arr: Array = []
	for v in loop:
		arr.append(v)
	var d := {"loop": arr, "layer": layer, "fill": fill.to_html(true)}
	if gradient != null:
		d["gradient"] = gradient.to_json()
	return d


static func from_json(d: Dictionary) -> FaceData:
	var raw: Array = d.get("loop", [])
	var pl := PackedInt32Array()
	for v in raw:
		pl.append(int(v))
	var f := FaceData.new(pl, int(d.get("layer", 0)), Color.html(String(d.get("fill", "ffffffff"))))
	if d.has("gradient"):
		f.gradient = FaceGradient.from_json(d["gradient"])
	return f
