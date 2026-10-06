class_name OutlineSilhouette
extends RefCounted
## A ONE-SHOT outline of an explicit set of shapes (an `OutlineSource.of_faces`): the generated silhouette -- the art
## grown by the recipe's rings, minted as ordinary solid shapes directly BEHIND the backmost shape, so the art paints
## over the rim and only the rim shows, exactly the way a layer's Layer Border sits at the back of its layer. Unlike the
## Layer Border nothing is remembered on any layer (no recipe, no flag, no "Update"): it is generated once and then
## just shapes. Expand to Shapes (`OutlineExpand`) is a thin wrapper over it; the Outline section's Layer scope
## (Wrap: Selection) is the other client. See .claude/docs/OUTLINE.md.
##
## ONE pure `plan` drives the ghost AND the commit (like `LayerBorder.plan`): the shell refuses BEFORE
## `begin_change()`, so a refusal leaves no dead undo step.
##
## Known limit: shapes of OTHER layers that paint between the anchor and the higher selected art can cover part of the
## rim -- the silhouette sits behind the backmost shape only.

const NAME := "outline"


## The name the shapes of ring `ring` start from: `outline` for the rim next to the art, `outline_ring_2`, ... for each
## ring wrapped around it (deduped per layer).
static func ring_name(ring: int) -> String:
	return NAME if ring <= 0 else "%s_ring_%d" % [NAME, ring + 1]


## `LayerBorder.plan_source`'s plan for `source`, plus where it lands: {"host": the layer the shapes are minted on,
## "anchor": the face they go directly behind (-1: the back of the host layer)}. Pure -- never mutates `doc`.
static func plan(doc: AssetDocument, source: OutlineSource, recipe: LayerBorderRecipe = null,
		clamp: bool = true) -> Dictionary:
	var p := LayerBorder.plan_source(doc, source, recipe, clamp)
	p["host"] = source.host_layer(doc)
	p["anchor"] = source.anchor
	return p


## Commits `p` (from `plan`, computed immediately beforehand) and returns the PRIMARY face id of every minted shape
## (empty, nothing mutated, for a refused plan): each ring's shapes -- one per separate piece, a gap-split piece a
## compound of touching parts -- minted outermost ring first and placed directly behind the anchor one after the other,
## so the first minted ends furthest back and the innermost ring sits next to the art. No flag is set and no recipe
## recorded: they are ordinary shapes. With no anchor (a Lines-only source) they go to the back of the host layer.
static func apply(doc: AssetDocument, p: Dictionary) -> Array[int]:
	var primaries: Array[int] = []
	if not String(p.get("refusal", "")).is_empty():
		return primaries
	var regions: Array = p.get("regions", [])
	var rcp: LayerBorderRecipe = p.get("recipe")
	var host: int = int(p.get("host", -1))
	if regions.is_empty() or rcp == null or doc.layers.get_layer(host) == null:
		return primaries
	var by_ring: Array[Array] = []
	for k in rcp.rings.size():
		by_ring.append([])
	for region: Dictionary in regions:
		by_ring[clampi(int(region.get("ring", 0)), 0, rcp.rings.size() - 1)].append(region)
	var minted: Array[int] = []
	for k in range(rcp.rings.size() - 1, -1, -1):  # outermost first: minted first = furthest back
		var ring := OutlineMint.mint_ring(doc, host, by_ring[k], rcp.rings[k].color, ring_name(k))
		primaries.append_array(ring["primaries"])
		minted.append_array(ring["faces"])
	var anchor: int = int(p.get("anchor", -1))
	if anchor != -1 and doc.faces.has(anchor):
		for fid in minted:
			doc.faces.place_behind(fid, anchor)
	else:
		# send_to_back in REVERSE keeps the minted order (outermost ring first, each primary before its parts).
		for i in range(minted.size() - 1, -1, -1):
			doc.faces.send_to_back(minted[i])
	return primaries


## `primaries`' whole shapes as the three id sets `SelectionModel.select_sets` takes -- {"vertices", "edges", "faces"},
## every outline of each compound.
static func result_sets(doc: AssetDocument, primaries: Array[int]) -> Dictionary:
	var vs := PackedInt32Array()
	var es := PackedInt32Array()
	var fs := PackedInt32Array()
	for primary in primaries:
		var comp := TopologyOps.shape_component(doc, primary)
		vs.append_array(PackedInt32Array(comp["vertices"]))
		es.append_array(PackedInt32Array(comp["edges"]))
		fs.append_array(PackedInt32Array(comp["faces"]))
	return {"vertices": vs, "edges": es, "faces": fs}
