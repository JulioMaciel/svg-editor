class_name OutlineMint
extends RefCounted
## Mints one ring of a planned outline (`LayerOutline.plan_source`'s regions) as ordinary shapes -- the loop shared by
## `LayerOutline.apply` (a layer's Layer Outline) and `OutlineSilhouette.apply` (a selection's silhouette, Expand to
## Shapes), so the two cannot mint differently. Only the minting lives here: what the caller flags, where it stacks
## the faces and what it deletes first is its own. See .claude/docs/OUTLINE.md.


## Mints `regions` (ONE ring's, in plan order) on `layer_id` filled with `color`: one SHAPE per region -- named from
## `name_base` (deduped per layer), a gap of the silhouette a hole ring of its face (`FaceData.holes`, HOLES.md) -- all
## on FRESH vertices (`RingRefit.mint_loop`), never shared with the art. A region whose outer mints no loop is skipped; a
## hole that mints none is left out. Returns the minted faces in mint order.
##
## RingRefit.STRAIGHT_EPS (0.02 cells) is a third of a 1px rim: straightening at it would shave the rim visibly thinner
## along every gentle curve, so each loop mints at its region's own fit tolerance (`tol`).
static func mint_ring(doc: AssetDocument, layer_id: int, regions: Array, color: Color, name_base: String,
		hidden: bool = false) -> Array[int]:
	var faces: Array[int] = []
	for region: Dictionary in regions:
		var tol := float(region.get("tol", RingRefit.STRAIGHT_EPS))
		var loop := RingRefit.mint_loop(doc, region["outer"], layer_id, tol)
		if loop.size() < 3:
			continue
		var fid := doc.faces.add(loop, layer_id, color)
		var rings: Array[PackedInt32Array] = []
		for hole: SvgSubpath in (region.get("holes", []) as Array):
			var ring := RingRefit.mint_loop(doc, hole, layer_id, tol)
			if ring.size() >= 3:
				rings.append(ring)
		if not rings.is_empty():
			doc.faces.set_holes(fid, rings)
		var f := doc.faces.get_face(fid)
		f.hidden = hidden
		f.name = TopologyOps.dedupe_shape_sibling_name(doc, layer_id, fid, name_base)
		faces.append(fid)
	return faces
