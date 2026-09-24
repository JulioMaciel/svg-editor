class_name FaceData
extends RefCounted
## One filled face: an ordered closed loop of vertex ids, a layer, and a fill color. Plain data
## + JSON (de)serialization. Colors serialize as 8-char rgba hex.
##
## Three independent axes now (see CLAUDE.md "Hand-painted texture fill" — texture became an
## overlay, not a third paint-kind alternative, 2026-08-18; STROKES.md added the third axis):
## - TINT — `gradient` (null: none) vs flat `fill`, still mutually exclusive with each other (see
##   FaceStore.set_fill/set_gradient). `fill` is always the one resolved/displayed color even when
##   `gradient` is set (kept as a resolved-cache color, the gradient's first stop), since some code
##   (ghost-copy preview, texture-marker matching) reads `fill` directly.
## - TEXTURE — `pattern_recipe` (-1: unlinked) is a TextureRecipe id, fully independent of tint:
##   linking one no longer clears `gradient`/`fill`, and setting either tint no longer clears it
##   (see FaceStore.set_pattern). Whichever tint is active paints OVER the linked texture (see
##   ui/canvas_view.gd's _draw_face_fill and features/polygon_sdf.gd's bake_color).
## - STROKE — `stroke_width` (0: none) + `stroke_color`/`stroke_align`/`stroke_join`, a real band
##   painted along this face's OWN boundary, independent of tint and texture (setting either never
##   clears it, and it never clears them). Resolved from the boundary ring at draw/bake time by
##   `FaceStroke.resolve` — never derived geometry, unlike the separate live-linked Border face
##   (`border_of` below, see .claude/docs/BORDER_SHAPES.md); the two coexist freely. See
##   .claude/docs/STROKES.md.

enum PaintKind { FLAT, GRADIENT }
enum StrokeAlign { INSIDE, CENTER, OUTSIDE }
enum StrokeJoin { MITER, ROUND, BEVEL }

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
var border_of: int = -1  # -1: not a border. Otherwise the id of the parent face this is a live-linked 1-unit-outward Border for -- see .claude/docs/BORDER_SHAPES.md. Border geometry is derived (TopologyOps.resync_borders) and then nudged by border_offsets below.
var hole_of: int = -1  # -1: not a hole. Otherwise the id of the parent face this face is a cutout inside -- set by SvgToGrid on import (see .claude/docs/SVG_ASSETS.md's "Converting an SVG asset to the grid model") or by TopologyOps.add_hole via the Layers panel's "Add Hole". Unlike border_of, NEVER live-linked/resynced: a Hole is seeded once from its parent's shape and is from then on an ordinary, freely-editable face (see .claude/docs/HOLES.md). Lets CanvasView cut a visible hole through the parent's own fill (SvgFlatten.bridged_polygon, TopologyOps.cutting_holes_by_parent) instead of drawing two flatly-stacked faces where the top one's transparency is an invisible no-op over plain alpha blending -- AND lets StrokeBoundarySampler skip the hole's own polygon and pass its ring through as a real cutout in the exported SDF. Only takes effect while the hole's OWN fill stays fully transparent -- recolor it and it reverts to an ordinary separately-drawn overlapping face.
var layer_border: bool = false  # this face is the PRIMARY of its own layer's generated Layer Border -- a compound silhouette (the layer family's visible art grown by `width` px, sent behind it), one extra outline per disconnected piece linked via `part_of` below. See .claude/docs/LAYER_BORDERS.md. Generated ONCE, never live-linked: an ordinary, freely-editable shape whose only special behavior is its Layers-panel row menu ("Update Border"/"Border Color…"/"Border Width…"), which regenerates/recolors it from LayerData.border_width_px/border_color. Cleared whenever the face lands on a different layer -- it no longer outlines anything there.
var part_of: int = -1  # -1: not a part. Otherwise the id of the PRIMARY face of the compound shape this face is an extra outline of -- one shape (one Layers-panel row, selected/hidden/moved/deleted/duplicated together) made of several closed outlines, since a face is always a single loop. Parts never chain (a primary always has part_of == -1), and unlike a Hole a part is an ordinary DRAWN face with its own fill. See .claude/docs/COMPOUND_SHAPES.md.
var border_offsets: Dictionary[int, Vector2] = {}  # border-only: this face's vertex id -> the hand-authored delta added on top of its derived position, so a tweaked Border still tracks its parent. Recorded by resync_borders itself, cleared by TopologyOps.reset_border_edits.
var border_derived: Dictionary[int, Vector2] = {}  # border-only, TRANSIENT (never persisted): the pre-offset position resync_borders derived last tick, the reference the next tick diffs the live position against to tell a hand edit apart from its own write. Empty = reseed without recording.
var border_width: float = 1.0  # border-only: how far (grid cells) resync_borders offsets this Border outward from its parent. 1.0 for every Border ever added -- only a whole-document scale (Fit Canvas, TopologyOps._scale_document_extras) changes it, so a shrunk asset keeps its Borders in proportion instead of a fixed 1-cell rim that outgrows the art. Serialized only when it differs from 1.0: no FORMAT_VERSION bump, an absent key IS the old behavior and every existing asset stays byte-identical. See .claude/docs/BORDER_SHAPES.md.
var tint_target: bool = false  # Atlas Export: this face's fill is replaced per color-variant bake (e.g. creature skin) -- see .claude/docs/CREATURE_COLOR_VARIANTS.md. Only honored when flat-fill (gradient == null and pattern_recipe == -1); silently ignored otherwise.
var stroke_width: float = 0.0  # 0: no stroke. Grid cells, arbitrary float -- unlike a Border's offset, which only a whole-document scale changes (border_width). See .claude/docs/STROKES.md.
var stroke_color: Color = Color.BLACK
var stroke_align: int = StrokeAlign.CENTER
var stroke_join: int = StrokeJoin.MITER

