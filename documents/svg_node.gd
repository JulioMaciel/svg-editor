class_name SvgNode
extends RefCounted
## One element of an SVG asset's tree: either a GROUP (an `<g>`, geometry-less, purely a transform +
## opacity + ordering container) or a PATH (everything with geometry -- an imported `<path>`, and
## also `<rect>`/`<circle>`/`<ellipse>`/`<line>`/`<polyline>`/`<polygon>`, all of which are converted
## to subpaths on import rather than kept as distinct element types).
##
## This is the SVG counterpart of FaceData, and the differences are the whole point of the second
## asset kind (see .claude/docs/SVG_ASSETS.md):
##   * geometry is SELF-CONTAINED (`subpaths`), not a loop of shared vertex ids -- two SVG nodes
##     never share a point, so moving one never drags another;
##   * a node carries its own `transform`, so a group can be moved/scaled/rotated as a unit;
##   * a node has a real STROKE. In the grid model an edge paints nothing and a "border" is a
##     separate derived face offset outward by TopologyOps._inset_loop (see BORDER_SHAPES.md); here
##     it is just `stroke` + `stroke_width` + `stroke_linejoin`, with `paint_order` deciding whether
##     it sits over or behind the fill. Arbitrary float width, proper joins, no resync pass, and no
##     self-intersection failure mode on sharp concave corners.
##
## Fills reuse FaceGradient verbatim rather than defining a parallel gradient type -- it already has
## LINEAR/RADIAL + stops + p0/p1 + to_gradient() + axis_t(), SvgExporter.tree_to_svg writes it as a
## linearGradient/radialGradient def, and StrokeBoundarySampler already turns it into the per-pixel
## `paint` Callable the atlas bake wants. INNER_BORDER has no SVG counterpart and is never produced
## by import.

enum Kind { GROUP, PATH }
enum FillRule { NONZERO, EVENODD }
## Same order as SVG's own stroke-linejoin keyword list.
enum LineJoin { MITER, ROUND, BEVEL }
## Same order as SVG's own stroke-linecap keyword list.
enum LineCap { BUTT, ROUND, SQUARE }
## SVG's default is fill-then-stroke (stroke paints OVER fill). A "stroke fill" paint-order reverses
## it, which is what produces the "outline sits behind the shape" look a grid asset needs a whole
## derived Border face for.
enum PaintOrder { FILL_STROKE, STROKE_FILL }

var id: int = -1
var parent_id: int = -1  # -1 = a root of the tree
var kind: int = Kind.PATH
var name: String = ""
var visible: bool = true
var locked: bool = false
var opacity: float = 1.0
var transform := Transform2D.IDENTITY
## Ordered child ids, back = painted last = on top. Always empty for a PATH.
var children := PackedInt32Array()

var fill: Color = Color.WHITE
## A fill="none", distinct from a transparent fill color: it means "this node contributes no filled
## polygon to the bake at all", not "a fill you cannot see".
var fill_none: bool = false
var fill_rule: int = FillRule.NONZERO
var gradient: FaceGradient = null

var stroke: Color = Color.BLACK
var stroke_none: bool = true
var stroke_width: float = 0.0
var stroke_linejoin: int = LineJoin.MITER
var stroke_linecap: int = LineCap.BUTT
var paint_order: int = PaintOrder.FILL_STROKE

## Set by import for a node carrying something the analytic flattener cannot express: a mask, a
## filter, a pattern fill, an image, or text. NOT clip-path, which is resolved analytically into
## `clip_subpaths` below. Nothing consumes this yet, so such a node contributes no geometry -- see
## .claude/docs/SVG_ASSETS.md.
var needs_raster: bool = false
## Creature colour-variant opt-in, the SVG twin of FaceData.tint_target -- see
## .claude/docs/CREATURE_COLOR_VARIANTS.md.
var tint_target: bool = false
## Every attribute import recognized as valid but does not model, kept verbatim so re-emitting this
## node as SVG preserves it. Never interpreted here.
var raw_attrs: Dictionary[String, String] = {}
var subpaths: Array[SvgSubpath] = []
## A clip-path resolved to real geometry, in this node's OWN local space (the same space `subpaths`
## is in -- per SVG the clip resolves in the user space of the element referencing it, which the
## element's own transform establishes). Empty means unclipped.
##
## Kept analytic rather than routed to a raster fallback because Figma wraps EVERY export in a root
## group clipped to the artboard rect: rasterizing that would throw away the crisp SDF for the whole
## document, and intersecting with it is a no-op anyway whenever the clip contains the art.
var clip_subpaths: Array[SvgSubpath] = []


