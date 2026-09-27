class_name SelectionReport
extends RefCounted
## Compact text of the current selection for the StatusBar "Log to Clipboard" button -- the user
## pastes it to an AI agent to point at the exact elements to check. Written for agents, not humans:
## ids + full paths (ElementPaths) + only what the store cannot answer cheaply (derived names,
## positions, off-grid / coincident / orphan / partial anomalies, app state). Anything the agent can
## read from `library.svgartdb` by id (paint, loops, curve handles, flags) is left out -- the shell
## flushes the pending save first, so the store on disk matches. Pure, no UI. See
## .claude/docs/SESSION_LOG.md "Log to Clipboard".
##
## Mode-aware: the Edit mode's own unit (vertex / edge / curve / face / shape / layer) gets one row per
## element. In Shape/Layer mode the component's vertices/edges/faces are implied and omitted; in the
## other modes any other selected kind is one `also:` id line.

const MAX_DETAIL := 200  # rows per section
const MAX_IDS := 500  # ids per id list (before range compression)


## What the report needs from outside the document -- filled by the shell.
class Info extends RefCounted:
	var time: String = ""  # HH:MM:SS -- matches the shell's session-log line
	var asset_key: String = ""
	var store_path: String = ""  # written only when not SettingsKeys.DEFAULT_STORE_PATH
	var unsaved: bool = false  # the pre-report flush failed: the disk store lags the editor
	var tool_label: String = ""
	var edit_mode: int = -1  # EditTool.Mode; -1 when the Edit tool is not the active tool
	var active_layer: int = -1
	var panel_layer_ids: Array[int] = []  # Layers-panel row selection (edit focus, not SelectionModel)
	var orphan_vertices: Array[int] = []
	var orphan_edges: Array[int] = []
	var session_log: String = ""  # full path; only the file name is written
	var verbose: bool = false  # Verbose log is on (DebugLog.is_verbose)


# --- Grid kind ----------------------------------------------------------------------------------

static func build(doc: AssetDocument, sel: SelectionModel, info: Info) -> String:
	var paths := ElementPaths.new(doc)
	var verts := _sorted(sel.of_kind(SelectionModel.Kind.VERTEX))
	var edges := _sorted(sel.of_kind(SelectionModel.Kind.EDGE))
	var faces := _sorted(sel.of_kind(SelectionModel.Kind.FACE))
	var lines := _sorted(sel.of_kind(SelectionModel.Kind.LINE))
	var out := PackedStringArray([_header(info, "grid") + " active=L%d" % info.active_layer])
	if sel.is_empty() and info.panel_layer_ids.is_empty():
		out.append("selection=none")
		return "\n".join(out) + "\n"
	var refs := _Refs.new()
	var unit := _unit(info.edit_mode, verts, edges, faces)
	match unit:
		EditTool.Mode.VERTEX:
			_vertex_rows(out, doc, verts, info, refs)
		EditTool.Mode.EDGE, EditTool.Mode.CURVE:
			_edge_rows(out, doc, edges, info, refs)
		EditTool.Mode.FACE:
			_face_rows(out, doc, paths, faces)
		EditTool.Mode.SHAPE:
			_shape_rows(out, doc, paths, faces)
		EditTool.Mode.LAYER:
			_layer_rows(out, doc, "layers", _selected_layers(doc, edges, faces, lines, info.panel_layer_ids), info.panel_layer_ids)
	var also := _also(unit, verts, edges, faces)
	if not also.is_empty():
		out.append("also: " + " ".join(also))
	_line_rows(out, doc, paths, lines)
	if unit != EditTool.Mode.LAYER:
		_layer_rows(out, doc, "panel layers", _sorted(info.panel_layer_ids), [])
	_legend(out, paths, refs)
	return "\n".join(out) + "\n"


