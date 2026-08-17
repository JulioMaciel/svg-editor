class_name TopologyOps
extends RefCounted
## Pure topological mutations over an AssetDocument's stores. No UI, no input handling — the
## testable heart of the editor: vertex reuse, edge/face creation (with dedup), vertex move, and
## the delete-cascade that keeps the shared-vertex graph consistent. Callers emit `changed` and
## push undo snapshots around these.

## True if `p` sits off the integer grid — only Duplicate & Scale's Free mode ever produces such a
## position (see `_snap_positions`). `EditTool` uses this to lock Free-mode geometry against further
## edits (drag/dissolve/insert/curve-bend all refuse an off-grid vertex; delete is unaffected — see
## CLAUDE.md "Vertices stay integer grid coords, by convention").
static func is_off_grid(p: Vector2) -> bool:
	return not (is_equal_approx(p.x, roundf(p.x)) and is_equal_approx(p.y, roundf(p.y)))


static func vertex_is_off_grid(doc: AssetDocument, vid: int) -> bool:
	return is_off_grid(doc.vertices.get_pos(vid))


## An edge is locked (see `is_off_grid`) if either endpoint is off-grid.
static func edge_is_off_grid(doc: AssetDocument, eid: int) -> bool:
	var e := doc.edges.get_edge(eid)
	if e == null:
		return false
	return vertex_is_off_grid(doc, e.a) or vertex_is_off_grid(doc, e.b)


## Returns the vertex id at `cell`, creating one if none exists (so points are shared/reused). Every
## caller passes a whole-integer cell except `mirror_shape`'s own `mirror_of_vertex`, which can pass a
## fractional position when mirroring a Free-mode duplicate -- `cell: Vector2` (not `Vector2i`) so
## that case doesn't get silently truncated.
static func vertex_at_or_create(doc: AssetDocument, cell: Vector2) -> int:
	var existing := doc.vertices.find_at(cell)
	if existing != -1:
		return existing
	return doc.vertices.add(cell)


## Connects two vertices with an edge on `layer`. Rejects a self-edge (a == b → -1) and reuses an
## existing a–b edge instead of duplicating it. Returns the edge id.
static func connect_vertices(doc: AssetDocument, a: int, b: int, layer: int, stroke: Color, width: float,
		roughness: float = 0.0, bowing: float = 0.0, sketch_passes: int = 1,
		dash_length: float = 0.0, dash_gap: float = 0.0, cap: int = StrokeRibbon.Cap.ROUND,
		join: int = StrokeRibbon.Join.ROUND, line_count: int = 1, line_gap: float = 0.0) -> int:
	if a == b:
		return -1
	var existing := doc.edges.find_between(a, b)
	if existing != -1:
		return existing
	return doc.edges.add(a, b, layer, stroke, width, roughness, bowing, sketch_passes,
		dash_length, dash_gap, cap, join, line_count, line_gap)


## Creates a face from an ordered loop of vertex ids (>= 3) on `layer`. Returns the face id, or -1
## if the loop is too short to bound an area.
static func close_face(doc: AssetDocument, loop: PackedInt32Array, layer: int, fill: Color) -> int:
	if loop.size() < 3:
		return -1
	return doc.faces.add(loop, layer, fill)


## Moves a vertex to a new cell. Edges and faces follow automatically — they reference the id.
static func move_vertex(doc: AssetDocument, id: int, to_cell: Vector2i) -> void:
	doc.vertices.set_pos(id, to_cell)


## Doubles the document's coordinate resolution: every vertex position and every edge's curve
## control offset doubles (all still plain integers, just twice as fine), the tile period doubles
## (if set), and px_per_cell halves so the exported pixel size is unchanged. Always safe/lossless —
## the inverse, `scale_grid_down`, is the one that needs a `can_scale_grid_down` check first (see
## CLAUDE.md "Grid resolution scale").
static func scale_grid_up(doc: AssetDocument) -> void:
	for vid in doc.vertices.ids():
		doc.vertices.set_pos(vid, doc.vertices.get_pos(vid) * 2)
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		e.cp1 *= 2.0
		e.cp2 *= 2.0
	if doc.tile_period > 0:
		doc.tile_period *= 2
	doc.px_per_cell = maxi(1, doc.px_per_cell / 2)


## True if every vertex position and `tile_period` are evenly halvable — i.e. `scale_grid_down`
## would lose no precision. Curve control offsets (`cp1`/`cp2`) are always fractional already (see
## Domain model in CLAUDE.md), so halving them is never lossy and doesn't gate this.
static func can_scale_grid_down(doc: AssetDocument) -> bool:
	if doc.tile_period > 0 and doc.tile_period % 2 != 0:
		return false
	for vid in doc.vertices.ids():
		var p := doc.vertices.get_pos(vid)
		if not (is_equal_approx(fmod(p.x, 2.0), 0.0) and is_equal_approx(fmod(p.y, 2.0), 0.0)):
			return false
	return true


## Inverse of `scale_grid_up` — halves every vertex position and curve control offset, halves the
## tile period (if set), and doubles px_per_cell. Caller must check `can_scale_grid_down` first;
## calling this when it's false would silently round vertices onto each other.
static func scale_grid_down(doc: AssetDocument) -> void:
	for vid in doc.vertices.ids():
		doc.vertices.set_pos(vid, doc.vertices.get_pos(vid) * 0.5)
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		e.cp1 *= 0.5
		e.cp2 *= 0.5
	if doc.tile_period > 0:
		doc.tile_period /= 2
	doc.px_per_cell *= 2


## Scales every vertex position by `factor` around `center` (both grid-space), rounding each result
## to the nearest whole cell -- unlike `scale_grid_up`/`_down`'s exact doubling/halving, `factor` is
## typically irrational (e.g. the Reference panel's 1.1-per-click growth), so this is lossy by
## design; vertices stay integer-grid by convention regardless (see CLAUDE.md "Vertices stay integer
## grid coords, by convention"). Curve control offsets scale too, same as the grid-scale ops, but
## are left fractional (they always are). Backs the Reference panel's "scale the whole drawing too"
## toggle, anchored on the reference rect's own center so art stays aligned under it.
static func scale_document_around(doc: AssetDocument, center: Vector2, factor: float) -> void:
	for vid in doc.vertices.ids():
		var p := doc.vertices.get_pos(vid)
		doc.vertices.set_pos(vid, (center + (p - center) * factor).round())
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		e.cp1 *= factor
		e.cp2 *= factor


## Deletes a vertex and cascades: removes every edge and face that referenced it, then prunes any
## OTHER vertex those removed edges/faces left with no remaining owner (a junction/dead-end vertex's
## neighbors, e.g. a branch's far tip) -- same "no dangling orphan" rule delete_edge already applies
## to its own two endpoints, just extended to every neighbor a multi-edge/face cascade can strand.
static func delete_vertex(doc: AssetDocument, id: int) -> void:
	var neighbors: Dictionary[int, bool] = {}
	for eid in doc.edges.using_vertex(id):
		var e := doc.edges.get_edge(eid)
		var other := e.b if e.a == id else e.a
		if other != id:
			neighbors[other] = true
		doc.edges.remove(eid)
	for fid in doc.faces.using_vertex(id):
		var f := doc.faces.get_face(fid)
		for v in f.loop:
			if int(v) != id:
				neighbors[int(v)] = true
		doc.faces.remove(fid)
	doc.vertices.remove(id)
	for nid in neighbors:
		_prune_if_orphaned(doc, nid)


## Deletes an edge, then prunes each endpoint that's left with no other edge or face using it —
## a shared endpoint stays put. Mirrors industry-standard vector-editor behavior (Figma etc.): an
## orphaned point left dangling after its last edge is gone is noise, not intentional geometry.
static func delete_edge(doc: AssetDocument, id: int) -> void:
	var e := doc.edges.get_edge(id)
	if e == null:
		return
	var a := e.a
	var b := e.b
	doc.edges.remove(id)
	_prune_if_orphaned(doc, a)
	_prune_if_orphaned(doc, b)


static func _prune_if_orphaned(doc: AssetDocument, vid: int) -> void:
	if doc.edges.using_vertex(vid).is_empty() and doc.faces.using_vertex(vid).is_empty():
		doc.vertices.remove(vid)


static func delete_face(doc: AssetDocument, id: int) -> void:
	doc.faces.remove(id)


## Deletes a layer and all edges/faces assigned to it -- cascading first into any sub-layers of
## `layer_id` (one level only, so this never recurses past a single nested call; a sub-layer itself
## has no children of its own, see LayerData.parent_id).
static func delete_layer(doc: AssetDocument, layer_id: int) -> void:
	for child_id in doc.layers.children_of(layer_id):
		delete_layer(doc, child_id)
	for eid in doc.edges.ids_in_layer(layer_id):
		doc.edges.remove(eid)
	for fid in doc.faces.ids_in_layer(layer_id):
		doc.faces.remove(fid)
	doc.layers.remove(layer_id)


## Case-insensitive isolated-directional-word detector -- backs "Directional duplicate naming" (see
## CLAUDE.md): a name whose only directional cue is exactly one of "left"/"right"/"l"/"r", set off
## from surrounding letters by anything else (space, underscore, digit, hyphen, or string start/end
## -- NOT plain regex \b, which treats "_" as a word char and would miss "eye_L") gets that word
## replaced with its opposite, preserving the matched word's own case style (ALL CAPS / Capitalized /
## lowercase). "leftover" or "Real" don't match -- the letters run straight into the rest of the
## word. Returns "" if no such word is found, the signal callers use to fall back to the plain
## "<name> copy" convention instead. Only the first match is swapped -- multiple directional words in
## one name is not a supported case.
static func opposite_directional_name(name: String) -> String:
	var re := RegEx.new()
	re.compile("(?<![a-z])(left|right|l|r)(?![a-z])")
	var m := re.search(name.to_lower())
	if m == null:
		return ""
	var opposite_of: Dictionary[String, String] = {"left": "right", "right": "left", "l": "r", "r": "l"}
	var opposite_lower: String = opposite_of[m.get_string(0)]
	var start := m.get_start()
	var end := m.get_end()
	var original := name.substr(start, end - start)
	var opposite := opposite_lower
	if original == original.to_upper():
		opposite = opposite_lower.to_upper()
	elif original == original.capitalize():
		opposite = opposite_lower.capitalize()
	return name.substr(0, start) + opposite + name.substr(end)


## Maps `seed_id` (a `TopologyOps.shape_component`-shaped `comp`'s own FACE/EDGE seed) to its
## duplicate inside `new_ids` -- the `{"vertices","edges","faces"}` Dictionary
## `ClipboardOps.paste_selection` returns. Relies on `comp`/`new_ids` sharing the same index order
## (paste_selection rebuilds each array in exactly the order `ClipboardOps._build_blob` read it from
## `comp`), so `seed_id`'s position in `comp`'s list is `new_ids`' list's position for its copy.
## Returns -1 if `seed_id` isn't found.
static func mapped_new_seed(kind: int, seed_id: int, comp: Dictionary, new_ids: Dictionary) -> int:
	var key := "faces" if kind == SelectionModel.Kind.FACE else "edges"
	var src_ids: Array = comp.get(key, [])
	var idx := src_ids.find(seed_id)
	if idx == -1:
		return -1
	var dst_ids: Array = new_ids.get(key, [])
	if idx >= dst_ids.size():
		return -1
	return int(dst_ids[idx])