func _init(p_id: int = -1, p_kind: int = Kind.PATH, p_parent: int = -1) -> void:
	id = p_id
	kind = p_kind
	parent_id = p_parent


func is_group() -> bool:
	return kind == Kind.GROUP


## True when this node actually paints a filled region -- a group never does, nor does a
## fill="none" node, nor one with no geometry.
func has_fill() -> bool:
	return kind == Kind.PATH and not fill_none and not subpaths.is_empty()


## True when this node paints a stroke wide enough to bake to real geometry.
func has_stroke() -> bool:
	return kind == Kind.PATH and not stroke_none and stroke_width > 0.0 and not subpaths.is_empty()


func has_clip() -> bool:
	return not clip_subpaths.is_empty()


## The clip shape as world-space polygons under `xf`. Empty when unclipped.
##
## Runs on EVERY node of EVERY frame via SvgTree.draw_list (see CLAUDE.md "The per-frame draw path
## must stay linear"), so the straight case -- which is what a clip almost always is, a rectangle --
## skips `transformed()` entirely rather than allocating a whole intermediate SvgSubpath with three
## PackedVector2Arrays just to read its anchors back out. Measured at 200 clipped nodes: 1.34 ->
## 0.75 ms/frame, against 0.41 for the same tree with no clips at all.
func clip_polygons(xf: Transform2D, unit: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for sp in clip_subpaths:
		var pts := PackedVector2Array()
		if sp.is_straight():
			pts.resize(sp.anchors.size())
			for i in sp.anchors.size():
				pts[i] = xf * sp.anchors[i]
		else:
			pts = sp.transformed(xf).sample(unit)
		if pts.size() >= 3:
			out.append(pts)
	return out


## This node's stroke join as a Geometry2D.PolyJoinType, for offset_polyline at bake time. SVG's
## keyword order and Geometry2D's enum order do NOT match, so this mapping is explicit.
func geometry_join() -> int:
	match stroke_linejoin:
		LineJoin.ROUND:
			return Geometry2D.JOIN_ROUND
		LineJoin.BEVEL:
			return Geometry2D.JOIN_SQUARE
		_:
			return Geometry2D.JOIN_MITER


## This node's stroke cap as a Geometry2D.PolyEndType, for an OPEN subpath. A CLOSED subpath ignores
## caps entirely and uses END_JOINED instead -- see SvgFlatten.
func geometry_end() -> int:
	match stroke_linecap:
		LineCap.ROUND:
			return Geometry2D.END_ROUND
		LineCap.SQUARE:
			return Geometry2D.END_SQUARE
		_:
			return Geometry2D.END_BUTT


## Union of every subpath's flattened bounds, in this node's OWN space (no transform applied) --
## callers compose the transform themselves. An empty Rect2 when there is no geometry.
func local_bounds(unit: float = 1.0) -> Rect2:
	var has := false
	var r := Rect2()
	for sp in subpaths:
		for p in sp.sample(unit):
			if has:
				r = r.expand(p)
			else:
				r = Rect2(p, Vector2.ZERO)
				has = true
	return r


func clone() -> SvgNode:
	var n := SvgNode.new(id, kind, parent_id)
	n.name = name
	n.visible = visible
	n.locked = locked
	n.opacity = opacity
	n.transform = transform
	n.children = children.duplicate()
	n.fill = fill
	n.fill_none = fill_none
	n.fill_rule = fill_rule
	n.gradient = gradient.clone() if gradient != null else null
	n.stroke = stroke
	n.stroke_none = stroke_none
	n.stroke_width = stroke_width
	n.stroke_linejoin = stroke_linejoin
	n.stroke_linecap = stroke_linecap
	n.paint_order = paint_order
	n.needs_raster = needs_raster
	n.tint_target = tint_target
	n.raw_attrs = raw_attrs.duplicate()
	var sp_out: Array[SvgSubpath] = []
	for sp in subpaths:
		sp_out.append(sp.clone())
	n.subpaths = sp_out
	var clip_out: Array[SvgSubpath] = []
	for sp in clip_subpaths:
		clip_out.append(sp.clone())
	n.clip_subpaths = clip_out
	return n


## Sparse: only non-default fields are written, matching FaceData.to_json's convention, so a plain
## flat-filled path costs a handful of keys.
func to_json() -> Dictionary:
	var d := {"kind": kind}
	if parent_id != -1:
		d["parent"] = parent_id
	if not children.is_empty():
		var ch: Array = []
		for c in children:
			ch.append(c)
		d["children"] = ch
	if not name.is_empty():
		d["name"] = name
	if not visible:
		d["hidden"] = true
	if locked:
		d["locked"] = true
	if not is_equal_approx(opacity, 1.0):
		d["opacity"] = opacity
	if transform != Transform2D.IDENTITY:
		d["xf"] = [transform.x.x, transform.x.y, transform.y.x, transform.y.y,
			transform.origin.x, transform.origin.y]
	if kind == Kind.PATH:
		d["fill"] = fill.to_html(true)
		if fill_none:
			d["fill_none"] = true
		if fill_rule != FillRule.NONZERO:
			d["fill_rule"] = fill_rule
		if gradient != null:
			d["gradient"] = gradient.to_json()
		if not stroke_none:
			d["stroke"] = stroke.to_html(true)
			d["stroke_width"] = stroke_width
			if stroke_linejoin != LineJoin.MITER:
				d["stroke_linejoin"] = stroke_linejoin
			if stroke_linecap != LineCap.BUTT:
				d["stroke_linecap"] = stroke_linecap
		if paint_order != PaintOrder.FILL_STROKE:
			d["paint_order"] = paint_order
		if not subpaths.is_empty():
			var sp_arr: Array = []
			for sp in subpaths:
				sp_arr.append(sp.to_json())
			d["subpaths"] = sp_arr
	if needs_raster:
		d["needs_raster"] = true
	if tint_target:
		d["tint_target"] = true
	if not clip_subpaths.is_empty():
		var clip_arr: Array = []
		for sp in clip_subpaths:
			clip_arr.append(sp.to_json())
		d["clip"] = clip_arr
	if not raw_attrs.is_empty():
		var ra: Dictionary = {}
		for key in raw_attrs:
			ra[key] = raw_attrs[key]
		d["raw_attrs"] = ra
	return d


static func from_json(p_id: int, d: Dictionary) -> SvgNode:
	var n := SvgNode.new(p_id, int(d.get("kind", Kind.PATH)), int(d.get("parent", -1)))
	var ch: Array = d.get("children", [])
	for c in ch:
		n.children.append(int(c))
	n.name = String(d.get("name", ""))
	n.visible = not bool(d.get("hidden", false))
	n.locked = bool(d.get("locked", false))
	n.opacity = float(d.get("opacity", 1.0))
	var xf: Array = d.get("xf", [])
	if xf.size() == 6:
		n.transform = Transform2D(Vector2(float(xf[0]), float(xf[1])),
			Vector2(float(xf[2]), float(xf[3])), Vector2(float(xf[4]), float(xf[5])))
	n.fill = Color.html(String(d.get("fill", "ffffffff")))
	n.fill_none = bool(d.get("fill_none", false))
	n.fill_rule = int(d.get("fill_rule", FillRule.NONZERO))
	if d.has("gradient"):
		n.gradient = FaceGradient.from_json(d["gradient"])
	if d.has("stroke"):
		n.stroke_none = false
		n.stroke = Color.html(String(d["stroke"]))
		n.stroke_width = float(d.get("stroke_width", 0.0))
		n.stroke_linejoin = int(d.get("stroke_linejoin", LineJoin.MITER))
		n.stroke_linecap = int(d.get("stroke_linecap", LineCap.BUTT))
	n.paint_order = int(d.get("paint_order", PaintOrder.FILL_STROKE))
	var sp_arr: Array = d.get("subpaths", [])
	var sp_out: Array[SvgSubpath] = []
	for item: Dictionary in sp_arr:
		sp_out.append(SvgSubpath.from_json(item))
	n.subpaths = sp_out
	n.needs_raster = bool(d.get("needs_raster", false))
	n.tint_target = bool(d.get("tint_target", false))
	var clip_arr: Array = d.get("clip", [])
	var clip_out: Array[SvgSubpath] = []
	for item: Dictionary in clip_arr:
		clip_out.append(SvgSubpath.from_json(item))
	n.clip_subpaths = clip_out
	var raw: Dictionary = d.get("raw_attrs", {})
	for key in raw:
		n.raw_attrs[String(key)] = String(raw[key])
	return n
