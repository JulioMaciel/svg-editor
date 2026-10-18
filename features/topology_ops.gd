class_name TopologyOps
extends RefCounted
## Pure topological mutations over an AssetDocument's stores. No UI, no input handling — the
## testable heart of the editor: vertex reuse, edge/face creation (with dedup), vertex move, and
## the delete-cascade that keeps the shared-vertex graph consistent. Callers emit `changed` and
## push undo snapshots around these.

## Rounds a grid-space point to the nearest 0.1 cell — the one fractional resolution any tool in
## this codebase is allowed to place a vertex at (decimal sub-grid, curve/gradient handles, and now
## Add-Line's ribbon offsets). Never finer than one decimal digit -- with
## ONE deliberate exception: a Layer Outline shape snaps to 0.01 (RingRefit.snap_point), since its
## 1px default width is only 1/8..1/16 of a cell (see .claude/docs/LAYER_OUTLINES.md).
static func snap_decimal(p: Vector2) -> Vector2:
	return Vector2(roundf(p.x * 10.0) / 10.0, roundf(p.y * 10.0) / 10.0)


## Whether one coordinate sits on the 0.1 grid (float32 storage noise tolerated) -- the one definition
## the Log to Clipboard `offgrid` flag and the move rules (`MoveLanding`, smart-align) share.
static func on_decimal_grid(v: float) -> bool:
	return is_equal_approx(v * 10.0, roundf(v * 10.0))


## Returns the vertex id at `cell`, creating one if none exists (so points are shared/reused). Every
## caller passes a whole-integer cell, but `cell: Vector2` (not `Vector2i`) keeps a fractional one from
## being silently truncated. Never use this for a computed position that must NOT land on another
## shape's vertex -- the lookup is document-wide (ShapeMirror mints its images for exactly that reason).
static func vertex_at_or_create(doc: AssetDocument, cell: Vector2) -> int:
	var existing := doc.vertices.find_at(cell)
	if existing != -1:
		return existing
	return doc.vertices.add(cell)


## Connects two vertices with an edge on `layer`. Rejects a self-edge (a == b → -1) and reuses an
## existing a–b edge instead of duplicating it. Returns the edge id.
static func connect_vertices(doc: AssetDocument, a: int, b: int, layer: int) -> int:
	if a == b:
		return -1
	var existing := doc.edges.find_between(a, b)
	if existing != -1:
		return existing
	return doc.edges.add(a, b, layer)



## Moves every edge along the closed `loop` onto `layer` -- a join (Bridge, Grow's delete mode) that
## absorbs another shape's sides into a face on `layer` keeps its whole outline there.
static func move_loop_edges_to_layer(doc: AssetDocument, loop: PackedInt32Array, layer: int) -> void:
	var n := loop.size()
	for i in n:
		var eid := doc.edges.find_between(int(loop[i]), int(loop[(i + 1) % n]))
		if eid != -1 and doc.edges.get_edge(eid).layer != layer:
			doc.edges.set_layer(eid, layer)


## Creates a face from an ordered loop of vertex ids (>= 3) on `layer`. Returns the face id, or -1
## if the loop is too short to bound an area.
static func close_face(doc: AssetDocument, loop: PackedInt32Array, layer: int, fill: Color) -> int:
	if loop.size() < 3:
		return -1
	return doc.faces.add(loop, layer, fill)














































## The 4 corner cells (CW from top-left) of the default square centered on `center`. `tile_period >
## 0` clamps into `[0, tile_period]` (a fixed-period doc); `tile_period <= 0` (freeform/infinite)
## leaves corners unclamped. Pure geometry — shared by `add_default_shape` (what's created) and the
## add-tool ghost preview (what's shown), so the preview always matches the real placement.
static func default_shape_corners(tile_period: int, center: Vector2i, half: int) -> Array[Vector2i]:
	half = maxi(1, half)
	if tile_period <= 0:
		var ux0 := center.x - half
		var uy0 := center.y - half
		var ux1 := center.x + half
		var uy1 := center.y + half
		return [Vector2i(ux0, uy0), Vector2i(ux1, uy0), Vector2i(ux1, uy1), Vector2i(ux0, uy1)]
	var n := tile_period
	var x0 := clampi(center.x - half, 0, n)
	var y0 := clampi(center.y - half, 0, n)
	var x1 := clampi(center.x + half, 0, n)
	var y1 := clampi(center.y + half, 0, n)
	if x1 <= x0:
		x0 = clampi(x1 - 1, 0, n)
		x1 = mini(x0 + 1, n)
	if y1 <= y0:
		y0 = clampi(y1 - 1, 0, n)
		y1 = mini(y0 + 1, n)
	var corners: Array[Vector2i] = [Vector2i(x0, y0), Vector2i(x1, y0), Vector2i(x1, y1), Vector2i(x0, y1)]
	return corners


## Drops a ready-made square shape centered on `center` (a face + its 4 boundary edges, all sharing
## the 4 corner vertices) — clamped into the doc's `tile_period` if it has one, else unclamped. The
## primary creation gesture. Returns the face id.
static func add_default_shape(doc: AssetDocument, center: Vector2i, half: int, layer: int, fill: Color) -> int:
	return add_polygon_shape(doc, default_shape_corners(doc.tile_period, center, half), layer, fill)


