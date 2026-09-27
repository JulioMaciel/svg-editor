class_name SelectionReport
extends RefCounted
## Plain-text report of the current selection for the StatusBar "Log to Clipboard" button -- the
## user pastes it to Claude to point at the exact elements to check. Asset + tool/mode header, then
## every selected element's id and full path (ElementPaths), plus the fields a bug hunt needs:
## positions, off-grid, coincident twins, owners, paint, flags. Pure, no UI; the shell puts the
## string on the OS clipboard. See .claude/docs/SESSION_LOG.md "Log to Clipboard".
##
## Mode-aware: the Edit mode's own unit (vertex / edge / curve / face / shape / layer) gets one detail
## row per element, every other selected kind a compact id list -- a Shape-mode selection holds the
## whole component's vertices and edges too, and one row per vertex there would bury the shapes.

const MAX_DETAIL := 200  # detail rows per section
const MAX_IDS := 500  # ids per compact id list
const MAX_LOOP_IDS := 64  # vertex ids shown per face loop / line chain
const MAX_OWNERS := 8  # owner refs shown per vertex/edge


## What the report needs from outside the document -- filled by the shell.
class Info extends RefCounted:
	var timestamp: String = ""
	var asset_key: String = ""
	var store_path: String = ""
	var tool_label: String = ""
	var edit_mode: int = -1  # EditTool.Mode; -1 when the Edit tool is not the active tool
	var active_layer: int = -1
	var panel_layer_ids: Array[int] = []  # Layers-panel row selection (edit focus, not SelectionModel)
	var orphan_vertices: Array[int] = []
	var orphan_edges: Array[int] = []
	var session_log: String = ""


# --- Grid kind ----------------------------------------------------------------------------------

static func build(doc: AssetDocument, sel: SelectionModel, info: Info) -> String:
	var paths := ElementPaths.new(doc)
	var verts := _sorted(sel.of_kind(SelectionModel.Kind.VERTEX))
	var edges := _sorted(sel.of_kind(SelectionModel.Kind.EDGE))
	var faces := _sorted(sel.of_kind(SelectionModel.Kind.FACE))
	var lines := _sorted(sel.of_kind(SelectionModel.Kind.LINE))
	var out := PackedStringArray()
	_header(out, doc, info)
	out.append("tool: %s · active layer: %s" % [info.tool_label, _layer_ref(doc, info.active_layer)])
	out.append("session log: %s" % (info.session_log if not info.session_log.is_empty() else "off"))
	out.append("selected: " + summary(doc, sel, info.panel_layer_ids))
	var unit := _unit(info.edit_mode, verts, edges, faces)
	match unit:
		EditTool.Mode.VERTEX:
			_vertex_rows(out, doc, paths, verts, info)
		EditTool.Mode.EDGE, EditTool.Mode.CURVE:
			_edge_rows(out, doc, paths, edges, info, unit == EditTool.Mode.CURVE)
		EditTool.Mode.FACE:
			_face_rows(out, doc, paths, faces)
		EditTool.Mode.SHAPE:
			_shape_rows(out, doc, paths, faces)
		EditTool.Mode.LAYER:
			_layer_rows(out, doc, paths, _selected_layers(doc, edges, faces, lines, info.panel_layer_ids), faces, "layers")
	if unit != EditTool.Mode.FACE:
		_id_list(out, "faces", "f", faces)
	if unit != EditTool.Mode.EDGE and unit != EditTool.Mode.CURVE:
		_id_list(out, "edges", "e", edges)
	if unit != EditTool.Mode.VERTEX:
		_id_list(out, "vertices", "v", verts)
	_line_rows(out, doc, paths, lines)
	if unit != EditTool.Mode.LAYER and not info.panel_layer_ids.is_empty():
		_layer_rows(out, doc, paths, _sorted(info.panel_layer_ids), faces, "layers-panel selection")
	return "\n".join(out) + "\n"


