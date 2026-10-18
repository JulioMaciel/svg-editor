class_name FaceData
extends RefCounted
## One filled face: an ordered closed loop of vertex ids, a layer, and a fill color. Plain data
## + JSON (de)serialization. Colors serialize as 8-char rgba hex.
##
## Three independent axes now (see CLAUDE.md "Hand-painted texture fill" — texture became an
## overlay, not a third paint-kind alternative, 2026-08-18; SHAPE_OUTLINES.md added the third axis):
## - TINT — `gradient` (null: none) vs flat `fill`, still mutually exclusive with each other (see
##   FaceStore.set_fill/set_gradient). `fill` is always the one resolved/displayed color even when
##   `gradient` is set (kept as a resolved-cache color, the gradient's first stop), since some code
##   (ghost-copy preview, texture-marker matching) reads `fill` directly.
## - TEXTURE — `pattern_recipe` (-1: unlinked) is a TextureRecipe id, fully independent of tint:
##   linking one no longer clears `gradient`/`fill`, and setting either tint no longer clears it
##   (see FaceStore.set_pattern). Whichever tint is active paints OVER the linked texture (see
##   ui/canvas_view.gd's CanvasFacePainter.fill and features/polygon_sdf.gd's bake_color).
## - OUTLINE — `outline_width` (0: none) + `outline_color`/`outline_align`/`outline_join`, a real band
##   painted along this face's OWN boundary, independent of tint and texture (setting either never
##   clears it, and it never clears them). Resolved from the boundary ring at draw/bake time by
##   `FaceOutline.resolve` — never derived geometry. See .claude/docs/SHAPE_OUTLINES.md.

enum PaintKind { FLAT, GRADIENT }
enum OutlineAlign { INSIDE, CENTER, OUTSIDE }
enum OutlineJoin { MITER, ROUND, BEVEL }

var loop: PackedInt32Array  # the OUTER ring
## Hole rings (vertex-id loops), each a real cutout through this one shape -- see .claude/docs/HOLES.md. A ring's ROLE
## comes from its slot, never from its winding. Written only through FaceStore.set_loop / set_holes / set_ring (they keep
## the vertex index). Walk `rings()` whenever an answer depends on every boundary.
var holes: Array[PackedInt32Array] = []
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
var use_parent_name: bool = false  # opts this shape into ShapeNaming.shape_uses_parent_name's
	# pattern -- its display name becomes "<owning layer's name> <side-tag suffix>" instead of
	# `name`/the "Shape N" fallback. Only takes effect while at least one side tag above is set
	# (see shape_uses_parent_name); also forced on regardless of this flag when the owning
	# LayerData.force_children_names is set.

var layer_outline: bool = false  # this face is the PRIMARY of its own layer's generated Layer Outline -- a compound silhouette (the layer family's visible art grown by `width` px, sent behind it), one extra outline per disconnected piece linked via `part_of` below. See .claude/docs/LAYER_OUTLINES.md. Generated ONCE, never live-linked: an ordinary, freely-editable shape whose only special behavior is its Layers-panel row menu ("Update Outline"/"Outline Color…"/"Outline Width…"), which regenerates/recolors it from the layer's LayerData.outline recipe. Cleared whenever the face lands on a different layer -- it no longer outlines anything there.
var layer_outline_ring: int = 0  # a Layer Outline PRIMARY only (a part reads it through its primary -- LayerOutline.ring_of): which ring of the layer's OutlineRecipe this shape is. 0 = the rim next to the art, k = the k-th ring wrapped around the one before. Sparse in JSON.
var layer_outline_excluded: bool = false  # the user excluded this SHAPE from its layer's Layer Outline: the rim does not wrap it (OutlineContent.is_content_face). Set on a compound's primary -- its parts inherit it at read time (OutlineContent.is_excluded). Takes effect on the next Update/Apply (the outline is generated, never live). Sparse in JSON. See .claude/docs/LAYER_OUTLINES.md.
var part_of: int = -1  # -1: not a part. Otherwise the id of the PRIMARY face of the compound shape this face is an extra outline of -- one shape (one Layers-panel row, selected/hidden/moved/deleted/duplicated together) made of several closed outlines, since a face is always a single loop -- which is how a Split and the pre-hole files represent one shape of several touching pieces (a hole is a ring in `holes` now, not a piece). Parts never chain (a primary always has part_of == -1); a part is an ordinary DRAWN face with its own fill. See .claude/docs/COMPOUND_SHAPES.md.

