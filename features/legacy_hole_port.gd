class_name LegacyHolePort
extends RefCounted
## One-time auto-port of the retired grid-model Holes (AssetDocument FORMAT_VERSION 55). An old file's
## `hole_of` link -- a transparent face cutting a cutout through its parent face -- is read raw by
## `AssetDocument.from_json` (FaceData no longer has the field) and handed here, which rewrites the
## document the way the grid model now spells a hole: the parent split into hole-free pieces joined as
## ONE compound shape (`RegionBool.split_holes`, .claude/docs/COMPOUND_SHAPES.md "Holes become
## pieces"). Deliberately approximate -- the pieces are refit from sampled rings
## (`ShapeSubtract.mint_ready`), not traced exactly. Pure: a document in, mutated in place, no UI.
##
##  - a RECOLOURED hole (fill alpha above CUTTING_ALPHA) was already drawn as an ordinary face stacked
##    on its parent; it stays exactly that, only the link is gone;
##  - a transparent hole whose parent is missing painted nothing: deleted;
##  - every other parent is re-minted from what lies outside its holes: the LARGEST piece takes the
##    parent's own id (`FaceStore.set_loop`, so name/side tags/z-slot/paint/compound links survive),
##    every other piece becomes a new compound part carrying the parent's paint, and the hole faces
##    are deleted. A Border on a ported parent freezes (`resync_borders` skips a loop-size change).

## A hole cut only while its own fill was this transparent -- the old `cutting_holes_by_parent` rule.
const CUTTING_ALPHA := 0.0001


## `links` maps each legacy hole face id to its parent face id.
static func run(doc: AssetDocument, links: Dictionary[int, int]) -> void:
	var by_parent: Dictionary[int, Array] = {}
	for hid: int in links:
		var hf := doc.faces.get_face(hid)
		if hf == null or hf.fill.a > CUTTING_ALPHA:
			continue
		var parent: int = links[hid]
		if doc.faces.get_face(parent) == null or links.has(parent):
			TopologyOps.delete_shape(doc, hid)
			continue
		if not by_parent.has(parent):
			by_parent[parent] = []
		by_parent[parent].append(hid)
	for parent: int in by_parent:
		_port(doc, parent, by_parent[parent])


static func _port(doc: AssetDocument, parent: int, holes: Array) -> void:
	var pf := doc.faces.get_face(parent)
	var cuts: Array[Dictionary] = []
	for hid: int in holes:
		var hf := doc.faces.get_face(hid)
		if hf != null and hf.loop.size() >= 3:
			cuts.append(RegionBool.make(RegionBool.positive(FaceBoundarySampler.face_polygon(doc, hf))))
	var subjects: Array[Dictionary] = [RegionBool.make(RegionBool.positive(FaceBoundarySampler.face_polygon(doc, pf)))]
	var rings: Array[PackedVector2Array] = []
	for region in RegionBool.difference(subjects, cuts):
		rings.append_array(RegionBool.split_holes(region)["pieces"] as Array[PackedVector2Array])
	rings.sort_custom(func(a: PackedVector2Array, b: PackedVector2Array) -> bool:
		return absf(TopologyOps.signed_area(a)) > absf(TopologyOps.signed_area(b)))
	var paths: Array[SvgSubpath] = []
	for ring in rings:
		var sp := ShapeSubtract.mint_ready(ring)
		if sp != null:
			paths.append(sp)

	# The holes' own vertices/edges are fresh and shared with nothing -- delete_shape takes them along.
	for hid: int in holes:
		if doc.faces.get_face(hid) != null:
			TopologyOps.delete_shape(doc, hid)
	if paths.is_empty():
		return  # nothing rebuilds: the parent simply stays whole, now solid
	var loop0 := RingRefit.mint_loop(doc, paths[0], pf.layer)
	if loop0.size() < 3:
		return
	var old_edges := TopologyOps.boundary_edge_ids(doc, parent)
	doc.faces.set_loop(parent, loop0)
	for eid in old_edges:
		if doc.edges.get_edge(eid) != null and TopologyOps.faces_along_edge(doc, eid).is_empty() \
				and TopologyOps.line_owning_edge(doc, eid) == -1:
			TopologyOps.delete_edge(doc, eid)

	var primary := parent if pf.part_of == -1 else pf.part_of
	for i in range(1, paths.size()):
		var loop := RingRefit.mint_loop(doc, paths[i], pf.layer)
		if loop.size() < 3:
			continue
		var nfid := doc.faces.add(loop, pf.layer, pf.fill)
		var nf := doc.faces.get_face(nfid)
		if pf.gradient != null:
			doc.faces.set_gradient(nfid, pf.gradient.clone())
		if pf.stroke_width > 0.0:
			doc.faces.set_stroke(nfid, pf.stroke_width, pf.stroke_color, pf.stroke_align, pf.stroke_join)
		nf.pattern_recipe = pf.pattern_recipe
		nf.tint_target = pf.tint_target
		nf.hidden = pf.hidden
		nf.part_of = primary
		doc.faces.place_behind(nfid, parent)