## One line of what is selected, ids only -- the Verbose-log `[sel]` trail the shell writes on every
## selection change: `f10,f12..14 ln2 panel=L1`, `v41 also=e17..19`, `none`. Same unit rule and id
## notation as `build` (Shape mode lists compound primaries, Layer mode layers); paths are left to
## the matching Log to Clipboard report or the store.
static func trail(doc: AssetDocument, sel: SelectionModel, edit_mode: int, panel_layer_ids: Array[int] = []) -> String:
	var verts := _sorted(sel.of_kind(SelectionModel.Kind.VERTEX))
	var edges := _sorted(sel.of_kind(SelectionModel.Kind.EDGE))
	var faces := _sorted(sel.of_kind(SelectionModel.Kind.FACE))
	var lines := _sorted(sel.of_kind(SelectionModel.Kind.LINE))
	var bits := PackedStringArray()
	var unit := _unit(edit_mode, verts, edges, faces)
	var own: Array[int] = []
	var prefix := "v"
	match unit:
		EditTool.Mode.VERTEX:
			own = verts
		EditTool.Mode.EDGE, EditTool.Mode.CURVE:
			own = edges
			prefix = "e"
		EditTool.Mode.FACE:
			own = faces
			prefix = "f"
		EditTool.Mode.SHAPE:
			own = _seeds(doc, faces)
			prefix = "f"
		EditTool.Mode.LAYER:
			own = _selected_layers(doc, edges, faces, lines, [])
			prefix = "L"
	if not own.is_empty():
		bits.append(_ids(prefix, own))
	var also := _also(unit, verts, edges, faces)
	if not also.is_empty():
		bits.append("also=" + ",".join(also))
	if not lines.is_empty():
		bits.append(_ids("ln", lines))
	if not panel_layer_ids.is_empty():
		bits.append("panel=" + _ids("L", _sorted(panel_layer_ids)))
	return "none" if bits.is_empty() else " ".join(bits)


## Human one-liner ("1 shape · 2 faces") for the status bar and the session-log line -- not part of
## the clipboard text, whose section headers already carry the counts.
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


## Owner ids referenced by vertex/edge rows -- their paths are written once, in the trailing
## `paths:` legend, instead of on every row that mentions them.
class _Refs extends RefCounted:
	var faces: Dictionary[int, bool] = {}
	var lines: Dictionary[int, bool] = {}


## The Edit mode's own unit; outside the Edit tool, the richest kind present.
static func _unit(edit_mode: int, verts: Array[int], edges: Array[int], faces: Array[int]) -> int:
	if edit_mode != -1:
		return edit_mode
	if not faces.is_empty():
		return EditTool.Mode.SHAPE
	if not edges.is_empty():
		return EditTool.Mode.EDGE
	return EditTool.Mode.VERTEX


## Selected kinds other than the mode's own unit, as id groups -- none in Shape/Layer mode, where the
## component's vertices/edges/faces are implied by the shapes/layers themselves.
static func _also(unit: int, verts: Array[int], edges: Array[int], faces: Array[int]) -> PackedStringArray:
	var out := PackedStringArray()
	if unit == EditTool.Mode.SHAPE or unit == EditTool.Mode.LAYER:
		return out
	if unit != EditTool.Mode.VERTEX and not verts.is_empty():
		out.append(_ids("v", verts))
	if unit != EditTool.Mode.EDGE and unit != EditTool.Mode.CURVE and not edges.is_empty():
		out.append(_ids("e", edges))
	if unit != EditTool.Mode.FACE and not faces.is_empty():
		out.append(_ids("f", faces))
	return out


## Distinct compound primaries of `faces`, sorted -- one per selected shape.
static func _seeds(doc: AssetDocument, faces: Array[int]) -> Array[int]:
	var seen: Dictionary[int, bool] = {}
	for fid in faces:
		seen[TopologyOps.compound_primary(doc, fid)] = true
	return _sorted(seen.keys())


static func _header(info: Info, kind: String) -> String:
	var h := "asset=%s kind=%s tool=%s" % [info.asset_key, kind, info.tool_label]
	if not info.session_log.is_empty():
		h += " log=%s@%s" % [info.session_log.get_file(), info.time]
	else:
		h += " t=%s" % info.time
	if not info.store_path.is_empty() and info.store_path != SettingsKeys.DEFAULT_STORE_PATH:
		h += " store=%s" % info.store_path
	if info.unsaved:
		h += " unsaved"
	if info.verbose:
		h += " verbose"  # the session log also holds the `[sel]` trail and a copy of this report
	return h


