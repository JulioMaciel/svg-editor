class_name ScaleOps
extends RefCounted
## Scaling a shape selection or a whole document: pivot resolution, the uniform / inset factor, the live preview geometry,
## the commit (in place or as a scaled duplicate). Pure statics over a document. .claude/docs/FIT_CANVAS.md, .claude/docs/MOVE_LANDING.md

## Every vertex/edge/face in the document -- the scope a Scale step falls back to when nothing is
## selected. Same result shape as `TopologyQueries.selection_target`/`TopologyQueries.connected_component` ("vertices"/"edges"/
## "faces" arrays of ids).
static func whole_document_target(doc: AssetDocument) -> Dictionary:
	var vertices: Array[int] = doc.vertices.ids()
	var edges: Array[int] = doc.edges.ids()
	var faces: Array[int] = doc.faces.ids()
	return {"vertices": vertices, "edges": edges, "faces": faces}


## Sentinel for "no explicit pivot": `scale_target` and friends then scale about the target's own
## bounding-box centre, the historical behaviour. A real pivot is a finite point.
const NO_PIVOT := Vector2(NAN, NAN)


## Two vertex positions closer than this are the SAME position for `can_scale_target`'s weld test:
## mirror/duplicate operations leave float noise (26.3 vs 26.19999) between vertices that are
## logically coincident, and a real distinct position is never this close (the finest grid a vertex
## may sit on is 0.01, Layer Outline's).
const COINCIDENT_EPS := 0.005


## The fixed point of a scale: `pivot` when it is a real point, else the bbox centre of `vertex_ids`
## (which must be non-empty).
static func _resolve_pivot(doc: AssetDocument, vertex_ids: Array, pivot: Vector2) -> Vector2:
	if not is_nan(pivot.x) and not is_nan(pivot.y):
		return pivot
	var bbox := TransformOps.vertex_bbox(doc, vertex_ids)
	var min_v: Vector2 = bbox["min"]
	var max_v: Vector2 = bbox["max"]
	return (min_v + max_v) * 0.5


## Shared legality predicate for a Scale step -- both editor_shell's handler and `scale_target`
## itself call this, so a step can never be accepted in one place and refused in the other (same
## discipline as `VertexEdgeOps.split_candidate_face`/`HullOps.hull_candidate_faces`). False when `target` has fewer than
## 2 vertices, `factor` isn't positive, or shrinking would land two vertices that sit at DIFFERENT
## positions on the identical 0.1 decimal-grid point (`TopologyOps.snap_decimal`) -- the minimum-size rule: past
## that point the step would silently weld geometry together. Vertices that ALREADY share a
## position (a Split's twin cut vertices, the two sides of a split-hole seam) keep sharing it
## and are not a weld, so they never refuse a step on their own -- before this was keyed by
## position, one such pair made a whole-document scale impossible at any factor. `pivot` is
## `scale_target`'s.
static func can_scale_target(doc: AssetDocument, target: Dictionary, factor: float,
		pivot: Vector2 = NO_PIVOT) -> bool:
	var vertex_ids: Array = target.get("vertices", [])
	if vertex_ids.size() < 2 or factor <= 0.0:
		return false
	var center := _resolve_pivot(doc, vertex_ids, pivot)
	# destination -> the position it came FROM, so a second arrival from the SAME source is no weld.
	var seen: Dictionary[Vector2, Vector2] = {}
	for v in vertex_ids:
		var p := doc.vertices.get_pos(int(v))
		var np := TopologyOps.snap_decimal(center + (p - center) * factor)
		if seen.has(np):
			if seen[np].distance_to(p) > COINCIDENT_EPS:
				return false
		else:
			seen[np] = p
	return true


