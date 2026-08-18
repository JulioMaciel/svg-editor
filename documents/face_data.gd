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

enum PaintKind { FLAT, GRADIENT, PATTERN }

var loop: PackedInt32Array
var layer: int
var fill: Color
var gradient: FaceGradient = null
var pattern_recipe: int = -1
var hidden: bool = false  # Layers panel shape-row eye toggle -- editor-only (canvas draw + picking), still exports/bakes
var name: String = ""  # Layers panel shape-row custom name; "" falls back to the auto "Shape N" label
var border_of: int = -1  # -1: not a border. Otherwise the id of the parent face this is a live-linked 1-unit-outward Border for -- see .claude/docs/BORDER_SHAPES.md. Border geometry is derived (TopologyOps.resync_borders), never hand-edited.


## Which of the three mutually-exclusive paint styles this face currently resolves to (see the
## `gradient`/`pattern_recipe` doc comment above) — drives the Paint column's accordion + auto tool
## switch (see PaintApply, main/editor_shell.gd's _sync_paint_target_from_selection).
func paint_kind() -> int:
	if gradient != null:
		return PaintKind.GRADIENT
	if pattern_recipe != -1:
		return PaintKind.PATTERN
	return PaintKind.FLAT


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
	if border_of != -1:
		d["border_of"] = border_of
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
	f.border_of = int(d.get("border_of", -1))
	return f