## One-line count summary ("2 shapes · 3 faces · 24 edges · 24 vertices") -- the report's
## `selected:` line, reused by the shell for the status bar and the session-log line.
static func summary(doc: AssetDocument, sel: SelectionModel, panel_layer_ids: Array[int] = []) -> String:
	var faces := sel.of_kind(SelectionModel.Kind.FACE)
	var seeds: Dictionary[int, bool] = {}
	for fid in faces:
		seeds[TopologyOps.compound_primary(doc, fid)] = true
	var bits := PackedStringArray()
	_count(bits, seeds.size(), "shape", "shapes")
	_count(bits, faces.size(), "face", "faces")
	_count(bits, sel.of_kind(SelectionModel.Kind.EDGE).size(), "edge", "edges")
	_count(bits, sel.of_kind(SelectionModel.Kind.VERTEX).size(), "vertex", "vertices")
	_count(bits, sel.of_kind(SelectionModel.Kind.LINE).size(), "line", "lines")
	_count(bits, panel_layer_ids.size(), "panel layer", "panel layers")
	return "nothing" if bits.is_empty() else " · ".join(bits)


## The Edit mode's own unit; outside the Edit tool, the richest kind present.
static func _unit(edit_mode: int, verts: Array[int], edges: Array[int], faces: Array[int]) -> int:
	if edit_mode != -1:
		return edit_mode
	if not faces.is_empty():
		return EditTool.Mode.SHAPE
	if not edges.is_empty():
		return EditTool.Mode.EDGE
	return EditTool.Mode.VERTEX


static func _header(out: PackedStringArray, doc: AssetDocument, info: Info) -> void:
	out.append("[svg-editor selection] %s" % info.timestamp)
	var bits := PackedStringArray(["asset: %s" % info.asset_key, "svg" if doc.is_svg() else "grid",
		"px_per_cell %d" % doc.px_per_cell])
	if not doc.is_svg():
		bits.append("tile_period %d%s" % [doc.tile_period, " (freeform)" if doc.is_freeform() else ""])
	if not doc.render_category.is_empty():
		bits.append("category %s" % doc.render_category)
	bits.append("store %s" % info.store_path)
	out.append(" · ".join(bits))


static func _vertex_rows(out: PackedStringArray, doc: AssetDocument, paths: ElementPaths, verts: Array[int], info: Info) -> void:
	if verts.is_empty():
		return
	out.append("## vertices (%d)" % verts.size())
	var twins := _coincident(doc, verts)
	var orphans := _as_set(info.orphan_vertices)
	for i in mini(verts.size(), MAX_DETAIL):
		var vid := verts[i]
		if not doc.vertices.has(vid):
			out.append("- v%d (missing)" % vid)
			continue
		var p := doc.vertices.get_pos(vid)
		var bits := PackedStringArray(["v%d %s" % [vid, _vec(p)]])
		if _off_grid(p):
			bits.append("off 0.1 grid")
		var tw: PackedInt32Array = twins.get(_pos_key(p), PackedInt32Array())
		var others := PackedInt32Array()
		for t in tw:
			if t != vid:
				others.append(t)
		if not others.is_empty():
			bits.append("coincident " + _ids("v", others, MAX_OWNERS))
		bits.append("faces " + _face_refs(paths, _sorted(doc.faces.using_vertex(vid))))
		var owner_lines := _sorted(doc.lines.using_vertex(vid))
		if not owner_lines.is_empty():
			bits.append("lines " + _line_refs(paths, owner_lines))
		if orphans.has(vid):
			bits.append("orphan")
		if doc.vertices.has_color(vid):
			bits.append("colour " + _col(doc.vertices.get_color(vid)))
		out.append("- " + " · ".join(bits))
	_more(out, verts.size())


