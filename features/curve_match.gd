class_name CurveMatch
extends RefCounted
## Curve mode's "Match Vertices" action: copies a curve off some OTHER edge in the document that
## happens to span exactly the same two positions as the edge being edited.
##
## Two edges routinely sit on top of each other in this model without sharing vertices at all -- a
## Border's own boundary, a duplicated/mirrored layer landing back on its source, a Component
## Instance's cloned geometry, or just two shapes authored flush against one another. Those edges
## are *coincident by position*, never by vertex id (each shape owns its own vertices), so nothing
## in the topology links them and bending one leaves the other flat. This is the "make this edge
## bow exactly like the one already lying underneath it" answer to that.
##
## The match is purely positional and orientation-agnostic (a coincident edge is normally stored
## a/b-reversed, since two adjacent shapes walk their shared border in opposite directions -- same
## reason TopologyOps.mirror_edge_curves has to detect the swap). Control points are endpoint- or
## chord-midpoint-relative offsets (see EdgeData), and both edges share those anchor positions
## exactly, so a matched curve is reproduced by copying the offsets verbatim -- only CUBIC's two
## endpoint-anchored slots swap when the orientation is reversed. QUAD's lone slot is anchored at
## the chord midpoint, which is the same point from either direction, so it never swaps.
##
## `sources()` deliberately lists only *curved* candidates: a straight coincident edge has no curve
## to match, and offering one would just be a second way to straighten an edge (right-click already
## does that). The list is id-sorted so the UI can cycle it stably across clicks -- see
## editor_shell._on_curve_match_requested / CurveKindPanel.set_match_state.
##
## The action runs over the WHOLE edge selection (`apply_rotated`), each edge resolving its own
## candidate list independently and edges with no coincident partner simply sitting the click out.
## It was briefly scoped to a single selected edge, which made it unreachable in the most ordinary
## workflow there is: picking a shape in Shape mode selects every one of its edges, and Curve mode's
## click-to-select is a no-op on an edge that is already selected (EditTool._select_target), so the
## selection stayed multi-edge and the button stayed greyed out no matter what the user clicked.


## Ids of every other curved edge in `doc` whose two endpoints sit at the same pair of positions as
## `edge_id`'s (in either a/b order), ascending. Empty when `edge_id` is missing or nothing is
## coincident with it.
static func sources(doc: AssetDocument, edge_id: int) -> Array[int]:
	var out: Array[int] = []
	var e := doc.edges.get_edge(edge_id)
	if e == null:
		return out
	var pa := doc.vertices.get_pos(e.a)
	var pb := doc.vertices.get_pos(e.b)
	for oid in doc.edges.ids():
		if oid == edge_id:
			continue
		var o := doc.edges.get_edge(oid)
		if o == null or not o.is_curved():
			continue
		if _spans(doc, o, pa, pb) != 0:
			out.append(oid)
	out.sort()
	return out


## The largest candidate count any edge in `edge_ids` has -- what the UI shows as its `[N]` badge
## (how many alternatives a repeat click can rotate through) and greys the action out on when 0.
static func max_source_count(doc: AssetDocument, edge_ids: Array[int]) -> int:
	var most := 0
	for eid in edge_ids:
		most = maxi(most, sources(doc, eid).size())
	return most


## Applies rotation step `index` across the whole selection: every edge takes its OWN candidate at
## `index` (wrapped into its own list, so edges with different candidate counts stay in step rather
## than one of them falling off the end), and an edge with no coincident curve is skipped. Returns
## how many edges actually changed. Pure op: the caller owns begin_change/end_change -- see
## `would_change_any` for the read-only pre-check.
static func apply_rotated(doc: AssetDocument, edge_ids: Array[int], index: int) -> int:
	var changed := 0
	for eid in edge_ids:
		var src := _rotated_source(doc, eid, index)
		# would_change first, so the returned count is edges genuinely re-shaped rather than edges
		# written over with what they already had (which is the common case for an edge whose own
		# candidate list is shorter than the rotation it's wrapped into).
		if src != -1 and would_change(doc, eid, src) and apply(doc, eid, src):
			changed += 1
	return changed