## Duplicates `layer_id` into a new layer directly above it: clones every vertex used by that
## layer's edges/faces (so the copy is fully independent, not sharing points with the original),
## then clones the edges/faces onto the new layer. Returns the new layer id, or -1 if `layer_id`
## doesn't exist. If `layer_id` is itself a sub-layer, the copy is a sub-layer of the same parent
## (never promoted to top-level) -- does NOT duplicate a top-level layer's own sub-layers, only its
## direct shapes, same as before. See "Directional duplicate naming" (CLAUDE.md): if the source
## layer's name carries a lone left/right cue, the copy is named with the opposite term (instead of
## "<name> copy") and its whole duplicated geometry is flipped horizontally in place
## (`flip_shape`, about its own bounding-box center) -- e.g. "eye L" duplicates straight into a
## correctly mirrored "eye R", not a second left eye.
static func duplicate_layer(doc: AssetDocument, layer_id: int) -> int:
	if not doc.layers.has(layer_id):
		return -1
	var src := doc.layers.get_layer(layer_id)
	var swapped_name := opposite_directional_name(src.name)
	var new_name := swapped_name if swapped_name != "" else src.name + " copy"
	var new_id := doc.layers.add_sub_layer(src.parent_id, new_name) if src.parent_id != -1 \
		else doc.layers.add(new_name)
	doc.layers.reorder(new_id, doc.layers.index_of(layer_id) + 1)
	var nl := doc.layers.get_layer(new_id)
	nl.visible = src.visible
	nl.opacity = src.opacity
	var vmap: Dictionary[int, int] = {}
	var new_edge_ids: Array[int] = []
	var new_face_ids: Array[int] = []
	for eid in doc.edges.ids_in_layer(layer_id):
		var e := doc.edges.get_edge(eid)
		var na := _dup_vertex(doc, vmap, e.a)
		var nb := _dup_vertex(doc, vmap, e.b)
		var neid := doc.edges.add(na, nb, new_id, e.stroke, e.width, e.roughness, e.bowing,
			e.sketch_passes, e.dash_length, e.dash_gap, e.cap, e.join, e.line_count, e.line_gap)
		var ne := doc.edges.get_edge(neid)
		ne.curve = e.curve
		ne.cp1 = e.cp1
		ne.cp2 = e.cp2
		ne.extra_cp1 = e.extra_cp1.duplicate()
		ne.extra_cp2 = e.extra_cp2.duplicate()
		ne.name = e.name
		if e.gradient != null:
			ne.gradient = e.gradient.clone()
		new_edge_ids.append(neid)
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		var new_loop := PackedInt32Array()
		for v in f.loop:
			new_loop.append(_dup_vertex(doc, vmap, int(v)))
		var nfid := doc.faces.add(new_loop, new_id, f.fill)
		if f.gradient != null:
			doc.faces.set_gradient(nfid, f.gradient.clone())
		doc.faces.get_face(nfid).name = f.name
		new_face_ids.append(nfid)
	if swapped_name != "":
		flip_shape(doc, {"vertices": vmap.values(), "edges": new_edge_ids, "faces": new_face_ids}, FlipDir.HORIZONTAL)
	return new_id


## Vertex clone helper for `duplicate_layer`: returns `vid`'s clone in `map`, creating one (at the
## same position + `offset`) on first use so shared vertices among the duplicated set stay shared
## in the copy too.
static func _dup_vertex(doc: AssetDocument, map: Dictionary, vid: int, offset: Vector2i = Vector2i.ZERO) -> int:
	if map.has(vid):
		return int(map[vid])
	var nv := doc.vertices.add(doc.vertices.get_pos(vid) + Vector2(offset))
	map[vid] = nv
	return nv


## Uniform scale-from-center (every vertex moves proportionally to its distance from center) vs.
## fixed inward offset (every edge of a face loop moves inward by the same distance — a basic
## polygon inset, not a general Clipper-grade offset). Duplicate & Scale lets the user toggle
## between the two mid-gesture (right-click) — see DuplicateScaleTool.
enum ScaleMode { UNIFORM, INSET }


## Average position (center) and the max distance from it to any vertex (radius) for a set of
## vertex ids — the fixed reference frame Duplicate & Scale computes once per gesture (the original
## never moves, only the scaled duplicate/preview does). Empty input returns a zeroed center/radius.
static func centroid_and_radius(doc: AssetDocument, vertex_ids: Array) -> Dictionary:
	if vertex_ids.is_empty():
		return {"center": Vector2.ZERO, "radius": 0.0}
	var sum := Vector2.ZERO
	for v in vertex_ids:
		sum += Vector2(doc.vertices.get_pos(int(v)))
	var center := sum / float(vertex_ids.size())
	var radius := 0.0
	for v in vertex_ids:
		radius = maxf(radius, center.distance_to(Vector2(doc.vertices.get_pos(int(v)))))
	return {"center": center, "radius": radius}


## The uniform scale-from-center factor for shrinking (positive `shrink`) or growing (negative
## `shrink`) a shape of `radius` grid units — 1.0 (no-op) if `radius` is degenerate (a single point,
## nothing to scale against). Only floored at 0.0 (never negative/flipped); no ceiling, so growth is
## unbounded.
static func _scale_factor(radius: float, shrink: float) -> float:
	if radius <= 0.0:
		return 1.0
	return maxf((radius - shrink) / radius, 0.0)


## Each `target` vertex's scaled/inset position (fractional grid-space — Snap-mode rounding, if any,
## happens only at commit time, see `_snap_positions`). Shared math for both the live preview and
## the actual duplicate-commit below, so they can never drift apart. UNIFORM scales every vertex from `center` by the
## same factor; INSET overrides that with a true per-face inward offset (`_inset_loop`) for any
## vertex that's part of at least one face loop in `target` (averaged if shared by more than one —
## an approximation, see `_inset_loop`'s own doc comment), leaving standalone/open-line vertices on
## the UNIFORM fallback since "inward" has no meaning for an edge with no face.
static func _scaled_positions(doc: AssetDocument, target: Dictionary, center: Vector2, radius: float,
		shrink: float, mode: int) -> Dictionary:
	var factor := _scale_factor(radius, shrink)
	var out: Dictionary[int, Vector2] = {}
	var verts: Array = target.get("vertices", [])
	for v in verts:
		var vid := int(v)
		out[vid] = center + (Vector2(doc.vertices.get_pos(vid)) - center) * factor
	if mode != ScaleMode.INSET:
		return out
	var sums: Dictionary[int, Vector2] = {}
	var counts: Dictionary[int, int] = {}
	var faces: Array = target.get("faces", [])
	for f_id in faces:
		var f := doc.faces.get_face(int(f_id))
		if f == null:
			continue
		var loop_pts := PackedVector2Array()
		for v in f.loop:
			loop_pts.append(Vector2(doc.vertices.get_pos(int(v))))
		var inset_pts := _inset_loop(loop_pts, shrink)
		for i in f.loop.size():
			var vid := int(f.loop[i])
			var prev_sum: Vector2 = sums.get(vid, Vector2.ZERO)
			sums[vid] = prev_sum + inset_pts[i]
			var prev_count: int = counts.get(vid, 0)
			counts[vid] = prev_count + 1
	for vid in sums:
		var s: Vector2 = sums[vid]
		var cnt: int = counts[vid]
		out[int(vid)] = s / float(cnt)
	return out


## Preview-only (no doc mutation) fractional geometry for `target` scaled/inset from `center` —
## the live ghost drawn while Duplicate & Scale's gesture is in progress. Returns
## `{"faces": Array[PackedVector2Array], "edges": Array[PackedVector2Array]}`: one polygon per face
## loop, plus one polyline per target edge NOT already covered by one of those face outlines (so a
## face's own boundary edge isn't drawn twice). Snap mode's points are rounded to the same integer
## grid the commit will actually land on (see `_snap_positions`); Free mode's are left fractional —
## either way the preview matches the commit exactly. A face's loop is walked edge-by-edge and
## curve-sampled (scaled `cp1`/`cp2`, same as `commit_duplicate_scaled`) when `doc.curved_faces` is
## on, mirroring `CanvasView._curved_face_points` — straight loop points otherwise — so a curved
## boundary bows in the live preview instead of only appearing once committed.
static func preview_scaled_geometry(doc: AssetDocument, target: Dictionary, center: Vector2, radius: float,
		shrink: float, mode: int, free_placement: bool = false) -> Dictionary:
	var positions := _scaled_positions(doc, target, center, radius, shrink, mode)
	var snapped := _snap_positions(positions, free_placement)
	var factor := _scale_factor(radius, shrink)
	var out_faces: Array[PackedVector2Array] = []
	var covered: Dictionary[int, bool] = {}
	var faces: Array = target.get("faces", [])
	for f_id in faces:
		var fid := int(f_id)
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		out_faces.append(_scaled_face_points(doc, f, snapped, factor))
		for eid in boundary_edge_ids(doc, fid):
			covered[eid] = true
	var out_edges: Array[PackedVector2Array] = []
	var edges: Array = target.get("edges", [])
	for e_id in edges:
		var eid := int(e_id)
		if covered.has(eid):
			continue
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		var pa: Vector2 = snapped[e.a]
		var pb: Vector2 = snapped[e.b]
		if e.is_curved():
			var tmp := EdgeData.new()
			tmp.curve = e.curve
			tmp.cp1 = e.cp1 * factor
			tmp.cp2 = e.cp2 * factor
			out_edges.append(tmp.sample(pa, pb, 24))
		else:
			out_edges.append(PackedVector2Array([pa, pb]))
	return {"faces": out_faces, "edges": out_edges}


## Face `f`'s scaled/snapped boundary as a closed-but-not-duplicated point list — straight loop
## points when `doc.curved_faces` is off, otherwise walks each side via `_scaled_edge_segment` and
## concatenates (consecutive sides share their joining vertex, so each side after the first skips
## its own first point), same idiom as `FaceBoundarySampler.face_polygon`/`CanvasView
## ._curved_face_points` but reading `snapped` preview positions instead of live doc ones.
static func _scaled_face_points(doc: AssetDocument, f: FaceData, snapped: Dictionary, factor: float) -> PackedVector2Array:
	if not doc.curved_faces:
		var straight := PackedVector2Array()
		for v in f.loop:
			straight.append(snapped[int(v)])
		return straight
	var pts := PackedVector2Array()
	var n := f.loop.size()
	for i in n:
		var va := int(f.loop[i])
		var vb := int(f.loop[(i + 1) % n])
		var seg := _scaled_edge_segment(doc, va, vb, snapped, factor)
		for j in seg.size():
			if i > 0 and j == 0:
				continue
			pts.append(seg[j])
	if pts.size() > 1 and pts[0] == pts[pts.size() - 1]:
		pts.resize(pts.size() - 1)
	return pts


## One boundary side's scaled/snapped sample, `va`->`vb` order (straight chord if there's no
## matching edge, or it isn't curved). Curve control offsets are scaled by `factor` exactly like
## `commit_duplicate_scaled` writes them, so the preview curve matches what gets committed.
static func _scaled_edge_segment(doc: AssetDocument, va: int, vb: int, snapped: Dictionary, factor: float) -> PackedVector2Array:
	var pa: Vector2 = snapped[va]
	var pb: Vector2 = snapped[vb]
	var eid := doc.edges.find_between(va, vb)
	if eid == -1:
		return PackedVector2Array([pa, pb])
	var e := doc.edges.get_edge(eid)
	if not e.is_curved():
		return PackedVector2Array([pa, pb])
	var e_pa: Vector2 = snapped[e.a]
	var e_pb: Vector2 = snapped[e.b]
	var tmp := EdgeData.new()
	tmp.curve = e.curve
	tmp.cp1 = e.cp1 * factor
	tmp.cp2 = e.cp2 * factor
	var seg := tmp.sample(e_pa, e_pb, 24)
	if va != e.a:
		seg.reverse()
	return seg


## `positions` (Vector2, grid-space, fractional) -> the positions the commit will actually write.
## `free_placement == false` (Snap, the default) rounds each vertex independently to VertexStore's
## grid — simple, but can nudge a symmetric shape slightly off-symmetric when `center` itself isn't
## already an integer point (two vertices placed symmetrically opposite each other can round
## unevenly, since each rounding is oblivious to the other). `free_placement == true` (Free) does
## NOT round at all — every vertex lands at its exact scaled/inset fractional position, genuinely
## off-grid (VertexStore stores float positions; every other tool still only ever writes whole
## integers, so this is the one deliberate exception — see CLAUDE.md "Vertices stay integer grid
## coords, always").
static func _snap_positions(positions: Dictionary, free_placement: bool) -> Dictionary:
	var out: Dictionary[int, Vector2] = {}
	if free_placement:
		for vid in positions:
			out[int(vid)] = positions[vid]
		return out
	for vid in positions:
		var p: Vector2 = positions[vid]
		out[int(vid)] = p.round()
	return out


