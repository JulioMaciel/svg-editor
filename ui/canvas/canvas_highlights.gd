class_name CanvasHighlights
extends RefCounted
## The canvas's hover / selection / target highlights over the art: the hover state the tools set, the armed op's target and the
## Focus Bench warn faces, the cached selection-highlight paths and the compound seam caches, with the face / edge / Line
## overlay drawing. A friend of CanvasView: it draws through the view's `_ci` and reads the selection and the art serial.
## .claude/docs/CANVAS_PERFORMANCE.md

## Focus Bench: shapes suggested for removal, outlined and filled red over the art (`set_warn_faces`).
var warn: Array[int] = []

var hover_kind := Picker.NONE

var hover_id := -1

var preview_v: Dictionary[int, bool] = {}

var preview_e: Dictionary[int, bool] = {}

var preview_f: Dictionary[int, bool] = {}

## The selection's highlight paths (see `_ensure_selection_highlight`): world-space polylines with
## their bboxes, colours and SCREEN-px widths, valid while `key` matches. `_sel_rev` counts
## selection changes (SelectionModel has no revision of its own).
var paths: Array[PackedVector2Array] = []

var boxes: Array[Rect2] = []

var colors := PackedColorArray()

var widths := PackedFloat32Array()

var key := Vector4i(-1, -1, -1, -1)

## The hovered faces' compound seam edges (`_hover_seam_edges`), valid while `_hover_seams_key`
## ([art serial, sorted hovered ids]) matches.
var hover_seams: Dictionary[int, bool] = {}

var hover_seams_key: Array = []

## The target shape(s) of an armed op, outlined green over the art (`set_target_faces`): a list because
## Subtract's cutter is a whole compound. `_target_seams` is their compound seam edges, valid while
## `_target_seams_key` ([art serial, ids]) matches -- `_hover_seams`' own idiom.
var target: Array[int] = []

var target_seams: Dictionary[int, bool] = {}

var target_seams_key: Array = []

var _canvas: CanvasView


func _init(owner: CanvasView) -> void:
	_canvas = owner


## The entity to highlight under the cursor (kind = SelectionModel.Kind or Picker.NONE).
func set_hover(kind: int, id: int) -> void:
	if kind == hover_kind and id == hover_id:
		return
	hover_kind = kind
	hover_id = id
	_canvas._queue_hover_redraw()
	_canvas.hover_changed.emit(kind, id)


func clear_hover() -> void:
	set_hover(Picker.NONE, -1)
	_canvas.previews.clear_insert()
	_canvas.previews.clear_fill()


## Highlights a whole connected_component-shaped {"vertices","edges","faces"} group with the same
## per-element hover styling `_hover_kind`/`_hover_id` already draws for a single hovered element —
## used by the Layers panel's shape rows to preview a shape on canvas without changing selection.
func set_hover_preview(comp: Dictionary) -> void:
	preview_v.clear()
	preview_e.clear()
	preview_f.clear()
	for v in comp.get("vertices", []):
		preview_v[int(v)] = true
	for e in comp.get("edges", []):
		preview_e[int(e)] = true
	for f in comp.get("faces", []):
		preview_f[int(f)] = true
	_canvas._queue_hover_redraw()


func clear_hover_preview() -> void:
	if preview_v.is_empty() and preview_e.is_empty() and preview_f.is_empty():
		return
	preview_v.clear()
	preview_e.clear()
	preview_f.clear()
	_canvas._queue_hover_redraw()


## Outlines `fids` in the TARGET colour over the art -- the main shape of an armed op. An empty list
## clears it. Replaces whatever was set before.
func set_target_faces(fids: Array[int]) -> void:
	if fids == target:
		return
	target.assign(fids)
	_canvas._queue_overlay_redraw()


func clear_target_faces() -> void:
	if target.is_empty():
		return
	target = []
	_canvas._queue_overlay_redraw()


## Test seam: the shapes currently outlined as the target.
func target_faces() -> Array[int]:
	return target