static func _edge_rows(out: PackedStringArray, doc: AssetDocument, paths: ElementPaths, edges: Array[int], info: Info, curves: bool) -> void:
	if edges.is_empty():
		return
	out.append("## %s (%d)" % ["curves" if curves else "edges", edges.size()])
	var orphans := _as_set(info.orphan_edges)
	for i in mini(edges.size(), MAX_DETAIL):
		var eid := edges[i]
		var e := doc.edges.get_edge(eid)
		if e == null:
			out.append("- e%d (missing)" % eid)
			continue
		var pa := doc.vertices.get_pos(e.a)
		var pb := doc.vertices.get_pos(e.b)
		var bits := PackedStringArray(["e%d v%d %s → v%d %s" % [eid, e.a, _vec(pa), e.b, _vec(pb)],
			_enum_name(EdgeData.CurveKind.keys(), e.curve)])
		if curves and e.curve != EdgeData.CurveKind.STRAIGHT:
			var cps := "cp1 %s" % _vec(e.cp1)
			if not e.extra_cp1.is_empty():
				cps += " +%d extra" % e.extra_cp1.size()
			if e.curve == EdgeData.CurveKind.CUBIC:
				cps += ", cp2 %s" % _vec(e.cp2)
				if not e.extra_cp2.is_empty():
					cps += " +%d extra" % e.extra_cp2.size()
			bits.append(cps)
		bits.append("layer " + _layer_ref(doc, e.layer))
		var owners := _faces_on_edge(doc, e)
		bits.append("faces %d: %s" % [owners.size(), _face_refs(paths, owners)])
		var owner_lines := _lines_on_edge(doc, e)
		if not owner_lines.is_empty():
			bits.append("lines " + _line_refs(paths, owner_lines))
		if e.hidden:
			bits.append("hidden")
		if e.border_authored:
			bits.append("border authored")
		if not e.name.is_empty():
			bits.append("name \"%s\"" % e.name)
		if orphans.has(eid):
			bits.append("orphan")
		out.append("- " + " · ".join(bits))
	_more(out, edges.size())


static func _face_rows(out: PackedStringArray, doc: AssetDocument, paths: ElementPaths, faces: Array[int]) -> void:
	if faces.is_empty():
		return
	out.append("## faces (%d)" % faces.size())
	for i in mini(faces.size(), MAX_DETAIL):
		var fid := faces[i]
		var f := doc.faces.get_face(fid)
		if f == null:
			out.append("- f%d (missing)" % fid)
			continue
		var bits := PackedStringArray(["f%d %s" % [fid, paths.shape_path(fid)]])
		if f.part_of != -1:
			bits.append("part of f%d" % f.part_of)
		bits.append("layer L%d" % f.layer)
		bits.append("loop %d [%s]" % [f.loop.size(), _ids("v", f.loop, MAX_LOOP_IDS)])
		bits.append("bbox " + _bbox(doc, f.loop))
		_paint(bits, f)
		_face_flags(bits, f)
		out.append("- " + " · ".join(bits))
	_more(out, faces.size())


## Selected faces grouped into shapes by their compound primary -- one row per shape.
static func _shape_rows(out: PackedStringArray, doc: AssetDocument, paths: ElementPaths, faces: Array[int]) -> void:
	if faces.is_empty():
		return
	var parts := TopologyOps.parts_by_primary(doc)
	var borders := TopologyOps.borders_by_parent(doc)
	var selected := _as_set(faces)
	var seeds: Array[int] = []
	var seen: Dictionary[int, bool] = {}
	for fid in faces:
		var seed_id := TopologyOps.compound_primary(doc, fid)
		if not seen.has(seed_id):
			seen[seed_id] = true
			seeds.append(seed_id)
	seeds.sort()
	out.append("## shapes (%d)" % seeds.size())
	for i in mini(seeds.size(), MAX_DETAIL):
		var seed_id := seeds[i]
		var f := doc.faces.get_face(seed_id)
		if f == null:
			out.append("- f%d (missing)" % seed_id)
			continue
		var members: Array[int] = [seed_id]
		for pid in (parts.get(seed_id, []) as Array):
			members.append(int(pid))
		var loop_all := PackedInt32Array()
		var picked := 0
		for m in members:
			var mf := doc.faces.get_face(m)
			if mf != null:
				loop_all.append_array(mf.loop)
			if selected.has(m):
				picked += 1
		var bits := PackedStringArray([paths.shape_path(seed_id), "seed f%d" % seed_id])
		if members.size() > 1:
			bits.append("parts " + _ids("f", PackedInt32Array(members.slice(1)), MAX_OWNERS))
		if picked < members.size():
			bits.append("partial %d/%d faces selected" % [picked, members.size()])
		bits.append("layer L%d" % f.layer)
		bits.append("%d verts" % _as_set(Array(loop_all)).size())
		bits.append("bbox " + _bbox(doc, loop_all))
		_paint(bits, f)
		var border_id: int = borders.get(seed_id, -1)
		if border_id != -1:
			bits.append("border f%d" % border_id)
		_face_flags(bits, f)
		out.append("- " + " · ".join(bits))
	_more(out, seeds.size())