## `v41 3.2,4 f10,f12 ln2 offgrid twin=v88 orphan`
static func _vertex_rows(out: PackedStringArray, doc: AssetDocument, verts: Array[int], info: Info, refs: _Refs) -> void:
	if verts.is_empty():
		return
	out.append("vertices %d:" % verts.size())
	var twins := _coincident(doc, verts)
	var orphans := _as_set(info.orphan_vertices)
	for i in mini(verts.size(), MAX_DETAIL):
		var vid := verts[i]
		if not doc.vertices.has(vid):
			out.append("v%d missing" % vid)
			continue
		var p := doc.vertices.get_pos(vid)
		var bits := PackedStringArray(["v%d" % vid, _vec(p)])
		_owners(bits, _sorted(doc.faces.using_vertex(vid)), _sorted(doc.lines.using_vertex(vid)), refs)
		if _off_grid(p):
			bits.append("offgrid")
		var others: Array[int] = []
		for t in twins.get(_pos_key(p), PackedInt32Array()) as PackedInt32Array:
			if t != vid:
				others.append(t)
		if not others.is_empty():
			bits.append("twin=" + _ids("v", others))
		if orphans.has(vid):
			bits.append("orphan")
		out.append(" ".join(bits))
	_more(out, verts.size())


## `e17 v41-v42 f10,f12 CUBIC hidden orphan` -- straight edges carry no kind token.
static func _edge_rows(out: PackedStringArray, doc: AssetDocument, edges: Array[int], info: Info, refs: _Refs) -> void:
	if edges.is_empty():
		return
	out.append("edges %d:" % edges.size())
	var orphans := _as_set(info.orphan_edges)
	for i in mini(edges.size(), MAX_DETAIL):
		var eid := edges[i]
		var e := doc.edges.get_edge(eid)
		if e == null:
			out.append("e%d missing" % eid)
			continue
		var bits := PackedStringArray(["e%d" % eid, "v%d-v%d" % [e.a, e.b]])
		_owners(bits, _faces_on_edge(doc, e), _lines_on_edge(doc, e), refs)
		if e.curve != EdgeData.CurveKind.STRAIGHT:
			bits.append(_enum_name(EdgeData.CurveKind.keys(), e.curve))
		if e.hidden:
			bits.append("hidden")
		if orphans.has(eid):
			bits.append("orphan")
		out.append(" ".join(bits))
	_more(out, edges.size())


## `f11 part_of=f10 hidden Body/Head/Eye[left]` -- path last (it may contain spaces).
static func _face_rows(out: PackedStringArray, doc: AssetDocument, paths: ElementPaths, faces: Array[int]) -> void:
	if faces.is_empty():
		return
	out.append("faces %d:" % faces.size())
	for i in mini(faces.size(), MAX_DETAIL):
		var fid := faces[i]
		var f := doc.faces.get_face(fid)
		if f == null:
			out.append("f%d missing" % fid)
			continue
		var bits := PackedStringArray(["f%d" % fid])
		if f.part_of != -1:
			bits.append("part_of=f%d" % f.part_of)
		if f.hidden:
			bits.append("hidden")
		bits.append(paths.shape_path(fid))
		out.append(" ".join(bits))
	_more(out, faces.size())


## Selected faces grouped by compound primary: `f10 parts=f11,f13 partial=1/3 Body/Head/Eye[left]`.
static func _shape_rows(out: PackedStringArray, doc: AssetDocument, paths: ElementPaths, faces: Array[int]) -> void:
	if faces.is_empty():
		return
	var parts := TopologyOps.parts_by_primary(doc)
	var selected := _as_set(faces)
	var seeds := _seeds(doc, faces)
	out.append("shapes %d:" % seeds.size())
	for i in mini(seeds.size(), MAX_DETAIL):
		var seed_id := seeds[i]
		var f := doc.faces.get_face(seed_id)
		if f == null:
			out.append("f%d missing" % seed_id)
			continue
		var members: Array[int] = [seed_id]
		for pid in (parts.get(seed_id, []) as Array):
			members.append(int(pid))
		var picked := 0
		for m in members:
			if selected.has(m):
				picked += 1
		var bits := PackedStringArray(["f%d" % seed_id])
		if members.size() > 1:
			bits.append("parts=" + _ids("f", _sorted(members.slice(1))))
		if picked < members.size():
			bits.append("partial=%d/%d" % [picked, members.size()])
		if f.hidden:
			bits.append("hidden")
		bits.append(paths.shape_path(seed_id))
		out.append(" ".join(bits))
	_more(out, seeds.size())


