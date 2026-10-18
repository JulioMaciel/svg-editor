class_name SvgImport
extends RefCounted
## Parses an SVG document into an SvgTree, for the "paste artwork from Figma/Illustrator/a browser"
## path. Pure string -> model; no file IO, no UI, no document mutation -- the caller decides whether
## the result becomes a new asset or is grafted into an open one.
##
## What it models: `g` groups, all six basic shapes plus `path` (every one converted to subpaths via
## SvgPathParser), `transform` composed down the tree, presentation attributes AND `style="..."`
## with correct inheritance, and linear/radial gradients from `defs` (including `objectBoundingBox`
## units, `gradientTransform` and `href` stop inheritance).
##
## `clip-path` is resolved ANALYTICALLY, to real geometry SvgFlatten intersects against -- see
## _flag_raster_refs for why that matters far more than it sounds.
##
## What it does NOT model: `text`, `image`, `use`, `mask`, `filter` and `pattern` fills. Those are
## kept as `needs_raster` nodes rather than dropped silently, and every one is reported in
## `warnings` so the UI can say what happened. Nothing consumes `needs_raster` yet, so such content
## does not reach the export -- see .claude/docs/SVG_ASSETS.md for why the planned raster fallback
## cannot rescue text or pattern in particular (Godot's bundled SVG rasterizer draws neither).
##
## Coordinates land in GRID CELLS, not SVG user units: the root's viewBox/width/height give the
## viewport transform, and `px_per_cell` divides it down to cells, all folded into a single
## transform on the root group so nothing downstream needs to know an import happened.

## Fallback viewport when a document declares neither width/height nor viewBox -- the SVG spec's own
## default replaced-element size.
const DEFAULT_VIEWPORT := Vector2(300, 150)

## Elements that carry no geometry and no children we care about.
const IGNORED_ELEMENTS := ["title", "desc", "metadata", "style", "script", "switch", "marker",
	"symbol", "animate", "animateTransform", "animateMotion", "set", "foreignObject"]
## Elements that draw something this importer cannot express analytically -- kept as a node flagged
## for the raster fallback rather than dropped.
const RASTER_ELEMENTS = {"text": true, "image": true, "use": true, "tspan": true}

## Presentation properties that INHERIT down the tree. `opacity` is deliberately absent: per SVG it
## applies to the element it is written on and is composed by the group, not inherited by children
## (SvgTree.draw_list multiplies it down instead).
const INHERITED_PROPS = ["fill", "fill-opacity", "fill-rule", "stroke", "stroke-opacity",
	"stroke-width", "stroke-linejoin", "stroke-linecap", "paint-order", "color", "visibility"]

var _tree: SvgTree = null
var _warnings := PackedStringArray()
var _gradients: Dictionary[String, Dictionary] = {}
## clipPath id -> its geometry, collected in the same pre-pass as gradients.
var _clips: Dictionary[String, Array] = {}
var _px_per_cell: float = 16.0


## Returns {"tree": SvgTree, "warnings": PackedStringArray}. A document that yields no drawable node
## still returns a valid empty tree -- callers check `tree.is_empty()`, never a null.
static func parse(text: String, px_per_cell: int = 16) -> Dictionary:
	var imp := SvgImport.new()
	return imp._run(text, px_per_cell)


const MAX_NESTING: int = 128  ## deepest element nesting kept; real art is a handful of levels


func _run(text: String, px_per_cell: int) -> Dictionary:
	_tree = SvgTree.new()
	_warnings = PackedStringArray()
	_gradients = {}
	_clips = {}
	_px_per_cell = float(maxi(px_per_cell, 1))

	# Two passes: gradients can be referenced before they are declared (a `defs` block at the bottom
	# of the file is common), so collect every gradient first, then build the tree.
	_collect_gradients(text)
	_collect_clips(text)

	var p := XMLParser.new()
	if p.open_buffer(text.to_utf8_buffer()) != OK:
		_warnings.append("Not readable as XML.")
		return _result()
	_walk(p)
	# Emptiness is about what DRAWS, not about node count: the root <svg> always contributes a group,
	# so a document of nothing but groups has a non-empty tree and still draws nothing.
	if _tree.draw_list(true).is_empty():
		_warnings.append("No drawable elements found.")
	return _result()