## Drops a closed polygon shape from an explicit corner loop (a face + one boundary edge per side,
## all sharing the loop's vertices). Generalizes add_default_shape to any corner count (square,
## triangle, hexagon, ...) — see ShapeTypes for the corner geometry. `edge_curves`, if non-empty, is
## a parallel array aligned to `corners`/edge index i (edge i runs corner i -> corner (i+1)%N): each
## non-empty entry is a {"curve","cp1","cp2"} dict (ShapeTypes.circle_edge_curves's own shape)
## applied to that edge right after creation, promoting it off STRAIGHT — e.g. Circle's 4 CUBIC
## arcs. Empty (the default) keeps every edge STRAIGHT, unchanged from before this param existed.
## Returns the face id.
static func add_polygon_shape(doc: AssetDocument, corners: Array[Vector2i], layer: int, fill: Color,
		edge_curves: Array[Dictionary] = []) -> int:
	var ids := PackedInt32Array()
	for c in corners:
		ids.append(doc.vertices.add(c))
	for i in ids.size():
		var eid := doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
		if i < edge_curves.size() and not edge_curves[i].is_empty():
			var ec: Dictionary = edge_curves[i]
			var e := doc.edges.get_edge(eid)
			e.curve = int(ec.get("curve", EdgeData.CurveKind.STRAIGHT))
			e.cp1 = ec.get("cp1", Vector2.ZERO)
			e.cp2 = ec.get("cp2", Vector2.ZERO)
	return doc.faces.add(ids, layer, fill)


## Copies `vertex_ids` (>=3, any pre-existing shared vertices, any order) into a brand-new face:
## fresh vertex ids at the exact same positions — never reusing the originals, so the new shape is
## a true, independent copy (dragging one never moves the other) — connected in angle-around-
## centroid order so the loop is always a clean, non-self-intersecting polygon regardless of the
## ids' input order. Returns the new face id, or -1 if fewer than 3 ids are given.
static func make_shape_from_vertices(doc: AssetDocument, vertex_ids: Array[int], layer: int, fill: Color) -> int:
	if vertex_ids.size() < 3:
		return -1
	var positions: Array[Vector2] = []
	for id in vertex_ids:
		positions.append(doc.vertices.get_pos(id))
	var centroid := Vector2.ZERO
	for p in positions:
		centroid += p
	centroid /= positions.size()
	positions.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return (a - centroid).angle() < (b - centroid).angle())
	var ids := PackedInt32Array()
	for p in positions:
		ids.append(doc.vertices.add(p))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, fill)


## Builds a Line through `cells`, in order (>= 2 points) -- the Line tool's commit op
## (.claude/docs/LINES.md). One vertex per cell (`vertex_at_or_create`, reusing/sharing an existing
## vertex at that position exactly like `add_line_shape`'s old ribbon path did), one EdgeData per
## consecutive pair, then `doc.lines.add` + `set_outline`. No curves, no extension past the clicked
## points -- Curve mode bends the chain's own edges afterward, same as any other shape's boundary.
## Returns the new line id, or -1 if fewer than 2 points are given.
static func add_line(doc: AssetDocument, cells: Array[Vector2], layer: int, width: float, color: Color, join: int, cap: int) -> int:
	if cells.size() < 2:
		return -1
	var chain := PackedInt32Array()
	for p in cells:
		chain.append(vertex_at_or_create(doc, p))
	for i in chain.size() - 1:
		connect_vertices(doc, chain[i], chain[i + 1], layer)
	var lid := doc.lines.add(chain, layer)
	doc.lines.set_outline(lid, width, color, join, cap)
	return lid


## Close Path / Open Path -- converts a Line into an ordinary closed face, or one boundary edge of
## an ordinary face back into a standalone Line, Figma's own toggle (.claude/docs/LINES.md). Both
## directions go through a shared candidate predicate used by BOTH the caller's own enablement
## check and the op itself, the Split/Hull discipline: the action can never be offered on
## something it would then refuse.

## `line_id`'s chain (>= 3 points) has no wrap edge yet connecting its last point back to its
## first -- the only thing that would make it illegal to close (a 2-point Line has no interior to
## enclose; an already-closed chain, which never legitimately happens today, is refused rather than
## silently reusing the coincident edge).
static func close_line_candidate(doc: AssetDocument, line_id: int) -> bool:
	var l := doc.lines.get_line(line_id)
	if l == null or l.chain.size() < 3:
		return false
	return doc.edges.find_between(int(l.chain[0]), int(l.chain[l.chain.size() - 1])) == -1


