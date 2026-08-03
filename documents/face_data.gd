class_name FaceData
extends RefCounted
## One filled face: an ordered closed loop of vertex ids, a layer, and a fill color. Plain data
## + JSON (de)serialization. Colors serialize as 8-char rgba hex.
##
## `fill` is always the one resolved/displayed color. At most one of `gradient` / `pattern_recipe`
## overrides how it actually paints, mutually exclusive (see FaceStore.set_fill/set_gradient/
## set_pattern):
## - `gradient` (null: none) is a FaceGradient — when set, `fill` is kept as a resolved-cache color
##   (the gradient's first stop), since some code (ghost-copy preview, texture-marker matching)
##   reads `fill` directly and would otherwise see a stale/meaningless color.
## - `pattern_recipe` (-1: unlinked) is a TextureRecipe id — the hand-painted texture fill: an
##   explicit link (mirrors EdgeData.style's id-link shape) to a node-graph pattern, tinted by
##   `fill` at bake time (see CLAUDE.md "Texturized colors" / "Hand-painted texture fill"). Takes
##   priority over the implicit marker-color match Texturized-colors otherwise resolves through —
##   an explicit choice must never be silently reinterpreted by an unrelated color coincidence.

var loop: PackedInt32Array
var layer: int
var fill: Color
var gradient: FaceGradient = null
var pattern_recipe: int = -1
var hidden: bool = false  # Layers panel shape-row eye toggle -- editor-only (canvas draw + picking), still exports/bakes
var name: String = ""  # Layers panel shape-row custom name; "" falls back to the auto "Shape N" label
var group_id: int = -1  # Layers panel Group this face belongs to, or -1 (ungrouped) -- see GroupStore; boundary edges are NOT stamped, the face's own id is the sole membership marker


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
	if pattern_recipe != -1:
		d["pattern_recipe"] = pattern_recipe
	if hidden:
		d["hidden"] = true
	if not name.is_empty():
		d["name"] = name
	if group_id != -1:
		d["group_id"] = group_id
	return d


static func from_json(d: Dictionary) -> FaceData:
	var raw: Array = d.get("loop", [])
	var pl := PackedInt32Array()
	for v in raw:
		pl.append(int(v))
	var f := FaceData.new(pl, int(d.get("layer", 0)), Color.html(String(d.get("fill", "ffffffff"))))
	if d.has("gradient"):
		f.gradient = FaceGradient.from_json(d["gradient"])
	f.pattern_recipe = int(d.get("pattern_recipe", -1))
	f.hidden = bool(d.get("hidden", false))
	f.name = String(d.get("name", ""))
	f.group_id = int(d.get("group_id", -1))
	return f