func _result() -> Dictionary:
	return {"tree": _tree, "warnings": _warnings}


# --- tree walk -----------------------------------------------------------------------------------

func _walk(p: XMLParser) -> void:
	# One frame per open element: the node it created (-1 for a transparent one like `defs`) and the
	# resolved inherited style at that depth.
	var node_stack := PackedInt32Array()
	var style_stack: Array[Dictionary] = []
	var skip_depth := 0
	var root_done := false
	var nesting_warned := false

	while p.read() == OK:
		var t := p.get_node_type()
		if t == XMLParser.NODE_ELEMENT_END:
			if skip_depth > 0:
				skip_depth -= 1
				continue
			if not node_stack.is_empty():
				node_stack.remove_at(node_stack.size() - 1)
				style_stack.remove_at(style_stack.size() - 1)
			continue
		if t != XMLParser.NODE_ELEMENT:
			continue

		var name := p.get_node_name()
		var empty := p.is_empty()  # self-closing: there will be no matching END
		if skip_depth > 0:
			if not empty:
				skip_depth += 1
			continue

		# Every tree walk after the import recurses per level, so unbounded <g> nesting is a stack overflow waiting to happen.
		if node_stack.size() >= MAX_NESTING:
			if not nesting_warned:
				nesting_warned = true
				_warnings.append("Nested deeper than %d levels -- the deeper elements were dropped." % MAX_NESTING)
			if not empty:
				skip_depth += 1
			continue

		var parent := node_stack[node_stack.size() - 1] if not node_stack.is_empty() else -1
		var inherited: Dictionary = style_stack[style_stack.size() - 1] if not style_stack.is_empty() else {}

		if name == "svg" and not root_done:
			root_done = true
			var root_id := _make_root(p)
			var root_style := _merge_style(inherited, p)
			if empty:
				continue
			node_stack.append(root_id)
			style_stack.append(root_style)
			continue

		if name == "defs" or name == "clipPath" or IGNORED_ELEMENTS.has(name) or _is_gradient_element(name):
			# Gradients were already collected in pass one; skip the subtree wholesale.
			if not empty:
				skip_depth += 1
			continue

		var style := _merge_style(inherited, p)
		var made := _make_element(name, p, parent, style)
		if empty:
			continue
		node_stack.append(made if made != -1 else parent)
		style_stack.append(style)


## The root `<svg>` becomes a group whose transform carries the whole viewport mapping: viewBox
## offset and scale, then user-units-to-cells. Everything below it is then plain SVG user space.
func _make_root(p: XMLParser) -> int:
	var id := _tree.add(SvgNode.Kind.GROUP)
	var n := _tree.get_node(id)
	n.name = "Imported"

	var vb := _floats(_attr(p, "viewBox"))
	var vb_pos := Vector2.ZERO
	var vb_size := Vector2.ZERO
	if vb.size() == 4:
		vb_pos = Vector2(vb[0], vb[1])
		vb_size = Vector2(vb[2], vb[3])

	var w := _length(_attr(p, "width"), 0.0)
	var h := _length(_attr(p, "height"), 0.0)
	var viewport := Vector2(w, h)
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		viewport = vb_size if vb_size.x > 0.0 and vb_size.y > 0.0 else DEFAULT_VIEWPORT

	var scale := Vector2.ONE
	if vb_size.x > 0.0 and vb_size.y > 0.0:
		scale = Vector2(viewport.x / vb_size.x, viewport.y / vb_size.y)

	var to_cells := 1.0 / _px_per_cell
	n.transform = (Transform2D.IDENTITY.scaled(Vector2(to_cells, to_cells))
		* Transform2D.IDENTITY.scaled(scale)
		* Transform2D(0.0, -vb_pos))
	return id