## Shape Component/Instance (see .claude/docs/COMPONENTS.md's "Shape Components" section) --
## same idea as LayerData's component_master/instance_of, scoped to exactly one face instead of
## a whole layer/sub-layer tree, and restricted to same-layer instancing only. No face/layer map
## needed (the instance IS the mapped target), and no override dict for fill (one face, so two
## scalar fields do it) -- both simplifications only possible because the scope is one face, not
## a tree of many.
var component_master: bool = false  # explicit marker: this shape is a reusable component
var instance_of: int = -1  # the master face id this face is a live instance of, or -1
var instance_offset: Vector2 = Vector2.ZERO  # an ABSOLUTE anchor (this instance's own target
	# top-left-bbox-corner position), NOT a delta from the master's current position -- see
	# LayerData.instance_offset's own doc comment for the full reasoning (same idiom here, scoped
	# to one face). Float so a fractional/decimal-grid drag on the instance lands precisely.
var instance_flip_h: bool = false
var instance_unlocked: bool = false  # false = readonly (position/flip only), same as LayerData's
var instance_vertex_map: Dictionary[int, int] = {}  # master vertex id -> this face's vertex id
var instance_edge_map: Dictionary[int, int] = {}  # master edge id -> this face's edge id
var instance_fill_override: bool = false  # unlocked override, flat-fill masters only
var instance_fill_override_color: Color = Color.WHITE
var instance_vertex_color_overrides: Dictionary[int, Color] = {}  # master vertex id -> color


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


