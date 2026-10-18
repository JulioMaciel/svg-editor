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


## `fid`'s slot in TRUE paint order (layer by layer, then z-slot), back = smallest -- `doc.faces.ids()`
## is store order, not paint order across layers.
static func paint_rank(doc: AssetDocument, fid: int) -> Vector2i:
	var layer := doc.faces.get_face(fid).layer
	return Vector2i(doc.layers.order().find(layer), doc.faces.ids_in_layer(layer).find(fid))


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


## Copies edge-curve data (kind + control-point offsets) from the edge running `src_from` ->
## `src_to` onto the edge running `dst_from` -> `dst_to`, so a bowed source edge makes its
## counterpart bow too instead of cutting a straight chord across the bulge -- cp1/cp2 are stored as
## *relative* offsets (see EdgeData's class doc), so copying them verbatim reproduces the same
## relative bow at the destination edge's own endpoints for free, already on whatever grid the
## source handles were already snapped to. No real curve-offset math (Minkowski sum) is attempted,
## same "cheap approximation" every other offset helper in this file (`ScaleOps._inset_loop`) accepts.
## QUAD's single control point is anchored to the chord midpoint, so
## it copies as-is regardless of either edge's stored a/b direction; CUBIC's two handles are each
## anchored to a specific endpoint (Inkscape-style), so they're swapped whenever the source and
## destination edges disagree on which way they're stored relative to the shared loop-walk
## direction. No-op if either edge is missing. Used by `VertexEdgeOps.split_face` (dst is the new half's own rewired boundary edge).
static func copy_edge_curve(doc: AssetDocument, src_from: int, src_to: int,
		dst_from: int, dst_to: int) -> void:
	var src_eid := doc.edges.find_between(src_from, src_to)
	var dst_eid := doc.edges.find_between(dst_from, dst_to)
	if src_eid == -1 or dst_eid == -1:
		return
	var se := doc.edges.get_edge(src_eid)
	var de := doc.edges.get_edge(dst_eid)
	de.curve = se.curve
	if se.curve == EdgeData.CurveKind.STRAIGHT:
		de.cp1 = Vector2.ZERO
		de.cp2 = Vector2.ZERO
		de.extra_cp1.clear()
		de.extra_cp2.clear()
		return
	if se.curve == EdgeData.CurveKind.QUAD:
		de.cp1 = se.cp1
		de.cp2 = Vector2.ZERO
		de.extra_cp1 = se.extra_cp1.duplicate()
		de.extra_cp2.clear()
		return
	var flip := (se.a != src_from) != (de.a != dst_from)
	if flip:
		de.cp1 = se.cp2
		de.cp2 = se.cp1
		de.extra_cp1 = se.extra_cp2.duplicate()
		de.extra_cp2 = se.extra_cp1.duplicate()
	else:
		de.cp1 = se.cp1
		de.cp2 = se.cp2
		de.extra_cp1 = se.extra_cp1.duplicate()
		de.extra_cp2 = se.extra_cp2.duplicate()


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