## Builds one element. Returns the created node id, or -1 when the element produced nothing (which
## makes its children attach to the grandparent instead, so an unrecognized wrapper is transparent
## rather than losing everything inside it).
func _make_element(name: String, p: XMLParser, parent: int, style: Dictionary) -> int:
	if name == "g" or name == "a":
		var gid := _tree.add(SvgNode.Kind.GROUP, parent)
		var g := _tree.get_node(gid)
		g.name = _node_name(p, "Group")
		g.transform = _parse_transform(_attr(p, "transform"))
		g.opacity = _opacity_of(p)
		g.visible = _is_visible(p, style)
		_flag_raster_refs(g, p)
		return gid

	if RASTER_ELEMENTS.has(name):
		var rid := _tree.add(SvgNode.Kind.PATH, parent)
		var r := _tree.get_node(rid)
		r.name = _node_name(p, name)
		r.transform = _parse_transform(_attr(p, "transform"))
		r.needs_raster = true
		_warn("<%s> is not editable and is dropped from the export." % name)
		return rid

	var subpaths := _geometry_for(name, p)
	if subpaths.is_empty():
		if not name.is_empty() and name != "svg":
			_warn("Ignored <%s>." % name)
		return -1

	var id := _tree.add(SvgNode.Kind.PATH, parent)
	var n := _tree.get_node(id)
	n.name = _node_name(p, name)
	n.subpaths = subpaths
	n.transform = _parse_transform(_attr(p, "transform"))
	n.opacity = _opacity_of(p)
	n.visible = _is_visible(p, style)
	_apply_paint(n, style)
	_flag_raster_refs(n, p)
	_keep_unmodelled_attrs(n, p)
	return id


## Geometry for the shape elements, all reduced to subpaths so the model has one geometry kind.
func _geometry_for(name: String, p: XMLParser) -> Array[SvgSubpath]:
	match name:
		"path":
			return SvgPathParser.parse(_attr(p, "d"))
		"rect":
			return _rect_subpaths(p)
		"circle":
			return _ellipse_subpaths(Vector2(_num(p, "cx"), _num(p, "cy")),
				Vector2(_num(p, "r"), _num(p, "r")))
		"ellipse":
			return _ellipse_subpaths(Vector2(_num(p, "cx"), _num(p, "cy")),
				Vector2(_num(p, "rx"), _num(p, "ry")))
		"line":
			var sp := SvgSubpath.new()
			sp.add_anchor(Vector2(_num(p, "x1"), _num(p, "y1")))
			sp.add_anchor(Vector2(_num(p, "x2"), _num(p, "y2")))
			var out: Array[SvgSubpath] = [sp]
			return out
		"polyline":
			return _poly_subpaths(_attr(p, "points"), false)
		"polygon":
			return _poly_subpaths(_attr(p, "points"), true)
		_:
			return []


func _rect_subpaths(p: XMLParser) -> Array[SvgSubpath]:
	var pos := Vector2(_num(p, "x"), _num(p, "y"))
	var size := Vector2(_num(p, "width"), _num(p, "height"))
	if size.x <= 0.0 or size.y <= 0.0:
		return []  # per spec, a zero width or height disables rendering of the rect
	# An rx with no ry (or vice versa) mirrors the other, then both clamp to half the side.
	var rx := _num(p, "rx", -1.0)
	var ry := _num(p, "ry", -1.0)
	if rx < 0.0:
		rx = maxf(ry, 0.0)
	if ry < 0.0:
		ry = maxf(rx, 0.0)
	rx = minf(rx, size.x * 0.5)
	ry = minf(ry, size.y * 0.5)

	var sp := SvgSubpath.new()
	sp.closed = true
	if is_zero_approx(rx) or is_zero_approx(ry):
		sp.add_anchor(pos)
		sp.add_anchor(pos + Vector2(size.x, 0))
		sp.add_anchor(pos + size)
		sp.add_anchor(pos + Vector2(0, size.y))
	else:
		# Kappa: the cubic control distance that approximates a quarter ellipse.
		var k := 0.5522847498
		var hx := rx * k
		var hy := ry * k
		var x0 := pos.x
		var y0 := pos.y
		var x1 := pos.x + size.x
		var y1 := pos.y + size.y
		sp.add_anchor(Vector2(x0 + rx, y0), Vector2(-hx, 0), Vector2.ZERO)
		sp.add_anchor(Vector2(x1 - rx, y0), Vector2.ZERO, Vector2(hx, 0))
		sp.add_anchor(Vector2(x1, y0 + ry), Vector2(0, -hy), Vector2.ZERO)
		sp.add_anchor(Vector2(x1, y1 - ry), Vector2.ZERO, Vector2(0, hy))
		sp.add_anchor(Vector2(x1 - rx, y1), Vector2(hx, 0), Vector2.ZERO)
		sp.add_anchor(Vector2(x0 + rx, y1), Vector2.ZERO, Vector2(-hx, 0))
		sp.add_anchor(Vector2(x0, y1 - ry), Vector2(0, hy), Vector2.ZERO)
		sp.add_anchor(Vector2(x0, y0 + ry), Vector2.ZERO, Vector2(0, -hy))
	var out: Array[SvgSubpath] = [sp]
	return out


