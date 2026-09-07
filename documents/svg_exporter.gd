class_name SvgExporter
extends RefCounted
## Pure AssetDocument -> SVG string. A straight face becomes a `<polygon>`; a face becomes a `<path>`
## ("Q"/"C" commands) when `doc.curved_faces` is on (its boundary walked edge-by-edge, oriented to
## the loop direction). Grid cells scale to pixels by `px_per_cell`. Grouped per VISIBLE layer
## (bottom -> top) as `<g inkscape:label>`. No file IO here — a caller writes the string (see
## SvgWriter). An edge has no visible stroke of its own (see CLAUDE.md / .claude/docs/
## BORDER_SHAPES.md) — every visible shape is a face's own fill (an ordinary shape, a ribbon-shape
## line, or a Border), so only faces are ever emitted.

static func to_svg(doc: AssetDocument) -> String:
	var bounds := ExportBounds.compute(doc)
	var offset := Vector2(bounds.position)
	var size_px := Vector2i(bounds.size) * doc.px_per_cell
	var lines: Array[String] = []
	lines.append('<?xml version="1.0" encoding="UTF-8"?>')
	lines.append('<svg xmlns="http://www.w3.org/2000/svg" xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape" width="%d" height="%d" viewBox="0 0 %d %d">' % [size_px.x, size_px.y, size_px.x, size_px.y])
	var defs := _gradient_defs(doc, offset)
	if not defs.is_empty():
		lines.append(defs)
	for layer_id in doc.layers.order():
		var layer := doc.layers.get_layer(layer_id)
		if layer == null or not doc.layers.is_visible(layer_id):
			continue
		var opacity_attr := "" if is_equal_approx(layer.opacity, 1.0) else ' opacity="%s"' % String.num(layer.opacity, 3)
		lines.append('  <g inkscape:groupmode="layer" id="layer%d" inkscape:label="%s"%s>' % [layer_id, _escape(layer.name), opacity_attr])
		for fid in doc.faces.ids_in_layer(layer_id):
			var f := doc.faces.get_face(fid)
			if f.hidden:
				continue
			lines.append(_face_svg(doc, f, fid, offset))
		lines.append('  </g>')
	lines.append('</svg>')
	return "\n".join(lines) + "\n"


## One `<linearGradient>`/`<radialGradient>` per LINEAR/RADIAL gradient-filled face across all
## VISIBLE layers, wrapped in a single `<defs>` — omitted entirely (empty string) if no face has
## one, so pre-feature documents export byte-identical SVG. INNER_BORDER has no SVG primitive (its
## `p0`/`p1` encode a width vector, not axis/center-radius endpoints) — see `_face_svg`'s own flat-
## last-stop-color fallback for that kind instead.
static func _gradient_defs(doc: AssetDocument, offset: Vector2) -> String:
	var defs: Array[String] = []
	for layer_id in doc.layers.order():
		var layer := doc.layers.get_layer(layer_id)
		if layer == null or not doc.layers.is_visible(layer_id):
			continue
		for fid in doc.faces.ids_in_layer(layer_id):
			var f := doc.faces.get_face(fid)
			if f.hidden:
				continue
			if f.gradient != null and f.gradient.kind != FaceGradient.Kind.INNER_BORDER:
				defs.append(_gradient_def_svg(doc, fid, f.gradient, offset))
	if defs.is_empty():
		return ""
	return "  <defs>\n" + "\n".join(defs) + "\n  </defs>"


static func _gradient_def_svg(doc: AssetDocument, fid: int, fg: FaceGradient, offset: Vector2) -> String:
	var scale := float(doc.px_per_cell)
	var p0 := (fg.p0 - offset) * scale
	var p1 := (fg.p1 - offset) * scale
	var stop_lines: Array[String] = []
	for s in fg.stops:
		stop_lines.append('      <stop offset="%s" stop-color="%s" stop-opacity="%s" />' % [_fmt_num(s.offset), _rgb(s.color), _alpha(s.color)])
	var stops := "\n".join(stop_lines)
	if fg.kind == FaceGradient.Kind.RADIAL:
		var radius := fg.p0.distance_to(fg.p1) * scale
		return '    <radialGradient id="grad%d" gradientUnits="userSpaceOnUse" cx="%s" cy="%s" r="%s">\n%s\n    </radialGradient>' % [
			fid, _fmt_num(p0.x), _fmt_num(p0.y), _fmt_num(radius), stops]
	return '    <linearGradient id="grad%d" gradientUnits="userSpaceOnUse" x1="%s" y1="%s" x2="%s" y2="%s">\n%s\n    </linearGradient>' % [
		fid, _fmt_num(p0.x), _fmt_num(p0.y), _fmt_num(p1.x), _fmt_num(p1.y), stops]


