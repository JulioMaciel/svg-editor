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