## Focus Bench: outlines `fids` red over the art (shapes suggested for removal). Replaces whatever was set before.
func set_warn_faces(fids: Array[int]) -> void:
	if fids == warn:
		return
	warn.assign(fids)
	_canvas._queue_overlay_redraw()


func clear_warn_faces() -> void:
	if warn.is_empty():
		return
	warn = []
	_canvas._queue_overlay_redraw()


## Test seam: the shapes currently outlined red.
func warn_faces() -> Array[int]:
	return warn


## The grid kind's hover/selection overlay, drawn OVER all art in screen space: the hovered face's
## tint + outline, each selected face's outline, each hovered/selected edge, each hovered/selected
## Line's skeleton. Walks only the hovered and selected ids -- never the whole document -- so a
## hover or a click costs what it highlights. Outlines are drawn from the cached WORLD polygons
## through a view transform (`CanvasDraw.begin_world`), so nothing is re-projected point by point either.
func paint_faces() -> void:
	var cull := _canvas._cull_rect()
	var unit := _canvas._cam.base_cell_px * _canvas._cam.zoom
	if unit <= 0.0:
		return
	var hovered: Dictionary[int, bool] = preview_f.duplicate()
	if hover_kind == SelectionModel.Kind.FACE and hover_id != -1:
		hovered[hover_id] = true
	var seams := hover_seam_edges(hovered)
	CanvasDraw.begin_world(_canvas._ci, _canvas._cam)
	if not target.is_empty():
		# The armed op's target, under hover and selection so those still read over it.
		var target_seams := target_seam_edges()
		for fid in target:
			var entry := overlay_face_entry(fid, cull)
			if entry.is_empty():
				continue
			CanvasDraw.indexed_polygon(_canvas._ci, entry["idx"], entry["world"], ThemeProvider.COLOR_TARGET_FILL)
			for path in face_outline_paths(fid, entry, target_seams):
				_canvas._ci.draw_polyline(path, ThemeProvider.COLOR_TARGET, 3.0 / unit)
	if not warn.is_empty():
		# Focus Bench's removal suggestions: red fill + outline, under hover and selection like the target.
		for fid in warn:
			var entry := overlay_face_entry(fid, cull)
			if entry.is_empty():
				continue
			CanvasDraw.indexed_polygon(_canvas._ci, entry["idx"], entry["world"], ThemeProvider.COLOR_WARN_FILL)
			for path in face_outline_paths(fid, entry, {}):
				_canvas._ci.draw_polyline(path, ThemeProvider.COLOR_ORPHAN, 3.0 / unit)
	for fid in hovered:
		var entry := overlay_face_entry(fid, cull)
		if entry.is_empty():
			continue
		CanvasDraw.indexed_polygon(_canvas._ci, entry["idx"], entry["world"], ThemeProvider.COLOR_FACE_HOVER)
		for path in face_outline_paths(fid, entry, seams):
			_canvas._ci.draw_polyline(path, ThemeProvider.COLOR_FACE_HOVER_OUTLINE, 3.0 / unit)
	ensure_selection()
	for i in paths.size():
		if cull.intersects(boxes[i]):
			_canvas._ci.draw_polyline(paths[i], colors[i], widths[i] / unit)
	CanvasDraw.end_world(_canvas._ci)
	if _canvas.edges_visible():
		paint_edges(cull, seams)
	paint_lines(cull)


## `CompoundSeams.edges` of the hovered faces, cached until the hover set or the art moves -- a
## hover redraw runs on every mouse motion, and a whole hovered compound can be thousands of sides.
func hover_seam_edges(hovered: Dictionary[int, bool]) -> Dictionary[int, bool]:
	var ids: Array[int] = []
	for fid in hovered:
		ids.append(fid)
	ids.sort()
	var want := [_canvas._art_serial, ids]
	if want != hover_seams_key:
		hover_seams_key = want
		hover_seams = CompoundSeams.edges(_canvas._doc, ids)
	return hover_seams


## `CompoundSeams.edges` of the target shapes, cached until they or the art move.
func target_seam_edges() -> Dictionary[int, bool]:
	var ids: Array[int] = []
	ids.assign(target)
	ids.sort()
	var want := [_canvas._art_serial, ids]
	if want != target_seams_key:
		target_seams_key = want
		target_seams = CompoundSeams.edges(_canvas._doc, ids)
	return target_seams


