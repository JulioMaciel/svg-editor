class_name SvgExporter
extends RefCounted
## Pure AssetDocument -> SVG string. Straight faces/edges become <polygon>/<line> (integer pixel
## coordinates); a curved edge becomes a <path> ("Q"/"C" commands), and so does a face when
## doc.curved_faces is on (its boundary walked edge-by-edge, oriented to the loop direction).
## Grid cells scale to pixels by px_per_cell. Grouped per VISIBLE layer (bottom -> top) as
## <g inkscape:label>. No file IO here — a caller writes the string (see SvgWriter). Faces emit
## before edges within a layer so strokes paint over fills.

## `texture_library` (the game-wide Texturized-colors library, null by default) lets a border whose
## resolved stroke color matches a registered marker export as a filled ribbon polygon instead of a
## stroked line — see `_ribbon_edge_svg`. Omitted (null), export is byte-identical to before this
## parameter existed.
static func to_svg(doc: AssetDocument, texture_library: TextureLibrary = null) -> String:
	var size_px := doc.canvas_cells * doc.px_per_cell
	var lines: Array[String] = []
	lines.append('<?xml version="1.0" encoding="UTF-8"?>')
	lines.append('<svg xmlns="http://www.w3.org/2000/svg" xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape" width="%d" height="%d" viewBox="0 0 %d %d">' % [size_px, size_px, size_px, size_px])
	var defs := _gradient_defs(doc)
	if not defs.is_empty():
		lines.append(defs)
	for layer_id in doc.layers.order():
		var layer := doc.layers.get_layer(layer_id)
		if layer == null or not layer.visible:
			continue
		lines.append('  <g inkscape:groupmode="layer" id="layer%d" inkscape:label="%s">' % [layer_id, _escape(layer.name)])
		for fid in doc.faces.ids_in_layer(layer_id):
			lines.append(_face_svg(doc, doc.faces.get_face(fid), fid))
		for eid in doc.edges.ids_in_layer(layer_id):
			lines.append(_edge_svg(doc, eid, doc.edges.get_edge(eid), texture_library))
		lines.append('  </g>')
	lines.append('</svg>')
	return "\n".join(lines) + "\n"


## One `<linearGradient>`/`<radialGradient>` per gradient-filled face across all VISIBLE layers,
## wrapped in a single `<defs>` — omitted entirely (empty string) if no face has a gradient, so
## pre-feature documents export byte-identical SVG.
static func _gradient_defs(doc: AssetDocument) -> String:
	var defs: Array[String] = []
	for layer_id in doc.layers.order():
		var layer := doc.layers.get_layer(layer_id)
		if layer == null or not layer.visible:
			continue
		for fid in doc.faces.ids_in_layer(layer_id):
			var f := doc.faces.get_face(fid)
			if f.gradient != null:
				defs.append(_gradient_def_svg(doc, fid, f.gradient))
	if defs.is_empty():
		return ""
	return "  <defs>\n" + "\n".join(defs) + "\n  </defs>"


static func _gradient_def_svg(doc: AssetDocument, fid: int, fg: FaceGradient) -> String:
	var scale := float(doc.px_per_cell)
	var stop_lines: Array[String] = []
	for s in fg.stops:
		stop_lines.append('      <stop offset="%s" stop-color="%s" stop-opacity="%s" />' % [_fmt_num(s.offset), _rgb(s.color), _alpha(s.color)])
	var stops := "\n".join(stop_lines)
	if fg.kind == FaceGradient.Kind.RADIAL:
		var radius := fg.p0.distance_to(fg.p1) * scale
		return '    <radialGradient id="grad%d" gradientUnits="userSpaceOnUse" cx="%s" cy="%s" r="%s">\n%s\n    </radialGradient>' % [
			fid, _fmt_num(fg.p0.x * scale), _fmt_num(fg.p0.y * scale), _fmt_num(radius), stops]
	return '    <linearGradient id="grad%d" gradientUnits="userSpaceOnUse" x1="%s" y1="%s" x2="%s" y2="%s">\n%s\n    </linearGradient>' % [
		fid, _fmt_num(fg.p0.x * scale), _fmt_num(fg.p0.y * scale), _fmt_num(fg.p1.x * scale), _fmt_num(fg.p1.y * scale), stops]


