class_name ShapeMirror
extends RefCounted
## Mirror Shape: one side of a selection is replaced by the mirror image of the other, about an axis
## the selection itself suggests. See .claude/docs/MIRROR.md.
##
## Pure: `mirror` mutates the document it is handed, `preview` runs that very function on a scratch
## clone and returns the ghost -- the same code on the same input, so the preview IS the result
## (FitCanvas's clone idiom). No UI, no history: the caller wraps `mirror` in one
## begin_change/end_change pair.
##
## The rules, in one place:
## - AXIS (`axis_for`): a half-drawn shape with a flat cut facing the mirror direction is completed
##   across that cut (CUT); else the line through the shape's top and bottom apexes when they agree
##   (APEX); else whichever of the bbox middle / top apex / bottom apex the shape is most symmetric
##   about (BEST_FIT).
## - Every vertex is KEEP, REPLACE or ON_AXIS. An edge a splice runs KEEP -> REPLACE across is SPLIT
##   exactly where it crosses the axis (a new ON_AXIS vertex, the kept half of its curve untouched) --
##   unless its REPLACE end already sits at the mirror image of its KEEP end (a BRIDGE, e.g. a
##   rectangle's top side), which is kept and made symmetric instead. Nothing is split for a face
##   that is then skipped.
## - A face with ONE run of KEEP vertices between two boundary points is SPLICED (kept run + its
##   mirror image). A face wholly on the keep side is PAIRED with the replace-side face its image
##   overlaps most (that face keeps its id, name and paint, only its outline is rewritten) or COPIED
##   as a new face; a face wholly on the replace side with no partner is deleted. A face that only
##   touches the axis is paired when its counterpart exists (a Split's halves) and otherwise
##   extended across it (a half-drawn shape). Lines follow the same rules as open chains.
## - A HOLED face is mirrored ring by ring (MIRROR.md "Holes"): spliced, each hole wholly on the keep side is kept AND
##   imaged, one wholly on the replace side is dropped, one across the axis is spliced like the outer; a whole part is
##   paired/copied with every ring imaged. A hole that cannot be planned makes the face COMPLEX (left untouched).
## - Images are minted per vertex ID, never looked up by position across the document
##   (VertexStore.find_at welded a mirrored corner onto whatever unrelated shape sat there); only a
##   replace-side vertex of the selection itself at the exact image position is reused.

enum AxisMode { APEX, CUT, BEST_FIT }

const KEEP := 0
const REPLACE := 1
const ON_AXIS := 2

## TopologyOps.COINCIDENT_EPS: two positions this close are the same point (float noise), and a
## vertex this close to the axis is ON it.
const EPS := 0.005
## Top/bottom apex centers closer than this agree on one axis.
const APEX_TOL := 0.05
## A CUT's straight on-axis edges must span at least this share of the shape's height.
const CUT_SPAN := 0.5
## Mean reflected-sample distance, as a share of the shape's width, under which a shape already
## counts as symmetric (and so is never "completed" across a flat side instead).
const SYM_TOL := 0.1
const MAX_SAMPLES := 400
const ROOT_SAMPLES := 64
const ROOT_ITERS := 48
## Bboxes are grown by this before the pairing IoU, so a flat Line still has an area to overlap.
const PAIR_GROW := 0.05

enum _Plan { UNTOUCHED, SPLICE, WHOLE_KEEP, WHOLE_REPLACE, COMPLEX }


## The part of a `selection_target` Mirror may rewrite, with everything it must leave alone left out.
class _Scope extends RefCounted:
	var faces: Array[int] = []
	var face_set: Dictionary[int, bool] = {}
	var lines: Array[int] = []
	var line_set: Dictionary[int, bool] = {}
	var standalone: Array[int] = []  # edges no face loop and no Line chain walks
	var edges: Dictionary[int, bool] = {}  # every edge Mirror may split or remove
	var vertices: Dictionary[int, bool] = {}
	var skipped := 0  # faces/Lines left alone: Components, locked layers
	## Faces left alone that are real art: a keep part whose image lands on one is
	## already mirrored some other way (a Component instance, a locked counterpart), so it is neither
	## copied nor extended on top of it.
	var blockers: Array[int] = []


## Why `target` cannot be mirrored in direction `dir` (a TopologyOps.MirrorShapeDir), or "" when it
## can. Checked by the caller BEFORE begin_change(), so a refusal pushes no undo step.
static func refusal(doc: AssetDocument, target: Dictionary, dir: int) -> String:
	return String(axis_for(doc, target, dir)["refusal"])


## The axis `mirror` would use: `{refusal, coord, vertical, keep_low, mode, u_min, u_max}` -- `coord`
## is the axis's x (vertical axis) or y, `u_min`/`u_max` the selection's extent along it.
static func axis_for(doc: AssetDocument, target: Dictionary, dir: int) -> Dictionary:
	return _axis(doc, _scope(doc, target), dir)


## Mirrors `target` (a `TopologyOps.selection_target`-shaped dict) in direction `dir`. Returns the
## resulting geometry for re-selection ({vertices, edges, faces}), the axis, and what happened:
## spliced / paired / copied / removed / skipped_complex / skipped_ineligible / self_crossing counts,
## plus `copy_source` (new face id -> the face it copies). A refused call mutates nothing and
## returns the refusal in `refusal`.
static func mirror(doc: AssetDocument, target: Dictionary, dir: int) -> Dictionary:
	var s := _scope(doc, target)
	var axis := _axis(doc, s, dir)
	var out := _blank(axis)
	out["skipped_ineligible"] = s.skipped
	if not String(axis["refusal"]).is_empty():
		return out
	var m := _Mirror.new(doc, s, axis)
	m.run(out)
	return out


## The ghost of `mirror(doc, target, dir)`, built by running it on a scratch clone -- `doc` itself
## is never touched. Returns the CanvasView.set_shape_ghost_in_place payload (meshes, colors,
## indices, ring_fids, hidden, outlines) plus the axis segment (`axis_a`/`axis_b`, world space) and
## the `mirror` result dict (`result`). A face the mirror COPIES rides in its source's own paint
## slot (their meshes concatenated), since it has no id in `doc` yet.
static func preview(doc: AssetDocument, target: Dictionary, dir: int) -> Dictionary:
	var out := {
		"refusal": "", "meshes": [] as Array[PackedVector2Array], "colors": PackedColorArray(),
		"indices": [] as Array[PackedInt32Array], "ring_fids": PackedInt32Array(),
		"hidden": PackedInt32Array(), "outlines": [] as Array[PackedVector2Array],
		"axis_a": Vector2.ZERO, "axis_b": Vector2.ZERO, "result": {},
	}
	var s := _scope(doc, target)
	var axis := _axis(doc, s, dir)
	out["refusal"] = axis["refusal"]
	if not String(axis["refusal"]).is_empty():
		return out
	var clone := AssetDocument.new()
	var snap := doc.snapshot()
	snap["reference"] = {}  # never needed, and restoring it would decode the PNG
	clone.restore(snap)
	var res := mirror(clone, target, dir)
	out["result"] = res
	var copy_source: Dictionary = res["copy_source"]

	var slot_world: Dictionary[int, PackedVector2Array] = {}
	var slot_idx: Dictionary[int, PackedInt32Array] = {}
	var slot_color: Dictionary[int, Color] = {}
	var outlines: Array[PackedVector2Array] = []
	for f_id in res["faces"]:
		var fid := int(f_id)
		var f := clone.faces.get_face(fid)
		if f == null or f.hidden:
			continue
		var slot := fid if doc.faces.has(fid) else int(copy_source.get(fid, -1))
		if slot == -1:
			continue
		var ring := FaceBoundarySampler.face_polygon(clone, f)
		outlines.append(ring)
		var holes := FaceBoundarySampler.hole_polygons(clone, f)
		outlines.append_array(holes)
		var filled := FillTriangulator.holed(ring, holes)
		var world: PackedVector2Array = slot_world.get(slot, PackedVector2Array())
		var idx: PackedInt32Array = slot_idx.get(slot, PackedInt32Array())
		var offset := world.size()
		world.append_array(filled["world"])
		for k in (filled["idx"] as PackedInt32Array):
			idx.append(k + offset)
		slot_world[slot] = world
		slot_idx[slot] = idx
		if not slot_color.has(slot) or doc.faces.has(fid):
			slot_color[slot] = f.gradient.to_gradient().sample(0.5) if f.gradient != null else f.fill
	var meshes: Array[PackedVector2Array] = []
	var indices: Array[PackedInt32Array] = []
	var colors := PackedColorArray()
	var ring_fids := PackedInt32Array()
	for slot in slot_world:
		meshes.append(slot_world[slot])
		indices.append(slot_idx[slot])
		colors.append(slot_color[slot])
		ring_fids.append(slot)
	var hidden := PackedInt32Array()
	for fid in s.faces:
		hidden.append(fid)
	out["meshes"] = meshes
	out["indices"] = indices
	out["colors"] = colors
	out["ring_fids"] = ring_fids
	out["hidden"] = hidden
	out["outlines"] = outlines
	var coord: float = axis["coord"]
	var u_min: float = axis["u_min"]
	var u_max: float = axis["u_max"]
	var pad := maxf((u_max - u_min) * 0.1, 1.0)
	if bool(axis["vertical"]):
		out["axis_a"] = Vector2(coord, u_min - pad)
		out["axis_b"] = Vector2(coord, u_max + pad)
	else:
		out["axis_a"] = Vector2(u_min - pad, coord)
		out["axis_b"] = Vector2(u_max + pad, coord)
	return out


