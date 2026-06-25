class_name SvgExporter
extends RefCounted
## Pure AssetDocument -> SVG string. Faces become <polygon> (fill), edges become <line> (stroke),
## grouped per VISIBLE layer (bottom -> top) as <g inkscape:label>. Grid cells scale to pixels by
## px_per_cell, so every coordinate is an integer (no curves, no decimals). No file IO here — a
## caller writes the string (see SvgWriter). Faces emit before edges within a layer so strokes
## paint over fills.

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
	var pts: Array[String] = []
	for vid in f.loop:
		var p := doc.vertices.get_pos(vid)
		pts.append("%d,%d" % [p.x * doc.px_per_cell, p.y * doc.px_per_cell])
	return '    <polygon points="%s" fill="%s" fill-opacity="%s" />' % [" ".join(pts), _rgb(f.fill), _alpha(f.fill)]


static func _edge_svg(doc: AssetDocument, e: EdgeData) -> String:
	var a := doc.vertices.get_pos(e.a)
	var b := doc.vertices.get_pos(e.b)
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
