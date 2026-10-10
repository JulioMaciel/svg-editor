class_name OutlineGhost
extends RefCounted
## The live preview of a Layer Outline plan: the arrays `CanvasView.set_layer_outline_ghost` draws at the back
## of the layer, exactly where `LayerOutline.apply` will put the real outline shapes (so the art paints over
## the rim the way it will). Pure -- a plan in, arrays out, no document mutation and no UI. See
## .claude/docs/LAYER_OUTLINES.md "The settings panel".
##
## It is built from the PLAN's own regions (the subpaths `apply` will mint, sampled by
## `RingRefit.sample_ring`, the "preview and commit describe the same geometry" rule) and filled through
## `FillTriangulator`, the canvas's own fill chain.


## {"rings": Array[PackedVector2Array] world outlines, "indices": Array[PackedInt32Array] their triangle
## lists, "colors": PackedColorArray, "hidden": PackedInt32Array}, back to front -- the outermost ring
## first, `apply`'s own stacking. A SELECTION's plan (`OutlineSilhouette.plan`, it carries an "anchor") replaces no
## existing shape, so its `hidden` stays empty. `hidden` is every face of the layer's CURRENT outline, which the ghost
## replaces for as long as it is armed (empty for a refused plan: nothing replaces it). A ring whose current
## shapes are hidden gets no ghost: `apply` keeps a hidden ring hidden, so previewing it visible would show
## what Apply will not.
static func build(doc: AssetDocument, layer_id: int, plan: Dictionary) -> Dictionary:
	var out := {
		"rings": [] as Array[PackedVector2Array],
		"indices": [] as Array[PackedInt32Array],
		"colors": PackedColorArray(),
		"hidden": PackedInt32Array(),
	}
	var rcp: OutlineRecipe = plan.get("recipe")
	if rcp == null or not String(plan.get("refusal", "")).is_empty():
		return out
	var hidden_rings: Dictionary[int, bool] = {}
	if not plan.has("anchor"):
		out["hidden"] = PackedInt32Array(LayerOutline.outline_faces(doc, layer_id))
		for fid in LayerOutline.primaries_of(doc, layer_id):
			var f := doc.faces.get_face(fid)
			if f != null and f.hidden:
				hidden_rings[f.layer_outline_ring] = true
	var rings: Array[PackedVector2Array] = out["rings"]
	var indices: Array[PackedInt32Array] = out["indices"]
	var colors: PackedColorArray = out["colors"]
	var regions: Array = plan.get("regions", [])
	for k in range(rcp.rings.size() - 1, -1, -1):
		if hidden_rings.has(k):
			continue
		for region: Dictionary in regions:
			if int(region.get("ring", 0)) != k:
				continue
			var holes: Array[PackedVector2Array] = []
			for hole: SvgSubpath in (region.get("holes", []) as Array):
				holes.append(RingRefit.sample_ring(hole))
			var filled := FillTriangulator.holed(RingRefit.sample_ring(region["outer"]), holes)
			var world: PackedVector2Array = filled["world"]
			var idx: PackedInt32Array = filled["idx"]
			if world.size() < 3 or idx.is_empty():
				continue
			rings.append(world)
			indices.append(idx)
			colors.append(rcp.rings[k].color)
	out["colors"] = colors
	return out