var tint_target: bool = false  # Atlas Export: this face's fill is replaced per color-variant bake (e.g. creature skin) -- see .claude/docs/CREATURE_COLOR_VARIANTS.md. Only honored when flat-fill (gradient == null and pattern_recipe == -1); silently ignored otherwise.
var outline_width: float = 0.0  # 0: no outline. Grid cells, arbitrary float. See .claude/docs/SHAPE_OUTLINES.md.
var outline_color: Color = Color.BLACK
var outline_align: int = OutlineAlign.CENTER
var outline_join: int = OutlineJoin.MITER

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
## separate, independent axis — `pattern_recipe != -1`) — drives the Gradient tool auto-activate on
## selection (main/editor_shell.gd's _on_selection_changed).
func tint_kind() -> int:
	if gradient != null:
		return PaintKind.GRADIENT
	return PaintKind.FLAT


## Whether this face paints a real outline band along its own boundary, independent of tint/
## texture. Alpha-gated as well as width-gated so a fully transparent outline costs no Clipper
## work at all (FaceOutline.resolve, CanvasView, AtlasBoundarySampler all gate on this).
func has_outline() -> bool:
	return outline_width > 0.0 and outline_color.a > 0.0


func _init(p_loop: PackedInt32Array = PackedInt32Array(), p_layer: int = 0, p_fill: Color = Color.WHITE) -> void:
	loop = p_loop
	layer = p_layer
	fill = p_fill


func has_vertex(v: int) -> bool:
	if loop.has(v):
		return true
	for ring in holes:
		if ring.has(v):
			return true
	return false


func has_holes() -> bool:
	return not holes.is_empty()


## Every boundary of this shape: the outer ring first, then each hole ring.
func rings() -> Array[PackedInt32Array]:
	var out: Array[PackedInt32Array] = [loop]
	out.append_array(holes)
	return out


func to_json() -> Dictionary:
	var arr: Array = []
	for v in loop:
		arr.append(v)
	var d := {"loop": arr, "layer": layer, "fill": fill.to_html(true)}
	if not holes.is_empty():
		var hs: Array = []
		for ring in holes:
			var ra: Array = []
			for v in ring:
				ra.append(v)
			hs.append(ra)
		d["holes"] = hs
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
	if layer_outline:
		d["layer_outline"] = true
	if layer_outline_ring != 0:
		d["layer_outline_ring"] = layer_outline_ring
	if layer_outline_excluded:
		d["layer_outline_excluded"] = true
	if part_of != -1:
		d["part_of"] = part_of
	if tint_target:
		d["tint_target"] = true
	if outline_width > 0.0:
		d["outline_width"] = outline_width
		d["outline_color"] = outline_color.to_html(true)
		if outline_align != OutlineAlign.CENTER:
			d["outline_align"] = outline_align
		if outline_join != OutlineJoin.MITER:
			d["outline_join"] = outline_join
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
	var raw_holes: Array = d.get("holes", [])
	for raw_ring in raw_holes:
		var ring := PackedInt32Array()
		for v in raw_ring as Array:
			ring.append(int(v))
		f.holes.append(ring)
	if d.has("gradient"):
		f.gradient = FaceGradient.from_json(d["gradient"])
	f.pattern_recipe = int(d.get("pattern_recipe", -1))
	f.hidden = bool(d.get("hidden", false))
	f.name = String(d.get("name", ""))
	f.side = String(d.get("side", ""))
	f.side_v = String(d.get("side_v", ""))
	f.side_r = String(d.get("side_r", ""))
	f.use_parent_name = bool(d.get("use_parent_name", false))
	f.layer_outline = bool(d.get("layer_outline", false))
	f.layer_outline_ring = int(d.get("layer_outline_ring", 0))
	f.layer_outline_excluded = bool(d.get("layer_outline_excluded", false))
	f.part_of = int(d.get("part_of", -1))
	f.tint_target = bool(d.get("tint_target", false))
	f.outline_width = float(d.get("outline_width", 0.0))
	if d.has("outline_color"):
		f.outline_color = Color.html(String(d["outline_color"]))
	f.outline_align = int(d.get("outline_align", OutlineAlign.CENTER))
	f.outline_join = int(d.get("outline_join", OutlineJoin.MITER))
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