static func _face_svg(doc: AssetDocument, f: FaceData, fid: int, offset: Vector2) -> String:
	if doc.curved_faces:
		return _curved_face_svg(doc, f, fid, offset)
	var pts: Array[String] = []
	for vid in f.loop:
		var p := doc.vertices.get_pos(vid) - offset
		pts.append(_fmt_point(p * doc.px_per_cell))
	if f.gradient != null and f.gradient.kind != FaceGradient.Kind.INNER_BORDER:
		return '    <polygon points="%s" fill="url(#grad%d)" />' % [" ".join(pts), fid]
	if f.gradient != null:
		var base := f.gradient.stops[-1].color
		return '    <polygon points="%s" fill="%s" fill-opacity="%s" />' % [" ".join(pts), _rgb(base), _alpha(base)]
	return '    <polygon points="%s" fill="%s" fill-opacity="%s" />' % [" ".join(pts), _rgb(f.fill), _alpha(f.fill)]


## Faces, traced as a closed `<path>` instead of a `<polygon>`: each side uses its boundary edge's
## own command (straight "L" or a bowed "Q"/"C"), oriented to match the loop's walk direction, so
## a curved edge's bulge appears in the fill too. Falls back to a straight "L" for a loop side with
## no matching edge (shouldn't happen for app-authored shapes, but keeps this defensive).
static func _curved_face_svg(doc: AssetDocument, f: FaceData, fid: int, offset: Vector2) -> String:
	var n := f.loop.size()
	var scale := float(doc.px_per_cell)
	var start := doc.vertices.get_pos(int(f.loop[0])) - offset
	var parts: Array[String] = ["M %s" % _fmt_point(start * scale)]
	for i in n:
		var va := int(f.loop[i])
		var vb := int(f.loop[(i + 1) % n])
		var eid := doc.edges.find_between(va, vb)
		if eid == -1:
			var pb := doc.vertices.get_pos(vb) - offset
			parts.append("L %s" % _fmt_point(pb * scale))
			continue
		var e := doc.edges.get_edge(eid)
		var pa_pos := doc.vertices.get_pos(e.a) - offset
		var pb_pos := doc.vertices.get_pos(e.b) - offset
		parts.append(e.oriented_svg_tail(va, pa_pos, pb_pos, scale))
	parts.append("Z")
	if f.gradient != null and f.gradient.kind != FaceGradient.Kind.INNER_BORDER:
		return '    <path d="%s" fill="url(#grad%d)" />' % [" ".join(parts), fid]
	if f.gradient != null:
		var base := f.gradient.stops[-1].color
		return '    <path d="%s" fill="%s" fill-opacity="%s" />' % [" ".join(parts), _rgb(base), _alpha(base)]
	return '    <path d="%s" fill="%s" fill-opacity="%s" />' % [" ".join(parts), _rgb(f.fill), _alpha(f.fill)]


static func _fmt_point(p: Vector2) -> String:
	return "%s,%s" % [_fmt_num(p.x), _fmt_num(p.y)]