## Commits `target`'s scaled/inset duplicate into the document: one new vertex per target vertex (at
## its scaled position — rounded to VertexStore's integer grid for Snap, left fully fractional for
## Free, see `_snap_positions`), one new edge per target edge (every field cloned — same as
## `duplicate_layer` — with `cp1`/`cp2` scaled by the uniform factor even in INSET mode, since a
## curve offset has no well-defined "inward" of its own), one new face per target face (`fill` +
## `gradient.clone()`, its axis points transformed by the same center/factor so the copy's gradient
## starts pre-fit to its new size rather than stranded at the original's). Returns the new ids
## `{"vertices":Array[int],"edges":Array[int],"faces":Array[int]}` for the caller to select. The
## vertex remap (`vmap`) is shared across edges/faces so a vertex used by several of them (the normal
## case for a whole connected shape) is only cloned once.
static func commit_duplicate_scaled(doc: AssetDocument, target: Dictionary, center: Vector2, radius: float,
		shrink: float, mode: int, free_placement: bool = false) -> Dictionary:
	var positions := _scaled_positions(doc, target, center, radius, shrink, mode)
	var snapped := _snap_positions(positions, free_placement)
	var factor := _scale_factor(radius, shrink)
	var vmap: Dictionary[int, int] = {}
	var new_vertices: Array[int] = []
	var verts: Array = target.get("vertices", [])
	for v in verts:
		var vid := int(v)
		var nv := doc.vertices.add(snapped[vid])
		vmap[vid] = nv
		new_vertices.append(nv)
	var new_edges: Array[int] = []
	var edges: Array = target.get("edges", [])
	for e_id in edges:
		var e := doc.edges.get_edge(int(e_id))
		if e == null:
			continue
		var neid := doc.edges.add(vmap[e.a], vmap[e.b], e.layer, e.stroke, e.width, e.roughness, e.bowing,
			e.sketch_passes, e.dash_length, e.dash_gap, e.cap, e.join, e.line_count, e.line_gap)
		var ne := doc.edges.get_edge(neid)
		ne.curve = e.curve
		ne.cp1 = e.cp1 * factor
		ne.cp2 = e.cp2 * factor
		if e.gradient != null:
			ne.gradient = e.gradient.clone()  # no scaling needed -- axis is derived fresh from the new edge's own geometry
		new_edges.append(neid)
	var new_faces: Array[int] = []
	var faces: Array = target.get("faces", [])
	for f_id in faces:
		var f := doc.faces.get_face(int(f_id))
		if f == null:
			continue
		var new_loop := PackedInt32Array()
		for v in f.loop:
			new_loop.append(vmap[int(v)])
		var nfid := doc.faces.add(new_loop, f.layer, f.fill)
		if f.gradient != null:
			var g := f.gradient.clone()
			g.p0 = center + (g.p0 - center) * factor
			g.p1 = center + (g.p1 - center) * factor
			doc.faces.set_gradient(nfid, g)
		new_faces.append(nfid)
	return {"vertices": new_vertices, "edges": new_edges, "faces": new_faces}


## Insets a closed polygon loop (`pts`, in order) inward by `dist` grid units (negative `dist`
## offsets outward instead — growing the loop): offsets each edge along its inward normal, then
## intersects each pair of adjacent offset edges (as infinite lines, not just their own segments)
## for the new corner position. A basic polygon offset — not a general straight-skeleton/Clipper
## implementation — so a concave corner sharper than `dist` can produce a self-intersecting result;
## acceptable for this project's grid-based shapes, not general-purpose. Winding-agnostic: "inward"
## is whichever side the shoelace signed area says the interior is on.
static func _inset_loop(pts: PackedVector2Array, dist: float) -> PackedVector2Array:
	var n := pts.size()
	if n < 3 or dist == 0.0:
		return pts.duplicate()
	var winding := 1.0 if _signed_area(pts) >= 0.0 else -1.0
	var edge_points := PackedVector2Array()
	var edge_dirs := PackedVector2Array()
	edge_points.resize(n)
	edge_dirs.resize(n)
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var dir := (b - a).normalized()
		var normal := Vector2(-dir.y, dir.x) * winding
		edge_points[i] = a + normal * dist
		edge_dirs[i] = dir
	var out := PackedVector2Array()
	out.resize(n)
	for i in n:
		var prev := (i - 1 + n) % n
		out[i] = _line_intersection(edge_points[prev], edge_dirs[prev], edge_points[i], edge_dirs[i])
	return out


## Intersection of infinite lines `p1 + t*d1` and `p2 + s*d2` — falls back to `p1` for
## (near-)parallel lines (a straight run of collinear edges), rather than dividing by ~zero.
static func _line_intersection(p1: Vector2, d1: Vector2, p2: Vector2, d2: Vector2) -> Vector2:
	var denom := d1.x * d2.y - d1.y * d2.x
	if absf(denom) < 0.0001:
		return p1
	var diff := p2 - p1
	var t := (diff.x * d2.y - diff.y * d2.x) / denom
	return p1 + d1 * t


## Reassigns every edge/face in `layer_id` to the layer immediately below it, then removes the
## now-empty source layer (plain remove, not delete_layer — the entities already moved out).
## Returns false (no-op) if `layer_id` is already bottom-most or unknown.
static func merge_layer_down(doc: AssetDocument, layer_id: int) -> bool:
	var order := doc.layers.order()
	var idx := order.find(layer_id)
	if idx <= 0:
		return false
	var target := order[idx - 1]
	for eid in doc.edges.ids_in_layer(layer_id):
		doc.edges.set_layer(eid, target)
	for fid in doc.faces.ids_in_layer(layer_id):
		doc.faces.set_layer(fid, target)
	doc.layers.remove(layer_id)
	return true


## Reassigns the selection's edges/faces to `target_layer`. Vertices are layer-agnostic and skipped.
static func move_selection_to_layer(doc: AssetDocument, selection: SelectionModel, target_layer: int) -> void:
	if not doc.layers.has(target_layer):
		return
	for eid in selection.of_kind(SelectionModel.Kind.EDGE):
		doc.edges.set_layer(eid, target_layer)
	for fid in selection.of_kind(SelectionModel.Kind.FACE):
		doc.faces.set_layer(fid, target_layer)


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
static func add_default_shape(doc: AssetDocument, center: Vector2i, half: int, layer: int, fill: Color, stroke: Color, width: float,
		roughness: float = 0.0, bowing: float = 0.0, sketch_passes: int = 1,
		dash_length: float = 0.0, dash_gap: float = 0.0, cap: int = StrokeRibbon.Cap.ROUND,
		join: int = StrokeRibbon.Join.ROUND, line_count: int = 1, line_gap: float = 0.0) -> int:
	return add_polygon_shape(doc, default_shape_corners(doc.tile_period, center, half), layer, fill, stroke, width,
		roughness, bowing, sketch_passes, dash_length, dash_gap, cap, join, line_count, line_gap)


## Drops a closed polygon shape from an explicit corner loop (a face + one boundary edge per side,
## all sharing the loop's vertices). Generalizes add_default_shape to any corner count (square,
## triangle, hexagon, ...) — see ShapeTypes for the corner geometry. `edge_curves`, if non-empty, is
## a parallel array aligned to `corners`/edge index i (edge i runs corner i -> corner (i+1)%N): each
## non-empty entry is a {"curve","cp1","cp2"} dict (ShapeTypes.circle_edge_curves's own shape)
## applied to that edge right after creation, promoting it off STRAIGHT — e.g. Circle's 4 CUBIC
## arcs. Empty (the default) keeps every edge STRAIGHT, unchanged from before this param existed.
## Returns the face id.
static func add_polygon_shape(doc: AssetDocument, corners: Array[Vector2i], layer: int, fill: Color, stroke: Color, width: float,
		roughness: float = 0.0, bowing: float = 0.0, sketch_passes: int = 1,
		dash_length: float = 0.0, dash_gap: float = 0.0, cap: int = StrokeRibbon.Cap.ROUND,
		join: int = StrokeRibbon.Join.ROUND, line_count: int = 1, line_gap: float = 0.0,
		edge_curves: Array[Dictionary] = []) -> int:
	var ids := PackedInt32Array()
	for c in corners:
		ids.append(doc.vertices.add(c))
	for i in ids.size():
		var eid := doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer, stroke, width, roughness, bowing, sketch_passes,
			dash_length, dash_gap, cap, join, line_count, line_gap)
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
static func make_shape_from_vertices(doc: AssetDocument, vertex_ids: Array[int], layer: int, fill: Color, stroke: Color, width: float,
		roughness: float = 0.0, bowing: float = 0.0, sketch_passes: int = 1,
		dash_length: float = 0.0, dash_gap: float = 0.0, cap: int = StrokeRibbon.Cap.ROUND,
		join: int = StrokeRibbon.Join.ROUND, line_count: int = 1, line_gap: float = 0.0) -> int:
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
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer, stroke, width, roughness, bowing, sketch_passes,
			dash_length, dash_gap, cap, join, line_count, line_gap)
	return doc.faces.add(ids, layer, fill)


## Builds an open polyline through `cells`, in order — no face. Reuses/shares vertices at existing
## points via vertex_at_or_create (same as add_polygon_shape's corners), and dedups/rejects
## self-edges via connect_vertices (so a repeated/coincident cell is a no-op, not a crash). Returns
## the vertex id chain.
static func add_open_polyline(doc: AssetDocument, cells: Array[Vector2i], layer: int, stroke: Color, width: float,
		roughness: float = 0.0, bowing: float = 0.0, sketch_passes: int = 1,
		dash_length: float = 0.0, dash_gap: float = 0.0, cap: int = StrokeRibbon.Cap.ROUND,
		join: int = StrokeRibbon.Join.ROUND, line_count: int = 1, line_gap: float = 0.0) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for c in cells:
		ids.append(vertex_at_or_create(doc, c))
	for i in ids.size() - 1:
		connect_vertices(doc, ids[i], ids[i + 1], layer, stroke, width, roughness, bowing, sketch_passes,
			dash_length, dash_gap, cap, join, line_count, line_gap)
	return ids


## Inserts a new vertex at `pos` onto edge `edge_id`: splits the edge (a,b) into (a,V) and (V,b),
## and inserts V between a and b in every face loop where they're adjacent (so the shape stays
## consistent). If the edge is curved, it's subdivided at the curve parameter nearest `pos` so
## both halves keep its bow (an approximation — `pos` itself stays the exact split point; only the
## two halves' control offsets come from the subdivision). `pos` is normally a whole-cell integer
## point, except in decimal-grid mode (see CanvasView/EditTool "Decimal (0.1) sub-grid"), where it
## can land on a 0.1-aligned fractional point instead. Returns the new vertex id, or -1 if the edge
## is gone. Headline op for click-edge-to-add.
static func insert_vertex_on_edge(doc: AssetDocument, edge_id: int, pos: Vector2) -> int:
	var e := doc.edges.get_edge(edge_id)
	if e == null:
		return -1
	var a := e.a
	var b := e.b
	# `pos` coinciding with an endpoint (e.g. a near-miss click that still rounds to that vertex's
	# own grid cell) must not spawn a coincident duplicate vertex — just hand back the existing one.
	if doc.vertices.get_pos(a) == pos:
		return a
	if doc.vertices.get_pos(b) == pos:
		return b
	var layer := e.layer
	var stroke := e.stroke
	var width := e.width
	var roughness := e.roughness
	var bowing := e.bowing
	var sketch_passes := e.sketch_passes
	var dash_length := e.dash_length
	var dash_gap := e.dash_gap
	var cap := e.cap
	var join := e.join
	var line_count := e.line_count
	var line_gap := e.line_gap
	var gradient := e.gradient
	var was_curved := e.is_curved()
	var halves: Dictionary = {}
	if was_curved:
		var pa := Vector2(doc.vertices.get_pos(a))
		var pb := Vector2(doc.vertices.get_pos(b))
		halves = e.subdivide(pa, pb, e.nearest_t(pa, pb, pos))
	var v := doc.vertices.add(pos)
	doc.edges.remove(edge_id)
	var e1 := doc.edges.add(a, v, layer, stroke, width, roughness, bowing, sketch_passes,
		dash_length, dash_gap, cap, join, line_count, line_gap)
	var e2 := doc.edges.add(v, b, layer, stroke, width, roughness, bowing, sketch_passes,
		dash_length, dash_gap, cap, join, line_count, line_gap)
	if was_curved:
		_apply_curve(doc.edges.get_edge(e1), halves["curve_a"])
		_apply_curve(doc.edges.get_edge(e2), halves["curve_b"])
	if gradient != null:
		doc.edges.get_edge(e1).gradient = gradient.clone()
		doc.edges.get_edge(e2).gradient = gradient.clone()
	for fid in doc.faces.ids():
		_insert_into_loop(doc.faces.get_face(fid), a, b, v)
	return v


## Copies a `subdivide()` half (`{"curve", "cp1", "cp2"}`) onto `e`.
static func _apply_curve(e: EdgeData, half: Dictionary) -> void:
	e.curve = int(half["curve"])
	e.cp1 = half["cp1"]
	e.cp2 = half["cp2"]