## Scales `target` by `factor` about `pivot` -- by default (`NO_PIVOT`) its OWN bounding-box
## center -- rounding every result to the 0.1
## decimal grid (`TopologyOps.snap_decimal`) -- the same minimum resolution curve/
## gradient handles already round to. Curve control offsets (`cp1`/`cp2` AND the CUBIC-only
## `extra_cp1`/`extra_cp2` "force" handles) are raw offsets added to their edge's endpoints, so they
## scale by the same factor, left fractional (never snapped -- they always are already). A face
## gradient's `p0`/`p1` are ABSOLUTE world points (see FaceGradient's own header comment), so they
## get the same center-relative scaling the vertices do. No-op (returns false, mutates nothing) when
## `can_scale_target` is false -- caller must check first if it needs to distinguish "refused" from
## "applied". `checked = false` skips ONLY that weld test, for a caller measuring a hypothetical
## result (FitCanvas's frame search must not be refused mid-search); it still refuses an empty
## target or a non-positive factor.
static func scale_target(doc: AssetDocument, target: Dictionary, factor: float,
		pivot: Vector2 = NO_PIVOT, checked: bool = true) -> bool:
	var vertex_ids: Array = target.get("vertices", [])
	if checked:
		if not can_scale_target(doc, target, factor, pivot):
			return false
	elif vertex_ids.is_empty() or factor <= 0.0:
		return false
	var center := _resolve_pivot(doc, vertex_ids, pivot)

	for v in vertex_ids:
		var vid := int(v)
		var p := doc.vertices.get_pos(vid)
		doc.vertices.set_pos(vid, TopologyOps.snap_decimal(center + (p - center) * factor))

	for e_id in target.get("edges", []):
		var e := doc.edges.get_edge(int(e_id))
		if e == null:
			continue
		e.cp1 *= factor
		e.cp2 *= factor
		for i in e.extra_cp1.size():
			e.extra_cp1[i] *= factor
		for i in e.extra_cp2.size():
			e.extra_cp2[i] *= factor

	for f_id in target.get("faces", []):
		var f := doc.faces.get_face(int(f_id))
		if f != null and f.gradient != null:
			f.gradient.p0 = center + (f.gradient.p0 - center) * factor
			f.gradient.p1 = center + (f.gradient.p1 - center) * factor
	return true


## `whole_document_target` + `scale_target`, plus everything a whole-asset scale must carry that a
## per-selection one need not (see `_scale_document_extras`) and the doc-wide pixel compensation
## that keeps a scale a change in RESOLUTION rather than in look: `px_per_cell` divides by `factor`
## (floored, min 1) and `tile_period` multiplies by it (only when already set -- a freeform doc
## stays freeform). That keeps the SVG export's pixel size and every pattern's on-shape scale
## (`uv = world * px_per_cell / tiling`) unchanged; the atlas bake reads neither field. An arbitrary
## factor rounds both ints, the drift .claude/docs/FIT_CANVAS.md documents. `pivot` is `scale_target`'s
## -- a `tile_period` doc must pass the ORIGIN, since its frame is fixed at [0, tile_period]. Returns
## false (mutates nothing) when the whole-document target fails `can_scale_target` (e.g. a
## single-vertex document, or a shrink that would collapse two vertices onto the same 0.1 point);
## `checked = false` skips only that weld test (see `scale_target`).
static func scale_whole_document(doc: AssetDocument, factor: float, pivot: Vector2 = NO_PIVOT,
		checked: bool = true) -> bool:
	var target := whole_document_target(doc)
	var vertex_ids: Array = target["vertices"]
	if vertex_ids.is_empty():
		return false
	var center := _resolve_pivot(doc, vertex_ids, pivot)
	if not scale_target(doc, target, factor, center, checked):
		return false
	doc.px_per_cell = maxi(1, roundi(float(doc.px_per_cell) / factor))
	if doc.tile_period > 0:
		doc.tile_period = maxi(1, roundi(float(doc.tile_period) * factor))
	_scale_document_extras(doc, factor, center)
	return true


## The whole-document half of `scale_whole_document` -- everything sized or placed in grid cells that
## lives OUTSIDE the vertex/edge/gradient set `scale_target` walks, and would otherwise be left
## behind at the old size:
##  - a face's and a Line's outline width (grid cells), or a 4x shrink leaves every outline 4x too fat;
##  - a Component/Shape-Component instance's `instance_offset`, an ABSOLUTE anchor the instance is
##    re-derived from every tick (`resync_instances`/`resync_shape_instances`) -- unscaled, the next
##    resync lands the scaled master's local shape at the OLD anchor;
##  - the reference image's placement rect, so a tracing guide stays under the drawing it traces.
##  - a Layer Outline recipe (`LayerData.outline`): every distance in it is in grid cells too (`OutlineRecipe.scale`),
##    so it follows the art; Fit then rebuilds the rim from the scaled recipe.
static func _scale_document_extras(doc: AssetDocument, factor: float, center: Vector2) -> void:
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		if f.outline_width > 0.0:
			f.outline_width *= factor
		if f.instance_of != -1:
			f.instance_offset = center + (f.instance_offset - center) * factor
	for lid in doc.layers.order():
		var layer := doc.layers.get_layer(lid)
		if layer != null and layer.instance_of != -1:
			layer.instance_offset = center + (layer.instance_offset - center) * factor
		if layer != null and layer.outline != null:
			layer.outline.scale(factor)
	for line_id in doc.lines.ids():
		var l := doc.lines.get_line(line_id)
		if l != null and l.outline_width > 0.0:
			l.outline_width *= factor
	var r := doc.reference.rect
	if r.size.x > 0.0 and r.size.y > 0.0:
		doc.reference.rect = Rect2(center + (r.position - center) * factor, r.size * factor)