static func _fmt_num(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return str(int(roundf(v)))
	return String.num(v, 3)


static func _rgb(c: Color) -> String:
	return "#" + c.to_html(false)


static func _alpha(c: Color) -> String:
	return String.num(c.a, 3)


static func _escape(s: String) -> String:
	return s.xml_escape()


## --- SVG asset kind ------------------------------------------------------------------------------
## An SVG-model document already IS this shape, so serializing it is a direct walk of the tree
## rather than the topology-flattening `to_svg` above does. Backs "Copy as SVG" and a plain .svg
## save, and it is what makes the model's claim honest: an SVG asset round-trips out to real SVG,
## not just to this app's own JSON. See .claude/docs/SVG_ASSETS.md.
##
## Coordinates are written in SVG USER UNITS, undoing the cells-per-pixel scale import applied, so a
## document pasted in and copied straight back out comes back the same size.
static func tree_to_svg(tree: SvgTree, px_per_cell: int = 16) -> String:
	var lines: Array[String] = []
	lines.append('<?xml version="1.0" encoding="UTF-8"?>')
	var scale := float(maxi(px_per_cell, 1))
	var bounds := SvgFlatten.bounds(tree) if tree != null else Rect2()
	# Gradient axes and clip shapes are in the same local units as the geometry, so they take the
	# SAME scale -- emitting them at 1.0 while paths were multiplied by px_per_cell squashed every
	# copied gradient into a 1/px_per_cell band at the corner.
	var names := _unique_id_names(tree)
	var defs := _tree_defs(tree, scale, names)
	var w := maxf(bounds.size.x * scale, 1.0)
	var h := maxf(bounds.size.y * scale, 1.0)
	lines.append('<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="%s" viewBox="%s %s %s %s">' % [
		_fmt_num(w), _fmt_num(h), _fmt_num(bounds.position.x * scale), _fmt_num(bounds.position.y * scale),
		_fmt_num(w), _fmt_num(h)])
	if not defs.is_empty():
		lines.append(defs)
	if tree != null:
		for root in tree.roots():
			_append_node_svg(tree, root, scale, 1, lines, names)
	lines.append('</svg>')
	return "\n".join(lines) + "\n"


static func _append_node_svg(tree: SvgTree, id: int, scale: float, depth: int,
		lines: Array[String], names: Dictionary) -> void:
	var n := tree.get_node(id)
	if n == null:
		return
	var pad := "  ".repeat(depth)
	var attrs := _common_attrs(n, scale, names)
	if n.is_group():
		lines.append('%s<g%s>' % [pad, attrs])
		for child in n.children:
			_append_node_svg(tree, child, scale, depth + 1, lines, names)
		lines.append('%s</g>' % pad)
		return
	if n.subpaths.is_empty():
		return
	lines.append('%s<path%s d="%s" />' % [pad, attrs + _paint_attrs(n), _path_data(n, scale)])


## `transform`, `id`/label, opacity, visibility and clip-path -- everything that applies to a group
## as well as a path. Unmodelled attributes ride along verbatim from `raw_attrs`.
static func _common_attrs(n: SvgNode, scale: float, names: Dictionary) -> String:
	var out := ""
	if names.has(n.id):
		out += ' id="%s"' % _escape(names[n.id])
	if n.has_clip():
		out += ' clip-path="url(#clip%d)"' % n.id
	if n.transform != Transform2D.IDENTITY:
		# A transform's translation is in cells like everything else, so it scales with the rest;
		# its basis is a pure ratio and must NOT be scaled.
		var t := n.transform
		out += ' transform="matrix(%s %s %s %s %s %s)"' % [
			_fmt_num(t.x.x), _fmt_num(t.x.y), _fmt_num(t.y.x), _fmt_num(t.y.y),
			_fmt_num(t.origin.x * scale), _fmt_num(t.origin.y * scale)]
	if not is_equal_approx(n.opacity, 1.0):
		out += ' opacity="%s"' % _fmt_num(n.opacity)
	if not n.visible:
		out += ' display="none"'
	for key in n.raw_attrs:
		out += ' %s="%s"' % [key, _escape(n.raw_attrs[key])]
	return out


static func _paint_attrs(n: SvgNode) -> String:
	var out := ""
	if n.fill_none:
		out += ' fill="none"'
	elif n.gradient != null:
		out += ' fill="url(#grad%d)"' % n.id
	else:
		out += ' fill="%s"' % _rgb(n.fill)
		if not is_equal_approx(n.fill.a, 1.0):
			out += ' fill-opacity="%s"' % _alpha(n.fill)
	if n.fill_rule == SvgNode.FillRule.EVENODD:
		out += ' fill-rule="evenodd"'
	if not n.stroke_none:
		out += ' stroke="%s"' % _rgb(n.stroke)
		if not is_equal_approx(n.stroke.a, 1.0):
			out += ' stroke-opacity="%s"' % _alpha(n.stroke)
		out += ' stroke-width="%s"' % _fmt_num(n.stroke_width)
		if n.stroke_linejoin != SvgNode.LineJoin.MITER:
			out += ' stroke-linejoin="%s"' % ("round" if n.stroke_linejoin == SvgNode.LineJoin.ROUND else "bevel")
		if n.stroke_linecap != SvgNode.LineCap.BUTT:
			out += ' stroke-linecap="%s"' % ("round" if n.stroke_linecap == SvgNode.LineCap.ROUND else "square")
	if n.paint_order == SvgNode.PaintOrder.STROKE_FILL:
		out += ' paint-order="stroke fill"'
	return out


## Every subpath as one `d`, emitting "L" for a straight segment and "C" for a bowed one -- the same
## distinction `svg_tail` makes for a grid edge.
static func _path_data(n: SvgNode, scale: float) -> String:
	var parts: Array[String] = []
	for sp in n.subpaths:
		if sp.size() < 2:
			continue
		parts.append("M %s" % _fmt_point(sp.anchors[0] * scale))
		var count := sp.size()
		for seg in sp.segment_count():
			var a := seg
			var b := (seg + 1) % count
			var p1 := sp.anchors[b]
			if sp.out_handles[a] == Vector2.ZERO and sp.in_handles[b] == Vector2.ZERO:
				parts.append("L %s" % _fmt_point(p1 * scale))
			else:
				parts.append("C %s %s %s" % [
					_fmt_point((sp.anchors[a] + sp.out_handles[a]) * scale),
					_fmt_point((p1 + sp.in_handles[b]) * scale),
					_fmt_point(p1 * scale)])
		if sp.closed:
			parts.append("Z")
	return " ".join(parts)


## Every `<defs>` entry the tree needs: one gradient per gradient-filled node and one clipPath per
## clipped node. Gradients are written in userSpaceOnUse, since the model stores absolute points in
## the node's own space rather than bounding-box fractions.
##
## `scale` is the SAME cells-to-user-units factor the geometry is written with -- axes and clip
## shapes live in the node's local units, so emitting them unscaled put every copied gradient in a
## 1/px_per_cell band at the corner and would have done the same to clips.
static func _tree_defs(tree: SvgTree, scale: float, names: Dictionary) -> String:
	if tree == null:
		return ""
	var defs: Array[String] = []
	for id in tree.ids():
		var n := tree.get_node(id)
		if n == null:
			continue
		if n.gradient != null and n.gradient.kind != FaceGradient.Kind.INNER_BORDER:
			defs.append(_gradient_def_svg_at(id, n.gradient, scale))
		if n.has_clip():
			defs.append(_clip_def_svg(n, scale, names))
	if defs.is_empty():
		return ""
	return "  <defs>\n" + "\n".join(defs) + "\n  </defs>"


## One `<clipPath>` per clipped node. Not deduplicated across nodes that happened to share a clip on
## import: the model stores a per-node copy (SvgNode.clone deep-copies it, and the two can be edited
## apart), so re-emitting one def each is what actually round-trips.
static func _clip_def_svg(n: SvgNode, scale: float, names: Dictionary) -> String:
	var shape := SvgNode.new(n.id, SvgNode.Kind.PATH)
	shape.subpaths = n.clip_subpaths
	return '    <clipPath id="clip%d" clipPathUnits="userSpaceOnUse">\n      <path d="%s" />\n    </clipPath>' % [
		n.id, _path_data(shape, scale)]


## A stable, unique, XML-legal `id` per named node. The display name alone was neither unique (two
## pen paths both default to "Path") nor a valid NCName (spaces are illegal), and a node the user
## renamed to `grad3` would shadow a real gradient def that some other node's fill points at.
static func _unique_id_names(tree: SvgTree) -> Dictionary:
	var out: Dictionary = {}
	if tree == null:
		return out
	var used: Dictionary = {}
	for id in tree.ids():
		var n := tree.get_node(id)
		if n == null or n.name.is_empty():
			continue
		var base := _sanitize_id(n.name)
		var candidate := base
		var suffix := 2
		# The generated def ids share this namespace, so a name colliding with one has to move too.
		while used.has(candidate) or candidate.begins_with("grad") or candidate.begins_with("clip"):
			candidate = "%s_%d" % [base, suffix]
			suffix += 1
		used[candidate] = true
		out[id] = candidate
	return out


## `raw` reduced to an XML NCName: letters, digits, "_", "-" and "." only, never starting with a
## digit. Anything else becomes "_".
static func _sanitize_id(raw: String) -> String:
	var out := ""
	for i in raw.length():
		var c := raw[i]
		var ok := (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") \
			or c == "_" or c == "-" or c == "."
		out += c if ok else "_"
	if out.is_empty() or (out[0] >= "0" and out[0] <= "9"):
		out = "n" + out
	return out


## `_gradient_def_svg` without a document to read px_per_cell from -- the SVG kind's gradients are
## already in the same space its geometry is.
static func _gradient_def_svg_at(id: int, fg: FaceGradient, scale: float) -> String:
	var p0 := fg.p0 * scale
	var p1 := fg.p1 * scale
	var stop_lines: Array[String] = []
	for s in fg.stops:
		stop_lines.append('      <stop offset="%s" stop-color="%s" stop-opacity="%s" />' % [
			_fmt_num(s.offset), _rgb(s.color), _alpha(s.color)])
	var stops := "\n".join(stop_lines)
	if fg.kind == FaceGradient.Kind.RADIAL:
		return '    <radialGradient id="grad%d" gradientUnits="userSpaceOnUse" cx="%s" cy="%s" r="%s">\n%s\n    </radialGradient>' % [
			id, _fmt_num(p0.x), _fmt_num(p0.y), _fmt_num(p0.distance_to(p1)), stops]
	return '    <linearGradient id="grad%d" gradientUnits="userSpaceOnUse" x1="%s" y1="%s" x2="%s" y2="%s">\n%s\n    </linearGradient>' % [
		id, _fmt_num(p0.x), _fmt_num(p0.y), _fmt_num(p1.x), _fmt_num(p1.y), stops]