static func _blank(axis: Dictionary) -> Dictionary:
	return {
		"refusal": axis["refusal"], "coord": axis["coord"], "vertical": axis["vertical"],
		"mode": axis["mode"], "vertices": [] as Array[int], "edges": [] as Array[int],
		"faces": [] as Array[int], "spliced": 0, "paired": 0, "copied": 0, "removed": 0,
		"skipped_complex": 0, "skipped_ineligible": 0, "self_crossing": 0,
		"copy_source": {},
	}


# ---------------------------------------------------------------------------------------------
# Scope
# ---------------------------------------------------------------------------------------------

static func _scope(doc: AssetDocument, target: Dictionary) -> _Scope:
	var s := _Scope.new()
	for f_id in target.get("faces", []):
		var fid := int(f_id)
		var f := doc.faces.get_face(fid)
		if f == null or f.loop.size() < 3 or s.face_set.has(fid):
			continue
		if not _face_eligible(doc, f):
			s.skipped += 1
			s.blockers.append(fid)
			continue
		s.face_set[fid] = true
		s.faces.append(fid)
	var seen_lines: Dictionary[int, bool] = {}
	for v in target.get("vertices", []):
		for lid in doc.lines.using_vertex(int(v)):
			if seen_lines.has(lid):
				continue
			seen_lines[lid] = true
			var l := doc.lines.get_line(lid)
			if l == null or l.chain.size() < 2:
				continue
			if not _layer_eligible(doc, l.layer):
				s.skipped += 1
				continue
			s.line_set[lid] = true
			s.lines.append(lid)
	for fid in s.faces:
		for ring in doc.faces.get_face(fid).rings():
			_add_sequence(doc, s, ring, true)
	for lid in s.lines:
		_add_sequence(doc, s, doc.lines.get_line(lid).chain, false)
	for e_id in target.get("edges", []):
		var eid := int(e_id)
		if s.edges.has(eid):
			continue
		var e := doc.edges.get_edge(eid)
		if e == null or not _layer_eligible(doc, e.layer) or _edge_walked(doc, e.a, e.b):
			continue
		s.standalone.append(eid)
		s.edges[eid] = true
		s.vertices[e.a] = true
		s.vertices[e.b] = true
	return s


static func _add_sequence(doc: AssetDocument, s: _Scope, seq: PackedInt32Array, closed: bool) -> void:
	var n := seq.size()
	for i in n:
		s.vertices[int(seq[i])] = true
		if not closed and i == n - 1:
			break
		var eid := doc.edges.find_between(int(seq[i]), int(seq[(i + 1) % n]))
		if eid != -1:
			s.edges[eid] = true


## A Shape Component's geometry is addressed by id from its instances, and a Layer Component's from its
## instance trees -- Hull and FitCanvas's Simplify refuse the same set for the same reason.
static func _face_eligible(doc: AssetDocument, f: FaceData) -> bool:
	if f.component_master or f.instance_of != -1:
		return false
	return _layer_eligible(doc, f.layer)


static func _layer_eligible(doc: AssetDocument, layer_id: int) -> bool:
	return not doc.layers.is_locked(layer_id) and not ComponentOps.in_component_tree(doc, layer_id)


## Whether any face loop or Line chain in the whole document walks the side a-b.
static func _edge_walked(doc: AssetDocument, a: int, b: int) -> bool:
	for fid in doc.faces.using_vertex(a):
		for ring in doc.faces.get_face(fid).rings():
			if _adjacent_in(ring, a, b, true):
				return true
	for lid in doc.lines.using_vertex(a):
		if _adjacent_in(doc.lines.get_line(lid).chain, a, b, false):
			return true
	return false


static func _adjacent_in(seq: PackedInt32Array, a: int, b: int, closed: bool) -> bool:
	var n := seq.size()
	var last := n if closed else n - 1
	for i in last:
		var p := int(seq[i])
		var q := int(seq[(i + 1) % n])
		if (p == a and q == b) or (p == b and q == a):
			return true
	return false


# ---------------------------------------------------------------------------------------------
# Axis
# ---------------------------------------------------------------------------------------------

static func _axis(doc: AssetDocument, s: _Scope, dir: int) -> Dictionary:
	var vertical := dir == TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT or dir == TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT
	var keep_low := dir == TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT or dir == TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM
	var out := {"refusal": "", "coord": 0.0, "vertical": vertical, "keep_low": keep_low,
		"mode": AxisMode.BEST_FIT, "u_min": 0.0, "u_max": 0.0}
	if s.vertices.is_empty():
		out["refusal"] = "Nothing to mirror -- the selection is locked or a Component"
		return out
	var c_min := INF
	var c_max := -INF
	var u_min := INF
	var u_max := -INF
	for v in s.vertices:
		var p := doc.vertices.get_pos(v)
		var c := _c(p, vertical)
		var u := _u(p, vertical)
		c_min = minf(c_min, c)
		c_max = maxf(c_max, c)
		u_min = minf(u_min, u)
		u_max = maxf(u_max, u)
	out["u_min"] = u_min
	out["u_max"] = u_max
	var c_extent := c_max - c_min
	if c_extent <= EPS:
		out["refusal"] = "Nothing to mirror -- the selection has no %s" % ("width" if vertical else "height")
		return out

	var top_c := _group_center(doc, s, u_min, vertical)
	var bot_c := _group_center(doc, s, u_max, vertical)
	var apex := (top_c + bot_c) * 0.5
	var apex_ok := absf(top_c - bot_c) <= APEX_TOL and apex > c_min + EPS and apex < c_max - EPS
	var mid := (c_min + c_max) * 0.5
	var sym := _Symmetry.new(_samples(doc, s, maxf(c_extent, u_max - u_min)), vertical, c_extent,
		maxf(c_extent, u_max - u_min))

	var coord := mid
	var mode := AxisMode.BEST_FIT
	var extreme := c_max if keep_low else c_min
	var centered := minf(sym.asymmetry(mid), sym.asymmetry(apex) if apex_ok else INF)
	if _has_cut(doc, s, extreme, vertical, u_max - u_min) and centered > SYM_TOL:
		coord = extreme
		mode = AxisMode.CUT
	elif apex_ok:
		coord = apex
		mode = AxisMode.APEX
	else:
		var best := sym.asymmetry(mid)
		for cand: float in [top_c, bot_c]:
			if cand <= c_min + EPS or cand >= c_max - EPS:
				continue
			var a := sym.asymmetry(cand)
			if a < best - 1e-9:
				best = a
				coord = cand
	out["coord"] = coord
	out["mode"] = mode

	var any_keep := false
	for v in s.vertices:
		if _side(_c(doc.vertices.get_pos(v), vertical), coord, keep_low) == KEEP:
			any_keep = true
			break
	if not any_keep:
		out["refusal"] = "Nothing %s the axis to mirror" % _keep_word(vertical, keep_low)
	return out


static func _keep_word(vertical: bool, keep_low: bool) -> String:
	if vertical:
		return "left of" if keep_low else "right of"
	return "above" if keep_low else "below"


static func _c(p: Vector2, vertical: bool) -> float:
	return p.x if vertical else p.y


static func _u(p: Vector2, vertical: bool) -> float:
	return p.y if vertical else p.x


static func _side(c: float, coord: float, keep_low: bool) -> int:
	var d := c - coord
	if absf(d) <= EPS:
		return ON_AXIS
	return KEEP if (d < 0.0) == keep_low else REPLACE


## The axis-normal middle of the vertices sitting at the extreme `u_at` (a flat top counts as its
## own midpoint, a single apex as itself).
static func _group_center(doc: AssetDocument, s: _Scope, u_at: float, vertical: bool) -> float:
	var lo := INF
	var hi := -INF
	for v in s.vertices:
		var p := doc.vertices.get_pos(v)
		if absf(_u(p, vertical) - u_at) <= EPS:
			lo = minf(lo, _c(p, vertical))
			hi = maxf(hi, _c(p, vertical))
	return (lo + hi) * 0.5


