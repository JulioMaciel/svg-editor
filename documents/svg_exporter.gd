class_name SvgExporter
extends RefCounted
## Pure AssetDocument -> SVG string. Straight faces/edges become <polygon>/<line> (integer pixel
## coordinates); a curved edge becomes a <path> ("Q"/"C" commands), and so does a face when
## doc.curved_faces is on (its boundary walked edge-by-edge, oriented to the loop direction).
## Grid cells scale to pixels by px_per_cell. Grouped per VISIBLE layer (bottom -> top) as
## <g inkscape:label>. No file IO here — a caller writes the string (see SvgWriter). Faces emit
## before edges within a layer so strokes paint over fills.

static func to_svg(doc: AssetDocument) -> String:
	var size_px := doc.canvas_cells * doc.px_per_cell
	var lines: Array[String] = []
	lines.append('<?xml version="1.0" encoding="UTF-8"?>')
	lines.append('<svg xmlns="http://www.w3.org/2000/svg" xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape" width="%d" height="%d" viewBox="0 0 %d %d">' % [size_px, size_px, size_px, size_px])
	for layer_id in doc.layers.order():
		var layer := doc.layers.get_layer(layer_id)
		if layer == null or not layer.visible:
			continue
		lines.append('  <g inkscape:groupmode="layer" id="layer%d" inkscape:label="%s">' % [layer_id, _escape(layer.name)])
		for fid in doc.faces.ids_in_layer(layer_id):
			lines.append(_face_svg(doc, doc.faces.get_face(fid)))
		for eid in doc.edges.ids_in_layer(layer_id):
			lines.append(_edge_svg(doc, doc.edges.get_edge(eid)))
		lines.append('  </g>')
	lines.append('</svg>')
	return "\n".join(lines) + "\n"


static func _face_svg(doc: AssetDocument, f: FaceData) -> String:
	if doc.curved_faces:
		return _curved_face_svg(doc, f)
	var pts: Array[String] = []
	for vid in f.loop:
		var p := doc.vertices.get_pos(vid)
		pts.append("%d,%d" % [p.x * doc.px_per_cell, p.y * doc.px_per_cell])
	return '    <polygon points="%s" fill="%s" fill-opacity="%s" />' % [" ".join(pts), _rgb(f.fill), _alpha(f.fill)]


## Faces, traced as a closed `<path>` instead of a `<polygon>`: each side uses its boundary edge's
## own command (straight "L" or a bowed "Q"/"C"), oriented to match the loop's walk direction, so
## a curved edge's bulge appears in the fill too. Falls back to a straight "L" for a loop side with
## no matching edge (shouldn't happen for app-authored shapes, but keeps this defensive).
static func _curved_face_svg(doc: AssetDocument, f: FaceData) -> String:
	var n := f.loop.size()
	var scale := float(doc.px_per_cell)
	var start := doc.vertices.get_pos(int(f.loop[0]))
	var parts: Array[String] = ["M %d,%d" % [start.x * doc.px_per_cell, start.y * doc.px_per_cell]]
	for i in n:
		var va := int(f.loop[i])
		var vb := int(f.loop[(i + 1) % n])
		var eid := doc.edges.find_between(va, vb)
		if eid == -1:
			var pb := doc.vertices.get_pos(vb)
			parts.append("L %d,%d" % [pb.x * doc.px_per_cell, pb.y * doc.px_per_cell])
			continue
		var e := doc.edges.get_edge(eid)
		var pa_pos := Vector2(doc.vertices.get_pos(e.a))
		var pb_pos := Vector2(doc.vertices.get_pos(e.b))
		parts.append(e.oriented_svg_tail(va, pa_pos, pb_pos, scale))
	parts.append("Z")
	return '    <path d="%s" fill="%s" fill-opacity="%s" />' % [" ".join(parts), _rgb(f.fill), _alpha(f.fill)]


static func _edge_svg(doc: AssetDocument, e: EdgeData) -> String:
	var a := doc.vertices.get_pos(e.a)
	var b := doc.vertices.get_pos(e.b)
	if e.is_curved():
		var tail := e.svg_tail(Vector2(a), Vector2(b), float(doc.px_per_cell))
		return '    <path d="M %d,%d %s" fill="none" stroke="%s" stroke-opacity="%s" stroke-width="%d" stroke-linecap="round" />' % [
			a.x * doc.px_per_cell, a.y * doc.px_per_cell, tail,
			_rgb(e.stroke), _alpha(e.stroke), e.width]
	return '    <line x1="%d" y1="%d" x2="%d" y2="%d" stroke="%s" stroke-opacity="%s" stroke-width="%d" stroke-linecap="round" />' % [
		a.x * doc.px_per_cell, a.y * doc.px_per_cell,
		b.x * doc.px_per_cell, b.y * doc.px_per_cell,
		_rgb(e.stroke), _alpha(e.stroke), e.width]


static func _rgb(c: Color) -> String:
	return "#" + c.to_html(false)


static func _alpha(c: Color) -> String:
	return String.num(c.a, 3)


static func _escape(s: String) -> String:
	return s.xml_escape()