## Whether this face paints a real stroke band along its own boundary, independent of tint/
## texture. Alpha-gated as well as width-gated so a fully transparent stroke costs no Clipper
## work at all (FaceStroke.resolve, CanvasView, StrokeBoundarySampler all gate on this).
func has_stroke() -> bool:
	return stroke_width > 0.0 and stroke_color.a > 0.0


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
		if not border_offsets.is_empty():
			var bo: Dictionary = {}
			for key in border_offsets:
				var off: Vector2 = border_offsets[key]
				bo[str(key)] = [off.x, off.y]
			d["border_offsets"] = bo
		if border_width != 1.0:
			d["border_width"] = border_width
	if hole_of != -1:
		d["hole_of"] = hole_of
	if layer_border:
		d["layer_border"] = true
	if part_of != -1:
		d["part_of"] = part_of
	if tint_target:
		d["tint_target"] = true
	if stroke_width > 0.0:
		d["stroke_width"] = stroke_width
		d["stroke_color"] = stroke_color.to_html(true)
		if stroke_align != StrokeAlign.CENTER:
			d["stroke_align"] = stroke_align
		if stroke_join != StrokeJoin.MITER:
			d["stroke_join"] = stroke_join
	if component_master:
		d["component_master"] = true
	if instance_of != -1:
		d["instance_of"] = instance_of
		d["instance_offset"] = [instance_offset.x, instance_offset.y]
		d["instance_flip_h"] = instance_flip_h
		d["instance_unlocked"] = instance_unlocked
		var vm: Dictionary = {}
		for key in instance_vertex_map:
			vm[str(key)] = int(instance_vertex_map[key])
		d["instance_vertex_map"] = vm
		var em: Dictionary = {}
		for key in instance_edge_map:
			em[str(key)] = int(instance_edge_map[key])
		d["instance_edge_map"] = em
		if instance_fill_override:
			d["instance_fill_override"] = true
			d["instance_fill_override_color"] = instance_fill_override_color.to_html(true)
		if not instance_vertex_color_overrides.is_empty():
			var vo: Dictionary = {}
			for vid in instance_vertex_color_overrides:
				vo[str(vid)] = (instance_vertex_color_overrides[vid] as Color).to_html(true)
			d["instance_vertex_color_overrides"] = vo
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
	var bo: Dictionary = d.get("border_offsets", {})
	for key in bo:
		var pair: Array = bo[key]
		f.border_offsets[int(key)] = Vector2(float(pair[0]), float(pair[1]))
	f.border_width = float(d.get("border_width", 1.0))
	f.hole_of = int(d.get("hole_of", -1))
	f.layer_border = bool(d.get("layer_border", false))
	f.part_of = int(d.get("part_of", -1))
	f.tint_target = bool(d.get("tint_target", false))
	f.stroke_width = float(d.get("stroke_width", 0.0))
	if d.has("stroke_color"):
		f.stroke_color = Color.html(String(d["stroke_color"]))
	f.stroke_align = int(d.get("stroke_align", StrokeAlign.CENTER))
	f.stroke_join = int(d.get("stroke_join", StrokeJoin.MITER))
	f.component_master = bool(d.get("component_master", false))
	f.instance_of = int(d.get("instance_of", -1))
	if d.has("instance_offset"):
		var off: Array = d["instance_offset"]
		f.instance_offset = Vector2(float(off[0]), float(off[1]))
	f.instance_flip_h = bool(d.get("instance_flip_h", false))
	f.instance_unlocked = bool(d.get("instance_unlocked", false))
	var vm: Dictionary = d.get("instance_vertex_map", {})
	for key in vm:
		f.instance_vertex_map[int(key)] = int(vm[key])
	var em: Dictionary = d.get("instance_edge_map", {})
	for key in em:
		f.instance_edge_map[int(key)] = int(em[key])
	f.instance_fill_override = bool(d.get("instance_fill_override", false))
	if d.has("instance_fill_override_color"):
		f.instance_fill_override_color = Color.html(String(d["instance_fill_override_color"]))
	var vo: Dictionary = d.get("instance_vertex_color_overrides", {})
	for key in vo:
		f.instance_vertex_color_overrides[int(key)] = Color.html(String(vo[key]))
	return f
