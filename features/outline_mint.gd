class_name OutlineMint
extends RefCounted
## Mints one ring of a planned outline (`LayerOutline.plan_source`'s regions) as ordinary shapes -- the loop shared by
## `LayerOutline.apply` (a layer's Layer Outline) and `OutlineSilhouette.apply` (a selection's silhouette, Expand to
## Shapes), so the two cannot mint differently. Only the minting lives here: what the caller flags, where it stacks
## the faces and what it deletes first is its own. See .claude/docs/OUTLINE.md.


## Mints `regions` (ONE ring's, in plan order) on `layer_id` filled with `color`: one SHAPE per plan group -- its
## first region the primary, named from `name_base` (deduped per layer), the rest its parts (`part_of`, the touching
## pieces of a gap-split piece) -- all on FRESH vertices (`RingRefit.mint_loop`), never shared with the art. A region
## that mints no loop is skipped. Returns {"primaries": Array[int], "faces": Array[int]} -- the faces in mint order,
## each primary before its parts.
##
## RingRefit.STRAIGHT_EPS (0.02 cells) is a third of a 1px rim: straightening at it would shave the rim visibly thinner
## along every gentle curve, so each loop mints at its region's own fit tolerance (`tol`).
static func mint_ring(doc: AssetDocument, layer_id: int, regions: Array, color: Color, name_base: String,
		hidden: bool = false) -> Dictionary:
	var primaries: Array[int] = []
	var faces: Array[int] = []
	var primary_of_group: Dictionary[int, int] = {}
	for region: Dictionary in regions:
		var loop := RingRefit.mint_loop(doc, region["outer"], layer_id, float(region.get("tol", RingRefit.STRAIGHT_EPS)))
		if loop.size() < 3:
			continue
		var fid := doc.faces.add(loop, layer_id, color)
		var f := doc.faces.get_face(fid)
		f.hidden = hidden
		var group := int(region.get("group", 0))
		if not primary_of_group.has(group):
			primary_of_group[group] = fid
			f.name = TopologyOps.dedupe_shape_sibling_name(doc, layer_id, fid, name_base)
			primaries.append(fid)
		else:
			f.part_of = primary_of_group[group]
		faces.append(fid)
	return {"primaries": primaries, "faces": faces}