## Scales every vertex position by `factor` around `center` (both grid-space), rounding each result
## to the nearest whole cell -- unlike `scale_target`'s 0.1 decimal-grid rounding, `factor` is
## typically irrational (e.g. the Reference panel's 1.1-per-click growth), so this is lossy by
## design; vertices stay integer-grid by convention regardless (see CLAUDE.md "Vertices stay integer
## grid coords, by convention"). Curve control offsets scale too, same as `scale_target`, but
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
		# A hole ring insets the OTHER way (the shape interior lies outside the ring): shrinking the shape grows its holes.
		for ring in f.holes:
			var hole_pts := PackedVector2Array()
			for v in ring:
				hole_pts.append(Vector2(doc.vertices.get_pos(int(v))))
			var hole_inset := _inset_loop(hole_pts, -shrink)
			for i in ring.size():
				var hvid := int(ring[i])
				var hole_sum: Vector2 = sums.get(hvid, Vector2.ZERO)
				sums[hvid] = hole_sum + hole_inset[i]
				var hole_count: int = counts.get(hvid, 0)
				counts[hvid] = hole_count + 1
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
## on, mirroring `ViewCurveSampler.ring_points` — straight loop points otherwise — so a curved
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
		for eid in TopologyQueries.boundary_edge_ids(doc, fid):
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
## .ViewCurveSampler.ring_points` but reading `snapped` preview positions instead of live doc ones.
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
## Free, see `_snap_positions`), one new edge per target edge (curve fields cloned — same as
## `LayerEditOps.duplicate_layer` — with `cp1`/`cp2` scaled by the uniform factor even in INSET mode, since a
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
		var neid := doc.edges.add(vmap[e.a], vmap[e.b], e.layer)
		var ne := doc.edges.get_edge(neid)
		ne.curve = e.curve
		ne.cp1 = e.cp1 * factor
		ne.cp2 = e.cp2 * factor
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
		if f.has_holes():
			var new_holes: Array[PackedInt32Array] = []
			for ring in f.holes:
				var new_ring := PackedInt32Array()
				for v in ring:
					new_ring.append(vmap[int(v)])
				new_holes.append(new_ring)
			doc.faces.set_holes(nfid, new_holes)
		if f.gradient != null:
			var g := f.gradient.clone()
			g.p0 = center + (g.p0 - center) * factor
			g.p1 = center + (g.p1 - center) * factor
			doc.faces.set_gradient(nfid, g)
		if f.outline_width > 0.0:
			# Scaled by `factor` too -- a spatial quantity (grid cells), same as cp1/cp2 above.
			doc.faces.set_outline(nfid, f.outline_width * factor, f.outline_color, f.outline_align, f.outline_join)
		# Only a face with its own explicit Layers-panel name gets one carried onto its duplicate --
		# an unnamed source has nothing stable to copy (its "Shape N" label is a transient per-layer
		# row index, not real state), so the duplicate just keeps its own fresh auto label too.
		if f.name != "":
			doc.faces.set_name(nfid, _incremented_shape_name(doc, f.name))
		if f.side != "":
			doc.faces.set_side(nfid, f.side)  # plain carry, no opposite -- shapes have no auto-swap
		if f.side_v != "":
			doc.faces.set_side_v(nfid, f.side_v)
		if f.side_r != "":
			doc.faces.set_side_r(nfid, f.side_r)
		new_faces.append(nfid)
	return {"vertices": new_vertices, "edges": new_edges, "faces": new_faces}


## Appends/bumps a trailing `_N` suffix on `base_name` until the result is unused by any face in
## `doc` -- "Chair" -> "Chair_2"; duplicating that copy again bumps the existing counter
## ("Chair_2" -> "Chair_3") instead of stacking a second one ("Chair_2_2"). Scans the whole document
## (not just `base_name`'s own layer) since Layers-panel shape names have no other uniqueness scope.
## Thin wrapper over the shared `unique_child_name` suffix algorithm -- see
## .claude/docs/NAME_UNIQUENESS.md.
static func _incremented_shape_name(doc: AssetDocument, base_name: String) -> String:
	var existing := PackedStringArray()
	for fid in doc.faces.ids():
		existing.append(doc.faces.get_face(fid).name)
	var re := RegEx.new()
	re.compile("^(.*)_(\\d+)$")
	var m := re.search(base_name)
	if m == null:
		return ShapeNaming.unique_child_name(existing, base_name)
	# Already suffixed -- bump strictly past the parsed counter rather than falling back to the
	# bare root (which `unique_child_name` would otherwise happily reuse if nothing else claims
	# it), so re-duplicating "Chair_2" lands on "Chair_3", never plain "Chair".
	var root := m.get_string(1)
	var n := int(m.get_string(2)) + 1
	while existing.has("%s_%d" % [root, n]):
		n += 1
	return "%s_%d" % [root, n]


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
	var winding := 1.0 if PolyMath.signed_area(pts) >= 0.0 else -1.0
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