## `fid`'s cached polygon for an overlay outline, or `{}` when the face draws nothing right now
## (gone, hidden, on a hidden layer, replaced by an armed ghost, off-screen, degenerate) -- the same
## gates the art pass applies before drawing it. An empty `cull` skips the off-screen test.
func overlay_face_entry(fid: int, cull: Rect2 = Rect2()) -> Dictionary:
	var f := _canvas._doc.faces.get_face(fid)
	if f == null or f.hidden or _canvas.ghosts.hidden.has(fid) or not _canvas._doc.layers.is_visible(f.layer):
		return {}
	if cull.has_area() and not _canvas._loop_intersects(f.loop, cull):
		return {}
	var entry := _canvas._polys.face_entry_trusted(f, fid, _canvas._art_serial)
	if (entry["world"] as PackedVector2Array).size() < 3:
		return {}
	return entry


## Builds the selection's highlight paths (`_hl_paths`) unless the ones cached are still current:
## each selected, visible face's outline, then every selected, visible edge (`_draw_one_edge`'s
## look), all in WORLD space with their widths in screen px. An edge is walked along its face's own
## loop, so a run of consecutive same-coloured edges joins into ONE polyline -- a fully selected
## shape is one or two draw calls, not one per edge -- and an edge two selected faces share is drawn
## once. Rebuilt only when the selection, the outline/edge view options or the art serial moved: a
## zoom notch or a hover over a 1000-element selection re-submits these paths as they are, where it
## used to re-sample and re-test every selected edge on every frame (~11 ms for a 139-shape asset).
## A compound shape selected whole outlines its silhouette only: the cut lines its pieces share
## (`CompoundSeams.edges`) are skipped by both the face outlines and the edge chains.
func ensure_selection() -> void:
	var want := Vector4i(_canvas._art_serial, _canvas._sel_rev, 1 if _canvas._selection_outline_hidden else 0, 1 if _canvas.edges_visible() else 0)
	if want == key:
		return
	key = want
	paths.clear()
	boxes.clear()
	colors = PackedColorArray()
	widths = PackedFloat32Array()
	if _canvas._selection_outline_hidden or _canvas._selection == null or _canvas._selection.is_empty():
		return
	var faces := _canvas._selection.of_kind(SelectionModel.Kind.FACE)
	var seams := CompoundSeams.edges(_canvas._doc, faces)
	for fid in faces:
		var entry := overlay_face_entry(fid)
		if entry.is_empty():
			continue
		for ring: PackedVector2Array in face_outline_paths(fid, entry, seams):
			add_path(ring, ThemeProvider.COLOR_FACE_SELECTED_OUTLINE, 2.0)
	if not _canvas.edges_visible():
		return
	var covered: Dictionary[int, bool] = {}
	for fid in faces:
		if overlay_face_entry(fid).is_empty():
			continue  # the face draws nothing, so neither do its edges
		for loop in _canvas._doc.faces.get_face(fid).rings():
			var n := loop.size()
			var chain := PackedVector2Array()
			var chain_color := Color()
			for i in n:
				var va := int(loop[i])
				var eid := _canvas._doc.edges.find_between(va, int(loop[(i + 1) % n]))
				if eid == -1 or covered.has(eid) or not _canvas._selection.has(SelectionModel.Kind.EDGE, eid):
					chain = flush_chain(chain, chain_color)
					continue
				covered[eid] = true
				if seams.has(eid):
					chain = flush_chain(chain, chain_color)
					continue
				var e := _canvas._doc.edges.get_edge(eid)
				if e.hidden or not _canvas._doc.layers.is_visible(e.layer):
					chain = flush_chain(chain, chain_color)
					continue  # a face-bounded edge is visible with its (visible) face, bar its own flags
				var color := edge_draw_color(e)
				var seg := _canvas._polys.edge_points_cached(eid, e, _canvas._art_serial)
				if e.a != va:
					seg = seg.duplicate()  # never reverse the cached samples in place
					seg.reverse()
				if chain.is_empty() or color != chain_color or not chain[chain.size() - 1].is_equal_approx(seg[0]):
					chain = flush_chain(chain, chain_color)
					chain = seg.duplicate()
					chain_color = color
				else:
					chain.append_array(seg.slice(1))
			flush_chain(chain, chain_color)
	for eid in _canvas._selection.of_kind(SelectionModel.Kind.EDGE):
		if covered.has(eid) or not ShapeVisibility.edge_visible(_canvas._doc, eid):
			continue
		var e := _canvas._doc.edges.get_edge(eid)
		add_path(_canvas._polys.edge_points_cached(eid, e, _canvas._art_serial), edge_draw_color(e), 3.0)