## `L3 hidden locked panel Body/Head` -- hidden/locked are the effective (parent-cascaded) states;
## `panel` marks a Layers-panel row pick.
static func _layer_rows(out: PackedStringArray, doc: AssetDocument, title: String, layer_ids: Array[int], panel: Array[int]) -> void:
	if layer_ids.is_empty():
		return
	out.append("%s %d:" % [title, layer_ids.size()])
	var from_panel := _as_set(panel)
	for i in mini(layer_ids.size(), MAX_DETAIL):
		var lid := layer_ids[i]
		if doc.layers.get_layer(lid) == null:
			out.append("L%d missing" % lid)
			continue
		var bits := PackedStringArray(["L%d" % lid])
		if not doc.layers.is_visible(lid):
			bits.append("hidden")
		if doc.layers.is_locked(lid):
			bits.append("locked")
		if from_panel.has(lid):
			bits.append("panel")
		bits.append(ElementPaths.layer_path(doc, lid))
		out.append(" ".join(bits))
	_more(out, layer_ids.size())


## `ln2 hidden Body/Head/Line 1`
static func _line_rows(out: PackedStringArray, doc: AssetDocument, paths: ElementPaths, lines: Array[int]) -> void:
	if lines.is_empty():
		return
	out.append("lines %d:" % lines.size())
	for i in mini(lines.size(), MAX_DETAIL):
		var lid := lines[i]
		var l := doc.lines.get_line(lid)
		if l == null:
			out.append("ln%d missing" % lid)
			continue
		out.append("ln%d %s%s" % [lid, "hidden " if l.hidden else "", paths.line_path(lid)])
	_more(out, lines.size())


## Owner faces/Lines of a vertex or edge, by id only -- remembered in `refs` for the legend.
static func _owners(bits: PackedStringArray, faces: Array[int], lines: Array[int], refs: _Refs) -> void:
	if not faces.is_empty():
		bits.append(_ids("f", faces))
		for fid in faces:
			refs.faces[fid] = true
	if not lines.is_empty():
		bits.append(_ids("ln", lines))
		for lid in lines:
			refs.lines[lid] = true


## `paths:` then one `f10 Body/Head/Eye[left]` line per owner the vertex/edge rows referenced.
static func _legend(out: PackedStringArray, paths: ElementPaths, refs: _Refs) -> void:
	if refs.faces.is_empty() and refs.lines.is_empty():
		return
	out.append("paths:")
	for fid in _sorted(refs.faces.keys()):
		out.append("f%d %s" % [fid, paths.shape_path(fid)])
	for lid in _sorted(refs.lines.keys()):
		out.append("ln%d %s" % [lid, paths.line_path(lid)])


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

## `n5 PATH hidden Root/Group/path_2`, then `anchors n5 k:` rows `s0a3 12.5,4` (node-local).
static func build_svg(doc: AssetDocument, sel: SvgSelection, info: Info) -> String:
	var out := PackedStringArray([_header(info, "svg")])
	if sel.is_empty() and sel.anchor_count() == 0:
		out.append("selection=none")
		return "\n".join(out) + "\n"
	var tree := doc.svg
	var ids: Array[int] = []
	for id in sel.ids():
		ids.append(id)
	ids.sort()
	if not ids.is_empty():
		out.append("nodes %d:" % ids.size())
		for i in mini(ids.size(), MAX_DETAIL):
			out.append(_svg_node_row(tree, ids[i]))
		_more(out, ids.size())
	if sel.anchor_node != -1 and sel.anchor_count() > 0:
		var n: SvgNode = tree.get_node(sel.anchor_node) if tree != null else null
		out.append("anchors n%d %d: %s" % [sel.anchor_node, sel.anchor_count(), _svg_path(tree, sel.anchor_node)])
		var keys: Array[int] = []
		for k in sel.anchor_keys():
			keys.append(k)
		keys.sort()
		for i in mini(keys.size(), MAX_DETAIL):
			var sp := SvgSelection.anchor_subpath(keys[i])
			var ai := SvgSelection.anchor_index(keys[i])
			var ok := n != null and sp < n.subpaths.size() and ai < n.subpaths[sp].anchors.size()
			out.append("s%da%d %s" % [sp, ai, _vec(n.subpaths[sp].anchors[ai]) if ok else "missing"])
		_more(out, keys.size())
	return "\n".join(out) + "\n"