func _ellipse_subpaths(c: Vector2, r: Vector2) -> Array[SvgSubpath]:
	if r.x <= 0.0 or r.y <= 0.0:
		return []
	var k := 0.5522847498
	var hx := r.x * k
	var hy := r.y * k
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(c + Vector2(r.x, 0), Vector2(0, -hy), Vector2(0, hy))
	sp.add_anchor(c + Vector2(0, r.y), Vector2(hx, 0), Vector2(-hx, 0))
	sp.add_anchor(c - Vector2(r.x, 0), Vector2(0, hy), Vector2(0, -hy))
	sp.add_anchor(c - Vector2(0, r.y), Vector2(-hx, 0), Vector2(hx, 0))
	var out: Array[SvgSubpath] = [sp]
	return out


func _poly_subpaths(points: String, closed: bool) -> Array[SvgSubpath]:
	var nums := _floats(points)
	if nums.size() < 4:
		return []
	var sp := SvgSubpath.new()
	sp.closed = closed
	for i in nums.size() / 2:
		sp.add_anchor(Vector2(nums[i * 2], nums[i * 2 + 1]))
	var out: Array[SvgSubpath] = [sp]
	return out


# --- paint ---------------------------------------------------------------------------------------

## Resolves the merged style map onto the node. Fill and stroke each resolve independently to one of
## three states: a flat colour, a gradient, or none.
func _apply_paint(n: SvgNode, style: Dictionary) -> void:
	var fill_raw := String(style.get("fill", "#000000"))  # SVG's initial fill is black, not white
	var fill_alpha := _clamp01(_to_float(String(style.get("fill-opacity", "1")), 1.0))
	if fill_raw.to_lower() == "none":
		n.fill_none = true
	elif fill_raw.begins_with("url("):
		var fg := _gradient_for(fill_raw, n, fill_alpha)
		if fg != null:
			n.gradient = fg
			n.fill = fg.stops[fg.stops.size() - 1].color if not fg.stops.is_empty() else Color.WHITE
		else:
			n.fill_none = true
			_warn("Unsupported fill %s." % fill_raw)
	else:
		n.fill = _to_color(fill_raw, style, Color.BLACK)
		n.fill.a *= fill_alpha
	n.fill_rule = (SvgNode.FillRule.EVENODD if String(style.get("fill-rule", "")).to_lower() == "evenodd"
		else SvgNode.FillRule.NONZERO)

	var stroke_raw := String(style.get("stroke", "none"))
	if stroke_raw.to_lower() != "none" and not stroke_raw.is_empty():
		if stroke_raw.begins_with("url("):
			# A gradient-painted stroke has no place in the model (a stroke bakes to a polygon with
			# one colour), so it degrades to the gradient's last stop.
			var sg := _gradient_for(stroke_raw, n, 1.0)
			n.stroke = sg.stops[sg.stops.size() - 1].color if sg != null and not sg.stops.is_empty() else Color.BLACK
			_warn("Gradient stroke flattened to a single colour.")
		else:
			n.stroke = _to_color(stroke_raw, style, Color.BLACK)
		n.stroke.a *= _clamp01(_to_float(String(style.get("stroke-opacity", "1")), 1.0))
		n.stroke_none = false
		n.stroke_width = maxf(_to_float(String(style.get("stroke-width", "1")), 1.0), 0.0)
		match String(style.get("stroke-linejoin", "")).to_lower():
			"round":
				n.stroke_linejoin = SvgNode.LineJoin.ROUND
			"bevel":
				n.stroke_linejoin = SvgNode.LineJoin.BEVEL
			_:
				n.stroke_linejoin = SvgNode.LineJoin.MITER
		match String(style.get("stroke-linecap", "")).to_lower():
			"round":
				n.stroke_linecap = SvgNode.LineCap.ROUND
			"square":
				n.stroke_linecap = SvgNode.LineCap.SQUARE
			_:
				n.stroke_linecap = SvgNode.LineCap.BUTT

	# Only the "stroke before fill" order is distinguishable in this model; any explicit order that
	# names stroke first is that case.
	var order := String(style.get("paint-order", "")).strip_edges().to_lower()
	if order.begins_with("stroke"):
		n.paint_order = SvgNode.PaintOrder.STROKE_FILL