## A selected edge's highlight colour as drawn: `edge_color` times its layer's opacity.
func edge_draw_color(e: EdgeData) -> Color:
	var base := edge_color(e, true)
	return Color(base.r, base.g, base.b, base.a * _canvas._layer_draw_opacity(e.layer))


## Stores a non-empty edge chain as one highlight path and hands back an empty chain to start over.
func flush_chain(chain: PackedVector2Array, color: Color) -> PackedVector2Array:
	if chain.size() >= 2:
		add_path(chain, color, 3.0)
	return PackedVector2Array()


func add_path(pts: PackedVector2Array, color: Color, width_px: float) -> void:
	paths.append(pts)
	boxes.append(PolyMath.bounds(pts))
	colors.append(color)
	widths.append(width_px)


## `fid`'s outline as polylines in WORLD space: its cached rings (`_face_outline_rings`), each closed,
## when none of its sides is in `seams`; otherwise the runs of its other sides, each traced from its
## own edge's samples, so a compound's shared cut lines are left out.
func face_outline_paths(fid: int, entry: Dictionary, seams: Dictionary[int, bool]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var loop := _canvas._doc.faces.get_face(fid).loop
	var n := loop.size()
	var eids := PackedInt32Array()
	var cut_at := -1
	if not seams.is_empty():
		for i in n:
			var eid := _canvas._doc.edges.find_between(int(loop[i]), int(loop[(i + 1) % n]))
			eids.append(eid)
			if cut_at == -1 and seams.has(eid):
				cut_at = i
	if cut_at == -1:
		for ring: PackedVector2Array in CanvasPolyCache.entry_outline_rings(entry):
			if ring.size() >= 2:
				var closed := ring.duplicate()
				closed.append(ring[0])
				out.append(closed)
		return out
	var chain := PackedVector2Array()
	for k in range(1, n + 1):  # from just past a seam, so every run is contiguous
		var i := (cut_at + k) % n
		var eid := eids[i]
		if seams.has(eid):
			if chain.size() >= 2:
				out.append(chain)
			chain = PackedVector2Array()
			continue
		var va := int(loop[i])
		var seg: PackedVector2Array
		if eid == -1:
			seg = PackedVector2Array([_canvas._doc.vertices.get_pos(va), _canvas._doc.vertices.get_pos(int(loop[(i + 1) % n]))])
		else:
			var e := _canvas._doc.edges.get_edge(eid)
			seg = _canvas._polys.edge_points_cached(eid, e, _canvas._art_serial)
			if e.a != va:
				seg = seg.duplicate()  # never reverse the cached samples in place
				seg.reverse()
		if chain.is_empty():
			chain = seg.duplicate()
		else:
			chain.append_array(seg.slice(1))
	if chain.size() >= 2:
		out.append(chain)
	return out


## Highlights every HOVERED edge (see `_draw_one_edge`) -- a selected one is part of the cached
## selection paths (`_ensure_selection_highlight`). An edge answers visibility with its faces
## (ShapeVisibility.edge_visible), exactly like picking does. `seams` (the hovered compound's shared cut
## lines, `_hover_seam_edges`) are left out.
func paint_edges(cull: Rect2, seams: Dictionary[int, bool] = {}) -> void:
	var ids: Dictionary[int, bool] = preview_e.duplicate()
	if hover_kind == SelectionModel.Kind.EDGE and hover_id != -1:
		ids[hover_id] = true
	for eid in ids:
		var e := _canvas._doc.edges.get_edge(eid)
		if e == null or seams.has(eid) or not _canvas._edge_intersects(e, cull) or not ShapeVisibility.edge_visible(_canvas._doc, eid):
			continue
		paint_one_edge(e, eid, _canvas._layer_draw_opacity(e.layer))


## A hovered/selected Line's outline traces its CHAIN skeleton, not the resolved band -- the same
## "loop, not outline" rule a face's own hover/selection outline follows.
func paint_lines(cull: Rect2) -> void:
	var hovered_lid := hover_id if hover_kind == SelectionModel.Kind.LINE else -1
	var ids: Array[int] = []
	if hovered_lid != -1:
		ids.append(hovered_lid)
	var selected: Array[int] = []
	if not _canvas._selection_outline_hidden and _canvas._selection != null:
		selected = _canvas._selection.of_kind(SelectionModel.Kind.LINE)
	for lid in selected:
		if lid != hovered_lid:
			ids.append(lid)
	for lid in ids:
		var l := _canvas._doc.lines.get_line(lid)
		if l == null or l.hidden or not _canvas._doc.layers.is_visible(l.layer) or not _canvas._loop_intersects(l.chain, cull):
			continue
		var skel := _canvas._project_world(_canvas._polys.line_world_points(l))
		if lid == hovered_lid:
			_canvas._ci.draw_polyline(skel, ThemeProvider.COLOR_FACE_HOVER_OUTLINE, 3.0)
		if selected.has(lid):
			_canvas._ci.draw_polyline(skel, ThemeProvider.COLOR_FACE_SELECTED_OUTLINE, 2.0)


## An edge has no visible outline of its own -- every visible outline comes from a face's own fill or outline, or a
## ribbon-shape line (see CLAUDE.md). This draws
## only the selection/hover highlight, so an edge stays locatable while editing (Edge/Curve mode has
## no other way to see or confirm a click landed on it, and the face-selection overlay in
## `_draw_faces_and_edges` only fires for a whole-FACE selection, never an individual edge).
## The highlight color `_draw_one_edge` paints an edge with, before the layer-opacity multiply.
## A selected CUBIC edge gets its own deeper orange so the two curve approaches (one midpoint
## handle vs two endpoint handles) are distinguishable on canvas at a glance; STRAIGHT and QUAD
## share the ordinary selection amber, and hover is one cyan for every kind. Static and split out
## from the draw call purely so it's unit-testable without a draw pass.
static func edge_color(e: EdgeData, selected: bool) -> Color:
	if not selected:
		return ThemeProvider.COLOR_EDGE_HOVER
	if e.curve == EdgeData.CurveKind.CUBIC:
		return ThemeProvider.COLOR_EDGE_SELECTED_CUBIC
	return ThemeProvider.COLOR_EDGE_SELECTED


func paint_one_edge(e: EdgeData, eid: int, layer_opacity: float) -> void:
	if e.hidden:
		return
	var selected := not _canvas._selection_outline_hidden and _canvas._selection != null \
		and _canvas._selection.has(SelectionModel.Kind.EDGE, eid)
	var hovered := (hover_kind == SelectionModel.Kind.EDGE and hover_id == eid) or preview_e.has(eid)
	if not selected and not hovered:
		return
	var pa := Vector2(_canvas._doc.vertices.get_pos(e.a))
	var pb := Vector2(_canvas._doc.vertices.get_pos(e.b))
	var a := _canvas._world_screen(pa)
	var b := _canvas._world_screen(pb)
	var base_color := edge_color(e, selected)
	var color := Color(base_color.r, base_color.g, base_color.b, base_color.a * layer_opacity)
	var width := 3.0 if selected else _canvas.HOVER_EDGE_WIDTH
	if e.is_curved():
		_canvas._ci.draw_polyline(_canvas._curve_screen_points(e), color, width)
	else:
		_canvas._ci.draw_line(a, b, color, width)