static func _face_svg(doc: AssetDocument, f: FaceData, fid: int) -> String:
	if doc.curved_faces:
		return _curved_face_svg(doc, f, fid)
	var pts: Array[String] = []
	for vid in f.loop:
		var p := doc.vertices.get_pos(vid)
		pts.append("%d,%d" % [p.x * doc.px_per_cell, p.y * doc.px_per_cell])
	if f.gradient != null:
		return '    <polygon points="%s" fill="url(#grad%d)" />' % [" ".join(pts), fid]
	return '    <polygon points="%s" fill="%s" fill-opacity="%s" />' % [" ".join(pts), _rgb(f.fill), _alpha(f.fill)]


## Faces, traced as a closed `<path>` instead of a `<polygon>`: each side uses its boundary edge's
## own command (straight "L" or a bowed "Q"/"C"), oriented to match the loop's walk direction, so
## a curved edge's bulge appears in the fill too. Falls back to a straight "L" for a loop side with
## no matching edge (shouldn't happen for app-authored shapes, but keeps this defensive).
static func _curved_face_svg(doc: AssetDocument, f: FaceData, fid: int) -> String:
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
	if f.gradient != null:
		return '    <path d="%s" fill="url(#grad%d)" />' % [" ".join(parts), fid]
	return '    <path d="%s" fill="%s" fill-opacity="%s" />' % [" ".join(parts), _rgb(f.fill), _alpha(f.fill)]


static func _edge_svg(doc: AssetDocument, eid: int, e: EdgeData, texture_library: TextureLibrary) -> String:
	var a := doc.vertices.get_pos(e.a)
	var b := doc.vertices.get_pos(e.b)
	var recipe: TextureRecipe = texture_library.recipe_for_color(e.stroke) if texture_library != null else null
	if e.is_dashed() or e.is_multi_line() or recipe != null:
		return _ribbon_edge_svg(doc, eid, e, Vector2(a), Vector2(b), recipe)
	if e.is_sketchy():
		return _sketchy_edge_svg(doc, eid, e, Vector2(a), Vector2(b))
	if e.is_curved():
		var tail := e.svg_tail(Vector2(a), Vector2(b), float(doc.px_per_cell))
		return '    <path d="M %d,%d %s" fill="none" stroke="%s" stroke-opacity="%s" stroke-width="%d" stroke-linecap="%s" />' % [
			a.x * doc.px_per_cell, a.y * doc.px_per_cell, tail,
			_rgb(e.stroke), _alpha(e.stroke), e.width, _cap_str(e.cap)]
	return '    <line x1="%d" y1="%d" x2="%d" y2="%d" stroke="%s" stroke-opacity="%s" stroke-width="%d" stroke-linecap="%s" />' % [
		a.x * doc.px_per_cell, a.y * doc.px_per_cell,
		b.x * doc.px_per_cell, b.y * doc.px_per_cell,
		_rgb(e.stroke), _alpha(e.stroke), e.width, _cap_str(e.cap)]


## Hand-drawn variant: builds the same base grid-cell points the smooth path would use (straight
## chord, or a curve sampled at the same px-per-cell-driven density CanvasView uses on screen),
## perturbs them via SketchStroke, and emits one multi-subpath `<path>` (one "M…L…" run per pass —
## `sketch_passes > 1` reads as a doubled, sketchy stroke). Seeded by `eid` so the export matches
## CanvasView's on-screen preview exactly; this is plain geometry, so it survives Godot's thorvg
## rasterization into the game texture same as any other stroke. Mirror mode: a slave edge
## (`e.mirror_of != -1`) emits the master's own computed wobble, reflected across the axis, instead
## of an independently-random one — see CanvasView._draw_sketchy_edge, which mirrors this exactly.
static func _sketchy_edge_svg(doc: AssetDocument, eid: int, e: EdgeData, pa: Vector2, pb: Vector2) -> String:
	var scale := float(doc.px_per_cell)
	var source_e := e
	var source_id := eid
	var source_pa := pa
	var source_pb := pb
	var reflect := false
	if doc.mirror_on and e.mirror_of != -1:
		var master := doc.edges.get_edge(e.mirror_of)
		if master != null:
			source_e = master
			source_id = e.mirror_of
			source_pa = Vector2(doc.vertices.get_pos(master.a))
			source_pb = Vector2(doc.vertices.get_pos(master.b))
			reflect = true
	var base: PackedVector2Array
	if source_e.is_curved():
		var steps := clampi(int(source_pa.distance_to(source_pb) * scale / 6.0), 8, 64)
		base = source_e.sample(source_pa, source_pb, steps)
	else:
		base = PackedVector2Array([source_pa, source_pb])
	var axis := float(doc.canvas_cells / 2)
	var subpaths: Array[String] = []
	for pass_pts in SketchStroke.passes(base, source_e.roughness, source_e.bowing, source_e.sketch_passes, source_id):
		var parts: Array[String] = []
		for i in pass_pts.size():
			var p := pass_pts[i]
			if reflect:
				p = Vector2(2.0 * axis - p.x, p.y)
			var cmd := "M" if i == 0 else "L"
			parts.append("%s %s" % [cmd, _fmt_point(p * scale)])
		subpaths.append(" ".join(parts))
	return '    <path d="%s" fill="none" stroke="%s" stroke-opacity="%s" stroke-width="%d" stroke-linecap="%s" stroke-linejoin="%s" />' % [
		" ".join(subpaths), _rgb(e.stroke), _alpha(e.stroke), e.width, _cap_str(e.cap), _join_str(e.join)]