## Removes a vertex while keeping the shape closed: if V has exactly 2 incident edges (a,V),(V,b),
## merge them into (a,b) and drop V from each face loop (deleting a face that would fall below 3
## vertices). Any other configuration falls back to the cascading delete_vertex.
static func dissolve_vertex(doc: AssetDocument, vid: int) -> void:
	var inc := doc.edges.using_vertex(vid)
	if inc.size() != 2:
		delete_vertex(doc, vid)
		return
	var e0 := doc.edges.get_edge(inc[0])
	var e1 := doc.edges.get_edge(inc[1])
	var a := e0.b if e0.a == vid else e0.a
	var b := e1.b if e1.a == vid else e1.a
	var layer := e0.layer
	var stroke := e0.stroke
	var width := e0.width
	var roughness := e0.roughness
	var bowing := e0.bowing
	var sketch_passes := e0.sketch_passes
	var dash_length := e0.dash_length
	var dash_gap := e0.dash_gap
	var cap := e0.cap
	var join := e0.join
	var line_count := e0.line_count
	var line_gap := e0.line_gap
	var gradient := e0.gradient
	doc.edges.remove(inc[0])
	doc.edges.remove(inc[1])
	if a != b and doc.edges.find_between(a, b) == -1:
		var neid := doc.edges.add(a, b, layer, stroke, width, roughness, bowing, sketch_passes,
			dash_length, dash_gap, cap, join, line_count, line_gap)
		if gradient != null:
			doc.edges.get_edge(neid).gradient = gradient.clone()
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if not f.loop.has(vid):
			continue
		var new_loop := PackedInt32Array()
		for x in f.loop:
			if int(x) != vid:
				new_loop.append(int(x))
		if new_loop.size() < 3:
			doc.faces.remove(fid)
		else:
			f.loop = new_loop
	doc.vertices.remove(vid)


## Merges 2+ vertices into one, at their averaged position — Figma-style "merge vertices". Every
## edge/face referencing a merged vertex is repointed to the survivor (`ids[0]`); an edge that
## collapses to a self-loop (both endpoints merged into the same survivor) is dropped, and a
## duplicate edge the merge creates between two already-connected vertices is deduped down to one
## (keeping whichever is found first). Face loops are rewritten in place, collapsing any resulting
## consecutive duplicate vertex (two merged corners that were adjacent in the same face) and
## dropping a face that falls below 3 distinct vertices — the same shape-preserving rules
## `dissolve_vertex` above already uses. Curve offsets need no adjustment: `cp1`/`cp2` are relative
## to their edge's own endpoints, so they stay visually consistent across the survivor's moved
## position exactly like an ordinary vertex drag. Returns the survivor's id, or -1 if fewer than 2
## distinct ids were passed.
static func merge_vertices(doc: AssetDocument, ids: Array[int]) -> int:
	var unique: Array[int] = []
	for id in ids:
		if not unique.has(id):
			unique.append(id)
	if unique.size() < 2:
		return -1
	var sum := Vector2.ZERO
	for id in unique:
		sum += doc.vertices.get_pos(id)
	var avg: Vector2 = sum / float(unique.size())
	var survivor: int = unique[0]
	var doomed: Dictionary[int, bool] = {}
	for i in range(1, unique.size()):
		doomed[unique[i]] = true

	var dead_edges: Array[int] = []
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		if doomed.has(e.a):
			e.a = survivor
		if doomed.has(e.b):
			e.b = survivor
		if e.a == e.b:
			dead_edges.append(eid)
	for eid in dead_edges:
		doc.edges.remove(eid)
	var seen_pairs: Dictionary[String, bool] = {}
	var dup_edges: Array[int] = []
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		var key := "%d_%d" % [mini(e.a, e.b), maxi(e.a, e.b)]
		if seen_pairs.has(key):
			dup_edges.append(eid)
		else:
			seen_pairs[key] = true
	for eid in dup_edges:
		doc.edges.remove(eid)

	var dead_faces: Array[int] = []
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		var touched := false
		for v in f.loop:
			if doomed.has(int(v)):
				touched = true
				break
		if not touched:
			continue
		var new_loop := PackedInt32Array()
		for v in f.loop:
			var vv: int = survivor if doomed.has(int(v)) else int(v)
			if new_loop.size() > 0 and new_loop[new_loop.size() - 1] == vv:
				continue
			new_loop.append(vv)
		if new_loop.size() > 1 and new_loop[0] == new_loop[new_loop.size() - 1]:
			new_loop.remove_at(new_loop.size() - 1)
		if new_loop.size() < 3:
			dead_faces.append(fid)
		else:
			f.loop = new_loop
	for fid in dead_faces:
		doc.faces.remove(fid)

	for id in doomed:
		doc.vertices.remove(id)
	doc.vertices.set_pos(survivor, avg)
	return survivor


## Layers-panel "Merge Lines" (multi-select ≥2 EDGE-kind rows -> right-click): welds ≥2 standalone
## lines into a single connected line, one seed edge id per selected row. Each seed's own chain
## (standalone_chain_containing) must be a simple open polyline -- exactly two chain-local degree-1
## vertices (its free ends); a closed loop or a branching chain has zero/more than two and is left
## untouched, nothing unambiguous to weld. Repeatedly finds the closest pair of free ends belonging
## to two still-separate chains and welds them via merge_vertices (averages position, same "Figma-
## style" merge the Vertex-mode Merge Vertices button already does) until one chain remains --
## nearest-neighbor stitching, not a fixed pairing, so 3+ lines chain together by proximity rather
## than only ever joining the first two. Returns an edge id from the final merged chain (an arbitrary
## survivor, just proof one exists), or -1 if fewer than 2 distinct simple-polyline chains were found.
static func merge_lines(doc: AssetDocument, seed_edge_ids: Array[int]) -> int:
	var chains: Array[Dictionary] = []  # {"edges": Dictionary[int,bool], "ends": Array[int]}
	var seen_edges: Dictionary[int, bool] = {}
	for seed in seed_edge_ids:
		if seen_edges.has(seed):
			continue
		var chain_edges := standalone_chain_containing(doc, seed)
		if chain_edges.is_empty():
			continue
		var degree: Dictionary[int, int] = {}
		var edge_set: Dictionary[int, bool] = {}
		for eid in chain_edges:
			seen_edges[eid] = true
			edge_set[eid] = true
			var e := doc.edges.get_edge(eid)
			degree[e.a] = degree.get(e.a, 0) + 1
			degree[e.b] = degree.get(e.b, 0) + 1
		var ends: Array[int] = []
		for v in degree:
			if degree[v] == 1:
				ends.append(int(v))
		if ends.size() != 2:
			continue
		chains.append({"edges": edge_set, "ends": ends})
	if chains.size() < 2:
		return -1

	while chains.size() > 1:
		var best_i := -1
		var best_j := -1
		var best_ei := -1
		var best_ej := -1
		var best_dist := INF
		for i in range(chains.size()):
			var ends_i: Array[int] = chains[i]["ends"]
			for j in range(i + 1, chains.size()):
				var ends_j: Array[int] = chains[j]["ends"]
				for ei in ends_i:
					for ej in ends_j:
						var d: float = doc.vertices.get_pos(ei).distance_to(doc.vertices.get_pos(ej))
						if d < best_dist:
							best_dist = d
							best_i = i
							best_j = j
							best_ei = ei
							best_ej = ej
		var ends_a: Array[int] = chains[best_i]["ends"]
		var ends_b: Array[int] = chains[best_j]["ends"]
		var other_a: int = ends_a[0] if ends_a[1] == best_ei else ends_a[1]
		var other_b: int = ends_b[0] if ends_b[1] == best_ej else ends_b[1]
		merge_vertices(doc, [best_ei, best_ej])
		var merged_edges: Dictionary[int, bool] = {}
		for eid in (chains[best_i]["edges"] as Dictionary):
			merged_edges[eid] = true
		for eid in (chains[best_j]["edges"] as Dictionary):
			merged_edges[eid] = true
		chains.remove_at(best_j)
		chains.remove_at(best_i)
		var merged_ends: Array[int] = [other_a, other_b]
		chains.append({"edges": merged_edges, "ends": merged_ends})

	for eid in (chains[0]["edges"] as Dictionary):
		return int(eid)
	return -1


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
		var area := absf(_signed_area(poly))
		if area <= 0.0:
			continue
		if not Geometry2D.is_point_in_polygon(p, poly):
			continue
		if area < best_area:
			best_area = area
			best_loop = loop
	return best_loop


## Fills the cycle enclosing grid-space point `p` with a new face on `layer`, returning its id — or
## -1 if `p` isn't enclosed, or a face already covers that exact loop. Convenience wrapper around
## `enclosing_loop` for callers/tests that want the whole bucket-fill in one call.
static func fill_enclosed_loop(doc: AssetDocument, p: Vector2, layer: int, fill: Color) -> int:
	var loop := enclosing_loop(doc, p)
	if loop.size() < 3:
		return -1
	if face_exists_for_loop(doc, loop):
		return -1
	return doc.faces.add(loop, layer, fill)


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
## vertical axis, y for horizontal). Shared by `mirror_shape`/`mirror_edge_curves`/`flip_shape`.
static func _mirror_offset(v: Vector2, axis_vertical: bool) -> Vector2:
	return Vector2(-v.x, v.y) if axis_vertical else Vector2(v.x, -v.y)


## Reflects an ABSOLUTE world position `p` about the line `axis2` (a doubled coordinate -- see
## `flip_shape`'s own `axis2 := min+max` -- not a true single-coordinate axis, so the reflection is
## `axis2 - p.<axis>`, not `-p.<axis>` the way `_mirror_offset` treats a vertex-relative offset).
static func _mirror_point(p: Vector2, axis2: float, axis_vertical: bool) -> Vector2:
	return Vector2(axis2 - p.x, p.y) if axis_vertical else Vector2(p.x, axis2 - p.y)


## Shoelace signed area of a polygon (screen Y-down: clockwise loops are positive).
static func _signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return s * 0.5


## Returns the connected "shape" containing the seed: all vertices reachable via shared edges and
## face loops, plus the edges/faces fully inside that vertex set. Used by Shape mode.
static func connected_component(doc: AssetDocument, seed_kind: int, seed_id: int) -> Dictionary:
	var vset: Dictionary[int, bool] = {}
	if seed_kind == SelectionModel.Kind.VERTEX:
		vset[seed_id] = true
	elif seed_kind == SelectionModel.Kind.EDGE:
		var e := doc.edges.get_edge(seed_id)
		if e != null:
			vset[e.a] = true
			vset[e.b] = true
	elif seed_kind == SelectionModel.Kind.FACE:
		var f := doc.faces.get_face(seed_id)
		if f != null:
			for v in f.loop:
				vset[int(v)] = true
	var changed := true
	while changed:
		changed = false
		for eid in doc.edges.ids():
			var e := doc.edges.get_edge(eid)
			if vset.has(e.a) or vset.has(e.b):
				if not vset.has(e.a):
					vset[e.a] = true
					changed = true
				if not vset.has(e.b):
					vset[e.b] = true
					changed = true
		for fid in doc.faces.ids():
			var f := doc.faces.get_face(fid)
			var touches := false
			for v in f.loop:
				if vset.has(int(v)):
					touches = true
					break
			if touches:
				for v in f.loop:
					if not vset.has(int(v)):
						vset[int(v)] = true
						changed = true
	var verts: Array[int] = []
	for v in vset:
		verts.append(int(v))
	var edges: Array[int] = []
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		if vset.has(e.a) and vset.has(e.b):
			edges.append(eid)
	var faces: Array[int] = []
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.loop.is_empty():
			continue
		var allin := true
		for v in f.loop:
			if not vset.has(int(v)):
				allin = false
				break
		if allin:
			faces.append(fid)
	return {"vertices": verts, "edges": edges, "faces": faces}


## Unions `connected_component` reachable from every currently selected vertex/edge/face into one
## combined target -- so a selection spanning several shapes (or, in Face mode, a bare face id with
## no vertices/edges of its own yet selected) resolves to all of their geometry together. Empty
## Dictionary if nothing is selected. Shared by Duplicate & Scale and the Mirror Shape buttons.
static func selection_target(doc: AssetDocument, selection: SelectionModel) -> Dictionary:
	var vset: Dictionary[int, bool] = {}
	var eset: Dictionary[int, bool] = {}
	var fset: Dictionary[int, bool] = {}
	for kind in [SelectionModel.Kind.VERTEX, SelectionModel.Kind.EDGE, SelectionModel.Kind.FACE]:
		for id in selection.of_kind(kind):
			var comp := connected_component(doc, kind, id)
			for v in comp["vertices"]:
				vset[int(v)] = true
			for e in comp["edges"]:
				eset[int(e)] = true
			for f in comp["faces"]:
				fset[int(f)] = true
	if vset.is_empty():
		return {}
	var vertices: Array[int] = []
	for v in vset:
		vertices.append(int(v))
	var edges: Array[int] = []
	for e in eset:
		edges.append(int(e))
	var faces: Array[int] = []
	for f in fset:
		faces.append(int(f))
	return {"vertices": vertices, "edges": edges, "faces": faces}