## Builds a FaceGradient positioned for `n`, in the NODE'S OWN local space (the same space its
## subpaths live in), so the gradient travels with the node under any later transform. Returns null
## when the reference does not resolve to a gradient this model can express.
func _gradient_for(url: String, n: SvgNode, alpha: float) -> FaceGradient:
	var id := _url_id(url)
	if not _gradients.has(id):
		return null
	var def := _resolve_gradient(id, 0)
	var stops: Array = def.get("stops", [])
	if stops.size() < 2:
		return null

	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.RADIAL if String(def.get("type", "linear")) == "radial" else FaceGradient.Kind.LINEAR
	var out_stops: Array[FaceGradient.Stop] = []
	for s: Dictionary in stops:
		var c: Color = s["color"]
		c.a *= alpha
		out_stops.append(FaceGradient.Stop.new(float(s["offset"]), c))
	fg.stops = out_stops

	# objectBoundingBox (the SVG default) expresses coordinates as fractions of the shape's own
	# bounding box; userSpaceOnUse expresses them in the element's user space, which IS the node's
	# local space here.
	var bbox := n.local_bounds()
	var obb := String(def.get("units", "objectBoundingBox")) != "userSpaceOnUse"
	var gxf: Transform2D = def.get("transform", Transform2D.IDENTITY)
	if fg.kind == FaceGradient.Kind.RADIAL:
		var c0 := _grad_point(def, "cx", "cy", 0.5, 0.5, bbox, obb)
		var r := float(def.get("r", 0.5))
		var radius := r * (maxf(bbox.size.x, bbox.size.y) if obb else 1.0)
		fg.p0 = gxf * c0
		fg.p1 = gxf * (c0 + Vector2(radius, 0))
	else:
		fg.p0 = gxf * _grad_point(def, "x1", "y1", 0.0, 0.0, bbox, obb)
		fg.p1 = gxf * _grad_point(def, "x2", "y2", 1.0, 0.0, bbox, obb)
	return fg


func _grad_point(def: Dictionary, kx: String, ky: String, dx: float, dy: float, bbox: Rect2,
		obb: bool) -> Vector2:
	var x := float(def.get(kx, dx))
	var y := float(def.get(ky, dy))
	if obb:
		return bbox.position + Vector2(x * bbox.size.x, y * bbox.size.y)
	return Vector2(x, y)


## Follows an `href`/`xlink:href` chain so a gradient that only supplies geometry inherits its stops
## from the one it points at. Depth-limited, since a self-referencing chain is possible in a
## hand-written file.
func _resolve_gradient(id: String, depth: int) -> Dictionary:
	var def: Dictionary = _gradients.get(id, {})
	if depth > 8:
		return def
	var href := String(def.get("href", ""))
	if href.is_empty():
		return def
	var parent := _resolve_gradient(href, depth + 1)
	var merged := parent.duplicate()
	for key in def:
		if key != "href":
			merged[key] = def[key]
	# Own stops win outright; an empty own list inherits the parent's.
	var own: Array = def.get("stops", [])
	if own.is_empty():
		merged["stops"] = parent.get("stops", [])
	return merged


# --- gradient collection (pass one) --------------------------------------------------------------

static func _is_gradient_element(name: String) -> bool:
	return name == "linearGradient" or name == "radialGradient"