static func _layer_rows(out: PackedStringArray, doc: AssetDocument, paths: ElementPaths, layer_ids: Array[int], faces: Array[int], title: String) -> void:
	if layer_ids.is_empty():
		return
	out.append("## %s (%d)" % [title, layer_ids.size()])
	var parts := TopologyOps.parts_by_primary(doc)
	for i in mini(layer_ids.size(), MAX_DETAIL):
		var lid := layer_ids[i]
		var l := doc.layers.get_layer(lid)
		if l == null:
			out.append("- L%d (missing)" % lid)
			continue
		var bits := PackedStringArray(["L%d %s" % [lid, ElementPaths.layer_path(doc, lid)]])
		if l.parent_id != -1:
			bits.append("sub of " + _layer_ref(doc, l.parent_id))
		bits.append("z %d/%d" % [doc.layers.index_of(lid), doc.layers.count()])
		if not doc.layers.is_visible(lid):
			bits.append("hidden")
		if doc.layers.is_locked(lid):
			bits.append("locked")
		if not is_equal_approx(l.opacity, 1.0):
			bits.append("opacity %s" % _num(l.opacity))
		bits.append("%d shapes" % TopologyOps.layer_shapes_using(doc, lid, parts).size())
		var n_lines := doc.lines.ids_in_layer(lid).size()
		if n_lines > 0:
			bits.append("%d lines" % n_lines)
		var n_subs := doc.layers.children_of(lid).size()
		if n_subs > 0:
			bits.append("%d sub-layers" % n_subs)
		if _has_layer_border(doc, lid):
			bits.append("layer border %spx %s" % [_num(l.border_width_px), _col(l.border_color)])
		if l.component_master:
			bits.append("component")
		if l.instance_of != -1:
			bits.append("instance of L%d%s" % [l.instance_of, " unlocked" if l.instance_unlocked else ""])
		elif l.instance_root != -1:
			bits.append("in instance tree L%d" % l.instance_root)
		out.append("- " + " · ".join(bits))
		var on_layer := PackedStringArray()
		var seen: Dictionary[int, bool] = {}
		for fid in faces:
			var f := doc.faces.get_face(fid)
			if f == null or f.layer != lid:
				continue
			var seed_id := TopologyOps.compound_primary(doc, fid)
			if seen.has(seed_id):
				continue
			seen[seed_id] = true
			on_layer.append("f%d %s" % [seed_id, paths.shape_path(seed_id)])
		if not on_layer.is_empty():
			var shown := on_layer.slice(0, MAX_OWNERS)
			var tail := " … %d more" % (on_layer.size() - MAX_OWNERS) if on_layer.size() > MAX_OWNERS else ""
			out.append("  selected shapes: " + ", ".join(shown) + tail)
	_more(out, layer_ids.size())


static func _line_rows(out: PackedStringArray, doc: AssetDocument, paths: ElementPaths, lines: Array[int]) -> void:
	if lines.is_empty():
		return
	out.append("## lines (%d)" % lines.size())
	for i in mini(lines.size(), MAX_DETAIL):
		var lid := lines[i]
		var l := doc.lines.get_line(lid)
		if l == null:
			out.append("- ln%d (missing)" % lid)
			continue
		var bits := PackedStringArray(["ln%d %s" % [lid, paths.line_path(lid)], "layer L%d" % l.layer,
			"chain %d [%s]" % [l.chain.size(), _ids("v", l.chain, MAX_LOOP_IDS)],
			"stroke %s %s %s %s" % [_num(l.stroke_width), _col(l.stroke_color),
				_enum_name(FaceData.StrokeJoin.keys(), l.stroke_join), _enum_name(LineData.LineCap.keys(), l.stroke_cap)]])
		if l.hidden:
			bits.append("hidden")
		out.append("- " + " · ".join(bits))
	_more(out, lines.size())