## Ids of the edges bounding face `face_id`, one per consecutive pair in its loop (wrapping around).
## Skips any pair with no matching edge (a malformed/partial loop) rather than failing. Maps a
## face/shape selection to "its edges" for outline-style application.
static func boundary_edge_ids(doc: AssetDocument, face_id: int) -> Array[int]:
	var f := doc.faces.get_face(face_id)
	var out: Array[int] = []
	if f == null:
		return out
	var loop := f.loop
	var n := loop.size()
	for i in n:
		var eid := doc.edges.find_between(int(loop[i]), int(loop[(i + 1) % n]))
		if eid != -1:
			out.append(eid)
	return out


## The face whose boundary `edge_id` belongs to, or -1 if it's a standalone edge (or doesn't exist).
static func face_owning_boundary_edge(doc: AssetDocument, edge_id: int) -> int:
	var e := doc.edges.get_edge(edge_id)
	if e == null:
		return -1
	for fid in doc.faces.ids_in_layer(e.layer):
		if boundary_edge_ids(doc, fid).has(edge_id):
			return fid
	return -1


## True if `edge_id` is a standalone line edge -- not part of any face's boundary in its layer.
## Backs the Lines-only scoping of segment (middle-click) / whole-line (shift+click) editing, and
## the shift-click "belongs to a standalone line, not a shape" gate in ToolController.
static func is_standalone_edge(doc: AssetDocument, edge_id: int) -> bool:
	return doc.edges.get_edge(edge_id) != null and face_owning_boundary_edge(doc, edge_id) == -1


## The full standalone-line chain (BFS over shared vertices, same connectivity rule layer_shapes
## uses) containing `edge_id` -- entry-pointed from one edge rather than requiring a pre-scanned
## layer pool, unlike the private _standalone_chain/layer_shapes path. Empty if `edge_id` doesn't
## exist or isn't standalone (see is_standalone_edge).
static func standalone_chain_containing(doc: AssetDocument, edge_id: int) -> Array[int]:
	var e := doc.edges.get_edge(edge_id)
	if e == null or not is_standalone_edge(doc, edge_id):
		return []
	var pool: Array[int] = []
	for eid in doc.edges.ids_in_layer(e.layer):
		if is_standalone_edge(doc, eid):
			pool.append(eid)
	var visited: Dictionary[int, bool] = {}
	return _standalone_chain(doc, pool, edge_id, visited)


## The Layers-panel-row "shape" containing seed_kind/seed_id -- a FACE seed is just that face plus
## its own boundary_edge_ids, an EDGE seed is just its standalone_chain_containing -- same
## non-flooding unit layer_shapes()/set_shape_hidden()/reorder_shape() already use. Deliberately
## narrower than connected_component: two shapes that merely touch at a shared vertex (e.g. two
## adjacent faces sharing a corner) are two separate rows in the Layers panel and must stay two
## separate results here too, whereas connected_component would flood through the shared vertex and
## pull both in together. Backs the Layers panel's per-row Duplicate/Delete (editor_shell
## ._on_layer_shape_duplicate/_on_layer_shape_delete) -- using connected_component there used to
## delete/duplicate an unrelated touching shape along with the clicked row.
static func shape_component(doc: AssetDocument, seed_kind: int, seed_id: int) -> Dictionary:
	var vset: Dictionary[int, bool] = {}
	var edge_ids: Array[int] = []
	var face_ids: Array[int] = []
	if seed_kind == SelectionModel.Kind.FACE:
		var f := doc.faces.get_face(seed_id)
		if f == null:
			return {"vertices": [], "edges": [], "faces": []}
		for v in f.loop:
			vset[int(v)] = true
		edge_ids = boundary_edge_ids(doc, seed_id)
		face_ids = [seed_id]
	else:
		edge_ids = standalone_chain_containing(doc, seed_id)
		if edge_ids.is_empty():
			return {"vertices": [], "edges": [], "faces": []}
		for eid in edge_ids:
			var e := doc.edges.get_edge(eid)
			vset[e.a] = true
			vset[e.b] = true
	var verts: Array[int] = []
	for v in vset:
		verts.append(int(v))
	return {"vertices": verts, "edges": edge_ids, "faces": face_ids}


## Deletes the Layers-panel-row "shape" at seed_kind/seed_id (see shape_component): the face/line
## itself, plus its own boundary/chain edges -- EXCEPT an edge still claimed by another still-
## existing face's boundary. Two adjacent faces sharing a border edge share the actual edge id
## (boundary_edge_ids dedups via find_between), so deleting one face must not also rip out an edge
## the OTHER still-existing face's loop still depends on for its own stroke/curve data -- checked via
## is_standalone_edge AFTER this face is already removed, so it only sees still-existing neighbors.
## Returns the ids actually removed ({"vertices","edges","faces"}; vertices via delete_edge/
## delete_face's own orphan-pruning, not deleted directly here) so a caller can reconcile selection
## state. Empty dict if seed_id doesn't resolve to anything.
static func delete_shape(doc: AssetDocument, seed_kind: int, seed_id: int) -> Dictionary:
	var comp := shape_component(doc, seed_kind, seed_id)
	var face_ids: Array = comp["faces"]
	var candidate_edges: Array = comp["edges"]
	if face_ids.is_empty() and candidate_edges.is_empty():
		return {"vertices": [], "edges": [], "faces": []}
	for fid in face_ids:
		delete_face(doc, int(fid))
	var deleted_edges: Array[int] = []
	for eid in candidate_edges:
		if not is_standalone_edge(doc, int(eid)):
			continue
		delete_edge(doc, int(eid))
		deleted_edges.append(int(eid))
	return {"vertices": comp["vertices"], "edges": deleted_edges, "faces": face_ids}


## One entry per "shape" in `layer_id`: every face in the layer (paint order via ids_in_layer) with
## its own boundary edges, then every standalone edge NOT covered by any face boundary, grouped into
## connected chains by shared vertex (so a multi-segment line is one entry). Each entry:
## {"kind": SelectionModel.Kind.FACE|EDGE, "seed_id": int, "edge_ids": Array[int]}. seed_id feeds
## straight into connected_component to reproduce Shape mode's click-select exactly. Backs the
## Layers panel's expandable shape rows. A "Group" is a sub-layer (see LayerStore.add_sub_layer,
## CLAUDE.md "Groups are sub-layers") -- its members are just this same function's result called
## recursively for that sub-layer's own id, nothing special here.
static func layer_shapes(doc: AssetDocument, layer_id: int) -> Array[Dictionary]:
	var shapes: Array[Dictionary] = []
	var covered: Dictionary[int, bool] = {}
	for fid in doc.faces.ids_in_layer(layer_id):
		var boundary := boundary_edge_ids(doc, fid)
		for eid in boundary:
			covered[eid] = true
		shapes.append({"kind": SelectionModel.Kind.FACE, "seed_id": fid, "edge_ids": boundary})
	var standalone: Array[int] = []
	for eid in doc.edges.ids_in_layer(layer_id):
		if not covered.has(eid):
			standalone.append(eid)
	var visited: Dictionary[int, bool] = {}
	for eid in standalone:
		if visited.has(eid):
			continue
		var chain := _standalone_chain(doc, standalone, eid, visited)
		shapes.append({"kind": SelectionModel.Kind.EDGE, "seed_id": chain[0], "edge_ids": chain})
	return shapes


## BFS over `pool` (already layer-scoped, face-boundary-excluded edge ids) from `seed`, following
## shared vertices -- marks every visited id in `visited` (shared across sibling calls in
## `layer_shapes` so a later seed in the same pool skips edges an earlier chain already claimed).
static func _standalone_chain(doc: AssetDocument, pool: Array[int], seed: int, visited: Dictionary[int, bool]) -> Array[int]:
	var chain: Array[int] = [seed]
	visited[seed] = true
	var vset: Dictionary[int, bool] = {}
	var se := doc.edges.get_edge(seed)
	if se != null:
		vset[se.a] = true
		vset[se.b] = true
	var changed := true
	while changed:
		changed = false
		for eid in pool:
			if visited.has(eid):
				continue
			var e := doc.edges.get_edge(eid)
			if e != null and (vset.has(e.a) or vset.has(e.b)):
				visited[eid] = true
				chain.append(eid)
				vset[e.a] = true
				vset[e.b] = true
				changed = true
	return chain


## Sets a Layers-panel shape row's hidden flag -- an editor-only draw/pick toggle (CanvasView +
## Picker skip a hidden face/edge; export/atlas bake are untouched, unlike hidden layers). Cascades
## to the whole "shape" unit: a FACE-kind row hides the face and its boundary edges together (so a
## fill never goes invisible while its outline stays, or vice versa); an EDGE-kind row hides every
## edge in the standalone chain.
static func set_shape_hidden(doc: AssetDocument, kind: int, seed_id: int, hidden: bool) -> void:
	if kind == SelectionModel.Kind.FACE:
		doc.faces.set_hidden(seed_id, hidden)
		for eid in boundary_edge_ids(doc, seed_id):
			doc.edges.set_hidden(eid, hidden)
	else:
		for eid in _shape_edge_ids(doc, seed_id):
			doc.edges.set_hidden(eid, hidden)


## Sets a Layers-panel shape row's outline-hidden flag -- an editor-only canvas DRAW toggle (see
## EdgeData.outline_hidden) distinct from set_shape_hidden above: only suppresses the boundary/chain
## edges' stroke rendering, never the face's own fill, and doesn't touch FaceData/EdgeData.hidden
## (picking is untouched either way, unlike the whole-shape hide). Cascades over the same edge set
## set_shape_hidden does (a FACE-kind row's boundary edges, or an EDGE-kind row's standalone chain).
static func set_shape_outline_hidden(doc: AssetDocument, kind: int, seed_id: int, hidden: bool) -> void:
	var edge_ids := boundary_edge_ids(doc, seed_id) if kind == SelectionModel.Kind.FACE else _shape_edge_ids(doc, seed_id)
	for eid in edge_ids:
		doc.edges.set_outline_hidden(eid, hidden)


## Resolves a shape's outline for the Layers panel's per-shape outline-toggle row: whether it has
## any real stroke to show (transparent or zero-width reads as "no outline", same convention
## apply_outline_style/clear_outline use), its current outline_hidden state, and a representative
## color/width to draw as the row's swatch -- the shape's first boundary/chain edge (a
## first-edge-is-representative simplification used throughout this outline surface).
static func shape_outline_info(doc: AssetDocument, edge_ids: Array) -> Dictionary:
	if edge_ids.is_empty():
		return {"has_outline": false, "hidden": false, "color": Color.WHITE, "width": 0.0}
	var e := doc.edges.get_edge(int(edge_ids[0]))
	if e == null:
		return {"has_outline": false, "hidden": false, "color": Color.WHITE, "width": 0.0}
	# e.stroke alone misjudges a gradient edge: EdgeStore.set_gradient resyncs it to the gradient's
	# own first stop color (a resolved-cache), so a transparent first stop (e.g. transparent-in/
	# opaque-middle/transparent-out) read as "no outline" and dropped the Layers panel's outline
	# swatch/eye button entirely, even though the gradient has real, visible color -- same class of
	# bug as CanvasView._edge_has_real_outline.
	var has_outline := (e.gradient != null or e.stroke.a > 0.0) and e.width > 0.0
	# The swatch's own preview color: e.stroke verbatim for a flat edge, but for a gradient edge
	# that's just whichever stop happened to be first (see above) -- possibly fully transparent, an
	# invisible swatch line even once the button itself is restored. The most-opaque stop instead
	# always draws something visible, standing in for "what color is this line" the same way a
	# single flat color already does for a non-gradient edge.
	var color := e.stroke
	if e.gradient != null and not e.gradient.stops.is_empty():
		var best: FaceGradient.Stop = e.gradient.stops[0]
		for s in e.gradient.stops:
			if s.color.a > best.color.a:
				best = s
		color = best.color
	return {"has_outline": has_outline, "hidden": e.outline_hidden, "color": color, "width": e.width}