## Mints the wrap edge (a plain straight segment, same as any other freshly-connected boundary),
## creates a face whose loop is the chain as-is, and carries layer/hidden/name plus the Line's own
## outline across (mapped onto the face's own `outline_*`, always CENTER-aligned -- the same "SVG
## outlines are always centred" reasoning SvgToGrid._emit_stroke already documents; a Line's cap is
## dropped, a closed ring has none). The new face's own FILL is fully transparent -- closing a path
## should look like what it was a moment ago (an open outline, now closed), not suddenly become a
## solid block of colour; the user repaints it explicitly once they want a real fill. Returns the
## new face id, or -1 if `line_id` isn't a legal candidate.
static func close_line(doc: AssetDocument, line_id: int) -> int:
	if not close_line_candidate(doc, line_id):
		return -1
	var l := doc.lines.get_line(line_id)
	var chain := l.chain
	var layer := l.layer
	var hidden := l.hidden
	var name := l.name
	var has_outline := l.has_outline()
	var sw := l.outline_width
	var sc := l.outline_color
	var sj := l.outline_join
	connect_vertices(doc, int(chain[chain.size() - 1]), int(chain[0]), layer)
	var fid := doc.faces.add(chain, layer, Color(sc.r, sc.g, sc.b, 0.0))
	doc.faces.set_hidden(fid, hidden)
	doc.faces.set_name(fid, name)
	if has_outline:
		doc.faces.set_outline(fid, sw, sc, FaceData.OutlineAlign.CENTER, sj)
	doc.lines.remove(line_id)
	return fid


## `face_id` is an ordinary face (never a Component master-or-instance -- opening one would
## desync a resynced-every-tick instance) and
## `edge_id` is one of its own boundary edges, not shared with a neighboring face (opening a shared
## edge would leave the OTHER face with a hole in its own boundary).
static func open_face_candidate(doc: AssetDocument, face_id: int, edge_id: int) -> bool:
	var f := doc.faces.get_face(face_id)
	if f == null or f.has_holes():
		return false
	if f.component_master or ShapeComponentOps.is_shape_instance(doc, face_id):
		return false
	if not TopologyQueries.boundary_edge_ids(doc, face_id).has(edge_id):
		return false
	return TopologyQueries.faces_along_edge(doc, edge_id).size() <= 1


## Rotates the loop so the dropped edge's own two endpoints become the chain's last and first
## vertex (every OTHER boundary edge -- and any curve it carries -- rides along untouched, since
## only the cut edge itself is ever removed), creates a Line from it, carries layer/hidden/name plus
## the face's own outline across (align dropped -- an open path has none; cap defaults BUTT, the
## thing a closed outline never needed), then removes the face and the cut edge. Returns the new
## line id, or -1 if `(face_id, edge_id)` isn't a legal candidate. `edge_id` is the user's own
## Edge-mode selection -- "which edge gets dropped" is never guessed.
static func open_face(doc: AssetDocument, face_id: int, edge_id: int) -> int:
	if not open_face_candidate(doc, face_id, edge_id):
		return -1
	var f := doc.faces.get_face(face_id)
	var loop := f.loop
	var n := loop.size()
	var cut_i := -1
	for i in n:
		if doc.edges.find_between(int(loop[i]), int(loop[(i + 1) % n])) == edge_id:
			cut_i = i
			break
	if cut_i == -1:
		return -1
	var chain := PackedInt32Array()
	for k in n:
		chain.append(loop[(cut_i + 1 + k) % n])
	var layer := f.layer
	var hidden := f.hidden
	var name := f.name
	var has_outline := f.has_outline()
	var sw := f.outline_width
	var sc := f.outline_color
	var sj := f.outline_join
	doc.faces.remove(face_id)
	doc.edges.remove(edge_id)
	var lid := doc.lines.add(chain, layer)
	doc.lines.set_hidden(lid, hidden)
	doc.lines.set_name(lid, name)
	if has_outline:
		doc.lines.set_outline(lid, sw, sc, sj, LineData.LineCap.BUTT)
	return lid



# --- Compound shapes (.claude/docs/COMPOUND_SHAPES.md) ------------------------------------------
# One shape made of several closed outlines: a PRIMARY face (part_of == -1) plus "part" faces whose
# `part_of` points at it. A face is always a single loop, so this is how one Layers-panel row owns the
# hole-free pieces a holed region is split into -- pieces that TOUCH; a shape is never several disjoint
# islands (2026-09-26). Parts never chain.



















## Whole-document counts for the status bar (see StatusBar.set_model_counts): top-level layers,
## sub-layers, and real shapes. Compound parts (FaceData.part_of) are
## EXCLUDED from "shapes" -- the same rule `TopologyQueries.layer_shapes` applies per layer, since a part is not its
## own top-level Layers-panel row, and a count that included them would disagree with the panel
## right next to it. One pass over each store -- never `TopologyQueries.layer_shapes` per layer, which calls
## `TopologyQueries.boundary_edge_ids` per shape (see CLAUDE.md, "The per-frame draw path must stay linear").
## Returns {"layers", "sub_layers", "shapes"}.
static func document_counts(doc: AssetDocument) -> Dictionary:
	var layers := 0
	var sub_layers := 0
	for lid in doc.layers.order():
		if doc.layers.is_sub_layer(lid):
			sub_layers += 1
		else:
			layers += 1
	var shapes := 0
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.part_of == -1:  # a compound part is its primary's own shape, not another one
			shapes += 1
	return {"layers": layers, "sub_layers": sub_layers, "shapes": shapes}




































































