## Scans the whole document for gradient definitions before the tree walk, so a `defs` block placed
## after the geometry that references it still resolves.
## Collects every `<clipPath>`'s geometry, in the same pre-pass as gradients and for the same
## reason: a defs block placed after the content that references it must still resolve. Only
## `clipPathUnits="userSpaceOnUse"` (the default) is honored -- objectBoundingBox units would need
## the referencing element's bbox, which is not known here; such a clip is skipped with a warning
## rather than applied in the wrong space.
func _collect_clips(text: String) -> void:
	var p := XMLParser.new()
	if p.open_buffer(text.to_utf8_buffer()) != OK:
		return
	var current: String = ""
	while p.read() == OK:
		var t := p.get_node_type()
		if t == XMLParser.NODE_ELEMENT_END:
			if p.get_node_name() == "clipPath":
				current = ""
			continue
		if t != XMLParser.NODE_ELEMENT:
			continue
		var name := p.get_node_name()
		if name == "clipPath":
			current = _attr(p, "id")
			if current.is_empty():
				continue
			if _attr(p, "clipPathUnits") == "objectBoundingBox":
				_warn("An objectBoundingBox clip-path was ignored.")
				current = ""
				continue
			_clips[current] = [] as Array[SvgSubpath]
			if p.is_empty():
				current = ""
			continue
		if current.is_empty():
			continue
		# A clip shape may carry its own transform, which has to be baked into the geometry here --
		# the clip is stored as plain subpaths with nowhere else to keep it.
		var xf := _parse_transform(_attr(p, "transform"))
		var shapes := _geometry_for(name, p)
		var acc: Array[SvgSubpath] = _clips[current]
		for sp in shapes:
			acc.append(sp.transformed(xf) if xf != Transform2D.IDENTITY else sp)
		_clips[current] = acc


func _collect_gradients(text: String) -> void:
	var p := XMLParser.new()
	if p.open_buffer(text.to_utf8_buffer()) != OK:
		return
	var current: String = ""
	while p.read() == OK:
		var t := p.get_node_type()
		if t == XMLParser.NODE_ELEMENT_END:
			if _is_gradient_element(p.get_node_name()):
				current = ""
			continue
		if t != XMLParser.NODE_ELEMENT:
			continue
		var name := p.get_node_name()
		if _is_gradient_element(name):
			current = _attr(p, "id")
			if current.is_empty():
				continue
			var def: Dictionary = {
				"type": "radial" if name == "radialGradient" else "linear",
				"stops": [],
				"units": _attr(p, "gradientUnits"),
				"transform": _parse_transform(_attr(p, "gradientTransform")),
				"href": _url_id(_href_of(p)),
			}
			for key in ["x1", "y1", "x2", "y2", "cx", "cy", "r"]:
				if p.has_attribute(key):
					def[key] = _ratio(_attr(p, key))
			_gradients[current] = def
			if p.is_empty():
				current = ""
			continue
		if name == "stop" and not current.is_empty():
			var def2: Dictionary = _gradients[current]
			var stops: Array = def2["stops"]
			var style := _style_map(_attr(p, "style"))
			var col_raw := String(style.get("stop-color", _attr(p, "stop-color", "#000000")))
			var op_raw := String(style.get("stop-opacity", _attr(p, "stop-opacity", "1")))
			var c := _to_color(col_raw, {}, Color.BLACK)
			c.a *= _clamp01(_to_float(op_raw, 1.0))
			stops.append({"offset": _clamp01(_ratio(_attr(p, "offset", "0"))), "color": c})


static func _href_of(p: XMLParser) -> String:
	if p.has_attribute("href"):
		return p.get_named_attribute_value("href")
	if p.has_attribute("xlink:href"):
		return p.get_named_attribute_value("xlink:href")
	return ""


# --- style resolution ----------------------------------------------------------------------------

## `inherited` merged with this element's own presentation attributes and `style="..."`, which wins.
func _merge_style(inherited: Dictionary, p: XMLParser) -> Dictionary:
	var out := inherited.duplicate()
	for key in INHERITED_PROPS:
		if p.has_attribute(key):
			out[key] = p.get_named_attribute_value(key)
	var inline := _style_map(_attr(p, "style"))
	for key in inline:
		out[key] = inline[key]
	return out


static func _style_map(style: String) -> Dictionary:
	var out: Dictionary = {}
	for decl in style.split(";", false):
		var at := decl.find(":")
		if at <= 0:
			continue
		out[decl.substr(0, at).strip_edges()] = decl.substr(at + 1).strip_edges()
	return out


func _is_visible(p: XMLParser, style: Dictionary) -> bool:
	if String(style.get("visibility", "")).to_lower() == "hidden":
		return false
	var display := String(_style_map(_attr(p, "style")).get("display", _attr(p, "display")))
	return display.to_lower() != "none"