## Layer mode's layers: every layer owning a selected face, edge or Line, plus the Layers-panel rows.
static func _selected_layers(doc: AssetDocument, edges: Array[int], faces: Array[int], lines: Array[int], panel: Array[int]) -> Array[int]:
	var found: Dictionary[int, bool] = {}
	for fid in faces:
		var f := doc.faces.get_face(fid)
		if f != null:
			found[f.layer] = true
	for eid in edges:
		var e := doc.edges.get_edge(eid)
		if e != null:
			found[e.layer] = true
	for lid in lines:
		var l := doc.lines.get_line(lid)
		if l != null:
			found[l.layer] = true
	for lid in panel:
		found[lid] = true
	var out: Array[int] = []
	for lid in found:
		out.append(lid)
	out.sort()
	return out


static func _paint(bits: PackedStringArray, f: FaceData) -> void:
	if f.gradient != null:
		bits.append("gradient %s %d stops" % [_enum_name(FaceGradient.Kind.keys(), f.gradient.kind), f.gradient.stops.size()])
	else:
		bits.append("fill " + _col(f.fill))
	if f.pattern_recipe != -1:
		bits.append("pattern r%d" % f.pattern_recipe)
	if f.stroke_width > 0.0:
		bits.append("stroke %s %s %s %s" % [_num(f.stroke_width), _col(f.stroke_color),
			_enum_name(FaceData.StrokeAlign.keys(), f.stroke_align), _enum_name(FaceData.StrokeJoin.keys(), f.stroke_join)])


static func _face_flags(bits: PackedStringArray, f: FaceData) -> void:
	if f.hidden:
		bits.append("hidden")
	if f.border_of != -1:
		bits.append("border of f%d" % f.border_of)
	if f.layer_border:
		bits.append("layer border")
	if f.tint_target:
		bits.append("tint target")
	if f.use_parent_name:
		bits.append("use parent name")
	if f.component_master:
		bits.append("component")
	if f.instance_of != -1:
		bits.append("instance of f%d%s" % [f.instance_of, " unlocked" if f.instance_unlocked else ""])


## Faces whose loop runs along `e` (its endpoints adjacent in the loop, either direction).
static func _faces_on_edge(doc: AssetDocument, e: EdgeData) -> Array[int]:
	var out: Array[int] = []
	for fid in doc.faces.using_vertex(e.a):
		if _adjacent(doc.faces.get_face(fid).loop, e.a, e.b, true):
			out.append(fid)
	out.sort()
	return out


static func _lines_on_edge(doc: AssetDocument, e: EdgeData) -> Array[int]:
	var out: Array[int] = []
	for lid in doc.lines.using_vertex(e.a):
		if _adjacent(doc.lines.get_line(lid).chain, e.a, e.b, false):
			out.append(lid)
	out.sort()
	return out


static func _adjacent(ring: PackedInt32Array, a: int, b: int, closed: bool) -> bool:
	var n := ring.size()
	var last := n if closed else n - 1
	for i in last:
		var p := ring[i]
		var q := ring[(i + 1) % n]
		if (p == a and q == b) or (p == b and q == a):
			return true
	return false


static func _has_layer_border(doc: AssetDocument, layer_id: int) -> bool:
	for fid in doc.faces.ids_in_layer(layer_id):
		if doc.faces.get_face(fid).layer_border:
			return true
	return false


## Every document vertex sharing a position with one of `verts` (rounded to 1e-4 -- seam twins and
## stacked duplicates), keyed by `_pos_key`. One pass over the store.
static func _coincident(doc: AssetDocument, verts: Array[int]) -> Dictionary[Vector2i, PackedInt32Array]:
	var out: Dictionary[Vector2i, PackedInt32Array] = {}
	for vid in verts:
		if doc.vertices.has(vid):
			out[_pos_key(doc.vertices.get_pos(vid))] = PackedInt32Array()
	if out.is_empty():
		return out
	var ids := doc.vertices.ids()
	ids.sort()
	for vid in ids:
		var key := _pos_key(doc.vertices.get_pos(vid))
		if out.has(key):
			var bucket: PackedInt32Array = out[key]
			bucket.append(vid)
			out[key] = bucket
	return out


