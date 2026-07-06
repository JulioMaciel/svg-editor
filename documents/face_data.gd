class_name FaceData
extends RefCounted
## One filled face: an ordered closed loop of vertex ids, a layer, and a fill color. Plain data
## + JSON (de)serialization. Colors serialize as 8-char rgba hex.
##
## `gradient` (null: none) is a FaceGradient overriding the flat fill — when set, `fill` is kept
## as a resolved-cache color (the gradient's first stop), same convention as BorderStyle-linked
## EdgeData fields, since some code (ghost-copy preview, texture-marker matching) reads `fill`
## directly and would otherwise see a stale/meaningless color.
##
## `palette_color_id` (-1: unlinked) is the entity's own Palette.ColorEntry id this face's fill is
## linked to (see FaceStore.link_palette_color/AssetDocument.set_palette_color) — same resolved-
## cache convention: `fill` is always the linked entry's current color, kept in sync whenever the
## palette entry changes.

var loop: PackedInt32Array
var layer: int
var fill: Color
var gradient: FaceGradient = null
var palette_color_id: int = -1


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
	if palette_color_id != -1:
		d["palette_color_id"] = palette_color_id
	return d


static func from_json(d: Dictionary) -> FaceData:
	var raw: Array = d.get("loop", [])
	var pl := PackedInt32Array()
	for v in raw:
		pl.append(int(v))
	var f := FaceData.new(pl, int(d.get("layer", 0)), Color.html(String(d.get("fill", "ffffffff"))))
	if d.has("gradient"):
		f.gradient = FaceGradient.from_json(d["gradient"])
	f.palette_color_id = int(d.get("palette_color_id", -1))
	return f