func _opacity_of(p: XMLParser) -> float:
	var style := _style_map(_attr(p, "style"))
	return _clamp01(_to_float(String(style.get("opacity", _attr(p, "opacity", "1"))), 1.0))


## Resolves a clip-path to real geometry, and marks the node for the raster fallback for the
## references that genuinely need pixels.
##
## clip-path is handled ANALYTICALLY rather than rasterized, which matters more than it sounds:
## Figma wraps every export in a root group clipped to the artboard rect, so treating a clip as
## "needs raster" would flag the whole document and throw away the crisp SDF for all of it. An
## intersection against a clip that contains the art is a no-op, so that common case costs nothing.
func _flag_raster_refs(n: SvgNode, p: XMLParser) -> void:
	var clip_ref := _url_id(_attr(p, "clip-path"))
	if not clip_ref.is_empty():
		if _clips.has(clip_ref):
			# Deep-copied, not aliased: several elements routinely share one <clipPath>, and
			# SvgNode.clone treats clips as per-node state that can be edited apart.
			var copy: Array[SvgSubpath] = []
			for sp: SvgSubpath in _clips[clip_ref]:
				copy.append(sp.clone())
			n.clip_subpaths = copy
		else:
			_warn("A clip-path could not be resolved and was ignored.")
	for key in ["mask", "filter"]:
		if p.has_attribute(key) and not p.get_named_attribute_value(key).is_empty():
			n.needs_raster = true
			_warn("A %s is not editable; that part is dropped from the export." % key)


## Stashes attributes worth preserving on a re-emit but not modelled here.
func _keep_unmodelled_attrs(n: SvgNode, p: XMLParser) -> void:
	for key in ["mix-blend-mode", "stroke-dasharray", "stroke-dashoffset", "stroke-miterlimit"]:
		if p.has_attribute(key):
			n.raw_attrs[key] = p.get_named_attribute_value(key)
	if n.raw_attrs.has("stroke-dasharray"):
		_warn("Dashed strokes bake as solid.")


# --- transforms ----------------------------------------------------------------------------------

## Parses an SVG `transform` list. Functions compose left to right, matching SVG semantics.
func _parse_transform(s: String) -> Transform2D:
	var xf := Transform2D.IDENTITY
	if s.strip_edges().is_empty():
		return xf
	var i := 0
	while true:
		var open := s.find("(", i)
		if open == -1:
			break
		var close := s.find(")", open)
		if close == -1:
			break
		var fn := s.substr(i, open - i).strip_edges().lstrip(",").strip_edges()
		var args := _floats(s.substr(open + 1, close - open - 1))
		xf = xf * _one_transform(fn.to_lower(), args)
		i = close + 1
	return xf


## `fn` is lowercased by the caller before it gets here: SVG spells two of these camelCase
## (skewX/skewY), and matching them case-sensitively silently turned every skew into an identity.
static func _one_transform(fn: String, a: PackedFloat32Array) -> Transform2D:
	match fn:
		"translate":
			if a.size() >= 2:
				return Transform2D(0.0, Vector2(a[0], a[1]))
			return Transform2D(0.0, Vector2(a[0], 0.0)) if a.size() == 1 else Transform2D.IDENTITY
		"scale":
			if a.size() >= 2:
				return Transform2D.IDENTITY.scaled(Vector2(a[0], a[1]))
			return Transform2D.IDENTITY.scaled(Vector2(a[0], a[0])) if a.size() == 1 else Transform2D.IDENTITY
		"rotate":
			if a.size() >= 3:
				# rotate(a cx cy) is translate(c) rotate(a) translate(-c).
				var c := Vector2(a[1], a[2])
				return Transform2D(0.0, c) * Transform2D(deg_to_rad(a[0]), Vector2.ZERO) * Transform2D(0.0, -c)
			return Transform2D(deg_to_rad(a[0]), Vector2.ZERO) if a.size() >= 1 else Transform2D.IDENTITY
		"matrix":
			if a.size() >= 6:
				return Transform2D(Vector2(a[0], a[1]), Vector2(a[2], a[3]), Vector2(a[4], a[5]))
			return Transform2D.IDENTITY
		"skewx":
			return Transform2D(Vector2(1, 0), Vector2(tan(deg_to_rad(a[0])), 1), Vector2.ZERO) if a.size() >= 1 else Transform2D.IDENTITY
		"skewy":
			return Transform2D(Vector2(1, tan(deg_to_rad(a[0]))), Vector2(0, 1), Vector2.ZERO) if a.size() >= 1 else Transform2D.IDENTITY
		_:
			return Transform2D.IDENTITY