static func _pos_key(p: Vector2) -> Vector2i:
	return Vector2i(roundi(p.x * 10000.0), roundi(p.y * 10000.0))


static func _off_grid(p: Vector2) -> bool:
	return not is_equal_approx(p.x * 10.0, roundf(p.x * 10.0)) or not is_equal_approx(p.y * 10.0, roundf(p.y * 10.0))


# --- SVG kind -----------------------------------------------------------------------------------

static func build_svg(doc: AssetDocument, sel: SvgSelection, info: Info) -> String:
	var out := PackedStringArray()
	_header(out, doc, info)
	out.append("tool: %s" % info.tool_label)
	out.append("session log: %s" % (info.session_log if not info.session_log.is_empty() else "off"))
	out.append("selected: " + svg_summary(sel))
	var tree := doc.svg
	var ids: Array[int] = []
	for id in sel.ids():
		ids.append(id)
	ids.sort()
	if not ids.is_empty():
		out.append("## nodes (%d)" % ids.size())
		for i in mini(ids.size(), MAX_DETAIL):
			out.append("- " + _svg_node_row(tree, ids[i]))
		_more(out, ids.size())
	if sel.anchor_node != -1 and sel.anchor_count() > 0:
		var n: SvgNode = tree.get_node(sel.anchor_node) if tree != null else null
		out.append("## anchors on n%d %s (%d)" % [sel.anchor_node, _svg_path(tree, sel.anchor_node), sel.anchor_count()])
		var keys: Array[int] = []
		for k in sel.anchor_keys():
			keys.append(k)
		keys.sort()
		var xf := tree.world_transform(sel.anchor_node) if tree != null else Transform2D.IDENTITY
		for i in mini(keys.size(), MAX_DETAIL):
			var sp := SvgSelection.anchor_subpath(keys[i])
			var ai := SvgSelection.anchor_index(keys[i])
			var row := "- sp%d:a%d" % [sp, ai]
			if n != null and sp < n.subpaths.size() and ai < n.subpaths[sp].anchors.size():
				var p := n.subpaths[sp].anchors[ai]
				row += " %s · world %s" % [_vec(p), _vec(xf * p)]
			else:
				row += " (missing)"
			out.append(row)
		_more(out, keys.size())
	return "\n".join(out) + "\n"


static func svg_summary(sel: SvgSelection) -> String:
	var bits := PackedStringArray()
	_count(bits, sel.count(), "node", "nodes")
	_count(bits, sel.anchor_count(), "anchor", "anchors")
	return "nothing" if bits.is_empty() else " · ".join(bits)


static func _svg_node_row(tree: SvgTree, id: int) -> String:
	var n: SvgNode = tree.get_node(id) if tree != null else null
	if n == null:
		return "n%d (missing)" % id
	var bits := PackedStringArray(["n%d %s" % [id, _svg_path(tree, id)], _enum_name(SvgNode.Kind.keys(), n.kind)])
	if n.kind == SvgNode.Kind.GROUP:
		bits.append("%d children" % n.children.size())
	else:
		var anchors := 0
		for sp in n.subpaths:
			anchors += sp.anchors.size()
		bits.append("%d subpaths" % n.subpaths.size())
		bits.append("%d anchors" % anchors)
		if n.gradient != null:
			bits.append("gradient %s %d stops" % [_enum_name(FaceGradient.Kind.keys(), n.gradient.kind), n.gradient.stops.size()])
		else:
			bits.append("fill " + ("none" if n.fill_none else _col(n.fill)))
		bits.append("stroke " + ("none" if n.stroke_none else "%s %s" % [_num(n.stroke_width), _col(n.stroke)]))
	if not n.visible:
		bits.append("hidden")
	if n.locked:
		bits.append("locked")
	if not is_equal_approx(n.opacity, 1.0):
		bits.append("opacity %s" % _num(n.opacity))
	if n.tint_target:
		bits.append("tint target")
	return " · ".join(bits)