## Dashed / multi-line / marker-textured stroke export: same base-points pipeline as
## `_sketchy_edge_svg` (sketch-perturbed if applicable, same mirror-reflection handling), then per
## pass: `line_count` centered parallel offsets (StrokeRibbon.offset), each dash-split
## (DashSplitter.split), each resulting "on" segment emitted either as a plain stroked `<path>` or —
## when `recipe` is non-null (the resolved stroke color matches a registered texture marker) — a
## filled `<polygon>` whose fill is that literal marker color, mirroring `_face_svg`'s own
## literal-marker-fill pattern exactly: no shader/export-contract code is needed here, since the
## already-shipped `textures.gdshader` matches by rasterized pixel color regardless of whether that
## pixel came from a face or a border ribbon.
static func _ribbon_edge_svg(doc: AssetDocument, eid: int, e: EdgeData, pa: Vector2, pb: Vector2, recipe: TextureRecipe) -> String:
	var scale := float(doc.px_per_cell)
	var source_e := e
	var source_id := eid
	var source_pa := pa
	var source_pb := pb
	var reflect := false
	if doc.mirror_on and e.mirror_of != -1:
		var master := doc.edges.get_edge(e.mirror_of)
		if master != null:
			source_e = master
			source_id = e.mirror_of
			source_pa = Vector2(doc.vertices.get_pos(master.a))
			source_pb = Vector2(doc.vertices.get_pos(master.b))
			reflect = true
	var base: PackedVector2Array
	if source_e.is_curved():
		var steps := clampi(int(source_pa.distance_to(source_pb) * scale / 6.0), 8, 64)
		base = source_e.sample(source_pa, source_pb, steps)
	else:
		base = PackedVector2Array([source_pa, source_pb])
	var axis := float(doc.canvas_cells / 2)
	var line_count := maxi(1, e.line_count)
	var parts: Array[String] = []
	for pass_pts in SketchStroke.passes(base, source_e.roughness, source_e.bowing, source_e.sketch_passes, source_id):
		var px_pts := PackedVector2Array()
		px_pts.resize(pass_pts.size())
		for i in pass_pts.size():
			var p := pass_pts[i]
			if reflect:
				p = Vector2(2.0 * axis - p.x, p.y)
			px_pts[i] = p * scale
		for k in line_count:
			var offset_dist := (float(k) - float(line_count - 1) * 0.5) * e.line_gap
			var offset_pts := StrokeRibbon.offset(px_pts, offset_dist)
			for seg in DashSplitter.split(offset_pts, e.dash_length, e.dash_gap):
				if recipe != null:
					var poly := StrokeRibbon.build_polygon(seg, float(e.width), e.cap, e.join)
					if poly.size() >= 3:
						parts.append(_polygon_svg(poly, e.stroke))
				else:
					parts.append(_polyline_stroke_svg(seg, e))
	return "\n".join(parts)


static func _polygon_svg(poly: PackedVector2Array, color: Color) -> String:
	var pts: Array[String] = []
	for p in poly:
		pts.append(_fmt_point(p))
	return '    <polygon points="%s" fill="%s" fill-opacity="%s" />' % [" ".join(pts), _rgb(color), _alpha(color)]


static func _polyline_stroke_svg(pts: PackedVector2Array, e: EdgeData) -> String:
	var parts: Array[String] = []
	for i in pts.size():
		var cmd := "M" if i == 0 else "L"
		parts.append("%s %s" % [cmd, _fmt_point(pts[i])])
	return '    <path d="%s" fill="none" stroke="%s" stroke-opacity="%s" stroke-width="%d" stroke-linecap="%s" />' % [
		" ".join(parts), _rgb(e.stroke), _alpha(e.stroke), e.width, _cap_str(e.cap)]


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
