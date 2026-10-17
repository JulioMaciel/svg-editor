class_name PieceBuilder
extends RefCounted
## Builds a GRID asset from a PIECE SPEC: one layer per piece (hood, hair, face, cape, tunic...), one
## shape per path, left/right pairs as component masters with a flipped live instance. The spec is the
## editable source of a character and of its variants: change a palette slot or a path, rebuild.
## Pure -- it fills the AssetDocument it is given; storing it is tools/asset_gen.gd `build`.
## Docs: .claude/docs/ASSET_GENERATION.md "Grid piece assets".
##
## Spec (a Dictionary, normally parsed from JSON). Every coordinate is in REFERENCE PIXELS:
##   frame   {origin: [x, y], scale: N}   cell = (px - origin) / scale. Default scale 16.
##   palette {slot: "#rrggbb"}            a fill or outline written "@slot" resolves through it.
##   layers  [{name, parent?, pair?, shapes: [...]}]   bottom -> top; a parent is listed before its
##           children and nests one level. `pair: true` makes the layer the LEFT half of a symmetric
##           piece: a component master, plus a flipped instance mirrored about x = 0.
##   shape   {name, d, fill, outline?: {px, color?}}   `d` is SVG path data. The first subpath is the
##           outer ring; each further closed subpath is a hole.

const DEFAULT_SCALE := 16.0


## The state of one build: the doc being filled, the px -> cell map, the palette, the warnings so far.
class _Run extends RefCounted:
	var doc: AssetDocument
	var origin := Vector2.ZERO
	var scale := DEFAULT_SCALE
	var palette: Dictionary[String, Color] = {}
	var warnings := PackedStringArray()

	func to_cell(p: Vector2) -> Vector2:
		return (p - origin) / scale

	## A "#rrggbb" literal or an "@slot" palette reference. A bad value warns and draws magenta, so it
	## cannot pass unnoticed in the preview.
	func color_of(value: String, label: String) -> Color:
		if value.begins_with("@"):
			var slot := value.substr(1)
			if palette.has(slot):
				return palette[slot]
			warnings.append("%s: palette has no slot '%s'" % [label, slot])
		elif Color.html_is_valid(value):
			return Color.html(value)
		else:
			warnings.append("%s: '%s' is not a colour" % [label, value])
		return Color.MAGENTA


## Fills `doc` (a fresh AssetDocument: its own layer 0 becomes the spec's first top-level layer) from
## `spec` and returns every warning. A bad piece is skipped and reported, never half-built silently.
static func populate(doc: AssetDocument, spec: Dictionary) -> PackedStringArray:
	var run := _Run.new()
	run.doc = doc
	var frame: Dictionary = spec.get("frame", {})
	run.origin = _vec2(frame.get("origin", [0, 0]))
	run.scale = float(frame.get("scale", DEFAULT_SCALE))
	if run.scale <= 0.0:
		run.warnings.append("frame.scale must be > 0")
		return run.warnings
	var raw_palette: Dictionary = spec.get("palette", {})
	for slot in raw_palette:
		var hex := str(raw_palette[slot])
		if Color.html_is_valid(hex):
			run.palette[str(slot)] = Color.html(hex)
		else:
			run.warnings.append("palette slot '%s': '%s' is not a colour" % [slot, hex])
	doc.curved_faces = true
	var ids: Dictionary[String, int] = {}
	var first_top := true
	for raw_layer in spec.get("layers", []):
		var layer: Dictionary = raw_layer
		var name := str(layer.get("name", ""))
		if name.is_empty() or ids.has(name):
			run.warnings.append("layer name '%s' is empty or used twice; skipped" % name)
			continue
		var parent := str(layer.get("parent", ""))
		var lid := -1
		if parent.is_empty():
			if first_top:
				doc.layers.rename(0, name)
				lid = 0
				first_top = false
			else:
				lid = doc.layers.add(name)
		elif ids.has(parent):
			lid = doc.layers.add_sub_layer(ids[parent], name)
		else:
			run.warnings.append("layer '%s': parent '%s' must be an earlier layer" % [name, parent])
		if lid == -1:
			continue
		ids[name] = lid
		for raw_shape in layer.get("shapes", []):
			_add_shape(run, lid, raw_shape)
		if bool(layer.get("pair", false)):
			_make_pair(run, lid, name)
	ComponentOps.resync_instances(doc)
	return run.warnings