## The SVG kind's `[sel]` trail line: `n5,n7..9 anchors=n5:s0a3,s0a4`, or `none`.
static func svg_trail(sel: SvgSelection) -> String:
	var bits := PackedStringArray()
	if not sel.is_empty():
		bits.append(_ids("n", _sorted(Array(sel.ids()))))
	if sel.anchor_node != -1 and sel.anchor_count() > 0:
		var keys := _sorted(Array(sel.anchor_keys()))
		var anchors := PackedStringArray()
		for i in mini(keys.size(), MAX_IDS):
			anchors.append("s%da%d" % [SvgSelection.anchor_subpath(keys[i]), SvgSelection.anchor_index(keys[i])])
		var tail := ",+%d" % (keys.size() - MAX_IDS) if keys.size() > MAX_IDS else ""
		bits.append("anchors=n%d:%s%s" % [sel.anchor_node, ",".join(anchors), tail])
	return "none" if bits.is_empty() else " ".join(bits)


static func svg_summary(sel: SvgSelection) -> String:
	var bits := PackedStringArray()
	_count(bits, sel.count(), "node", "nodes")
	_count(bits, sel.anchor_count(), "anchor", "anchors")
	return "nothing" if bits.is_empty() else " · ".join(bits)


static func _svg_node_row(tree: SvgTree, id: int) -> String:
	var n: SvgNode = tree.get_node(id) if tree != null else null
	if n == null:
		return "n%d missing" % id
	var bits := PackedStringArray(["n%d" % id, _enum_name(SvgNode.Kind.keys(), n.kind)])
	if not n.visible:
		bits.append("hidden")
	if n.locked:
		bits.append("locked")
	bits.append(_svg_path(tree, id))
	return " ".join(bits)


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
	return "%s,%s" % [_num(p.x), _num(p.y)]


## Sorted ids with runs compressed: `v1..4,v7,v9..10`. Capped at MAX_IDS ids (`+N`).
static func _ids(prefix: String, ids: Array[int]) -> String:
	var parts := PackedStringArray()
	var n := mini(ids.size(), MAX_IDS)
	var i := 0
	while i < n:
		var j := i
		while j + 1 < n and ids[j + 1] == ids[j] + 1:
			j += 1
		parts.append("%s%d" % [prefix, ids[i]] if j == i else "%s%d..%d" % [prefix, ids[i], ids[j]])
		i = j + 1
	var s := ",".join(parts)
	return s if ids.size() <= MAX_IDS else s + ",+%d" % (ids.size() - MAX_IDS)


static func _more(out: PackedStringArray, total: int) -> void:
	if total > MAX_DETAIL:
		out.append("+%d more" % (total - MAX_DETAIL))


static func _count(bits: PackedStringArray, n: int, one: String, many: String) -> void:
	if n > 0:
		bits.append("%d %s" % [n, one if n == 1 else many])


static func _enum_name(keys: Array, value: int) -> String:
	return String(keys[value]) if value >= 0 and value < keys.size() else str(value)


static func _sorted(ids: Array) -> Array[int]:
	var out: Array[int] = []
	for id in ids:
		out.append(int(id))
	out.sort()
	return out


static func _as_set(ids: Array) -> Dictionary[int, bool]:
	var out: Dictionary[int, bool] = {}
	for id in ids:
		out[int(id)] = true
	return out
