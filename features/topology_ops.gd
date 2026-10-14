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


## Every vertex/edge/face in the document -- the scope a Scale step falls back to when nothing is
## selected. Same result shape as `selection_target`/`connected_component` ("vertices"/"edges"/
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
	var bbox := _bbox(doc, vertex_ids)
	var min_v: Vector2 = bbox["min"]
	var max_v: Vector2 = bbox["max"]
	return (min_v + max_v) * 0.5


## Shared legality predicate for a Scale step -- both editor_shell's handler and `scale_target`
## itself call this, so a step can never be accepted in one place and refused in the other (same
## discipline as `split_candidate_face`/`hull_candidate_faces`). False when `target` has fewer than
## 2 vertices, `factor` isn't positive, or shrinking would land two vertices that sit at DIFFERENT
## positions on the identical 0.1 decimal-grid point (`snap_decimal`) -- the minimum-size rule: past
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
		var np := snap_decimal(center + (p - center) * factor)
		if seen.has(np):
			if seen[np].distance_to(p) > COINCIDENT_EPS:
				return false
		else:
			seen[np] = p
	return true


## Scales `target` by `factor` about `pivot` -- by default (`NO_PIVOT`) its OWN bounding-box
## center -- rounding every result to the 0.1
## decimal grid (`snap_decimal`) -- the same minimum resolution curve/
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
		doc.vertices.set_pos(vid, snap_decimal(center + (p - center) * factor))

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
## factor rounds both ints, the drift .claude/docs/SCALE.md documents. `pivot` is `scale_target`'s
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
		if f.loop.has(id):
			for ring in f.rings():
				for v in ring:
					if int(v) != id:
						neighbors[int(v)] = true
			doc.faces.remove(fid)
			continue
		# The vertex is on a HOLE ring only: that hole goes, the shape stays (its other edges are left as
		# free edges, exactly like a deleted face).
		var kept: Array[PackedInt32Array] = []
		for ring in f.holes:
			if not ring.has(id):
				kept.append(ring)
				continue
			for v in ring:
				if int(v) != id:
					neighbors[int(v)] = true
		doc.faces.set_holes(fid, kept)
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


## Delete-selection policy for a single edge (Delete/Backspace on an EDGE-kind selection) --
## distinct from `delete_edge` itself, which whole-shape deletion (`delete_shape`) still uses
## unconditionally. A STRAIGHT edge can't be deleted this way (it's topology-only glue for its
## owning face's boundary -- see CLAUDE.md "Lines and Outlines were fully removed"); a curved edge
## instead reverts to STRAIGHT, since "delete the curve" is the intent. Same as Curve mode's own
## right-click straighten, this clears every handle offset outright -- no leftover control data
## should linger to reappear (as a stray far-away handle) if the edge is later re-curved.
## Straightening keeps the edge and its endpoints intact -- no cascade, no orphan pruning.
static func delete_edge_or_straighten(doc: AssetDocument, id: int) -> void:
	var e := doc.edges.get_edge(id)
	if e == null or e.curve == EdgeData.CurveKind.STRAIGHT:
		return
	e.curve = EdgeData.CurveKind.STRAIGHT
	e.cp1 = Vector2.ZERO
	e.cp2 = Vector2.ZERO
	e.extra_cp1.clear()
	e.extra_cp2.clear()


## Removes `vid` once nothing uses it -- no edge, no face loop and no Line chain (a Line chain vertex
## whose edges were removed is still in use: pruning it left the Line pointing at a dead id).
static func _prune_if_orphaned(doc: AssetDocument, vid: int) -> void:
	if not doc.edges.touches_vertex(vid) and not doc.faces.touches_vertex(vid) and not doc.lines.touches_vertex(vid):
		doc.vertices.remove(vid)


static func delete_face(doc: AssetDocument, id: int) -> void:
	doc.faces.remove(id)


## Deletes the faces `ids` AND the boundary edges (holes included) no surviving face or Line still runs along, pruning the
## vertices that leaves unused -- the Delete key's face cascade, so a face-only selection (Grid Filter, Face-mode box)
## strands no stray geometry (OrphanScan). `delete_face` stays the bare removal for callers that keep the edges.
static func delete_faces(doc: AssetDocument, ids: Array[int]) -> void:
	var candidates: Array[int] = []
	for fid in ids:
		candidates.append_array(boundary_edge_ids(doc, fid))
	for fid in ids:
		delete_face(doc, fid)
	var seen: Dictionary[int, bool] = {}
	for eid in candidates:
		if seen.has(eid):
			continue
		seen[eid] = true
		if _edge_owned_by_any_face(doc, eid) or _edge_owned_by_any_line(doc, eid):
			continue
		delete_edge(doc, eid)


## True if some Line chain runs along `eid` (its two endpoints adjacent in the chain).
static func _edge_owned_by_any_line(doc: AssetDocument, eid: int) -> bool:
	var e := doc.edges.get_edge(eid)
	if e == null:
		return false
	for lid in doc.lines.using_vertex(e.a):
		if line_edge_ids(doc, lid).has(eid):
			return true
	return false


## Deletes a layer and all edges/faces assigned to it -- cascading first into any sub-layers of
## `layer_id` (one level only, so this never recurses past a single nested call; a sub-layer itself
## has no children of its own, see LayerData.parent_id). Unlike delete_edge/delete_face, the removed
## edges/faces here aren't routed through those per-item ops, so their own vertices are pruned
## directly afterward (via _prune_if_orphaned) -- otherwise a vertex used only by this layer's
## geometry would strand as an edit-mode-only orphan point with no shape left using it.
static func delete_layer(doc: AssetDocument, layer_id: int) -> void:
	for child_id in doc.layers.children_of(layer_id):
		delete_layer(doc, child_id)
	var touched_vertices: Dictionary[int, bool] = {}
	for eid in doc.edges.ids_in_layer(layer_id):
		var e := doc.edges.get_edge(eid)
		touched_vertices[e.a] = true
		touched_vertices[e.b] = true
		doc.edges.remove(eid)
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		for ring in f.rings():
			for v in ring:
				touched_vertices[int(v)] = true
		doc.faces.remove(fid)
	for vid in touched_vertices:
		_prune_if_orphaned(doc, vid)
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


## "left"<->"right" lookup backing LayerData.side (horizontal axis) auto-tagging (duplicate_layer,
## ComponentOps.add_instance) -- "" and "center" (untagged / no opposite) map to themselves.
static func opposite_side_h(side: String) -> String:
	if side == "left":
		return "right"
	if side == "right":
		return "left"
	return side


## "top"<->"bottom" lookup backing LayerData.side_v auto-tagging -- same idiom as
## opposite_side_h, "" and "center" map to themselves.
static func opposite_side_v(side: String) -> String:
	if side == "top":
		return "bottom"
	if side == "bottom":
		return "top"
	return side


## "inner"<->"outer" lookup backing LayerData.side_r auto-tagging -- same idiom as
## opposite_side_h. No "center" value on this axis (no meaningful inner/outer midpoint).
static func opposite_side_r(side: String) -> String:
	if side == "inner":
		return "outer"
	if side == "outer":
		return "inner"
	return side


## Whether `f`'s display name is auto-composed from its owning layer's name + its own side-tag
## suffix (see ui/layers_panel.gd's Layers-panel row display) -- true when EITHER
## `f.use_parent_name` or its owning layer's `LayerData.force_children_names` is set, AND `f`
## actually carries at least one non-empty side tag (an untagged shape has no suffix to compose,
## so it keeps its normal manual/fallback name even with the flag on).
static func shape_uses_parent_name(doc: AssetDocument, f: FaceData) -> bool:
	if f == null:
		return false
	if f.side == "" and f.side_v == "" and f.side_r == "":
		return false
	if f.use_parent_name:
		return true
	var layer := doc.layers.get_layer(f.layer)
	return layer != null and layer.force_children_names


## Seed id of a sibling shape (same owning layer `layer_id`, already using the parent-name pattern
## per shape_uses_parent_name) whose (side, side_v, side_r) exactly matches the CANDIDATE values
## given -- i.e. would compose to the identical full name once the candidate change is applied.
## Excludes `exclude_seed_id` (the shape being edited itself). Returns -1 if no conflict; an
## untagged candidate never conflicts (nothing composes from an empty suffix).
static func parent_name_conflict(doc: AssetDocument, layer_id: int, exclude_seed_id: int, side: String, side_v: String, side_r: String) -> int:
	if side == "" and side_v == "" and side_r == "":
		return -1
	for fid in doc.faces.ids_in_layer(layer_id):
		if fid == exclude_seed_id:
			continue
		var f := doc.faces.get_face(fid)
		if not shape_uses_parent_name(doc, f):
			continue
		if f.side == side and f.side_v == side_v and f.side_r == side_r:
			return fid
	return -1


## True if turning `layer_id`'s LayerData.force_children_names ON would put 2 or more of its own
## tagged shape children at the same (side, side_v, side_r) -- checked BEFORE the flag
## is actually set, since flipping it on makes every tagged child use the pattern simultaneously
## (see shape_uses_parent_name).
static func layer_force_children_names_conflicts(doc: AssetDocument, layer_id: int) -> bool:
	var seen: Dictionary = {}
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		if f.side == "" and f.side_v == "" and f.side_r == "":
			continue
		var key := "%s|%s|%s" % [f.side, f.side_v, f.side_r]
		if seen.has(key):
			return true
		seen[key] = true
	return false


## First unused name in the {base_name, base_name_2, base_name_3, ...} sequence -- the shared
## suffix algorithm behind full-path name uniqueness (see .claude/docs/NAME_UNIQUENESS.md). No
## zero-padding -- a padded "_002" is unnecessarily wide for what's almost always a single-digit
## count -- starting at `_2` (bare `base_name` is tried first and wins if free). Fills a gap rather
## than always appending past the highest existing suffix -- if `_2` is taken but `_3` is free, a
## second collision lands on `_3`, not `_4`.
static func unique_child_name(taken: PackedStringArray, base_name: String) -> String:
	if not taken.has(base_name):
		return base_name
	var n := 2
	while taken.has("%s_%d" % [base_name, n]):
		n += 1
	return "%s_%d" % [base_name, n]


## Full-path-uniqueness fix for a layer name: `candidate_name` if it collides with no OTHER
## sibling layer (same `parent_id` -- top-level layers share the `-1` scope) carrying the EXACT
## SAME `(side, side_v, side_r)` tag tuple, else a `unique_child_name`-suffixed variant. The tuple
## match matters -- see CLAUDE.md "Directional duplicate naming": a tagged pair like "eye"(left) /
## "eye"(right) is INTENTIONALLY left with identical text, distinguished only by the row's own side
## badge (`_draw_side_badge` in ui/layers_panel.gd, drawn for layer rows same as shape rows), the
## same badge-not-text idiom the "Parent-name pattern" standing decision uses for shapes. Only two
## siblings whose tags ALSO match (most commonly both untagged, `("","","")`) are a genuine,
## indistinguishable collision. Only non-empty sibling names participate -- an unnamed layer's own
## fallback ("Layer N", keyed by its globally unique id) is already unique by construction, never a
## real collision. An empty `candidate_name` is passed through unchanged (nothing to compare).
## `exclude_layer_id` omits the layer being renamed itself from its own sibling set.
static func dedupe_layer_sibling_name(doc: AssetDocument, parent_id: int, exclude_layer_id: int, candidate_name: String, side: String = "", side_v: String = "", side_r: String = "") -> String:
	if candidate_name == "":
		return candidate_name
	var siblings: Array[int] = doc.layers.children_of(parent_id) if parent_id != -1 else \
		doc.layers.order().filter(func(id: int) -> bool: return not doc.layers.is_sub_layer(id))
	var taken := PackedStringArray()
	for lid in siblings:
		if lid == exclude_layer_id:
			continue
		var l := doc.layers.get_layer(lid)
		if l != null and l.name != "" and l.side == side and l.side_v == side_v and l.side_r == side_r:
			taken.append(l.name)
	return unique_child_name(taken, candidate_name)


## Full-path-uniqueness fix for a shape name: `candidate_name` if it collides with no OTHER shape
## in the same layer, else a `unique_child_name`-suffixed variant. Compound parts (no row of their own), and any shape currently
## resolving through the parent-name pattern (`shape_uses_parent_name` -- ITS uniqueness is already
## governed by `parent_name_conflict`'s tag-tuple check, and siblings under that pattern are
## deliberately meant to share the same displayed text, see CLAUDE.md "Parent-name pattern") are
## excluded from the comparison set entirely. Only non-empty names participate, same reasoning as
## `dedupe_layer_sibling_name` -- an unnamed shape's "Shape N" fallback is a per-layer positional
## index, already unique among unnamed siblings by construction.
static func dedupe_shape_sibling_name(doc: AssetDocument, layer_id: int, exclude_seed_id: int, candidate_name: String) -> String:
	if candidate_name == "":
		return candidate_name
	var taken := PackedStringArray()
	for fid in doc.faces.ids_in_layer(layer_id):
		if fid == exclude_seed_id:
			continue
		var f := doc.faces.get_face(fid)
		if f == null or f.part_of != -1 or shape_uses_parent_name(doc, f):
			continue
		if f.name != "":
			taken.append(f.name)
	return unique_child_name(taken, candidate_name)


## Re-applies `dedupe_shape_sibling_name` for `seed_id` after its OWN `.layer` field just changed to
## `new_layer` -- a move can land a shape next to a sibling with the identical name that renaming it
## never anticipated (e.g. two shapes both named "Wing" ending up in the same layer via a Move-to-
## Layer/merge-down, not by either ever being renamed while colliding). No-op for a shape using the parent-name pattern (already excluded from shape-name
## comparison entirely, see `dedupe_shape_sibling_name`). Called after every place a shape's own
## `.layer` field changes as a result of a move: `move_shape_to_layer`, `move_selection_to_layer`,
## `merge_layer_down` (and by extension `create_group`, which is built on `move_shape_to_layer`).
static func _dedupe_shape_name_after_layer_change(doc: AssetDocument, seed_id: int, new_layer: int) -> void:
	var f := doc.faces.get_face(seed_id)
	if f == null or f.name == "" or shape_uses_parent_name(doc, f):
		return
	var fixed := dedupe_shape_sibling_name(doc, new_layer, seed_id, f.name)
	if fixed != f.name:
		set_shape_name(doc, seed_id, fixed)