## True if `layer_id`'s own standalone edges (assumed already lines-only by the caller -- see
## LayersPanel._shapes_are_lines_only, this doesn't re-derive shape kind) all share the exact same
## resolved stroke style -- every RawStrokeEditSession field, not just stroke/width, so a per-layer
## outline swatch never implies a uniformity that isn't really there. Empty layer counts as false
## (nothing to compare).
static func layer_lines_share_style(doc: AssetDocument, layer_id: int) -> bool:
	var edge_ids := doc.edges.ids_in_layer(layer_id)
	if edge_ids.is_empty():
		return false
	var first := doc.edges.get_edge(edge_ids[0])
	if first == null:
		return false
	for i in range(1, edge_ids.size()):
		var e := doc.edges.get_edge(edge_ids[i])
		if e == null:
			return false
		if e.stroke != first.stroke or e.width != first.width or e.roughness != first.roughness \
				or e.bowing != first.bowing or e.sketch_passes != first.sketch_passes \
				or e.dash_length != first.dash_length or e.dash_gap != first.dash_gap \
				or e.cap != first.cap or e.join != first.join or e.line_count != first.line_count \
				or e.line_gap != first.line_gap:
			return false
	return true


## Layer-wide counterpart to shape_outline_info, for the Layers panel's per-layer outline swatch on
## a lines-only layer row -- resolved ONLY when layer_lines_share_style is true; has_outline=false
## (blank swatch) otherwise, same "don't imply uniformity that isn't there" reasoning.
static func layer_outline_info(doc: AssetDocument, layer_id: int) -> Dictionary:
	if not layer_lines_share_style(doc, layer_id):
		return {"has_outline": false, "hidden": false, "color": Color.WHITE, "width": 0.0}
	return shape_outline_info(doc, doc.edges.ids_in_layer(layer_id))


## Edge ids for either shape kind's outline -- the boundary for a FACE, the standalone chain for an
## EDGE (Line). Shared by the Set/Remove/Edit Outline Layers-panel context-menu actions so they work
## uniformly on both kinds, mirroring set_shape_hidden/set_shape_outline_hidden's own kind-branch.
static func shape_outline_edge_ids(doc: AssetDocument, kind: int, seed_id: int) -> Array[int]:
	if kind == SelectionModel.Kind.FACE:
		return boundary_edge_ids(doc, seed_id)
	return standalone_chain_containing(doc, seed_id)


## One-shot copy of `style`'s resolved fields onto every edge in `edge_ids` -- the "Set Outline"
## context-menu action. No id-link: EdgeData carries no style field, so editing `style` afterward
## never touches these edges, and editing these edges afterward never touches `style`. A style
## carrying its own gradient_stops (>=2) writes a fresh per-edge EdgeGradient (own clone each -- own
## axis at render/export time, see EdgeData.gradient_axis) instead of the flat `color`.
static func apply_outline_style(doc: AssetDocument, edge_ids: Array, style: OutlineStyle) -> void:
	for eid in edge_ids:
		var e := doc.edges.get_edge(int(eid))
		if e == null:
			continue
		if style.gradient_stops.size() >= 2:
			var eg := EdgeGradient.new()
			eg.stops = FaceGradient.clone_stops(style.gradient_stops)
			eg.tip_fade = style.gradient_tip_fade and style.cap == StrokeRibbon.Cap.BUTT
			doc.edges.set_gradient(int(eid), eg)
		else:
			e.stroke = style.color
			e.gradient = null
		e.width = style.width
		e.roughness = style.roughness
		e.bowing = style.bowing
		e.sketch_passes = style.sketch_passes
		e.dash_length = style.dash_length
		e.dash_gap = style.dash_gap
		e.cap = style.cap
		e.join = style.join
		e.line_count = style.line_count
		e.line_gap = style.line_gap


## Builds a throwaway OutlineStyle snapshot of edge_ids' first edge's resolved fields -- the "Copy
## Outline Style" context-menu action's counterpart to apply_outline_style's "Set Outline"/"Paste
## Outline Style". No id-link either way: an OutlineStyle built here is just a plain value, so
## pasting it later is another ordinary apply_outline_style call. Same first-edge-is-representative
## simplification as shape_outline_info. Null if edge_ids is empty or its first edge is gone.
static func outline_style_from_edges(doc: AssetDocument, edge_ids: Array) -> OutlineStyle:
	if edge_ids.is_empty():
		return null
	var e := doc.edges.get_edge(int(edge_ids[0]))
	if e == null:
		return null
	var style := OutlineStyle.new(0, "", e.stroke, e.width, e.roughness, e.bowing, e.sketch_passes,
			e.dash_length, e.dash_gap, e.cap, e.join, e.line_count, e.line_gap)
	if e.gradient != null and e.gradient.stops.size() >= 2:
		style.gradient_stops = FaceGradient.clone_stops(e.gradient.stops)
		style.gradient_tip_fade = e.gradient.tip_fade
	return style


## Resets every edge in `edge_ids` to "no outline" (transparent, zero width, default cap/join/etc,
## no gradient) -- the "Remove Outline" context-menu action.
static func clear_outline(doc: AssetDocument, edge_ids: Array) -> void:
	for eid in edge_ids:
		var e := doc.edges.get_edge(int(eid))
		if e == null:
			continue
		e.stroke = Color.TRANSPARENT
		e.gradient = null
		e.width = 0.0
		e.roughness = 0.0
		e.bowing = 0.0
		e.sketch_passes = 1
		e.dash_length = 0.0
		e.dash_gap = 0.0
		e.cap = StrokeRibbon.Cap.ROUND
		e.join = StrokeRibbon.Join.ROUND
		e.line_count = 1
		e.line_gap = 0.0


## Renames a Layers-panel shape row -- stored on the seed face (FACE-kind) or seed edge
## (EDGE-kind); an empty chain has no separate name concept beyond its seed edge's.
static func set_shape_name(doc: AssetDocument, kind: int, seed_id: int, new_name: String) -> void:
	if kind == SelectionModel.Kind.FACE:
		doc.faces.set_name(seed_id, new_name)
	else:
		doc.edges.set_name(seed_id, new_name)


## Moves a Layers-panel shape row (see shape_component) to a different layer -- the drag-a-shape-row-
## onto-a-different-layer-row counterpart to move_selection_to_layer, scoped to one shape unit instead
## of the raw canvas selection; also how create_group/ungroup reassign members onto/off of a "Group"
## sub-layer (see CLAUDE.md "Groups are sub-layers"). No-op (false) if seed_id doesn't resolve to a
## shape or it's already on target_layer.
static func move_shape_to_layer(doc: AssetDocument, kind: int, seed_id: int, target_layer: int) -> bool:
	if kind == SelectionModel.Kind.FACE:
		var f := doc.faces.get_face(seed_id)
		if f == null or f.layer == target_layer:
			return false
	else:
		var e := doc.edges.get_edge(seed_id)
		if e == null or e.layer == target_layer:
			return false
	var comp := shape_component(doc, kind, seed_id)
	var face_ids: Array = comp["faces"]
	var edge_ids: Array = comp["edges"]
	if face_ids.is_empty() and edge_ids.is_empty():
		return false
	for fid in face_ids:
		doc.faces.set_layer(int(fid), target_layer)
	for eid in edge_ids:
		doc.edges.set_layer(int(eid), target_layer)
	return true


## The standalone-chain edge ids for an EDGE-kind shape seeded at `seed_id` -- re-derives via the
## same layer_shapes/_standalone_chain path used to build the Layers panel's rows, scoped to just
## this one seed's layer.
static func _shape_edge_ids(doc: AssetDocument, seed_id: int) -> Array[int]:
	var e := doc.edges.get_edge(seed_id)
	if e == null:
		return []
	for shape in layer_shapes(doc, e.layer):
		if int(shape["kind"]) == SelectionModel.Kind.EDGE and int(shape["seed_id"]) == seed_id:
			var out: Array[int] = []
			for eid in shape["edge_ids"]:
				out.append(int(eid))
			return out
	return []


## Groups `member_seeds` (each {"kind": SelectionModel.Kind.FACE|EDGE, "seed_id": int}, per
## layer_shapes) into one new sub-layer of `layer_id` -- a member may be a shape (FACE) or a
## standalone line (EDGE), freely mixed. A "Group" is just a sub-layer whose shapes happen to be
## the selected members (see CLAUDE.md "Groups are sub-layers") -- it inherits opacity/color-tag/
## delete/rename/reorder/merge-down for free, since those already exist for any layer. Refuses (-1,
## no-op) if fewer than 2 members, a FACE member doesn't exist or lives on a different layer, an
## EDGE member isn't a standalone line or lives on a different layer, or `layer_id` is already
## itself a sub-layer (one level of nesting only, same cap `add_sub_layer` already enforces).
## Returns the new sub-layer id.
static func create_group(doc: AssetDocument, layer_id: int, member_seeds: Array[Dictionary], name: String) -> int:
	if member_seeds.size() < 2:
		return -1
	for seed in member_seeds:
		var kind := int(seed["kind"])
		var seed_id := int(seed["seed_id"])
		if kind == SelectionModel.Kind.FACE:
			var f := doc.faces.get_face(seed_id)
			if f == null or f.layer != layer_id:
				return -1
		else:
			var e := doc.edges.get_edge(seed_id)
			if e == null or e.layer != layer_id or not is_standalone_edge(doc, seed_id):
				return -1
	var sub_id := doc.layers.add_sub_layer(layer_id, name)
	if sub_id == -1:
		return -1
	for seed in member_seeds:
		move_shape_to_layer(doc, int(seed["kind"]), int(seed["seed_id"]), sub_id)
	return sub_id


## Converts a face's fill/topology into fully independent standalone lines, one per boundary
## edge, moved onto a fresh sub-layer of the face's own layer. The face (and its polygon
## identity) is discarded outright -- only its resolved outline survives, as ordinary standalone
## EdgeData with no shared vertices between segments (each edge gets its own fresh a/b vertices,
## even where two boundary edges met at a shared corner -- confirmed design choice: lines stay
## fully independent, not one merged closed polyline). If a boundary edge is also claimed by a
## still-existing neighboring face (shared border), the original edge is left completely
## untouched for that neighbor -- same hazard/precedent `delete_shape` already guards against --
## and the new sub-layer still gets its own independent cloned line for that segment. Refuses
## (-1, no-op) if the face doesn't exist or its layer is already itself a sub-layer (one level of
## nesting only, same cap `create_group`/`add_sub_layer` enforce). Returns the new sub-layer id.
static func convert_shape_to_lines(doc: AssetDocument, face_id: int, name: String = "") -> int:
	var face := doc.faces.get_face(face_id)
	if face == null:
		return -1
	var layer_id: int = face.layer
	if doc.layers.is_sub_layer(layer_id):
		return -1
	var edge_ids := boundary_edge_ids(doc, face_id)
	if edge_ids.is_empty():
		return -1
	var sub_name := name if not name.is_empty() else (face.name if not face.name.is_empty() else "Lines")
	var sub_id := doc.layers.add_sub_layer(layer_id, sub_name)
	if sub_id == -1:
		return -1
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		var na := doc.vertices.add(doc.vertices.get_pos(e.a))
		var nb := doc.vertices.add(doc.vertices.get_pos(e.b))
		var neid := doc.edges.add(na, nb, sub_id, e.stroke, e.width, e.roughness, e.bowing,
			e.sketch_passes, e.dash_length, e.dash_gap, e.cap, e.join, e.line_count, e.line_gap)
		var ne := doc.edges.get_edge(neid)
		ne.curve = e.curve
		ne.cp1 = e.cp1
		ne.cp2 = e.cp2
		ne.extra_cp1 = e.extra_cp1.duplicate()
		ne.extra_cp2 = e.extra_cp2.duplicate()
		if e.gradient != null:
			ne.gradient = e.gradient.clone()  # per-edge axis, unaffected by the shape/face split
	delete_face(doc, face_id)
	for eid in edge_ids:
		if face_owning_boundary_edge(doc, eid) == -1:
			delete_edge(doc, eid)
	return sub_id


## Ungroups `sub_layer_id` -- every shape currently on it moves back to its parent layer (the shapes
## themselves are left untouched, same as any other Layers-panel "shape" row), then the now-empty
## sub-layer is deleted. No-op if `sub_layer_id` isn't actually a sub-layer.
static func ungroup(doc: AssetDocument, sub_layer_id: int) -> void:
	if not doc.layers.is_sub_layer(sub_layer_id):
		return
	var parent_id := doc.layers.get_layer(sub_layer_id).parent_id
	for fid in doc.faces.ids_in_layer(sub_layer_id):
		doc.faces.set_layer(fid, parent_id)
	for eid in doc.edges.ids_in_layer(sub_layer_id):
		doc.edges.set_layer(eid, parent_id)
	delete_layer(doc, sub_layer_id)


