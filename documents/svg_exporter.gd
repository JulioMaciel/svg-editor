class_name SvgExporter
extends RefCounted
## Pure AssetDocument -> SVG string. Straight faces/edges become <polygon>/<line> (integer pixel
## coordinates); a curved edge becomes a <path> ("Q"/"C" commands), and so does a face when
## doc.curved_faces is on (its boundary walked edge-by-edge, oriented to the loop direction).
## Grid cells scale to pixels by px_per_cell — stroke width too (EdgeData.width is grid-cell units,
## same as a vertex coordinate, so `stroke-width` is always `e.width * px_per_cell`). Grouped per
## VISIBLE layer (bottom -> top) as <g inkscape:label>. No file IO here — a caller writes the string
## (see SvgWriter). Faces emit before edges within a layer so strokes paint over fills.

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
	var edge_defs := _edge_gradient_defs(doc, offset)
	var edge_defs_str: Array[String] = edge_defs["defs"]
	if not edge_defs_str.is_empty():
		lines.append("  <defs>\n" + "\n".join(edge_defs_str) + "\n  </defs>")
	var edge_grad_ids: Dictionary[int, String] = edge_defs["ids"]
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
		for eid in doc.edges.ids_in_layer(layer_id):
			var e := doc.edges.get_edge(eid)
			if e.hidden:
				continue
			lines.append(_edge_svg(doc, eid, e, offset, edge_grad_ids.get(eid, "")))
		lines.append('  </g>')
	lines.append('</svg>')
	return "\n".join(lines) + "\n"


## One `<linearGradient>`/`<radialGradient>` per gradient-filled face across all VISIBLE layers,
## wrapped in a single `<defs>` — omitted entirely (empty string) if no face has a gradient, so
## pre-feature documents export byte-identical SVG.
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
			if f.gradient != null:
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


## One `<linearGradient>` per gradient-STROKE edge across all VISIBLE layers -- unlike faces, there's
## nothing to dedup across a multi-edge shape: each edge has its own independent axis (see
## EdgeData.gradient_axis), so an N-edge gradient shape/chain emits N separate defs, not one shared
## one. Returns {"defs": Array[String], "ids": Dictionary[int, String]} (eid -> its def id); both
## empty if no edge has a gradient, so a pre-feature document exports byte-identical SVG.
static func _edge_gradient_defs(doc: AssetDocument, offset: Vector2) -> Dictionary:
	var defs: Array[String] = []
	var ids: Dictionary[int, String] = {}
	for layer_id in doc.layers.order():
		var layer := doc.layers.get_layer(layer_id)
		if layer == null or not doc.layers.is_visible(layer_id):
			continue
		for eid in doc.edges.ids_in_layer(layer_id):
			var e := doc.edges.get_edge(eid)
			if e.hidden or e.gradient == null or e.gradient.stops.size() < 2:
				continue
			var pa := Vector2(doc.vertices.get_pos(e.a))
			var pb := Vector2(doc.vertices.get_pos(e.b))
			var axis := e.gradient_axis(pa, pb)
			var def_id := "gradE%d" % eid
			ids[eid] = def_id
			defs.append(_edge_gradient_def_svg(def_id, e.gradient, axis, offset, float(doc.px_per_cell)))
	return {"defs": defs, "ids": ids}


static func _edge_gradient_def_svg(def_id: String, eg: EdgeGradient, axis: PackedVector2Array, offset: Vector2, scale: float) -> String:
	var p0 := (axis[0] - offset) * scale
	var p1 := (axis[1] - offset) * scale
	var stop_lines: Array[String] = []
	for s in eg.stops:
		stop_lines.append('      <stop offset="%s" stop-color="%s" stop-opacity="%s" />' % [_fmt_num(s.offset), _rgb(s.color), _alpha(s.color)])
	var stops := "\n".join(stop_lines)
	return '    <linearGradient id="%s" gradientUnits="userSpaceOnUse" x1="%s" y1="%s" x2="%s" y2="%s">\n%s\n    </linearGradient>' % [
		def_id, _fmt_num(p0.x), _fmt_num(p0.y), _fmt_num(p1.x), _fmt_num(p1.y), stops]


static func _face_svg(doc: AssetDocument, f: FaceData, fid: int, offset: Vector2) -> String:
	if doc.curved_faces:
		return _curved_face_svg(doc, f, fid, offset)
	var pts: Array[String] = []
	for vid in f.loop:
		var p := doc.vertices.get_pos(vid) - offset
		pts.append(_fmt_point(p * doc.px_per_cell))
	if f.gradient != null:
		return '    <polygon points="%s" fill="url(#grad%d)" />' % [" ".join(pts), fid]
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
	if f.gradient != null:
		return '    <path d="%s" fill="url(#grad%d)" />' % [" ".join(parts), fid]
	return '    <path d="%s" fill="%s" fill-opacity="%s" />' % [" ".join(parts), _rgb(f.fill), _alpha(f.fill)]