## Maps `seed_id` (a `TopologyOps.shape_component`-shaped `comp`'s own face seed) to its duplicate
## inside `new_ids` -- the `{"vertices","edges","faces"}` Dictionary `ClipboardOps.paste_selection`
## returns. Relies on `comp`/`new_ids` sharing the same index order (paste_selection rebuilds each
## array in exactly the order `ClipboardOps._build_blob` read it from `comp`), so `seed_id`'s
## position in `comp`'s list is `new_ids`' list's position for its copy. Returns -1 if `seed_id`
## isn't found.
static func mapped_new_seed(seed_id: int, comp: Dictionary, new_ids: Dictionary) -> int:
	var src_ids: Array = comp.get("faces", [])
	var idx := src_ids.find(seed_id)
	if idx == -1:
		return -1
	var dst_ids: Array = new_ids.get("faces", [])
	if idx >= dst_ids.size():
		return -1
	return int(dst_ids[idx])


## Duplicates `layer_id` into a new layer directly above it: clones every vertex used by that
## layer's edges/faces (so the copy is fully independent, not sharing points with the original),
## then clones the edges/faces onto the new layer. Returns the new layer id, or -1 if `layer_id`
## doesn't exist. If `layer_id` is itself a sub-layer, the copy is a sub-layer of the same parent
## (never promoted to top-level) -- does NOT duplicate a top-level layer's own sub-layers, only its
## direct shapes, same as before. See "Directional duplicate naming" (CLAUDE.md): if the source
## layer has any explicit side tag set (horizontal `side`, vertical `side_v`, and/or radial
## `side_r`), the copy gets each axis's opposite tag and keeps the same name (the icon carries the
## distinction, no text swap); otherwise, if the name itself carries a lone left/right cue, the
## copy is named with the opposite term instead (legacy behavior for untagged layers, unchanged).
## The duplicated geometry is then flipped in place (`flip_shape`, about its own bounding-box
## center) on whichever axes actually swapped -- horizontally when `side` was left/right, and
## independently vertically when `side_v` was top/bottom (both can fire for a shape tagged on both
## axes, e.g. "top-left" duplicates into a diagonally-mirrored "bottom-right"); `side_r`
## (inner/outer) and "center" swap their tag but never flip -- no mirror axis makes sense for them.
static func duplicate_layer(doc: AssetDocument, layer_id: int) -> int:
	if not doc.layers.has(layer_id):
		return -1
	var src := doc.layers.get_layer(layer_id)
	var new_side := ""
	var new_side_v := ""
	var new_side_r := ""
	var new_name := src.name
	var flip_h := false
	var flip_v := false
	if src.side != "" or src.side_v != "" or src.side_r != "":
		new_side = opposite_side_h(src.side)
		new_side_v = opposite_side_v(src.side_v)
		new_side_r = opposite_side_r(src.side_r)
		flip_h = src.side == "left" or src.side == "right"
		flip_v = src.side_v == "top" or src.side_v == "bottom"
	else:
		var swapped_name := opposite_directional_name(src.name)
		new_name = swapped_name if swapped_name != "" else src.name + " copy"
		flip_h = swapped_name != ""
	# Fixes the "duplicate a plain (untagged) layer twice" collision -- e.g. "X copy" -> "X copy_2"
	# on a 2nd duplicate. A no-op for the tagged branch above in the common case, since the NEW
	# layer's own (opposite) tag tuple differs from any sibling sharing src's original tuple.
	new_name = dedupe_layer_sibling_name(doc, src.parent_id, -1, new_name, new_side, new_side_v, new_side_r)
	var new_id := doc.layers.add_sub_layer(src.parent_id, new_name) if src.parent_id != -1 \
		else doc.layers.add(new_name)
	doc.layers.reorder(new_id, doc.layers.index_of(layer_id) + 1)
	var nl := doc.layers.get_layer(new_id)
	nl.visible = src.visible
	nl.opacity = src.opacity
	nl.side = new_side
	nl.side_v = new_side_v
	nl.side_r = new_side_r
	nl.outline = src.outline.duplicate()
	var vmap: Dictionary[int, int] = {}
	var new_edge_ids: Array[int] = []
	var new_face_ids: Array[int] = []
	for eid in doc.edges.ids_in_layer(layer_id):
		var e := doc.edges.get_edge(eid)
		var na := _dup_vertex(doc, vmap, e.a)
		var nb := _dup_vertex(doc, vmap, e.b)
		var neid := doc.edges.add(na, nb, new_id)
		var ne := doc.edges.get_edge(neid)
		ne.curve = e.curve
		ne.cp1 = e.cp1
		ne.cp2 = e.cp2
		ne.extra_cp1 = e.extra_cp1.duplicate()
		ne.extra_cp2 = e.extra_cp2.duplicate()
		ne.name = e.name
		new_edge_ids.append(neid)
	var fmap: Dictionary[int, int] = {}
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		var new_loop := PackedInt32Array()
		for v in f.loop:
			new_loop.append(_dup_vertex(doc, vmap, int(v)))
		var nfid := doc.faces.add(new_loop, new_id, f.fill)
		if f.has_holes():
			var new_holes: Array[PackedInt32Array] = []
			for ring in f.holes:
				var new_ring := PackedInt32Array()
				for v in ring:
					new_ring.append(_dup_vertex(doc, vmap, int(v)))
				new_holes.append(new_ring)
			doc.faces.set_holes(nfid, new_holes)
		if f.gradient != null:
			doc.faces.set_gradient(nfid, f.gradient.clone())
		if f.outline_width > 0.0:
			doc.faces.set_outline(nfid, f.outline_width, f.outline_color, f.outline_align, f.outline_join)
		doc.faces.get_face(nfid).name = f.name
		doc.faces.get_face(nfid).side = f.side
		doc.faces.get_face(nfid).side_v = f.side_v
		doc.faces.get_face(nfid).side_r = f.side_r
		# A Layer Outline primary stays the copy's own outline -- the copy got the recipe above too, and
		# its parts' part_of is remapped below.
		doc.faces.get_face(nfid).layer_outline = f.layer_outline
		doc.faces.get_face(nfid).layer_outline_ring = f.layer_outline_ring
		doc.faces.get_face(nfid).layer_outline_excluded = f.layer_outline_excluded
		fmap[fid] = nfid
		new_face_ids.append(nfid)
	# A part's `part_of` must repoint at its own primary's copy, or the copy's parts would join the ORIGINAL shape.
	for fid in fmap:
		var f := doc.faces.get_face(int(fid))
		if f.part_of != -1 and fmap.has(f.part_of):
			doc.faces.get_face(int(fmap[fid])).part_of = int(fmap[f.part_of])
	if flip_h:
		flip_shape(doc, {"vertices": vmap.values(), "edges": new_edge_ids, "faces": new_face_ids}, FlipDir.HORIZONTAL)
	if flip_v:
		flip_shape(doc, {"vertices": vmap.values(), "edges": new_edge_ids, "faces": new_face_ids}, FlipDir.VERTICAL)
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
## Free, see `_snap_positions`), one new edge per target edge (curve fields cloned — same as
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
		return unique_child_name(existing, base_name)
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
	var winding := 1.0 if signed_area(pts) >= 0.0 else -1.0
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
	var moved_faces := doc.faces.ids_in_layer(layer_id)  # snapshot -- ids_in_layer(layer_id) reads empty once reassigned below
	for fid in moved_faces:
		doc.faces.set_layer(fid, target)
	for fid in moved_faces:
		_clear_layer_outline(doc, fid)
		_dedupe_shape_name_after_layer_change(doc, fid, target)
	doc.layers.remove(layer_id)
	return true