## Drag-and-drop reorder of a Layers panel shape row, dropped before/after `target_seed_id` within
## `layer_id`'s shape list. Only meaningful within the same kind: FACE and EDGE shapes render in
## two entirely separate CanvasView passes (all faces, then all edges), so a cross-kind position
## never has any visual effect -- silently no-ops rather than pretending to support it. Reuses the
## existing per-shape z-order cascade (bring_selection_forward/send_selection_backward, see "Per-
## shape z-order" in CLAUDE.md) stepped one notch at a time, rather than a bespoke splice, so this
## stays consistent with the arrow-key Arrange actions for free.
static func reorder_shape(doc: AssetDocument, layer_id: int, kind: int, seed_id: int, target_kind: int, target_seed_id: int, before: bool) -> void:
	if kind != target_kind or seed_id == target_seed_id:
		return
	var same_kind: Array[Dictionary] = []
	for shape in layer_shapes(doc, layer_id):
		if int(shape["kind"]) == kind:
			same_kind.append(shape)
	var src_idx := -1
	var dst_idx := -1
	for i in same_kind.size():
		var sid := int(same_kind[i]["seed_id"])
		if sid == seed_id:
			src_idx = i
		if sid == target_seed_id:
			dst_idx = i
	if src_idx == -1 or dst_idx == -1:
		return
	var insert_at := dst_idx if before else dst_idx + 1
	if insert_at > src_idx:
		insert_at -= 1  # removing src first shifts every later index down by one
	var steps := insert_at - src_idx
	if steps == 0:
		return
	var face_ids: Array[int] = []
	var edge_ids: Array[int] = []
	if kind == SelectionModel.Kind.FACE:
		face_ids.append(seed_id)
	else:
		for eid in same_kind[src_idx]["edge_ids"]:
			edge_ids.append(int(eid))
	while steps > 0:
		bring_selection_forward(doc, face_ids, edge_ids)
		steps -= 1
	while steps < 0:
		send_selection_backward(doc, face_ids, edge_ids)
		steps += 1


## Z-order ops on a selection (faces + edges) -- a face's boundary edges move with it, so a
## "shape" (face + its boundary strokes, per the standing shape definition) stays visually intact
## when reordered, even though FaceStore/EdgeStore keep independent orders. `touched` dedupes an
## edge that's both a selected face's boundary AND separately selected (e.g. Shape mode's
## connected_component already selects both).
static func bring_selection_to_front(doc: AssetDocument, face_ids: Array[int], edge_ids: Array[int]) -> void:
	_reorder_selection(doc, face_ids, edge_ids, doc.faces.bring_to_front, doc.edges.bring_to_front)


static func send_selection_to_back(doc: AssetDocument, face_ids: Array[int], edge_ids: Array[int]) -> void:
	_reorder_selection(doc, face_ids, edge_ids, doc.faces.send_to_back, doc.edges.send_to_back)


static func bring_selection_forward(doc: AssetDocument, face_ids: Array[int], edge_ids: Array[int]) -> void:
	_reorder_selection(doc, face_ids, edge_ids, doc.faces.bring_forward, doc.edges.bring_forward)


static func send_selection_backward(doc: AssetDocument, face_ids: Array[int], edge_ids: Array[int]) -> void:
	_reorder_selection(doc, face_ids, edge_ids, doc.faces.send_backward, doc.edges.send_backward)


static func _reorder_selection(doc: AssetDocument, face_ids: Array[int], edge_ids: Array[int],
		face_op: Callable, edge_op: Callable) -> void:
	var touched: Dictionary[int, bool] = {}
	for fid in face_ids:
		face_op.call(fid)
		for eid in boundary_edge_ids(doc, fid):
			if not touched.has(eid):
				edge_op.call(eid)
				touched[eid] = true
	for eid in edge_ids:
		if not touched.has(eid):
			edge_op.call(eid)
			touched[eid] = true


## Inserts `v` between `a` and `b` in `f`'s loop if they are adjacent (either direction). No-op otherwise.
static func _insert_into_loop(f: FaceData, a: int, b: int, v: int) -> void:
	var loop := f.loop
	var n := loop.size()
	for i in n:
		var p := int(loop[i])
		var q := int(loop[(i + 1) % n])
		if (p == a and q == b) or (p == b and q == a):
			var new_loop := PackedInt32Array()
			for k in n:
				new_loop.append(int(loop[k]))
				if k == i:
					new_loop.append(v)
			f.loop = new_loop
			return


## Which side of a Shape-mode selection's own bounding-box axis mirrors onto which -- see
## `mirror_shape`, a one-shot command scoped to one selection that keeps a multi-vertex face as
## ONE face (splices its loop) rather than splitting it into two.
enum MirrorShapeDir { LEFT_TO_RIGHT, RIGHT_TO_LEFT, TOP_TO_BOTTOM, BOTTOM_TO_TOP }


## Which axis a Shape-mode selection flips across, in place, about its own bounding-box center --
## see `flip_shape`. Distinct from `MirrorShapeDir`: a flip has no "which side wins" (every vertex
## moves, not just one half), so there are only 2 values, not 4. HORIZONTAL reflects X (mirrors
## left<->right, `axis_vertical=true` in `_mirror_offset`'s convention); VERTICAL reflects Y
## (mirrors top<->bottom).
enum FlipDir { HORIZONTAL, VERTICAL }


## Axis-aligned min/max over a set of vertex ids -- unlike `centroid_and_radius` (center +
## radius), `mirror_shape` needs the actual extent to derive its mirror axis from.
static func _bbox(doc: AssetDocument, vertex_ids: Array) -> Dictionary:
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


## Field-for-field snapshot of edge `eid`'s style (everything `connect_vertices` takes besides
## the endpoints) -- captured before a seam edge is deleted so its look can be cloned onto
## whatever reconnects the mirrored geometry in its place. Empty if `eid` doesn't resolve to a
## real edge (a malformed/partial loop with a missing boundary edge -- tolerated the same way
## `boundary_edge_ids` tolerates it).
static func _edge_style(doc: AssetDocument, eid: int) -> Dictionary:
	if eid == -1:
		return {}
	var e := doc.edges.get_edge(eid)
	if e == null:
		return {}
	return {
		"layer": e.layer, "stroke": e.stroke, "width": e.width,
		"roughness": e.roughness, "bowing": e.bowing, "sketch_passes": e.sketch_passes,
		"dash_length": e.dash_length, "dash_gap": e.dash_gap, "cap": e.cap, "join": e.join,
		"line_count": e.line_count, "line_gap": e.line_gap,
	}


## Connects `a`-`b` with a clone of `style` (from `_edge_style`) -- no-op if `a == b` or `style`
## is empty (nothing to clone, e.g. the seam edge it came from didn't exist).
static func _connect_styled(doc: AssetDocument, a: int, b: int, style: Dictionary) -> void:
	if a == b or style.is_empty():
		return
	connect_vertices(doc, a, b, style["layer"], style["stroke"], style["width"],
		style["roughness"], style["bowing"], style["sketch_passes"], style["dash_length"],
		style["dash_gap"], style["cap"], style["join"], style["line_count"], style["line_gap"])


## Mirrors one half of a Shape-mode selection onto the other, replacing the target side's
## vertices/edges entirely and splicing the result back into the SAME face loop(s). `target` is a
## `connected_component`-shaped selection (`EditTool`'s Shape mode already
## expands a click to the whole shape -- see `edit_tool.gd`). The mirror axis is the selection's
## own bounding-box midline (doubled, so reflection stays exact integer
## math even for an odd extent); `dir` picks which axis and which half is authoritative ("kept")
## vs. replaced. No-op if `target` has fewer than 2 vertices, or a zero-width/height extent on
## the relevant axis (nothing to mirror against either way).
## Returns every vertex id the resulting mirrored shape ends up made of (kept-side ids unchanged,
## replace-side ids remapped to their new/reused mirror image) -- the caller's cue for which ids to
## re-select and keep in Layers-panel edit-focus scope, same shape `commit_duplicate_scaled` returns
## for the same reason (the replace side is a batch of brand-new ids a stale focus snapshot has no
## way to know about otherwise).
static func mirror_shape(doc: AssetDocument, target: Dictionary, dir: int) -> Array[int]:
	var vertex_ids: Array = target.get("vertices", [])
	if vertex_ids.size() < 2:
		return []
	var axis_vertical := dir == MirrorShapeDir.LEFT_TO_RIGHT or dir == MirrorShapeDir.RIGHT_TO_LEFT
	var keep_low := dir == MirrorShapeDir.LEFT_TO_RIGHT or dir == MirrorShapeDir.TOP_TO_BOTTOM
	var bbox := _bbox(doc, vertex_ids)
	var min_v: Vector2 = bbox["min"]
	var max_v: Vector2 = bbox["max"]
	var axis2 := (min_v.x + max_v.x) if axis_vertical else (min_v.y + max_v.y)
	var extent := (max_v.x - min_v.x) if axis_vertical else (max_v.y - min_v.y)
	if is_equal_approx(extent, 0.0):
		return []

	# KEEP (source, incl. exactly-on-axis) vs. REPLACE (target side) -- against the selection's
	# own bbox midline.
	var is_replace := func(vid: int) -> bool:
		var p := doc.vertices.get_pos(vid)
		var coord := p.x if axis_vertical else p.y
		var d := 2.0 * coord - axis2
		return d > 0.0 if keep_low else d < 0.0

	# Lazily maps a vertex to its mirror image the first time it's needed (memoized) -- an
	# exactly-on-axis vertex maps to itself, so it's shared rather than duplicated.
	var mir: Dictionary[int, int] = {}
	var mirror_of_vertex := func(vid: int) -> int:
		if mir.has(vid):
			return mir[vid]
		var p := doc.vertices.get_pos(vid)
		var mp := Vector2(axis2 - p.x, p.y) if axis_vertical else Vector2(p.x, axis2 - p.y)
		var result := vid if mp.is_equal_approx(p) else vertex_at_or_create(doc, mp)
		mir[vid] = result
		return result

	# Creates (or reuses, via `connect_vertices`' own dedup) the mirrored copy of an existing
	# edge, cloning its style + reflecting its curve offsets -- skipped if both endpoints map to
	# themselves (a fully on-axis edge, already its own mirror).
	var mirror_edge := func(eid: int) -> int:
		var e := doc.edges.get_edge(eid)
		if e == null:
			return -1
		var ma: int = mirror_of_vertex.call(e.a)
		var mb: int = mirror_of_vertex.call(e.b)
		if ma == e.a and mb == e.b:
			return -1
		var neid := connect_vertices(doc, ma, mb, e.layer, e.stroke, e.width, e.roughness,
			e.bowing, e.sketch_passes, e.dash_length, e.dash_gap, e.cap, e.join, e.line_count, e.line_gap)
		if e.is_curved():
			var ne := doc.edges.get_edge(neid)
			ne.curve = e.curve
			ne.cp1 = _mirror_offset(e.cp1, axis_vertical)
			ne.cp2 = _mirror_offset(e.cp2, axis_vertical)
		if e.gradient != null:
			doc.edges.get_edge(neid).gradient = e.gradient.clone()
		return neid

	# A face's boundary edges are governed entirely by `_mirror_face_loop` below (rebuilt, or
	# left fully alone if skipped as degenerate) -- excluded from the generic per-edge pass so
	# that pass never independently deletes/mirrors an edge out from under a face's own loop.
	var faces: Array = target.get("faces", [])
	var face_boundary: Dictionary[int, bool] = {}
	for f_id in faces:
		for eid in boundary_edge_ids(doc, int(f_id)):
			face_boundary[eid] = true
	for f_id in faces:
		_mirror_face_loop(doc, int(f_id), is_replace, mirror_of_vertex, mirror_edge)

	# Standalone edges (open Line-tool chains caught in the same selection, or the boundary of a
	# face `_mirror_face_loop` skipped as degenerate -- excluded above, left untouched here too).
	var edge_ids: Array = target.get("edges", [])
	for e_id in edge_ids:
		var eid := int(e_id)
		if face_boundary.has(eid):
			continue
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		var a_replace: bool = is_replace.call(e.a)
		var b_replace: bool = is_replace.call(e.b)
		if not a_replace and not b_replace:
			mirror_edge.call(eid)
		elif a_replace and b_replace:
			doc.edges.remove(eid)
		else:
			var style := _edge_style(doc, eid)
			var keep_end := e.b if a_replace else e.a
			doc.edges.remove(eid)
			var mk: int = mirror_of_vertex.call(keep_end)
			if mk != keep_end:
				_connect_styled(doc, keep_end, mk, style)

	for v in vertex_ids:
		var vid := int(v)
		if is_replace.call(vid):
			_prune_if_orphaned(doc, vid)

	# `mir` maps a vid to its mirror partner (itself, if exactly on-axis) -- NOT vid's "final
	# identity": a kept vertex keeps its own id AND can separately gain its partner spliced in
	# alongside it as a seam vertex (see `_mirror_face_loop`'s off-axis-boundary case), so both need
	# reporting, not just one or the other.
	var result: Array[int] = []
	for v in vertex_ids:
		var vid := int(v)
		if doc.vertices.has(vid) and not result.has(vid):
			result.append(vid)
		if mir.has(vid):
			var partner: int = mir[vid]
			if doc.vertices.has(partner) and not result.has(partner):
				result.append(partner)
	return result