## A pair is a component master on the LEFT of x = 0 plus its live mirror. ComponentOps flips an
## instance about its master's own bbox, so an anchor of x = -bbox.max.x lands the reflection on the
## axis. Edits to the master then reach the mirror, as they do for a hand-made pair in the editor.
static func _make_pair(run: _Run, master: int, name: String) -> void:
	var doc := run.doc
	if doc.faces.ids_in_layer(master).is_empty():
		run.warnings.append("pair '%s' has no shapes; no mirror made" % name)
		return
	var box := _bounds(doc, master)
	if box.end.x > 0.001:
		run.warnings.append("pair '%s' reaches past x = 0; its mirror would overlap it" % name)
	doc.layers.set_side(master, "left")
	if not ComponentOps.set_component_master(doc, master, true):
		run.warnings.append("pair '%s' cannot be a component master" % name)
		return
	var inst := ComponentOps.add_instance(doc, master)
	if inst == -1:
		run.warnings.append("pair '%s': no mirror instance was made" % name)
		return
	doc.layers.rename(inst, name)
	doc.layers.set_side(inst, "right")
	ComponentOps.set_instance_flip(doc, inst, true)
	ComponentOps.set_instance_offset(doc, inst, Vector2(-box.end.x, box.position.y))
	ComponentOps.resync_instances(doc)


## One shape: its rings become one face (outer ring + hole rings), filled and optionally outlined.
## Returns the face id, or -1 when no ring survives.
static func _add_shape(run: _Run, layer: int, raw: Variant) -> int:
	if not (raw is Dictionary):
		run.warnings.append("a shape is not an object; skipped")
		return -1
	var shape: Dictionary = raw
	var name := str(shape.get("name", ""))
	var label := "'%s'" % name if not name.is_empty() else "unnamed shape"
	var subs := SvgPathParser.parse(str(shape.get("d", "")))
	if subs.is_empty():
		run.warnings.append("%s: no path data; skipped" % label)
		return -1
	var rings: Array[PackedInt32Array] = []
	for sp in subs:
		var ring := _ring(run, layer, sp, label)
		if not ring.is_empty():
			rings.append(ring)
	if rings.is_empty():
		return -1
	var fill := run.color_of(str(shape.get("fill", "")), label)
	var fid := run.doc.faces.add(rings[0], layer, fill)
	if rings.size() > 1:
		var holes: Array[PackedInt32Array] = []
		for k in range(1, rings.size()):
			holes.append(rings[k])
		run.doc.faces.set_holes(fid, holes)
	if shape.get("outline") is Dictionary:
		var od: Dictionary = shape["outline"]
		var color := run.color_of(str(od.get("color", "@outline")), label)
		run.doc.faces.set_outline(fid, float(od.get("px", 0.0)) / run.scale, color,
				FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.ROUND)
	if not name.is_empty():
		run.doc.faces.set_name(fid, ShapeNaming.dedupe_shape_sibling_name(run.doc, layer, fid, name))
	return fid