## A half-drawn shape's flat cut: straight edges lying ON the replace-facing extreme line, together
## at least CUT_SPAN of the shape's extent along the axis.
static func _has_cut(doc: AssetDocument, s: _Scope, extreme: float, vertical: bool, u_extent: float) -> bool:
	if u_extent <= EPS:
		return false
	var span := 0.0
	for eid in s.edges:
		var e := doc.edges.get_edge(eid)
		if e == null or e.is_curved():
			continue
		var pa := doc.vertices.get_pos(e.a)
		var pb := doc.vertices.get_pos(e.b)
		if absf(_c(pa, vertical) - extreme) <= EPS and absf(_c(pb, vertical) - extreme) <= EPS:
			span += absf(_u(pa, vertical) - _u(pb, vertical))
	return span >= CUT_SPAN * u_extent


## The selection's boundary as evenly spaced points (curves sampled, long straight sides
## subdivided), at most MAX_SAMPLES of them -- what the symmetry score reflects and matches.
static func _samples(doc: AssetDocument, s: _Scope, extent: float) -> PackedVector2Array:
	var step := maxf(extent / 64.0, 0.05)
	var dense := PackedVector2Array()
	for fid in s.faces:
		var f := doc.faces.get_face(fid)
		dense.append_array(_densify(FaceBoundarySampler.face_polygon(doc, f), true, step))
		for hole in FaceBoundarySampler.hole_polygons(doc, f):
			dense.append_array(_densify(hole, true, step))
	for lid in s.lines:
		dense.append_array(_densify(FaceBoundarySampler.line_polyline(doc, doc.lines.get_line(lid)), false, step))
	for eid in s.standalone:
		var e := doc.edges.get_edge(eid)
		dense.append_array(_densify(FaceBoundarySampler.side(doc, e.a, e.b), false, step))
	if dense.size() <= MAX_SAMPLES:
		return dense
	var out := PackedVector2Array()
	var stride := float(dense.size()) / float(MAX_SAMPLES)
	for i in MAX_SAMPLES:
		out.append(dense[int(i * stride)])
	return out