## Whether `apply_rotated` with this `index` would change anything -- the gate that keeps a click
## re-applying curves the edges already carry from pushing an undo step.
static func would_change_any(doc: AssetDocument, edge_ids: Array[int], index: int) -> bool:
	for eid in edge_ids:
		var src := _rotated_source(doc, eid, index)
		if src != -1 and would_change(doc, eid, src):
			return true
	return false


## `edge_id`'s own candidate at rotation step `index`, or -1 when it has none.
static func _rotated_source(doc: AssetDocument, edge_id: int, index: int) -> int:
	var srcs := sources(doc, edge_id)
	if srcs.is_empty():
		return -1
	return srcs[index % srcs.size()]


## Copies `source_eid`'s curve (kind + control points + extra "force" handles) onto `target_eid`,
## swapping CUBIC's two slots when the two edges run in opposite a/b directions. Returns false,
## mutating nothing, when either edge is missing, they're the same edge, or they don't actually span
## the same two positions -- the caller owns begin_change/end_change, so an unmatched pair must not
## silently push an undo step.
static func apply(doc: AssetDocument, target_eid: int, source_eid: int) -> bool:
	var t := doc.edges.get_edge(target_eid)
	var s := doc.edges.get_edge(source_eid)
	if t == null or s == null or target_eid == source_eid:
		return false
	var orientation := _spans(doc, s, doc.vertices.get_pos(t.a), doc.vertices.get_pos(t.b))
	if orientation == 0:
		return false
	t.curve = s.curve
	if s.curve == EdgeData.CurveKind.CUBIC and orientation < 0:
		t.cp1 = s.cp2
		t.cp2 = s.cp1
		t.extra_cp1 = _copy_offsets(s.extra_cp2)
		t.extra_cp2 = _copy_offsets(s.extra_cp1)
	else:
		t.cp1 = s.cp1
		t.cp2 = s.cp2
		t.extra_cp1 = _copy_offsets(s.extra_cp1)
		t.extra_cp2 = _copy_offsets(s.extra_cp2)
	t.border_authored = true  # a user gesture authored this curve; harmless on a non-border edge
	return true


## Whether `target_eid` already carries exactly what `apply()` would write onto it -- the read-only
## pre-check that lets the caller skip ctx.begin_change() (which snapshots unconditionally) on a
## click that would change nothing.
static func would_change(doc: AssetDocument, target_eid: int, source_eid: int) -> bool:
	var t := doc.edges.get_edge(target_eid)
	var s := doc.edges.get_edge(source_eid)
	if t == null or s == null or target_eid == source_eid:
		return false
	var orientation := _spans(doc, s, doc.vertices.get_pos(t.a), doc.vertices.get_pos(t.b))
	if orientation == 0:
		return false
	if t.curve != s.curve:
		return true
	var swap := s.curve == EdgeData.CurveKind.CUBIC and orientation < 0
	var want_cp1: Vector2 = s.cp2 if swap else s.cp1
	var want_cp2: Vector2 = s.cp1 if swap else s.cp2
	var want_e1: Array[Vector2] = s.extra_cp2 if swap else s.extra_cp1
	var want_e2: Array[Vector2] = s.extra_cp1 if swap else s.extra_cp2
	return t.cp1 != want_cp1 or t.cp2 != want_cp2 or t.extra_cp1 != want_e1 or t.extra_cp2 != want_e2


## How edge `e` lies against the position pair `pa`/`pb`: 1 when its own a/b run the same way,
## -1 when reversed, 0 when it doesn't span those two positions at all. A zero-length edge (both
## ends coincident) reads as 1 -- there's no meaningful direction to reverse.
static func _spans(doc: AssetDocument, e: EdgeData, pa: Vector2, pb: Vector2) -> int:
	var ea := doc.vertices.get_pos(e.a)
	var eb := doc.vertices.get_pos(e.b)
	if pa.is_equal_approx(ea) and pb.is_equal_approx(eb):
		return 1
	if pa.is_equal_approx(eb) and pb.is_equal_approx(ea):
		return -1
	return 0


static func _copy_offsets(src: Array[Vector2]) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for v in src:
		out.append(v)
	return out