static func _edge_svg(doc: AssetDocument, eid: int, e: EdgeData, offset: Vector2, grad_id: String = "") -> String:
	var a := doc.vertices.get_pos(e.a)
	var b := doc.vertices.get_pos(e.b)
	if e.is_dashed() or e.is_multi_line():
		return _ribbon_edge_svg(doc, eid, e, a, b, offset, grad_id)
	if e.is_sketchy():
		return _sketchy_edge_svg(doc, eid, e, a, b, offset, grad_id)
	var pa := a - offset
	var pb := b - offset
	var scale := float(doc.px_per_cell)
	if e.is_curved():
		var tail := e.svg_tail(pa, pb, scale)
		return '    <path d="M %s %s" fill="none" %s stroke-width="%s" stroke-linecap="%s" />' % [
			_fmt_point(pa * scale), tail,
			_stroke_attr(e, grad_id), _fmt_num(e.width * scale), _cap_str(e.cap)]
	return '    <line x1="%s" y1="%s" x2="%s" y2="%s" %s stroke-width="%s" stroke-linecap="%s" />' % [
		_fmt_num(pa.x * scale), _fmt_num(pa.y * scale),
		_fmt_num(pb.x * scale), _fmt_num(pb.y * scale),
		_stroke_attr(e, grad_id), _fmt_num(e.width * scale), _cap_str(e.cap)]


## `stroke="url(#...)"` when `grad_id` is set (a gradient edge -- no stroke-opacity attribute needed,
## stop-level alpha already carries it, mirroring how a gradient face fill omits fill-opacity), else
## the plain flat `stroke`/`stroke-opacity` pair.
static func _stroke_attr(e: EdgeData, grad_id: String) -> String:
	if grad_id != "":
		return 'stroke="url(#%s)"' % grad_id
	return 'stroke="%s" stroke-opacity="%s"' % [_rgb(e.stroke), _alpha(e.stroke)]


## Hand-drawn variant: builds the same base grid-cell points the smooth path would use (straight
## chord, or a curve sampled at the same px-per-cell-driven density CanvasView uses on screen),
## perturbs them via SketchStroke, and emits one multi-subpath `<path>` (one "M…L…" run per pass —
## `sketch_passes > 1` reads as a doubled, sketchy stroke). Seeded by `eid` so the export matches
## CanvasView's on-screen preview exactly; this is plain geometry, so it survives Godot's thorvg
## rasterization into the game texture same as any other stroke.
static func _sketchy_edge_svg(doc: AssetDocument, eid: int, e: EdgeData, pa: Vector2, pb: Vector2, offset: Vector2, grad_id: String = "") -> String:
	var scale := float(doc.px_per_cell)
	var base: PackedVector2Array
	if e.is_curved():
		var steps := clampi(int(pa.distance_to(pb) * scale / 6.0), 8, 64)
		base = e.sample(pa, pb, steps)
	else:
		base = PackedVector2Array([pa, pb])
	var subpaths: Array[String] = []
	for pass_pts in SketchStroke.passes(base, e.roughness, e.bowing, e.sketch_passes, eid):
		var parts: Array[String] = []
		for i in pass_pts.size():
			var p := pass_pts[i]
			var cmd := "M" if i == 0 else "L"
			parts.append("%s %s" % [cmd, _fmt_point((p - offset) * scale)])
		subpaths.append(" ".join(parts))
	return '    <path d="%s" fill="none" %s stroke-width="%s" stroke-linecap="%s" stroke-linejoin="%s" />' % [
		" ".join(subpaths), _stroke_attr(e, grad_id), _fmt_num(e.width * scale), _cap_str(e.cap), _join_str(e.join)]


## Dashed/multi-line stroke export: same base-points pipeline as `_sketchy_edge_svg` (sketch-
## perturbed if applicable — mirror reflection isn't available here either, see that function's
## comment), then per pass: `line_count` centered parallel offsets (StrokeRibbon.offset), each
## dash-split (DashSplitter.split), each resulting "on" segment emitted as a plain stroked `<path>`.
static func _ribbon_edge_svg(doc: AssetDocument, eid: int, e: EdgeData, pa: Vector2, pb: Vector2, offset: Vector2, grad_id: String = "") -> String:
	var scale := float(doc.px_per_cell)
	var base: PackedVector2Array
	if e.is_curved():
		var steps := clampi(int(pa.distance_to(pb) * scale / 6.0), 8, 64)
		base = e.sample(pa, pb, steps)
	else:
		base = PackedVector2Array([pa, pb])
	var line_count := maxi(1, e.line_count)
	var parts: Array[String] = []
	for pass_pts in SketchStroke.passes(base, e.roughness, e.bowing, e.sketch_passes, eid):
		var px_pts := PackedVector2Array()
		px_pts.resize(pass_pts.size())
		for i in pass_pts.size():
			var p := pass_pts[i]
			px_pts[i] = (p - offset) * scale
		for k in line_count:
			var offset_dist := (float(k) - float(line_count - 1) * 0.5) * e.line_gap
			var offset_pts := StrokeRibbon.offset(px_pts, offset_dist)
			for seg in DashSplitter.split(offset_pts, e.dash_length, e.dash_gap):
				parts.append(_polyline_stroke_svg(seg, e, scale, grad_id))
	return "\n".join(parts)


static func _polyline_stroke_svg(pts: PackedVector2Array, e: EdgeData, scale: float, grad_id: String = "") -> String:
	var parts: Array[String] = []
	for i in pts.size():
		var cmd := "M" if i == 0 else "L"
		parts.append("%s %s" % [cmd, _fmt_point(pts[i])])
	return '    <path d="%s" fill="none" %s stroke-width="%s" stroke-linecap="%s" />' % [
		" ".join(parts), _stroke_attr(e, grad_id), _fmt_num(e.width * scale), _cap_str(e.cap)]


static func _cap_str(cap: int) -> String:
	match cap:
		StrokeRibbon.Cap.BUTT:
			return "butt"
		StrokeRibbon.Cap.SQUARE:
			return "square"
		_:
			return "round"


static func _join_str(join: int) -> String:
	match join:
		StrokeRibbon.Join.MITER:
			return "miter"
		StrokeRibbon.Join.BEVEL:
			return "bevel"
		_:
			return "round"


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