static func _densify(pts: PackedVector2Array, closed: bool, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	if n == 0:
		return out
	var last := n if closed else n - 1
	if not closed:
		out.append(pts[n - 1])
	for i in last:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var pieces := maxi(1, ceili(a.distance_to(b) / step))
		for k in pieces:
			out.append(a.lerp(b, float(k) / float(pieces)))
	return out


## Mean distance from each reflected boundary sample to the nearest original one, as a share of the
## width -- 0 for a shape exactly symmetric about the candidate axis.
class _Symmetry extends RefCounted:
	var samples: PackedVector2Array
	var vertical: bool
	var width: float
	var cell: float
	var grid: Dictionary[Vector2i, PackedVector2Array] = {}

	func _init(p_samples: PackedVector2Array, p_vertical: bool, p_width: float, extent: float) -> void:
		samples = p_samples
		vertical = p_vertical
		width = p_width
		cell = maxf(extent / 32.0, 0.01)
		for p in samples:
			var key := _key(p)
			var bucket: PackedVector2Array = grid.get(key, PackedVector2Array())
			bucket.append(p)
			grid[key] = bucket

	func _key(p: Vector2) -> Vector2i:
		return Vector2i(floori(p.x / cell), floori(p.y / cell))

	## A sample with no match within a quarter of the width counts as that far off -- enough headroom
	## over SYM_TOL for the threshold, and the ring search below stops at it.
	func asymmetry(coord: float) -> float:
		if samples.is_empty() or width <= 0.0:
			return INF
		var cap := maxf(cell * 2.0, width * 0.25)
		var rings := ceili(cap / cell)
		var total := 0.0
		for p in samples:
			var r := Vector2(2.0 * coord - p.x, p.y) if vertical else Vector2(p.x, 2.0 * coord - p.y)
			var k := _key(r)
			var best := cap
			for ring in rings + 1:
				if float(ring - 1) * cell >= best:
					break  # every point in this ring or beyond is farther than the best already found
				for dx in range(-ring, ring + 1):
					for dy in range(-ring, ring + 1):
						if maxi(absi(dx), absi(dy)) != ring:
							continue
						var bucket: PackedVector2Array = grid.get(k + Vector2i(dx, dy), PackedVector2Array())
						for q in bucket:
							best = minf(best, r.distance_to(q))
			total += best
		return total / float(samples.size()) / width


# ---------------------------------------------------------------------------------------------
# The mirror itself
# ---------------------------------------------------------------------------------------------

## One `mirror` call's working state.
class _Mirror extends RefCounted:
	## How a spliced run meets the axis at one end (see `_bracket`). NONE: a Line's free end.
	const _BR_NONE := 0
	const _BR_AXIS := 1
	const _BR_BRIDGE := 2
	const _BR_SPLIT := 3

	var doc: AssetDocument
	var s: ShapeMirror._Scope
	var coord: float
	var axis2: float
	var vertical: bool
	var keep_low: bool
	var cls: Dictionary[int, int] = {}
	var mir: Dictionary[int, int] = {}  # KEEP vertex -> its image
	var twin: Dictionary[int, int] = {}  # ON_AXIS vertex -> its own copy, for a whole-part copy only
	var twin_needed: Dictionary[int, bool] = {}
	var bridge_r: Dictionary[int, int] = {}  # KEEP vertex -> the REPLACE vertex its bridge edge reaches
	var bridge_edges: Array[int] = []
	var split_mid: Dictionary[Vector2i, int] = {}  # {min, max} of a split side's ends -> its on-axis vertex
	var pool: Dictionary[Vector2i, PackedInt32Array] = {}
	var claimed: Dictionary[int, bool] = {}
	var minted: Array[int] = []
	# [src_from, src_to, dst_from, dst_to, fallback layer, standalone?]: a side of a mirrored run,
	# whose edge takes the source side's curve reflected (a standalone one is also kept by _cleanup).
	var mirrored_sides: Array[PackedInt32Array] = []
	var keep_standalone: Dictionary[int, bool] = {}
	var rewritten: Array[int] = []  # spliced and paired faces
	var copies: Array[int] = []  # faces minted as whole-part copies
	var touched_lines: Array[int] = []  # spliced, paired and minted Lines

	func _init(p_doc: AssetDocument, p_scope: ShapeMirror._Scope, axis: Dictionary) -> void:
		doc = p_doc
		s = p_scope
		coord = axis["coord"]
		axis2 = 2.0 * coord
		vertical = axis["vertical"]
		keep_low = axis["keep_low"]

	func run(out: Dictionary) -> void:
		for v in s.vertices:
			cls[v] = ShapeMirror._side(ShapeMirror._c(doc.vertices.get_pos(v), vertical), coord, keep_low)
		_find_bridges()

		# Planned on the untouched loops; only a SPLICE's own bracket sides are then split at the axis,
		# so a face skipped as too complex is left exactly as it was.
		var splices: Array[Dictionary] = []
		var extends_f: Array[Dictionary] = []
		var keep_faces: Array[int] = []
		var replace_faces: Array[int] = []
		for fid in s.faces:
			var plan := _plan_face(fid)
			plan["id"] = fid
			_sort_plan(plan, splices, extends_f, keep_faces, replace_faces, out)
		var line_splices: Array[Dictionary] = []
		var extends_l: Array[Dictionary] = []
		var keep_lines: Array[int] = []
		var replace_lines: Array[int] = []
		for lid in s.lines:
			var plan := _plan_sequence(doc.lines.get_line(lid).chain, false)
			plan["id"] = lid
			_sort_plan(plan, line_splices, extends_l, keep_lines, replace_lines, out)

		# A part that only TOUCHES the axis (keep side + on-axis, nothing across it) is either a half
		# to complete -- or one half of a pair whose other half is already there (a Split's halves, a
		# compound's pieces around a hole). Its counterpart decides: paired, it is mirrored whole onto
		# that part; unpaired, it is extended across the axis.
		var face_pairs := _pair(_with_extends(keep_faces, extends_f), replace_faces, true)
		var line_pairs := _pair(_with_extends(keep_lines, extends_l), replace_lines, false)
		keep_faces = _unblocked(keep_faces, face_pairs, out)
		extends_f = _unblocked_plans(extends_f, face_pairs, out)
		_settle_extends(extends_f, face_pairs, keep_faces, splices)
		_settle_extends(extends_l, line_pairs, keep_lines, line_splices)
		splices = _resolve_brackets(splices, out)
		line_splices = _resolve_brackets(line_splices, out)
		_mark_twins(keep_faces, keep_lines)

		# A replace-side part with nothing mirrored onto it goes first, so its vertices never reach
		# the reuse pool and a compound's primary is already handed on before a copy joins it.
		var paired_r: Dictionary[int, bool] = {}
		for k in face_pairs:
			paired_r[int(face_pairs[k])] = true
		var doomed: Array[int] = []
		for fid in replace_faces:
			if not paired_r.has(fid):
				doomed.append(fid)
		if not doomed.is_empty():
			TopologyOps.delete_parts(doc, doomed)
		var removed := doomed.size()
		var paired_rl: Dictionary[int, bool] = {}
		for k in line_pairs:
			paired_rl[int(line_pairs[k])] = true
		for lid in replace_lines:
			if not paired_rl.has(lid):
				doc.lines.remove(lid)
				removed += 1
		out["removed"] = removed

		_build_pool()
		_claim_bridges()

		for plan in splices:
			_splice_face(plan)
		for plan in line_splices:
			_splice_line(plan)
		for kf in keep_faces:
			if face_pairs.has(kf):
				_rewrite_paired_face(kf, int(face_pairs[kf]))
			else:
				_copy_face(kf, out)
		for kl in keep_lines:
			if line_pairs.has(kl):
				_rewrite_paired_line(kl, int(line_pairs[kl]))
			else:
				_copy_line(kl)
		_mirror_standalone()
		_emit_sides()
		_cleanup()

		out["spliced"] = splices.size() + line_splices.size()
		out["paired"] = face_pairs.size() + line_pairs.size()
		out["copied"] = copies.size()
		_collect(out)

	func _sort_plan(plan: Dictionary, splices: Array[Dictionary], grow: Array[Dictionary],
			keeps: Array[int], replaces: Array[int], out: Dictionary) -> void:
		var kind: int = plan["kind"]
		if kind == ShapeMirror._Plan.SPLICE:
			if bool(plan["extend"]):
				grow.append(plan)
			else:
				splices.append(plan)
		elif kind == ShapeMirror._Plan.WHOLE_KEEP:
			keeps.append(int(plan["id"]))
		elif kind == ShapeMirror._Plan.WHOLE_REPLACE:
			replaces.append(int(plan["id"]))
		elif kind == ShapeMirror._Plan.COMPLEX:
			out["skipped_complex"] = int(out["skipped_complex"]) + 1

	## `keeps` minus every UNPAIRED face whose image would land on a blocker (see _Scope.blockers),
	## each counted as left alone.
	func _unblocked(keeps: Array[int], pairs: Dictionary, out: Dictionary) -> Array[int]:
		var kept: Array[int] = []
		for fid in keeps:
			if pairs.has(fid) or not _lands_on_blocker(fid):
				kept.append(fid)
			else:
				out["skipped_ineligible"] = int(out["skipped_ineligible"]) + 1
		return kept

	func _unblocked_plans(plans: Array[Dictionary], pairs: Dictionary, out: Dictionary) -> Array[Dictionary]:
		var kept: Array[Dictionary] = []
		for plan in plans:
			var fid := int(plan["id"])
			if pairs.has(fid) or not _lands_on_blocker(fid):
				kept.append(plan)
			else:
				out["skipped_ineligible"] = int(out["skipped_ineligible"]) + 1
		return kept

	## Only a blocker wholly on the replace side counts: a locked body the whole selection sits on
	## spans the axis, and every part's image lands inside it.
	func _lands_on_blocker(fid: int) -> bool:
		if s.blockers.is_empty():
			return false
		var img := _mirror_rect(_seq_rect(doc.faces.get_face(fid).loop))
		for bid in s.blockers:
			var loop := doc.faces.get_face(bid).loop
			var across := true
			for v in loop:
				if ShapeMirror._side(ShapeMirror._c(doc.vertices.get_pos(int(v)), vertical), coord, keep_low) == ShapeMirror.KEEP:
					across = false
					break
			if across and _iou(img, _seq_rect(loop)) > 0.0:
				return true
		return false

	static func _with_extends(keeps: Array[int], grow: Array[Dictionary]) -> Array[int]:
		var out: Array[int] = keeps.duplicate()
		for plan in grow:
			out.append(int(plan["id"]))
		return out

	static func _settle_extends(grow: Array[Dictionary], pairs: Dictionary, keeps: Array[int],
			splices: Array[Dictionary]) -> void:
		for plan in grow:
			if pairs.has(int(plan["id"])):
				keeps.append(int(plan["id"]))
			else:
				splices.append(plan)

	# --- Crossings --------------------------------------------------------------------------------

	## A KEEP -> REPLACE side whose REPLACE end already sits at its KEEP end's image is a BRIDGE: kept
	## (made symmetric once a splice uses it) instead of split. Every other such side is a SPLIT
	## candidate, cut at the axis only if a splice brackets on it.
	func _find_bridges() -> void:
		for eid in s.edges:
			var e := doc.edges.get_edge(eid)
			if e == null:
				continue
			var ca: int = cls.get(e.a, -1)
			var cb: int = cls.get(e.b, -1)
			if not ((ca == ShapeMirror.KEEP and cb == ShapeMirror.REPLACE) or (ca == ShapeMirror.REPLACE and cb == ShapeMirror.KEEP)):
				continue
			var k := e.a if ca == ShapeMirror.KEEP else e.b
			var r := e.b if ca == ShapeMirror.KEEP else e.a
			if not bridge_r.has(k) and doc.vertices.get_pos(r).distance_to(_reflect(doc.vertices.get_pos(k))) <= ShapeMirror.EPS:
				bridge_r[k] = r
				bridge_edges.append(eid)

	## Turns each plan's bracket descriptors into vertices: an ON_AXIS bracket is itself, a SPLIT one
	## the new on-axis vertex its side is cut at, a BRIDGE -1 (the image of the run's end closes the
	## loop there). A plan whose side will not split (no crossing found) is dropped as COMPLEX.
	func _resolve_brackets(plans: Array[Dictionary], out: Dictionary) -> Array[Dictionary]:
		var kept: Array[Dictionary] = []
		for plan in plans:
			var ok := _resolve_ends(plan)
			for hole: Dictionary in plan.get("holes", []):
				if int(hole["kind"]) == ShapeMirror._Plan.SPLICE:
					ok = _resolve_ends(hole) and ok
			if ok:
				kept.append(plan)
			else:
				out["skipped_complex"] = int(out["skipped_complex"]) + 1
		return kept

	## `plan`'s two brackets as vertices (`prev_a` / `next_a`); false when a side would not split.
	func _resolve_ends(plan: Dictionary) -> bool:
		var run: Array[int] = plan["run"]
		var ok := true
		for end: String in ["prev", "next"]:
			var br: Dictionary = plan[end]
			var kind: int = br["kind"]
			var k := run[0] if end == "prev" else run[run.size() - 1]
			var v := -1
			if kind == _BR_AXIS:
				v = int(br["v"])
			elif kind == _BR_SPLIT:
				v = _split_bracket(k, int(br["v"]))
				ok = ok and v != -1
			plan[end + "_a"] = v
		return ok

	## The on-axis vertex the side k-r is cut at (the same one for every plan bracketing on it), or -1.
	func _split_bracket(k: int, r: int) -> int:
		var key := Vector2i(mini(k, r), maxi(k, r))
		if split_mid.has(key):
			return split_mid[key]
		var eid := doc.edges.find_between(k, r)
		var mid := _split_at_axis(eid, doc.edges.get_edge(eid).a == k) if eid != -1 else -1
		split_mid[key] = mid
		return mid

	func _walked_outside(a: int, b: int) -> bool:
		for fid in doc.faces.using_vertex(a):
			if s.face_set.has(fid):
				continue
			for ring in doc.faces.get_face(fid).rings():
				if ShapeMirror._adjacent_in(ring, a, b, true):
					return true
		for lid in doc.lines.using_vertex(a):
			if not s.line_set.has(lid) and ShapeMirror._adjacent_in(doc.lines.get_line(lid).chain, a, b, false):
				return true
		return false

	## Splits edge `eid` at its axis crossing nearest the KEEP end -- the kept half is the exact
	## sub-curve (de Casteljau), and the new vertex sits exactly ON the axis.
	func _split_at_axis(eid: int, keep_is_a: bool) -> int:
		var e := doc.edges.get_edge(eid)
		var pa := doc.vertices.get_pos(e.a)
		var pb := doc.vertices.get_pos(e.b)
		var t := _crossing_t(e, pa, pb, keep_is_a)
		if t <= 0.0 or t >= 1.0:
			return -1
		var halves := e.subdivide(pa, pb, t)
		var split: Vector2 = halves["split"]
		if vertical:
			split.x = coord
		else:
			split.y = coord
		var curves: Array[PackedVector2Array] = [
			_abs_cubic(halves["curve_a"], pa, split), _abs_cubic(halves["curve_b"], split, pb)]
		var a := e.a
		var b := e.b
		var mids := TopologyOps.split_edge_exact(doc, a, b, PackedVector2Array([split]), curves)
		if mids.is_empty():
			return -1
		var mid := int(mids[0])
		cls[mid] = ShapeMirror.ON_AXIS
		s.vertices[mid] = true
		s.edges.erase(eid)
		var e1 := doc.edges.find_between(a, mid)
		var e2 := doc.edges.find_between(mid, b)
		s.edges[e1] = true
		s.edges[e2] = true
		var si := s.standalone.find(eid)
		if si != -1:
			s.standalone.remove_at(si)
			s.standalone.append(e1)
			s.standalone.append(e2)
		return mid

	func _crossing_t(e: EdgeData, pa: Vector2, pb: Vector2, from_a: bool) -> float:
		var fa := ShapeMirror._c(pa, vertical) - coord
		var fb := ShapeMirror._c(pb, vertical) - coord
		if not e.is_curved():
			return fa / (fa - fb) if not is_equal_approx(fa, fb) else -1.0
		var ts := PackedFloat32Array()
		var fs := PackedFloat32Array()
		for i in ShapeMirror.ROOT_SAMPLES + 1:
			var t := float(i) / float(ShapeMirror.ROOT_SAMPLES)
			ts.append(t)
			fs.append(ShapeMirror._c(_point(e, pa, pb, t), vertical) - coord)
		var lo := -1
		if from_a:
			for i in ShapeMirror.ROOT_SAMPLES:
				if fs[i] * fs[i + 1] <= 0.0:
					lo = i
					break
		else:
			for i in range(ShapeMirror.ROOT_SAMPLES - 1, -1, -1):
				if fs[i] * fs[i + 1] <= 0.0:
					lo = i
					break
		if lo == -1:
			return -1.0
		var t0: float = ts[lo]
		var t1: float = ts[lo + 1]
		var f0: float = fs[lo]
		for _i in ShapeMirror.ROOT_ITERS:
			var tm := (t0 + t1) * 0.5
			var fm := ShapeMirror._c(_point(e, pa, pb, tm), vertical) - coord
			if (fm <= 0.0) == (f0 <= 0.0):
				t0 = tm
				f0 = fm
			else:
				t1 = tm
		return (t0 + t1) * 0.5

	static func _point(e: EdgeData, pa: Vector2, pb: Vector2, t: float) -> Vector2:
		var c := e.abs_controls(pa, pb)
		if c.size() == 1:
			return Bezier.quad_point(pa, c[0], pb, t)
		if c.size() == 2:
			return Bezier.cubic_point(pa, c[0], c[1], pb, t)
		return pa.lerp(pb, t)

	## A `subdivide` half as the absolute cubic split_edge_exact takes (a QUAD half elevated
	## exactly; a straight one with its controls on its ends, which split_edge_exact stores STRAIGHT).
	static func _abs_cubic(half: Dictionary, p0: Vector2, p1: Vector2) -> PackedVector2Array:
		var cp1: Vector2 = half["cp1"]
		var cp2: Vector2 = half["cp2"]
		match int(half["curve"]):
			EdgeData.CurveKind.QUAD:
				var q := (p0 + p1) * 0.5 + cp1
				return PackedVector2Array([p0, p0 + (q - p0) * (2.0 / 3.0), p1 + (q - p1) * (2.0 / 3.0), p1])
			EdgeData.CurveKind.CUBIC:
				return PackedVector2Array([p0, p0 + cp1, p1 + cp2, p1])
		return PackedVector2Array([p0, p0, p1, p1])

	# --- Planning ---------------------------------------------------------------------------------

	## What happens to one face loop (`closed`) or Line chain: {kind} plus, for a SPLICE, the KEEP
	## `run` (walk order) and its two bracket descriptors `prev`/`next` ({kind: _BR_*, v}: the vertex
	## just outside the run on that side -- on the axis, a bridge's far end, or the far end of a side
	## to split). A Line's run always starts at the chain's free end, so it has only a `next`.
	## A face's plan: its outer ring's, and -- when that ring is SPLICED -- every hole ring's under `"holes"` (each a
	## plan of its own with a `"slot"`). The holes follow the outer: a hole wholly on the keep side is kept and
	## imaged, one wholly on the replace side is dropped (the keep side's image stands in for it), one crossing the
	## axis is spliced like the outer. A hole that only touches the axis at a point, or one that cannot be planned,
	## makes the whole face COMPLEX (skipped untouched). A face copied, paired or deleted whole needs no hole plans.
	func _plan_face(fid: int) -> Dictionary:
		var f := doc.faces.get_face(fid)
		var plan := _plan_sequence(f.loop, true)
		if f.holes.is_empty() or int(plan["kind"]) != ShapeMirror._Plan.SPLICE:
			return plan
		var holes: Array[Dictionary] = []
		for k in f.holes.size():
			var hp := _plan_sequence(f.holes[k], true)
			var kind := int(hp["kind"])
			if kind == ShapeMirror._Plan.COMPLEX or kind == ShapeMirror._Plan.UNTOUCHED:
				return {"kind": ShapeMirror._Plan.COMPLEX}
			if kind == ShapeMirror._Plan.WHOLE_KEEP and _touches_axis(f.holes[k]):
				return {"kind": ShapeMirror._Plan.COMPLEX}
			hp["slot"] = k + 1
			holes.append(hp)
		plan["holes"] = holes
		return plan

	func _touches_axis(ring: PackedInt32Array) -> bool:
		for v in ring:
			if cls.get(int(v), -1) == ShapeMirror.ON_AXIS:
				return true
		return false

	func _plan_sequence(seq: PackedInt32Array, closed: bool) -> Dictionary:
		var n := seq.size()
		var c: Array[int] = []
		var has_k := false
		var has_r := false
		for v in seq:
			var k: int = cls.get(int(v), ShapeMirror.ON_AXIS)
			c.append(k)
			has_k = has_k or k == ShapeMirror.KEEP
			has_r = has_r or k == ShapeMirror.REPLACE
		if not has_k:
			return {"kind": ShapeMirror._Plan.WHOLE_REPLACE if has_r else ShapeMirror._Plan.UNTOUCHED}
		if not has_r and not c.has(ShapeMirror.ON_AXIS):
			return {"kind": ShapeMirror._Plan.WHOLE_KEEP}
		var starts: Array[int] = []
		for i in n:
			var before := c[(i - 1 + n) % n] if closed else (c[i - 1] if i > 0 else -1)
			if c[i] == ShapeMirror.KEEP and before != ShapeMirror.KEEP:
				starts.append(i)
		if starts.size() != 1:
			return {"kind": ShapeMirror._Plan.COMPLEX}
		var run: Array[int] = []
		var j := starts[0]
		while c[j] == ShapeMirror.KEEP and run.size() < n:
			run.append(int(seq[j]))
			j = (j + 1) % n if closed else j + 1
			if not closed and j >= n:
				break
		if closed:
			var prev := int(seq[(starts[0] - 1 + n) % n])
			var next := int(seq[j])
			if prev == next and cls[prev] == ShapeMirror.ON_AXIS:
				# Only one vertex outside the run: a part that just touches the axis -- its image is a
				# separate part, not a spliced half.
				return {"kind": ShapeMirror._Plan.WHOLE_KEEP}
			var pb := _bracket(prev, run[0])
			var nb := _bracket(next, run[run.size() - 1])
			if pb.is_empty() or nb.is_empty():
				return {"kind": ShapeMirror._Plan.COMPLEX}
			var ends := (0 if int(pb["kind"]) == _BR_BRIDGE else 1) + (0 if int(nb["kind"]) == _BR_BRIDGE else 1)
			if run.size() * 2 + ends < 3:
				return {"kind": ShapeMirror._Plan.COMPLEX}
			return {"kind": ShapeMirror._Plan.SPLICE, "run": run, "prev": pb, "next": nb, "extend": not has_r}
		# Open chain: the run must reach one free end and meet the axis at its other end.
		var at_start := starts[0] == 0
		var at_end := j >= n
		if at_start == at_end:
			return {"kind": ShapeMirror._Plan.COMPLEX}
		var boundary := int(seq[j]) if at_start else int(seq[starts[0] - 1])
		if not at_start:
			run.reverse()
		var lb := _bracket(boundary, run[run.size() - 1])
		if lb.is_empty():
			return {"kind": ShapeMirror._Plan.COMPLEX}
		return {"kind": ShapeMirror._Plan.SPLICE, "run": run, "prev": {"kind": _BR_NONE, "v": -1}, "next": lb, "extend": not has_r}

	## How run end `k` meets the axis through its neighbour `b`: `b` is ON it, or `b` is a REPLACE
	## vertex reached by a bridge or by a side that can be split at the axis (one no geometry outside
	## the selection walks). {} when neither.
	func _bracket(b: int, k: int) -> Dictionary:
		var cb: int = cls.get(b, -1)
		if cb == ShapeMirror.ON_AXIS:
			return {"kind": _BR_AXIS, "v": b}
		if cb != ShapeMirror.REPLACE:
			return {}
		if int(bridge_r.get(k, -1)) == b:
			return {"kind": _BR_BRIDGE, "v": b}
		var eid := doc.edges.find_between(k, b)
		if eid == -1 or not s.edges.has(eid) or _walked_outside(k, b):
			return {}
		return {"kind": _BR_SPLIT, "v": b}

	## Greedy one-to-one pairing of keep-side parts with replace-side parts, by the IoU of the keep
	## part's mirrored bbox against the replace part's bbox, best overlap first. keep id -> replace id.
	func _pair(keeps: Array[int], replaces: Array[int], faces: bool) -> Dictionary:
		var out: Dictionary = {}
		if keeps.is_empty() or replaces.is_empty():
			return out
		var cands: Array[Array] = []
		for k in keeps:
			var kb := _mirror_rect(_seq_rect(_seq(k, faces)))
			for r in replaces:
				var iou := _iou(kb, _seq_rect(_seq(r, faces)))
				if iou > 0.0:
					cands.append([iou, k, r])
		cands.sort_custom(func(x: Array, y: Array) -> bool:
			if float(x[0]) != float(y[0]):
				return float(x[0]) > float(y[0])
			return int(x[1]) * 100003 + int(x[2]) < int(y[1]) * 100003 + int(y[2]))
		var used_r: Dictionary[int, bool] = {}
		for cand in cands:
			var k := int(cand[1])
			var r := int(cand[2])
			if out.has(k) or used_r.has(r):
				continue
			out[k] = r
			used_r[r] = true
		return out

	func _seq(id: int, faces: bool) -> PackedInt32Array:
		return doc.faces.get_face(id).loop if faces else doc.lines.get_line(id).chain

	func _seq_rect(seq: PackedInt32Array) -> Rect2:
		var r := Rect2(doc.vertices.get_pos(int(seq[0])), Vector2.ZERO)
		for v in seq:
			r = r.expand(doc.vertices.get_pos(int(v)))
		return r.grow(ShapeMirror.PAIR_GROW)

	func _mirror_rect(r: Rect2) -> Rect2:
		var a := _reflect(r.position)
		var b := _reflect(r.end)
		return Rect2(a, Vector2.ZERO).expand(b)

	static func _iou(a: Rect2, b: Rect2) -> float:
		var inter := a.intersection(b)
		var ia := inter.get_area()
		if ia <= 0.0:
			return 0.0
		return ia / (a.get_area() + b.get_area() - ia)

	## An ON_AXIS vertex of a copied part gets a TWIN only when every face and Line using it is itself
	## copied: two separate parts meeting at the axis (a Split's halves, a compound's pieces) share no
	## vertex id. One also used by a spliced face stays shared, exactly as on the keep side.
	func _mark_twins(keep_faces: Array[int], keep_lines: Array[int]) -> void:
		var src_f: Dictionary[int, bool] = {}
		for fid in keep_faces:
			src_f[fid] = true
		var src_l: Dictionary[int, bool] = {}
		for lid in keep_lines:
			src_l[lid] = true
		var seqs: Array[PackedInt32Array] = []
		for fid in keep_faces:
			seqs.append(doc.faces.get_face(fid).loop)
		for lid in keep_lines:
			seqs.append(doc.lines.get_line(lid).chain)
		for seq in seqs:
			for v in seq:
				var vid := int(v)
				if cls.get(vid, -1) != ShapeMirror.ON_AXIS or twin_needed.has(vid):
					continue
				var only_copies := true
				for fid in doc.faces.using_vertex(vid):
					only_copies = only_copies and src_f.has(fid)
				for lid in doc.lines.using_vertex(vid):
					only_copies = only_copies and src_l.has(lid)
				twin_needed[vid] = only_copies

	# --- Images -----------------------------------------------------------------------------------

	## Replace-side vertices of the selection that nothing outside it uses: the only ones an image
	## may reuse (keeping their ids, so mirroring an already-symmetric shape changes nothing).
	func _build_pool() -> void:
		for v in s.vertices:
			if not doc.vertices.has(v) or cls.get(v, -1) == ShapeMirror.KEEP:
				continue
			var outside := false
			for fid in doc.faces.using_vertex(v):
				outside = outside or not s.face_set.has(fid)
			for lid in doc.lines.using_vertex(v):
				outside = outside or not s.line_set.has(lid)
			if outside:
				continue
			var key := _pool_key(doc.vertices.get_pos(v))
			var bucket: PackedInt32Array = pool.get(key, PackedInt32Array())
			bucket.append(v)
			pool[key] = bucket

	static func _pool_key(p: Vector2) -> Vector2i:
		return Vector2i(roundi(p.x * 100.0), roundi(p.y * 100.0))

	## An unclaimed pool vertex within EPS of `p` (not `exclude`), preferring ids in `prefer`; -1 if none.
	func _take(p: Vector2, exclude: int, prefer: PackedInt32Array) -> int:
		var k := _pool_key(p)
		var fallback := -1
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var bucket: PackedInt32Array = pool.get(k + Vector2i(dx, dy), PackedInt32Array())
				for v in bucket:
					if v == exclude or claimed.has(v) or not doc.vertices.has(v):
						continue
					if doc.vertices.get_pos(v).distance_to(p) > ShapeMirror.EPS:
						continue
					if prefer.has(v):
						return v
					if fallback == -1:
						fallback = v
		return fallback

	func _claim(v: int, p: Vector2, source: int) -> int:
		claimed[v] = true
		doc.vertices.set_pos(v, p)
		_copy_color(source, v)
		return v

	func _mint(p: Vector2, source: int) -> int:
		var v := doc.vertices.add(p)
		minted.append(v)
		_copy_color(source, v)
		return v

	func _copy_color(source: int, v: int) -> void:
		if doc.vertices.has_color(source):
			doc.vertices.set_color(v, doc.vertices.get_color(source))
		else:
			doc.vertices.clear_color(v)

	## The bridge partner IS its keep vertex's image -- claimed up front, before any other image could
	## take it, and snapped onto the exact image position so the bridge is exactly symmetric.
	func _claim_bridges() -> void:
		for k in bridge_r:
			var r: int = bridge_r[k]
			if not doc.vertices.has(r) or claimed.has(r):
				continue
			mir[k] = _claim(r, _reflect(doc.vertices.get_pos(k)), k)

	## Makes the bridge from keep vertex `k` to its image symmetric -- only for a bridge a splice
	## actually keeps, so a face skipped as too complex is left exactly as it was.
	func _use_bridge(k: int) -> void:
		var eid := doc.edges.find_between(k, image(k))
		if eid != -1:
			_symmetrize_bridge(eid)

	## `k`'s image: a KEEP vertex maps to one image vertex (the same one for every face using it).
	func image(k: int) -> int:
		if mir.has(k):
			return mir[k]
		var p := _reflect(doc.vertices.get_pos(k))
		var v := _take(p, k, PackedInt32Array())
		mir[k] = _claim(v, p, k) if v != -1 else _mint(p, k)
		return mir[k]

	## The image of `v` when a WHOLE part is mirrored: an ON_AXIS vertex maps to itself or, when only
	## copied parts use it, to its twin (reusing the paired part's own vertex there, `prefer`).
	func copy_image(v: int, prefer: PackedInt32Array) -> int:
		if cls.get(v, -1) != ShapeMirror.ON_AXIS:
			return image(v)
		if not bool(twin_needed.get(v, false)):
			return v
		if twin.has(v):
			return twin[v]
		var p := doc.vertices.get_pos(v)
		var t := _take(p, v, prefer)
		twin[v] = _claim(t, p, v) if t != -1 else _mint(p, v)
		return twin[v]

	func _reflect(p: Vector2) -> Vector2:
		if vertical:
			return Vector2(_clean(axis2 - p.x), p.y)
		return Vector2(p.x, _clean(axis2 - p.y))

	## Float noise off: a reflection of a 0.01-grid coordinate about a 0.01-grid axis lands back on
	## that grid exactly (a coordinate off it -- an exact curve junction -- is left alone).
	static func _clean(x: float) -> float:
		var r := roundf(x * 100.0) / 100.0
		return r if absf(r - x) < 1e-4 else x

	# --- Rewrites ---------------------------------------------------------------------------------

	func _splice_face(plan: Dictionary) -> void:
		var fid: int = plan["id"]
		var f := doc.faces.get_face(fid)
		var old_holes := f.holes.duplicate()
		var loop := _spliced_ring(plan, f.layer)
		doc.faces.set_loop(fid, _rotated(loop, int(f.loop[0])))
		if not plan.has("holes"):
			rewritten.append(fid)
			return
		var holes: Array[PackedInt32Array] = []
		var imaged: Array[PackedInt32Array] = []
		for hp: Dictionary in plan["holes"]:
			var ring: PackedInt32Array = old_holes[int(hp["slot"]) - 1]
			var kind := int(hp["kind"])
			if kind == ShapeMirror._Plan.SPLICE:
				holes.append(_rotated(_spliced_ring(hp, f.layer), int(ring[0])))
			elif kind == ShapeMirror._Plan.WHOLE_KEEP:
				holes.append(ring)
				imaged.append(_image_sequence(ring, true, PackedInt32Array(), f.layer))
		holes.append_array(imaged)
		doc.faces.set_holes(fid, holes)
		rewritten.append(fid)

	## The ring a SPLICE plan makes: its kept run plus the mirror image of that run (the brackets close it at the axis).
	func _spliced_ring(plan: Dictionary, layer: int) -> PackedInt32Array:
		var run: Array[int] = plan["run"]
		var prev_a: int = plan["prev_a"]
		var next_a: int = plan["next_a"]
		var loop := PackedInt32Array()
		if prev_a != -1:
			loop.append(prev_a)
		for v in run:
			loop.append(v)
		if next_a != -1:
			loop.append(next_a)
		var src := PackedInt32Array()
		var dst := PackedInt32Array()
		if next_a != -1:
			src.append(next_a)
			dst.append(next_a)
		for i in range(run.size() - 1, -1, -1):
			src.append(run[i])
			var m := image(run[i])
			dst.append(m)
			loop.append(m)
		if prev_a != -1:
			src.append(prev_a)
			dst.append(prev_a)
		else:
			_use_bridge(run[0])
		if next_a == -1:
			_use_bridge(run[run.size() - 1])
		_note_run(src, dst, layer)
		return loop

	func _splice_line(plan: Dictionary) -> void:
		var lid: int = plan["id"]
		var l := doc.lines.get_line(lid)
		var run: Array[int] = plan["run"]
		var next_a: int = plan["next_a"]
		var chain := PackedInt32Array()
		for v in run:
			chain.append(v)
		var src := PackedInt32Array()
		var dst := PackedInt32Array()
		if next_a != -1:
			chain.append(next_a)
			src.append(next_a)
			dst.append(next_a)
		else:
			_use_bridge(run[run.size() - 1])
		for i in range(run.size() - 1, -1, -1):
			src.append(run[i])
			var m := image(run[i])
			dst.append(m)
			chain.append(m)
		_note_run(src, dst, l.layer)
		doc.lines.set_chain(lid, chain)
		touched_lines.append(lid)

	## A whole keep-side part's mirror image as a vertex sequence (a loop reversed back to the
	## canonical winding a reflection flips), with its sides noted for curve copying.
	func _image_sequence(seq: PackedInt32Array, closed: bool, prefer: PackedInt32Array, layer: int) -> PackedInt32Array:
		var src := PackedInt32Array()
		var dst := PackedInt32Array()
		for v in seq:
			src.append(int(v))
			dst.append(copy_image(int(v), prefer))
		if closed:
			src.append(int(seq[0]))
			dst.append(dst[0])
		_note_run(src, dst, layer)
		if closed:
			dst.resize(dst.size() - 1)
			dst.reverse()
		return dst

	func _rewrite_paired_face(kf: int, rf: int) -> void:
		var k := doc.faces.get_face(kf)
		var r := doc.faces.get_face(rf)
		var loop := _image_sequence(k.loop, true, r.loop, k.layer)
		var prefer := PackedInt32Array()
		for ring in r.holes:
			prefer.append_array(ring)
		var holes: Array[PackedInt32Array] = []
		for ring in k.holes:
			holes.append(_image_sequence(ring, true, prefer, k.layer))
		doc.faces.set_loop(rf, _rotated(loop, int(r.loop[0])))
		doc.faces.set_holes(rf, holes)
		rewritten.append(rf)

	func _rewrite_paired_line(kl: int, rl: int) -> void:
		var k := doc.lines.get_line(kl)
		var r := doc.lines.get_line(rl)
		doc.lines.set_chain(rl, _image_sequence(k.chain, false, r.chain, k.layer))
		touched_lines.append(rl)

	## A new face mirroring keep-side face `kf`: its paint, outline and pattern, its gradient axis
	## reflected, joining its compound (a part has no row of its own) or, standing alone, taking the
	## opposite side tag / directional name the way a directional duplicate does.
	func _copy_face(kf: int, out: Dictionary) -> void:
		var k := doc.faces.get_face(kf)
		var loop := _image_sequence(k.loop, true, PackedInt32Array(), k.layer)
		var nid := doc.faces.add(loop, k.layer, k.fill)
		if k.has_holes():
			var holes: Array[PackedInt32Array] = []
			for ring in k.holes:
				holes.append(_image_sequence(ring, true, PackedInt32Array(), k.layer))
			doc.faces.set_holes(nid, holes)
		var n := doc.faces.get_face(nid)
		n.hidden = k.hidden
		n.pattern_recipe = k.pattern_recipe
		n.tint_target = k.tint_target
		n.layer_outline_excluded = k.layer_outline_excluded
		if k.gradient != null:
			var g := k.gradient.clone()
			g.p0 = _reflect(g.p0)
			g.p1 = _reflect(g.p1)
			doc.faces.set_gradient(nid, g)
		if k.has_outline():
			doc.faces.set_outline(nid, k.outline_width, k.outline_color, k.outline_align, k.outline_join)
		if TopologyOps.is_compound_member(doc, kf):
			n.part_of = TopologyOps.compound_primary(doc, kf)
		else:
			n.side = TopologyOps.opposite_side_h(k.side) if vertical else k.side
			n.side_v = k.side_v if vertical else TopologyOps.opposite_side_v(k.side_v)
			n.side_r = k.side_r
			n.use_parent_name = k.use_parent_name
			var name := k.name
			if vertical and k.side == "" and k.side_v == "" and k.side_r == "":
				var flipped := TopologyOps.opposite_directional_name(k.name)
				if flipped != "":
					name = flipped
			n.name = TopologyOps.dedupe_shape_sibling_name(doc, k.layer, nid, name)
		doc.faces.place_behind(nid, kf)
		copies.append(nid)
		(out["copy_source"] as Dictionary)[nid] = kf

	func _copy_line(kl: int) -> void:
		var k := doc.lines.get_line(kl)
		var chain := _image_sequence(k.chain, false, PackedInt32Array(), k.layer)
		var nid := doc.lines.add(chain, k.layer)
		var n := doc.lines.get_line(nid)
		n.hidden = k.hidden
		n.outline_width = k.outline_width
		n.outline_color = k.outline_color
		n.outline_join = k.outline_join
		n.outline_cap = k.outline_cap
		var flipped := TopologyOps.opposite_directional_name(k.name) if vertical else ""
		n.name = flipped if flipped != "" else k.name
		touched_lines.append(nid)

	## Standalone edges (walked by no face or Line): a keep-side one is mirrored, a replace-side one
	## dropped, a bridge or an on-axis one kept.
	func _mirror_standalone() -> void:
		# A side crossing the axis is cut there first; its keep half is then mirrored like any other.
		for eid in s.standalone.duplicate():
			var e := doc.edges.get_edge(eid)
			if e == null or bridge_edges.has(eid):
				continue
			var ca: int = cls.get(e.a, -1)
			var cb: int = cls.get(e.b, -1)
			if ca == ShapeMirror.KEEP and cb == ShapeMirror.REPLACE:
				_split_bracket(e.a, e.b)
			elif ca == ShapeMirror.REPLACE and cb == ShapeMirror.KEEP:
				_split_bracket(e.b, e.a)
		for eid in s.standalone:
			var e := doc.edges.get_edge(eid)
			if e == null:
				continue
			var ca: int = cls.get(e.a, -1)
			var cb: int = cls.get(e.b, -1)
			if bridge_edges.has(eid):
				keep_standalone[eid] = true
				_symmetrize_bridge(eid)
				continue
			if ca == ShapeMirror.ON_AXIS and cb == ShapeMirror.ON_AXIS:
				keep_standalone[eid] = true
				continue
			if ca == ShapeMirror.REPLACE or cb == ShapeMirror.REPLACE:
				continue
			keep_standalone[eid] = true
			var ma := e.a if ca == ShapeMirror.ON_AXIS else image(e.a)
			var mb := e.b if cb == ShapeMirror.ON_AXIS else image(e.b)
			mirrored_sides.append(PackedInt32Array([e.a, e.b, ma, mb, e.layer, 1]))

	func _note_run(src: PackedInt32Array, dst: PackedInt32Array, layer: int) -> void:
		for i in src.size() - 1:
			mirrored_sides.append(PackedInt32Array([src[i], src[i + 1], dst[i], dst[i + 1], layer, 0]))

	# --- Edges, cleanup -------------------------------------------------------------------

	## Every side of every rewritten loop/chain gets its edge (connect_vertices reuses one that is
	## already there); a mirrored side takes its source side's curve, reflected.
	func _emit_sides() -> void:
		for fid in rewritten:
			var f := doc.faces.get_face(fid)
			if f != null:
				for ring in f.rings():
					_connect_sequence(ring, true, f.layer)
		for fid in copies:
			var f := doc.faces.get_face(fid)
			for ring in f.rings():
				_connect_sequence(ring, true, f.layer)
		for lid in touched_lines:
			var l := doc.lines.get_line(lid)
			if l != null:
				_connect_sequence(l.chain, false, l.layer)
		for side in mirrored_sides:
			var sf := int(side[0])
			var st := int(side[1])
			var df := int(side[2])
			var dt := int(side[3])
			if df == dt:
				continue
			var src := doc.edges.find_between(sf, st)
			var layer := doc.edges.get_edge(src).layer if src != -1 else int(side[4])
			var dst := TopologyOps.connect_vertices(doc, df, dt, layer)
			if int(side[5]) == 1:
				keep_standalone[dst] = true
			if src == -1 or dst == -1 or src == dst:
				continue
			ShapeMirror._copy_mirrored_curve(doc, src, sf, dst, df, vertical)
			doc.edges.get_edge(dst).hidden = doc.edges.get_edge(src).hidden

	func _connect_sequence(seq: PackedInt32Array, closed: bool, layer: int) -> void:
		var n := seq.size()
		var last := n if closed else n - 1
		for i in last:
			TopologyOps.connect_vertices(doc, int(seq[i]), int(seq[(i + 1) % n]), layer)

	## Every edge of the selection no loop or chain walks any more (and no kept standalone edge),
	## then every vertex nothing uses.
	func _cleanup() -> void:
		for eid in s.edges.keys():
			var e := doc.edges.get_edge(int(eid))
			if e == null or keep_standalone.has(int(eid)):
				continue
			if not ShapeMirror._edge_walked(doc, e.a, e.b):
				doc.edges.remove(int(eid))
		var candidates: Array[int] = []
		for v in s.vertices:
			candidates.append(v)
		candidates.append_array(minted)
		for v in candidates:
			if not doc.vertices.has(v):
				continue
			if doc.edges.touches_vertex(v) or doc.faces.touches_vertex(v) or doc.lines.touches_vertex(v):
				continue
			doc.vertices.remove(v)

	## True when every ring of `f` is simple and the holes still lie inside the outer, apart from each other.
	func _rings_hold(f: FaceData) -> bool:
		var outer := FaceBoundarySampler.face_polygon(doc, f)
		if not RingRefit.is_simple_ring(outer):
			return false
		var holes := FaceBoundarySampler.hole_polygons(doc, f)
		for hole in holes:
			if not RingRefit.is_simple_ring(hole):
				return false
		return HoleFit.rings_fit(outer, holes)

	func _collect(out: Dictionary) -> void:
		var faces: Array[int] = []
		for fid in s.faces:
			if doc.faces.has(fid):
				faces.append(fid)
		faces.append_array(copies)
		var verts: Dictionary[int, bool] = {}
		var edges: Dictionary[int, bool] = {}
		var crossing := 0
		var touched: Dictionary[int, bool] = {}
		for fid in rewritten:
			touched[fid] = true
		for fid in copies:
			touched[fid] = true
		for fid in faces:
			var f := doc.faces.get_face(fid)
			for ring in f.rings():
				for v in ring:
					verts[int(v)] = true
			for eid in TopologyOps.boundary_edge_ids(doc, fid):
				edges[eid] = true
			if touched.has(fid) and not _rings_hold(f):
				crossing += 1
		var vs: Array[int] = []
		for v in verts:
			vs.append(v)
		var es: Array[int] = []
		for e in edges:
			es.append(e)
		out["vertices"] = vs
		out["edges"] = es
		out["faces"] = faces
		out["self_crossing"] = crossing

	# --- Bridges ----------------------------------------------------------------------------------

	## A bridge side runs from a keep vertex to its own image, so it only needs its curve made
	## symmetric about the axis: the far CUBIC handle becomes the near one's reflection, a QUAD's
	## control is pulled onto the axis; a straight bridge is already symmetric.
	func _symmetrize_bridge(eid: int) -> void:
		var e := doc.edges.get_edge(eid)
		if e == null or not e.is_curved():
			return
		var k := e.a if cls.get(e.a, -1) == ShapeMirror.KEEP else e.b
		if e.curve == EdgeData.CurveKind.QUAD:
			var mid := (doc.vertices.get_pos(e.a) + doc.vertices.get_pos(e.b)) * 0.5
			e.cp1 = _onto_axis(e.cp1, mid)
			for i in e.extra_cp1.size():
				e.extra_cp1[i] = _onto_axis(e.extra_cp1[i], mid)
			return
		if k == e.a:
			e.cp2 = ShapeMirror._mirror_offset(e.cp1, vertical)
			e.extra_cp2 = ShapeMirror._mirror_offsets(e.extra_cp1, vertical)
		else:
			e.cp1 = ShapeMirror._mirror_offset(e.cp2, vertical)
			e.extra_cp1 = ShapeMirror._mirror_offsets(e.extra_cp2, vertical)

	func _onto_axis(offset: Vector2, mid: Vector2) -> Vector2:
		var p := mid + offset
		if vertical:
			p.x = coord
		else:
			p.y = coord
		return p - mid

	static func _rotated(loop: PackedInt32Array, first: int) -> PackedInt32Array:
		var i := loop.find(first)
		if i <= 0:
			return loop
		var out := loop.slice(i)
		out.append_array(loop.slice(0, i))
		return out


# ---------------------------------------------------------------------------------------------
# Curves
# ---------------------------------------------------------------------------------------------

## A curve control OFFSET reflected across an axis (x negated for a vertical axis, y for a
## horizontal one) -- offsets are vertex-relative, so no axis position enters.
static func _mirror_offset(v: Vector2, vertical: bool) -> Vector2:
	return Vector2(-v.x, v.y) if vertical else Vector2(v.x, -v.y)


static func _mirror_offsets(src: Array[Vector2], vertical: bool) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for v in src:
		out.append(_mirror_offset(v, vertical))
	return out


## Writes edge `src`'s curve, reflected, onto edge `dst`, where `dst_from` is the image of
## `src_from`: a CUBIC's handles belong to the endpoint they are anchored at, so each slot (and its
## extra handles) lands on the image of ITS endpoint whichever way either edge is stored. A QUAD's
## chord-midpoint offset needs no orientation; a straight source straightens `dst`.
static func _copy_mirrored_curve(doc: AssetDocument, src: int, src_from: int, dst: int, dst_from: int,
		vertical: bool) -> void:
	var se := doc.edges.get_edge(src)
	var de := doc.edges.get_edge(dst)
	de.curve = se.curve
	match se.curve:
		EdgeData.CurveKind.STRAIGHT:
			de.cp1 = Vector2.ZERO
			de.cp2 = Vector2.ZERO
			de.extra_cp1.clear()
			de.extra_cp2.clear()
		EdgeData.CurveKind.QUAD:
			de.cp1 = _mirror_offset(se.cp1, vertical)
			de.cp2 = Vector2.ZERO
			de.extra_cp1 = _mirror_offsets(se.extra_cp1, vertical)
			de.extra_cp2.clear()
		_:
			var from_is_a := se.a == src_from
			var near := se.cp1 if from_is_a else se.cp2
			var far := se.cp2 if from_is_a else se.cp1
			var near_x: Array[Vector2] = se.extra_cp1 if from_is_a else se.extra_cp2
			var far_x: Array[Vector2] = se.extra_cp2 if from_is_a else se.extra_cp1
			if de.a == dst_from:
				de.cp1 = _mirror_offset(near, vertical)
				de.cp2 = _mirror_offset(far, vertical)
				de.extra_cp1 = _mirror_offsets(near_x, vertical)
				de.extra_cp2 = _mirror_offsets(far_x, vertical)
			else:
				de.cp1 = _mirror_offset(far, vertical)
				de.cp2 = _mirror_offset(near, vertical)
				de.extra_cp1 = _mirror_offsets(far_x, vertical)
				de.extra_cp2 = _mirror_offsets(near_x, vertical)
