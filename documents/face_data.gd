class_name FaceData
extends RefCounted
## One filled face: an ordered closed loop of vertex ids, a layer, and a fill color. Plain data
## + JSON (de)serialization. Colors serialize as 8-char rgba hex.
##
## Two independent axes now (see CLAUDE.md "Hand-painted texture fill" — texture became an
## overlay, not a third paint-kind alternative, 2026-08-18):
## - TINT — `gradient` (null: none) vs flat `fill`, still mutually exclusive with each other (see
##   FaceStore.set_fill/set_gradient). `fill` is always the one resolved/displayed color even when
##   `gradient` is set (kept as a resolved-cache color, the gradient's first stop), since some code
##   (ghost-copy preview, texture-marker matching) reads `fill` directly.
## - TEXTURE — `pattern_recipe` (-1: unlinked) is a TextureRecipe id, fully independent of tint:
##   linking one no longer clears `gradient`/`fill`, and setting either tint no longer clears it
##   (see FaceStore.set_pattern). Whichever tint is active paints OVER the linked texture (see
##   ui/canvas_view.gd's _draw_face_fill and features/polygon_sdf.gd's bake_color).

enum PaintKind { FLAT, GRADIENT }

var loop: PackedInt32Array
var layer: int
var fill: Color
var gradient: FaceGradient = null
var pattern_recipe: int = -1
var hidden: bool = false  # Layers panel shape-row eye toggle -- editor-only (canvas draw + picking), still exports/bakes
var name: String = ""  # Layers panel shape-row custom name; "" falls back to the auto "Shape N" label
var side: String = ""  # horizontal axis: "", "left", "center", "right" -- explicit Layers-panel
	# side tag (context menu), shown as an icon instead of hand-typed name text. Manual only --
	# no shape-level auto-opposite duplication exists (unlike LayerData.side), just plain
	# carry-over in commit_duplicate_scaled/duplicate_layer.
var side_v: String = ""  # vertical axis: "", "top", "center", "bottom" -- same idiom as `side`,
	# independent field, manual only (see `side` above).
var side_r: String = ""  # radial axis: "", "inner", "outer" -- same idiom as `side`, no "center",
	# manual only (see `side` above).
var use_parent_name: bool = false  # opts this shape into TopologyOps.shape_uses_parent_name's
	# pattern -- its display name becomes "<owning layer's name> <side-tag suffix>" instead of
	# `name`/the "Shape N" fallback. Only takes effect while at least one side tag above is set
	# (see shape_uses_parent_name); also forced on regardless of this flag when the owning
	# LayerData.force_children_names is set.
var border_of: int = -1  # -1: not a border. Otherwise the id of the parent face this is a live-linked 1-unit-outward Border for -- see .claude/docs/BORDER_SHAPES.md. Border geometry is derived (TopologyOps.resync_borders), never hand-edited.
var tint_target: bool = false  # Atlas Export: this face's fill is replaced per color-variant bake (e.g. creature skin) -- see .claude/docs/CREATURE_COLOR_VARIANTS.md. Only honored when flat-fill (gradient == null and pattern_recipe == -1); silently ignored otherwise.


## Which of the two mutually-exclusive TINT styles this face currently resolves to (texture is a
## separate, independent axis — see has_texture()) — drives the Gradient tool auto-activate on
## selection (main/editor_shell.gd's _on_selection_changed).
func tint_kind() -> int:
	if gradient != null:
		return PaintKind.GRADIENT
	return PaintKind.FLAT


## Whether a hand-painted texture recipe is linked, independent of tint.
func has_texture() -> bool:
	return pattern_recipe != -1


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
	if not side.is_empty():
		d["side"] = side
	if not side_v.is_empty():
		d["side_v"] = side_v
	if not side_r.is_empty():
		d["side_r"] = side_r
	if use_parent_name:
		d["use_parent_name"] = true
	if border_of != -1:
		d["border_of"] = border_of
	if tint_target:
		d["tint_target"] = true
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
	f.side = String(d.get("side", ""))
	f.side_v = String(d.get("side_v", ""))
	f.side_r = String(d.get("side_r", ""))
	f.use_parent_name = bool(d.get("use_parent_name", false))
	f.border_of = int(d.get("border_of", -1))
	f.tint_target = bool(d.get("tint_target", false))
	return f