## Finds the minimal cycle of edges geometrically enclosing grid-space point `p` and returns its
## vertex-id loop (empty if `p` isn't enclosed by any cycle). Pure planar face-finding over the
## shared-vertex graph: builds directed half-edges (darts), walks each face orbit by turning as far
## clockwise as possible at every vertex, and keeps the smallest-area loop whose polygon contains p.
## The geometric heart of Face-mode bucket-fill — no UI, fully testable. Candidate edges are scoped
## exactly like Picker.nearest_edge (visible+unlocked layer, not per-shape hidden) — without this, a
## click could bucket-fill a loop from a hidden/locked layer or an unrelated shape elsewhere in the
## document that happens to geometrically enclose `p`, landing the new face on `ctx.active_layer`
## regardless of which layer actually owns that loop (a real bug: an empty-looking click filling in
## a completely unrelated shape). A locked Group is now just a locked sub-layer, already covered by
## the layer-lock check above.
static func enclosing_loop(doc: AssetDocument, p: Vector2) -> PackedInt32Array:
	# 1. Darts: each non-degenerate edge -> two directed half-edges at indices 2k / 2k+1, so the
	#    reverse of dart d is d ^ 1.
	var tail := PackedInt32Array()
	var head := PackedInt32Array()
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		if e.a == e.b:
			continue
		if not doc.layers.is_visible(e.layer) or doc.layers.is_locked(e.layer):
			continue
		if e.hidden:
			continue
		tail.append(e.a)
		head.append(e.b)
		tail.append(e.b)
		head.append(e.a)
	var nd := tail.size()
	if nd == 0:
		return PackedInt32Array()
	# 2. Around each vertex, order its outgoing darts by direction angle. next_around[d] = the dart
	#    immediately after d in that cyclic order (used to make the sharpest turn at each corner).
	var out_by_vertex: Dictionary[int, Array] = {}
	for d in nd:
		var t := int(tail[d])
		if not out_by_vertex.has(t):
			out_by_vertex[t] = ([] as Array)
		out_by_vertex[t].append(d)
	var next_around := PackedInt32Array()
	next_around.resize(nd)
	for t in out_by_vertex:
		var darts: Array = out_by_vertex[t]
		var tpos := Vector2(doc.vertices.get_pos(int(t)))
		darts.sort_custom(func(d1: int, d2: int) -> bool:
			var a1 := (Vector2(doc.vertices.get_pos(int(head[d1]))) - tpos).angle()
			var a2 := (Vector2(doc.vertices.get_pos(int(head[d2]))) - tpos).angle()
			return a1 < a2)
		var m := darts.size()
		for i in m:
			next_around[int(darts[i])] = int(darts[(i + 1) % m])
	# 3. Each face orbit = the dart-cycle reached by next_around[reverse(d)]. Walk every orbit once;
	#    keep the smallest-area simple loop whose polygon contains p.
	var visited := PackedInt32Array()
	visited.resize(nd)
	visited.fill(0)
	var best_loop := PackedInt32Array()
	var best_area := INF
	for start in nd:
		if visited[start] == 1:
			continue
		var loop := PackedInt32Array()
		var d := start
		while visited[d] == 0:
			visited[d] = 1
			loop.append(int(tail[d]))
			d = next_around[d ^ 1]
		if loop.size() < 3:
			continue
		var poly := PackedVector2Array()
		for vid in loop:
			poly.append(Vector2(doc.vertices.get_pos(int(vid))))
		var area := absf(PolyMath.signed_area(poly))
		if area <= 0.0:
			continue
		if not Geometry2D.is_point_in_polygon(p, poly):
			continue
		if area < best_area:
			best_area = area
			best_loop = loop
	return best_loop


## True if a face already references the same set of vertices as `loop` (i.e. that region is filled).
static func face_exists_for_loop(doc: AssetDocument, loop: PackedInt32Array) -> bool:
	var want := loop.duplicate()
	want.sort()
	for fid in doc.faces.ids():
		var got := doc.faces.get_face(fid).loop.duplicate()
		if got.size() != want.size():
			continue
		got.sort()
		if got == want:
			return true
	return false


## A curve control offset `v` reflected across an axis — negates the axis component (x for a
## vertical axis, y for horizontal). Shared by `mirror_edge_curves`/`flip_shape` (ShapeMirror keeps
## its own copy).
static func mirror_offset(v: Vector2, axis_vertical: bool) -> Vector2:
	return Vector2(-v.x, v.y) if axis_vertical else Vector2(v.x, -v.y)


## Reflects an ABSOLUTE world position `p` about the line `axis2` (a doubled coordinate -- see
## `flip_shape`'s own `axis2 := min+max` -- not a true single-coordinate axis, so the reflection is
## `axis2 - p.<axis>`, not `-p.<axis>` the way `_mirror_offset` treats a vertex-relative offset).
static func _mirror_point(p: Vector2, axis2: float, axis_vertical: bool) -> Vector2:
	return Vector2(axis2 - p.x, p.y) if axis_vertical else Vector2(p.x, axis2 - p.y)






































































## Which side of a selection mirrors onto which -- ShapeMirror (Mirror Shape, which picks its own
## axis) and `mirror_edge_curves` (the Copy Curve shortcuts, about the selection's bbox midline).
enum MirrorShapeDir { LEFT_TO_RIGHT, RIGHT_TO_LEFT, TOP_TO_BOTTOM, BOTTOM_TO_TOP }


## Which axis a Shape-mode selection flips across, in place, about its own bounding-box center --
## see `flip_shape`. Distinct from `MirrorShapeDir`: a flip has no "which side wins" (every vertex
## moves, not just one half), so there are only 2 values, not 4. HORIZONTAL reflects X (mirrors
## left<->right, `axis_vertical=true` in `_mirror_offset`'s convention); VERTICAL reflects Y
## (mirrors top<->bottom).
enum FlipDir { HORIZONTAL, VERTICAL }


## Axis-aligned min/max over a set of vertex ids -- unlike `ScaleOps.centroid_and_radius` (center +
## radius), `mirror_edge_curves`/`flip_shape` need the actual extent to derive their axis from.
static func vertex_bbox(doc: AssetDocument, vertex_ids: Array) -> Dictionary:
	var first := doc.vertices.get_pos(int(vertex_ids[0]))
	var min_v := first
	var max_v := first
	for v in vertex_ids:
		var p := doc.vertices.get_pos(int(v))
		min_v.x = minf(min_v.x, p.x)
		min_v.y = minf(min_v.y, p.y)
		max_v.x = maxf(max_v.x, p.x)
		max_v.y = maxf(max_v.y, p.y)
	return {"min": min_v, "max": max_v}

