## Copies curve shape (kind + mirrored cp1/cp2) from each keep-side edge in `edge_ids` onto its
## already-existing mirror-image edge on the opposite side of the selection's own bounding-box axis
## -- the curve-only counterpart to `mirror_shape` above. Unlike `mirror_shape`, this never creates,
## deletes, or moves a vertex or edge; it only overwrites curve fields on an edge that's already
## there (typically produced by `mirror_shape` or a hand-authored symmetric shape). `dir` picks the
## mirror axis + which side is authoritative, same `MirrorShapeDir` as `mirror_shape`. A keep-side
## edge whose mirror image can't be found (no vertex at the reflected position, or no edge between
## the two reflected vertices) is silently left alone -- an unpaired edge in the selection is not an
## error. Returns the ids of edges actually overwritten.
static func mirror_edge_curves(doc: AssetDocument, edge_ids: Array, dir: int) -> Array[int]:
	var vertex_ids: Array = []
	for e_id in edge_ids:
		var e := doc.edges.get_edge(int(e_id))
		if e != null:
			vertex_ids.append(e.a)
			vertex_ids.append(e.b)
	if vertex_ids.size() < 2:
		return []
	var axis_vertical := dir == MirrorShapeDir.LEFT_TO_RIGHT or dir == MirrorShapeDir.RIGHT_TO_LEFT
	var keep_low := dir == MirrorShapeDir.LEFT_TO_RIGHT or dir == MirrorShapeDir.TOP_TO_BOTTOM
	var bbox := _bbox(doc, vertex_ids)
	var min_v: Vector2 = bbox["min"]
	var max_v: Vector2 = bbox["max"]
	var axis2 := (min_v.x + max_v.x) if axis_vertical else (min_v.y + max_v.y)
	var extent := (max_v.x - min_v.x) if axis_vertical else (max_v.y - min_v.y)
	if is_equal_approx(extent, 0.0):
		return []

	# Same keep/replace formula as `mirror_shape`'s own `is_replace`, against this selection's bbox
	# midline rather than a drawn Mirror-mode region.
	var is_replace := func(vid: int) -> bool:
		var p := doc.vertices.get_pos(vid)
		var coord := p.x if axis_vertical else p.y
		var d := 2.0 * coord - axis2
		return d > 0.0 if keep_low else d < 0.0

	var mirror_pos := func(p: Vector2) -> Vector2:
		return Vector2(axis2 - p.x, p.y) if axis_vertical else Vector2(p.x, axis2 - p.y)

	var touched: Array[int] = []
	for e_id in edge_ids:
		var eid := int(e_id)
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		if is_replace.call(e.a) or is_replace.call(e.b):
			continue  # only a fully keep-side edge donates its curve -- a replace-side or axis-straddling edge in the selection is simply skipped
		var ma := doc.vertices.find_at(mirror_pos.call(doc.vertices.get_pos(e.a)))
		var mb := doc.vertices.find_at(mirror_pos.call(doc.vertices.get_pos(e.b)))
		if ma == -1 or mb == -1:
			continue
		var target_eid := doc.edges.find_between(ma, mb)
		if target_eid == -1 or target_eid == eid:
			continue
		var te := doc.edges.get_edge(target_eid)
		var m_cp1 := _mirror_offset(e.cp1, axis_vertical)
		var m_cp2 := _mirror_offset(e.cp2, axis_vertical)
		var m_extra_cp1: Array[Vector2] = []
		for v in e.extra_cp1:
			m_extra_cp1.append(_mirror_offset(v, axis_vertical))
		var m_extra_cp2: Array[Vector2] = []
		for v in e.extra_cp2:
			m_extra_cp2.append(_mirror_offset(v, axis_vertical))
		te.curve = e.curve
		# CUBIC's cp1/cp2 (and their extra_cp1/extra_cp2 "force" handles, see CLAUDE.md "Multi-handle
		# curved edges") are endpoint-relative (cp1/extra_cp1 near a, cp2/extra_cp2 near b) -- if the
		# matched edge's own a/b run opposite to the source's mirrored a/b, the two slots swap ends
		# too. QUAD's lone cp1 slot is a chord-midpoint offset instead (the cp2 slot always unused/
		# zero), so it never needs this swap -- a real polygon's opposite boundary edges are normally
		# stored in reversed a/b order (the loop runs one side top-to-bottom, the other bottom-to-
		# top), so applying the CUBIC swap to a QUAD edge would shove its actual bow into the ignored
		# cp2 slot and zero out the visible curve.
		if e.curve == EdgeData.CurveKind.CUBIC and te.a != ma:
			te.cp1 = m_cp2
			te.cp2 = m_cp1
			te.extra_cp1 = m_extra_cp2
			te.extra_cp2 = m_extra_cp1
		else:
			te.cp1 = m_cp1
			te.cp2 = m_cp2
			te.extra_cp1 = m_extra_cp1
			te.extra_cp2 = m_extra_cp2
		touched.append(target_eid)
	return touched


## Rebuilds face `fid`'s own loop in place so its replace-side run of vertices becomes an exact
## mirror of its keep-side run, keeping the face a single loop (never split into two faces). A
## no-op (face left completely untouched, including every one of its boundary edges) unless the
## loop has exactly one contiguous keep-run and one contiguous replace-run -- a loop whose mirror
## axis crosses its own boundary more than twice (not star-shaped relative to the axis) is a
## degenerate case deliberately left alone rather than mirrored incorrectly.
static func _mirror_face_loop(doc: AssetDocument, fid: int, is_replace: Callable, mirror_of_vertex: Callable,
		mirror_edge: Callable) -> void:
	var f := doc.faces.get_face(fid)
	if f == null:
		return
	var old_loop := f.loop.duplicate()
	var n := old_loop.size()
	if n < 3:
		return
	var replace_flags: Array[bool] = []
	for i in n:
		var is_r: bool = is_replace.call(int(old_loop[i]))
		replace_flags.append(is_r)
	var transitions := 0
	var replace_start := -1
	for i in n:
		var prev: bool = replace_flags[(i - 1 + n) % n]
		if replace_flags[i] != prev:
			transitions += 1
			if replace_flags[i]:
				replace_start = i
	if transitions != 2 or replace_start == -1:
		return
	var replace_len := 0
	var i := replace_start
	while replace_flags[i]:
		replace_len += 1
		i = (i + 1) % n
	var keep_start := (replace_start + replace_len) % n
	var keep: Array[int] = []
	for j in (n - replace_len):
		keep.append(int(old_loop[(keep_start + j) % n]))
	if keep.size() < 2:
		return  # a single kept vertex has no interior arc to mirror into a valid replacement

	# Cache the two seam edges' styles before deleting them -- one may connect the run's other
	# end if `replace_len == 1` (kp/first_replace and last_replace/k1 are still 2 distinct edges).
	var first_replace := int(old_loop[replace_start])
	var last_replace := int(old_loop[(replace_start + replace_len - 1) % n])
	var kp: int = keep[keep.size() - 1]
	var k1: int = keep[0]
	var seam_end_id := doc.edges.find_between(kp, first_replace)
	var seam_start_id := doc.edges.find_between(last_replace, k1)
	var seam_end_style := _edge_style(doc, seam_end_id)
	var seam_start_style := _edge_style(doc, seam_start_id)

	# Delete every old edge touching the replace run: its internal consecutive pairs + both seams.
	if seam_end_id != -1:
		doc.edges.remove(seam_end_id)
	if seam_start_id != -1 and seam_start_id != seam_end_id:
		doc.edges.remove(seam_start_id)
	for j in range(replace_len - 1):
		var a := int(old_loop[(replace_start + j) % n])
		var b := int(old_loop[(replace_start + j + 1) % n])
		var eid := doc.edges.find_between(a, b)
		if eid != -1:
			doc.edges.remove(eid)

	# Splice the loop: the kept arc unchanged, then its mirror reversed -- an arc endpoint that's
	# exactly on-axis maps to itself and is skipped here (it's already present once, in `keep`).
	var mkp: int = mirror_of_vertex.call(kp)
	var mk1: int = mirror_of_vertex.call(k1)
	var new_loop := PackedInt32Array()
	for v in keep:
		new_loop.append(v)
	if mkp != kp:
		new_loop.append(mkp)
	for idx in range(keep.size() - 2, 0, -1):
		var mv: int = mirror_of_vertex.call(keep[idx])
		new_loop.append(mv)
	if mk1 != k1:
		new_loop.append(mk1)
	f.loop = new_loop

	# Mirroring every kept-arc edge also produces the seam connection for free whenever that end
	# IS exactly on-axis (mirroring (keep[-2], kp) yields (mirror(keep[-2]), kp) directly). An
	# off-axis arc endpoint's mirror is a genuinely new, still-unconnected point, so it needs an
	# explicit seam-replacement edge below, cloning the deleted seam's style.
	for idx in range(keep.size() - 1):
		var eid2 := doc.edges.find_between(keep[idx], keep[idx + 1])
		if eid2 != -1:
			mirror_edge.call(eid2)
	if mkp != kp:
		_connect_styled(doc, kp, mkp, seam_end_style)
	if mk1 != k1:
		_connect_styled(doc, mk1, k1, seam_start_style)


## Face ids in `doc` whose ENTIRE loop is contained in `vset` (a Dictionary/Set of vertex ids, or
## anything else with a fast `.has(int)`) AND carry a gradient fill -- the "whole shape moved, not
## just reshaped" test both `EditTool`'s drag and `editor_shell._nudge`'s WASD move share, since a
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
		for v in f.loop:
			if not vset.has(int(v)):
				fully = false
				break
		if fully:
			out.append(fid)
	return out


## Flips (mirrors in place) every vertex + curved-edge control offset in `target` about the
## selection's OWN bounding-box center -- a true in-place reflection. Distinct from `mirror_shape`
## (replaces one half with a mirrored copy of the other, creating new ids) -- `flip_shape` never
## creates or destroys a vertex/edge/face id, it only moves/updates the ones already in `target`.
## One shared axis over the WHOLE selection (same "one bbox, not per-shape" convention
## `mirror_shape`/`mirror_edge_curves` already use via `selection_target`) -- flipping several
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
	var bbox := _bbox(doc, vertex_ids)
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
			e.cp1 = _mirror_offset(e.cp1, axis_vertical)
			e.cp2 = _mirror_offset(e.cp2, axis_vertical)
			for i in e.extra_cp1.size():
				e.extra_cp1[i] = _mirror_offset(e.extra_cp1[i], axis_vertical)
			for i in e.extra_cp2.size():
				e.extra_cp2[i] = _mirror_offset(e.extra_cp2[i], axis_vertical)

	for f_id in target.get("faces", []):
		var f := doc.faces.get_face(int(f_id))
		if f != null:
			var reversed_loop := f.loop.duplicate()
			reversed_loop.reverse()
			f.loop = reversed_loop
			if f.gradient != null:
				# p0/p1 are ABSOLUTE world positions (see FaceGradient's own header comment), unlike
				# a vertex-relative cp1/cp2 offset -- mirror them with the same axis2-reflection
				# formula the vertices above just got, not _mirror_offset's negation-about-zero.
				f.gradient.p0 = _mirror_point(f.gradient.p0, axis2, axis_vertical)
				f.gradient.p1 = _mirror_point(f.gradient.p1, axis2, axis_vertical)