## `Root/Group/path_2` -- names up the parent chain, unnamed nodes as the tree panel shows them.
static func _svg_path(tree: SvgTree, id: int) -> String:
	var segs := PackedStringArray()
	var cur := id
	while cur != -1 and tree != null and segs.size() < 64:
		var n := tree.get_node(cur)
		if n == null:
			break
		segs.append(n.name if not n.name.is_empty() else ("Group" if n.kind == SvgNode.Kind.GROUP else "Path"))
		cur = n.parent_id
	segs.reverse()
	return "/".join(segs)


# --- Formatting ---------------------------------------------------------------------------------

## Up to 6 decimals, whole numbers bare ("3", not "3.0") -- float noise down to 1e-6 stays visible.
static func _num(x: float) -> String:
	return String.num(x, 6).trim_suffix(".0")


static func _vec(p: Vector2) -> String:
	return "(%s, %s)" % [_num(p.x), _num(p.y)]


static func _col(c: Color) -> String:
	return "#" + c.to_html(true)


static func _bbox(doc: AssetDocument, loop: PackedInt32Array) -> String:
	if loop.is_empty():
		return "-"
	var lo := doc.vertices.get_pos(loop[0])
	var hi := lo
	for v in loop:
		var p := doc.vertices.get_pos(v)
		lo = lo.min(p)
		hi = hi.max(p)
	return "%s-%s" % [_vec(lo), _vec(hi)]


static func _layer_ref(doc: AssetDocument, layer_id: int) -> String:
	var path := ElementPaths.layer_path(doc, layer_id)
	return "none" if path.is_empty() else "%s (L%d)" % [path, layer_id]


static func _face_refs(paths: ElementPaths, fids: Array[int]) -> String:
	if fids.is_empty():
		return "none"
	var parts := PackedStringArray()
	for i in mini(fids.size(), MAX_OWNERS):
		parts.append("f%d %s" % [fids[i], paths.shape_path(fids[i])])
	var tail := " … %d more" % (fids.size() - MAX_OWNERS) if fids.size() > MAX_OWNERS else ""
	return ", ".join(parts) + tail


static func _line_refs(paths: ElementPaths, lids: Array[int]) -> String:
	var parts := PackedStringArray()
	for i in mini(lids.size(), MAX_OWNERS):
		parts.append("ln%d %s" % [lids[i], paths.line_path(lids[i])])
	var tail := " … %d more" % (lids.size() - MAX_OWNERS) if lids.size() > MAX_OWNERS else ""
	return ", ".join(parts) + tail


static func _ids(prefix: String, ids: PackedInt32Array, cap: int) -> String:
	var parts := PackedStringArray()
	for i in mini(ids.size(), cap):
		parts.append("%s%d" % [prefix, ids[i]])
	if ids.size() > cap:
		parts.append("… %d more" % (ids.size() - cap))
	return " ".join(parts)


static func _id_list(out: PackedStringArray, title: String, prefix: String, ids: Array[int]) -> void:
	if not ids.is_empty():
		out.append("## %s (%d): %s" % [title, ids.size(), _ids(prefix, PackedInt32Array(ids), MAX_IDS)])


static func _more(out: PackedStringArray, total: int) -> void:
	if total > MAX_DETAIL:
		out.append("- … %d more" % (total - MAX_DETAIL))


static func _count(bits: PackedStringArray, n: int, one: String, many: String) -> void:
	if n > 0:
		bits.append("%d %s" % [n, one if n == 1 else many])


static func _enum_name(keys: Array, value: int) -> String:
	return String(keys[value]) if value >= 0 and value < keys.size() else str(value)


static func _sorted(ids: Array[int]) -> Array[int]:
	var out: Array[int] = ids.duplicate()
	out.sort()
	return out


static func _as_set(ids: Array) -> Dictionary[int, bool]:
	var out: Dictionary[int, bool] = {}
	for id in ids:
		out[int(id)] = true
	return out