## Face ids in `doc` whose ENTIRE loop is contained in `vset` (a Dictionary/Set of vertex ids, or
## anything else with a fast `.has(int)`) AND carry a gradient fill -- the "whole shape moved, not
## just reshaped" test both `EditTool`'s drag and `EditCommandsController.nudge`'s WASD move share, since a
## `FaceGradient`'s `p0`/`p1` are absolute world points with no vertex anchor of their own (see
## FaceGradient's own header comment) and only a true whole-shape translation should carry them
## along.
static func gradient_faces_fully_in(doc: AssetDocument, vset: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.gradient == null:
			continue
		var fully := true
		for ring in f.rings():
			for v in ring:
				if not vset.has(int(v)):
					fully = false
					break
			if not fully:
				break
		if fully:
			out.append(fid)
	return out


## Flips (mirrors in place) every vertex + curved-edge control offset in `target` about the
## selection's OWN bounding-box center -- a true in-place reflection. Distinct from Mirror Shape
## (replaces one half with a mirrored copy of the other, creating new ids) -- `flip_shape` never
## creates or destroys a vertex/edge/face id, it only moves/updates the ones already in `target`.
## One shared axis over the WHOLE selection (same "one bbox, not per-shape" convention
## `mirror_edge_curves` already uses via `TopologyQueries.selection_target`) -- flipping several
## shapes at once moves them as one rigid unit, not each one flipping about its own separate
## center. No-op if `target` has fewer than 2 vertices, or a zero-width/height extent on the
## flipped axis (nothing to flip against).
## A reflection inverts a polygon's winding (CW<->CCW) -- each affected face's own loop is reversed
## in place afterward (nothing currently reads a face's winding directly -- fill,
## export, and hand-drawn outline inset all recompute signed area from the live loop instead of
## assuming a direction -- but every other whole-shape reflection in this codebase treats "stays
## canonically wound" as an invariant, so this keeps flip_shape consistent rather than the one
## silent exception). A FaceGradient's axis (p0/p1) is deliberately left untouched, same as plain
## vertex-dragging already leaves it -- see FaceGradient's own doc comment.
static func flip_shape(doc: AssetDocument, target: Dictionary, axis: int) -> void:
	var vertex_ids: Array = target.get("vertices", [])
	if vertex_ids.size() < 2:
		return
	var axis_vertical := axis == FlipDir.HORIZONTAL
	var bbox := vertex_bbox(doc, vertex_ids)
	var min_v: Vector2 = bbox["min"]
	var max_v: Vector2 = bbox["max"]
	var axis2 := (min_v.x + max_v.x) if axis_vertical else (min_v.y + max_v.y)
	var extent := (max_v.x - min_v.x) if axis_vertical else (max_v.y - min_v.y)
	if is_equal_approx(extent, 0.0):
		return

	for v in vertex_ids:
		var vid := int(v)
		var p := doc.vertices.get_pos(vid)
		var np := Vector2(axis2 - p.x, p.y) if axis_vertical else Vector2(p.x, axis2 - p.y)
		doc.vertices.set_pos(vid, np)

	for e_id in target.get("edges", []):
		var e := doc.edges.get_edge(int(e_id))
		if e != null and e.is_curved():
			e.cp1 = mirror_offset(e.cp1, axis_vertical)
			e.cp2 = mirror_offset(e.cp2, axis_vertical)
			for i in e.extra_cp1.size():
				e.extra_cp1[i] = mirror_offset(e.extra_cp1[i], axis_vertical)
			for i in e.extra_cp2.size():
				e.extra_cp2[i] = mirror_offset(e.extra_cp2[i], axis_vertical)

	for f_id in target.get("faces", []):
		var f := doc.faces.get_face(int(f_id))
		if f != null:
			var reversed_loop := f.loop.duplicate()
			reversed_loop.reverse()
			doc.faces.set_loop(int(f_id), reversed_loop)
			if f.has_holes():
				var reversed_holes: Array[PackedInt32Array] = []
				for ring in f.holes:
					var reversed_ring := ring.duplicate()
					reversed_ring.reverse()
					reversed_holes.append(reversed_ring)
				doc.faces.set_holes(int(f_id), reversed_holes)
			if f.gradient != null:
				# p0/p1 are ABSOLUTE world positions (see FaceGradient's own header comment), unlike
				# a vertex-relative cp1/cp2 offset -- mirror them with the same axis2-reflection
				# formula the vertices above just got, not _mirror_offset's negation-about-zero.
				f.gradient.p0 = _mirror_point(f.gradient.p0, axis2, axis_vertical)
				f.gradient.p1 = _mirror_point(f.gradient.p1, axis2, axis_vertical)