# --- scalar helpers ------------------------------------------------------------------------------

static func _attr(p: XMLParser, key: String, fallback: String = "") -> String:
	return p.get_named_attribute_value(key) if p.has_attribute(key) else fallback


func _num(p: XMLParser, key: String, fallback: float = 0.0) -> float:
	return _to_float(_attr(p, key), fallback) if p.has_attribute(key) else fallback


func _node_name(p: XMLParser, fallback: String) -> String:
	var label := _attr(p, "inkscape:label")
	if not label.is_empty():
		return label
	var id := _attr(p, "id")
	return id if not id.is_empty() else fallback


## A length with an optional CSS unit. Only absolute units are meaningful for a viewport; a
## percentage has nothing to resolve against here, so it falls back.
static func _length(s: String, fallback: float) -> float:
	var t := s.strip_edges().to_lower()
	if t.is_empty() or t.ends_with("%"):
		return fallback
	for unit in ["px", "pt", "pc", "mm", "cm", "in", "em", "ex"]:
		if t.ends_with(unit):
			t = t.substr(0, t.length() - unit.length())
			break
	return _to_float(t, fallback)


## A gradient coordinate, which may be a plain number or a percentage of the reference box.
static func _ratio(s: String) -> float:
	var t := s.strip_edges()
	if t.ends_with("%"):
		return _to_float(t.substr(0, t.length() - 1), 0.0) / 100.0
	return _to_float(t, 0.0)


static func _to_float(s: String, fallback: float) -> float:
	var t := s.strip_edges()
	return t.to_float() if t.is_valid_float() and is_finite(t.to_float()) else fallback


static func _clamp01(v: float) -> float:
	return clampf(v, 0.0, 1.0)


## Every colour form SVG allows in a paint slot: named, #rgb/#rgba/#rrggbb/#rrggbbaa, rgb()/rgba(),
## and `currentColor` (which resolves against the inherited `color` property).
func _to_color(raw: String, style: Dictionary, fallback: Color) -> Color:
	var s := raw.strip_edges()
	if s.is_empty():
		return fallback
	if s.to_lower() == "currentcolor":
		var inherited := String(style.get("color", ""))
		return _to_color(inherited, {}, fallback) if not inherited.is_empty() else fallback
	if s.begins_with("rgb"):
		var open := s.find("(")
		var close := s.rfind(")")
		if open != -1 and close > open:
			var parts := s.substr(open + 1, close - open - 1).split(",", false)
			if parts.size() >= 3:
				var c := Color(_channel(parts[0]), _channel(parts[1]), _channel(parts[2]))
				if parts.size() >= 4:
					c.a = _clamp01(_to_float(parts[3], 1.0))
				return c
		return fallback
	return Color.from_string(s, fallback)


## One rgb() channel: 0-255, or a percentage.
static func _channel(s: String) -> float:
	var t := s.strip_edges()
	if t.ends_with("%"):
		return clampf(_to_float(t.substr(0, t.length() - 1), 0.0) / 100.0, 0.0, 1.0)
	return clampf(_to_float(t, 0.0) / 255.0, 0.0, 1.0)


static func _url_id(s: String) -> String:
	var t := s.strip_edges()
	if t.begins_with("url("):
		t = t.substr(4, maxi(t.rfind(")") - 4, 0)).strip_edges()
	t = t.trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'")
	return t.trim_prefix("#")


## Every number in a whitespace/comma-separated list.
static func _floats(s: String) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for tok in s.replace(",", " ").split(" ", false):
		var t := tok.strip_edges()
		if t.is_valid_float() and is_finite(t.to_float()):
			out.append(t.to_float())
	return out


## Records a degrade once -- the same unsupported feature usually appears on many elements, and one
## line per element would bury the useful ones.
func _warn(message: String) -> void:
	if not _warnings.has(message):
		_warnings.append(message)