## Reassigns the selection's edges/faces to `target_layer`. Vertices are layer-agnostic and skipped.
## A selected face carries its own boundary edges along even when they aren't themselves selected
## (Face mode selects faces only) -- a face stranded on a different layer from its own outline is a
## broken state, not a lesser move: the art follows the FACE's layer while every pick/selection path
## used to answer per-primitive, so hiding that layer left an invisible shape that was still fully
## clickable through its left-behind edges (a real bug; `TopologyOps.edge_visible` now refuses those
## edges too, but the two halves belong together in the first place).
static func move_selection_to_layer(doc: AssetDocument, selection: SelectionModel, target_layer: int) -> void:
	if not doc.layers.has(target_layer):
		return
	for eid in selection.of_kind(SelectionModel.Kind.EDGE):
		doc.edges.set_layer(eid, target_layer)
	# A compound shape (.claude/docs/COMPOUND_SHAPES.md) moves as one -- a single selected outline
	# carries every sibling along, so no part is ever stranded on a different layer from its primary.
	var face_ids: Array[int] = []
	var seen: Dictionary[int, bool] = {}
	for sel_fid in selection.of_kind(SelectionModel.Kind.FACE):
		for member in compound_faces(doc, sel_fid):
			if not seen.has(member):
				seen[member] = true
				face_ids.append(member)
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f != null and f.layer != target_layer:
			_clear_layer_outline(doc, fid)
		doc.faces.set_layer(fid, target_layer)
		for eid in boundary_edge_ids(doc, fid):
			doc.edges.set_layer(eid, target_layer)
		_dedupe_shape_name_after_layer_change(doc, fid, target_layer)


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
	if not boundary_edge_ids(doc, face_id).has(edge_id):
		return false
	return faces_along_edge(doc, edge_id).size() <= 1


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
## same "cheap approximation" every other offset helper in this file (`_inset_loop`) accepts.
## QUAD's single control point is anchored to the chord midpoint, so
## it copies as-is regardless of either edge's stored a/b direction; CUBIC's two handles are each
## anchored to a specific endpoint (Inkscape-style), so they're swapped whenever the source and
## destination edges disagree on which way they're stored relative to the shared loop-walk
## direction. No-op if either edge is missing. Used by `split_face` (dst is the new half's own rewired boundary edge).
static func _copy_edge_curve(doc: AssetDocument, src_from: int, src_to: int,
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


## Every part face whose `part_of` points at `primary` -- a full face scan.
static func find_parts(doc: AssetDocument, primary: int) -> Array[int]:
	var out: Array[int] = []
	for fid in doc.faces.ids():
		if doc.faces.get_face(fid).part_of == primary:
			out.append(fid)
	return out


## Primary face id -> its part face ids, one linear pass -- `find_parts`' batched form for sweeps
## (the Layers panel, connected_component), same rule as a face-store sweep elsewhere (batched forms for the draw path).
static func parts_by_primary(doc: AssetDocument) -> Dictionary:
	var out: Dictionary = {}
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.part_of != -1:
			if not out.has(f.part_of):
				out[f.part_of] = []
			(out[f.part_of] as Array).append(fid)
	return out


## "" when `fid` is a plain shape a loop-rewriting join (Bridge, Grow) may take part in, else why not:
## not a Shape Component master/instance or in a Component layer tree, not a compound member, not on a
## locked layer. `parts` is the batched `parts_by_primary` map. `allow_compound` lifts the compound-member
## rule for an op that takes a compound's every outline together (Grow).
static func plain_shape_refusal(doc: AssetDocument, fid: int, parts: Dictionary, allow_compound: bool = false) -> String:
	var f := doc.faces.get_face(fid)
	if f == null:
		return "does not exist"
	if f.loop.size() < 3:
		return "has no area"
	if f.component_master or f.instance_of != -1 or ComponentOps.in_component_tree(doc, f.layer):
		return "is part of a Component"
	if not allow_compound and (f.part_of != -1 or parts.has(fid)):
		return "is part of a compound shape"
	if doc.layers.is_locked(f.layer):
		return "is on a locked layer"
	return ""


## Why an op that cannot keep a face's holes refuses it, or "" when it has none. Kept beside
## `plain_shape_refusal` rather than inside it: Make Hole's ENCLOSER may already be holed.
## .claude/docs/HOLES.md "Refusals".
static func holed_refusal(doc: AssetDocument, fid: int) -> String:
	var f := doc.faces.get_face(fid)
	if f != null and f.has_holes():
		return "has holes -- release them first"
	return ""


static func is_part_face(doc: AssetDocument, face_id: int) -> bool:
	var f := doc.faces.get_face(face_id)
	return f != null and f.part_of != -1


## The compound's primary for `face_id` -- its `part_of` when it is a part, else itself.
static func compound_primary(doc: AssetDocument, face_id: int) -> int:
	var f := doc.faces.get_face(face_id)
	if f != null and f.part_of != -1 and doc.faces.has(f.part_of):
		return f.part_of
	return face_id



## Every member of `face_id`'s compound, primary first -- just `[face_id]` for an ordinary face.
static func compound_faces(doc: AssetDocument, face_id: int) -> Array[int]:
	var primary := compound_primary(doc, face_id)
	var out: Array[int] = [primary]
	out.append_array(find_parts(doc, primary))
	return out


## Whether `face_id` belongs to a compound (is a part, or a primary that has parts).
static func is_compound_member(doc: AssetDocument, face_id: int) -> bool:
	var f := doc.faces.get_face(face_id)
	if f == null:
		return false
	return f.part_of != -1 or not find_parts(doc, face_id).is_empty()


## Makes `new_primary` (a part of `old_primary`) the compound's primary: every other part is
## re-pointed at it, and the row's identity -- name, side tags, `use_parent_name`, `layer_outline` (and
## its ring), `layer_outline_excluded` (the user's exclusion lives on the primary) -- moves across, so the
## Layers row reads the same. `old_primary` is left a plain standalone face.
static func promote_compound_primary(doc: AssetDocument, old_primary: int, new_primary: int) -> void:
	var o := doc.faces.get_face(old_primary)
	var n := doc.faces.get_face(new_primary)
	if o == null or n == null or n.part_of != old_primary:
		return
	for pid in find_parts(doc, old_primary):
		if pid != new_primary:
			doc.faces.get_face(pid).part_of = new_primary
	n.part_of = -1
	n.name = o.name
	n.side = o.side
	n.side_v = o.side_v
	n.side_r = o.side_r
	n.use_parent_name = o.use_parent_name
	n.layer_outline = o.layer_outline
	n.layer_outline_ring = o.layer_outline_ring
	n.layer_outline_excluded = o.layer_outline_excluded
	o.name = ""
	o.side = ""
	o.side_v = ""
	o.side_r = ""
	o.use_parent_name = false
	o.layer_outline = false
	o.layer_outline_ring = 0
	o.layer_outline_excluded = false


## Deletes every face in `fids` (each through `delete_shape`, so its unshared edges
## ride along) WITHOUT taking the rest of its compound with it -- the per-outline delete Subtract and
## Hull need, since `delete_shape` on a primary removes every part. A doomed primary with a surviving
## member first hands the compound to the largest survivor (`promote_compound_primary`); with none,
## the cascade takes only doomed faces anyway.
static func delete_parts(doc: AssetDocument, fids: Array[int]) -> void:
	var doomed: Dictionary[int, bool] = {}
	for fid in fids:
		doomed[fid] = true
	var parts := parts_by_primary(doc)
	for fid in fids:
		if not parts.has(fid):
			continue
		var best := -1
		var best_area := -1.0
		for pid: int in (parts[fid] as Array):
			if doomed.has(pid) or not doc.faces.has(pid):
				continue
			var a := absf(signed_area(_loop_positions(doc, doc.faces.get_face(pid).loop)))
			if a > best_area:
				best_area = a
				best = pid
		if best != -1:
			promote_compound_primary(doc, fid, best)
	for fid in fids:
		delete_shape(doc, fid)


## `primary`'s compound split into one shape per CONNECTED group of its outlines -- a shape is one
## connected piece (.claude/docs/COMPOUND_SHAPES.md "What it is"). Two outlines are connected when they
## share a vertex or a vertex POSITION (a compound's pieces meet by position along their cut lines,
## each with its own vertices). The group holding `primary` stays its compound; every other group
## becomes its own shape: its largest outline the primary, named after `primary` (made unique in the
## layer, `dedupe_shape_sibling_name`), the `layer_outline` flag carried over, no side tags (a copy of
## them would collide under the parent-name pattern -- `split_face`'s rule). Returns every resulting
## primary, `primary` first; a connected compound or a lone face comes back as `[primary]`.
## ShapeSubtract.apply runs this on every compound a cut touched: a cut can leave a compound in islands.
static func split_disconnected_compound(doc: AssetDocument, primary: int) -> Array[int]:
	var out: Array[int] = [primary]
	var members := compound_faces(doc, primary)
	if members.size() < 2:
		return out
	var root: Array[int] = []
	for i in members.size():
		root.append(i)
	var owner: Dictionary = {}  # Vector2 -> member index
	for i in members.size():
		for ring in doc.faces.get_face(members[i]).rings():
			for v in ring:
				var p := doc.vertices.get_pos(int(v))
				if owner.has(p):
					_uf_union(root, i, int(owner[p]))
				else:
					owner[p] = i
	var groups: Dictionary[int, Array] = {}
	for i in members.size():
		var r := _uf_find(root, i)
		if not groups.has(r):
			groups[r] = []
		(groups[r] as Array).append(members[i])
	if groups.size() < 2:
		return out
	var pf := doc.faces.get_face(primary)
	var keep := _uf_find(root, 0)  # members[0] is `primary` (compound_faces lists it first)
	for r in groups:
		if r == keep:
			continue
		var group: Array = groups[r]
		var best := int(group[0])
		var best_area := -1.0
		for fid: int in group:
			var a := absf(signed_area(_loop_positions(doc, doc.faces.get_face(fid).loop)))
			if a > best_area:
				best_area = a
				best = fid
		for fid: int in group:
			doc.faces.get_face(fid).part_of = -1 if fid == best else best
		var nf := doc.faces.get_face(best)
		nf.layer_outline = pf.layer_outline
		nf.layer_outline_ring = pf.layer_outline_ring
		nf.layer_outline_excluded = pf.layer_outline_excluded
		nf.name = dedupe_shape_sibling_name(doc, nf.layer, best, pf.name) if not pf.name.is_empty() else ""
		out.append(best)
	return out


static func _uf_find(root: Array[int], i: int) -> int:
	while root[i] != i:
		root[i] = root[root[i]]
		i = root[i]
	return i


static func _uf_union(root: Array[int], a: int, b: int) -> void:
	root[_uf_find(root, a)] = _uf_find(root, b)


static func _loop_positions(doc: AssetDocument, loop: PackedInt32Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for v in loop:
		out.append(doc.vertices.get_pos(int(v)))
	return out




## Whole-document counts for the status bar (see StatusBar.set_model_counts): top-level layers,
## sub-layers, and real shapes. Compound parts (FaceData.part_of) are
## EXCLUDED from "shapes" -- the same rule `layer_shapes` applies per layer, since a part is not its
## own top-level Layers-panel row, and a count that included them would disagree with the panel
## right next to it. One pass over each store -- never `layer_shapes` per layer, which calls
## `boundary_edge_ids` per shape (see CLAUDE.md, "The per-frame draw path must stay linear").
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
		var area := absf(signed_area(poly))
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
static func _mirror_offset(v: Vector2, axis_vertical: bool) -> Vector2:
	return Vector2(-v.x, v.y) if axis_vertical else Vector2(v.x, -v.y)


## Reflects an ABSOLUTE world position `p` about the line `axis2` (a doubled coordinate -- see
## `flip_shape`'s own `axis2 := min+max` -- not a true single-coordinate axis, so the reflection is
## `axis2 - p.<axis>`, not `-p.<axis>` the way `_mirror_offset` treats a vertex-relative offset).
static func _mirror_point(p: Vector2, axis2: float, axis_vertical: bool) -> Vector2:
	return Vector2(axis2 - p.x, p.y) if axis_vertical else Vector2(p.x, axis2 - p.y)


## Shoelace signed area of a polygon (screen Y-down: clockwise loops are positive). Public --
## GridFilter measures a face's occupied area against this, the same reason SvgFlatten.signed_area
## was promoted for SvgFilter (see its own doc comment).
static func signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return s * 0.5


## Returns the connected "shape" containing the seed: all vertices reachable via shared edges and
## face loops, plus the edges/faces fully inside that vertex set. Used by Shape mode.
##
## A compound shape's outlines share no vertex (.claude/docs/COMPOUND_SHAPES.md), so the flood also
## jumps along `part_of` links: any face it reaches pulls in every sibling of its compound. That one
## rule is what makes every Shape-mode path (click, hover, box select, align, Duplicate & Scale,
## Mirror, the panel's edit focus) treat a compound as one shape with no per-caller code.
##
## O(component), not O(document): a breadth-first walk over the stores' own vertex indexes
## (`EdgeStore`/`FaceStore.using_vertex`). It used to re-scan every edge and every face loop until a
## pass changed nothing -- ~3 ms per call on a 139-shape asset, and it runs once per shape on a
## Shift+click (align candidates), a box select and a Layers-panel multi-select, which made those
## scale with shapes x document size. Every edge or face touching a reached vertex is flooded whole,
## so the component's edges/faces are exactly the ones touching its vertices. Edges and faces come
## back in ascending id order (the stores' insertion order, which the old full scans returned).
static func connected_component(doc: AssetDocument, seed_kind: int, seed_id: int) -> Dictionary:
	return connected_component_using(doc, seed_kind, seed_id, parts_by_primary(doc))


## `connected_component` with the compound map (`parts_by_primary`) supplied by the caller -- for a
## caller flooding many shapes in one go, so the one whole-store sweep that map costs is paid once.
static func connected_component_using(doc: AssetDocument, seed_kind: int, seed_id: int, parts: Dictionary) -> Dictionary:
	var vset: Dictionary[int, bool] = {}
	var queue: Array[int] = []
	if seed_kind == SelectionModel.Kind.VERTEX:
		queue.append(seed_id)
	elif seed_kind == SelectionModel.Kind.EDGE:
		var e := doc.edges.get_edge(seed_id)
		if e != null:
			queue.append(e.a)
			queue.append(e.b)
	elif seed_kind == SelectionModel.Kind.FACE:
		var f := doc.faces.get_face(seed_id)
		if f != null:
			for ring in f.rings():
				for v in ring:
					queue.append(int(v))
	for v in queue:
		vset[v] = true
	var eset: Dictionary[int, bool] = {}
	var fset: Dictionary[int, bool] = {}
	var head := 0
	while head < queue.size():
		var v := queue[head]
		head += 1
		for eid in doc.edges.using_vertex(v):
			if eset.has(eid):
				continue
			eset[eid] = true
			var e := doc.edges.get_edge(eid)
			if not vset.has(e.a):
				vset[e.a] = true
				queue.append(e.a)
			if not vset.has(e.b):
				vset[e.b] = true
				queue.append(e.b)
		for fid in doc.faces.using_vertex(v):
			if fset.has(fid):
				continue
			var f := doc.faces.get_face(fid)
			# A reached face pulls in its whole compound: the primary and every part.
			var primary := f.part_of if f.part_of != -1 else fid
			var siblings: Array = [primary]
			siblings.append_array(parts.get(primary, []) as Array)
			if not siblings.has(fid):
				siblings.append(fid)
			for sid in siblings:
				var sf := doc.faces.get_face(int(sid))
				if sf == null or fset.has(int(sid)):
					continue
				fset[int(sid)] = true
				for ring in sf.rings():
					for sv in ring:
						var w := int(sv)
						if not vset.has(w):
							vset[w] = true
							queue.append(w)
	var verts: Array[int] = []
	for v in vset:
		verts.append(v)
	var edges: Array[int] = []
	for eid in eset:
		edges.append(eid)
	edges.sort()
	var faces: Array[int] = []
	for fid in fset:
		if not doc.faces.get_face(fid).loop.is_empty():
			faces.append(fid)
	faces.sort()
	return {"vertices": verts, "edges": edges, "faces": faces}


## Unions `connected_component` reachable from every currently selected vertex/edge/face into one
## combined target -- so a selection spanning several shapes (or, in Face mode, a bare face id with
## no vertices/edges of its own yet selected) resolves to all of their geometry together. Empty
## Dictionary if nothing is selected. Shared by Duplicate & Scale and the Mirror Shape buttons.
static func selection_target(doc: AssetDocument, selection: SelectionModel) -> Dictionary:
	var vset: Dictionary[int, bool] = {}
	var eset: Dictionary[int, bool] = {}
	var fset: Dictionary[int, bool] = {}
	var parts := parts_by_primary(doc)
	for kind in [SelectionModel.Kind.VERTEX, SelectionModel.Kind.EDGE, SelectionModel.Kind.FACE]:
		for id in selection.of_kind(kind):
			# Already reached by an earlier flood: same component, nothing new to add.
			var covered: Dictionary[int, bool] = vset if kind == SelectionModel.Kind.VERTEX else (eset if kind == SelectionModel.Kind.EDGE else fset)
			if covered.has(id):
				continue
			var comp := connected_component_using(doc, kind, id, parts)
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
## Skips any pair with no matching edge (a malformed/partial loop) rather than failing.
static func boundary_edge_ids(doc: AssetDocument, face_id: int) -> Array[int]:
	var f := doc.faces.get_face(face_id)
	var out: Array[int] = []
	if f == null:
		return out
	for loop in f.rings():
		var n := loop.size()
		for i in n:
			var eid := doc.edges.find_between(int(loop[i]), int(loop[(i + 1) % n]))
			if eid != -1:
				out.append(eid)
	return out


## `boundary_edge_ids`' open-chain twin, for a Line (.claude/docs/LINES.md) -- walks `chain.size() -
## 1` consecutive pairs, no wraparound (a Line is never closed).
static func line_edge_ids(doc: AssetDocument, line_id: int) -> Array[int]:
	var l := doc.lines.get_line(line_id)
	var out: Array[int] = []
	if l == null:
		return out
	var chain := l.chain
	for i in chain.size() - 1:
		var eid := doc.edges.find_between(int(chain[i]), int(chain[i + 1]))
		if eid != -1:
			out.append(eid)
	return out


## True if some other still-existing face's boundary also uses `eid` -- two adjacent faces can
## share the literal same edge id (`boundary_edge_ids` dedups via `find_between`), so deleting one
## shape must not also strand the other's boundary. Used by `delete_shape` to decide whether a
## candidate boundary edge is actually safe to remove.
static func _edge_owned_by_any_face(doc: AssetDocument, eid: int) -> bool:
	# Only a face using `e.a` can have `eid` in its boundary, so this is O(faces at one vertex) rather
	# than `face_owning_edge`'s whole-store scan.
	var e := doc.edges.get_edge(eid)
	if e == null:
		return false
	for fid in doc.faces.using_vertex(e.a):
		if boundary_edge_ids(doc, fid).has(eid):
			return true
	return false


## The first face whose boundary loop uses `eid`, or -1 if none does (an orphan edge -- shouldn't
## happen for app-authored geometry, since every edge is always part of some face's loop by
## construction, but tolerated defensively). Used by EditTool to resolve a bare edge id (e.g. a
## curve handle's own edge) to its owning shape's whole boundary.
static func face_owning_edge(doc: AssetDocument, eid: int) -> int:
	for fid in doc.faces.ids():
		if boundary_edge_ids(doc, fid).has(eid):
			return fid
	return -1


## Every face whose boundary loop runs along `eid` (both endpoints adjacent in the loop, either
## winding). The O(result) counterpart of `face_owning_edge`, which scans the WHOLE face store and
## re-derives each loop's edge ids -- unusable from the hover/draw paths (see CLAUDE.md "The
## per-frame draw path must stay linear"). Candidates come from `FaceStore.using_vertex`, itself
## index-backed, so this only ever looks at the handful of faces that touch one endpoint.
static func faces_along_edge(doc: AssetDocument, eid: int) -> Array[int]:
	var out: Array[int] = []
	var e := doc.edges.get_edge(eid)
	if e == null:
		return out
	for fid in doc.faces.using_vertex(e.a):
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		var found := false
		for loop in f.rings():
			var n := loop.size()
			for i in n:
				if int(loop[i]) != e.a:
					continue
				if int(loop[(i + 1) % n]) == e.b or int(loop[(i + n - 1) % n]) == e.b:
					found = true
					break
			if found:
				out.append(fid)
				break
	return out


## The three "is this actually on screen" predicates every pick/selection path shares. Visibility is
## NOT the same question as lock, and these deliberately answer only the former -- Picker layers its
## own lock checks on top.
##
## `edge_visible` is the subtle one: an edge that bounds faces has no independent presence of its
## own (an edge draws no outline -- see AssetDocument's own note), so it is visible only while at
## least one face it bounds is. Without that, a shape whose face sits on a hidden layer while its
## boundary edges were left behind on a visible one (Face-mode "Move to Layer" used to move only the
## faces) stayed fully hoverable/clickable/box-selectable even though nothing of it was drawn --
## the real bug this predicate exists for. An edge bounding no face at all answers for itself.
static func face_visible(doc: AssetDocument, fid: int) -> bool:
	var f := doc.faces.get_face(fid)
	return f != null and not f.hidden and doc.layers.is_visible(f.layer)


static func edge_visible(doc: AssetDocument, eid: int) -> bool:
	var e := doc.edges.get_edge(eid)
	if e == null or e.hidden or not doc.layers.is_visible(e.layer):
		return false
	var owners := faces_along_edge(doc, eid)
	if owners.is_empty():
		# A Line's chain edges bound no face either (.claude/docs/LINES.md) -- if this edge belongs
		# to one, its visibility answers from the LINE's own hidden flag/layer, the same "an edge
		# with no face of its own has no presence of its own, so it defers to its actual owner"
		# reasoning this function already applies to a face-bounded edge below. Without this, a
		# hidden Line's chain edges would stay fully hoverable/clickable/box-selectable while
		# drawing nothing -- the exact 2026-09-13 bug this function's own standing decision records,
		# one store over. A genuinely ownerless/orphan edge (line_owning_edge == -1) still always
		# counts, unchanged.
		var lid := line_owning_edge(doc, eid)
		if lid != -1:
			var l := doc.lines.get_line(lid)
			return l != null and not l.hidden and doc.layers.is_visible(l.layer)
		return true
	for fid in owners:
		if face_visible(doc, fid):
			return true
	return false


## The Line whose chain contains edge `eid`, or -1 -- O(result) via LineStore.using_vertex (a chain
## vertex almost always belongs to exactly one line, so the inner scan is short), never a full-
## document scan. Used only by edge_visible's "no owning face" branch above.
static func line_owning_edge(doc: AssetDocument, eid: int) -> int:
	var e := doc.edges.get_edge(eid)
	if e == null:
		return -1
	for lid in doc.lines.using_vertex(e.a):
		var l := doc.lines.get_line(lid)
		if l == null:
			continue
		var chain := l.chain
		for i in chain.size() - 1:
			if (int(chain[i]) == e.a and int(chain[i + 1]) == e.b) or (int(chain[i]) == e.b and int(chain[i + 1]) == e.a):
				return lid
	return -1


## A vertex has no layer of its own: visible when any owning edge/face is, or when it has no owner
## at all (an orphan vertex is always shown). Owning FACES are checked first -- that's the cheap,
## usually-decisive half, and it keeps `edge_visible`'s own face lookup off the common path.
static func vertex_visible(doc: AssetDocument, vid: int) -> bool:
	var has_owner := false
	for fid in doc.faces.using_vertex(vid):
		has_owner = true
		if face_visible(doc, fid):
			return true
	for eid in doc.edges.using_vertex(vid):
		has_owner = true
		if edge_visible(doc, eid):
			return true
	return not has_owner


## The Layers-panel-row "shape" for face `seed_id" -- the face plus its own boundary edges. Every
## shape row is a face now (standalone/faceless edges no longer exist -- Add-Line always creates real faces); kept as its own function/dict shape for callers built around it
## (delete/duplicate/move-to-layer). A compound PRIMARY brings every one of its parts along (see
## .claude/docs/COMPOUND_SHAPES.md) -- the row IS the whole compound; a part seed stays just itself,
## so one outline can still be deleted/moved on its own. Primary first in "faces".
static func shape_component(doc: AssetDocument, seed_id: int) -> Dictionary:
	var f := doc.faces.get_face(seed_id)
	if f == null:
		return {"vertices": [], "edges": [], "faces": []}
	var members: Array[int] = [seed_id]
	if f.part_of == -1:
		members.append_array(find_parts(doc, seed_id))
	var verts: Array[int] = []
	var edges: Array[int] = []
	for fid in members:
		for ring in doc.faces.get_face(fid).rings():
			for v in ring:
				verts.append(int(v))
		edges.append_array(boundary_edge_ids(doc, fid))
	return {"vertices": verts, "edges": edges, "faces": members}


## Deletes the Layers-panel-row shape at `seed_id` (see shape_component): the face itself, its own
## plus the boundary edges of ALL of those faces
## EXCEPT one still claimed by another still-existing face's boundary (`_edge_owned_by_any_face`,
## checked AFTER this shape's own faces are already removed, so it only sees still-existing
## neighbors). Returns the ids actually
## removed ({"vertices","edges","faces"}; vertices via delete_edge/delete_face's own orphan-pruning,
## not deleted directly here) so a caller can reconcile selection state. Empty dict if seed_id
## doesn't resolve to anything.
static func delete_shape(doc: AssetDocument, seed_id: int) -> Dictionary:
	var comp := shape_component(doc, seed_id)
	var face_ids: Array = comp["faces"]
	var candidate_edges: Array = (comp["edges"] as Array).duplicate()
	var all_vertices: Array = (comp["vertices"] as Array).duplicate()
	if face_ids.is_empty() and candidate_edges.is_empty():
		return {"vertices": [], "edges": [], "faces": []}
	for fid in face_ids:
		delete_face(doc, int(fid))
	var deleted_edges: Array[int] = []
	var seen: Dictionary[int, bool] = {}
	for eid in candidate_edges:
		if seen.has(int(eid)) or _edge_owned_by_any_face(doc, int(eid)):
			continue
		seen[int(eid)] = true
		delete_edge(doc, int(eid))
		deleted_edges.append(int(eid))
	return {"vertices": all_vertices, "edges": deleted_edges, "faces": face_ids}


## Which layer/sub-layer directly owns a picked vertex/edge/face -- -1 for VERTEX (vertices are
## shared/layer-agnostic, see Picker's own note) or an unknown id.
static func layer_of(doc: AssetDocument, kind: int, id: int) -> int:
	if kind == SelectionModel.Kind.EDGE:
		var e := doc.edges.get_edge(id)
		return e.layer if e != null else -1
	if kind == SelectionModel.Kind.FACE:
		var f := doc.faces.get_face(id)
		return f.layer if f != null else -1
	return -1


## Every vertex/edge/face directly on `layer_id` (top-level or sub-layer, ids_in_layer already
## treats both the same) -- same {"vertices","edges","faces"} shape as connected_component, but
## membership-based instead of a shared-vertex flood. Used by Layer mode.
static func layer_component(doc: AssetDocument, layer_id: int) -> Dictionary:
	var edges := doc.edges.ids_in_layer(layer_id)
	var faces := doc.faces.ids_in_layer(layer_id)
	var vset: Dictionary[int, bool] = {}
	for eid in edges:
		var e := doc.edges.get_edge(eid)
		vset[e.a] = true
		vset[e.b] = true
	for fid in faces:
		var f := doc.faces.get_face(fid)
		for ring in f.rings():
			for v in ring:
				vset[int(v)] = true
	var vertices: Array[int] = []
	for v in vset:
		vertices.append(int(v))
	return {"vertices": vertices, "edges": edges, "faces": faces}


## One entry per face-shape in `layer_id` (paint order via `ids_in_layer`), each its own boundary
## edges: {"seed_id": int, "edge_ids": Array[int]}. `seed_id` feeds straight into
## `connected_component` to reproduce Shape mode's click-select exactly. Backs the Layers panel's
## expandable shape rows. A "Group" is a sub-layer (see LayerStore.add_sub_layer, CLAUDE.md
## "Groups are sub-layers") -- its
## members are just this same function's result called recursively for that sub-layer's own id,
## nothing special here.
##
## A compound's parts (`part_of`, .claude/docs/COMPOUND_SHAPES.md) are excluded too -- the primary's
## ONE row stands for the whole compound: its entry carries "member_ids" (primary first, then every
## part) and "edge_ids" as the union of every member's boundary edges, so a row-highlight check
## (LayersPanel._shape_selected) lights up whichever outline is selected on the canvas.
static func layer_shapes(doc: AssetDocument, layer_id: int) -> Array[Dictionary]:
	return layer_shapes_using(doc, layer_id, parts_by_primary(doc))


## `layer_shapes` with the compound map (`parts_by_primary`) supplied -- for a sweep over every layer
## (the Layers panel's refresh), which would otherwise rebuild that whole-store map once per layer.
static func layer_shapes_using(doc: AssetDocument, layer_id: int, parts: Dictionary) -> Array[Dictionary]:
	var shapes: Array[Dictionary] = []
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		if f.part_of != -1:
			continue
		var members: Array[int] = [fid]
		var edge_ids := boundary_edge_ids(doc, fid)
		for pid in (parts.get(fid, []) as Array):
			members.append(int(pid))
			edge_ids.append_array(boundary_edge_ids(doc, int(pid)))
		shapes.append({"seed_id": fid, "edge_ids": edge_ids, "member_ids": members})
	return shapes


## Deletes Line `line_id`: the LineData entry, plus each chain edge and any vertex left with no
## other owner (ordinary edge/face) afterward -- `delete_edge`'s own per-edge cascade, reused
## verbatim so a vertex shared with another shape/line survives exactly like `delete_shape`'s own
## boundary-edge deletion does. No shape_component-style flood needed: a Line has no
## Component to cascade into.
static func delete_line(doc: AssetDocument, line_id: int) -> void:
	if doc.lines.get_line(line_id) == null:
		return
	var edge_ids := line_edge_ids(doc, line_id)
	doc.lines.remove(line_id)
	for eid in edge_ids:
		delete_edge(doc, eid)


## `layer_component` of `layer_id` unioned with that of each of its direct sub-layers -- picking a
## layer implies the groups nested in it, the same cascade visibility/locking already use
## (LayerStore.is_visible/is_locked); one level deep is all there is, see LayerData.parent_id. Same
## {"vertices","edges","faces"} shape, deduped. Backs a Layers-panel layer row: its vertices are the
## row's edit focus, and PanelSelection.resolve mirrors the mode's slice of it into the selection.
static func layer_tree_component(doc: AssetDocument, layer_id: int) -> Dictionary:
	var vset: Dictionary[int, bool] = {}
	var eset: Dictionary[int, bool] = {}
	var fset: Dictionary[int, bool] = {}
	var layer_ids: Array[int] = [layer_id]
	layer_ids.append_array(doc.layers.children_of(layer_id))
	for lid in layer_ids:
		var comp := layer_component(doc, lid)
		for v in comp["vertices"]:
			vset[int(v)] = true
		for e in comp["edges"]:
			eset[int(e)] = true
		for f in comp["faces"]:
			fset[int(f)] = true
	var vertices: Array[int] = []
	vertices.assign(vset.keys())
	var edges: Array[int] = []
	edges.assign(eset.keys())
	var faces: Array[int] = []
	faces.assign(fset.keys())
	return {"vertices": vertices, "edges": edges, "faces": faces}


## Every face on `layer_id` unioned with every face on each of its direct sub-layers, paint order --
## `layer_tree_component`'s faces in paint order, same one-level cascade rule visibility/locking already use
## (LayerStore.is_visible/is_locked). INCLUDES Instance faces; a caller that needs them
## filtered does its own filtering (ShapeSubtract._is_target, hull_candidate_faces). Distinct from `layer_shapes`
## (a Layers-panel ROW enumerator: excludes parts, carries boundary edges) and from
## `layer_component` (one layer only, no sub-layer fold).
static func layer_faces(doc: AssetDocument, layer_id: int) -> Array[int]:
	var out: Array[int] = []
	var layer_ids: Array[int] = [layer_id]
	layer_ids.append_array(doc.layers.children_of(layer_id))
	for lid in layer_ids:
		for fid in doc.faces.ids_in_layer(lid):
			out.append(fid)
	return out


## Sets a Layers-panel shape row's hidden flag -- an editor-only draw/pick toggle (CanvasView +
## Picker skip a hidden face/edge; export/atlas bake are untouched, unlike hidden layers). Cascades
## to the face and its own boundary edges together (so a fill never goes invisible while its
## outline stays, or vice versa).
static func set_shape_hidden(doc: AssetDocument, seed_id: int, hidden: bool) -> void:
	doc.faces.set_hidden(seed_id, hidden)
	for eid in boundary_edge_ids(doc, seed_id):
		doc.edges.set_hidden(eid, hidden)
	# A compound primary's row hides the WHOLE shape -- each part, via the
	# same function (a part has part_of set, so this never recurses further).
	var f := doc.faces.get_face(seed_id)
	if f != null and f.part_of == -1:
		for pid in find_parts(doc, seed_id):
			set_shape_hidden(doc, pid, hidden)


## Renames a Layers-panel shape row -- stored on the seed face.
static func set_shape_name(doc: AssetDocument, seed_id: int, new_name: String) -> void:
	doc.faces.set_name(seed_id, new_name)


## Moves a Layers-panel shape row (see shape_component) to a different layer -- the drag-a-shape-row-
## onto-a-different-layer-row counterpart to move_selection_to_layer, scoped to one shape unit instead
## of the raw canvas selection; also how create_group reassigns members onto a "Group"
## sub-layer (see CLAUDE.md "Groups are sub-layers").
## No-op (false) if seed_id doesn't resolve to a shape or it's already on target_layer.
static func move_shape_to_layer(doc: AssetDocument, seed_id: int, target_layer: int) -> bool:
	var f := doc.faces.get_face(seed_id)
	if f == null or f.layer == target_layer:
		return false
	var comp := shape_component(doc, seed_id)
	for fid in comp["faces"]:
		doc.faces.set_layer(int(fid), target_layer)
	for eid in comp["edges"]:
		doc.edges.set_layer(int(eid), target_layer)
	for fid in comp["faces"]:
		_clear_layer_outline(doc, int(fid))
		_dedupe_shape_name_after_layer_change(doc, int(fid), target_layer)
	return true


## A Layer Outline primary that lands on a DIFFERENT layer no longer outlines anything there, so it
## becomes a plain shape -- otherwise the target layer's "Update Outline" would silently delete it.
## Callers invoke this only for a face whose layer actually changed. See .claude/docs/LAYER_OUTLINES.md.
static func _clear_layer_outline(doc: AssetDocument, fid: int) -> void:
	var f := doc.faces.get_face(fid)
	if f != null:
		f.layer_outline = false
		f.layer_outline_ring = 0


## `move_shape_to_layer`'s Line twin -- cascades to the chain edges too, so a Line's own `layer`
## field and its chain edges' `layer` never drift apart (Picker.nearest_line/nearest_edge and
## edge_visible's own layer check all read whichever one THEY look at, so a mismatch would show/hide
## a moved Line inconsistently between its band and its skeleton). See .claude/docs/LINES.md.
static func move_line_to_layer(doc: AssetDocument, line_id: int, target_layer: int) -> bool:
	var l := doc.lines.get_line(line_id)
	if l == null or l.layer == target_layer:
		return false
	doc.lines.set_layer(line_id, target_layer)
	for eid in line_edge_ids(doc, line_id):
		doc.edges.set_layer(eid, target_layer)
	return true


## Reparents `layer_id` under `new_parent_id` (-1 = to root, un-nesting a sub-layer) -- the
## Layers-panel "Move" right-click action, scoped to a whole layer instead of one shape (see
## move_shape_to_layer above). Delegates straight to LayerStore.set_parent, whose own doc comment has
## the full refusal list. Re-dedupes the moved layer's own name against its NEW sibling set afterward
## (the top-level layers, for root) -- same reasoning as `_dedupe_shape_name_after_layer_change`, one
## level up (see .claude/docs/NAME_UNIQUENESS.md).
static func move_layer_to_parent(doc: AssetDocument, layer_id: int, new_parent_id: int) -> bool:
	if not doc.layers.set_parent(layer_id, new_parent_id):
		return false
	var l := doc.layers.get_layer(layer_id)
	var fixed := dedupe_layer_sibling_name(doc, new_parent_id, layer_id, l.name, l.side, l.side_v, l.side_r)
	if fixed != l.name:
		doc.layers.rename(layer_id, fixed)
	return true


## Groups `member_ids` (>=2 face ids, per layer_shapes) into one new sub-layer of `layer_id`. A
## "Group" is just a sub-layer whose shapes happen to be the selected members (see CLAUDE.md
## "Groups are sub-layers") -- it inherits opacity/color-tag/delete/rename/reorder/merge-down for
## free, since those already exist for any layer. Refuses (-1, no-op) if fewer than 2 members, a
## member doesn't exist or lives on a different layer, or `layer_id` is already itself a sub-layer
## (one level of nesting only, same cap `add_sub_layer` already enforces). Returns the new
## sub-layer id.
static func create_group(doc: AssetDocument, layer_id: int, member_ids: Array[int], name: String) -> int:
	if member_ids.size() < 2:
		return -1
	for fid in member_ids:
		var f := doc.faces.get_face(fid)
		if f == null or f.layer != layer_id:
			return -1
	var sub_id := doc.layers.add_sub_layer(layer_id, name)
	if sub_id == -1:
		return -1
	for fid in member_ids:
		move_shape_to_layer(doc, fid, sub_id)
	return sub_id


## Drag-and-drop reorder of a Layers panel shape row, dropped before (behind, in paint order) or
## after (in front of) `target_seed_id` within `layer_id`. Moves the row's whole UNIT -- every
## member face of a compound shape (.claude/docs/COMPOUND_SHAPES.md), internal order preserved -- so it lands directly behind the target unit's
## backmost face or directly in front of its frontmost one.
##
## An explicit splice, not the old one-notch-at-a-time bring_selection_forward/send_selection_backward
## stepping: those swap with the next same-layer FACE, and the faces between two rows are not rows --
## a compound's parts -- so a step count taken from row indices landed the shape
## short (or inside another compound's block) as soon as any of those existed.
static func reorder_shape(doc: AssetDocument, layer_id: int, seed_id: int, target_seed_id: int, before: bool) -> void:
	if seed_id == target_seed_id:
		return
	var has_seed := false
	var has_target := false
	for shape in layer_shapes(doc, layer_id):
		var sid := int(shape["seed_id"])
		has_seed = has_seed or sid == seed_id
		has_target = has_target or sid == target_seed_id
	if not has_seed or not has_target:
		return
	var seed_unit := _unit_face_set(doc, seed_id)
	var target_unit := _unit_face_set(doc, target_seed_id)
	var moving: Array[int] = []  # the dragged unit, back to front
	var rest: Array[int] = []  # every other face of the layer, back to front
	for fid in doc.faces.ids_in_layer(layer_id):
		if seed_unit.has(fid):
			moving.append(fid)
		else:
			rest.append(fid)
	# The face the unit lands directly behind; -1 = the very front of the layer.
	var anchor := -1
	if before:
		for fid in rest:
			if target_unit.has(fid):
				anchor = fid
				break
	else:
		var last := -1
		for i in rest.size():
			if target_unit.has(rest[i]):
				last = i
		if last != -1 and last + 1 < rest.size():
			anchor = rest[last + 1]
	for fid in moving:  # back to front, so each lands in front of the one before it
		if anchor == -1:
			doc.faces.bring_to_front(fid)
		else:
			doc.faces.place_behind(fid, anchor)


static func _unit_face_set(doc: AssetDocument, seed_id: int) -> Dictionary[int, bool]:
	var out: Dictionary[int, bool] = {}
	for fid in shape_component(doc, seed_id)["faces"]:
		out[int(fid)] = true
	return out


## Z-order ops on a selection (faces + edges) -- a face's boundary edges move with it, so a
## "shape" (face + its boundary outlines, per the standing shape definition) stays visually intact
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


## Z-order ops on a whole LAYER, the Layer-mode counterpart to the bring/send_selection_* family
## above (which reorders faces/edges WITHIN their layer and so does nothing visible when a whole
## layer is selected -- everything in it moves together). Backs the Layer-mode canvas right-click
## menu; the Layers panel's own drag-reorder goes through the same LayerStore.reorder, which is
## already family-aware, so a top-level layer carries its sub-layer block along and a sub-layer
## stays inside its parent's block for free. Each returns whether the order actually changed (false
## when the layer is unknown or already at that end), so a caller can skip a pointless undo step.
##
## `reorder` erases before it inserts, so "one step" is index_of ± 1, not ± 2.
static func bring_layer_to_front(doc: AssetDocument, layer_id: int) -> bool:
	return _reorder_layer(doc, layer_id, doc.layers.count())


static func send_layer_to_back(doc: AssetDocument, layer_id: int) -> bool:
	return _reorder_layer(doc, layer_id, 0)


static func bring_layer_forward(doc: AssetDocument, layer_id: int) -> bool:
	return _reorder_layer(doc, layer_id, doc.layers.index_of(layer_id) + 1)


static func send_layer_backward(doc: AssetDocument, layer_id: int) -> bool:
	return _reorder_layer(doc, layer_id, doc.layers.index_of(layer_id) - 1)


static func _reorder_layer(doc: AssetDocument, layer_id: int, to_index: int) -> bool:
	if not doc.layers.has(layer_id):
		return false
	var before := doc.layers.order()
	doc.layers.reorder(layer_id, to_index)
	return doc.layers.order() != before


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
	var was_curved := e.is_curved()
	var halves: Dictionary = {}
	if was_curved:
		var pa := Vector2(doc.vertices.get_pos(a))
		var pb := Vector2(doc.vertices.get_pos(b))
		halves = e.subdivide(pa, pb, e.nearest_t(pa, pb, pos))
	var v := doc.vertices.add(pos)
	doc.edges.remove(edge_id)
	var e1 := doc.edges.add(a, v, layer)
	var e2 := doc.edges.add(v, b, layer)
	if was_curved:
		_apply_curve(doc.edges.get_edge(e1), halves["curve_a"])
		_apply_curve(doc.edges.get_edge(e2), halves["curve_b"])
	for fid in doc.faces.ids():
		_insert_into_loop(doc, fid, a, b, v)
	return v


## Splits the side va -> vb into `curves.size()` pieces meeting at `points` (walk order, one fewer
## than the pieces), each piece an absolute cubic [p0, c0, c1, p1] in walk direction -- the exact
## sub-curves `BoundaryStitch.Stitcher.side_split` hands back, so the split changes no geometry and a
## trimmed shape minted from the same pieces meets this one along the very same curve (see
## .claude/docs/SUBTRACT.md "Flush, exact seams"). A piece whose controls sit ON its ends is stored
## STRAIGHT, every other one CUBIC (a QUAD source comes back elevated, the same curve). The new
## vertices sit exactly at `points` and are threaded into every face loop and Line chain that walks
## va-vb, either way round.
## Returns the new vertex ids in walk order, or [] when nothing was split.
static func split_edge_exact(doc: AssetDocument, va: int, vb: int, points: PackedVector2Array,
		curves: Array[PackedVector2Array]) -> PackedInt32Array:
	var eid := doc.edges.find_between(va, vb)
	if eid == -1 or points.is_empty() or curves.size() != points.size() + 1:
		return PackedInt32Array()
	var old := doc.edges.get_edge(eid)
	var layer := old.layer
	var hidden := old.hidden
	var mids := PackedInt32Array()
	for p in points:
		mids.append(doc.vertices.add(p))
	var chain := PackedInt32Array([va])
	chain.append_array(mids)
	chain.append(vb)
	doc.edges.remove(eid)
	for i in curves.size():
		var ne := doc.edges.add(int(chain[i]), int(chain[i + 1]), layer)
		var e := doc.edges.get_edge(ne)
		e.hidden = hidden
		var c := curves[i]
		if c[1] == c[0] and c[2] == c[3]:
			continue
		var p0 := doc.vertices.get_pos(int(chain[i]))
		var p1 := doc.vertices.get_pos(int(chain[i + 1]))
		e.curve = EdgeData.CurveKind.CUBIC
		e.cp1 = c[1] - p0
		e.cp2 = c[2] - p1
	for fid in doc.faces.using_vertex(va):
		var f := doc.faces.get_face(fid)
		if f != null:
			var rings := f.rings()
			for k in rings.size():
				var spliced := _spliced(rings[k], va, vb, mids, true)
				if spliced.size() != rings[k].size():
					doc.faces.set_ring(fid, k, spliced)
	for lid in doc.lines.using_vertex(va):
		var l := doc.lines.get_line(lid)
		if l != null:
			var chain_l := _spliced(l.chain, va, vb, mids, false)
			if chain_l.size() != l.chain.size():
				doc.lines.set_chain(lid, chain_l)
	return mids


## `seq` with `mids` threaded between every adjacent va/vb pair (reversed where it walks vb -> va);
## `closed` also checks the wrap-around pair. Unchanged when va and vb are never adjacent.
static func _spliced(seq: PackedInt32Array, va: int, vb: int, mids: PackedInt32Array,
		closed: bool) -> PackedInt32Array:
	var n := seq.size()
	var out := PackedInt32Array()
	var back := mids.duplicate()
	back.reverse()
	for i in n:
		var p := int(seq[i])
		out.append(p)
		if not closed and i == n - 1:
			break
		var q := int(seq[(i + 1) % n])
		if p == va and q == vb:
			out.append_array(mids)
		elif p == vb and q == va:
			out.append_array(back)
	return out


## Copies a `subdivide()` half (`{"curve", "cp1", "cp2"}`) onto `e`.
static func _apply_curve(e: EdgeData, half: Dictionary) -> void:
	e.curve = int(half["curve"])
	e.cp1 = half["cp1"]
	e.cp2 = half["cp2"]


## Inserts `v` between `a` and `b` in `f`'s loop if they are adjacent (either direction). No-op otherwise.
static func _insert_into_loop(doc: AssetDocument, fid: int, a: int, b: int, v: int) -> void:
	var f := doc.faces.get_face(fid)
	if f == null:
		return
	var rings := f.rings()
	for r in rings.size():
		var loop := rings[r]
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
				doc.faces.set_ring(fid, r, new_loop)
				break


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
	doc.edges.remove(inc[0])
	doc.edges.remove(inc[1])
	if a != b and doc.edges.find_between(a, b) == -1:
		doc.edges.add(a, b, layer)
	for fid in doc.faces.using_vertex(vid):
		var f := doc.faces.get_face(fid)
		if f.loop.has(vid):
			var new_loop := _ring_without(f.loop, vid)
			if new_loop.size() < 3:
				doc.faces.remove(fid)
				continue
			doc.faces.set_loop(fid, new_loop)
		if not f.has_holes():
			continue
		var kept: Array[PackedInt32Array] = []
		for ring in f.holes:
			var hole := _ring_without(ring, vid) if ring.has(vid) else ring
			if hole.size() >= 3:
				kept.append(hole)
		doc.faces.set_holes(fid, kept)
	doc.vertices.remove(vid)


## `ring` without vertex `vid`.
static func _ring_without(ring: PackedInt32Array, vid: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for x in ring:
		if int(x) != vid:
			out.append(int(x))
	return out


## `ring` with every doomed vertex replaced by `survivor`, a consecutive duplicate (two merged corners that were
## adjacent) collapsed, and the wrap-around duplicate dropped.
static func _ring_merged(ring: PackedInt32Array, doomed: Dictionary, survivor: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for v in ring:
		var vv: int = survivor if doomed.has(int(v)) else int(v)
		if out.size() > 0 and out[out.size() - 1] == vv:
			continue
		out.append(vv)
	if out.size() > 1 and out[0] == out[out.size() - 1]:
		out.remove_at(out.size() - 1)
	return out


## Merges 2+ vertices into one, at their averaged position. Internal helper (`FitCanvas` collapses
## snap-coincident corners with it); the toolbar Merge button was retired, 2026-10-07. Every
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
		# set_endpoints, not a direct e.a/e.b write -- EdgeStore keeps an endpoint-pair index behind
		# find_between, and writing the fields directly would strand it (see EdgeStore._by_pair).
		if doomed.has(e.a) or doomed.has(e.b):
			doc.edges.set_endpoints(eid,
				survivor if doomed.has(e.a) else e.a,
				survivor if doomed.has(e.b) else e.b)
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
		for ring in f.rings():
			for v in ring:
				if doomed.has(int(v)):
					touched = true
					break
			if touched:
				break
		if not touched:
			continue
		var new_loop := _ring_merged(f.loop, doomed, survivor)
		if new_loop.size() < 3:
			dead_faces.append(fid)
			continue
		doc.faces.set_loop(fid, new_loop)
		if f.has_holes():
			var new_holes: Array[PackedInt32Array] = []
			for ring in f.holes:
				var hole := _ring_merged(ring, doomed, survivor)
				if hole.size() >= 3:
					new_holes.append(hole)
			doc.faces.set_holes(fid, new_holes)
	for fid in dead_faces:
		doc.faces.remove(fid)

	for id in doomed:
		doc.vertices.remove(id)
	doc.vertices.set_pos(survivor, avg)
	return survivor


## True if `i`/`j` (loop indices, any order) split a loop of size `n` into two arcs that both keep
## 3+ vertices -- i.e. `a` and `b` are NOT adjacent (in either direction, including the wraparound
## pair). Shared by `split_candidate_face` and `split_face` so "legal cut" is defined exactly once.
static func _non_adjacent_loop_indices(i: int, j: int, n: int) -> bool:
	var lo := mini(i, j)
	var hi := maxi(i, j)
	return hi - lo >= 2 and n - (hi - lo) >= 2


## The face `a` and `b` should split, or -1 if no legal cut exists between them. Shared legality
## predicate for the Split toolbar button (enabled only when this returns a real id) and
## `split_face` itself, so the button can never be enabled on a cut the op then refuses. When both
## vertices sit on more than one face (stacked shapes sharing an edge/corner), the TOPMOST valid
## candidate wins -- `doc.faces.ids()` is back-to-front paint order, so the last valid match is the
## one actually visible on top; this mirrors how a click already resolves top-first elsewhere.
## Refuses a Shape Component master/instance (`ShapeComponentOps` rewrites an instance's
## loop from its master every tick, and a split master would leave the instance with no matching
## vertex count to map against).
static func split_candidate_face(doc: AssetDocument, a: int, b: int) -> int:
	if a == -1 or b == -1 or a == b:
		return -1
	var best := -1
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f == null or f.loop.size() < 4:
			continue
		if f.component_master or f.instance_of != -1:
			continue
		var i := f.loop.find(a)
		var j := f.loop.find(b)
		if i == -1 or j == -1:
			continue
		if not _non_adjacent_loop_indices(i, j, f.loop.size()):
			continue
		if f.has_holes() and split_hole_sides(doc, f, a, b).has(-1):
			continue
		best = fid
	return best


## Where each hole ring of `f` lands when the chord `a`-`b` (two loop vertices, non-adjacent) cuts it: 0 = the half that keeps
## the face id (the arc between them, in loop order), 1 = the new half, -1 = the chord crosses or touches that hole (the cut
## is refused: a hole is never cut through, HOLES.md). A hole is sampled along its real curve and tested against the straight chord.
static func split_hole_sides(doc: AssetDocument, f: FaceData, a: int, b: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var i := f.loop.find(a)
	var j := f.loop.find(b)
	if i == -1 or j == -1:
		out.resize(f.holes.size())
		out.fill(-1)
		return out
	var arc := PackedInt32Array()
	for k in range(mini(i, j), maxi(i, j) + 1):
		arc.append(int(f.loop[k]))
	var keep_poly := FaceBoundarySampler.loop_polygon(doc, arc)
	var ca := doc.vertices.get_pos(a)
	var cb := doc.vertices.get_pos(b)
	for hole in FaceBoundarySampler.hole_polygons(doc, f):
		out.append(_hole_side(hole, ca, cb, keep_poly))
	return out


static func _hole_side(hole: PackedVector2Array, ca: Vector2, cb: Vector2, keep_poly: PackedVector2Array) -> int:
	var n := hole.size()
	for k in n:
		var p := hole[k]
		if Geometry2D.segment_intersects_segment(p, hole[(k + 1) % n], ca, cb) != null:
			return -1
		if Geometry2D.get_closest_point_to_segment(p, ca, cb).distance_to(p) <= HoleFit.RIM_EPS:
			return -1
	return 0 if Geometry2D.is_point_in_polygon(hole[0], keep_poly) else 1


## One of `split_face`'s two "outer" boundary edges after the cut: the segment between `old_v` (one
## of the original `a`/`b`) and `keep_v` (its other-arc neighbor, unaffected by the cut) must now
## run to `new_v` (the new half's own fresh copy of `old_v`) instead, since `old_v` no longer
## belongs to that arc. If nothing else still needs the edge in its old form -- checked against the
## doc's CURRENT state, so this must run only after `face_id`'s own loop has already been shrunk to
## `loop_keep`, or `face_id` would still count as a claimant of its own soon-to-be-orphaned edge --
## it's simply repointed in place (`EdgeStore.set_endpoints`, moving ONLY the `old_v` end so the
## edge's a/b roles -- and with them its per-endpoint curve handles -- survive), which keeps its
## curve/name/hidden untouched for free rather than needing a copy. If some other face still needs the original
## untouched (two shapes explicitly glued together along that edge via a shared vertex -- rare, but
## the same vertex-sharing this op otherwise refuses to introduce), it's left alone and a fresh edge
## is minted instead, with the curve copied across (`_copy_edge_curve`) so a bowed boundary keeps
## its bow on the new half too.
static func _rewire_split_boundary_edge(doc: AssetDocument, old_v: int, keep_v: int, new_v: int, layer: int) -> void:
	var eid := doc.edges.find_between(old_v, keep_v)
	if eid == -1:
		connect_vertices(doc, new_v, keep_v, layer)
		return
	if not _edge_owned_by_any_face(doc, eid):
		# Only the endpoint that IS old_v moves, so the edge keeps its own a/b roles: a CUBIC edge
		# anchors cp1 to `a` and cp2 to `b`, so writing a fixed (new_v, keep_v) order would re-anchor
		# both handles to the opposite ends whenever the edge happened to be stored the other way
		# round, silently garbling the bow.
		var e := doc.edges.get_edge(eid)
		if e.a == old_v:
			doc.edges.set_endpoints(eid, new_v, e.b)
		else:
			doc.edges.set_endpoints(eid, e.a, new_v)
		return
	connect_vertices(doc, new_v, keep_v, layer)
	_copy_edge_curve(doc, old_v, keep_v, new_v, keep_v)


## Cuts `face_id` into two faces along a new straight edge between `a` and `b` (both must already be
## non-adjacent vertices of its loop -- see `split_candidate_face`, which this re-validates through
## rather than trusting the caller). The ORIGINAL face id keeps the arc from `a` to `b`, `a`/`b`
## included (so its Layers-panel identity, name, side tags and z-order all survive untouched, and
## `a`/`b` themselves stay exactly as selected). The OTHER arc becomes a brand-new face -- but with
## its own FRESH pair of vertices standing in for `a`/`b` (same positions, new ids), never the
## originals: the two halves must end up sharing NO vertex or edge at all, same reasoning
## every minted shape gets fresh vertices rather than reusing a coincident one. Sharing
## would otherwise mean the two halves silently act as one shape again -- Shape-mode's click-select
## floods through any shared vertex (`TopologyOps.connected_component`), and dragging one half's cut
## corner would drag the other's too. The two chord edges (the original `a`-`b`, and the new pair's
## own copy) end up exactly coincident, an ordinary instance of the "coincident-but-topologically-
## unlinked edges" state `CurveMatch` already exists to reconcile (see `.claude/docs/CURVES.md`) --
## bending one half's cut line and running Match Vertices copies it onto the other. The new pair's
## other 2 boundary edges (to the rest of the other arc) are handled by `_rewire_split_boundary_edge`
## rather than left dangling on the old vertices. The new face is
## placed directly behind the original (`place_behind`) so the two stay adjacent in paint order, and
## inherits `fill`, `gradient` (cloned -- axis points are world-space, so the copy needs no transform
## to stay visually in place), `pattern_recipe`, `tint_target`, `hidden`, `part_of`
## and the whole painted outline
## (`outline_width`/`outline_color`/`outline_align`/`outline_join` -- an outline is paint, same as fill,
## see .claude/docs/SHAPE_OUTLINES.md). Deliberately NOT copied:
## `name`/`side`/`side_v`/`side_r`/`use_parent_name` -- one half keeping the tags and the other
## getting a plain copy would immediately collide under the parent-name pattern (see CLAUDE.md
## "Parent-name pattern"), so the new half comes up untagged and the user retags it.
## Returns the new face id, or -1 on an illegal cut (nothing is mutated in that case).
static func split_face(doc: AssetDocument, face_id: int, a: int, b: int) -> int:
	var f := doc.faces.get_face(face_id)
	if f == null:
		return -1
	var i := f.loop.find(a)
	var j := f.loop.find(b)
	if i == -1 or j == -1:
		return -1
	var n := f.loop.size()
	if not _non_adjacent_loop_indices(i, j, n):
		return -1
	if f.component_master or f.instance_of != -1:
		return -1
	# Each hole goes with the half it lies on; a chord through one is no cut (split_candidate_face refuses it too).
	var hole_sides := split_hole_sides(doc, f, a, b)
	if hole_sides.has(-1):
		return -1
	var holes_keep: Array[PackedInt32Array] = []
	var holes_new: Array[PackedInt32Array] = []
	for k in hole_sides.size():
		if hole_sides[k] == 0:
			holes_keep.append(f.holes[k])
		else:
			holes_new.append(f.holes[k])
	var lo := mini(i, j)
	var hi := maxi(i, j)
	var loop_keep := PackedInt32Array()
	for k in range(lo, hi + 1):
		loop_keep.append(int(f.loop[k]))
	var v_lo := int(f.loop[lo])
	var v_hi := int(f.loop[hi])
	# The other arc's own neighbors of the 2 cut vertices -- guaranteed to exist and be distinct
	# from v_lo/v_hi (the non-adjacency check above already requires that arc to hold 3+ vertices),
	# captured now because reading them off f.loop after set_loop below would see the shrunk loop.
	var other_first := int(f.loop[(hi + 1) % n])
	var other_last := int(f.loop[(lo - 1 + n) % n])
	var v_lo2 := doc.vertices.add(doc.vertices.get_pos(v_lo))
	var v_hi2 := doc.vertices.add(doc.vertices.get_pos(v_hi))
	var loop_new := PackedInt32Array()
	loop_new.append(v_hi2)
	for k in range(hi + 1, n):
		loop_new.append(int(f.loop[k]))
	for k in range(0, lo):
		loop_new.append(int(f.loop[k]))
	loop_new.append(v_lo2)
	var layer := f.layer
	var fill := f.fill
	var gradient: FaceGradient = f.gradient
	var pattern_recipe := f.pattern_recipe
	var tint_target := f.tint_target
	var layer_outline_excluded := f.layer_outline_excluded
	var hidden := f.hidden
	# Splitting one outline of a compound (.claude/docs/COMPOUND_SHAPES.md) leaves both halves in it:
	# the new half joins the same primary (the original id stays the primary when it was one).
	var part_of := f.part_of if f.part_of != -1 else (face_id if not find_parts(doc, face_id).is_empty() else -1)
	var outline_width := f.outline_width
	var outline_color := f.outline_color
	var outline_align := f.outline_align
	var outline_join := f.outline_join
	connect_vertices(doc, a, b, layer)
	doc.faces.set_loop(face_id, loop_keep)
	if not hole_sides.is_empty():
		doc.faces.set_holes(face_id, holes_keep)
	connect_vertices(doc, v_hi2, v_lo2, layer)
	# The new half's other 2 boundary sides (its own copy of the a/b endpoints -> their other-arc
	# neighbors) don't exist as edges yet -- the original ones still run to v_hi/v_lo, not v_hi2/
	# v_lo2 -- so each is rewired (or freshly minted alongside the original, if something else still
	# needs that untouched) now that face_id's own loop no longer claims them.
	_rewire_split_boundary_edge(doc, v_hi, other_first, v_hi2, layer)
	_rewire_split_boundary_edge(doc, v_lo, other_last, v_lo2, layer)
	var nfid := doc.faces.add(loop_new, layer, fill)
	if not holes_new.is_empty():
		doc.faces.set_holes(nfid, holes_new)
	if gradient != null:
		doc.faces.set_gradient(nfid, gradient.clone())
	var nf := doc.faces.get_face(nfid)
	nf.pattern_recipe = pattern_recipe
	nf.tint_target = tint_target
	nf.layer_outline_excluded = layer_outline_excluded
	nf.hidden = hidden
	nf.part_of = part_of
	nf.outline_width = outline_width
	nf.outline_color = outline_color
	nf.outline_align = outline_align
	nf.outline_join = outline_join
	doc.faces.place_behind(nfid, face_id)
	return nfid


## The subset of `face_ids` (order preserved) eligible for `hull_faces`: each id must exist, have a
## real loop (>= 3 vertices), and not be a Shape Component master/instance -- the
## same refusal set `split_candidate_face` uses (a Component instance is rewritten from its master
## every tick, so hulling any of them into a
## brand-new face would immediately desync). A compound member is fine: `hull_faces` deletes per
## outline (`delete_parts`), so its unselected siblings stay. Returns an EMPTY array (never a
## 1-element one) when fewer than 2 candidates survive -- Hull needs at least 2 outlines to mean
## anything. Shared by `hull_refusal` (the panel's report) and `hull_faces` itself, so Apply can never
## run on a set the panel refused.
static func hull_candidate_faces(doc: AssetDocument, face_ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f != null and _hull_eligible(f):
			out.append(fid)
	if out.size() < 2:
		return []
	return out


## One face's share of hull_candidate_faces: a real loop, not a Component master/instance.
static func _hull_eligible(f: FaceData) -> bool:
	return f.loop.size() >= 3 and not f.component_master and f.instance_of == -1


## The subset of `face_ids` (order preserved) eligible for a real painted Outline -- see
## .claude/docs/SHAPE_OUTLINES.md. Each id must exist and have a real loop (>= 3 vertices). Unlike
## `hull_candidate_faces` this does NOT refuse a Shape Component MASTER (its outline
## propagates to instances, which is the point). A Shape Component INSTANCE is refused: its whole
## paint is rewritten from its master on every `end_change()`
## (`ShapeComponentOps._sync_instance`), so an outline set directly on it would be silently undone on
## the next tick -- the same reasoning the Layers panel withholds Add/Remove Outline on an instance
## entirely rather than letting a click get reverted a tick later. A face on a Component INSTANCE
## LAYER (`ComponentOps.is_instance`) is refused for the same reason: `ComponentOps` mirrors the
## master layer's outline onto it every tick. Shared by the toolbar's enablement refresh and the
## shell's apply handler, so the button can never be enabled on a set the op then refuses.
static func outline_candidate_faces(doc: AssetDocument, face_ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f == null or f.loop.size() < 3:
			continue
		if f.instance_of != -1 or ComponentOps.is_instance(doc, f.layer):
			continue
		out.append(fid)
	return out


## The shapes of `seed_ids` "Add Outline" applies to: an outline-less shape whose every member (a compound's
## primary plus its parts) may carry an outline (`outline_candidate_faces`) and that is not a generated Layer
## Outline shape (regenerated wholesale, an outline on it would just be wiped by the next Update). ONE
## predicate for the Layers menu and the Outline page.
static func outline_add_targets(doc: AssetDocument, seed_ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for seed_id in seed_ids:
		if outline_members(doc, seed_id).is_empty():
			continue
		if not _shape_has_outline(doc, seed_id):
			out.append(seed_id)
	return out


## The shapes of `seed_ids` "Remove Outline" applies to: at least one member of the shape carries an outline.
static func outline_remove_targets(doc: AssetDocument, seed_ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for seed_id in seed_ids:
		if _shape_has_outline(doc, seed_id):
			out.append(seed_id)
	return out


## Every face of the shape `seed_id` that may carry an outline -- its compound members through
## `outline_candidate_faces` -- or empty for a shape that cannot take one (missing, a Layer Outline shape, a
## Shape Component instance, an instance layer).
static func outline_members(doc: AssetDocument, seed_id: int) -> Array[int]:
	var seed_face := doc.faces.get_face(seed_id)
	if seed_face == null or seed_face.layer_outline:
		return [] as Array[int]
	var members: Array[int] = []
	members.assign(shape_component(doc, seed_id)["faces"])
	return outline_candidate_faces(doc, members)


static func _shape_has_outline(doc: AssetDocument, seed_id: int) -> bool:
	for fid in outline_members(doc, seed_id):
		if doc.faces.get_face(fid).has_outline():
			return true
	return false


## For one hull side (`pa` -> `pb`, adjacent hull corners), the original candidate-face vertex ids
## it retraces, as `{"a": vid, "b": vid}` in `pa` -> `pb` order, or `{}` if no candidate face has an
## edge between exactly those two positions. Positions are bit-exact copies straight out of
## `VertexStore.get_pos` (same assumption `VertexStore.find_at` already makes), so plain `==` is
## safe. `records` holds one entry per loop vertex of every candidate: `{"fid","vid","pos","idx","n"}`.
static func _hull_side_source(records: Array, pa: Vector2, pb: Vector2) -> Dictionary:
	for ra in records:
		if (ra["pos"] as Vector2) != pa:
			continue
		for rb in records:
			if ra["fid"] != rb["fid"] or (rb["pos"] as Vector2) != pb:
				continue
			var n: int = ra["n"]
			var ia: int = ra["idx"]
			var ib: int = rb["idx"]
			if (ia + 1) % n == ib or (ib + 1) % n == ia:
				return {"a": ra["vid"], "b": rb["vid"]}
	return {}


## True when edge `e` (between world positions `pa`/`pb`) bulges to the OUTSIDE of the closed
## `hull_poly` -- the test `hull_faces` uses to decide whether a candidate's own curve gets copied
## onto the matching hull side (an inward bow would carve a bite out of what's supposed to stay
## convex). A single midpoint probe is enough here -- with 3+ hull corners and at most one bow per
## side, no adaptive step count is needed, unlike the draw path's `CanvasView._curve_steps`.
static func _hull_edge_bows_outward(e: EdgeData, pa: Vector2, pb: Vector2, hull_poly: PackedVector2Array) -> bool:
	var mid := e.sample(pa, pb, 2)[1]
	return not Geometry2D.is_point_in_polygon(mid, hull_poly)


## `target` first, then `others` without it again -- every shape a hull wraps, each once.
static func _hull_members(target: int, others: Array[int]) -> Array[int]:
	var out: Array[int] = [target]
	for fid in others:
		if fid != target and not out.has(fid):
			out.append(fid)
	return out


## The convex hull of every corner of `candidates` in this repo's CW winding, or an empty polygon when it
## degenerates below 3 points (every corner on one line).
static func _hull_polygon(doc: AssetDocument, candidates: Array[int]) -> PackedVector2Array:
	var points := PackedVector2Array()
	for fid in candidates:
		for vid in doc.faces.get_face(fid).loop:
			points.append(Vector2(doc.vertices.get_pos(int(vid))))
	var hull := Geometry2D.convex_hull(points)
	if hull.size() > 1 and hull[0] == hull[hull.size() - 1]:
		hull.remove_at(hull.size() - 1)
	if hull.size() < 3:
		return PackedVector2Array()
	if signed_area(hull) < 0.0:
		hull.reverse()
	return hull


## "" when Hull can run around `target` over `others`, else a short reason the PANEL shows verbatim. THE
## shared predicate: `hull_faces` re-checks it, so Apply can never run on a set the panel refused. The
## target is the shape whose paint the hull takes and it is wrapped like the others, so it must itself be
## hullable (`hull_candidate_faces`' refusal set); an ineligible OTHER is skipped, as it always was. A hull
## whose corners all lie in one line is refused up front instead of failing silently at Apply.
static func hull_refusal(doc: AssetDocument, target: int, others: Array[int]) -> String:
	if doc == null or doc.is_svg():
		return "grid assets only"
	var f := doc.faces.get_face(target)
	if f == null:
		return "the target no longer exists"
	if not _hull_eligible(f):
		return "f%d can't be hulled (a Component)" % target
	var candidates := hull_candidate_faces(doc, _hull_members(target, others))
	if candidates.is_empty():
		return "nothing else to wrap (the other shapes are Components)"
	if _hull_polygon(doc, candidates).is_empty():
		return "the corners all lie in a line"
	return ""


## Wraps `target` and `others` in ONE new face whose boundary is their convex hull -- Hull's op. The hull
## takes the TARGET's paint (fill, gradient cloned, outline), picked on the canvas (TARGET_PICK.md): it
## replaces the old implicit donors (the last candidate in `doc.faces.ids()`, an insertion-order trap, and
## in keep mode the backmost). Re-validates through `hull_refusal` rather than trusting the caller (same
## rule `split_face` follows for `split_candidate_face`); returns -1 and mutates nothing on a refusal. The
## new face mints entirely FRESH vertices for its own loop -- never reuses one of the doomed originals' ids,
## same reasoning `split_face` always mints fresh vertices rather than share a coincident one.
## Layer and z-slot: the target's own (the hull takes its place). Deliberately NOT inherited: name/side/
## side_v/side_r/use_parent_name -- collapsing several shapes' worth of tags onto one new face has no single
## right answer, and copying the target's would collide under the parent-name pattern the moment a sibling
## shares its layer (see CLAUDE.md "Parent-name pattern"). A hull side that exactly retraces one candidate's
## own boundary edge (both endpoints survive as adjacent hull corners) copies that edge's curve across via
## `_copy_edge_curve` -- but ONLY when it bows OUTWARD (`_hull_edge_bows_outward`), so two circles hull into a
## true round-ended capsule while an inward bow between two hull corners is deliberately clipped to a
## straight chord. Every candidate is then removed via `delete_parts` (`delete_shape` per outline: its own
## now-orphaned edges/vertices ride along for free, and a compound member takes only itself --
## its unselected siblings stay one compound) -- run AFTER the new face and edges are minted, so nothing
## here ever reads a half-deleted candidate.
##
## `delete_originals` false is Hull's keep mode (the toolbar's sticky right-click / the panel's checkbox,
## .claude/docs/TOPOLOGY_OPS.md "Hull"): the candidates all stay, and the hull becomes a BACKDROP -- it
## takes the layer and slot of the BACKMOST candidate (true paint order, `paint_rank`) and sits directly
## behind it, so every original still shows on top and only the gaps between them fill. Only the PAINT comes
## from the target: its own slot could bury every original behind the hull.
static func hull_faces(doc: AssetDocument, target: int, others: Array[int], delete_originals: bool = true) -> int:
	if not hull_refusal(doc, target, others).is_empty():
		return -1
	var candidates := hull_candidate_faces(doc, _hull_members(target, others))
	var hull := _hull_polygon(doc, candidates)
	var records: Array[Dictionary] = []
	for fid in candidates:
		var f := doc.faces.get_face(fid)
		var n := f.loop.size()
		for idx in n:
			var vid := int(f.loop[idx])
			records.append({"fid": fid, "vid": vid, "pos": Vector2(doc.vertices.get_pos(vid)), "idx": idx, "n": n})
	# The slot reference: the target's own place (delete mode), or the backmost candidate's (keep mode).
	var slot_fid := target
	if not delete_originals:
		for fid in candidates:
			if paint_rank(doc, fid) < paint_rank(doc, slot_fid):
				slot_fid = fid
	var layer := doc.faces.get_face(slot_fid).layer
	var donor := doc.faces.get_face(target)
	var fill := donor.fill
	var gradient: FaceGradient = donor.gradient
	var outline_width := donor.outline_width
	var outline_color := donor.outline_color
	var outline_align := donor.outline_align
	var outline_join := donor.outline_join
	var hull_verts := PackedInt32Array()
	for p in hull:
		hull_verts.append(doc.vertices.add(p))
	var hn := hull_verts.size()
	for i in hn:
		var va := int(hull_verts[i])
		var vb := int(hull_verts[(i + 1) % hn])
		doc.edges.add(va, vb, layer)
		var src := _hull_side_source(records, hull[i], hull[(i + 1) % hn])
		if src.is_empty():
			continue
		var sa: int = src["a"]
		var sb: int = src["b"]
		var seid := doc.edges.find_between(sa, sb)
		if seid == -1:
			continue
		var se := doc.edges.get_edge(seid)
		if se.is_curved() and _hull_edge_bows_outward(se, doc.vertices.get_pos(sa), doc.vertices.get_pos(sb), hull):
			_copy_edge_curve(doc, sa, sb, va, vb)
	var nfid := doc.faces.add(hull_verts, layer, fill)
	if gradient != null:
		doc.faces.set_gradient(nfid, gradient.clone())
	if outline_width > 0.0:
		doc.faces.set_outline(nfid, outline_width, outline_color, outline_align, outline_join)
	doc.faces.place_behind(nfid, slot_fid)
	# Per outline: a compound member leaves its unselected siblings standing as their own compound.
	if delete_originals:
		delete_parts(doc, candidates)
	return nfid


## Which side of a selection mirrors onto which -- ShapeMirror (Mirror Shape, which picks its own
## axis) and `mirror_edge_curves` (the Copy Curve shortcuts, about the selection's bbox midline).
enum MirrorShapeDir { LEFT_TO_RIGHT, RIGHT_TO_LEFT, TOP_TO_BOTTOM, BOTTOM_TO_TOP }


## Which axis a Shape-mode selection flips across, in place, about its own bounding-box center --
## see `flip_shape`. Distinct from `MirrorShapeDir`: a flip has no "which side wins" (every vertex
## moves, not just one half), so there are only 2 values, not 4. HORIZONTAL reflects X (mirrors
## left<->right, `axis_vertical=true` in `_mirror_offset`'s convention); VERTICAL reflects Y
## (mirrors top<->bottom).
enum FlipDir { HORIZONTAL, VERTICAL }


## Axis-aligned min/max over a set of vertex ids -- unlike `centroid_and_radius` (center +
## radius), `mirror_edge_curves`/`flip_shape` need the actual extent to derive their axis from.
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


## Copies curve shape (kind + mirrored cp1/cp2) from each keep-side edge in `edge_ids` onto its
## already-existing mirror-image edge on the opposite side of the selection's own bounding-box axis
## -- the curve-only counterpart to Mirror Shape (ShapeMirror). Unlike it, this never creates,
## deletes, or moves a vertex or edge; it only overwrites curve fields on an edge that's already
## there (typically produced by Mirror Shape or a hand-authored symmetric shape). `dir` picks the
## mirror axis + which side is authoritative, same `MirrorShapeDir` as Mirror Shape. A keep-side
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

	# KEEP vs REPLACE against this selection's bbox midline.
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


## Curve mode's "continue curve" bend (a plain click's auto-fit): bends `target_eid` (straight or already curved)
## so its tangent at the vertex it shares with `source_eid` matches `source_eid`'s own tangent there
## -- the bow continues across the shared vertex with no visible kink. `source_eid` must already be
## curved (a straight edge has no tangent to continue) and the two edges must share exactly one
## vertex. Promotes a STRAIGHT/QUAD target to QUAD (its one control point IS the tangent at both
## ends, so setting the shared-vertex tangent is the whole job); a CUBIC target keeps its far handle
## untouched and only the near slot (`cp1` if the shared vertex is `a`, `cp2` if `b`) is overwritten
## -- whichever kind, the touched slot's extra "force" handles are cleared so the primary offset
## alone (not a blend) satisfies the tangent exactly. The new handle's offset from the shared vertex
## scales with `target_eid`'s own chord length relative to `source_eid`'s (same offset-to-chord-
## length ratio as the source), so the bow looks proportioned instead of comically over/undersized on
## a much longer/shorter neighbor. Returns false (no mutation) if the source isn't curved, the edges
## don't share a vertex, or either chord/the source's own handle offset is degenerate (zero length --
## direction undefined).
static func continue_curve_to_neighbor(doc: AssetDocument, source_eid: int, target_eid: int) -> bool:
	var src := doc.edges.get_edge(source_eid)
	var tgt := doc.edges.get_edge(target_eid)
	if src == null or tgt == null or src.curve == EdgeData.CurveKind.STRAIGHT:
		return false
	var shared := _edges_shared_vertex(src, tgt)
	if shared == -1:
		return false
	var src_pa := doc.vertices.get_pos(src.a)
	var src_pb := doc.vertices.get_pos(src.b)
	var tgt_pa := doc.vertices.get_pos(tgt.a)
	var tgt_pb := doc.vertices.get_pos(tgt.b)
	var v_pos := doc.vertices.get_pos(shared)
	var near_control := _edge_near_control(src, shared, src_pa, src_pb)
	var d := v_pos - near_control  # direction continuing straight past the shared vertex, away from src
	if d.length_squared() < 0.0001:
		return false
	var chord_src := (src_pb - src_pa).length()
	var chord_tgt := (tgt_pb - tgt_pa).length()
	if chord_src < 0.0001 or chord_tgt < 0.0001:
		return false
	var new_control := v_pos + d * (chord_tgt / chord_src)
	if tgt.curve == EdgeData.CurveKind.CUBIC:
		if shared == tgt.a:
			tgt.cp1 = new_control - tgt_pa
			tgt.extra_cp1.clear()
		else:
			tgt.cp2 = new_control - tgt_pb
			tgt.extra_cp2.clear()
	else:
		tgt.curve = EdgeData.CurveKind.QUAD
		tgt.cp1 = new_control - (tgt_pa + tgt_pb) * 0.5
		tgt.extra_cp1.clear()
	return true


## The control point of curved edge `e` nearest shared vertex `v` -- QUAD has only the one (chord-
## midpoint-anchored) control; CUBIC's `cp1`/`cp2` are each anchored to a specific endpoint (`a`/`b`
## respectively), so whichever one touches `v` is the one that determines the tangent there.
static func _edge_near_control(e: EdgeData, v: int, pa: Vector2, pb: Vector2) -> Vector2:
	var controls := e.abs_controls(pa, pb)
	if e.curve == EdgeData.CurveKind.CUBIC:
		return controls[0] if v == e.a else controls[1]
	return controls[0]


## The vertex `e1`/`e2` share, or -1 if they share none (or share two -- a degenerate duplicate edge).
static func _edges_shared_vertex(e1: EdgeData, e2: EdgeData) -> int:
	if e1.a == e2.a or e1.a == e2.b:
		return e1.a
	if e1.b == e2.a or e1.b == e2.b:
		return e1.b
	return -1


## First curved edge touching vertex `v` (other than `exclude_eid`), by EdgeStore.using_vertex's
## scan order -- or -1 if none. Used by auto_fit_curve_from_neighbors/has_curved_neighbor below to
## find a tangent to continue; if more than one curved edge shares `v`, the first one found wins
## (no precedent elsewhere in the codebase for picking among several).
static func _first_curved_neighbor(doc: AssetDocument, v: int, exclude_eid: int) -> int:
	for eid in doc.edges.using_vertex(v):
		if eid == exclude_eid:
			continue
		var e: EdgeData = doc.edges.get_edge(eid)
		if e.curve != EdgeData.CurveKind.STRAIGHT:
			return eid
	return -1


## Cheap, read-only check for whether auto_fit_curve_from_neighbors(doc, edge_id) would actually
## change anything -- lets a plain-click gesture decide whether to open an undo change *before*
## calling it, since ctx.begin_change() unconditionally snapshots (no diff-after check exists).
static func has_curved_neighbor(doc: AssetDocument, edge_id: int) -> bool:
	var e := doc.edges.get_edge(edge_id)
	if e == null or e.curve != EdgeData.CurveKind.STRAIGHT:
		return false
	return _first_curved_neighbor(doc, e.a, edge_id) != -1 or _first_curved_neighbor(doc, e.b, edge_id) != -1


## Curve mode's plain-click auto-continue: bends a still-STRAIGHT edge to match its curved
## neighbor(s)' tangent(s) at their shared vertex/vertices, so clicking an edge next to an already-
## bowed run continues the bow with no extra input -- unlike continue_curve_to_neighbor above, this
## needs no pre-selected source edge or Alt held; it looks at `edge_id`'s own two endpoints.
## If only one endpoint has a curved neighbor, delegates straight to continue_curve_to_neighbor
## (promotes to QUAD, one shared tangent -- identical case, no new math needed). If both endpoints
## do, promotes to CUBIC and sets cp1/cp2 independently, each mirroring continue_curve_to_neighbor's
## reflect-through-the-vertex construction against its own neighbor and scaled by this edge's chord
## length relative to that neighbor's own. Returns false (no mutation) if the edge is already
## curved, has no curved neighbor at either end, or a chord involved (this edge's or a neighbor's)
## is degenerate.
static func auto_fit_curve_from_neighbors(doc: AssetDocument, edge_id: int) -> bool:
	var e := doc.edges.get_edge(edge_id)
	if e == null or e.curve != EdgeData.CurveKind.STRAIGHT:
		return false
	var pa := doc.vertices.get_pos(e.a)
	var pb := doc.vertices.get_pos(e.b)
	var chord := (pb - pa).length()
	if chord < 0.0001:
		return false
	var nbr_a := _first_curved_neighbor(doc, e.a, edge_id)
	var nbr_b := _first_curved_neighbor(doc, e.b, edge_id)
	if nbr_a == -1 and nbr_b == -1:
		return false
	if nbr_a == -1 or nbr_b == -1:
		return continue_curve_to_neighbor(doc, nbr_a if nbr_a != -1 else nbr_b, edge_id)

	var na := doc.edges.get_edge(nbr_a)
	var na_pa := doc.vertices.get_pos(na.a)
	var na_pb := doc.vertices.get_pos(na.b)
	var chord_na := (na_pb - na_pa).length()
	var d_a := pa - _edge_near_control(na, e.a, na_pa, na_pb)
	if chord_na < 0.0001 or d_a.length_squared() < 0.0001:
		return false

	var nb := doc.edges.get_edge(nbr_b)
	var nb_pa := doc.vertices.get_pos(nb.a)
	var nb_pb := doc.vertices.get_pos(nb.b)
	var chord_nb := (nb_pb - nb_pa).length()
	var d_b := pb - _edge_near_control(nb, e.b, nb_pa, nb_pb)
	if chord_nb < 0.0001 or d_b.length_squared() < 0.0001:
		return false

	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = d_a * (chord / chord_na)
	e.cp2 = d_b * (chord / chord_nb)
	e.extra_cp1.clear()
	e.extra_cp2.clear()
	return true


## Sets every edge in `edge_ids` to `kind` (an EdgeData.CurveKind), converting each one's control
## points via EdgeData.set_kind_converted so the drawn curves stay put instead of jumping. Returns
## how many edges actually changed -- edges already of that kind (and missing ids) are skipped, so a
## caller can avoid opening an undo step for a no-op. Pure op: the caller owns begin_change/end_change.
static func set_edges_curve_kind(doc: AssetDocument, edge_ids: Array[int], kind: int) -> int:
	var changed := 0
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		var pa := Vector2(doc.vertices.get_pos(e.a))
		var pb := Vector2(doc.vertices.get_pos(e.b))
		if e.set_kind_converted(pa, pb, kind):
			changed += 1
	return changed


## Mirrors slot `from_slot`'s bow onto the opposite endpoint on every CUBIC edge in `edge_ids`
## (EdgeData.mirror_slot), making each one symmetric about its own middle. Non-CUBIC edges are
## skipped -- only CUBIC has two slots to mirror between. Returns how many edges changed. Pure op:
## the caller owns begin_change/end_change.
static func mirror_edge_curve_slots(doc: AssetDocument, edge_ids: Array[int], from_slot: int) -> int:
	var changed := 0
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		var pa := Vector2(doc.vertices.get_pos(e.a))
		var pb := Vector2(doc.vertices.get_pos(e.b))
		if e.mirror_slot(pa, pb, from_slot):
			changed += 1
	return changed


## Whether any edge in `edge_ids` IS `kind` -- the read-only gate mirror_edge_curve_slots' caller
## uses to skip ctx.begin_change() when the selection holds nothing it could act on.
static func any_edge_of_kind(doc: AssetDocument, edge_ids: Array[int], kind: int) -> bool:
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e != null and e.curve == kind:
			return true
	return false


## Read-only counterpart to set_edges_curve_kind: whether calling it with `kind` would change
## anything, so a caller can skip ctx.begin_change() (which snapshots unconditionally) on a no-op.
static func any_edge_of_other_kind(doc: AssetDocument, edge_ids: Array[int], kind: int) -> bool:
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e != null and e.curve != kind:
			return true
	return false


## The EdgeData.CurveKind every edge in `edge_ids` shares, or -1 when the set is empty, holds no
## resolvable edge, or mixes kinds -- the "nothing definite to show" answer a radio-style UI needs
## so it can un-press every option rather than lie about a mixed selection.
static func common_curve_kind(doc: AssetDocument, edge_ids: Array[int]) -> int:
	var kind := -1
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		if kind == -1:
			kind = e.curve
		elif kind != e.curve:
			return -1
	return kind


## Whether any face in `face_ids` currently has an outline (width > 0, opaque colour) -- the Outline
## panel's Remove Outline button uses this as both its enablement and its read-only pre-check.
static func any_face_has_outline(doc: AssetDocument, face_ids: Array[int]) -> bool:
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f != null and f.has_outline():
			return true
	return false


## Whether any existing face in `face_ids` has no outline -- the Outline page's Add Outline button
## uses this as both its enablement and its read-only pre-check.
static func any_face_without_outline(doc: AssetDocument, face_ids: Array[int]) -> bool:
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f != null and not f.has_outline():
			return true
	return false


## Whether any OUTLINED face in `face_ids` has an outline ALIGN other than `align` -- the read-only
## pre-check ShapeOutlinePanel's align row runs before begin_change(), same idiom any_edge_of_other_kind
## uses for curve kind, so re-clicking the align a selection already shares pushes no undo step. A
## face with no outline has no alignment to change (its first band takes the sticky default, see
## OutlineEditSession), so it never counts.
static func any_face_of_other_outline_align(doc: AssetDocument, face_ids: Array[int], align: int) -> bool:
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f != null and f.outline_width > 0.0 and f.outline_align != align:
			return true
	return false


static func any_face_of_other_outline_join(doc: AssetDocument, face_ids: Array[int], join: int) -> bool:
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f != null and f.outline_join != join:
			return true
	return false


## The FaceData.OutlineAlign every face in `face_ids` shares, or -1 when the set is empty or mixes
## alignments -- same "nothing definite to show" contract common_curve_kind established, so a
## radio-style UI can un-press every option rather than lie about a mixed selection. A face with no
## outline has no alignment of its own: its first band is born with `unoutlined_align` (the sticky
## default, see OutlineEditSession), so that is what it reads as.
static func common_outline_align(doc: AssetDocument, face_ids: Array[int], unoutlined_align: int) -> int:
	var align := -1
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		var own := f.outline_align if f.outline_width > 0.0 else unoutlined_align
		if align == -1:
			align = own
		elif align != own:
			return -1
	return align


static func common_outline_join(doc: AssetDocument, face_ids: Array[int]) -> int:
	var join := -1
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		if join == -1:
			join = f.outline_join
		elif join != f.outline_join:
			return -1
	return join


## `outline_candidate_faces`' Line twin (.claude/docs/LINES.md) -- every selected line id that still
## exists is a valid Outline-panel target (no Component-instance concept for a Line in
## v1 to disqualify one), but kept as a real filter, not a passthrough, so a future disqualifying
## case slots in without widening the panel's own contract.
static func outline_candidate_lines(doc: AssetDocument, line_ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for lid in line_ids:
		if doc.lines.get_line(lid) != null:
			out.append(lid)
	return out


static func any_line_of_other_outline_join(doc: AssetDocument, line_ids: Array[int], join: int) -> bool:
	for lid in line_ids:
		var l := doc.lines.get_line(lid)
		if l != null and l.outline_join != join:
			return true
	return false


static func any_line_of_other_outline_cap(doc: AssetDocument, line_ids: Array[int], cap: int) -> bool:
	for lid in line_ids:
		var l := doc.lines.get_line(lid)
		if l != null and l.outline_cap != cap:
			return true
	return false


static func common_line_outline_join(doc: AssetDocument, line_ids: Array[int]) -> int:
	var join := -1
	for lid in line_ids:
		var l := doc.lines.get_line(lid)
		if l == null:
			continue
		if join == -1:
			join = l.outline_join
		elif join != l.outline_join:
			return -1
	return join


static func common_line_outline_cap(doc: AssetDocument, line_ids: Array[int]) -> int:
	var cap := -1
	for lid in line_ids:
		var l := doc.lines.get_line(lid)
		if l == null:
			continue
		if cap == -1:
			cap = l.outline_cap
		elif cap != l.outline_cap:
			return -1
	return cap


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
## `mirror_edge_curves` already uses via `selection_target`) -- flipping several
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