## One subpath as a closed ring of fresh grid vertices and edges. Corners snap to the 0.1 grid. A
## curved side becomes a CUBIC edge whose handles stay exact: they are stored as offsets from the
## SNAPPED endpoints, as SvgToGrid does. Sides the snap collapses to zero length are dropped, and
## their handles are kept on the point that stays.
static func _ring(run: _Run, layer: int, sp: SvgSubpath, label: String) -> PackedInt32Array:
	if not sp.closed:
		run.warnings.append("%s: an open subpath is closed for its fill" % label)
	# Handles are kept as ABSOLUTE cell positions, Vector2.INF meaning "no handle".
	var pts: Array[Vector2] = []
	var outs: Array[Vector2] = []
	var ins: Array[Vector2] = []
	for k in sp.size():
		var p: Vector2 = sp.anchors[k]
		var o: Vector2 = sp.out_handles[k]
		var h: Vector2 = sp.in_handles[k]
		pts.append(TopologyOps.snap_decimal(run.to_cell(p)))
		outs.append(run.to_cell(p + o) if o != Vector2.ZERO else Vector2.INF)
		ins.append(run.to_cell(p + h) if h != Vector2.ZERO else Vector2.INF)
	var cp: Array[Vector2] = []
	var co: Array[Vector2] = []
	var ci: Array[Vector2] = []
	for k in pts.size():
		if not cp.is_empty() and cp[-1] == pts[k]:
			if co[-1] == Vector2.INF:
				co[-1] = outs[k]
			continue
		cp.append(pts[k])
		co.append(outs[k])
		ci.append(ins[k])
	while cp.size() > 1 and cp[-1] == cp[0]:
		if ci[0] == Vector2.INF:
			ci[0] = ci[-1]
		cp.pop_back()
		co.pop_back()
		ci.pop_back()
	if cp.size() == 2 and (co[0] != Vector2.INF or ci[1] != Vector2.INF or co[1] != Vector2.INF or ci[0] != Vector2.INF):
		_pad_lens(cp, co, ci)
	if cp.size() < 3:
		run.warnings.append("%s: fewer than 3 corners after the 0.1 snap; subpath dropped" % label)
		return PackedInt32Array()
	var vids := PackedInt32Array()
	for p in cp:
		vids.append(run.doc.vertices.add(p))
	var m := cp.size()
	for k in m:
		var j := (k + 1) % m
		var eid := run.doc.edges.add(vids[k], vids[j], layer)
		if co[k] != Vector2.INF or ci[j] != Vector2.INF:
			var e: EdgeData = run.doc.edges.get_edge(eid)
			e.curve = EdgeData.CurveKind.CUBIC
			e.cp1 = (co[k] if co[k] != Vector2.INF else cp[k]) - cp[k]
			e.cp2 = (ci[j] if ci[j] != Vector2.INF else cp[j]) - cp[j]
	return vids


## Pads a two-anchor lens (two curved sides, no third corner) to three corners: the first side is split
## at t = 0.5, so its midpoint becomes a real corner and both halves keep the original curve. The same
## padding SvgGridPipeline applies. Works on the absolute-handle lists `_ring` builds.
static func _pad_lens(cp: Array[Vector2], co: Array[Vector2], ci: Array[Vector2]) -> void:
	var p0: Vector2 = cp[0]
	var p1: Vector2 = cp[1]
	var mid: Vector2
	var first_out := Vector2.INF
	var mid_in := Vector2.INF
	var mid_out := Vector2.INF
	var second_in := Vector2.INF
	if co[0] == Vector2.INF and ci[1] == Vector2.INF:
		mid = TopologyOps.snap_decimal((p0 + p1) * 0.5)
	else:
		var c1 := co[0] if co[0] != Vector2.INF else p0
		var c2 := ci[1] if ci[1] != Vector2.INF else p1
		var a := (p0 + c1) * 0.5
		var b := (c1 + c2) * 0.5
		var c := (c2 + p1) * 0.5
		var d := (a + b) * 0.5
		var e := (b + c) * 0.5
		mid = TopologyOps.snap_decimal((d + e) * 0.5)
		first_out = a
		mid_in = d
		mid_out = e
		second_in = c
	cp.assign([p0, mid, p1])
	co.assign([first_out, mid_out, co[1]])
	ci.assign([ci[0], mid_in, second_in])


## Tight box of every vertex on a layer's faces, rings and holes alike: min = position, max = end.
static func _bounds(doc: AssetDocument, layer: int) -> Rect2:
	var lo := Vector2.INF
	var hi := -Vector2.INF
	for fid in doc.faces.ids_in_layer(layer):
		for ring in doc.faces.get_face(fid).rings():
			for vid in ring:
				var p := doc.vertices.get_pos(vid)
				lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
				hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	return Rect2(lo, hi - lo)


static func _vec2(raw: Variant) -> Vector2:
	if raw is Array and raw.size() == 2:
		return Vector2(float(raw[0]), float(raw[1]))
	return Vector2.ZERO
